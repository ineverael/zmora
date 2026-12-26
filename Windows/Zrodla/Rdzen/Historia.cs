using System.Text.Json.Nodes;

namespace Zmora.Rdzen;

/// One accepted proposal and the montage right before it, kept as it is written in a project: without the library and without its own history. The rules are those of Historia.swift.
public sealed record Past(Guid Id, DateTime Date, string Title, IReadOnlyList<string> Lines, IReadOnlyList<Guid> Tinted, JsonObject Was)
{
    public const int Most = 30;
}

public sealed partial record Montage
{
    /// The newest last.
    public IReadOnlyList<Past> Past { get; init; } = [];

    /// The montage after a proposal, with a note of how it was before.
    public static Montage Remembering(Proposal p) => Remembering(p.Title, p.Shown, p.Base, p.Result, DateTime.UtcNow);
    internal static Montage Remembering(string title, IReadOnlyList<string> lines, Montage before, Montage after, DateTime now)
    {
        // A trail is long. One that the montage still has is not kept twice.
        Clip Light(Clip c) => c with { Looks = [], Trail = after.ClipOf(c.Id)?.Trail is { } t && t == c.Trail ? null : c.Trail };
        Montage bare = before with { Past = [], Library = [], Music = [], Clips = [.. before.Clips.Select(Light)], Layers = [.. before.Layers.Select(l => l with { Clip = Light(l.Clip) })] };
        var was = Projekt.Write(bare, @"C:\x.lumora");
        foreach (var k in new[] { "sources", "name", "home", "taps", "metro", "chosen" }) was.Remove(k);
        was["version"] = 1;
        var tinted = before.Every.Where(c => after.ClipOf(c.Id) is { } n && (n.Grade != c.Grade || n.GradeEnd != c.GradeEnd || n.Worn != c.Worn)).Select(c => c.Id).ToList();
        return after with { Past = [.. after.Past.Append(new(Guid.NewGuid(), now, title, [.. lines.Take(20)], tinted, was)).TakeLast(Rdzen.Past.Most)] };
    }
    IEnumerable<Clip> Every => Clips.Concat(Layers.Select(l => l.Clip));

    /// The montage as it was right before a proposal, ready to be played. Opens its films, so not on the window's thread. project: the file it belongs to. now: the montage that still has the trails left out of the note.
    public static Montage Before(Past e, string? project, Montage now)
    {
        Clip Full(Clip c) => c.Trail == null && (c.FrameFollows || c.SpotFollows || c.MaskFollows) ? c with { Trail = now.ClipOf(c.Id)?.Trail } : c;
        try
        {
            var m = Projekt.Build((JsonObject)e.Was.DeepClone(), project ?? @"C:\x.lumora").Montage;
            return m with { Clips = [.. m.Clips.Select(Full)], Layers = [.. m.Layers.Select(l => l with { Clip = Full(l.Clip) })] };
        }
        catch (Failure) { throw new Failure(Tr("Nie można odtworzyć montażu sprzed tej zmiany. Brakuje któregoś z jego filmów.")); }
    }

    /// Colour from before a proposal, on the clips it changed. Cuts, speeds and everything later stay. count: how many clips got it.
    public Montage Uncolour(Past e, Montage was, out int count)
    {
        var old = was.Every.Where(c => e.Tinted.Contains(c.Id)).ToList();
        var n = 0;
        // A clip cut in two later has a part with a new identity. It is known by its film and place in it.
        Clip? Home(Clip c)
        {
            if (old.FirstOrDefault(x => x.Id == c.Id) is { } same) return same;
            if (was.Clips.Any(x => x.Id == c.Id)) return null;
            var mid = (c.Start + c.End) / 2;
            return old.FirstOrDefault(x => x.Media.Path == c.Media.Path && mid > x.Start && mid < x.End);
        }
        Clip One(Clip c)
        {
            if (Home(c) is not { } x || x.Grade == c.Grade && x.GradeEnd == c.GradeEnd && x.Worn == c.Worn) return c;
            n++;
            return c with { Grade = x.Grade, GradeEnd = x.GradeEnd, Worn = x.Worn };
        }
        var m = this with { Clips = [.. Clips.Select(One)], Layers = [.. Layers.Select(l => l.Sound ? l : l with { Clip = One(l.Clip) })] };
        count = n;
        return n == 0 ? this : m;
    }

    /// Where a preview of this montage should begin when it is compared with an older one: the first changed clip, or the start when the change is about all of it.
    public double FirstChange(Montage a)
    {
        if (a.Clips.Count == 0 || Clips.Count == 0 || a.Shape != Shape) return 0;
        // Saved colour versions are not seen in the film.
        static Clip Bare(Clip c) => c with { Looks = [] };
        var old = a.Clips.ToDictionary(c => c.Id, Bare);
        var ids = Clips.Select(c => c.Id).ToHashSet();
        var here = Enumerable.Range(0, Clips.Count).Where(i => old.GetValueOrDefault(Clips[i].Id) != Bare(Clips[i])).ToHashSet();
        if (here.Count == Clips.Count) return 0;
        // Another order.
        var was = a.Clips.Select(c => c.Id).Where(ids.Contains).ToList();
        var now = Enumerable.Range(0, Clips.Count).Where(i => old.ContainsKey(Clips[i].Id)).ToList();
        for (var k = 0; k < now.Count; k++) if (Clips[now[k]].Id != was[k]) { here.Add(now[k]); break; }
        // A removed clip: the one that took its place.
        for (var i = 0; i < a.Clips.Count; i++)
            if (!ids.Contains(a.Clips[i].Id)) here.Add(a.Clips.Skip(i + 1).FirstOrDefault(c => ids.Contains(c.Id)) is { } next ? Index(next.Id) : Clips.Count - 1);
        List<double> places = [];
        if (here.Count > 0) places.Add(Start(here.Min()));
        else
        {
            // The clips are as they were, so it is about something over or under them.
            places.AddRange(Layers.Except(a.Layers).Select(Origin).Concat(a.Layers.Where(l => LayerOf(l.Id) == null).Select(a.Origin)));
            places.AddRange(Titles.Except(a.Titles).Select(t => Moment(t.Pin)).Concat(a.Titles.Where(t => Titles.All(x => x.Id != t.Id)).Select(t => a.Moment(t.Pin))).OfType<double>());
            places.AddRange(Bars.Except(a.Bars).Select(b => Moment(b.Pin)).Concat(a.Bars.Where(b => Bars.All(x => x.Id != b.Id)).Select(b => a.Moment(b.Pin))).OfType<double>());
        }
        // The first whole frame of the clip, never the last one of the clip before.
        return places.Count > 0 && places.Min() is > 0 and var t && t < Length ? Math.Ceiling(t * Fps - 0.001) / Fps : 0;
    }
}
