namespace Zmora.Rdzen;

public enum FlawKind { Missing, Black, Cut, Rough, Loud, Small, Covered }
/// At: where to look on the axis.
public sealed record Flaw(FlawKind Kind, string Text, double? At = null);

/// Looks for mistakes in a montage before it is written. It only tells, it never changes anything or stops the export. The rules are those of Kontrola.swift.
/// Cuts: ends of music that stops in the middle of a bar. Rough: recordings that were too loud for their microphone.
public sealed record Checkup(Loud Sound, IReadOnlyList<double> Cuts, IReadOnlyList<(Guid Clip, double At)> Rough, IReadOnlyList<(double From, double To)> Black)
{
    const double Enlarged = 1.6;

    /// Moments worth a look: regular ones, and both sides of every cut, where single black frames hide.
    public static List<double> Moments(Montage m)
    {
        double all = m.Length, frame = 1.0 / m.Fps;
        if (all <= frame) return [];
        // The finished film has only whole frames, so these are the ones to look at.
        double Next(double t) => Math.Ceiling(t / frame - 0.001) * frame;
        List<double> at = [0, Next(all) - frame];
        void Edge(double t) => at.AddRange([Next(t) - frame, Next(t)]);
        for (var i = 1; i < m.Clips.Count; i++) Edge(m.Start(i));
        foreach (var l in m.Layers) if (!l.Sound && !l.Off && m.Visible(l) is { } v) { Edge(v.At); Edge(v.At + v.Clip.Length); }
        var step = Math.Max(0.5, all / Math.Max(40, 240 - at.Count));
        for (var t = step; t < all - frame; t += step) at.Add(Next(t));
        List<double> o = [];
        foreach (var t in at.Order()) if (t >= 0 && t < all - 0.001 && (o.Count == 0 || t - o[^1] > frame / 2)) o.Add(t);
        return o;
    }

    /// Black on purpose: a transition through black.
    internal static bool Meant(double t, Montage m) => Enumerable.Range(0, m.Clips.Count).Any(i => m.Joint(i) is { Kind: Pass.Black } j && Math.Abs(t - m.Start(i)) <= j.Length / 2 + 0.02);

    public static Checkup Run(Montage m, CancellationToken stop = default, Action<double>? progress = null)
    {
        var sound = Loud.Hear(m, 0, m.Length, stop, v => progress?.Invoke(v * 0.3));
        List<double> cuts = [];
        List<(Guid, double)> rough = [];
        static double Loudest(Media f, double a, double b) => Fale.Whole(f) is var p && Math.Min(p.Length, (int)(b * Fale.Rate)) is var y && Math.Clamp((int)(a * Fale.Rate), 0, y) is var x && x < y ? p[x..y].Max() : 0;
        var layers = m.Layers.Where(l => !l.Off && !l.Guide && !l.Clip.Muted && l.Clip.Media is { HasAudio: true, Missing: false }).Select(l => (l, v: m.Visible(l))).Where(x => x.v != null).Select(x => (x.l, x.v!.Value.At, x.v.Value.Clip)).ToList();
        foreach (var (l, at, c) in layers)
            if (l.Sound && m.IsMusic(l) && l.Clip.FadeOut < 0.05 && c.FadeOut < 0.05 && at + c.Length < m.Length - 0.3 && c.Media.Duration > c.End + 0.1 && Loudest(c.Media, c.End - 0.1, c.End) * c.Volume > 0.1) cuts.Add(at + c.Length);
        var heard = (m.Silent ? [] : m.Clips.Select((c, i) => (At: m.Start(i), Clip: c))).Concat(layers.Where(x => !x.l.Sound || !m.IsMusic(x.l)).Select(x => (x.At, x.Clip)));
        foreach (var (at, c) in heard)
        {
            if (c.Muted || c.Volume <= 0.01 || !c.Media.HasAudio || c.Media.Missing) continue;
            stop.ThrowIfCancellationRequested();
            var p = Fale.Whole(c.Media);
            List<int> full = [.. Enumerable.Range(0, p.Length).Where(i => i >= (int)(c.Start * Fale.Rate) && i < (int)(c.End * Fale.Rate) && p[i] >= 0.998f)];
            // One full peak means nothing. Three within a second are heard as a crackle.
            for (var k = 0; k + 2 < full.Count; k++)
                if (full[k + 2] - full[k] < Fale.Rate) { rough.Add((c.Id, at + c.Moment(Math.Clamp((double)full[k] / Fale.Rate, c.Start, c.End)))); break; }
        }
        using var eye = new Oko();
        return new(sound, cuts, rough, eye.Black(m, Moments(m), stop, v => progress?.Invoke(0.3 + 0.7 * v)));
    }

    static string Short(double t) => $"{(int)t / 60}:{Mowa.Comma(t % 60, "00.0")}";

    public List<Flaw> Flaws(Montage m, bool even)
    {
        List<Flaw> all = [];
        foreach (var (a, b) in Black.Take(5)) all.Add(new(FlawKind.Black, b > a ? Tr($"Czarny obraz od {Short(a)} do {Short(b)}.") : Tr($"Czarna klatka w {Short(a)}."), a));
        if (Black.Count > 5) all.Add(new(FlawKind.Black, Tr($"Czarny obraz jest jeszcze w {Black.Count - 5} miejscach."), Black[5].From));
        if (Sound.Tail > 0.05) all.Add(new(FlawKind.Cut, Tr("Dźwięk urywa się na końcu filmu. Pomoże „Zanikanie” w ostatnim ujęciu i w muzyce."), Math.Max(0, m.Length - 2)));
        foreach (var t in Cuts.Take(3)) all.Add(new(FlawKind.Cut, Tr($"Muzyka urywa się w {Short(t)}. Pomoże „Zanikanie” tego dźwięku."), Math.Max(0, t - 2)));
        foreach (var (id, at) in Rough.Take(4)) all.Add(new(FlawKind.Rough, Tr($"Dźwięk nagrany za głośno w {(m.Index(id) is >= 0 and var i ? Tr($"ujęciu {i + 1}") : Tr("dodanym nagraniu"))}, od {Short(at)}. Trzasków z nagrania Zmora nie usunie."), at));
        // With even loudness the peaks are lowered cleanly, so then nothing breaks.
        if (!even && Sound.Over.Count > 0) all.Add(new(FlawKind.Loud, Tr($"Dźwięki razem są za głośne i będą trzeszczeć od {Short(Sound.Over[0])}. Włącz równą głośność albo coś ścisz."), Sound.Over[0]));
        return all;
    }

    /// What is known at once. large: the finished picture is twice as big.
    public static List<Flaw> Quick(Montage m, bool large)
    {
        List<Flaw> all = [];
        var clips = m.Clips.Concat(m.Layers.Select(l => l.Clip)).ToList();
        var tables = clips.SelectMany(c => new[] { c.Grade, c.GradeEnd }).OfType<Grade>().SelectMany(g => new[] { g.LutPath, g.InputLutPath }).OfType<string>().Where(p => !File.Exists(p));
        foreach (var p in clips.Where(c => c.Media.Missing).Select(c => c.Media.Path).Concat(tables).Distinct().Order()) all.Add(new(FlawKind.Missing, Tr($"Brakuje pliku {p.Split('/', '\\')[^1]}.")));
        List<(string Name, double Times, double At)> big = [];
        void Measure(Clip c, string name, double at)
        {
            if (c.Media.Width <= 0) return;
            var s = m.SlotOf(c.Id);
            var k = new[] { c.Frame(s), c.Ends.GetValueOrDefault(s.Key) }.OfType<Framing>().Max(f => f.Place(c.Media.Width, c.Media.Height, s.Rect.Width, s.Rect.Height).Width / c.Media.Width) * (large ? 2 : 1);
            if (k >= Enlarged) big.Add((name, k, at));
        }
        for (var i = 0; i < m.Clips.Count; i++) Measure(m.Clips[i], $"{i + 1}", m.Start(i));
        foreach (var l in m.Layers) if (!l.Sound && !l.Off && m.Visible(l) is { } v) Measure(v.Clip, Tr($"przebitka w {Short(v.At)}"), v.At);
        if (big.Count > 0) all.Add(new(FlawKind.Small, Tr($"Obraz jest mocno powiększony, do {Mowa.Comma(big.Max(b => b.Times), "0.0")}×, i może być nieostry. Ujęcia: {string.Join(", ", big.Take(6).Select(b => b.Name))}{(big.Count > 6 ? Tr($" i {big.Count - 6} innych") : "")}."), big[0].At));
        if (m.Shape == Shape.Tall)
            foreach (var t in m.Titles) if (m.Shown(t) is { } s && Covered(t)) all.Add(new(FlawKind.Covered, Tr($"Przyciski Instagrama mogą zasłonić napis „{Mowa.Cut(t.Line, 24)}”."), s.From));
        return all;
    }

    /// Where Instagram draws over an upright film: the top, the description at the bottom, and the buttons on the right.
    public static bool Covered(Title t)
    {
        using var words = new Pismo(null!);     // only measures
        var (w, h) = Montage.Size(Shape.Tall);
        var (layout, r, _) = words.Layout(t, w, h);
        layout.Dispose();
        return new[] { new Box(0, 0, w, h * 0.13), new(0, h * 0.82, w, h * 0.18), new(w * 0.87, h * 0.55, w * 0.13, h * 0.45) }
            .Any(a => Math.Min(a.Right, r.X + r.Width) - Math.Max(a.X, r.X) > 2 && Math.Min(a.Bottom, r.Y + r.Height) - Math.Max(a.Y, r.Y) > 2);
    }
}
