namespace Zmora.Rdzen;

/// A clip as it plays: from when to when on the axis, and the moment of the axis at which its own time begins.
sealed record Piece(Clip Clip, double From, double To, double At)
{
    /// Straight on from the piece before it, so the film simply plays on.
    public bool Follows { get; init; }
    /// What is read: the recording, or a file made from it. Calm: it is steadied already.
    public Media File { get; init; } = Clip.Media;
    public bool Calm { get; init; }
    public double Source(double t) => Math.Clamp(Clip.Source(t - At), 0, Clip.Media.Duration);
    public double Moment(double source) => At + Clip.Moment(source);

    /// Every picture of the montage, laid on as few tracks as it needs. A dissolve needs a second one, and so does whatever lies over something.
    /// preview: files that are good only for the preview may be read too.
    public static List<List<Piece>> Tracks(Montage m, bool preview = false)
    {
        List<List<Piece>> main = [], over = [];
        void Lay(List<List<Piece>> all, Piece p)
        {
            var track = all.Find(t => t[^1].To <= p.From + 1e-6);
            if (track == null) all.Add(track = []);
            track.Add(p);
        }
        double at = 0;
        List<Piece>? before = null;
        Piece? last = null;
        for (var i = 0; i < m.Clips.Count; i++)
        {
            var c = m.Clips[i];
            double Half(int k) => m.Joint(k) is { Crosses: true } j ? j.Length / 2 : 0;
            var p = new Piece(c, at - Half(i), at + c.Length + Half(i + 1), at) { Follows = m.Continues(i) };
            p = Podklad.Read(m, p, preview);
            // Two parts of one recording may be read from two files.
            if (p.Follows && last?.File.Path != p.File.Path) p = p with { Follows = false };
            last = p;
            if (p.Follows && before != null) before.Add(p);
            else if (!m.Hidden) { Lay(main, p); before = main.Find(x => x[^1] == p); }
            at += c.Length;
        }
        foreach (var l in m.Layers.Where(l => !l.Sound && !l.Off))
            if (m.Visible(l) is { } v) Lay(over, Podklad.Read(m, new(l.Clip, v.At, v.At + v.Clip.Length, m.Origin(l)), preview));
        return [.. main, .. over];
    }
}

/// Pictures of one track in the order of the axis. The film of the next piece is opened before its turn.
sealed class Rolka(Karta karta, int fps) : IDisposable
{
    public IReadOnlyList<Piece> Pieces { get; private set; } = [];
    public bool OnCard { get; private set; }
    /// Pictures left out because their moment had passed.
    public int Lost { get; private set; }
    int index, rate = fps;
    double last;                // the axis moment of the newest picture
    Nagranie? film;
    // The decoder that has just been left. Giving out its memory stops the card for a moment, so a film that comes back takes it again.
    Nagranie? spare;
    // The next piece is prepared before its cut comes, because that takes longer than the pictures waiting in the queue.
    // shortcut: a film not used so far still stops the card for about 0.1 s in 4K. Share decoders between films of the same kind when such cuts must be clean.
    Task<(Nagranie Film, Picture? First)>? coming;

    void Retire()
    {
        if (film == null) return;
        spare?.Dispose();
        spare = film;
        film = null;
    }

    Nagranie? Take(string path)
    {
        if (spare?.Media.Path != path) return null;
        var f = spare;
        spare = null;
        return f;
    }

    Task<(Nagranie, Picture?)> Open(Piece p)
    {
        var ready = Take(p.File.Path);
        var old = spare;
        spare = null;
        return Task.Run(() =>
        {
            old?.Dispose();
            var f = ready ?? new Nagranie(karta, p.File);
            try { f.Seek(p.Source(p.From)); return (f, f.Next()); }
            catch { f.Dispose(); throw; }
        });
    }

    void Forget()
    {
        try { if (coming?.Result is { } c) { c.First?.Dispose(); spare?.Dispose(); spare = c.Film; } }
        catch (AggregateException) { }      // told only when the film is really needed
        coming = null;
    }

    /// The next piece that does not simply go on from the one before it.
    int Jump()
    {
        var i = index + 1;
        while (i < Pieces.Count && Pieces[i].Follows) i++;
        return i;
    }

    public bool CanPrepare => coming == null && film != null && Jump() < Pieces.Count;
    public void Prepare() { if (CanPrepare) coming = Open(Pieces[Jump()]); }

    public void Seek(IReadOnlyList<Piece> pieces, int fps, double t)
    {
        Forget();
        (Pieces, rate) = (pieces, fps);
        index = 0;
        while (index < pieces.Count && pieces[index].To <= t + 1e-6) index++;
        if (index == pieces.Count) return;
        var p = pieces[index];
        if (film?.Media.Path != p.File.Path)
        {
            var ready = Take(p.File.Path);
            Retire();
            film = ready ?? new(karta, p.File);
        }
        // The echo needs what was there a moment earlier.
        last = Math.Max(p.Clip.Echo > 0 ? t - 3 * Tor.Echo - 0.04 : t, p.From);
        fresh = true;
        film!.Seek(p.Source(last));
    }

    /// late: the moment of the axis that is already seen, when somebody watches.
    public Picture? Next(double late = 0)
    {
        while (index < Pieces.Count)
        {
            var now = Pieces[index];
            if (film == null)
            {
                var next = coming ?? Open(now);
                coming = null;
                (film, var first) = next.GetAwaiter().GetResult();
                (last, fresh) = (now.From, true);
                if (first != null) return Give(first, now);
                index++;
                if (index < Pieces.Count) Retire();
                continue;
            }
            // Pictures whose moment has already passed are not worth copying, and far behind it is quicker to jump.
            var before = film.Skipped;
            var hurry = late > now.From && late < now.To && late - 0.05 > last;
            if (hurry && late - last > 1 && now.Clip.Fastest > 1) film.Seek(now.Source(late + 0.1));
            else if (hurry) film.SkipUntil = Math.Max(film.SkipUntil, now.Source(late - 0.05));
            // A quickened film has more pictures than the montage can show, unless they melt into a motion blur.
            double most = rate * now.Clip.Samples(rate);
            if (!fresh && now.Clip.Fastest * now.File.Fps > most * 1.05) film.SkipUntil = Math.Max(film.SkipUntil, now.Source(Math.Max(now.From, (Math.Floor(last * most + 0.01) + 1) / most)));
            var p = film.Next();
            if (hurry) Lost += film.Skipped - before;
            if (p != null && now.Moment(p.Time) < now.To - 0.0005)
            {
                if (coming == null && Jump() is var far && far < Pieces.Count && Pieces[far].From - now.Moment(p.Time) < 2) Prepare();
                return Give(p, now);
            }
            index++;
            if (index == Pieces.Count) { p?.Dispose(); return null; }
            if (!Pieces[index].Follows) { p?.Dispose(); Retire(); continue; }
            if (p != null) return Give(p, Pieces[index]);
            // The film ended a little before its cut.
            film.Seek(Pieces[index].Source(Pieces[index].From));
        }
        return null;
    }

    bool fresh;                 // the next picture is the first one of its piece
    Picture Give(Picture p, Piece of)
    {
        OnCard = film!.OnCard;
        p.Piece = of;
        var at = of.Moment(p.Time);
        // The first picture stands from the beginning, also when the recording begins later than its dissolve.
        if (fresh) at = Math.Min(at, last);
        fresh = false;
        // A picture that began before the cut is shown from the cut on.
        last = p.Time = Math.Max(of.From, at);
        return p;
    }

    /// After a broken film. The next jump starts afresh.
    public void Drop()
    {
        film?.Dispose();
        film = null;
        index = Pieces.Count;
    }

    public void Dispose() { Forget(); film?.Dispose(); spare?.Dispose(); }
}

/// One track of pictures on its way to the screen or to a file: those that wait and the one that is seen.
sealed class Tor(Karta karta, int fps) : IDisposable
{
    public readonly Rolka Reel = new(karta, fps);
    public readonly Queue<Picture> Queue = new();
    public Picture? Shown;
    /// Pictures seen a moment ago, kept only for the echo.
    readonly List<Picture> past = [];
    /// How far back the echo looks, three times over.
    public const double Echo = 0.07;
    public bool Finished;
    /// The moment of the last picture that waits.
    public double Tail;

    public void Add(Picture? p)
    {
        if (p == null) { Finished = true; return; }
        Queue.Enqueue(p);
        Tail = p.Time;
    }

    /// Something of this track is seen at the moment.
    public bool Active(double t) => Reel.Pieces.Any(p => t >= p.From - 1e-6 && t < p.To - 1e-6);

    /// The newest picture whose moment has come is shown. Gives how many were taken.
    public int Advance(double t)
    {
        var taken = 0;
        while (Queue.TryPeek(out var p) && p.Time <= t + 0.002)
        {
            if (Shown?.Piece?.Clip.Echo > 0) past.Add(Shown); else Shown?.Dispose();
            Shown = Queue.Dequeue();
            taken++;
        }
        // The last one that is old enough still stands for its moment.
        while (past.Count > 1 && past[1].Time < t - 3 * Echo - 0.1) { past[0].Dispose(); past.RemoveAt(0); }
        return taken;
    }

    /// Nothing that was seen before a jump counts any more.
    public void Forget()
    {
        Shown?.Dispose();
        Shown = null;
        past.ForEach(p => p.Dispose());
        past.Clear();
    }

    /// Pictures of a clip for one frame: what is seen now, and what comes while the shutter is open.
    public bool Find(Clip c, double t, int fps, out Shots shots)
    {
        List<Picture> pictures = [], ghosts = [];
        shots = new(pictures, ghosts);
        if (Reel.Pieces.FirstOrDefault(p => p.Clip.Id == c.Id) is not { } mine) return false;
        // The last picture before a cut that goes straight on belongs to both sides.
        if (Shown?.Piece is not { } of || of.Clip.Id != c.Id && !(mine.Follows && of.Clip.Media.Path == c.Media.Path)) return true;
        pictures.Add(Shown);
        var n = c.Samples(fps);
        for (var i = 1; i < n; i++) pictures.Add(Queue.LastOrDefault(p => p.Time <= t + c.Blend / fps * i / n + 0.002 && p.Piece!.Clip.Id == of.Clip.Id) ?? Shown);
        // At the start of a clip there is nothing earlier, so the echo grows from nothing.
        if (c.Echo > 0)
            for (var k = 1; k <= 3; k++)
                if (t - mine.At - k * Echo is var then && then > -0.001 && past.Append(Shown).LastOrDefault(p => p.Time <= t - k * Echo + 0.002 && p.Piece!.Clip.Id == c.Id) is { } old) ghosts.Add(old);
        return true;
    }

    public static Shots Find(IEnumerable<Tor> all, Clip c, double t, int fps)
    {
        foreach (var x in all) if (x.Find(c, t, fps, out var found)) return found;
        return new([], []);
    }

    public void Dispose()
    {
        while (Queue.TryDequeue(out var p)) p.Dispose();
        Forget();
        Reel.Dispose();
    }
}
