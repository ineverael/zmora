namespace Zmora.Rdzen;

// How the background behind an object is found again. A line by line counterpart of the second half of Usuwanie.swift: a change here needs the same change there.

/// Three by three numbers, row after row.
readonly record struct Grid3(double A, double B, double C, double D, double E, double F, double G, double H, double I)
{
    public static readonly Grid3 One = new(1, 0, 0, 0, 1, 0, 0, 0, 1);
    public static Grid3 operator *(Grid3 m, Grid3 n) => new(
        m.A * n.A + m.B * n.D + m.C * n.G, m.A * n.B + m.B * n.E + m.C * n.H, m.A * n.C + m.B * n.F + m.C * n.I,
        m.D * n.A + m.E * n.D + m.F * n.G, m.D * n.B + m.E * n.E + m.F * n.H, m.D * n.C + m.E * n.F + m.F * n.I,
        m.G * n.A + m.H * n.D + m.I * n.G, m.G * n.B + m.H * n.E + m.I * n.H, m.G * n.C + m.H * n.F + m.I * n.I);
    public Grid3 Inverse
    {
        get
        {
            double a = E * I - F * H, b = F * G - D * I, c = D * H - E * G, k = 1 / (A * a + B * b + C * c);
            return new(a * k, (C * H - B * I) * k, (B * F - C * E) * k, b * k, (A * I - C * G) * k, (C * D - A * F) * k, c * k, (B * G - A * H) * k, (A * E - B * D) * k);
        }
    }
    public (double X, double Y) To(double x, double y) { var z = G * x + H * y + I; return ((A * x + B * y + C) / z, (D * x + E * y + F) / z); }
}

/// The place of one object in one frame: an affine way from pixels of the small picture to a unit figure.
struct Spot
{
    public double A, B, C, D, X, Y, Band, Ramp;
    public bool Round;
    public double X0, Y0, X1, Y1;       // everything that changes, in pixels of the small picture
    static double Ease(double t) { t = Math.Clamp(t, 0, 1); return t * t * (3 - 2 * t); }
    public readonly double Far(double u, double v) { double p = A * u + C * v + X, q = B * u + D * v + Y; return Round ? Math.Sqrt(p * p + q * q) : Math.Max(Math.Abs(p), Math.Abs(q)); }
    public readonly double Weight(double u, double v) => Ease((1 + Band - Far(u, v)) / Band);
    /// 0 where the object still covers the background, 1 a little beyond it.
    public readonly double Open(double u, double v) => Ease((Far(u, v) - 1 - Band) / Ramp);
    public static bool Clear(Spot[] all, double u, double v, double least = 0.99) { foreach (ref readonly var s in all.AsSpan()) if (!(s.Open(u, v) > least)) return false; return true; }
}

/// A frame made small, with ever smaller copies of its brightness.
sealed class Small
{
    public readonly int W, H;
    public readonly List<float[]> Y;
    public readonly float[] U, V;
    public Small(int w, int h, float[] y, float[] u, float[] v)
    {
        (W, H, U, V, Y) = (w, h, u, v, [y]);
        for (int x = w, z = h; Math.Min(x, z) >= 48; (x, z) = (x / 2, z / 2))
        {
            int n = x / 2, m = z / 2;
            float[] last = Y[^1], o = new float[n * m];
            for (var j = 0; j < m; j++) for (var i = 0; i < n; i++) { var k = 2 * j * x + 2 * i; o[j * n + i] = (last[k] + last[k + 1] + last[k + x] + last[k + x + 1]) * 0.25f; }
            Y.Add(o);
        }
    }
    /// Between pixels.
    public static double Mix(float[] p, int w, int h, double x, double y, int skip = 0)
    {
        double u = Math.Min(w - 1.001, Math.Max(0, x)), v = Math.Min(h - 1.001, Math.Max(0, y));
        int i = (int)u, j = (int)v, q = skip + j * w + i;
        float a = (float)(u - i), b = (float)(v - j);
        return (p[q] * (1 - a) + p[q + 1] * a) * (1 - b) + (p[q + w] * (1 - a) + p[q + w + 1] * a) * b;
    }
    public double Light(double x, double y) => Mix(Y[0], W, H, x, y);
    public double Blue(double x, double y) => Mix(U, W / 2, H / 2, (x + 0.5) / 2 - 0.5, (y + 0.5) / 2 - 0.5);
    public double Red(double x, double y) => Mix(V, W / 2, H / 2, (x + 0.5) / 2 - 0.5, (y + 0.5) / 2 - 0.5);
}

/// Fits one frame to another around the object, with the object itself left out.
/// Way: pixels of the small picture here to there. Brightness here = gain × there + bias, colour here = there + (u, v). Error: what still differs right around the object, against the contrast there.
readonly record struct Fit3(Grid3 Way, double Gain = 1, double Bias = 0, double U = 0, double V = 0, double Error = 0)
{
    static readonly double[] parts = [3e-4, 3e-4, 1e-6, 3e-4, 3e-4, 1e-6, 3e-3, 3e-3];

    /// mine: the object in question. here, there: all objects in both frames.
    public static Fit3 Find(Small a, Small b, Fit3 start, in Spot mine, Spot[] here, Spot[] there, int top, int looks = 7)
    {
        // The surroundings: a few sizes of the object, at least a third of the picture.
        double cx = Math.Min(a.W, Math.Max(0, (mine.X0 + mine.X1) / 2)), cy = Math.Min(a.H, Math.Max(0, (mine.Y0 + mine.Y1) / 2)), rx = Math.Max(a.W * 0.17, (mine.X1 - mine.X0) * 1.1), ry = Math.Max(a.H * 0.22, (mine.Y1 - mine.Y0) * 1.1);
        double x0 = Math.Max(1, cx - rx), x1 = Math.Min(a.W - 2, cx + rx), y0 = Math.Max(1, cy - ry), y1 = Math.Min(a.H - 2, cy + ry);
        if (!(x1 - x0 > 8 && y1 - y0 > 8)) return start;
        double r = Math.Max(x1 - x0, y1 - y0) / 2, mx = (x0 + x1) / 2, my = (y0 + y1) / 2;
        // Around the middle, in units of the surroundings, all unknowns have a similar size.
        var c = new Grid3(1 / r, 0, -mx / r, 0, 1 / r, -my / r, 0, 0, 1);
        var d = c.Inverse;
        var n = c * start.Way * d;
        double[] p = [n.A / n.I, n.B / n.I, n.C / n.I, n.D / n.I, n.E / n.I, n.F / n.I, n.G / n.I, n.H / n.I, start.Gain, start.Bias], origin = [.. p];
        (origin[8], origin[9]) = (1, 0);
        double[] A = new double[100], g = new double[10], J = new double[10];
        List<(double X, double Y, float I, double W)> points = [];
        for (var level = Math.Min(top, Math.Min(a.Y.Count, b.Y.Count) - 1); level >= 0; level--)
        {
            double k = 1 << level, step = Math.Max(1, Math.Sqrt((x1 - x0) * (y1 - y0) / (k * k) / 9000));
            int w = a.W >> level, bw = b.W >> level, bh = b.H >> level;
            points.Clear();
            for (var y = y0 / k + 0.5; y < y1 / k - 0.5; y += step)
                for (var x = x0 / k + 0.5; x < x1 / k - 0.5; x += step)
                {
                    int i = (int)x, j = (int)y;
                    double u = (i + 0.5) * k - 0.5, v = (j + 0.5) * k - 0.5;
                    if (!Spot.Clear(here, u, v)) continue;
                    var f = (mine.Far(u, v) - 1) / 2.5;
                    points.Add(((u - mx) / r, (v - my) / r, a.Y[level][j * w + i], 1 / (1 + f * f)));
                }
            if (points.Count <= 60) continue;
            var sigma = 0.1;
            for (var look = 0; look < looks; look++)
            {
                Array.Clear(A);
                Array.Clear(g);
                double miss = 0, mass = 0, slope = p[8] * r / k;
                var s = b.Y[level];
                foreach (var e in points)
                {
                    double z = 1 / (p[6] * e.X + p[7] * e.Y + 1), X = (p[0] * e.X + p[1] * e.Y + p[2]) * z, Y = (p[3] * e.X + p[4] * e.Y + p[5]) * z, u = X * r + mx, v = Y * r + my, i = (u + 0.5) / k - 0.5, j = (v + 0.5) / k - 0.5;
                    if (!(i > 1 && j > 1 && i < bw - 2 && j < bh - 2) || !Spot.Clear(there, u, v)) continue;
                    var t = Small.Mix(s, bw, bh, i, j);
                    double gx = (Small.Mix(s, bw, bh, i + 0.5, j) - Small.Mix(s, bw, bh, i - 0.5, j)) * slope, gy = (Small.Mix(s, bw, bh, i, j + 0.5) - Small.Mix(s, bw, bh, i, j - 0.5)) * slope;
                    double left = e.I - p[8] * t - p[9], q = left / sigma, near = 1 + q * q, o = e.W / (near * near), m = -(gx * X + gy * Y) * z;
                    (J[0], J[1], J[2], J[3], J[4], J[5], J[6], J[7], J[8], J[9]) = (gx * e.X * z, gx * e.Y * z, gx * z, gy * e.X * z, gy * e.Y * z, gy * z, m * e.X, m * e.Y, t, 1);
                    for (var x = 0; x < 10; x++) { var f = J[x] * o; g[x] += f * left; for (var y = x; y < 10; y++) A[x * 10 + y] += f * J[y]; }
                    miss += Math.Abs(left) * e.W;
                    mass += e.W;
                }
                if (!(mass > 20)) break;
                sigma = Math.Max(0.008, 2.2 * miss / mass);
                // Where nothing shows a movement, it stays as guessed.
                var mean = 1e-9 * mass;
                for (var x = 0; x < 8; x++) mean += A[x * 11] / 8;
                for (var x = 0; x < 10; x++)
                {
                    var hold = x < 8 ? parts[x] * mean : mass * 1e-3;
                    A[x * 11] += hold + 1e-12;
                    g[x] += hold * (origin[x] - p[x]);
                    for (var y = 0; y < x; y++) A[x * 10 + y] = A[y * 10 + x];
                }
                if (!Solve(A, g)) break;
                var most = 0.0;
                for (var x = 0; x < 10; x++) { p[x] += g[x]; if (x < 8) most = Math.Max(most, Math.Abs(g[x]) * r / k); }
                if (look > 1 && most < 0.01) break;
            }
            if (!p.All(double.IsFinite) || !(Math.Abs(p[0] - 1) < 0.7 && Math.Abs(p[4] - 1) < 0.7 && Math.Abs(p[6]) < 0.5 && Math.Abs(p[7]) < 0.5 && p[8] is >= 0.3 and <= 3)) return start;
        }
        return (start with { Way = d * new Grid3(p[0], p[1], p[2], p[3], p[4], p[5], p[6], p[7], 1) * c, Gain = p[8], Bias = p[9] }).Measured(a, b, mine, here, there);
    }

    /// Difference of colour, and how well the ring around the object fits.
    Fit3 Measured(Small a, Small b, in Spot mine, Spot[] here, Spot[] there)
    {
        double wide = Math.Max(mine.Ramp * 3, 0.6) * 0.5, ex = (mine.X1 - mine.X0) * wide + 4, ey = (mine.Y1 - mine.Y0) * wide + 4;
        int x0 = Math.Max(1, (int)(mine.X0 - ex)), x1 = Math.Min(a.W - 2, (int)(mine.X1 + ex)), y0 = Math.Max(1, (int)(mine.Y0 - ey)), y1 = Math.Min(a.H - 2, (int)(mine.Y1 + ey));
        if (x1 <= x0 || y1 <= y0) return this;
        var step = Math.Max(1, (int)Math.Sqrt((x1 - x0) * (y1 - y0) / 6000));
        double n = 0, s = 0, s2 = 0, e = 0, du = 0, dv = 0;
        for (var y = y0; y < y1; y += step)
            for (var x = x0; x < x1; x += step)
            {
                double u = x, v = y;
                if (!(mine.Far(u, v) < 1 + mine.Band + mine.Ramp + 2 * wide) || !Spot.Clear(here, u, v)) continue;
                var (i, j) = Way.To(u, v);
                if (!(i > 1 && j > 1 && i < b.W - 2 && j < b.H - 2) || !Spot.Clear(there, i, j)) continue;
                double t = a.Y[0][y * a.W + x], left = t - Gain * b.Light(i, j) - Bias;
                (n, s, s2, e, du, dv) = (n + 1, s + t, s2 + t * t, e + left * left, du + a.Blue(u, v) - b.Blue(i, j), dv + a.Red(u, v) - b.Red(i, j));
            }
        return n > 12 ? this with { U = du / n, V = dv / n, Error = Math.Sqrt(e / n) / (Math.Sqrt(Math.Max(0, s2 / n - s * s / n / n)) + 0.03) } : this with { Error = 1 };
    }

    /// The answer takes the place of g.
    public static bool Solve(double[] A, double[] g)
    {
        var n = g.Length;
        for (var i = 0; i < n; i++)
        {
            var s = A[i * n + i];
            for (var k = 0; k < i; k++) s -= A[i * n + k] * A[i * n + k];
            if (!(s > 1e-14)) return false;
            var d = A[i * n + i] = Math.Sqrt(s);
            for (var j = i + 1; j < n; j++) { var t = A[j * n + i]; for (var k = 0; k < i; k++) t -= A[j * n + k] * A[i * n + k]; A[j * n + i] = t / d; }
        }
        for (var i = 0; i < n; i++) { var t = g[i]; for (var k = 0; k < i; k++) t -= A[i * n + k] * g[k]; g[i] = t / A[i * n + i]; }
        for (var i = n - 1; i >= 0; i--) { var t = g[i]; for (var k = i + 1; k < n; k++) t -= A[k * n + i] * g[k]; g[i] = t / A[i * n + i]; }
        return true;
    }
}

/// Everything for one recording: first it looks at all frames, then it draws any of them.
sealed class Eraser
{
    /// A frame that lends its background. Drawn: the object this picture was invented for.
    sealed class Key(int frame, double time, Small small, int objects)
    {
        public readonly int Frame = frame;
        public readonly double Time = time;
        public readonly Small Small = small;
        public bool Clean = true;
        public readonly Tile?[] Cuts = new Tile?[objects];
        public int Drawn = -1;
    }
    readonly record struct Use(Key Key, Fit3 Fit, double Away, Spot[] Hidden, bool Drawn, Tile Tile);

    readonly Media media;
    readonly Many<Erase> all;
    readonly Trail?[] paths;
    readonly int shrink, w, h;
    readonly List<double> times = [];
    List<Key> keys = [];
    readonly List<Grid3>[] chain;               // for every object, from every frame to the first one
    readonly double[][][] tint;                 // patches: a slope of difference for every frame and channel
    public readonly int Width, Height;
    public readonly Filling[] Ways;
    /// Places found for patches, parts of the upright picture.
    public readonly (double X, double Y)?[] Moves;
    /// Called for every frame. It may wait, or throw to break off.
    public Action? Tick { get; init; }

    /// longest: the longer side of a smaller picture, for a trial.
    public Eraser(Media m, Many<Erase> e, int? longest = null)
    {
        if (!m.HasPicture) throw new Failure(Tr("Brak obrazu."));
        if (e.Count == 0 || !e.All(x => x.Valid)) throw new Failure(Tr("Zaznacz obiekt do usunięcia."));
        (media, all, Ways, Moves, tint) = (m, e, [.. e.Select(x => x.Way)], new (double, double)?[e.Count], new double[e.Count][][]);
        using (var karta = new Karta())
        using (var film = new Nagranie(karta, m))
        {
            film.Seek(0);
            using var p = film.Next() ?? throw new Failure(Tr("Nie można odczytać filmu."));
            (Width, Height) = ((int)p.Texture.Description.Width, (int)p.Texture.Description.Height);
        }
        if (longest is { } side && side < Math.Max(Width, Height))
        {
            var k = (double)side / Math.Max(Width, Height);
            (Width, Height) = (Math.Max(32, (int)Math.Round(Width * k / 2) * 2), Math.Max(32, (int)Math.Round(Height * k / 2) * 2));
        }
        shrink = Math.Max(1, (int)Math.Ceiling(Math.Max(Width, Height) / (longest == null ? 960.0 : 640)));
        (w, h) = (Width / (2 * shrink) * 2, Height / (2 * shrink) * 2);
        paths = [.. e.Select(x => x.Trail is { } t ? Follow.Calmed(t, 0.05) : null)];
        chain = [.. e.Select(_ => new List<Grid3>())];
    }

    /// Every frame from one moment to another, with its number when it is known.
    void Read(double from, double to, Action<Plate, double> f)
    {
        using var karta = new Karta();
        using var film = new Nagranie(karta, media);
        using var ferry = new Ferry(karta, Width, Height);
        film.Seek(from);
        var last = double.NegativeInfinity;
        while (film.Next() is { } picture)
        {
            using var p = picture;
            if (p.Source > to + 0.0005) break;
            if (p.Source <= last) continue;
            Tick?.Invoke();
            f(ferry.Down(p), last = p.Source);
        }
    }
    int Index(double t)
    {
        var i = times.BinarySearch(t);
        if (i < 0) i = ~i;
        if (i < times.Count && Math.Abs(times[i] - t) < 0.0006) return i;
        return i > 0 && Math.Abs(times[i - 1] - t) < 0.0006 ? i - 1 : -1;
    }
    /// Frames already met, from one to another.
    void Again(int first, int last, Action<Plate, int> f) => Read(times[first] + 0.0002, times[last], (p, t) => { if (Index(t) is >= 0 and var i) f(p, i); });

    // MARK: where the objects are

    Spot At(int n, double t)
    {
        var e = all[n];
        double x = e.X, y = e.Y, k = 1;
        if (paths[n] is { } path && e.Trail is { } raw)
        {
            var (now, first) = (path.At(t), path.At(raw.From));
            (x, y, k) = (x + now.X - first.X, y + now.Y - first.Y, Math.Clamp(now.Size / first.Size, 0.1, 8));
        }
        double W = media.Width, H = media.Height, s = (media.Turn is 90 or 270 ? H : W) / Width * shrink;
        // Half the size of the part that is replaced completely, never less than a pixel and a half of the small picture.
        double hx = Math.Max(1.5 * s, e.Width * k * W / 2 * (1 + e.Grow)), hy = Math.Max(1.5 * s, e.Height * k * H / 2 * (1 + e.Grow)), r = -e.Angle * Math.PI / 180, cos = Math.Cos(r), sin = Math.Sin(r);
        (double X, double Y) Place(double i, double j)
        {
            var (u, v) = Follow.Upright(media.Turn, (i + 0.5) * shrink / Width, (j + 0.5) * shrink / Height);
            (u, v) = ((u - x) * W, (v - y) * H);
            return ((u * cos - v * sin) / hx, (u * sin + v * cos) / hy);
        }
        var (o, right, low) = (Place(0, 0), Place(1, 0), Place(0, 1));
        var least = Math.Min(hx, hy) / s;
        var z = new Spot { A = right.X - o.X, B = right.Y - o.Y, C = low.X - o.X, D = low.Y - o.Y, X = o.X, Y = o.Y, Round = e.Round, Band = Math.Max(e.Soft, 1.5 / least), Ramp = Math.Max(0.08, 2 / least) };
        // The corners of the figure, back in the small picture.
        double edge = 1 + z.Band, det = z.A * z.D - z.B * z.C;
        (z.X0, z.Y0, z.X1, z.Y1) = (1e9, 1e9, -1e9, -1e9);
        foreach (var (a, b) in new[] { (-edge, -edge), (edge, -edge), (edge, edge), (-edge, edge) })
        {
            double p = a - z.X, q = b - z.Y, i = (z.D * p - z.C * q) / det, j = (z.A * q - z.B * p) / det;
            (z.X0, z.Y0, z.X1, z.Y1) = (Math.Min(z.X0, i - 1), Math.Min(z.Y0, j - 1), Math.Max(z.X1, i + 1), Math.Max(z.Y1, j + 1));
        }
        return z;
    }
    /// Nothing when the place is not known.
    Spot? Seen(int n, double t) => all[n].Known is var k && t >= k.From && t <= k.To ? At(n, t) : null;
    Spot[] Spots(double t) => [.. Enumerable.Range(0, all.Count).Select(n => Seen(n, t)).OfType<Spot>()];
    /// A moment is clean when the place of every object is known, or the object had left the picture before it was lost.
    bool Clean(double t)
    {
        for (var n = 0; n < all.Count; n++)
        {
            var k = all[n].Known;
            if (t >= k.From && t <= k.To) continue;
            var b = At(n, t < k.From ? k.From + 0.06 : k.To - 0.06);
            double x = (b.X1 - b.X0) * 0.2, y = (b.Y1 - b.Y0) * 0.2;
            if (!(b.X0 < x || b.Y0 < y || b.X1 > w - x || b.Y1 > h - y)) return false;
        }
        return true;
    }
    bool Inside(in Spot s) => s.X1 > 1 && s.Y1 > 1 && s.X0 < w - 2 && s.Y0 < h - 2;
    /// The way to the clean place, in pixels of the small picture.
    (double X, double Y) Shift(int n, double t)
    {
        var e = all[n];
        var k = paths[n] is { } p && e.Trail is { } raw ? p.At(t).Size / p.At(raw.From).Size : 1;
        double x = (Moves[n]?.X ?? e.FromX) * k, y = (Moves[n]?.Y ?? e.FromY) * k;
        var (u, v) = media.Turn switch { 90 => (y, -x), 180 => (-x, -y), 270 => (-y, x), _ => (x, y) };
        return (u * Width / shrink, v * Height / shrink);
    }

    // MARK: looking

    /// The first look: how the background moves around every object.
    public void Study(double from, double to, Action<double>? progress = null)
    {
        times.Clear();
        keys.Clear();
        foreach (var c in chain) c.Clear();
        var gap = Math.Max(0.19, (to - from) / 64);
        Small? last = null;
        Spot[] before = [];
        var speed = Enumerable.Repeat(new Fit3(Grid3.One), all.Count).ToArray();
        Read(from, to, (b, t) =>
        {
            var s = b.Small(shrink);
            var hidden = Spots(t);
            Parallel.For(0, all.Count, n =>
            {
                if (last == null) { chain[n].Add(Grid3.One); return; }
                // From this frame to the one before. The last movement is the best first guess.
                speed[n] = Fit3.Find(s, last, speed[n] with { Gain = 1, Bias = 0 }, At(n, t), hidden, before, 4);
                chain[n].Add(chain[n][^1] * speed[n].Way);
            });
            if (keys.Count == 0 || t - keys[^1].Time >= gap - 0.004) keys.Add(new(times.Count, t, s, all.Count) { Clean = Clean(t) });
            times.Add(t);
            (last, before) = (s, hidden);
            if (times.Count % 8 == 0) progress?.Invoke(Math.Clamp((t - from) / Math.Max(0.1, to - from), 0, 1));
        });
        if (times.Count < 2) throw new Failure(Tr("Za mało klatek w tym ujęciu."));
    }
    Grid3 Guess(int n, int f, Key k) => chain[n][k.Frame].Inverse * chain[n][f];
    readonly record struct Edge(double X0, double Y0, double X1, double Y1);
    Edge Whole => new(0, 0, w - 1, h - 1);
    Edge Border(Tile c) => new((double)c.X / shrink, (double)c.Y / shrink, (double)(c.X + c.W) / shrink - 1, (double)(c.Y + c.H) / shrink - 1);
    static double Open(Spot[]? hidden, double i, double j, in Edge e)
    {
        var m = Math.Min(Math.Min(i - e.X0, j - e.Y0), Math.Min(e.X1 - i, e.Y1 - j)) / 2;
        if (!(m > 0)) return 0;
        var o = Math.Min(1, m);
        if (hidden != null) foreach (ref readonly var s in hidden.AsSpan()) { o = Math.Min(o, s.Open(i, j)); if (o == 0) return 0; }
        return o;
    }
    const int Many = 5;         // four moments share a place, the fifth says where their part ends

    /// The nearest moments that see the place, for a set of points. Blind: the part that is never seen.
    (List<Key> Uses, double Blind, int Count) Plan(int n, int f, bool drawn, int most = 700)
    {
        if (Seen(n, times[f]) is not { } s || !Inside(s)) return ([], 0, 0);
        var step = Math.Max(1, Math.Sqrt((s.X1 - s.X0) * (s.Y1 - s.Y0) / most));
        List<(double X, double Y)> points = [];
        for (var y = Math.Max(0, s.Y0); y < Math.Min(h - 1, s.Y1); y += step) for (var x = Math.Max(0, s.X0); x < Math.Min(w - 1, s.X1); x += step) if (s.Weight(x, y) > 0.02) points.Add((x, y));
        if (points.Count == 0) return ([], 0, 0);
        var near = keys.Where(k => drawn ? k.Drawn == n : k.Drawn < 0 && k.Clean).Select(k => (Key: k, Away: Math.Max(0.02, Math.Abs(k.Time - times[f])))).OrderBy(x => x.Away).ToList();
        var who = points.Select(_ => new List<(double Away, int Key)>(Many + 1)).ToArray();
        var seen = new bool[points.Count];
        for (var m = 0; m < near.Count; m++)
        {
            var (k, away) = near[m];
            var way = Guess(n, f, k);
            var hidden = drawn ? null : Spots(k.Time);
            var edge = drawn ? Border(k.Cuts[n]!) : Whole;
            var any = false;
            for (var p = 0; p < points.Count; p++)
            {
                if (who[p].Count >= Many && who[p][Many - 1].Away <= away) continue;
                any = true;
                var (i, j) = way.To(points[p].X, points[p].Y);
                var o = Open(hidden, i, j, edge);
                if (!(o > 0.01)) continue;
                if (o > 0.5) seen[p] = true;
                var d = away / o;
                var at = who[p].FindIndex(x => x.Away > d);
                who[p].Insert(at < 0 ? who[p].Count : at, (d, m));
                if (who[p].Count > Many) who[p].RemoveAt(Many);
            }
            if (!any) break;
        }
        var few = Math.Max(1, points.Count / 100);
        var best = who.SelectMany(p => p.Take(Many - 1)).GroupBy(x => x.Key).Where(g => g.Count() >= few).OrderByDescending(g => g.Count()).Take(14).Select(g => g.Key).Order();
        return ([.. best.Select(m => near[m].Key)], (double)seen.Count(x => !x) / points.Count, points.Count);
    }

    /// Real background seen, over the whole time, and how well the surroundings fit at some of the moments.
    public (double Cover, double Error) Judge(int n)
    {
        var real = keys.Where(k => k.Drawn < 0).ToList();
        double blind = 0, count = 0;
        List<double> errors = [];
        for (var i = 0; i < real.Count; i += Math.Max(1, real.Count / 14))
        {
            Tick?.Invoke();
            var k = real[i];
            var p = Plan(n, k.Frame, false);
            if (p.Count == 0 || Seen(n, k.Time) is not { } s) continue;
            blind += p.Blind * p.Count;
            count += p.Count;
            var here = Spots(k.Time);
            foreach (var u in p.Uses.Where(u => u != k).OrderBy(u => Math.Abs(u.Time - k.Time)).Take(3)) errors.Add(Fit3.Find(k.Small, u.Small, new(Guess(n, k.Frame, u)), s, here, Spots(u.Time), 1).Error);
        }
        errors.Sort();
        return (count > 0 ? 1 - blind / count : 0, errors.Count == 0 ? 0 : errors[errors.Count * 3 / 4]);
    }

    // MARK: patches

    /// The most similar place near the object, then how its light differs over time. Gives how badly it fits.
    public double Patch(int n, bool search)
    {
        var real = keys.Where(k => k.Drawn < 0 && Seen(n, k.Time) is { } s && Inside(s)).ToList();
        if (real.Count == 0) return 1;
        if (search)
        {
            var e = all[n];
            var at = e.Trail?.From ?? times[times.Count / 2];
            var tall = (double)media.Height / media.Width;
            List<Key> some = [real.MinBy(k => Math.Abs(k.Time - at))!];
            for (var i = 0; i < real.Count; i += Math.Max(1, real.Count / 4)) some.Add(real[i]);
            var best = double.PositiveInfinity;
            (double, double) found = default;
            foreach (var far in new[] { 1.25, 1.6, 2.1, 2.8 })
                for (var a = 0; a < 16; a++)
                {
                    Tick?.Invoke();
                    double r = a * Math.PI / 8, k = (1 + e.Grow) * (1 + e.Soft) * far, dx = Math.Cos(r) * e.Width * k, dy = Math.Sin(r) * e.Height * k;
                    if (Math.Abs(dx) > 1 || Math.Abs(dy) > 1) continue;
                    Moves[n] = (dx, dy);
                    var cost = some.Max(k => Ring(n, k.Small, k.Time)?.Error ?? 9) + 0.01 * Math.Sqrt(dx * dx + dy * tall * dy * tall) / Math.Max(e.Width, e.Height * tall);
                    if (cost < best) (best, found) = (cost, (dx, dy));
                }
            Moves[n] = best < 9 ? found : null;
        }
        var marks = real.Select(k => Ring(n, k.Small, k.Time)?.Error ?? 1).Order().ToList();
        return marks[marks.Count * 3 / 4];
    }
    /// Brightness and colour of the ring against the ring around the clean place: a slope for every channel.
    (double[] Slope, double Error)? Ring(int n, Small s, double t)
    {
        if (Seen(n, t) is not { } p) return null;
        var (dx, dy) = Shift(n, t);
        Spot[] others = [.. Enumerable.Range(0, all.Count).Where(i => i != n).Select(i => Seen(i, t)).OfType<Spot>()];
        // The clean place must lie in the picture and not on an object.
        double vx0 = Math.Max(0, p.X0), vx1 = Math.Min(w - 1, p.X1), vy0 = Math.Max(0, p.Y0), vy1 = Math.Min(h - 1, p.Y1);
        if (!(vx1 > vx0 && vy1 > vy0 && vx0 + dx >= 0 && vy0 + dy >= 0 && vx1 + dx <= w - 1 && vy1 + dy <= h - 1)) return null;
        for (var j = 0; j <= 8; j++)
            for (var i = 0; i <= 8; i++)
            {
                double x = vx0 + (vx1 - vx0) * i / 8, y = vy0 + (vy1 - vy0) * j / 8;
                if (p.Weight(x, y) > 0 && (p.Open(x + dx, y + dy) <= 0 || !Spot.Clear(others, x + dx, y + dy, 0))) return null;
            }
        double cx = (p.X0 + p.X1) / 2, cy = (p.Y0 + p.Y1) / 2, rx = (p.X1 - p.X0) / 2, ry = (p.Y1 - p.Y0) / 2;
        double[][] A = [new double[9], new double[9], new double[9]], g = [new double[3], new double[3], new double[3]];
        List<(double A, double B, double Off, double Mine)> list = [];
        var step = Math.Max(1, (int)Math.Sqrt(rx * ry * 4 / 2500));
        for (var y = Math.Max(1, (int)(cy - ry * 1.5 - 3)); y < Math.Min(h - 2, (int)(cy + ry * 1.5 + 3)); y += step)
            for (var x = Math.Max(1, (int)(cx - rx * 1.5 - 3)); x < Math.Min(w - 2, (int)(cx + rx * 1.5 + 3)); x += step)
            {
                double u = x, v = y, f = p.Far(u, v), i = u + dx, j = v + dy;
                if (!(f > 1 + p.Band && f < 1 + p.Band + Math.Max(0.35, 2 * p.Ramp) && i > 1 && j > 1 && i < w - 2 && j < h - 2 && p.Open(i, j) > 0.9) || !Spot.Clear(others, u, v, 0.9) || !Spot.Clear(others, i, j, 0.9)) continue;
                double a = (u - cx) / rx, b = (v - cy) / ry, mine = s.Y[0][y * w + x];
                double[] at = [1, a, b], off = [mine - s.Light(i, j), s.Blue(u, v) - s.Blue(i, j), s.Red(u, v) - s.Red(i, j)];
                list.Add((a, b, off[0], mine));
                for (var k = 0; k < 3; k++) for (var r = 0; r < 3; r++) { g[k][r] += at[r] * off[k]; for (var o = 0; o < 3; o++) A[k][r * 3 + o] += at[r] * at[o]; }
            }
        if (list.Count <= 8) return null;
        for (var k = 0; k < 3; k++)
        {
            for (var r = 0; r < 3; r++) A[k][r * 4] += 0.02 * list.Count * (r == 0 ? 0.001 : 1);
            if (!Fit3.Solve(A[k], g[k])) return null;
        }
        double mean = list.Average(x => x.Mine), spread = Math.Sqrt(list.Average(x => (x.Mine - mean) * (x.Mine - mean))), left = Math.Sqrt(list.Average(x => Math.Pow(x.Off - g[0][0] - g[0][1] * x.A - g[0][2] * x.B, 2)));
        // Shapes that end at the edge of the patch show at once, so contrast is no excuse here.
        return ([.. g[0], .. g[1], .. g[2]], left / 0.05 * 0.5 + Math.Min(0.1, spread * 0.1));
    }
    void Tints(int n)
    {
        var list = new double[]?[times.Count];
        Again(0, times.Count - 1, (b, f) => list[f] = Ring(n, b.Small(shrink), times[f])?.Slope);
        // The difference may only change slowly, or the patch would flicker.
        tint[n] = [.. Enumerable.Range(0, times.Count).Select(i =>
        {
            var s = new double[9];
            var sum = 0.0;
            for (var j = Math.Max(0, i - 40); j <= Math.Min(times.Count - 1, i + 40); j++)
                if (list[j] is { } x)
                {
                    double d = (times[j] - times[i]) / 0.15, k = Math.Exp(-d * d / 2);
                    sum += k;
                    for (var q = 0; q < 9; q++) s[q] += x[q] * k;
                }
            return sum > 1e-6 ? [.. s.Select(x => x / sum)] : s;
        })];
    }

    // MARK: pieces of other moments

    /// Whole pixels of the full picture around a place of the small one.
    (int X, int Y, int W, int H)? Room(double bx0, double by0, double bx1, double by1, int least)
    {
        int x0 = Math.Max(0, (int)(bx0 * shrink) / 2 * 2), y0 = Math.Max(0, (int)(by0 * shrink) / 2 * 2), x1 = Math.Min(Width & ~1, ((int)(bx1 * shrink) / 2 + 1) * 2), y1 = Math.Min(Height & ~1, ((int)(by1 * shrink) / 2 + 1) * 2);
        return x1 - x0 >= least && y1 - y0 >= least ? (x0, y0, x1 - x0, y1 - y0) : null;
    }
    (int X, int Y, int W, int H)? Room(in Spot p) => Room(p.X0 - 1, p.Y0 - 1, p.X1 + 2, p.Y1 + 2, 4);
    IEnumerable<int> Frames(double from, double to) => Enumerable.Range(0, times.Count).Where(i => times[i] >= from - 0.0005 && times[i] <= to + 0.0005);

    /// Cuts out the pieces of recorded moments that drawing will need between two frames.
    public void Collect(double from, double to, long most = 1_200_000_000, Action<double>? progress = null)
    {
        for (var n = 0; n < all.Count; n++) if (Ways[n] == Filling.Patch) Tints(n);
        while (true)
        {
            var boxes = new Dictionary<int, (int X, int Y, int W, int H)>[all.Count];
            Parallel.For(0, all.Count, n =>
            {
                Dictionary<int, (double X0, double Y0, double X1, double Y1)> mine = [];
                boxes[n] = [];
                if (Ways[n] == Filling.Patch) return;
                foreach (var f in Frames(from, to))
                {
                    if (Seen(n, times[f]) is not { } s) continue;
                    foreach (var k in Plan(n, f, false, 300).Uses)
                    {
                        var way = Guess(n, f, k);
                        foreach (var (x, y) in new[] { (s.X0, s.Y0), (s.X1, s.Y0), (s.X1, s.Y1), (s.X0, s.Y1) })
                        {
                            var (i, j) = way.To(Math.Min(w, Math.Max(0, x)), Math.Min(h, Math.Max(0, y)));
                            var o = mine.TryGetValue(k.Frame, out var had) ? had : (X0: 1e9, Y0: 1e9, X1: -1e9, Y1: -1e9);
                            mine[k.Frame] = (Math.Min(o.X0, i - 5), Math.Min(o.Y0, j - 5), Math.Max(o.X1, i + 5), Math.Max(o.Y1, j + 5));
                        }
                    }
                }
                foreach (var (k, b) in mine) if (Room(b.X0, b.Y0, b.X1, b.Y1, 8) is { } c) boxes[n][k] = c;
            });
            // Too much for the memory: moments further apart will do.
            if (boxes.Sum(b => b.Values.Sum(c => (long)c.W * c.H * 3)) > most && keys.Count > 12) { keys = [.. keys.Where((_, i) => i % 2 == 0)]; continue; }
            var needed = boxes.SelectMany(b => b.Keys).ToHashSet();
            if (needed.Count == 0) return;
            var wanted = keys.Where(k => k.Drawn < 0 && needed.Contains(k.Frame)).ToDictionary(k => k.Frame);
            int first = needed.Min(), last = needed.Max();
            Again(first, last, (b, f) =>
            {
                if (wanted.TryGetValue(f, out var k)) for (var n = 0; n < all.Count; n++) if (boxes[n].TryGetValue(f, out var c)) k.Cuts[n] = b.Tile(c.X, c.Y, c.W, c.H);
                if (f % 8 == 0) progress?.Invoke((double)(f - first) / Math.Max(1, last - first));
            });
            return;
        }
    }
    Use[] Ready(int n, int f, Small s, Spot spot, Spot[] hidden, bool drawn)
    {
        var list = Plan(n, f, drawn).Uses.Where(k => k.Cuts[n] != null).ToList();
        var o = new Use[list.Count];
        Parallel.For(0, list.Count, i =>
        {
            var k = list[i];
            var there = Spots(k.Time);
            o[i] = new(k, Fit3.Find(s, k.Small, new(Guess(n, f, k)), spot, hidden, there, 1, 5), Math.Max(0.02, Math.Abs(k.Time - times[f])), there, drawn, k.Cuts[n]!);
        });
        return [.. o.OrderBy(u => u.Away)];
    }
    double Open(in Use u, double i, double j) => Open(u.Drawn ? null : u.Hidden, i, j, u.Drawn ? Border(u.Tile) : Whole);

    // MARK: drawing

    /// Takes the objects out of one frame. Pixels beyond the soft edges are not touched.
    public void Draw(Plate b, double t)
    {
        var f = Index(t);
        if (f < 0) return;
        var s = b.Small(shrink);
        var hidden = Spots(t);
        for (var n = 0; n < all.Count; n++)
        {
            if (Seen(n, t) is not { } p || !Inside(p) || Room(p) is not { } r) continue;
            if (Ways[n] == Filling.Patch)
            {
                // A patch may reach further than the hole.
                var (dx, dy) = Shift(n, t);
                if (tint[n] != null && Room(Math.Min(p.X0, p.X0 + dx) - 1, Math.Min(p.Y0, p.Y0 + dy) - 1, Math.Max(p.X1, p.X1 + dx) + 2, Math.Max(p.Y1, p.Y1 + dy) + 2, 4) is { } z) Put(b, r, b.Tile(z.X, z.Y, z.W, z.H), p, dx * shrink, dy * shrink, tint[n][f]);
                continue;
            }
            var real = Ready(n, f, s, p, hidden, false);
            var made = Ways[n] == Filling.Drawn ? Ready(n, f, s, p, hidden, true) : [];
            Paint(b, r, p, real, made, Soften(s, p, hidden, [.. real, .. made]), null);
        }
    }

    /// What nobody saw is filled softly from around, on the small picture.
    sealed record Rest(int X, int Y, int W, int H, float[][] C) { public double At(int n, double u, double v) => Small.Mix(C[n], W, H, u - X, v - Y) * 65535; }
    Rest? Soften(Small s, Spot p, Spot[] hidden, Use[] uses)
    {
        double ex = (p.X1 - p.X0) * 0.25 + 4, ey = (p.Y1 - p.Y0) * 0.25 + 4;
        int x0 = Math.Max(0, (int)(p.X0 - ex)), y0 = Math.Max(0, (int)(p.Y0 - ey)), x1 = Math.Min(w - 1, (int)(p.X1 + ex)), y1 = Math.Min(h - 1, (int)(p.Y1 + ey)), W = x1 - x0 + 1, H = y1 - y0 + 1;
        var known = new float[W * H];
        float[][] c = [new float[W * H], new float[W * H], new float[W * H]];
        var blind = false;
        Parallel.For(0, H, j =>
        {
            for (var i = 0; i < W; i++)
            {
                double u = x0 + i, v = y0 + j, o = 1;
                foreach (ref readonly var q in hidden.AsSpan()) o = Math.Min(o, q.Open(u, v));
                var from = (X: u, Y: v);
                Use? use = null;
                if (o < 0.5)
                {
                    foreach (var x in uses)
                    {
                        var z = x.Fit.Way.To(u, v);
                        if (Open(x, z.X, z.Y) > 0.5) { (from, use) = (z, x); break; }
                    }
                    if (use == null) { if (p.Weight(u, v) > 0) blind = true; continue; }
                    if (use.Value.Drawn) continue;
                }
                var src = use?.Key.Small ?? s;
                var fit = use?.Fit ?? new(Grid3.One);
                var at = j * W + i;
                known[at] = 1;
                (c[0][at], c[1][at], c[2][at]) = ((float)(fit.Gain * src.Light(from.X, from.Y) + fit.Bias), (float)(src.Blue(from.X, from.Y) + fit.U), (float)(src.Red(from.X, from.Y) + fit.V));
            }
        });
        return blind && W > 1 && H > 1 ? new(x0, y0, W, H, [.. c.Select(x => Spread(x, known, W, H))]) : null;
    }
    /// Averages of known points in ever larger squares, then back down into the holes.
    static float[] Spread(float[] v, float[] known, int w, int h)
    {
        if (Math.Max(w, h) <= 1 || !known.Any(x => x < 1)) return v;
        int n = (w + 1) / 2, m = (h + 1) / 2;
        float[] a = new float[n * m], k = new float[n * m], o = [.. v];
        for (var j = 0; j < h; j++) for (var i = 0; i < w; i++) { var q = known[j * w + i]; a[j / 2 * n + i / 2] += v[j * w + i] * q; k[j / 2 * n + i / 2] += q; }
        for (var i = 0; i < a.Length; i++) if (k[i] > 0) { a[i] /= k[i]; k[i] = Math.Min(1, k[i]); }
        var up = Spread(a, k, n, m);
        for (var j = 0; j < h; j++)
            for (var i = 0; i < w; i++)
            {
                var t = known[j * w + i];
                if (t >= 1) continue;
                double x = Math.Min(n - 1, Math.Max(0, (i + 0.5) / 2 - 0.5)), y = Math.Min(m - 1, Math.Max(0, (j + 0.5) / 2 - 0.5));
                int X = (int)x, Y = (int)y, X1 = Math.Min(n - 1, X + 1), Y1 = Math.Min(m - 1, Y + 1);
                float fx = (float)(x - X), fy = (float)(y - Y), s = (up[Y * n + X] * (1 - fx) + up[Y * n + X1] * fx) * (1 - fy) + (up[Y1 * n + X] * (1 - fx) + up[Y1 * n + X1] * fx) * fy;
                o[j * w + i] = v[j * w + i] * t + s * (1 - t);
            }
        return o;
    }
    /// Sharp reading between pixels. step: 1 for brightness, 2 for pairs of colour.
    static double Sharp(ushort[] p, int w, int h, int step, int off, double x, double y)
    {
        int i = (int)Math.Floor(x), j = (int)Math.Floor(y);
        double a = x - i, b = y - j;
        static (double, double, double, double) K(double t) { double q = t * t, c = q * t; return (-0.5 * c + q - 0.5 * t, 1.5 * c - 2.5 * q + 1, -1.5 * c + 2 * q + 0.5 * t, 0.5 * c - 0.5 * q); }
        var (u0, u1, u2, u3) = K(a);
        var (v0, v1, v2, v3) = K(b);
        int c0 = Math.Clamp(i - 1, 0, w - 1) * step + off, c1 = Math.Clamp(i, 0, w - 1) * step + off, c2 = Math.Clamp(i + 1, 0, w - 1) * step + off, c3 = Math.Clamp(i + 2, 0, w - 1) * step + off;
        double Row(int r) { var q = Math.Clamp(r, 0, h - 1) * w * step; return p[q + c0] * u0 + p[q + c1] * u1 + p[q + c2] * u2 + p[q + c3] * u3; }
        return Row(j - 1) * v0 + Row(j) * v1 + Row(j + 1) * v2 + Row(j + 2) * v3;
    }
    /// Pixels of either plane in pixels of the small picture.
    (double, double) Place(int plane, int x, int y) { var k = (plane + 1.0) / shrink; return ((x + 0.5) * k - 0.5, (y + 0.5) * k - 0.5); }

    void Put(Plate b, (int X, int Y, int W, int H) r, Tile src, Spot p, double mx, double my, double[] s)
    {
        double cx = (p.X0 + p.X1) / 2, cy = (p.Y0 + p.Y1) / 2, rx = (p.X1 - p.X0) / 2, ry = (p.Y1 - p.Y0) / 2;
        b.Write(r.X, r.Y, r.W, r.H, (l, x, y) =>
        {
            var (u, v) = Place(l, x, y);
            var m = p.Weight(u, v);
            if (!(m > 0)) return default;
            double a = (u - cx) / rx, c = (v - cy) / ry;
            double Add(int k) => (s[k * 3] + s[k * 3 + 1] * a + s[k * 3 + 2] * c) * 65535;
            if (l == 0) return (m, Sharp(src.Luma, src.W, src.H, 1, 0, x - src.X + mx, y - src.Y + my) + Add(0), 0);
            double i = x - src.X / 2 + mx / 2, j = y - src.Y / 2 + my / 2;
            return (m, Sharp(src.Chroma, src.W / 2, src.H / 2, 2, 0, i, j) + Add(1), Sharp(src.Chroma, src.W / 2, src.H / 2, 2, 1, i, j) + Add(2));
        });
    }

    /// blind collects the part that only an invention can fill, when a picture for the model is being prepared.
    void Paint(Plate b, (int X, int Y, int W, int H) r, Spot p, Use[] real, Use[] made, Rest? soft, float[]? blind)
    {
        double k = shrink;
        // How much of the place is seen, and the value there.
        (double Seen, double A, double B) Gather(Use[] uses, int l, double u, double v)
        {
            // Nearest moments first. A moment that only begins to see the place counts as very distant, so nothing jumps.
            Span<double> d = stackalloc double[Many], ax = stackalloc double[Many], ay = stackalloc double[Many], g = stackalloc double[4], a = stackalloc double[4], c = stackalloc double[4];
            Span<int> who = stackalloc int[Many];
            d.Fill(double.PositiveInfinity);
            var seen = 0.0;
            for (var n = 0; n < uses.Length; n++)
            {
                ref readonly var x = ref uses[n];
                if (x.Away >= d[Many - 1]) break;
                var (i, j) = x.Fit.Way.To(u, v);
                var e = Open(x, i, j);
                if (!(e > 0.01)) continue;
                // Never beyond the piece that was kept.
                double fx = (i + 0.5) * k - 0.5, fy = (j + 0.5) * k - 0.5;
                if (!(fx >= x.Tile.X && fy >= x.Tile.Y && fx <= x.Tile.X + x.Tile.W - 1 && fy <= x.Tile.Y + x.Tile.H - 1)) continue;
                var q = x.Away / e;
                seen = Math.Max(seen, e);
                var at = Many;
                while (at > 0 && q < d[at - 1]) at--;
                if (at == Many) continue;
                for (var z = Many - 1; z > at; z--) (d[z], who[z], ax[z], ay[z]) = (d[z - 1], who[z - 1], ax[z - 1], ay[z - 1]);
                (d[at], who[at], ax[at], ay[at]) = (q, n, i, j);
            }
            if (!(seen > 0)) return default;
            var end = double.IsFinite(d[4]) ? 1 / (d[4] * d[4]) : 0;
            for (var n = 0; n < 4 && double.IsFinite(d[n]); n++)
            {
                ref readonly var x = ref uses[who[n]];
                double X = (ax[n] + 0.5) * k, Y = (ay[n] + 0.5) * k;
                g[n] = 1 / (d[n] * d[n]) - end + 1e-9;
                var s = x.Tile;
                if (l == 0) { a[n] = Sharp(s.Luma, s.W, s.H, 1, 0, X - 0.5 - s.X, Y - 0.5 - s.Y) * x.Fit.Gain + x.Fit.Bias * 65535; continue; }
                double i = X / 2 - 0.5 - s.X / 2, j = Y / 2 - 0.5 - s.Y / 2;
                (a[n], c[n]) = (Sharp(s.Chroma, s.W / 2, s.H / 2, 2, 0, i, j) + x.Fit.U * 65535, Sharp(s.Chroma, s.W / 2, s.H / 2, 2, 1, i, j) + x.Fit.V * 65535);
            }
            // With three or more, those far from the middle value hardly count.
            if (g[2] > 0)
            {
                var mid = Math.Max(Math.Min(a[0], a[1]), Math.Min(Math.Max(a[0], a[1]), a[2]));
                for (var n = 0; n < 4; n++) { var z = (a[n] - mid) / 1600; g[n] /= (1 + z * z) * (1 + z * z); }
            }
            var sum = g[0] + g[1] + g[2] + g[3];
            return (seen, (a[0] * g[0] + a[1] * g[1] + a[2] * g[2] + a[3] * g[3]) / sum, (c[0] * g[0] + c[1] * g[1] + c[2] * g[2] + c[3] * g[3]) / sum);
        }
        b.Write(r.X, r.Y, r.W, r.H, (l, x, y) =>
        {
            var (u, v) = Place(l, x, y);
            var m = p.Weight(u, v);
            if (!(m > 0)) return default;
            var s = Gather(real, l, u, v);
            if (s.Seen >= 0.999) return (m, s.A, s.B);
            var d = made.Length == 0 ? default : Gather(made, l, u, v);
            if (l == 0 && blind != null) blind[(y - r.Y) * r.W + x - r.X] = (float)(1 - Math.Max(s.Seen, d.Seen));
            if (soft == null && d.Seen <= 0) return s.Seen > 0 ? (m, s.A, s.B) : default;
            double q = soft == null ? 1 : d.Seen, A = d.A * q, B = d.B * q;
            if (soft != null) (A, B) = l == 0 ? (A + soft.At(0, u, v) * (1 - q), 0) : (A + soft.At(1, u, v) * (1 - q), B + soft.At(2, u, v) * (1 - q));
            return (m, s.A * s.Seen + A * (1 - s.Seen), s.B * s.Seen + B * (1 - s.Seen));
        });
    }

    // MARK: inventing

    /// Invents what was never seen, in as few pictures as possible. Everything else in them stays real.
    public void Invent(IPainter painter, double from, double to)
    {
        var frames = Frames(from, to).ToList();
        for (var n = 0; n < all.Count; n++)
        {
            if (Ways[n] != Filling.Drawn) continue;
            for (var round = 0; round < 6; round++)
            {
                Tick?.Invoke();
                var mid = frames.Count / 2.0;
                // The largest hole. Of equal ones the middle, so that the picture travels least.
                var (frame, size) = (0, 0.0);
                for (var i = 0; i < frames.Count; i += Math.Max(1, frames.Count / 90))
                {
                    var a = Plan(n, frames[i], false, 200);
                    if (a.Count == 0 || a.Blind <= 0.02) continue;
                    var hole = (round == 0 ? a.Blind : Math.Min(a.Blind, Plan(n, frames[i], true, 200).Blind)) - 0.1 * Math.Abs(i - mid) / mid;
                    if (hole > size) (frame, size) = (frames[i], hole);
                }
                if (size <= 0.03 || keys.Any(k => k.Drawn == n && k.Frame == frame)) break;
                Key? key = null;
                Again(frame, frame, (b, f) =>
                {
                    if (f != frame || key != null || Seen(n, times[f]) is not { } p || Room(p) is not { } r) return;
                    var s = b.Small(shrink);
                    var hidden = Spots(times[f]);
                    Use[] real = Ready(n, f, s, p, hidden, false), made = Ready(n, f, s, p, hidden, true);
                    // The model sees a square with plenty of surroundings.
                    var side = Math.Min(Math.Min(Width, Height), Math.Max(64, Math.Max(p.X1 - p.X0, p.Y1 - p.Y0) * shrink * Around));
                    int size = (int)(side / 2) * 2, x = Math.Max(0, Math.Min(Width - size, (int)((p.X0 + p.X1) / 2 * shrink - side / 2) / 2 * 2)), y = Math.Max(0, Math.Min(Height - size, (int)((p.Y0 + p.Y1) / 2 * shrink - side / 2) / 2 * 2));
                    var blind = new float[r.W * r.H];
                    Paint(b, r, p, real, made, Soften(s, p, hidden, [.. real, .. made]), blind);
                    // Only the part around the hole is kept. Pixels that were real stay as they were.
                    key = new(f, times[f], s, all.Count) { Drawn = n };
                    key.Cuts[n] = Ask(painter, b.Tile(x, y, size, size), r, blind, b.Full);
                });
                if (key == null) break;
                keys.Add(key);
            }
        }
    }
    /// How much of the picture the model sees, in sizes of the hole. With 2.2 colours drifted almost three times as much.
    const double Around = 3;
    /// Code values of the recording go through the model as they are, so logarithmic pictures come back logarithmic.
    static Tile Ask(IPainter m, Tile view, (int X, int Y, int W, int H) old, float[] blind, bool full)
    {
        var n = m.Side;
        var k = (double)view.W / n;
        var (black, light, colour) = full ? (0, 255 / 256.0, 255 / 256.0) : (16 / 256.0, 219 / 256.0, 224 / 256.0);
        float[] rgb = new float[3 * n * n], hole = new float[n * n];
        var few = Math.Max(1, (int)Math.Round(k));
        Parallel.For(0, n, j =>
        {
            for (var i = 0; i < n; i++)
            {
                double y = 0, u = 0, v = 0;
                var b = 0f;
                for (var q = 0; q < few; q++)
                    for (var p = 0; p < few; p++)
                    {
                        double x = (i + (p + 0.5) / few) * k - 0.5, z = (j + (q + 0.5) / few) * k - 0.5;
                        y += Sharp(view.Luma, view.W, view.H, 1, 0, x, z);
                        u += Sharp(view.Chroma, view.W / 2, view.H / 2, 2, 0, x / 2 - 0.25, z / 2 - 0.25);
                        v += Sharp(view.Chroma, view.W / 2, view.H / 2, 2, 1, x / 2 - 0.25, z / 2 - 0.25);
                        int ox = (int)Math.Round(x) + view.X - old.X, oy = (int)Math.Round(z) + view.Y - old.Y;
                        if (ox >= 0 && oy >= 0 && ox < old.W && oy < old.H) b = Math.Max(b, blind[oy * old.W + ox]);
                    }
                double c = few * few * 65535.0, Y = (y / c - black) / light, U = (u / c - 0.5) / colour, V = (v / c - 0.5) / colour;
                var at = j * n + i;
                (rgb[at], rgb[n * n + at], rgb[2 * n * n + at], hole[at]) = ((float)Math.Clamp(Y + 1.5748 * V, 0, 1), (float)Math.Clamp(Y - 0.1873 * U - 0.4681 * V, 0, 1), (float)Math.Clamp(Y + 1.8556 * U, 0, 1), b > 0.02 ? 1 : 0);
            }
        });
        var made = m.Paint(rgb, hole);
        if (made.Length != 3 * n * n || !made.All(float.IsFinite)) throw new Failure(Tr("Model AI zwrócił zły obraz."));
        (double Y, double U, double V) At(double x, double y)
        {
            double i = (x + 0.5) / k - 0.5, j = (y + 0.5) / k - 0.5, r = Small.Mix(made, n, n, i, j), g = Small.Mix(made, n, n, i, j, n * n), b = Small.Mix(made, n, n, i, j, 2 * n * n), Y = 0.2126 * r + 0.7152 * g + 0.0722 * b;
            return (Y, (b - Y) / 1.8556, (r - Y) / 1.5748);
        }
        Parallel.For(0, view.H, y =>
        {
            for (var x = 0; x < view.W; x++)
            {
                int i = x + view.X - old.X, j = y + view.Y - old.Y;
                if (i < 0 || j < 0 || i >= old.W || j >= old.H) continue;
                double b = blind[j * old.W + i];
                if (!(b > 0)) continue;
                void Set(ref ushort was, double v) => was = (ushort)Math.Clamp(was * (1 - b) + v * 65535 * b, 0, 65535);
                Set(ref view.Luma[y * view.W + x], At(x, y).Y * light + black);
                if (x % 2 != 0 || y % 2 != 0) continue;
                var c = At(x + 0.5, y + 0.5);
                Set(ref view.Chroma[y / 2 * view.W + x], c.U * colour + 0.5);
                Set(ref view.Chroma[y / 2 * view.W + x + 1], c.V * colour + 0.5);
            }
        });
        return view;
    }
}
