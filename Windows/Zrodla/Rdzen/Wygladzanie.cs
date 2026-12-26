using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Vortice.Direct3D11;

namespace Zmora.Rdzen;

// The rules are those of Wygladzanie and ZyroskopPolka.swift. Only the limit of the enlargement is kept more strictly here: see loose.

/// A calm way of the camera next to the real one, for one clip. Every point of the finished picture is a ray; the calm camera says
/// where the ray goes, the real one says which point of the recording saw it, in the moment when that very row was read.
sealed class Glide : ICalm
{
    public const int Columns = 65, Lines = 37;
    /// Plain: enlargement without any movement.
    public double Zoom { get; }
    public double Plain { get; }
    readonly Motion motion;
    readonly Gyro set;
    readonly double[] frames;
    readonly Turn[] calm;
    readonly V3[] rays;
    /// How much of the correction is given up, for every picture: a flip or a crash would otherwise enlarge the whole clip. Nothing when all fits.
    readonly double[]? loose;
    readonly (double X, double Y)[] plain = [];

    /// Up to this width of time a movement counts as shaking.
    static double Width(double strength) => 0.15 + 1.25 * strength;

    static V3 Ray(double x, double y, double zoom, Lens l, double straight)
    {
        double u = (x - l.Width / 2) / (l.F * zoom), v = (y - l.Height / 2) / (l.F * zoom), r = Math.Sqrt(u * u + v * v);
        if (r <= 1e-9) return new(0, 0, 1);
        var a = l.Angle(r);
        a += (Math.Atan(r) - a) * straight;
        var s = Math.Sin(a) / r;
        return new(u * s, v * s, Math.Cos(a));
    }
    static (double X, double Y) Land(V3 d, Lens l)
    {
        var s = Math.Sqrt(d.X * d.X + d.Y * d.Y);
        if (s <= 1e-9) return (l.Width / 2, l.Height / 2);
        // What the lens cannot see goes far outside, never back into the picture.
        double a = Math.Atan2(s, d.Z), r = a <= l.Limit ? l.Bend(a) : l.Bend(l.Limit) + (a - l.Limit) * 4;
        return (d.X / s * r * l.F + l.Width / 2, d.Y / s * r * l.F + l.Height / 2);
    }

    /// The real camera while one picture was read out, from its first row to its last, turned back.
    readonly struct Rows
    {
        readonly Turn[] back;
        readonly double h;
        public Rows(Motion m, double t, bool on, int n)
        {
            h = m.Lens.Height;
            back = on && m.Readout > 0 ? [.. Enumerable.Range(0, n + 1).Select(i => m.At(t + m.Readout * ((double)i / n - 0.5)).Back)] : [m.At(t).Back];
        }
        Turn At(double y)
        {
            if (back.Length == 1) return back[0];
            var u = Math.Clamp(y / h * (back.Length - 1), 0, back.Length - 1);
            var i = Math.Min(back.Length - 2, (int)u);
            return Turn.Mix(back[i], back[i + 1], u - i);
        }
        /// Which row saw the ray is known only when the point is, so it is asked again until it stands still.
        public (double X, double Y) Find(V3 world, Lens l, double y)
        {
            var p = Land(At(y).Act(world), l);
            for (var i = 0; i < 3 && back.Length > 1; i++)
            {
                var q = Land(At(p.Y).Act(world), l);
                var d = Math.Abs(q.Y - p.Y);
                p = q;
                if (d < 0.05) break;
            }
            return p;
        }
    }

    /// The part of the recording a clip shows, with what dissolves show beyond its edges.
    public static (double From, double To) Span(Clip c, (double Before, double After) beyond) => (c.Start - beyond.Before, Math.Max(c.Start - beyond.Before, c.End + beyond.After));

    public Glide(Motion m, Clip c, Gyro g, (double, double) beyond = default)
    {
        (motion, set) = (m, g);
        var l = m.Lens;
        var straight = g.Straight;
        var (low, high) = Span(c, beyond);
        var edge = Enumerable.Range(0, 16).Select(i => i / 16.0).SelectMany(k => new[] { (k * l.Width, 0.0), (l.Width, k * l.Height), ((1 - k) * l.Width, l.Height), (0.0, (1 - k) * l.Height) }).ToArray();
        // The rays of the edge for one enlargement are the same for every picture, but every search asks for other ones.
        bool Fits(double zoom, Turn q, Rows r)
        {
            foreach (var (x, y) in edge)
                if (r.Find(q.Act(Ray(x, y, zoom, l, straight)), l, y) is var p && !(p.X >= 0 && p.Y >= 0 && p.X <= l.Width && p.Y <= l.Height)) return false;
            return true;
        }
        double Needed(Turn q, Rows r, double least)
        {
            if (Fits(least, q, r)) return least;
            double a = least, b = Math.Max(2, least * 1.5);
            while (b < 64 && !Fits(b, q, r)) { a = b; b *= 1.5; }
            for (var i = 0; i < 12; i++) { var k = (a + b) / 2; if (Fits(k, q, r)) b = k; else a = k; }
            return b;
        }
        var still = new Rows(new() { Lens = l, Frames = [], Times = [0, 1], Turns = [Turn.None, Turn.None] }, 0, false, 1);
        // A straightened picture has spare parts at its sides, so it may even be made smaller.
        Plain = straight == 0 ? 1 : Needed(Turn.None, still, 0.6);
        // A light touch also takes less of the picture.
        double force = Math.Clamp(c.Steady, 0, 1), most = Plain * (1 + (g.Most - 1) * (0.4 + 0.6 * force));
        // Readings every 5 ms, without what is quicker than that.
        const double step = 0.005;
        var first = m.Times[0];
        var n = Math.Max(2, (int)((m.Times[^1] - first) / step) + 1);
        var raw = Every(n, i =>
        {
            var t = first + i * step;
            var j = Array.BinarySearch(m.Times, t - step);
            var near = m.At(t);
            var s = default(Turn);
            for (var k = j < 0 ? ~j : j; k < m.Times.Length && m.Times[k] <= t + step; k++) s += m.Turns[k].Near(near) * (1 - Math.Abs(m.Times[k] - t) / step);
            return s.Dot(s) > 0.0001 ? s.Unit : near;
        });
        // The same way, calmer and calmer. Every next one is made from the one before.
        double pace = Math.Clamp(c.Span / Math.Max(0.01, c.Length), 0.25, 4), top = Width(force) * pace;
        List<double> widths = [Math.Min(0.03, top / 2)];
        while (widths[^1] * 2 < top * 0.8) widths.Add(widths[^1] * 2);
        widths.Add(top);
        List<Turn[]> ways = [];
        var was = 0.0;
        foreach (var x in widths)
        {
            var more = Math.Sqrt(x * x - was * was);
            int hop = Math.Max(1, (int)(Math.Max(was, more / 8) / step / 2)), reach = Math.Max(1, (int)Math.Ceiling(3 * more / step / hop));
            var src = ways.Count > 0 ? ways[^1] : raw;
            var weights = Enumerable.Range(0, reach + 1).Select(r => Math.Exp(-Math.Pow(r * hop * step / more, 2) / 2)).ToArray();
            // Beyond both ends the turning goes on as it was.
            Turn At(int k) => k < 0 ? src[0] * src[Math.Min(n - 1, -k)].Back * src[0] : k >= n ? src[n - 1] * src[Math.Max(0, 2 * (n - 1) - k)].Back * src[n - 1] : src[k];
            ways.Add(Every(n, i =>
            {
                var mid = src[i];
                var s = mid * weights[0];
                for (var r = 1; r <= reach; r++) s += At(i - r * hop).Near(mid) * weights[r] + At(i + r * hop).Near(mid) * weights[r];
                return s.Unit;
            }));
            was = x;
        }
        double steps = widths.Count - 1;
        Turn Way(int k, double t)
        {
            var u = Math.Clamp((t - first) / step, 0, n - 1);
            var i = Math.Min(n - 2, (int)u);
            return Turn.Mix(ways[k][i], ways[k][i + 1], u - i);
        }
        Turn Aim(double t, double u)
        {
            var i = Math.Min(widths.Count - 2, (int)u);
            var q = Turn.Mix(Way(i, t), Way(i + 1, t), u - i);
            if (g.Level <= 0) return q;
            // Straight up or down there is no horizon to keep, and upside down it would turn the picture over.
            var d = q.Back.Act(new(0, 0, 1));
            static double Ease(double a, double b, double v) => Math.Clamp((v - a) / (b - a), 0, 1) is var x ? x * x * (3 - 2 * x) : 0;
            var k = g.Level * Math.Min(1, u / steps) * Ease(0.2, 0.6, Math.Sqrt(d.X * d.X + d.Y * d.Y)) * Ease(0, 0.4, d.Y);
            return q * Turn.Around(-Math.Atan2(d.X, d.Y) * k, new(0, 0, 1));
        }
        // A little beyond the clip, so that its first and last picture are held like the others.
        double[] times = [.. m.Frames.Where(f => f >= low - 1 && f <= high + 1)];
        if (times.Length == 0) times = [low];
        // How calm it may be in every moment before the edges come into sight.
        var free = Every(times.Length, i =>
        {
            var t = times[i];
            var r = new Rows(m, t, g.Rows, 6);
            var now = Way(0, t);
            // Far from the real camera the mean of its turns means little, as in a flip.
            bool Ok(double u) => Aim(t, u) is var q && Math.Abs(now.Dot(q)) > 0.992 && Fits(most, q, r);
            var good = 0.0;
            while (good < steps && Ok(Math.Min(steps, good + 1))) good = Math.Min(steps, good + 1);
            if (good >= steps) return good;
            double a = good, b = good + 1;
            for (var k = 0; k < 4; k++) { var x = (a + b) / 2; if (Ok(x)) a = x; else b = x; }
            return a;
        });
        // The change comes slowly, so it is not seen as a jerk.
        double[] Around(double[] v, double x, Func<ArraySegment<double>, double> f)
        {
            int a = 0, b = 0;
            var all = new double[v.Length];
            for (var i = 0; i < v.Length; i++)
            {
                while (times[i] - times[a] > x) a++;
                while (b + 1 < v.Length && times[b + 1] - times[i] <= x) b++;
                all[i] = f(new(v, a, b - a + 1));
            }
            return all;
        }
        var far = 0.6 * pace + 0.5 * top;
        var held = Around(Around(Around(free, far, v => v.Min()), far / 2, v => v.Average()), far / 2, v => v.Average());
        calm = Every(times.Length, i => Aim(times[i], held[i]));
        // Pictures shown in the clip decide about the enlargement. The one shown at its start may have begun before it.
        int[] mine = [.. Enumerable.Range(0, times.Length).Where(i => times[i] >= low - 0.05 && times[i] <= high + 0.05)];
        var needs = Every(mine.Length, k => Needed(calm[mine[k]], new(m, times[mine[k]], g.Rows, 12), Plain));
        var cap = most * 1.02;
        Zoom = Math.Min(cap, needs.DefaultIfEmpty(Plain).Max() * 1.003);
        frames = times;
        if (needs.Any(x => x > cap / 1.003))
        {
            var give = new double[times.Length];
            Parallel.For(0, mine.Length, k =>
            {
                if (needs[k] <= cap / 1.003) return;
                var i = mine[k];
                var r = new Rows(m, times[i], g.Rows, 12);
                foreach (var (x, y) in edge)
                {
                    var d = Ray(x, y, cap, l, straight);
                    // Without any correction the point surely lies in the picture, so some part of the way to it is enough.
                    var ((px, py), (sx, sy)) = (r.Find(calm[i].Act(d), l, y), Land(d, l));
                    static double Part(double p, double s, double most) => p < 0 ? p / (p - s) : p > most ? (p - most) / (p - s) : 0;
                    give[i] = Math.Max(give[i], Math.Min(1, Math.Max(Part(px, sx, l.Width), Part(py, sy, l.Height)) * 1.02 + 0.005));
                }
            });
            loose = Around(Around(Around(give, 0.24, v => v.Max()), 0.12, v => v.Average()), 0.12, v => v.Average());
            plain = [.. Enumerable.Range(0, Lines * Columns).Select(k => Land(Ray((double)(k % Columns) / (Columns - 1) * l.Width, (double)(k / Columns) / (Lines - 1) * l.Height, Zoom, l, straight), l))];
        }
        rays = [.. Enumerable.Range(0, Lines * Columns).Select(k => Ray((double)(k % Columns) / (Columns - 1) * l.Width, (double)(k / Columns) / (Lines - 1) * l.Height, Zoom, l, straight))];
    }

    static T[] Every<T>(int n, Func<int, T> f)
    {
        var all = new T[n];
        Parallel.For(0, n, i => all[i] = f(i));
        return all;
    }

    public Turn Aim(double t) => Motion.At(frames, calm, t);

    /// For every knot of a net over the finished picture, the place in the recorded one, in parts of it from its top left corner.
    public float[] Net(double t)
    {
        var q = Aim(t);
        var r = new Rows(motion, t, set.Rows, 32);
        var l = motion.Lens;
        var give = 0.0;
        if (loose != null)
        {
            var i = Math.Clamp(Array.BinarySearch(frames, t) is var j && j < 0 ? ~j - 1 : j, 0, Math.Max(0, frames.Length - 2));
            give = frames.Length < 2 ? loose[0] : loose[i] + (loose[i + 1] - loose[i]) * Math.Clamp((t - frames[i]) / (frames[i + 1] - frames[i]), 0, 1);
        }
        var all = new float[rays.Length * 2];
        for (var k = 0; k < rays.Length; k++)
        {
            var (x, y) = r.Find(q.Act(rays[k]), l, (double)(k / Columns) / (Lines - 1) * l.Height);
            if (give > 0) (x, y) = (x + (plain[k].X - x) * give, y + (plain[k].Y - y) * give);
            (all[2 * k], all[2 * k + 1]) = ((float)(x / l.Width), (float)(y / l.Height));
        }
        return all;
    }
}

public enum GyroState { None, Held, Ready, Broken }

/// What the cameras' gyroscopes wrote, what was measured in pictures and the calm ways made of both, kept in memory. Read in the background, one file after another.
public static class Zyroskop
{
    sealed record Key(string Path, double Start, double End, double Length, double Steady, Gyro? Set, (double, double) Beyond);
    static readonly Dictionary<string, GyroState> states = [];
    static readonly Dictionary<string, List<(double From, double To, Motion Motion)>> parts = [];
    static readonly List<(Key Key, ICalm Glide)> glides = [];
    static readonly Dictionary<Guid, (string Path, ICalm Glide)> latest = [];
    static readonly Dictionary<Guid, (Key Key, Clip Clip)> wanted = [];
    // Clips for whose part of the recording there is no movement. Asked again they would never end asking.
    // The reason is written when something went wrong.
    static readonly Dictionary<Key, string?> lost = [];
    static readonly Lock work = new();
    static bool busy;
    // What was found in the picture of every recording: corrections of its gyroscope and its shaking. Found one at a time, because each takes the card.
    static readonly Dictionary<string, List<Mend>> mends = [];
    static readonly Dictionary<string, List<Shake>> shakes = [];
    static readonly object mending = new();
    sealed record Going(string Path, double Part, CancellationTokenSource Stop);
    static volatile Going? now;

    /// Where it stays for the next time. Nothing: only in memory.
    public static string? Folder { get; set; }

    /// How much of the recording has been looked through. Nothing when it is not being done.
    public static double? Mending(string path) => now is { } x && x.Path == path ? x.Part : null;
    public static void StopMending(string path) { if (now is { } x && x.Path == path) x.Stop.Cancel(); }

    /// Something new is known: a state of a file, or a steadied clip.
    public static event Action? Ready;

    /// A changed recording gets a new place.
    internal static string Stamp(string path) => new FileInfo(path) is { Exists: true } f ? $"{path}|{f.Length}|{f.LastWriteTimeUtc.Ticks}" : path;

    /// Whether the camera wrote its movement down. Nothing means that it is just being checked, and Ready will tell.
    public static GyroState? State(Media m)
    {
        if (m.Missing) return GyroState.None;
        var k = Stamp(m.Path);
        lock (states) if (states.TryGetValue(k, out var s)) return s;
        Task.Run(() => { lock (work) Load(m.Path, 0, 0); Ready?.Invoke(); });
        return null;
    }

    /// The same, but waits for the answer.
    public static GyroState Checked(Media m)
    {
        if (m.Missing) return GyroState.None;
        lock (work) Load(m.Path, 0, 0);
        lock (states) return states.GetValueOrDefault(Stamp(m.Path));
    }

    /// Reads as much as a clip needs and a minute around it, so trimming does not start the work again. Under the lock of work.
    static Motion? Load(string path, double from, double to)
    {
        var k = Stamp(path);
        lock (states)
        {
            if (parts.TryGetValue(k, out var there) && there.Find(p => p.From <= from + 0.003 && p.To >= to - 0.003).Motion is { } known) return known;
            if (states.TryGetValue(k, out var s) && s != GyroState.Ready) return null;
        }
        double a = from - 60, b = to + 60;
        Motion? m = null;
        var state = GyroState.None;
        try { m = Motion.Read(path, a, b); if (m != null) state = m.Held ? GyroState.Held : GyroState.Ready; }
        catch (Exception e) when (e is Failure or IOException or UnauthorizedAccessException) { state = GyroState.Broken; }
        lock (states)
        {
            // A broken minute does not spoil the rest of a good recording.
            if (!(states.TryGetValue(k, out var s) && s == GyroState.Ready)) states[k] = state;
            if (state != GyroState.Ready) return null;
            if (!parts.TryGetValue(k, out var all)) parts[k] = all = [];
            all.Add((a, b, m!));
            if (all.Count > 4) all.RemoveAt(0);
        }
        return m;
    }

    static string Short(string key) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(key)))[..24];
    /// Beginning of names of everything found in a recording.
    internal static string Mark(string path) => Short(Stamp(path));
    static string? Place(string key, string kind) => Folder == null ? null : Path.Combine(Folder, Short(key) + kind + ".json");

    static T? Kept<T>(Dictionary<string, List<T>> shelf, string kind, string key, Clip c) where T : class, IMeasured
    {
        lock (shelf)
        {
            if (!shelf.TryGetValue(key, out var all))
            {
                all = [];
                try { if (Place(key, kind) is { } name && File.Exists(name)) all = [.. (JsonSerializer.Deserialize<List<T?>>(File.ReadAllText(name)) ?? []).OfType<T>().Where(m => m.Valid)]; }
                // A spoiled file only means finding everything again.
                catch (Exception e) when (e is JsonException or IOException or UnauthorizedAccessException) { }
                shelf[key] = all;
            }
            return all.Find(m => m.From <= c.Start + 0.003 && m.To >= c.End - 0.003);
        }
    }

    /// Looks through the picture, if a clip needs it and it has not been done yet.
    static T Found<T>(Dictionary<string, List<T>> shelf, string kind, Clip c, Func<double, double, Action<double>, CancellationToken, T> measure, CancellationToken stop) where T : class, IMeasured
    {
        var key = Stamp(c.Media.Path);
        while (!Monitor.TryEnter(mending, 100)) stop.ThrowIfCancellationRequested();
        // Not disposed, because the window may break it off in its last moment.
        var own = CancellationTokenSource.CreateLinkedTokenSource(stop);
        try
        {
            if (Kept(shelf, kind, key, c) is { } known) return known;
            now = new(c.Media.Path, 0, own);
            // A little more than needed, so a small trim does not start the work again.
            var made = measure(Math.Max(0, c.Start - 1.5), c.End + 1.5, v => now = new(c.Media.Path, v, own), own.Token);
            lock (shelf)
            {
                shelf[key].Add(made);
                if (Place(key, kind) is { } name)
                    try
                    {
                        Directory.CreateDirectory(Folder!);
                        File.WriteAllText(name, JsonSerializer.Serialize(shelf[key]));
                    }
                    // Without the file it is found again next time.
                    catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
            }
            return made;
        }
        finally { now = null; Monitor.Exit(mending); }
    }
    static Mend Compare(Clip c, Motion m, CancellationToken stop) => Found(mends, "", c, (a, b, told, end) => Mend.Measure(c.Media, m, a, b, told, end), stop);
    static Shake Shaken(Clip c, CancellationToken stop) => Found(shakes, "-obraz", c, (a, b, told, end) => Shake.Measure(c.Media, a, b, told, end), stop);

    /// Everything a finished film needs, so that waiting for it can be broken off.
    public static void Prepare(Montage m, CancellationToken stop)
    {
        foreach (var c in m.Clips.Concat(m.Layers.Where(l => !l.Sound).Select(l => l.Clip)).Where(c => c.Steady > 0 && c.Gyro is null or { Repair: > 0 } && !c.Media.Missing))
        {
            if (c.Gyro == null) { Shaken(c, stop); continue; }
            Motion? motion;
            lock (work) motion = Load(c.Media.Path, c.Start, c.End);
            if (motion != null) Compare(c, motion, stop);
        }
    }

    static Key Of(Clip c, (double, double) beyond) => new(Stamp(c.Media.Path), c.Start, c.End, c.Length, c.Steady, c.Gyro, beyond);

    static ICalm? Make(Key key, Clip c)
    {
        ICalm made;
        if (c.Gyro == null) made = new Steady(Shaken(c, default), c, key.Beyond);
        else
        {
            var (from, to) = Glide.Span(c, key.Beyond);
            Motion? m;
            lock (work) m = Load(c.Media.Path, from, to);
            if (m == null) return null;
            // Outside the lock: it takes long, and other recordings are to be asked about meanwhile.
            if (c.Gyro.Repair > 0) m = Compare(c, m, default).On(m, c.Gyro.Repair);
            lock (work)
            {
                lock (glides) if (glides.Find(g => g.Key == key).Glide is { } known) return known;
                made = new Glide(m, c, c.Gyro, key.Beyond);
            }
        }
        lock (glides)
        {
            if (glides.Count >= 64) glides.RemoveAt(0);
            glides.Add((key, made));
            if (latest.Count > 256) latest.Clear();
            latest[c.Id] = (c.Media.Path, made);
        }
        return made;
    }

    /// How much larger the steadied picture is, nothing while it is being worked out, 0 when the camera wrote nothing for this part.
    public static double? Zoom(Clip c, (double, double) beyond)
    {
        if (c.Steady <= 0 || c.Media.Missing) return null;
        var key = Of(c, beyond);
        lock (glides) if (glides.Find(g => g.Key == key).Glide is { } known) return known.Zoom / known.Plain;
        lock (glides) if (lost.ContainsKey(key)) return 0;
        Take(c, beyond, false);
        return null;
    }

    /// Why a clip is not steadied, when it is known.
    public static string? Trouble(Clip c, (double, double) beyond) { var key = Of(c, beyond); lock (glides) return lost.GetValueOrDefault(key); }

    /// wait: for the finished film, which must not go without its steadying.
    internal static ICalm? Take(Clip c, (double, double) beyond, bool wait)
    {
        if (c.Steady <= 0 || c.Media.Missing) return null;
        var key = Of(c, beyond);
        lock (glides) if (glides.Find(g => g.Key == key).Glide is { } known) return known;
        if (wait) return Make(key, c) ?? throw new Failure(Tr($"{c.Media.Name} nie ma danych z żyroskopu, których można użyć. Wyłącz w tym ujęciu stabilizację z żyroskopu."));
        lock (glides)
        {
            lock (states) if (lost.ContainsKey(key) || c.Gyro != null && states.TryGetValue(key.Path, out var s) && s != GyroState.Ready) return null;
            // While an edge is dragged only the newest wish of every clip counts.
            wanted[c.Id] = (key, c);
            if (!busy) { busy = true; Task.Run(Work); }
            // Until then the way from before the change is better than none.
            return latest.TryGetValue(c.Id, out var old) && old.Path == c.Media.Path ? old.Glide : null;
        }
    }

    static void Work()
    {
        while (true)
        {
            (Key Key, Clip Clip) next;
            lock (glides)
            {
                if (wanted.Count == 0) { busy = false; return; }
                next = wanted.Values.First();
                wanted.Remove(next.Clip.Id);
            }
            try { if (Make(next.Key, next.Clip) == null) lock (glides) lost[next.Key] = null; }
            // Broken off by the user: the clip has another wish by now.
            catch (OperationCanceledException) { }
            catch (Exception e) when (e is Failure or SharpGen.Runtime.SharpGenException or IOException or UnauthorizedAccessException) { lock (glides) lost[next.Key] = e is Failure ? e.Message : Tr("Nie udało się zmierzyć ruchu w obrazie."); }
            Ready?.Invoke();
        }
    }
}
