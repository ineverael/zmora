namespace Zmora.Rdzen;

/// One thing that a proposal does, with its place on the axis as it is now. On: something that is already there, nothing for what is new.
public sealed record Planned(Planned.What Kind, Guid? On, Planned.Place Row, double From, double To, string Text)
{
    public enum What { Added, Changed, Removed }
    public enum Place { Clips, Over, Sound }
    static string Seconds(double t) => Mowa.Comma(t, "0.0") + " s";

    /// The rules are those of Roznice.swift.
    public static List<Planned> Between(Montage old, Montage now)
    {
        List<Planned> found = [];
        void Add(What k, Guid? on, Place row, double a, double b, string t) => found.Add(new(k, on, row, Math.Max(0, a), Math.Max(a, b), t));
        var mine = old.Clips.Select((c, i) => (c.Id, i)).ToDictionary(x => x.Id, x => x.i);
        // Every clip of the new montage and the clip it was cut from.
        List<int?> owner = [];
        int? last = null;
        foreach (var c in now.Clips)
        {
            if (mine.TryGetValue(c.Id, out var i)) last = i;
            else if (!(last is { } l && old.Clips[l] is var x && x.Media.Path == c.Media.Path && c.Start >= x.Start - 0.002 && c.End <= x.End + 0.002)) last = null;
            owner.Add(last);
        }
        // A moment of the new montage, told in the time of the old one.
        double Back(double t)
        {
            for (var k = 0; k < now.Clips.Count; k++)
            {
                var c = now.Clips[k];
                var a = now.Start(k);
                if (t >= a + c.Length + 0.0005) continue;
                if (owner[k] is { } i && old.Clips[i] is var x && x.Media.Path == c.Media.Path) return old.Start(i) + x.Moment(Math.Clamp(c.Source(Math.Clamp(t - a, 0, c.Length)), x.Start, x.End));
                return owner.Take(k).LastOrDefault(o => o != null) is { } b ? old.Start(b) + old.Clips[b].Length : 0;
            }
            return old.Length;
        }
        var order = now.Clips.Where(c => mine.ContainsKey(c.Id)).Select(c => mine[c.Id]).ToList();
        var moved = order.Zip(order.Order()).Where(p => p.First != p.Second).Select(p => p.First).ToHashSet();
        for (var i = 0; i < old.Clips.Count; i++)
        {
            var c = old.Clips[i];
            var at = old.Start(i);
            var here = Enumerable.Range(0, now.Clips.Count).Where(k => owner[k] == i).ToList();
            void Mark(What k, double a, double b, string t) => Add(k, c.Id, Place.Clips, at + a, at + b, t);
            if (here.Count == 0) { if (now.Layers.Any(l => l.Clip.Id == c.Id)) Mark(What.Changed, 0, c.Length, "Zmiana: ścieżka"); else Mark(What.Removed, 0, c.Length, "Usunięte ujęcie"); continue; }
            if (now.Clips[here[0]].Media.Path != c.Media.Path) { Mark(What.Changed, 0, c.Length, "Inny film w tym miejscu"); continue; }
            var edge = 0.0;
            foreach (var k in here)
            {
                var n = now.Clips[k];
                double a = Math.Clamp(c.Moment(Math.Clamp(n.Start, c.Start, c.End)), 0, c.Length), b = Math.Max(a, Math.Min(c.Length, c.Moment(Math.Clamp(n.End, c.Start, c.End))));
                if (a - edge > 0.01) Mark(What.Removed, edge, a, "Wycięte " + Seconds(a - edge));
                edge = b;
                var what = Words(c.Part(a, b), n, here.Count == 1 && a < 0.01 && c.Length - b < 0.01);
                if (moved.Contains(i)) what.Insert(0, "miejsce");
                if (what.Count > 0) Mark(What.Changed, a, b, "Zmiana: " + string.Join(", ", what));
            }
            if (c.Length - edge > 0.01) Mark(What.Removed, edge, c.Length, "Wycięte " + Seconds(c.Length - edge));
        }
        // New clips stand where they come in. At the end they get room of their own.
        var room = old.Length;
        for (var k = 0; k < now.Clips.Count; k++)
        {
            var c = now.Clips[k];
            if (owner[k] != null || old.Layers.Any(l => l.Clip.Id == c.Id)) continue;
            var text = "Nowe ujęcie " + Seconds(c.Length);
            if (owner.Skip(k).Any(o => o != null)) { var t = Back(now.Start(k) + 0.0001); Add(What.Added, null, Place.Over, t, t + c.Length, text); }
            else { Add(What.Added, null, Place.Clips, room, room + c.Length, text); room += c.Length; }
        }
        static bool Shares(Clip a, Clip b) => a.Media.Path == b.Media.Path && a.Start < b.End - 0.01 && b.Start < a.End - 0.01;
        foreach (var l in old.Layers)
        {
            if (old.Visible(l) is not { } v) continue;
            void Mark(What k, string t) => Add(k, l.Id, l.Sound ? Place.Sound : Place.Over, v.At, v.At + v.Clip.Length, t);
            if (now.Clips.Any(c => c.Id == l.Clip.Id)) { Mark(What.Changed, "Zmiana: ścieżka"); continue; }
            if (now.LayerOf(l.Id) is { } n)
            {
                if (n == l && Math.Abs(old.Origin(l) - Back(now.Origin(n))) <= 0.05) continue;
                var what = Words(l.Clip, n.Clip, true);
                if (Math.Abs(l.Clip.Start - n.Clip.Start) > 0.002 || Math.Abs(l.Clip.End - n.Clip.End) > 0.002) what.Add("długość");
                if (l.Duck != n.Duck) what.Add("ściszanie pod mową");
                if (l.Guide != n.Guide) what.Add("tylko do montażu");
                if (l.Off != n.Off || l.Locked != n.Locked || n.Row != null && old.Rows(l.Sound)[l.Id] != now.Rows(n.Sound)[n.Id]) what.Add("ścieżka");
                if (Math.Abs(old.Origin(l) - Back(now.Origin(n))) > 0.05 && (l.Anchor != n.Anchor || l.At != n.At)) what.Add("miejsce");
                if (what.Count > 0) Mark(What.Changed, "Zmiana: " + string.Join(", ", what));
            }
            else if (!now.Layers.Any(x => x.Sound == l.Sound && Shares(x.Clip, l.Clip))) Mark(What.Removed, (l.Sound ? "Dźwięk" : "Przebitka") + " do usunięcia");
        }
        foreach (var l in now.Layers)
        {
            if (mine.ContainsKey(l.Clip.Id) || old.Layers.Any(x => x.Id == l.Id || x.Sound == l.Sound && x.Pane == l.Pane && Shares(x.Clip, l.Clip)) || now.Visible(l) is not { } v) continue;
            var a = Back(v.At);
            Add(What.Added, null, l.Sound ? Place.Sound : Place.Over, a, Math.Max(a + 0.1, Back(v.At + v.Clip.Length)), l.Sound ? now.IsMusic(l) ? "Nowa muzyka" : "Nowy dźwięk" : l.Pane == null ? "Nowa przebitka" : "Podział ekranu");
        }
        void Pinned(Guid id, (double From, double To)? was, (double From, double To)? next, bool same, string word)
        {
            if (was is { } o)
            {
                if (next == null) Add(What.Removed, id, Place.Over, o.From, o.To, word + " do usunięcia");
                else if (!same) Add(What.Changed, id, Place.Over, o.From, o.To, "Zmiana: " + word.ToLowerInvariant());
            }
            else if (next is { } n) { var a = Back(n.From); Add(What.Added, null, Place.Over, a, Math.Max(a + 0.1, Back(n.To)), word); }
        }
        foreach (var t in old.Titles) { var n = now.Titles.FirstOrDefault(x => x.Id == t.Id); Pinned(t.Id, old.Shown(t), n == null ? null : now.Shown(n), n == t, "Napis"); }
        foreach (var t in now.Titles.Where(t => old.Titles.All(x => x.Id != t.Id))) Pinned(t.Id, null, now.Shown(t), false, $"Napis „{Mowa.Cut(t.Line, 30)}”");
        foreach (var b in old.Bars) { var n = now.Bars.FirstOrDefault(x => x.Id == b.Id); Pinned(b.Id, old.Shown(b), n == null ? null : now.Shown(n), n == b, "Pasy kinowe"); }
        foreach (var b in now.Bars.Where(b => old.Bars.All(x => x.Id != b.Id))) Pinned(b.Id, null, now.Shown(b), false, "Pasy kinowe");
        return found;
    }

    /// What differs between a clip as it would be after bare cuts and as it is proposed.
    static List<string> Words(Clip a, Clip b, bool whole)
    {
        List<string> w = [];
        static bool Near(double x, double y) => Math.Abs(x - y) < 0.002;
        static bool Alike(IReadOnlyDictionary<string, Framing> x, IReadOnlyDictionary<string, Framing> y) => x.Count == y.Count && x.All(p => y.TryGetValue(p.Key, out var q) && p.Value.Fit == q.Fit && Near(p.Value.Zoom, q.Zoom) && Near(p.Value.X, q.X) && Near(p.Value.Y, q.Y));
        if (!Near(a.Speed, b.Speed) || !Near(a.SpeedEnd, b.SpeedEnd) || !a.Knots.SequenceEqual(b.Knots) || a.Smooth != b.Smooth) w.Add("prędkość");
        if (!Blur.Same(a, b)) w.Add("rozmycie");
        // Colour that changes over time is worked out again at every cut, so tiny differences do not count.
        if (a.Worn != b.Worn || Proposal.Differences(a.Grade, b.Grade).Count > 0 || Proposal.Differences(a.GradeEnd ?? a.Grade, b.GradeEnd ?? b.Grade).Count > 0) w.Add("kolor");
        if (!Alike(a.Frames, b.Frames) || !Alike(a.Ends, b.Ends) || a.Steady != b.Steady || a.Gyro != b.Gyro || a.Trail != b.Trail || a.FrameFollows != b.FrameFollows) w.Add("kadr");
        if (a.Spots.Count != b.Spots.Count || a.Spots.Any(p => b.Spots.GetValueOrDefault(p.Key) != p.Value)) w.Add("transformacja");
        if (a.Erased != b.Erased) w.Add("usunięty obiekt");
        if (a.Volume != b.Volume || a.Muted != b.Muted || a.Wind != b.Wind || whole && (!Near(a.FadeIn, b.FadeIn) || !Near(a.FadeOut, b.FadeOut))) w.Add("dźwięk");
        if (a.Tricks != b.Tricks) w.Add("efekty");
        if (a.Join != b.Join && (whole || b.Join != null)) w.Add("przejście");
        return w;
    }
}
