namespace Zmora.Rdzen;

// The rules are those of Stabilizacja.swift. Only the comparing of two pictures is written here from the beginning, because on the Mac the system does it.

/// Something found out about a part of a recording, worth keeping for the next time.
interface IMeasured
{
    double From { get; }
    double To { get; }
    bool Valid { get; }
}
/// A calm way of the camera for one clip, whatever it was made of.
interface ICalm
{
    /// How much larger the picture is, and how much larger it would be without any movement.
    double Zoom { get; }
    double Plain { get; }
    /// For every knot of a net over the finished picture, the place in the recorded one, in parts of it from its top left corner.
    float[] Net(double t);
}

/// A small grey picture.
sealed record Grey(int W, int H, float[] P)
{
    public Grey Half()
    {
        int a = W / 2, b = H / 2;
        var q = new float[a * b];
        for (var y = 0; y < b; y++) for (var x = 0; x < a; x++) { var i = 2 * y * W + 2 * x; q[y * a + x] = (P[i] + P[i + 1] + P[i + W] + P[i + W + 1]) / 4; }
        return new(a, b, q);
    }
    /// Brightness and how it changes to the right and down.
    public bool At(double x, double y, out double light, out double right, out double down)
    {
        (light, right, down) = (0, 0, 0);
        if (!(x >= 1 && y >= 1 && x < W - 2 && y < H - 2)) return false;
        int i = (int)x, j = (int)y, k = j * W + i;
        double a = x - i, b = y - j, p00 = P[k], p10 = P[k + 1], p01 = P[k + W], p11 = P[k + W + 1], top = p00 + (p10 - p00) * a, low = p01 + (p11 - p01) * a;
        (light, right, down) = (top + (low - top) * b, (p10 - p00) * (1 - b) + (p11 - p01) * b, low - top);
        return true;
    }
    public static Grey Of(Karta karta, Picture picture, Media m, int w, int h)
    {
        // The card reads only four neighbours, so a large picture is halved in two steps.
        var twice = m.Width >= 2 * w ? 2 : 1;
        int a = w * twice, b = h * twice;
        var c = Miniatury.Read(karta, a, b, view => karta.Draw(picture, m, null, view, a, b));
        // As brightness is written in a film, so the limits are those of the Mac.
        var p = new float[a * b];
        Parallel.For(0, b, y => { for (int i = y * a, end = i + a; i < end; i++) p[i] = 16 + 219 * (0.2126f * c[i * 4 + 2] + 0.7152f * c[i * 4 + 1] + 0.0722f * c[i * 4]) / 255; });
        var g = new Grey(a, b, p);
        return twice == 2 ? g.Half() : g;
    }
}

/// A shift, turn and change of size of the picture around its middle. Shifts are parts of its width, y grows downwards, Size is a natural logarithm.
public readonly record struct Move(double X, double Y, double Turn, double Size)
{
    public static Move operator +(Move a, Move b) => new(a.X + b.X, a.Y + b.Y, a.Turn + b.Turn, a.Size + b.Size);
    public static Move operator -(Move a, Move b) => a + b * -1;
    public static Move operator *(Move a, double k) => new(a.X * k, a.Y * k, a.Turn * k, a.Size * k);
}

/// How the picture moved from frame to frame, added up.
public sealed class Shake : IMeasured
{
    public double From { get; init; }
    public double To { get; init; }
    public double Tall { get; init; }                   // height of the recorded picture against its width
    public double[] Times { get; init; } = [];
    public double[][] Way { get; init; } = [];          // for every time: x, y, turn, size
    public Move At(int i) => new(Way[i][0], Way[i][1], Way[i][2], Way[i][3]);

    public bool Valid => Times is { Length: > 1 } && Way?.Length == Times.Length && Tall is >= 0.05 and <= 20 && Way.All(x => x?.Length == 4 && x.All(double.IsFinite)) && Times.Zip(Times.Skip(1)).All(p => p.First < p.Second);

    /// A picture and smaller and smaller ones of it, the smallest about 80 points wide.
    static Grey[] Steps(Grey g) { List<Grey> all = [g]; while (all[^1].W >= 160 && all[^1].H >= 40) all.Add(all[^1].Half()); return [.. all]; }

    /// Where the points of one picture went in the next one. Nothing when the two do not show the same.
    static Move? Between(Grey[] a, Grey[] b)
    {
        double x = 0, y = 0, turn = 0, size = 0;
        // A large movement is looked for in the smallest pictures, point by point.
        {
            var (p, q) = (a[^1], b[^1]);
            int rx = p.W / 5, ry = Math.Min(p.W / 5, p.H / 2);
            double Cost(int dx, int dy)
            {
                double sum = 0, light = 0;
                var n = 0;
                for (var v = Math.Max(0, -dy); v < Math.Min(p.H, p.H - dy); v += 2)
                    for (var u = Math.Max(0, -dx); u < Math.Min(p.W, p.W - dx); u += 2) { double e = q.P[(v + dy) * p.W + u + dx] - p.P[v * p.W + u]; sum += e * e; light += e; n++; }
                // A change of brightness is no movement.
                return n < 20 ? double.MaxValue : sum / n - light / n * (light / n);
            }
            var best = Cost(0, 0) * 0.9;
            for (var dy = -ry; dy <= ry; dy++) for (var dx = -rx; dx <= rx; dx++) if (Cost(dx, dy) is var c && c < best) (best, x, y) = (c, dx, dy);
        }
        var alike = 0.0;
        Span<double> g = stackalloc double[5];
        for (var level = a.Length - 1; level >= 0; level--)
        {
            var (p, q) = (a[level], b[level]);
            if (level < a.Length - 1) (x, y) = (x * p.W / a[level + 1].W, y * p.H / a[level + 1].H);
            double mx = (p.W - 1) / 2.0, my = (p.H - 1) / 2.0, half = p.W / 2.0, wide = 12, light = 0;
            int hop = Math.Max(1, p.W / 160), row = Math.Max(1, hop / 2);
            var errors = new List<double>();
            for (var round = 0; round < 8; round++)
            {
                var m = new double[5, 6];
                double c = Math.Cos(turn) * Math.Exp(size), s = Math.Sin(turn) * Math.Exp(size), sa = 0, sb = 0, aa = 0, bb = 0, ab = 0;
                var n = 0;
                errors.Clear();
                for (var v = 1; v < p.H - 1; v += row)
                    for (var u = 1; u < p.W - 1; u += hop)
                    {
                        double px = u - mx, py = v - my, tx = c * px - s * py, ty = s * px + c * py;
                        if (!q.At(tx + x + mx, ty + y + my, out var l, out var right, out var down)) continue;
                        double o = p.P[v * p.W + u], e = l - o - light;
                        (sa, sb, aa, bb, ab) = (sa + o, sb + l, aa + o * o, bb + l * l, ab + o * l);
                        if ((n++ & 7) == 0) errors.Add(Math.Abs(e));
                        // What moves on its own, such as a car, does not fit and counts little.
                        var w = 1 / (1 + e * e / (wide * wide));
                        // Turn and size are counted as shifts at the side of the picture.
                        (g[0], g[1], g[2], g[3], g[4]) = (right, down, (down * tx - right * ty) / half, (right * tx + down * ty) / half, -1);
                        for (var i = 0; i < 5; i++) { for (var j = i; j < 5; j++) m[i, j] += g[i] * g[j] * w; m[i, 5] -= g[i] * e * w; }
                    }
                if (n < 60) return null;
                double va = aa / n - sa / n * (sa / n), vb = bb / n - sb / n * (sb / n);
                alike = va < 4 || vb < 4 ? 1 : (ab / n - sa / n * (sb / n)) / Math.Sqrt(va * vb);
                // A plain wall or sky says nothing, and then nothing moves.
                for (var i = 0; i < 4; i++) m[i, i] += n * 0.02;
                for (var i = 0; i < 5; i++) for (var j = 0; j < i; j++) m[i, j] = m[j, i];
                for (var i = 0; i < 5; i++)
                    for (var k = 0; k < 5; k++)
                        if (k != i && m[k, i] / m[i, i] is var f) for (var j = i; j < 6; j++) m[k, j] -= f * m[i, j];
                double D(int i) => m[i, 5] / m[i, i];
                (x, y, turn, size, light) = (x + D(0), y + D(1), turn + D(2) / half, size + D(3) / half, light + D(4));
                if (!(Math.Abs(x) < 0.25 * p.W && Math.Abs(y) < 0.25 * p.W && Math.Abs(turn) < 0.3 && Math.Abs(size) < 0.2)) return null;
                errors.Sort();
                wide = Math.Clamp(errors[errors.Count / 2] * 3, 3, 40);
                if (Math.Abs(D(0)) + Math.Abs(D(1)) + Math.Abs(D(2)) + Math.Abs(D(3)) < 0.01) break;
            }
        }
        var d = new Move(x / a[0].W, y / a[0].W, turn, size);
        return alike > 0.5 && Math.Abs(d.X) < 0.2 && Math.Abs(d.Y) < 0.2 && Math.Abs(turn) < 0.15 && Math.Abs(size) < 0.1 ? d : null;
    }

    public static Shake Measure(Media m, double from, double to, Action<double>? progress = null, CancellationToken stop = default)
    {
        if (!m.HasPicture) throw new Failure(Tr("Brak obrazu."));
        // As it was recorded, not as it is shown: a phone held upright records lying pictures.
        var raw = m.Turn is 90 or 270 ? m with { Turn = 0, Width = m.Height, Height = m.Width } : m with { Turn = 0 };
        var k = Math.Min(1, 640.0 / Math.Max(raw.Width, raw.Height));
        int w = Math.Max(64, (int)(raw.Width * k) / 8 * 8), h = Math.Max(64, (int)(raw.Height * k) / 8 * 8);
        using var karta = new Karta();
        using var film = new Nagranie(karta, m.Path);
        // Motors of a drone tremble quicker than hands, so up to 60 pictures a second are looked at.
        const double gap = 0.0155;
        List<double> times = [];
        List<Task<Move?>> pairs = [];
        Grey[]? last = null;
        film.Seek(from);
        while (film.Next() is { } picture)
        {
            using var _ = picture;
            stop.ThrowIfCancellationRequested();
            var t = picture.Source;
            if (t > to + 0.0005) break;
            if (times.Count > 0 && t - times[^1] < gap) { if (t <= times[^1]) break; continue; }
            var now = Steps(Grey.Of(karta, picture, raw, w, h));
            if (last is { } old)
            {
                // Pairs are compared while the next pictures are read, a few at a time so the memory does not fill up.
                pairs.Add(Task.Run(() => Between(old, now)));
                if (pairs.Count > 12) pairs[^13].Wait(stop);
            }
            times.Add(t);
            last = now;
            if (times.Count % 10 == 0) progress?.Invoke(Math.Clamp((t - from) / Math.Max(0.1, to - from), 0, 0.99));
        }
        var sum = default(Move);
        List<Move> way = [sum];
        // A frame that cannot be compared, as at a cut, moves nothing.
        foreach (var p in pairs) way.Add(sum += p.Result ?? default);
        var made = new Shake { From = from, To = to, Tall = (double)raw.Height / raw.Width, Times = [.. times], Way = [.. way.Select(d => new[] { d.X, d.Y, d.Turn, d.Size })] };
        return made.Valid ? made : throw new Failure(Tr("Za mało klatek, żeby zmierzyć drgania."));
    }
}

/// The opposite movement for one clip. The picture is enlarged just enough to keep its edges out of sight.
sealed class Steady : ICalm
{
    readonly double[] times;
    readonly Move[] moves;
    readonly double tall;
    public double Zoom { get; }
    public double Plain => 1;

    /// Greatest enlargement and how slow a movement has to be to count as intended.
    public static (double Zoom, double Width) Limits(double strength) => (1.06 + 0.24 * strength, 0.15 + 1.25 * strength);
    /// Enlargement that hides the edges after a movement.
    public static double Needed(Move m, double tall)
    {
        double s = Math.Exp(m.Size), c = Math.Cos(m.Turn), n = Math.Sin(m.Turn), bx = Math.Abs(c * m.X + n * m.Y), by = Math.Abs(c * m.Y - n * m.X);
        double ax = (Math.Abs(c) + Math.Abs(n) * tall) / 2, ay = (Math.Abs(c) * tall + Math.Abs(n)) / 2, rx = s / 2 - bx, ry = s * tall / 2 - by;
        return rx <= 0 || ry <= 0 ? double.PositiveInfinity : Math.Max(1, Math.Max(ax / rx, ay / ry));
    }

    public Steady(Shake s, Clip c, (double, double) beyond = default)
    {
        (times, tall) = (s.Times, s.Tall);
        var t = times;
        var n = t.Length;
        var (most, slow) = Limits(Math.Clamp(c.Steady, 0, 1));
        double pace = Math.Clamp(c.Span / Math.Max(0.01, c.Length), 0.25, 4), top = slow * pace;
        var way = Enumerable.Range(0, n).Select(s.At).ToArray();
        // The correction towards a way without movements quicker than a width of time.
        Move[] Smooth(double width)
        {
            var made = new Move[n];
            Parallel.For(0, n, i =>
            {
                var sum = default(Move);
                var total = 0.0;
                void Add(Move v, double d) { var k = Math.Exp(-d * d / (2 * width * width)); sum += v * k; total += k; }
                for (var j = i; j >= 0 && t[i] - t[j] < 3 * width; j--) Add(way[j], t[i] - t[j]);
                for (var j = i + 1; j < n && t[j] - t[i] < 3 * width; j++) Add(way[j], t[j] - t[i]);
                // Beyond both ends the movement goes on as it was.
                for (var j = 1; j < n && t[i] + t[j] - 2 * t[0] < 3 * width; j++) Add(way[0] * 2 - way[j], t[i] + t[j] - 2 * t[0]);
                for (var j = n - 2; j >= 0 && 2 * t[^1] - t[j] - t[i] < 3 * width; j--) Add(way[^1] * 2 - way[j], 2 * t[^1] - t[j] - t[i]);
                made[i] = sum * (1 / total) - way[i];
            });
            return made;
        }
        double[] Around(double[] v, double x, Func<ArraySegment<double>, double> f)
        {
            int a = 0, b = 0;
            var o = new double[n];
            for (var i = 0; i < n; i++)
            {
                while (t[i] - t[a] > x) a++;
                while (b + 1 < n && t[b + 1] - t[i] <= x) b++;
                o[i] = f(new(v, a, b - a + 1));
            }
            return o;
        }
        // Better than on the Mac: in a quick turn the way is less calm, as with a gyroscope, but the trembling goes away all the same. There the whole correction got weaker.
        List<double> widths = [Math.Min(0.03, top / 2)];
        while (widths[^1] * 2 < top * 0.8) widths.Add(widths[^1] * 2);
        widths.Add(top);
        var ways = widths.Select(Smooth).ToArray();
        double steps = widths.Count - 1;
        Move Aim(int i, double u) { var k = Math.Min(widths.Count - 2, (int)u); return ways[k][i] + (ways[k + 1][i] - ways[k][i]) * (u - k); }
        var calm = Enumerable.Range(0, n).Select(i =>
        {
            bool Ok(double u) => Needed(Aim(i, u), tall) <= most;
            var good = 0.0;
            while (good < steps && Ok(good + 1)) good++;
            if (good >= steps) return good;
            var bad = good + 1;
            for (var k = 0; k < 6; k++) { var x = (good + bad) / 2; if (Ok(x)) good = x; else bad = x; }
            return good;
        }).ToArray();
        // The change comes slowly, so it is not seen as a jerk.
        var far = 0.6 * pace + 0.5 * top;
        calm = Around(Around(Around(calm, far, v => v.Min()), far / 2, v => v.Average()), far / 2, v => v.Average());
        var all = Enumerable.Range(0, n).Select(i => Aim(i, calm[i])).ToArray();
        // Where even that is more than there is to spare, the picture is held less.
        var free = all.Select(m =>
        {
            if (Needed(m, tall) <= most) return 1.0;
            double low = 0, high = 1;
            for (var i = 0; i < 14; i++) { var k = (low + high) / 2; if (Needed(m * k, tall) > most) high = k; else low = k; }
            return low;
        }).ToArray();
        if (free.Any(k => k < 1))
        {
            var held = Around(Around(free, 0.4, v => v.Min()), 0.4, v => v.Average());
            for (var i = 0; i < n; i++) all[i] *= held[i];
        }
        moves = all;
        // Only the part that is shown decides about the enlargement.
        var (from, to) = Glide.Span(c, beyond);
        Zoom = Math.Min(most * 1.02, Enumerable.Range(0, n).Where(i => t[i] >= from - 0.05 && t[i] <= to + 0.05).Select(i => Needed(all[i], tall)).DefaultIfEmpty(1).Max() * 1.002);
    }

    public Move At(double t)
    {
        if (t <= times[0]) return moves[0];
        if (t >= times[^1]) return moves[^1];
        var i = Array.BinarySearch(times, t) is var j && j < 0 ? ~j - 1 : j;
        return moves[i] + (moves[i + 1] - moves[i]) * ((t - times[i]) / (times[i + 1] - times[i]));
    }

    public float[] Net(double t)
    {
        var m = At(t);
        double k = 1 / (Math.Exp(m.Size) * Zoom), c = Math.Cos(m.Turn) * k, s = Math.Sin(m.Turn) * k;
        var all = new float[Glide.Columns * Glide.Lines * 2];
        for (var i = 0; i < all.Length / 2; i++)
        {
            double x = (double)(i % Glide.Columns) / (Glide.Columns - 1) - 0.5 - m.X * Zoom, y = ((double)(i / Glide.Columns) / (Glide.Lines - 1) - 0.5) * tall - m.Y * Zoom;
            (all[2 * i], all[2 * i + 1]) = ((float)(c * x + s * y + 0.5), (float)((c * y - s * x) / tall + 0.5));
        }
        return all;
    }
}
