using Vortice.Direct3D11;
using Vortice.DXGI;

namespace Zmora.Rdzen;

/// Small pictures of films for the library and the axis. A thread and a card device of its own, so the preview is not disturbed.
public sealed partial class Miniatury : IDisposable
{
    public sealed record Small(int Width, int Height, byte[] Bgra);
    const int Most = 400;

    readonly object gate = new();
    // The newest wish goes first: it is what the user looks at now.
    readonly List<(Media Film, double Time, int High, Action<Small?> Done)> asked = [];
    readonly Thread thread;
    bool quit;

    public Miniatury()
    {
        thread = new(Work) { IsBackground = true, Name = "Zmora.miniatury", Priority = ThreadPriority.BelowNormal };
        thread.Start();
    }

    /// The picture nearest before this moment that can be shown quickly. The answer comes on another thread.
    public void Ask(Media film, double time, int high, Action<Small?> done)
    {
        lock (gate)
        {
            asked.Add((film, time, high, done));
            if (asked.Count > Most) { asked[0].Done(null); asked.RemoveAt(0); }
            Monitor.Pulse(gate);
        }
    }

    void Work()
    {
        Karta? karta = null;
        Nagranie? film = null;
        ID3D11ShaderResourceView? cube = null;
        try
        {
            while (true)
            {
                (Media Film, double Time, int High, Action<Small?> Done) next = default!;
                Action<Karta>? offer = null;
                lock (gate)
                {
                    while (!quit && asked.Count == 0 && offers.Count == 0) Monitor.Wait(gate);
                    if (quit) return;
                    if (asked.Count == 0) offer = offers.Pop();
                    else { next = asked[^1]; asked.RemoveAt(asked.Count - 1); }
                }
                if (offer != null)
                {
                    try { offer(karta ??= new()); }
                    catch (Exception e) when (e is Failure or SharpGen.Runtime.SharpGenException) { }
                    continue;
                }
                Small? made = null;
                try
                {
                    karta ??= new();
                    if (film?.Media.Path != next.Film!.Path)
                    {
                        film?.Dispose();
                        cube?.Dispose();
                        (film, cube) = (null, null);
                        film = new(karta, next.Film.Path);
                        var g = new Grader(new(), film.Media.Transfer);
                        if (!g.Empty) cube = karta.Cube(g.Cube());
                    }
                    film.Seek(next.Time);
                    // The key picture itself is good enough.
                    film.SkipUntil = 0;
                    using var p = film.Next();
                    made = Shrink(karta, p, film.Media, cube, next.High);
                }
                // A film that cannot be read has no miniature. The preview tells the reason.
                catch (Exception e) when (e is Failure or SharpGen.Runtime.SharpGenException) { film?.Dispose(); film = null; }
                next.Done!(made);
            }
        }
        finally { show?.Dispose(); cube?.Dispose(); film?.Dispose(); karta?.Dispose(); }
    }

    static Small Shrink(Karta karta, Picture? p, Media m, ID3D11ShaderResourceView? cube, int h)
    {
        var w = Math.Clamp(h * m.Width / m.Height, 16, 640);
        return new(w, h, Read(karta, w, h, view => karta.Draw(p, m, cube, view, w, h)));
    }

    public void Dispose()
    {
        lock (gate) { quit = true; Monitor.Pulse(gate); }
        thread.Join();
    }
}

/// Loudness of whole recordings, drawn under clips. Read once, in the background, one file after another.
public static class Fale
{
    public const int Rate = 50;
    static readonly Dictionary<string, float[]> known = [];
    static readonly Dictionary<string, List<Action>> waiting = [];
    static readonly SemaphoreSlim one = new(1);

    /// Peaks, 50 in a second, or nothing yet. Then the answer is told later.
    public static float[]? Take(Media m, Action ready)
    {
        lock (known)
        {
            if (known.TryGetValue(m.Path, out var there)) return there;
            if (!m.HasAudio || m.Missing) return null;
            if (waiting.TryGetValue(m.Path, out var others)) { others.Add(ready); return null; }
            waiting[m.Path] = [ready];
        }
        Task.Run(async () =>
        {
            await one.WaitAsync();
            try
            {
                var all = Read(m);
                List<Action> told;
                lock (known)
                {
                    known[m.Path] = all;
                    waiting.Remove(m.Path, out told!);
                }
                foreach (var t in told) t();
            }
            // Without its drawing a sound is still a sound, and the file is not tried again.
            catch (Failure) { }
            finally { one.Release(); }
        });
        return null;
    }

    /// The same, but waits.
    internal static float[] Whole(Media m)
    {
        lock (known) if (known.TryGetValue(m.Path, out var there)) return there;
        var all = Read(m);
        lock (known) return known[m.Path] = all;
    }

    internal static float[] Read(Media m)
    {
        var peaks = new float[Math.Max(1, (int)Math.Ceiling(m.Duration * Rate))];
        var piece = new float[Sciezka.Rate / Rate * 2];
        using var s = new Sciezka(m, 0);
        for (var i = 0; i < peaks.Length; i++)
        {
            s.Read(piece);
            foreach (var v in piece) peaks[i] = Math.Max(peaks[i], Math.Abs(v));
        }
        return peaks;
    }
}
