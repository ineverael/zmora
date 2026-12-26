namespace Zmora.Rdzen;

/// One beat on the axis.
public readonly record struct Mark(double T, bool Strong);

/// A beat tapped by the user. With a path it is a moment of that sound's file, without one a moment of the film.
public sealed record Tap(double T, bool Strong = false, string? Path = null)
{
    public const int Most = 4000;

    /// Even beats nearest to the tapped ones. Nothing when they follow no steady tempo.
    public static (List<Tap> Taps, double Bpm)? Even(IEnumerable<Tap> all)
    {
        var s = all.OrderBy(t => t.T).ToList();
        if (s.Count < 4) return null;
        var gaps = s.Zip(s.Skip(1), (a, b) => b.T - a.T).ToList();
        var step = Beats.Middle(gaps);
        if (step <= 0.15) return null;
        var from = s[0].T;
        List<int> places = [];
        for (var round = 0; round < 4; round++)
        {
            // Counted from the beat before, so a small error of the tempo does not add up.
            places = [0];
            foreach (var g in gaps) places.Add(places[^1] + Math.Max(0, (int)Math.Round(g / step, MidpointRounding.AwayFromZero)));
            double mx = places.Average(), my = s.Average(t => t.T), down = places.Sum(p => (p - mx) * (p - mx));
            if (down <= 0) return null;
            step = places.Zip(s, (p, t) => (p - mx) * (t.T - my)).Sum() / down;
            from = my - step * mx;
        }
        // Most taps have to be one beat apart, or any chance rhythm would fit some very quick tempo.
        if (step <= 0.15 || gaps.Count(g => Math.Abs(g - step) < 0.25 * step) * 2 <= gaps.Count) return null;
        if (Beats.Middle(places.Zip(s, (p, t) => Math.Abs(from + p * step - t.T))) >= 0.25 * step) return null;
        List<Tap> even = [];
        foreach (var (p, t) in places.Zip(s))
        {
            var n = t with { T = Math.Max(0, from + p * step) };
            if (even.Count > 0 && Math.Abs(even[^1].T - n.T) < 0.001) even[^1] = even[^1] with { Strong = even[^1].Strong || n.Strong };
            else even.Add(n);
        }
        return (even, 60 / step);
    }
}

/// Steady tempo, when there is no music file at all. From: the first strong beat. Click: heard in the preview, never in the finished film.
public sealed record Metro(double Bpm = 120, double From = 0, int Bar = 4, bool Click = true)
{
    public bool Valid => Bpm is >= 40 and <= 240 && From is >= 0 and <= 3600 && Bar is >= 1 and <= 12;
    public List<Mark> Beats(double length)
    {
        List<Mark> all = [];
        double step = 60 / Bpm;
        for (var i = -(int)Math.Floor(From / step) - 1; all.Count < 20000 && From + i * step < length; i++)
            if (From + i * step is var t && t >= -0.0001) all.Add(new(Math.Max(0, t), (i % Bar + Bar) % Bar == 0));
        return all;
    }
}

/// The rhythm of a song that was played into the microphone. The recording itself never goes to the film.
public sealed record Heard(IReadOnlyList<Mark> Beats, double Step, int Bar, double? Began, double Sure)
{
    public const double Least = 8, Most = 90;
    public double Bpm => 60 / Step;

    /// sound: one channel at 22050 Hz.
    public static Heard Read(ReadOnlySpan<float> sound)
    {
        var length = sound.Length / Rdzen.Beats.Hz;
        if (length < Least) throw new Failure(Tr($"Nagranie jest za krótkie. Potrzeba co najmniej {Least} sekund muzyki."));
        var piece = (int)(Rdzen.Beats.Hz * 0.02);
        List<double> loud = [];
        for (var i = 0; i < sound.Length; i += piece)
        {
            var sum = 0.0;
            var part = sound.Slice(i, Math.Min(piece, sound.Length - i));
            foreach (var v in part) sum += v * v;
            loud.Add(Math.Sqrt(sum / part.Length));
        }
        if (loud.Max() <= 0.002) throw new Failure(Tr("Mikrofon prawie nic nie usłyszał. Przysuń telefon i pogłośnij muzykę."));
        var began = Onset(loud);
        var r = new Beats.Reader();
        r.Add(sound);
        var f = Rdzen.Beats.Find(r.Finish(), began ?? 0, length);
        if (f.Reason != null || f.Hits.Count < 6) throw new Failure(Tr("Nie słychać równego rytmu. Przysuń telefon, pogłośnij muzykę albo wystukaj rytm."));
        var step = Rdzen.Beats.Middle(f.Hits.Zip(f.Hits.Skip(1), (a, b) => b - a));
        var bars = f.Bars.Zip(f.Bars.Skip(1), (a, b) => Math.Round((b - a) / step)).ToList();
        var span = f.Hits[^1] - f.Hits[0];
        return new([.. f.Hits.Select(b => new Mark(b, f.Bars.Contains(b)))], span / Math.Max(1, Math.Round(span / step)), bars.Count == 0 ? 4 : Math.Clamp((int)Rdzen.Beats.Middle(bars), 1, 12), began, f.Sure);
    }

    /// A quiet room first, then music. Nothing when the music was there from the beginning.
    static double? Onset(List<double> v)
    {
        const int near = 15;
        var mean = v.Select((_, i) => v.Skip(i).Take(near).Average()).ToList();
        var edge = mean.Order().ElementAt(mean.Count * 3 / 4) * 0.35;
        var i = mean.FindIndex(m => m >= edge);
        if (mean[0] >= edge * 0.7 || i < 0) return null;
        // The exact place: the first loud piece in that window.
        var k = v.FindIndex(i, Math.Min(near, v.Count - i), x => x >= edge);
        if (k < 0) k = i;
        return k < 13 ? null : k * 0.02;
    }
}

/// How often the picture changes. Ends: clips stay whole, only their ends move to a beat.
public enum CutPace { Ends, Calm, Even, Quick }

/// Rhythm on the axis. The rules are those of Takt, Ciecia and Posluchaj.swift.
public sealed partial record Montage
{
    public IReadOnlyList<Tap> Taps { get; init; } = [];
    public Metro? Metro { get; init; }

    /// Beats of one sound at their place in its visible part.
    public static IEnumerable<Mark> Beating(Clip c, Beats.Found f) => f.Hits.Where(b => b >= c.Start && b < c.End).Select(b => new Mark(c.Moment(b), f.Bars.Contains(b)));

    /// The sound that is tapped to: music lying under a moment, or the first one.
    public Layer? Song(double? t = null)
    {
        var all = Layers.Where(IsMusic).ToList();
        return all.FirstOrDefault(l => t is { } x && Visible(l) is { } v && x >= v.At && x < v.At + v.Clip.Length) ?? all.MinBy(Origin);
    }

    /// Tapped beats at their places on the axis.
    public List<Mark> Tapped
    {
        get
        {
            if (Taps.Count == 0) return [];
            var all = Taps.Where(t => t.Path == null && t.T < Length).Select(t => new Mark(t.T, t.Strong)).ToList();
            foreach (var l in Layers.Where(l => l.Sound))
                if (Visible(l) is { } v) all.AddRange(Taps.Where(t => t.Path == l.Clip.Media.Path && t.T >= v.Clip.Start && t.T < v.Clip.End).Select(t => new Mark(v.At + v.Clip.Moment(t.T), t.Strong)));
            return [.. all.OrderBy(m => m.T)];
        }
    }
    /// Tapped beats and the steady tempo, for drawing and for cuts that jump to them.
    public List<Mark> Rhythm => [.. Tapped.Concat(Metro?.Beats(Length) ?? []).OrderBy(m => m.T)];

    /// All beats that edges hold to. found: what was measured in music, by its path.
    public List<double> Held(IReadOnlyDictionary<string, Beats.Found> found) =>
        [.. Rhythm.Concat(Layers.Where(l => IsMusic(l) && Taps.All(t => t.Path != l.Clip.Media.Path)).SelectMany(l => Measured(l, found))).Select(m => m.T)];
    IEnumerable<Mark> Measured(Layer l, IReadOnlyDictionary<string, Beats.Found> found) =>
        found.TryGetValue(l.Clip.Media.Path, out var f) && Visible(l) is { } v ? Beating(v.Clip, f).Select(m => m with { T = v.At + m.T }) : [];

    /// A tap with the path already known keeps it.
    public Montage Tap(Tap t)
    {
        if (t.Path == null && Song(t.T) is { } l && Visible(l) is { } v && t.T >= v.At && t.T < v.At + v.Clip.Length) t = new(v.Clip.Source(t.T - v.At), t.Strong, l.Clip.Media.Path);
        // Two taps closer than any music are one.
        if (Taps.FirstOrDefault(x => x.Path == t.Path && Math.Abs(x.T - t.T) < 0.09) is { } same) return this with { Taps = [.. Taps.Select(x => x == same ? x with { Strong = x.Strong || t.Strong } : x)] };
        return Taps.Count >= Rdzen.Tap.Most ? this : this with { Taps = [.. Taps.Append(t).OrderBy(x => x.T)] };
    }

    /// Aligns each sound's taps on its own. Says the tempo, or nothing when they were too uneven.
    public Montage EvenTaps(out double? bpm)
    {
        bpm = null;
        List<Tap> all = [];
        foreach (var g in Taps.GroupBy(t => t.Path))
            if (Rdzen.Tap.Even(g) is { } e) { all.AddRange(e.Taps); bpm = e.Bpm; } else all.AddRange(g);
        return bpm == null ? this : this with { Taps = [.. all.OrderBy(t => t.T)] };
    }

    /// Which second of the song has to be set in Instagram, so that it fits the film.
    public double? SongStart => Layers.Where(l => l.Guide).MinBy(Origin) is { } l && Visible(l) is { At: < 0.05 } v ? v.Clip.Start : null;

    /// Puts the heard rhythm on the film as tapped beats. The song starts at t. When nobody heard its start, the first strong beat falls there.
    /// The rhythm goes on evenly to the end of the film. count: how many beats there are.
    public Montage Hear(Heard h, double t, out int count)
    {
        count = 0;
        if (h.Beats.Count == 0 || h.Step <= 0.2) return this;
        var zero = h.Began ?? h.Beats.FirstOrDefault(b => b.Strong, h.Beats[0]).T;
        var all = h.Beats.Select(b => b with { T = t + b.T - zero }).ToList();
        int strong = all.FindLastIndex(b => b.Strong), since = strong < 0 ? 0 : all.Count - 1 - strong;
        var last = all[^1].T;
        if (Length > 0) for (var k = 1; last + k * h.Step < Length && all.Count < Rdzen.Tap.Most; k++) all.Add(new(last + k * h.Step, (since + k) % h.Bar == 0));
        all = [.. all.Where(b => b.T >= t - 0.001 && (Length == 0 || b.T < Length))];
        count = all.Count;
        // It takes the place of the rhythm of the film. Beats of a music file stay.
        return this with { Metro = null, Taps = [.. Taps.Where(x => x.Path != null).Concat(all.Select(b => new Tap(Math.Max(0, b.T), b.Strong))).OrderBy(x => x.T).Take(Rdzen.Tap.Most)] };
    }

    // MARK: cuts on the beats

    /// Beats of the whole film with their strength: tapped, heard or steady ones first, else the ones measured in music.
    public List<Mark> Pulse(IReadOnlyDictionary<string, Beats.Found> found)
    {
        var all = Rhythm;
        if (all.Count == 0) all = [.. Layers.Where(l => IsMusic(l) && !l.Off).SelectMany(l => Measured(l, found)).OrderBy(m => m.T)];
        List<Mark> one = [];
        foreach (var m in all)
            if (one.Count == 0 || m.T - one[^1].T >= 0.09) one.Add(m);
            else if (m.Strong) one[^1] = one[^1] with { Strong = true };
        // Somebody who taps every beat the same still means bars of four.
        return one.Count(m => m.Strong) * 12 < one.Count ? [.. one.Select((m, i) => new Mark(m.T, i % 4 == 0))] : one;
    }

    /// Many short clips are a montage already. A few long ones wait for cuts.
    public CutPace PaceFor(List<Mark> pulse)
    {
        var bars = pulse.Where(m => m.Strong).Select(m => m.T).ToList();
        if (bars.Count < 2 || Clips.Count <= 2) return CutPace.Even;
        return Beats.Middle(Clips.Select(c => c.Length)) <= 3 * Beats.Middle(bars.Zip(bars.Skip(1), (a, b) => b - a)) ? CutPace.Ends : CutPace.Even;
    }

    /// Parts to leave out, clip by clip, so that every cut falls on a beat. Each clip opens and closes with its own opening and end.
    internal List<(int Clip, double From, double To)> CutsTo(List<Mark> pulse, CutPace pace)
    {
        if (pulse.Count < 2) return [];
        double step = Beats.Middle(pulse.Zip(pulse.Skip(1), (a, b) => b.T - a.T)), now = 0;
        // Where a picture that begins at t gives way to the next one.
        double? Next(double t)
        {
            var (strong, least) = pace switch { CutPace.Quick => (false, Math.Max(0.4, step * 1.5)), CutPace.Even => (true, Math.Max(0.6, step * 2.5)), CutPace.Calm => (true, Math.Max(1.2, step * 5.5)), _ => (true, double.PositiveInfinity) };
            foreach (var m in pulse) if ((m.Strong || !strong) && m.T - t >= least) return m.T;
            return null;
        }
        List<(int, double, double)> all = [];
        for (var i = 0; i < Clips.Count; i++)
        {
            double length = Clips[i].Length, at = Start(i), least = Math.Max(0.4, step * 0.9);
            List<(double From, double To)> gone = [];
            // Pictures on beats, as long as about six tenths of the clip lasts.
            List<double> ends = [now];
            while (ends.Count < 400 && Next(ends[^1]) is { } n && (n - now <= length * 0.6 || ends.Count == 1) && n - now <= length) ends.Add(n);
            var some = ends.Count - 1;
            if (some > 1)
            {
                double skip = (length - (ends[^1] - now)) / (some - 1), p = 0;
                for (var k = 0; k < some; k++)
                {
                    var e = p + ends[k + 1] - ends[k];
                    if (k < some - 1) gone.Add((e, e + skip));
                    p = e + skip;
                }
            }
            else
            {
                // One picture: up to the last strong beat, unless too much would be lost.
                var fit = pulse.Where(m => m.T - now >= least && m.T - now <= length + 0.0005).ToList();
                double? bar = fit.Where(m => m.Strong).Select(m => (double?)(m.T - now)).LastOrDefault(), any = fit.Count > 0 ? fit[^1].T - now : null;
                if ((bar >= length * (pace == CutPace.Ends ? 0.8 : 0.6) ? bar : any) is { } e && length - e >= 0.05) gone.Add((e, length));
            }
            // An overlay lies over its picture, so nothing goes from under it.
            if (Layers.Any(l => !l.Sound && Visible(l) is { } v && gone.Any(g => v.At < at + g.To - 0.001 && v.At + v.Clip.Length > at + g.From + 0.001))) gone = [];
            all.AddRange(gone.Select(g => (i, g.From, g.To)));
            now += length - gone.Sum(g => g.To - g.From);
        }
        return all;
    }

    /// Cuts laid on the beats without any assistant: it only leaves out parts of clips, and the user decides.
    public Proposal ToRhythm(List<Mark> pulse, CutPace pace)
    {
        if (Clips.Count == 0) throw new Failure(Tr("Najpierw dodaj ujęcia na oś."));
        if (pulse.Count <= 3) throw new Failure(Tr("Nie ma rytmu. Posłuchaj muzyki, wystukaj rytm albo włącz metronom."));
        var all = CutsTo(pulse, pace);
        if (all.Count == 0) throw new Failure(Tr("Cięcia już leżą na uderzeniach albo ujęcia są za krótkie."));
        if (all.Count > 200) throw new Failure(Tr("Wyszłoby ponad 200 cięć. Wybierz spokojniejsze tempo."));
        return new(Tr("Cięcia do rytmu"), pace == CutPace.Ends ? Tr("Końce ujęć przesuwają się na uderzenia muzyki. Reszta zostaje.") : Tr("Długie ujęcia skracają się w środku, a każde cięcie wypada na uderzeniu muzyki."),
            [.. all.Select(x => new RemoveChange(Numbers[Clips[x.Clip].Id], x.From, x.To))], new(this, null, new HashSet<string>()));
    }
}
