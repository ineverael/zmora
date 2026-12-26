namespace Zmora.Rdzen;

/// What belongs to a copied part: clips in order, and layers with their place against its first moment.
public sealed record Copied(IReadOnlyList<Clip> Clips, IReadOnlyList<(Layer Layer, double At)> Layers)
{
    public int Count => Clips.Count + Layers.Count;
}

/// Several items at once. The rules are those of Zamiana.swift.
public sealed partial record Montage
{
    public Copied Copy(IReadOnlySet<Guid> ids)
    {
        var mine = Clips.Where(c => ids.Contains(c.Id)).ToList();
        var more = Layers.Where(l => ids.Contains(l.Id) || mine.Any(c => Detached(l, c))).ToList();
        // Clips of the copy close up, so their layers go with them.
        Dictionary<Guid, double> at = [];
        var sum = 0.0;
        foreach (var c in mine) { at[c.Id] = sum; sum += c.Length; }
        bool Loose(Layer l) => l.Anchor is not { } a || !at.ContainsKey(a);
        var first = mine.Count > 0 ? Start(Index(mine[0].Id)) : more.Where(Loose).Select(Origin).DefaultIfEmpty(0).Min();
        return new(mine, [.. more.Select(l => (l, Loose(l) ? Math.Max(0, Origin(l) - first) : at[l.Anchor!.Value] + l.At))]);
    }

    /// Clips go in at the nearest cut. added: what is new, so that it can be selected.
    public Montage Paste(Copied x, double t, out HashSet<Guid> added)
    {
        HashSet<Guid> fresh = [];
        added = fresh;
        if (x.Count == 0) return this;
        if (Clips.Count == 0 && x.Clips.Count == 0 && x.Layers.Any(l => !l.Layer.Sound)) throw new Failure(Tr("Najpierw dodaj ujęcie na oś główną."));
        int n = x.Clips.Count > 0 ? Landing(-1, t) : 0;
        var start = x.Clips.Count > 0 ? Start(n) : Math.Max(0, t);
        Dictionary<Guid, Guid> names = [];
        Guid New() { var id = Guid.NewGuid(); fresh.Add(id); return id; }
        List<Clip> clips = [.. x.Clips.Select(c => c with { Id = names[c.Id] = New() })];
        List<Media> known = [.. Library];
        foreach (var c in clips) if (known.All(m => m.Path != c.Media.Path)) known.Add(c.Media);
        var next = this with { Library = known, Clips = [.. Clips.Take(n), .. clips, .. Clips.Skip(n)] };
        return next with
        {
            Layers = [.. Layers, .. x.Layers.Select(p =>
            {
                var l = p.Layer with { Id = New(), Clip = p.Layer.Clip with { Id = Guid.NewGuid() } };
                if (l.Anchor is not { } a) return l with { At = start + p.At };
                if (names.TryGetValue(a, out var now)) return l with { Anchor = now };
                var (anchor, at) = next.Hook(Math.Max(0, Math.Min(start + p.At, next.Length - 0.05)));
                return l with { Anchor = anchor, At = at };
            })]
        };
    }

    public Montage Remove(IReadOnlySet<Guid> ids)
    {
        if (Layers.Any(l => l.Locked && ids.Contains(l.Id))) throw new Failure(Shut);
        var m = this with { Layers = [.. Layers.Where(l => !ids.Contains(l.Id))], Titles = [.. Titles.Where(t => !ids.Contains(t.Id))], Bars = [.. Bars.Where(b => !ids.Contains(b.Id))] };
        foreach (var id in ids) if (m.Index(id) is >= 0 and var i) m = m.Remove(i);
        return m;
    }
}
