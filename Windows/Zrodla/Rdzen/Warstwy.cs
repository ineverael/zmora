namespace Zmora.Rdzen;

/// Pictures over pictures, speed, transitions and bars. The rules are those of Edycja, Sciezki, Podzial, Pasy and Przesuwanie.swift.
public sealed partial record Montage
{
    // MARK: any clip, wherever it lies

    /// By the clip's own number, on the main track or in a layer.
    public Clip? ClipOf(Guid id) => Clips.FirstOrDefault(c => c.Id == id) ?? Layers.FirstOrDefault(l => l.Clip.Id == id)?.Clip;
    public Slot SlotOf(Guid clip) => new(Shape, Layers.FirstOrDefault(l => l.Clip.Id == clip)?.Pane);
    public Montage Change(Guid clip, Func<Clip, Clip> change) => this with
    {
        Clips = Clips.Any(c => c.Id == clip) ? [.. Clips.Select(c => c.Id == clip ? change(c) : c)] : Clips,
        Layers = Layers.Any(l => l.Clip.Id == clip) ? [.. Layers.Select(l => l.Clip.Id == clip ? l with { Clip = change(l.Clip) } : l)] : Layers
    };

    // MARK: speed

    /// Sound taken from the clip follows, so picture and sound stay together.
    public Montage Speed(Guid clip, Pace p)
    {
        if (!p.Valid) throw new Failure(Tr("Nieprawidłowa krzywa prędkości."));
        var i = Index(clip);
        if (i < 0) return Change(clip, c => c.With(p).Trimmed);
        Free(i);
        var old = Clips[i];
        var now = old.With(p).Trimmed;
        Layer Follow(Layer l)
        {
            if (Bound(l, old))
            {
                // Such a layer keeps its own speed. It begins at the same moment of the picture and still ends with the clip.
                var full = l.At + l.Clip.Length > old.Length - 0.01;
                var at = Math.Min(Math.Max(0, now.Moment(old.Source(l.At))), Math.Max(0, now.Length - 0.01));
                double room = now.Length - at;
                var c = l.Clip;
                if (full && c.Constant) c = c with { End = Math.Max(c.End, Math.Min(l.Limit, c.Start + room * c.Speed)) };
                return l with { At = at, Clip = c.Length > room ? c.Part(0, room) : c };
            }
            if (!Detached(l, old)) return l;
            if (now.Constant) return l with { At = (l.Clip.Start - now.Start) / now.Speed, Clip = (l.Clip with { Speed = now.Speed, SpeedEnd = now.Speed, Knots = [] }).Trimmed };
            double a = now.Moment(Math.Max(now.Start, l.Clip.Start)), b = now.Moment(Math.Min(now.End, l.Clip.End));
            if (b - a <= 0.01) return l;
            var part = now.Part(a, b);
            return l with { At = a, Clip = (l.Clip with { Start = part.Start, End = part.End, Speed = part.Speed, SpeedEnd = part.SpeedEnd, Knots = part.Knots }).Trimmed };
        }
        return With(i, now) with { Layers = [.. Layers.Select(Follow)] };
    }

    // MARK: another part of the recording

    /// How far the recorded part can go back and forward, in seconds of the recording.
    public (double Low, double High) Slack(Guid clip)
    {
        if (ClipOf(clip) is not { } c) return default;
        var high = Library.Concat(Music).Any(m => m.Path == c.Media.Path) ? c.Media.Duration : Layers.FirstOrDefault(l => l.Clip.Id == clip)?.Limit ?? c.End;
        return (Math.Min(0, -c.Start), Math.Max(0, high - c.End));
    }

    /// The razor: splits this very piece, wherever the needle is. The left part keeps its number.
    public Montage Slice(Guid id, double t)
    {
        var l = LayerOf(id);
        var i = Index(id);
        if (l == null && i < 0) return this;
        double x = t - (l != null ? Origin(l) : Start(i)), length = l?.Clip.Length ?? Clips[i].Length;
        if (x < 0.05 || length - x < 0.05) throw new Failure(Tr("Za blisko brzegu. Zostaw po obu stronach cięcia co najmniej 0,05 s."));
        return l != null ? CutLayer(id, t, Cut.Split) : Do(Cut.Split, t);
    }

    static Clip Slid(Clip c, double d) => c with { Start = c.Start + d, End = c.End + d, Knots = [.. c.Knots.Select(k => k with { At = k.At + d })] };

    /// Shows a later (d above 0) or an earlier part. Everything stays where it was on the axis.
    public Montage Slide(Guid clip, double d)
    {
        var (low, high) = Slack(clip);
        d = Math.Clamp(d, low, high);
        if (Math.Abs(d) < 0.0001) return this;
        var i = Index(clip);
        var next = Change(clip, c => Slid(c, d));
        if (i < 0) return next;
        Free(i);
        // Sound taken from this clip belongs to its picture, so it goes along.
        return (next with
        {
            Layers = [.. next.Layers.Select(l => Detached(l, Clips[i]) && Slack(l.Clip.Id) is var (a, b) ? l with { Clip = Slid(l.Clip, Math.Clamp(d, a, b)) } : l)]
        }).Pins(p => p.Clip == clip ? p with { Source = p.Source + d } : p);
    }

    /// Moves the cut before a clip. One of the two gets longer, the other shorter, and the film stays as long as it was.
    public Montage Roll(int i, double d)
    {
        if (i <= 0 || i >= Clips.Count) return this;
        Clip a = Clips[i - 1], b = Clips[i];
        d = Math.Clamp(d, -Math.Max(0, Math.Min(-Slack(b.Id).Low / b.Speed, a.Length - Least)), Math.Max(0, Math.Min(Slack(a.Id).High / a.SpeedEnd, b.Length - Least)));
        if (Math.Abs(d) < 0.0005) return this;
        var m = Shorten(i - 1, false, d, false).Shorten(i, true, d, false);
        // A changing speed makes the longer side come out a little different. The later clip gives the rest back.
        var off = m.Length - Length;
        return Math.Abs(off) > 0.0005 ? m.Shorten(i, true, off, false) : m;
    }

    // MARK: pictures over the main track

    static Failure NoClip() => new(Tr("Najpierw dodaj ujęcie na oś główną."));

    /// Travels with the clip under it. Its own sound starts muted.
    public Montage AddOverlay(Media m, double from, double to, double t, out Guid id)
    {
        if (Clips.Count == 0) throw NoClip();
        if (!(from >= 0) || to > m.Duration + 0.001 || !(to - from >= 0.05)) throw new Failure(Tr("Wybierz prawidłowy fragment filmu."));
        var (anchor, at) = Hook(Math.Max(0, Math.Min(t, Length - 0.05)));
        var l = new Layer(false, new(m, new()) { Start = from, End = to, Muted = true }) { Anchor = anchor, At = at };
        id = l.Id;
        return this with { Library = Library.Any(x => x.Path == m.Path) ? Library : [.. Library, m], Layers = [.. Layers, l] };
    }

    /// Rows as they are seen become fixed. Pictures are drawn in the order of the list, so the list follows the rows.
    Montage PinRows()
    {
        Dictionary<Guid, int> sounds = Rows(true), pictures = Rows(false);
        return (this with { Layers = [.. Layers.Select(l => l with { Row = (l.Sound ? sounds : pictures)[l.Id] })] }).Sorted();
    }
    Montage Sorted() => this with { Layers = [.. Layers.Where(l => !l.Sound).OrderBy(l => l.Row ?? 0), .. Layers.Where(l => l.Sound)] };

    /// Puts a layer in another row. Where something already lies, or when asked to, a new row opens there.
    public Montage Place(Guid id, int row, bool between = false)
    {
        if (LayerOf(id) is not { } found) return this;
        if (found.Locked) throw new Failure(Shut);
        var m = PinRows();
        var l = m.LayerOf(id)!;
        var others = m.Layers.Where(x => x.Sound == l.Sound && x.Id != id).ToList();
        row = Math.Clamp(row, 0, others.Select(x => x.Row!.Value).DefaultIfEmpty(-1).Max() + 1);
        double a = Origin(l), b = a + l.Clip.Length;
        var there = others.Where(x => x.Row == row).ToList();
        var opens = between || there.Any(x => x.Locked || a < Origin(x) + x.Clip.Length - 0.001 && b > Origin(x) + 0.001);
        var off = !opens && there.Count > 0 ? there[0].Off : l.Off;
        return (m with
        {
            Layers = [.. m.Layers.Select(x => x.Id == id ? x with { Row = row, Off = off } : opens && x.Sound == l.Sound && x.Row >= row ? x with { Row = x.Row + 1 } : x)]
        }).Sorted();
    }

    /// One step up or down.
    public Montage Step(Guid id, bool up)
    {
        if (LayerOf(id) is not { } l) return this;
        int now = Rows(l.Sound)[id], step = l.Sound == up ? -1 : 1;
        // Going up, it has to land above the row that opens under it.
        return now + step < 0 ? this : Place(id, step > 0 ? now + 2 : now - 1, true);
    }

    /// A clip leaves the main track and lies over what stays there. Its own sounds and titles go with it in time.
    public Montage Lift(int i, double t, out Guid id, int? row = null)
    {
        if (Clips.Count < 2) throw new Failure(Tr("Na głównej ścieżce musi zostać co najmniej jedno ujęcie."));
        Free(i);
        var c = Clips[i];
        var own = Layers.Where(l => Detached(l, c) || l.Sound && Bound(l, c)).ToList();
        var m = (this with { Layers = [.. Layers.Except(own)] }).Remove(i);
        var start = Math.Max(0, Math.Min(t, m.Length - 0.05));
        (Guid?, double) At(double x) => m.Hook(Math.Max(0, Math.Min(x, m.Length - 0.05)));
        var (anchor, at) = At(start);
        var l = new Layer(false, c with { Join = null }) { Anchor = anchor, At = at };
        id = l.Id;
        Pin Moved(Pin p) => m.PinAt(Math.Max(0, Math.Min(m.Length - 0.01, start + c.Moment(Math.Clamp(p.Source, c.Start, c.End)))));
        m = m with
        {
            Layers = [.. m.Layers, l, .. own.Select(x => At(start + x.At) is var (a, b) ? x with { Anchor = a, At = b } : x)],
            Titles = [.. m.Titles, .. Titles.Where(x => x.Pin.Clip == c.Id).Select(x => x with { Pin = Moved(x.Pin) })],
            Marks = [.. m.Marks, .. Marks.Where(x => x.Pin.Clip == c.Id).Select(x => x with { Pin = Moved(x.Pin) })]
        };
        return row is { } r ? m.Place(l.Id, r) : m;
    }

    /// The other way: an overlay becomes a clip of the main track.
    public Montage Lower(Guid id, int at)
    {
        if (LayerOf(id) is not { Sound: false } l) return this;
        if (l.Locked || Locked) throw new Failure(Shut);
        // The sound of an overlay is switched off when it is laid. On the main track it is wanted.
        var c = l.Clip with { Join = null, Muted = l.Clip.Muted && Layers.Any(x => x.Sound && x.Anchor == l.Anchor && x.Clip.Media.Path == l.Clip.Media.Path) };
        at = Math.Clamp(at, 0, Clips.Count);
        return this with { Layers = [.. Layers.Where(x => x.Id != id)], Clips = [.. Clips.Take(at), c, .. Clips.Skip(at)] };
    }

    // MARK: a divided screen

    IEnumerable<Layer> Group(Layer l) => l.Pane == null ? [] : Layers.Where(x => x.Anchor == l.Anchor && x.Pane?.Layout == l.Pane.Layout);

    /// The line is common to all panes of a group.
    public Montage Line(Guid id, double gap, bool white)
    {
        if (LayerOf(id) is not { } l) return this;
        var all = Group(l).ToHashSet();
        return this with { Layers = [.. Layers.Select(x => all.Contains(x) ? x with { Pane = x.Pane! with { Gap = Math.Clamp(gap, 0, 20), White = white } } : x)] };
    }

    public Montage SetPane(Guid id, Pane? pane) => Layered(id, l =>
    {
        if (pane != null && Layers.FirstOrDefault(x => x.Id != id && x.Anchor == l.Anchor && x.Pane?.Layout == pane.Layout)?.Pane is { } other) pane = pane with { Gap = other.Gap, White = other.White };
        l = l with { Pane = pane };
        // A pane ends with its clip.
        if (pane == null || l.Anchor is not { } a || Clips[Index(a)].Length is var room && l.At + l.Clip.Length <= room) return l;
        if (room - l.At <= 0.05) throw new Failure(Tr("Przebitka zaczyna się na samym końcu ujęcia. Przesuń ją wcześniej."));
        return l with { Clip = l.Clip.Part(0, room - l.At) };
    });

    /// One piece for each pane, over a clip. All end together with the clip or with the shortest piece.
    public Montage Split(IReadOnlyList<Clip> pieces, Panes layout, int over, out Guid first)
    {
        if (over < 0 || over >= Clips.Count) throw NoClip();
        if (pieces.Count != Pane.Count(layout)) throw new Failure(Tr($"Ten podział potrzebuje filmów: {Pane.Count(layout)}."));
        var home = Clips[over];
        var length = Math.Min(home.Length, pieces.Min(p => p.Length));
        if (length < 0.2) throw new Failure(Tr("Zaznaczone fragmenty są za krótkie."));
        if (Layers.Any(l => !l.Sound && l.Anchor == home.Id)) throw new Failure(Tr("Nad tym ujęciem leży już przebitka albo podział."));
        List<Layer> all = [.. pieces.Select((p, k) => new Layer(false, (p.Length > length ? p.Part(0, length) : p) with
        {
            Id = Guid.NewGuid(), Muted = true, Join = null, Spots = p.Spots.Clear(), Frames = p.Frames.Clear(), Ends = p.Ends.Clear()
        }) { Anchor = home.Id, Pane = new(layout, k) })];
        first = all[0].Id;
        List<Media> known = [.. Library];
        foreach (var p in pieces) if (known.All(m => m.Path != p.Media.Path)) known.Add(p.Media);
        return this with { Library = known, Layers = [.. Layers, .. all] };
    }

    // MARK: transitions

    /// How a clip comes in. Half of a clip at most, so two transitions never meet.
    public Join? Joint(int i)
    {
        if (i <= 0 || i >= Clips.Count || Clips[i].Join is not { } j) return null;
        j = j with { Length = Math.Min(j.Length, Math.Min(Clips[i - 1].Length, Clips[i].Length)) };
        return j.Length >= 0.1 ? j : null;
    }

    /// Seconds of the recording that dissolves show before the start of a clip and after its end.
    public (double Before, double After) Beyond(Clip c)
    {
        var i = Index(c.Id);
        double Half(int k) => Joint(k) is { Crosses: true } j ? j.Length / 2 : 0;
        return i < 0 ? default : (Half(i) * c.Speed, Half(i + 1) * c.SpeedEnd);
    }

    // MARK: cinema bars

    public (double From, double To)? Shown(Bars b) => Shown(b.Pin, b.Length);
    public Veil? VeilOf(Bars b) => Shown(b) is { } s ? Veil.Of(b, s, Shape) : null;

    /// Pixels covered at each edge now. Whole when the bars stand still, with a fraction while they move.
    public double Cover(double t, double height) => Bars.Count == 0 ? 0
        : Bars.Select(VeilOf).OfType<Veil>().Select(v => Math.Round(v.Share * height) * v.Reach(t)).DefaultIfEmpty(0).Max();

    (double Low, double High) Room(double t, Guid? except)
    {
        double low = 0, high = Length;
        foreach (var b in Bars)
            if (b.Id != except && Shown(b) is { } s) if ((s.From + s.To) / 2 <= t) low = Math.Max(low, s.To); else high = Math.Min(high, s.From);
        return (low, high);
    }

    public Montage AddBars(double t, out Guid id)
    {
        if (Clips.Count == 0) throw NoClip();
        var at = Math.Max(0, Math.Min(t, Length - Rdzen.Bars.Shortest));
        if (Bars.Any(b => Shown(b) is { } s && at >= s.From - 0.001 && at < s.To - 0.001)) throw new Failure(Tr("W tym miejscu są już pasy."));
        var end = Math.Min(at + 4, Bars.Select(Shown).OfType<(double From, double To)>().Select(s => s.From).Where(x => x > at).Append(Length).Min());
        if (end - at < Rdzen.Bars.Shortest - 0.0005 || Bars.Count >= Rdzen.Bars.Most) throw new Failure(Tr("Jest za mało miejsca na pasy."));
        var n = new Bars(PinAt(at)) { Length = Math.Max(Rdzen.Bars.Shortest, end - at) };
        id = n.Id;
        return this with { Bars = [.. Bars, n] };
    }

    /// Fully closed exactly over an overlay. Moving in and out gets shorter when there is no room.
    public Montage AddBars(Layer over, out Guid id)
    {
        if (Visible(over) is not { } v) throw new Failure(Tr("Ta przebitka jest za krótka na pasy."));
        double a = v.At, b = Math.Min(Length, a + v.Clip.Length);
        if (Bars.Any(x => Shown(x) is { } s && s.From < b - 0.002 && s.To > a + 0.002)) throw new Failure(Tr("Nad tą przebitką są już pasy."));
        var (low, high) = Room((a + b) / 2, null);
        double Slide(double room) => Math.Clamp(room, 0, 0.7) is var x && x < 0.02 ? 0 : x;
        double into = Slide(a - low), away = Slide(high - b);
        var n = new Bars(PinAt(a - into)) { In = into, Out = away, Length = b + away - a + into };
        if (n.Length < Rdzen.Bars.Shortest || Bars.Count >= Rdzen.Bars.Most) throw new Failure(Tr("Ta przebitka jest za krótka na pasy."));
        id = n.Id;
        return this with { Bars = [.. Bars, n] };
    }

    public Montage Change(Bars b) => this with { Bars = [.. Bars.Select(x => x.Id == b.Id ? b : x)] };

    public Montage MoveBars(Guid id, double t)
    {
        if (Bars.FirstOrDefault(b => b.Id == id) is not { } n || Shown(n) is not var (from, to)) return this;
        var (low, high) = Room((from + to) / 2, id);
        return high - low < to - from - 0.001 ? this : Change(n with { Pin = PinAt(Math.Max(low, Math.Min(t, high - (to - from)))), Length = Math.Max(Rdzen.Bars.Shortest, to - from) });
    }

    public Montage TrimBars(Guid id, bool start, double t)
    {
        if (Bars.FirstOrDefault(b => b.Id == id) is not { } n || Shown(n) is not var (from, to)) return this;
        var (low, high) = Room((from + to) / 2, id);
        if (start) from = Math.Max(low, Math.Min(t, to - Rdzen.Bars.Shortest)); else to = Math.Min(high, Math.Max(t, from + Rdzen.Bars.Shortest));
        return Change(n with { Pin = PinAt(from), Length = Math.Clamp(to - from, Rdzen.Bars.Shortest, 3600) });
    }

    // MARK: what is on the screen

    /// The pictures of one moment, from the bottom, without those that others hide completely. main: the main track is seen.
    public (bool Main, List<Layer> Over) Stack(double t)
    {
        bool Covers(Layer l) => l.Clip.Covers(new(Shape, l.Pane));
        var active = Layers.Where(l => !l.Sound && !l.Off && Visible(l) is { } v && t >= v.At && t < v.At + v.Clip.Length).ToList();
        var top = active.FindLastIndex(l => l.Pane == null && Covers(l));
        // The newest one wins in a pane.
        HashSet<(Panes, int)> seen = [];
        List<Layer> over = [];
        foreach (var l in active.Skip(top + 1).Reverse())
            if (l.Pane is not { } p || (Covers(l) ? seen.Add((p.Layout, p.Index)) : !seen.Contains((p.Layout, p.Index)))) over.Insert(0, l);
        // A layout whose every pane is taken hides everything below its first pane.
        foreach (var k in Enum.GetValues<Panes>())
            if (Enumerable.Range(0, Pane.Count(k)).All(i => seen.Contains((k, i)))) return (false, over[over.FindIndex(l => l.Pane?.Layout == k && Covers(l))..]);
        if (top >= 0) return (false, [active[top], .. over]);
        return (!Hidden, over);
    }
}

/// The scale of the axis: 1 shows the whole film across, less leaves empty space behind it. The slider works in equal ratios.
public static class Skala
{
    public const double Most = 20;
    public static double Least(int clips, double square, double width) => Math.Min(0.25, Math.Max(0.01, Math.Max(1, clips) * square / Math.Max(1, width)));
    public static double Place(double z, double least) => Math.Clamp(Math.Log(z / least) / Math.Log(Most / least), 0, 1);
    /// The whole film is easy to hit.
    public static double At(double place, double least) => Math.Abs(place - Place(1, least)) < 0.02 ? 1 : least * Math.Pow(Most / least, Math.Clamp(place, 0, 1));
}
