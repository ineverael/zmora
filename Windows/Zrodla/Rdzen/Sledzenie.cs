namespace Zmora.Rdzen;

// The rules are those of Sledzenie.swift. The following itself is written here from the beginning, because on the Mac the system does it.

/// The way of one object through a recording. Times are seconds of the recording, so cuts and speed change nothing.
/// Width and height: its size when it was pointed at, in parts of the upright picture. X and y: its middle, from the top left corner. Sizes: 1 at the start.
/// Lost: the last moment in which it was seen, when that is not the end.
public sealed record Trail(double From, double Width, double Height, Many<double> Times, Many<double> Xs, Many<double> Ys, Many<double> Sizes, double? Lost)
{
    public const int Most = 20000;
    public bool Valid => Times.Count is > 0 and <= Most && Xs.Count == Times.Count && Ys.Count == Times.Count && Sizes.Count == Times.Count && double.IsFinite(From) && Width is >= 0 and <= 2 && Height is >= 0 and <= 2
        && Times.Zip(Times.Skip(1)).All(p => p.First < p.Second) && Times.Concat(Xs).Concat(Ys).All(v => Math.Abs(v) < 360000) && Sizes.All(v => v is >= 0.05 and <= 20);

    /// The point before a moment and how far the moment is on the way to the next one.
    internal (int I, double K) Find(double t)
    {
        if (Times.Count < 2 || t <= Times[0]) return (0, 0);
        if (t >= Times[^1]) return (Times.Count - 2, 1);
        int low = 0, high = Times.Count - 1;
        while (high - low > 1) { var m = (low + high) / 2; if (Times[m] <= t) low = m; else high = m; }
        return (low, (t - Times[low]) / (Times[high] - Times[low]));
    }
    public (double X, double Y, double Size) At(double t)
    {
        var (i, k) = Find(t);
        double Mid(Many<double> v) => k == 0 ? v[i] : v[i] + (v[i + 1] - v[i]) * k;
        return (Mid(Xs), Mid(Ys), Mid(Sizes));
    }
    /// The object where it is hidden or gone before the end of a clip.
    public double? LostIn(Clip c) => Lost is { } l && l < c.End - 0.1 ? c.Moment(Math.Max(c.Start, l)) : null;
}

public sealed partial record Clip
{
    public Trail? Trail { get; init; }
    public bool FrameFollows { get; init; }
    public bool SpotFollows { get; init; }
    public bool MaskFollows => Grade.Masks.Concat(GradeEnd?.Masks ?? []).Any(m => m.Follow == true);

    /// A frame that goes with the object has it in the middle, as far as the picture reaches. source: the moment of the recording, w and h: the frame.
    internal Framing Aimed(Framing f, Follow? way, double source, double w, double h)
    {
        if (!FrameFollows || way == null) return f;
        var b = f.Place(Media.Width, Media.Height, w, h);
        var (x, y) = way.Aim(source);
        static double Part(double c, double size, double room) => size > room + 0.01 ? Math.Clamp((c * size - room / 2) / (size - room), 0, 1) : 0.5;
        return f with { X = Part(x, b.Width, w), Y = Part(y, b.Height, h) };
    }

    /// Both ends together, because they must agree.
    internal Clip Masked(Func<Mask, int, Mask> f)
    {
        Grade Set(Grade g) => g.Masks.Count == 0 ? g : g with { Masks = [.. g.Masks.Select(f)] };
        return this with { Grade = Set(Grade), GradeEnd = GradeEnd is { } e ? Set(e) : null };
    }
    /// Ovals only: a gradient belongs to the place, not to an object.
    public Clip MasksFollow(bool on) => Masked((m, _) => m.Oval ? m with { Follow = on ? true : null } : m);
    // Not public: a record writes out its public properties, and this one would never end.
    internal Clip Untracked => (this with { Trail = null, FrameFollows = false, SpotFollows = false }).Masked((m, _) => m with { Follow = null });

    /// A new way. What already went with an object stays where it is seen at this moment. also: one more mask that is to go with it.
    internal Clip Tracked(Trail trail, ICalm? calm, double t, int? also = null)
    {
        Follow? was = Follow.Of(this, calm);
        var c = this with { Trail = trail };
        var now = Follow.Of(c, calm)!;
        c = c.Masked((m, i) => i == also || m.Follow == true ? now.Back(m.Follow == true && was != null ? was.On(m, t) : m, t) with { Follow = true } : m);
        if (SpotFollows) c = c.Spotted(now, t, was?.On(RushX, RushY, t) ?? (RushX, RushY));
        return c;
    }
    Clip Spotted(Follow f, double t, (double X, double Y) seen) => f.Back(seen.X, seen.Y, t) is var (x, y) ? this with { RushX = Math.Clamp(x, 0, 1), RushY = Math.Clamp(y, 0, 1) } : this;
    /// Ties the sharp middle or a mask to the object, or lets it go. Nothing jumps at this moment.
    internal Clip Tie(ICalm? calm, double t, int? mask, bool on)
    {
        if (Follow.Of(this, calm) is not { } f) return this;
        if (mask is { } k) return Masked((m, i) => i != k || (m.Follow == true) == on ? m : (on ? f.Back(m, t) : Follow.Held(f.On(m, t))) with { Follow = on ? true : null });
        if (SpotFollows == on) return this;
        if (on) return Spotted(f, t, (RushX, RushY)) with { SpotFollows = true };
        var (x, y) = f.On(RushX, RushY, t);
        return this with { SpotFollows = false, RushX = Math.Clamp(x, 0, 1), RushY = Math.Clamp(y, 0, 1) };
    }
}

/// A trail as it is seen: calmer than it was measured, and in the steadied picture when there is one. Times are those of the recording.
sealed class Follow
{
    /// A point of the recording in the steadied picture, and how much larger and turned everything around it is.
    sealed record Seen(double X, double Y, double Size, double Turn);
    readonly Trail trail;
    readonly ICalm? calm;
    readonly Media media;
    readonly Seen?[] seen;
    readonly (double X, double Y) origin;
    readonly double size;

    static readonly List<Follow> known = [];
    /// Nothing for a clip without a trail. The last ones are kept, because every point is worked out only once.
    public static Follow? Of(Clip c, ICalm? calm)
    {
        if (c.Trail is not { } t) return null;
        lock (known)
        {
            if (known.Find(f => ReferenceEquals(f.trail, t) && f.calm == calm) is { } old) return old;
            if (known.Count >= 16) known.RemoveAt(0);
            var made = new Follow(t, calm, c.Media);
            known.Add(made);
            return made;
        }
    }
    Follow(Trail t, ICalm? c, Media m)
    {
        (trail, calm, media, seen) = (t, c, m, new Seen?[t.Times.Count]);
        origin = Calm(t.From, 0.06, i => (t.Xs[i], t.Ys[i]));
        size = Size(t.From);
    }

    // MARK: the steadied picture. It lies as it was recorded, the trail as it is shown.

    static (double, double) Raw(int turn, double x, double y) => turn switch { 90 => (y, 1 - x), 180 => (1 - x, 1 - y), 270 => (1 - y, x), _ => (x, y) };
    internal static (double, double) Upright(int turn, double u, double v) => turn switch { 90 => (1 - v, u), 180 => (1 - u, 1 - v), 270 => (v, 1 - u), _ => (u, v) };

    /// The place in the recording that a net gives, and how it changes to the right and down.
    static (double U, double V, double Ux, double Uy, double Vx, double Vy) Under(float[] net, double x, double y)
    {
        double a = x * (Glide.Columns - 1), b = y * (Glide.Lines - 1);
        int i = Math.Clamp((int)a, 0, Glide.Columns - 2), j = Math.Clamp((int)b, 0, Glide.Lines - 2), k = 2 * (j * Glide.Columns + i), down = 2 * Glide.Columns;
        (a, b) = (a - i, b - j);
        (double, double, double) One(int n)
        {
            double p = net[k + n], q = net[k + 2 + n], r = net[k + down + n], s = net[k + down + 2 + n], right = (q - p) * (1 - b) + (s - r) * b, low = (r - p) * (1 - a) + (s - q) * a;
            return (p + (q - p) * a + (r - p + (s - r - q + p) * a) * b, right * (Glide.Columns - 1), low * (Glide.Lines - 1));
        }
        var ((u, ux, uy), (v, vx, vy)) = (One(0), One(1));
        return (u, v, ux, uy, vx, vy);
    }
    Seen Through(double x, double y, double t)
    {
        if (calm == null) return new(x, y, 1, 0);
        var net = calm.Net(t);
        var (u, v) = Raw(media.Turn, x, y);
        double p = u, q = v, det = 1;
        (double U, double V, double Ux, double Uy, double Vx, double Vy) n = default;
        for (var round = 0; round < 8; round++)
        {
            n = Under(net, p, q);
            det = n.Ux * n.Vy - n.Uy * n.Vx;
            if (Math.Abs(det) < 1e-4) return new(x, y, 1, 0);
            double e = u - n.U, f = v - n.V;
            (p, q) = (Math.Clamp(p + (n.Vy * e - n.Uy * f) / det, -0.5, 1.5), Math.Clamp(q + (n.Ux * f - n.Vx * e) / det, -0.5, 1.5));
            if (Math.Abs(e) + Math.Abs(f) < 1e-6) break;
        }
        double wide = media.Turn is 90 or 270 ? (double)media.Height / media.Width : (double)media.Width / media.Height;
        var (sx, sy) = Upright(media.Turn, p, q);
        return new(sx, sy, 1 / Math.Sqrt(Math.Abs(det)), Math.Atan2(n.Uy * wide - n.Vx / wide, n.Ux + n.Vy));
    }
    /// The other way round: the place in the recording under a point of the finished picture, and how much smaller things are there.
    public static (double X, double Y, double Size) Recorded(Media m, ICalm? calm, double x, double y, double t)
    {
        if (calm == null) return (x, y, 1);
        var (u, v) = Raw(m.Turn, x, y);
        var n = Under(calm.Net(t), u, v);
        var (a, b) = Upright(m.Turn, n.U, n.V);
        return (a, b, Math.Sqrt(Math.Abs(n.Ux * n.Vy - n.Uy * n.Vx)));
    }

    // MARK: the calm way

    Seen Point(int i) => seen[i] ??= Through(trail.Xs[i], trail.Ys[i], trail.Times[i]);

    /// A frame that shook with every step of the object would be hard to watch.
    (double X, double Y) Calm(double t, double width, Func<int, (double X, double Y)> at) => Calm(trail, t, width, at);
    /// The whole way, made calmer.
    internal static Trail Calmed(Trail t, double width) => t.Times.Select(x => (At: Calm(t, x, width, i => (t.Xs[i], t.Ys[i])), Size: Calm(t, x, width, i => (t.Sizes[i], 0)).X)).ToList() is var all
        ? t with { Xs = [.. all.Select(p => p.At.X)], Ys = [.. all.Select(p => p.At.Y)], Sizes = [.. all.Select(p => p.Size)] } : t;
    static (double X, double Y) Calm(Trail trail, double t, double width, Func<int, (double X, double Y)> at)
    {
        var (n, k) = trail.Find(t);
        var a = One(n);
        if (k == 0) return a;
        var b = One(n + 1);
        return (a.X + (b.X - a.X) * k, a.Y + (b.Y - a.Y) * k);

        (double X, double Y) One(int i)
        {
            var times = trail.Times;
            double x = 0, y = 0, all = 0, mid = times[i];
            int last = times.Count - 1;
            void Add((double X, double Y) p, double d) { var w = Math.Exp(-d * d / (width * width) / 2); (x, y, all) = (x + p.X * w, y + p.Y * w, all + w); }
            for (var j = i; j >= 0 && mid - times[j] < 3 * width; j--) Add(at(j), times[j] - mid);
            for (var j = i + 1; j <= last && times[j] - mid < 3 * width; j++) Add(at(j), times[j] - mid);
            // Beyond both ends the movement goes on as it was, or the average would lag behind there.
            void Beyond(int e, int j) { var (p, q) = (at(e), at(j)); Add((2 * p.X - q.X, 2 * p.Y - q.Y), 2 * times[e] - times[j] - mid); }
            for (var j = 1; j <= last && mid + times[j] - 2 * times[0] < 3 * width; j++) Beyond(0, j);
            for (var j = last - 1; j >= 0 && 2 * times[last] - times[j] - mid < 3 * width; j--) Beyond(last, j);
            return (x / all, y / all);
        }
    }
    double Size(double t) => Calm(t, 0.06, i => (trail.Sizes[i], 0)).X;

    /// Where the object is in the finished picture, for a frame that goes with it.
    public (double X, double Y) Aim(double t) => Calm(t, 0.35, i => (Point(i).X, Point(i).Y));

    /// Its middle now, what stands around it turned and enlarged by, and how much larger it is itself.
    (double X, double Y, double Size, double Turn, double Grown) Now(double t)
    {
        var (x, y) = Calm(t, 0.06, i => (Point(i).X, Point(i).Y));
        var (i, k) = trail.Find(t);
        var around = Point(k > 0.5 ? i + 1 : i);
        return (x, y, around.Size, around.Turn, Math.Clamp(Size(t) / size, 0.25, 4));
    }
    /// A point as it is drawn at a moment. It is kept as it was when the object was pointed at.
    public (double X, double Y) On(double x, double y, double t)
    {
        var n = Now(t);
        double dx = (x - origin.X) * media.Width * n.Size, dy = (y - origin.Y) * media.Height * n.Size, c = Math.Cos(n.Turn), s = Math.Sin(n.Turn);
        return (n.X + (c * dx - s * dy) / media.Width, n.Y + (s * dx + c * dy) / media.Height);
    }
    /// The one to keep for a point put there by hand at that moment.
    public (double X, double Y) Back(double x, double y, double t)
    {
        var n = Now(t);
        double dx = (x - n.X) * media.Width / n.Size, dy = (y - n.Y) * media.Height / n.Size, c = Math.Cos(n.Turn), s = Math.Sin(n.Turn);
        return (origin.X + (c * dx + s * dy) / media.Width, origin.Y + (c * dy - s * dx) / media.Height);
    }
    static double Round(double v) => v > 180 ? v - 360 : v < -180 ? v + 360 : v;
    public Mask On(Mask m, double t)
    {
        var n = Now(t);
        var (x, y) = On(m.X, m.Y, t);
        m = m with { X = x, Y = y, Angle = Round(m.Angle + n.Turn * 180 / Math.PI) };
        return m.Oval ? m with { Width = m.Width * n.Grown * n.Size, Height = m.Height * n.Grown * n.Size } : m;
    }
    public Mask Back(Mask m, double t)
    {
        var n = Now(t);
        var (x, y) = Back(m.X, m.Y, t);
        m = m with { X = x, Y = y, Angle = Round(m.Angle - n.Turn * 180 / Math.PI) };
        return Held(m.Oval ? m with { Width = m.Width / n.Grown / n.Size, Height = m.Height / n.Grown / n.Size } : m);
    }
    /// Within what a project may hold.
    public static Mask Held(Mask m) => m with { X = Math.Clamp(m.X, 0, 1), Y = Math.Clamp(m.Y, 0, 1), Width = Math.Clamp(m.Width, 0.05, 2), Height = Math.Clamp(m.Height, 0.05, 2) };
    /// The object itself, for its outline on the preview.
    public Box Outline(double t)
    {
        var n = Now(t);
        double k = trail.At(t).Size * n.Size, w = trail.Width * k, h = trail.Height * k;
        return new(n.X - w / 2, n.Y - h / 2, w, h);
    }
}

/// Follows one object in a film. Everything happens on this computer.
public static class Tracker
{
    const int Side = 960;
    static (int W, int H) Small(Media m) { var k = Math.Min(1, (double)Side / Math.Max(m.Width, m.Height)); return (Math.Max(16, (int)(m.Width * k / 2) * 2), Math.Max(16, (int)(m.Height * k / 2) * 2)); }

    /// box: parts of the upright picture.
    public static Trail Follow(Media m, double from, double to, double start, Box box, Action<double>? progress = null, CancellationToken stop = default)
    {
        if (!m.HasPicture) throw new Failure(Tr("Ten plik nie ma obrazu."));
        double x0 = Math.Max(0, box.X), y0 = Math.Max(0, box.Y), x1 = Math.Min(1, box.Right), y1 = Math.Min(1, box.Bottom);
        (from, to) = (Math.Max(0, from), Math.Min(m.Duration, to));
        if (!(x1 - x0 >= 0.01 && y1 - y0 >= 0.01 && start >= from && start <= to)) throw new Failure(Tr("Zaznacz obiekt w widocznej części kadru."));
        if (to - from > 600) throw new Failure(Tr("Śledzenie działa w ujęciach do 10 minut nagrania."));
        box = new(x0, y0, x1 - x0, y1 - y0);
        var (w, h) = Small(m);
        using var karta = new Karta();
        using var film = new Nagranie(karta, m.Path);
        // Not more often than 30 times a second.
        var gap = 1 / 30.0 - 0.004;
        Colours Take(Picture p) => new(Miniatury.Read(karta, w, h, view => karta.Draw(p, m, null, view, w, h)), w, h);
        void Told(double done) => progress?.Invoke(Math.Clamp(done / Math.Max(0.001, to - from), 0, 1));

        List<(double T, Box At)> ahead = [], behind = [];
        Target? first = null;
        double? lost = null;
        double now = start, last = double.NegativeInfinity;
        Box Parts(Target t) => new((t.X - t.W / 2) / w, (t.Y - t.H / 2) / h, t.W / w, t.H / h);
        // Eight looks in a row without it, and it is gone. False when it is.
        static bool Look(Target t, Colours c, ref int weak, Action found)
        {
            if (t.Next(c)) { weak = 0; found(); return true; }
            return ++weak < 8;
        }
        {
            Target? target = null;
            var weak = 0;
            film.Seek(start);
            while (film.Next() is { } picture)
            {
                using var _ = picture;
                stop.ThrowIfCancellationRequested();
                var t = picture.Source;
                if (t > to + 0.0005 || t <= last) break;
                if (t - last < gap) continue;
                last = t;
                var c = Take(picture);
                if (target == null)
                {
                    // The frame that is on the screen at the start.
                    now = t;
                    target = new(c, (box.X + box.Width / 2) * w, (box.Y + box.Height / 2) * h, box.Width * w, box.Height * h);
                    first = target.Copy();
                    continue;
                }
                if (!Look(target, c, ref weak, () => ahead.Add((t, Parts(target))))) { lost = ahead.Count > 0 ? ahead[^1].T : start; break; }
                Told(t - start);
            }
        }
        if (first == null) throw new Failure(Tr("Nie można odczytać klatki, na której zaznaczono obiekt."));
        {
            // Backwards in pieces, because films are read only forwards.
            var weak = 0;
            var gone = false;
            for (var b = now; b - from > 0.005 && !gone; b -= 1.5)
            {
                var a = Math.Max(from, b - 1.5);
                List<(double T, Colours C)> held = [];
                film.Seek(a);
                last = double.NegativeInfinity;
                while (film.Next() is { } picture)
                {
                    using var _ = picture;
                    stop.ThrowIfCancellationRequested();
                    var t = picture.Source;
                    if (t >= b - 0.0005 || t <= last) break;
                    if (t < a - 0.0005 || t - last < gap) continue;
                    last = t;
                    held.Add((t, Take(picture)));
                }
                held.Reverse();
                foreach (var (t, c) in held)
                {
                    stop.ThrowIfCancellationRequested();
                    if (!Look(first, c, ref weak, () => behind.Add((t, Parts(first))))) { gone = true; break; }
                }
                Told(to - start + start - a);
            }
        }
        static double Short(double v) => Math.Round(v, 4);
        var all = behind.OrderBy(p => p.T).Append((now, box)).Concat(ahead).ToList();
        return new(now, Short(box.Width), Short(box.Height), [.. all.Select(p => p.Item1)], [.. all.Select(p => Short(p.Item2.X + p.Item2.Width / 2))], [.. all.Select(p => Short(p.Item2.Y + p.Item2.Height / 2))],
            [.. all.Select(p => Short(Math.Clamp(Math.Sqrt(p.Item2.Width * p.Item2.Height / (box.Width * box.Height)), 0.05, 20)))], lost);
    }

    /// The largest person at a moment, in parts of the upright picture.
    public static Box? Person(Media m, double t) => People(m, [t])[0];
    internal static List<Box?> People(Media m, IEnumerable<double> times)
    {
        using var karta = new Karta();
        using var film = new Nagranie(karta, m.Path);
        using var people = new Osoby(karta, true, null);
        var (w, h) = Small(m);
        return [.. times.Select(t =>
        {
            film.Seek(t);
            using var picture = film.Next();
            return picture == null ? null : people.Largest(karta, target => karta.Draw(picture, m, null, target, w, h), w, h);
        })];
    }

    /// Where the person is in most of a clip, in parts of the upright picture. Nothing when nobody is seen.
    /// shortcut: the Mac also finds the main object when there are no people. Add it when a small model for that is allowed.
    public static (double X, double Y)? Middle(Clip c)
    {
        var all = People(c.Media, Enumerable.Range(0, 5).Select(k => c.Start + c.Span * (k + 0.5) / 5)).OfType<Box>().ToList();
        double Mid(Func<Box, double> of) => all.Select(of).Order().ElementAt(all.Count / 2);
        return all.Count == 0 ? null : (Mid(b => b.X + b.Width / 2), Mid(b => b.Y + b.Height / 2));
    }
}

/// Trails made for the assistant. They wait here until a proposal uses them.
static class TrailShelf
{
    public sealed record Key(string Path, double Low, double High, double At, Box Box);
    static readonly List<(Key Key, Task<Trail> Work)> all = [];

    /// One work for one question. A failed one may be tried again.
    public static Task<Trail> Ask(Key k, Media m)
    {
        lock (all)
        {
            var i = all.FindIndex(x => x.Key == k);
            if (i >= 0 && !all[i].Work.IsFaulted) return all[i].Work;
            var work = Task.Run(() => Tracker.Follow(m, k.Low, k.High, k.At, k.Box));
            if (i >= 0) all[i] = (k, work); else all.Add((k, work));
            return work;
        }
    }
    public static string Label(Key k) { lock (all) return $"T{all.FindIndex(x => x.Key == k) + 1}"; }
    public static (Key Key, Trail Trail)? Find(string label)
    {
        lock (all) return (label.StartsWith('T') || label.StartsWith('t')) && int.TryParse(label.AsSpan(1), out var n) && n >= 1 && n <= all.Count && all[n - 1].Work.IsCompletedSuccessfully ? (all[n - 1].Key, all[n - 1].Work.Result) : null;
    }
}
