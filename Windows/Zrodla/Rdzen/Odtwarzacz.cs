using System.Diagnostics;
using Vortice.Direct3D11;
using Vortice.DXGI;

namespace Zmora.Rdzen;

/// Shown: pictures put on screen. Lost: pictures of the film that never got there in time.
public readonly record struct Stats(int Shown, int Lost, double DrawMs, bool OnCard, double WorstDelayMs);

/// Preview of a montage. One thread decodes ahead, another one shows each picture when its moment comes.
public sealed class Odtwarzacz : IDisposable
{
    const int Ahead = 8;
    static int Room(Tor x) => ((x.Queue.TryPeek(out var p) ? p : x.Shown)?.Piece?.Clip) is not { } c ? Ahead : Ahead * (c.Echo > 0 ? 3 : c.Blend > 0 ? 2 : 1);
    public Karta Karta { get; } = new();
    public event Action<string>? Problem;

    readonly object gate = new();
    List<Tor> tracks = [];
    readonly List<IDisposable> old = [];                            // no longer needed, thrown away by the painter when it does not draw
    readonly AutoResetEvent wake = new(false);
    readonly Thread decoder, painter;
    readonly IDXGISwapChain1 chain;

    Montage montage = Montage.Empty;
    int version;            // grows with every jump, so older pictures are not mistaken for new ones
    int fromVersion = -1;   // the jump to which the pictures in the queue belong
    double wanted, position;
    bool playing, quit, dirty = true;
    int width = 640, height = 360, lost, count;
    double scaleX = 1, scaleY = 1, drawMs, worst;
    bool onCard;
    (float, float) peak;
    Compare compare;
    Action<Zakres>? scopes;

    public Odtwarzacz()
    {
        using (var dxgi = Karta.Device.QueryInterface<IDXGIDevice1>())
        {
            dxgi.SetMaximumFrameLatency(1).CheckError();
            using var adapter = dxgi.GetAdapter();
            using var factory = adapter.GetParent<IDXGIFactory2>();
            chain = factory.CreateSwapChainForComposition(Karta.Device, new SwapChainDescription1
            {
                Width = (uint)width, Height = (uint)height, Format = Format.B8G8R8A8_UNorm, BufferCount = 3, BufferUsage = Usage.RenderTargetOutput | Usage.ShaderInput,
                SampleDescription = SampleDescription.Default, Scaling = Scaling.Stretch, SwapEffect = SwapEffect.FlipSequential, AlphaMode = AlphaMode.Ignore
            });
        }
        decoder = new(() => Guard(Decode)) { IsBackground = true, Name = "Zmora.odczyt" };
        painter = new(() => Guard(Paint)) { IsBackground = true, Name = "Zmora.obraz", Priority = ThreadPriority.AboveNormal };
        Zyroskop.Ready += Steadied;
        decoder.Start();
        painter.Start();
    }

    /// For SwapChainPanel.
    public nint Chain => chain.NativePointer;
    public double Position { get { lock (gate) return position; } }
    public bool Playing { get { lock (gate) return playing; } }
    /// How loud it is now, left and right.
    public (float Left, float Right) Peak { get { lock (gate) return peak; } }
    public Stats Stats { get { lock (gate) return new(count, lost, drawMs, onCard, worst * 1000); } }

    void Steadied()
    {
        lock (gate) dirty = true;
        wake.Set();
    }

    void Guard(Action work)
    {
        try { work(); }
        catch (Exception e) { Problem?.Invoke(e is Failure ? e.Message : Tr("Podgląd się zatrzymał. ") + e.Message); }
    }

    /// Pixels of the preview, and how many of them lie in one unit of the window.
    public void Resize(int w, int h, double sx, double sy)
    {
        lock (gate) { width = Math.Max(8, w); height = Math.Max(8, h); scaleX = sx; scaleY = sy; dirty = true; }
        wake.Set();
    }

    public void Load(Montage m, double t)
    {
        lock (gate)
        {
            montage = m;
            playing = false;
        }
        Seek(t);
    }

    /// The film as it is, without its correction and effects, or both beside each other.
    public Compare Compare
    {
        get { lock (gate) return compare; }
        set { lock (gate) (compare, dirty) = (value, true); wake.Set(); }
    }

    /// Told what the finished frame is made of, a few times a second. On the thread that draws.
    public Action<Zakres>? Scopes
    {
        get { lock (gate) return scopes; }
        set { lock (gate) (scopes, dirty) = (value, true); wake.Set(); }
    }

    /// Only what lies on the picture has changed: titles, bars, framing, colour, effects. No film moves in time, so the film does not stop.
    public void Words(Montage m)
    {
        lock (gate) { montage = m; dirty = true; }
        wake.Set();
    }

    public void Seek(double t)
    {
        lock (gate)
        {
            // The very end has no picture of its own.
            wanted = position = Math.Clamp(t, 0, Math.Max(0, montage.Length - 0.001));
            version++;
            Monitor.PulseAll(gate);
        }
        wake.Set();
    }

    public void Play()
    {
        lock (gate)
        {
            if (playing || montage.Clips.Count == 0) return;
            if (position >= montage.Length - 0.05) Seek(0);
            playing = true;
            count = lost = 0;
            worst = 0;
        }
        wake.Set();
    }

    public void Pause()
    {
        lock (gate) playing = false;
        wake.Set();
    }

    // MARK: decoding

    /// The track that needs a picture most. Null when all have enough.
    Tor? Hungry()
    {
        Tor? best = null;
        foreach (var x in tracks)
            if (!x.Finished && x.Queue.Count < Room(x) && (best == null || x.Tail < best.Tail)) best = x;
        return best;
    }

    // shortcut: one thread decodes for all tracks. Give each its own when three 4K films at once stop being smooth.
    void Decode()
    {
        var mine = -1;
        try
        {
            while (true)
            {
                Tor? x;
                List<Tor>? fresh = null;
                Montage cut;
                double t = 0, late = 0;
                lock (gate)
                {
                    while (!quit && version == mine && Hungry() == null)
                    {
                        // Best prepared while nothing moves on the screen.
                        var early = !playing && tracks.Any(y => y.Reel.CanPrepare);
                        if (!Monitor.Wait(gate, early ? 300 : Timeout.Infinite) && early && version == mine) foreach (var y in tracks) y.Reel.Prepare();
                    }
                    if (quit) return;
                    cut = montage;
                    x = Hungry();
                    if (version != mine)
                    {
                        mine = version;
                        t = wanted;
                        fresh = tracks;
                        foreach (var y in fresh) while (y.Queue.TryDequeue(out var p)) old.Add(p);
                    }
                    else if (playing && fromVersion == mine) late = position;
                }
                void Safely(Tor on, Action work)
                {
                    try { work(); }
                    // A lost or broken film stops only itself. The next jump starts afresh.
                    catch (Failure e)
                    {
                        on.Reel.Drop();
                        lock (gate) on.Finished = true;
                        Problem?.Invoke(e.Message);
                    }
                }
                if (fresh != null)
                {
                    var pieces = Piece.Tracks(cut, true);
                    List<Tor> next = [.. fresh.Take(pieces.Count)];
                    while (next.Count < pieces.Count) next.Add(new(Karta, cut.Fps));
                    for (var i = 0; i < next.Count; i++)
                    {
                        var y = next[i];
                        lock (gate) (y.Finished, y.Tail) = (false, -1);
                        Safely(y, () => y.Reel.Seek(pieces[i], cut.Fps, t));
                    }
                    lock (gate)
                    {
                        old.AddRange(fresh.Skip(pieces.Count));
                        tracks = next;
                        fromVersion = mine;
                    }
                }
                else if (x != null)
                    Safely(x, () =>
                    {
                        var before = x.Reel.Lost;
                        var p = x.Reel.Next(late);
                        lock (gate)
                        {
                            lost += x.Reel.Lost - before;
                            onCard = x.Reel.OnCard;
                            x.Add(p);
                        }
                    });
                wake.Set();
            }
        }
        finally { lock (gate) { foreach (var y in tracks) y.Dispose(); tracks = []; } }
    }

    // MARK: showing

    // Without it Windows wakes a waiting thread only every 15 ms, too rarely for 60 pictures a second.
    [System.Runtime.InteropServices.DllImport("winmm.dll")] static extern uint timeBeginPeriod(uint ms);
    [System.Runtime.InteropServices.DllImport("winmm.dll")] static extern uint timeEndPeriod(uint ms);

    void Paint()
    {
        Glosnik? sound = null;
        using var show = new Pokaz(Karta, false, Steadied);
        var clock = new Stopwatch();
        double begun = 0;
        long ticked = -1;
        int seen = -1, heard = -1, w = 0, h = 0;
        ID3D11RenderTargetView? target = null;
        ID3D11ShaderResourceView? finished = null;
        var measured = Stopwatch.StartNew();
        var measure = false;
        try
        {
            while (true)
            {
                Montage cut;
                bool run, paint;
                double from;
                int now;
                lock (gate)
                {
                    if (quit) return;
                    (cut, run, from, now) = (montage, playing, position, version);
                    old.ForEach(o => o.Dispose());
                    old.Clear();
                }
                // The sound starts anew after every jump.
                if ((!run || heard != now) && clock.IsRunning)
                {
                    sound?.Dispose();
                    sound = null;
                    clock.Reset();
                    timeEndPeriod(1);
                }
                bool prepared;
                lock (gate) prepared = fromVersion == now && (seen == now || tracks.All(x => x.Finished || x.Queue.TryPeek(out var p) && (p.Piece!.Clip.Echo == 0 || x.Tail >= from - 0.02 || x.Queue.Count >= Room(x)) || !x.Active(from)));
                if (run && !clock.IsRunning && prepared)
                {
                    try { sound = new(cut, from); }
                    // No loudspeaker: the film plays by the clock of the computer.
                    catch (Exception e) when (e is System.Runtime.InteropServices.COMException or Failure or NAudio.MmException) { sound = null; }
                    begun = from;
                    heard = now;
                    ticked = -1;
                    clock.Restart();
                    timeBeginPeriod(1);
                }
                var t = !clock.IsRunning ? from : sound?.Time ?? begun + clock.Elapsed.TotalSeconds;
                var loud = sound?.Peak ?? default;
                lock (gate)
                {
                    peak = loud;
                    if (version != now) continue;
                    if (clock.IsRunning)
                    {
                        position = Math.Min(t, cut.Length);
                        if (t >= cut.Length) { playing = false; continue; }
                    }
                    paint = dirty;
                    // While it plays, the same frames are drawn as in the finished film.
                    var tick = (long)Math.Floor((t + 0.002) * cut.Fps);
                    if (clock.IsRunning) { paint |= tick != ticked; t = Math.Max(begun, (double)tick / cut.Fps); }
                    if (prepared && (paint || seen != now))
                    {
                        // Pictures from before a jump mean nothing now.
                        if (seen != now) foreach (var x in tracks) x.Forget();
                        var fresh = false;
                        foreach (var x in tracks)
                        {
                            var n = x.Advance(t);
                            fresh |= n > 0;
                            if (n > 1 && seen == now) lost += n - 1;
                        }
                        if (fresh) { count++; Monitor.PulseAll(gate); }
                        if (clock.IsRunning && seen == now) worst = Math.Max(worst, position - t - 1.0 / cut.Fps);
                        seen = now;
                        paint = true;
                    }
                    if (paint) (dirty, ticked) = (false, tick);
                    show.Compare = compare;
                }
                Action<Zakres>? told;
                lock (gate) told = scopes;
                // A picture that came too soon after the last one is measured when it stays.
                paint |= measure && told != null && !clock.IsRunning && measured.ElapsedMilliseconds > 80;
                if (!paint) { wake.WaitOne(clock.IsRunning ? 2 : 100); continue; }

                var watch = Stopwatch.StartNew();
                double sx, sy;
                int nw, nh;
                lock (gate) (nw, nh, sx, sy) = (width, height, scaleX, scaleY);
                if (target == null || nw != w || nh != h)
                {
                    target?.Dispose();
                    finished?.Dispose();
                    (w, h) = (nw, nh);
                    chain.ResizeBuffers(3, (uint)w, (uint)h, Format.B8G8R8A8_UNorm, SwapChainFlags.None).CheckError();
                    using var back = chain.GetBuffer<ID3D11Texture2D>(0);
                    target = Karta.Device.CreateRenderTargetView(back);
                    finished = Karta.Device.CreateShaderResourceView(back);
                    using var second = chain.QueryInterface<IDXGISwapChain2>();
                    second.MatrixTransform = new System.Numerics.Matrix3x2((float)(1 / sx), 0, 0, (float)(1 / sy), 0, 0);
                }
                List<Tor> here;
                lock (gate) here = tracks;
                show.Draw(cut, t, c => { lock (gate) return Tor.Find(here, c, t, cut.Fps); }, target, w, h);
                var ms = watch.Elapsed.TotalMilliseconds;
                measure = told != null && measured.ElapsedMilliseconds <= 80;
                if (told != null && !measure)
                {
                    measured.Restart();
                    told(new(Miniatury.Read(Karta, Zakres.Wide, Zakres.High, v => Karta.Through("Light", new(1, 0, 0, 0), default, v, Zakres.Wide, Zakres.High, finished))));
                }
                chain.Present(1, PresentFlags.None).CheckError();
                lock (gate) drawMs = drawMs * 0.9 + ms * 0.1;
            }
        }
        finally
        {
            if (clock.IsRunning) timeEndPeriod(1);
            sound?.Dispose();
            target?.Dispose();
            finished?.Dispose();
        }
    }

    public void Dispose()
    {
        Zyroskop.Ready -= Steadied;
        lock (gate) { quit = true; Monitor.PulseAll(gate); }
        wake.Set();
        decoder.Join();
        painter.Join();
        old.ForEach(o => o.Dispose());
        chain.Dispose();
        Karta.Dispose();
    }
}
