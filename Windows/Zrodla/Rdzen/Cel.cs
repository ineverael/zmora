namespace Zmora.Rdzen;

/// A small colour picture and smaller ones made of it, blue, green and red in 0...1.
sealed class Colours
{
    readonly List<(int W, int H, float[] P)> steps = [];
    public int W => steps[0].W;
    public int H => steps[0].H;
    public Colours(byte[] bgra, int w, int h)
    {
        var p = new float[w * h * 3];
        for (int i = 0, k = 0; k < p.Length; i += 4, k += 3) (p[k], p[k + 1], p[k + 2]) = (bgra[i] / 255f, bgra[i + 1] / 255f, bgra[i + 2] / 255f);
        steps.Add((w, h, p));
    }
    /// A piece of the picture around a point, side points wide and high. Beyond the edge the last point goes on.
    public float[] Piece(double x, double y, double wide, double high, int side)
    {
        var level = 0;
        for (var k = Math.Max(wide, high) / side; k >= 2; k /= 2) level++;
        int w, h;
        float[] p;
        // Many sizes are cut out at the same time.
        lock (steps)
        {
            while (steps.Count <= level && steps[^1] is var (a, b, q) && a >= 32 && b >= 32)
            {
                int c = a / 2, d = b / 2;
                var r = new float[c * d * 3];
                for (var j = 0; j < d; j++) for (var i = 0; i < c; i++) for (var n = 0; n < 3; n++) { var k = (2 * j * a + 2 * i) * 3 + n; r[(j * c + i) * 3 + n] = (q[k] + q[k + 3] + q[k + 3 * a] + q[k + 3 * a + 3]) / 4; }
                steps.Add((c, d, r));
            }
            level = Math.Min(level, steps.Count - 1);
            (w, h, p) = steps[level];
        }
        var small = 1.0 / (1 << level);
        var all = new float[side * side * 3];
        var across = new (int A, int B, float K)[side];
        (int, int, float) At(double v, int most) { v = Math.Clamp(v, 0, most - 1); var i = Math.Min(most - 2, (int)v); return (i, i + 1, (float)(v - i)); }
        for (var i = 0; i < side; i++) across[i] = At((x + ((i + 0.5) / side - 0.5) * wide) * small - 0.5, w);
        for (var j = 0; j < side; j++)
        {
            var (t, l, v) = At((y + ((j + 0.5) / side - 0.5) * high) * small - 0.5, h);
            for (var i = 0; i < side; i++)
            {
                var (a, b, u) = across[i];
                for (var n = 0; n < 3; n++)
                {
                    float top = p[(t * w + a) * 3 + n], low = p[(l * w + a) * 3 + n];
                    top += (p[(t * w + b) * 3 + n] - top) * u;
                    low += (p[(l * w + b) * 3 + n] - low) * u;
                    all[(j * side + i) * 3 + n] = top + (low - top) * v;
                }
            }
        }
        return all;
    }
}

/// One object that is looked for in picture after picture: by its edges with a correlation filter, by its colours with two histograms, and its size with one more filter.
/// After Bertinetto and others, "Staple: Complementary Learners for Real-Time Tracking", and Danelljan and others, "Discriminative Scale Space Tracking".
sealed class Target
{
    const int N = 64, Bins = 9, Deep = Bins + 3, Scales = 16, Tiny = 24;
    const double Step = 1.025;
    public double X { get; private set; }
    public double Y { get; private set; }
    public double W => w0 * scale;
    public double H => h0 * scale;
    double scale = 1;
    readonly double w0, h0, side0;
    readonly float[] hope;                                      // spectrum of the answer that is wanted: one hill in the middle
    float[][] up = [];                                          // what the object looks like
    float[] down = [];
    double[][] longUp = [];
    double[] longDown = [];
    double usual;                                               // how sure the last good looks were
    /// How sure the last look was, for finding the limits.
    internal double Sure { get; private set; }

    static readonly float[] window = [.. Enumerable.Range(0, N).Select(i => (float)(0.5 - 0.5 * Math.Cos(2 * Math.PI * (i + 0.5) / N)))];

    float[] shares = new float[4096];                           // how much every colour belongs to it and not to what is around
    /// Arrays are replaced and never changed in place, so they can be shared.
    public Target Copy() => (Target)MemberwiseClone();

    public Target(Colours c, double x, double y, double w, double h)
    {
        (X, Y, w0, h0) = (x, y, w, h);
        // The surroundings tell where it may go. A small thing may go further than its own size.
        side0 = Math.Max(48, Math.Max(1.6 * Math.Max(w, h), 2.4 * Math.Sqrt(w * h)));
        var wide = Math.Max(1, Math.Sqrt(w * h) / side0 * N / 14);
        hope = new float[2 * N * N];
        for (var j = 0; j < N; j++) for (var i = 0; i < N; i++) { double a = i < N / 2 ? i : i - N, b = j < N / 2 ? j : j - N; hope[2 * (j * N + i)] = (float)Math.Exp(-(a * a + b * b) / (2 * wide * wide)); }
        Fft.Flat(hope, N, false);
        Learn(c, 1);
    }

    // MARK: what a piece of a picture looks like

    /// Edges by their direction, brightness and two colours, each as a spectrum.
    static float[][] Signs(float[] p)
    {
        const int big = 2 * N;
        var made = new float[Deep][];
        for (var k = 0; k < Deep; k++) made[k] = new float[2 * N * N];
        var light = new float[big * big];
        for (var i = 0; i < light.Length; i++) light[i] = MathF.Sqrt(0.0722f * p[3 * i] + 0.7152f * p[3 * i + 1] + 0.2126f * p[3 * i + 2]);
        var edges = new float[N * N * Bins];
        for (var y = 0; y < big; y++)
            for (var x = 0; x < big; x++)
            {
                float dx = light[y * big + Math.Min(big - 1, x + 1)] - light[y * big + Math.Max(0, x - 1)], dy = light[Math.Min(big - 1, y + 1) * big + x] - light[Math.Max(0, y - 1) * big + x], far = MathF.Sqrt(dx * dx + dy * dy);
                if (far < 1e-6f) continue;
                var a = MathF.Atan2(dy, dx) / MathF.PI * Bins;
                if (a < 0) a += Bins;
                if (a >= Bins) a -= Bins;
                var i = (int)a;
                var k = a - i;
                // Spread over the neighbouring cells.
                int cx = x / 2, cy = y / 2, ox = Math.Clamp(cx + (x % 2 == 0 ? -1 : 1), 0, N - 1), oy = Math.Clamp(cy + (y % 2 == 0 ? -1 : 1), 0, N - 1);
                i %= Bins;
                void Put(int u, int v, float s) { var at = (v * N + u) * Bins; edges[at + i] += s * (1 - k) * far; edges[at + (i + 1) % Bins] += s * k * far; }
                Put(cx, cy, 0.5625f); Put(ox, cy, 0.1875f); Put(cx, oy, 0.1875f); Put(ox, oy, 0.0625f);
            }
        // Against the contrast around, so a shadow changes little.
        var power = new float[N * N];
        for (var i = 0; i < N * N; i++) for (var k = 0; k < Bins; k++) power[i] += edges[i * Bins + k] * edges[i * Bins + k];
        float mean = 0, blue = 0, red = 0;
        var tone = new float[N * N * 3];
        for (var y = 0; y < N; y++)
            for (var x = 0; x < N; x++)
            {
                float l = 0, u = 0, v = 0;
                for (var q = 0; q < 4; q++)
                {
                    var at = (2 * y + q / 2) * big + 2 * x + q % 2;
                    float b = MathF.Sqrt(p[3 * at]), g = MathF.Sqrt(p[3 * at + 1]), r = MathF.Sqrt(p[3 * at + 2]);
                    l += light[at]; u += b - (g + r) / 2; v += r - (g + b) / 2;
                }
                var i = (y * N + x) * 3;
                (tone[i], tone[i + 1], tone[i + 2]) = (l / 4, u / 4, v / 4);
                (mean, blue, red) = (mean + l / 4, blue + u / 4, red + v / 4);
            }
        (mean, blue, red) = (mean / (N * N), blue / (N * N), red / (N * N));
        for (var y = 0; y < N; y++)
            for (var x = 0; x < N; x++)
            {
                float sum = 0;
                for (var b = -1; b <= 1; b++) for (var a = -1; a <= 1; a++) sum += power[Math.Clamp(y + b, 0, N - 1) * N + Math.Clamp(x + a, 0, N - 1)];
                float s = 1 / MathF.Sqrt(sum / 9 + 0.0004f), w = window[x] * window[y];
                var i = y * N + x;
                for (var k = 0; k < Bins; k++) made[k][2 * i] = Math.Min(0.6f, edges[i * Bins + k] * s) * w;
                made[Bins][2 * i] = (tone[3 * i] - mean) * w;
                made[Bins + 1][2 * i] = (tone[3 * i + 1] - blue) * 1.5f * w;
                made[Bins + 2][2 * i] = (tone[3 * i + 2] - red) * 1.5f * w;
            }
        // Two real pictures fit into one transform.
        for (var k = 0; k < Deep; k += 2) Fft.Pair(made[k], made[k + 1], N);
        return made;
    }

    static int Bin(float[] p, int i) => (int)Math.Min(15, MathF.Sqrt(p[i]) * 16) << 8 | (int)Math.Min(15, MathF.Sqrt(p[i + 1]) * 16) << 4 | (int)Math.Min(15, MathF.Sqrt(p[i + 2]) * 16);

    /// The same place in many sizes, one row for every property.
    double[][] Sizes(Colours c)
    {
        var rows = new double[Scales][];
        Parallel.For(0, Scales, n =>
        {
            var k = scale * Math.Pow(Step, n - Scales / 2);
            var p = c.Piece(X, Y, w0 * k * 1.1, h0 * k * 1.1, Tiny);
            var light = new float[Tiny * Tiny];
            for (var i = 0; i < light.Length; i++) light[i] = MathF.Sqrt(0.0722f * p[3 * i] + 0.7152f * p[3 * i + 1] + 0.2126f * p[3 * i + 2]);
            const int cells = Tiny / 4;
            var made = new double[cells * cells * (Bins + 1)];
            double sum = 0;
            for (var y = 0; y < Tiny; y++)
                for (var x = 0; x < Tiny; x++)
                {
                    float dx = light[y * Tiny + Math.Min(Tiny - 1, x + 1)] - light[y * Tiny + Math.Max(0, x - 1)], dy = light[Math.Min(Tiny - 1, y + 1) * Tiny + x] - light[Math.Max(0, y - 1) * Tiny + x], far = MathF.Sqrt(dx * dx + dy * dy), a = MathF.Atan2(dy, dx) / MathF.PI * Bins;
                    if (a < 0) a += Bins;
                    var i = (y / 4 * cells + x / 4) * (Bins + 1);
                    made[i + (int)a % Bins] += far * (1 - (a - (int)a));
                    made[i + ((int)a + 1) % Bins] += far * (a - (int)a);
                    made[i + Bins] += light[y * Tiny + x] / 16;
                    sum += light[y * Tiny + x];
                }
            var norm = 0.0;
            for (var i = 0; i < made.Length; i++) { if (i % (Bins + 1) == Bins) made[i] -= sum / (Tiny * Tiny); norm += made[i] * made[i]; }
            norm = Math.Sqrt(norm) + 1e-3;
            var w = 0.5 - 0.5 * Math.Cos(2 * Math.PI * (n + 0.5) / Scales);
            for (var i = 0; i < made.Length; i++) made[i] *= w / norm;
            rows[n] = made;
        });
        var all = new double[rows[0].Length][];
        Parallel.For(0, all.Length, k => { var v = new double[2 * Scales]; for (var n = 0; n < Scales; n++) v[2 * n] = rows[n][k]; Fft.Line(v, false); all[k] = v; });
        return all;
    }
    static readonly double[] longHope = Long();
    static double[] Long() { var v = new double[2 * Scales]; for (var n = 0; n < Scales; n++) v[2 * n] = Math.Exp(-Math.Pow(n - Scales / 2, 2) / 2); Fft.Line(v, false); return v; }

    // MARK: learning

    /// k: how much of it is new.
    void Learn(Colours c, double k)
    {
        var side = side0 * scale;
        var p = c.Piece(X, Y, side, side, 2 * N);
        var f = Signs(p);
        var (a, b) = (new float[Deep][], new float[N * N]);
        var (o, n) = ((float)(1 - k), (float)k);
        Parallel.For(0, Deep, d =>
        {
            var (v, z) = (f[d], a[d] = new float[2 * N * N]);
            for (var i = 0; i < N * N; i++)
            {
                float re = v[2 * i], im = v[2 * i + 1], gr = hope[2 * i], gi = hope[2 * i + 1];
                // The wanted answer times the picture turned over.
                (z[2 * i], z[2 * i + 1]) = (n * (gr * re + gi * im), n * (gi * re - gr * im));
                if (k < 1) { z[2 * i] += o * up[d][2 * i]; z[2 * i + 1] += o * up[d][2 * i + 1]; }
            }
        });
        for (var i = 0; i < N * N; i++) { float s = 0; foreach (var v in f) s += v[2 * i] * v[2 * i] + v[2 * i + 1] * v[2 * i + 1]; b[i] = n * s + (k < 1 ? o * down[i] : 0); }
        (up, down) = (a, b);

        // Colours in the middle of it, which are surely its own, and around it.
        float[] mine = new float[4096], other = new float[4096];
        int own = 0, rest = 0;
        double hw = W / side * N, hh = H / side * N;
        for (var y = 0; y < 2 * N; y++)
            for (var x = 0; x < 2 * N; x++)
            {
                double dx = Math.Abs(x + 0.5 - N) / hw, dy = Math.Abs(y + 0.5 - N) / hh;
                var i = Bin(p, (y * 2 * N + x) * 3);
                if (dx * dx + dy * dy < 0.64) { mine[i]++; own++; } else if (dx > 1.05 || dy > 1.05) { other[i]++; rest++; }
            }
        var m = (float)(k == 1 ? 1 : 2 * k);
        var next = new float[4096];
        for (var i = 0; i < 4096; i++)
        {
            float u = mine[i] / Math.Max(1, own), v = other[i] / Math.Max(1, rest), now = u + v < 1e-5f ? 0.3f : u / (u + v + 0.0002f);
            next[i] = u + v < 1e-5f && k < 1 ? shares[i] : shares[i] * (1 - m) + now * m;
        }
        shares = next;

        var s1 = Sizes(c);
        var (la, lb) = (new double[s1.Length][], new double[Scales]);
        for (var d = 0; d < s1.Length; d++)
        {
            var (v, z) = (s1[d], la[d] = new double[2 * Scales]);
            for (var i = 0; i < Scales; i++)
            {
                double re = v[2 * i], im = v[2 * i + 1], gr = longHope[2 * i], gi = longHope[2 * i + 1];
                (z[2 * i], z[2 * i + 1]) = (k * (gr * re + gi * im) + (k < 1 ? (1 - k) * longUp[d][2 * i] : 0), k * (gi * re - gr * im) + (k < 1 ? (1 - k) * longUp[d][2 * i + 1] : 0));
                lb[i] += k * (re * re + im * im);
            }
        }
        if (k < 1) for (var i = 0; i < Scales; i++) lb[i] += (1 - k) * longDown[i];
        (longUp, longDown) = (la, lb);
    }

    // MARK: looking

    /// Goes where the object is in this picture. False when it cannot be recognised there; then it stays where it was.
    public bool Next(Colours c)
    {
        var side = side0 * scale;
        var p = c.Piece(X, Y, side, side, 2 * N);
        var f = Signs(p);
        var sum = new float[2 * N * N];
        for (var i = 0; i < N * N; i++)
        {
            float re = 0, im = 0;
            for (var d = 0; d < Deep; d++) { float a = up[d][2 * i], b = up[d][2 * i + 1], x = f[d][2 * i], y = f[d][2 * i + 1]; re += a * x - b * y; im += a * y + b * x; }
            var s = 1 / (down[i] + Weight);
            (sum[2 * i], sum[2 * i + 1]) = (re * s, im * s);
        }
        Fft.Flat(sum, N, true);
        // How much of a box around every point has the colours of the object.
        var table = new double[(N + 1) * (N + 1)];
        for (var y = 0; y < N; y++)
        {
            double row = 0;
            for (var x = 0; x < N; x++)
            {
                for (var q = 0; q < 4; q++) row += shares[Bin(p, ((2 * y + q / 2) * 2 * N + 2 * x + q % 2) * 3)] / 4;
                table[(y + 1) * (N + 1) + x + 1] = table[y * (N + 1) + x + 1] + row;
            }
        }
        int hw = Math.Max(1, (int)Math.Round(W / side * N * 0.4)), hh = Math.Max(1, (int)Math.Round(H / side * N * 0.4));
        double Tone(int x, int y)
        {
            int a = Math.Clamp(x - hw, 0, N), b = Math.Clamp(x + hw, 0, N), e = Math.Clamp(y - hh, 0, N), g = Math.Clamp(y + hh, 0, N);
            return (table[g * (N + 1) + b] - table[e * (N + 1) + b] - table[g * (N + 1) + a] + table[e * (N + 1) + a]) / (4 * hw * hh);
        }
        var answer = new double[N * N];
        double best = double.MinValue, mean = 0, square = 0;
        int bx = 0, by = 0;
        const int reach = N / 2 - 6;
        for (var y = -reach; y <= reach; y++)
            for (var x = -reach; x <= reach; x++)
            {
                var v = 0.75 * sum[2 * ((y + N) % N * N + (x + N) % N)] + 0.25 * Tone(x + N / 2, y + N / 2);
                answer[(y + N / 2) * N + x + N / 2] = v;
                if (v > best) (best, bx, by) = (v, x, y);
            }
        // How far the hill stands out of everything else.
        double top = double.MinValue;
        var n = 0;
        for (var y = 0; y < N; y++)
            for (var x = 0; x < N; x++)
            {
                double v = sum[2 * (y * N + x)];
                int dx = Math.Abs((x + N / 2) % N - N / 2 - bx), dy = Math.Abs((y + N / 2) % N - N / 2 - by);
                if (dx <= 5 && dy <= 5) { top = Math.Max(top, v); continue; }
                (mean, square, n) = (mean + v, square + v * v, n + 1);
            }
        mean /= n;
        Sure = (top - mean) / Math.Sqrt(Math.Max(1e-12, square / n - mean * mean));
        double At(int x, int y) => answer[(Math.Clamp(y, -reach, reach) + N / 2) * N + Math.Clamp(x, -reach, reach) + N / 2];
        static double Between(double a, double b, double c) => a + c - 2 * b is var d && d < -1e-9 ? Math.Clamp((a - c) / (2 * d), -0.5, 0.5) : 0;
        double nx = X + (bx + Between(At(bx - 1, by), best, At(bx + 1, by))) * side / N, ny = Y + (by + Between(At(bx, by - 1), best, At(bx, by + 1))) * side / N;
        // Known less well than usual, or out of the picture.
        if (Sure < Least || Sure < Part * usual || nx < 0 || ny < 0 || nx > c.W || ny > c.H) return false;
        (X, Y) = (nx, ny);
        usual = usual == 0 ? Math.Min(Sure, 60) : usual * 0.95 + Math.Min(Sure, 60) * 0.05;

        var size = Sizes(c);
        var line = new double[2 * Scales];
        for (var i = 0; i < Scales; i++)
        {
            double re = 0, im = 0;
            for (var d = 0; d < size.Length; d++) { double a = longUp[d][2 * i], b = longUp[d][2 * i + 1], x = size[d][2 * i], y = size[d][2 * i + 1]; re += a * x - b * y; im += a * y + b * x; }
            (line[2 * i], line[2 * i + 1]) = (re / (longDown[i] + 0.01), im / (longDown[i] + 0.01));
        }
        Fft.Line(line, true);
        // The hill of the answer moves as much as the size did.
        var where = Enumerable.Range(1, Scales - 2).MaxBy(i => line[2 * i]);
        var by_ = where + Between(line[2 * where - 2], line[2 * where], line[2 * where + 2]) - Scales / 2;
        scale = Math.Clamp(scale * Math.Pow(Step, Math.Clamp(by_, -2, 2)), Math.Max(0.1, 6 / Math.Min(w0, h0)), Math.Max(1, 1.5 * Math.Min(c.W / w0, c.H / h0)));
        Learn(c, 0.02);
        return true;
    }
    const float Weight = 0.01f * N;
    internal const double Least = 6.5, Part = 0.15;
}

/// Fourier transforms of small squares and lines, the real and the imaginary part side by side.
static class Fft
{
    static readonly System.Collections.Concurrent.ConcurrentDictionary<int, (float[] C, float[] S)> turns = new();
    internal static void Row(Span<float> v, int n, bool back)
    {
        var (cos, sin) = turns.GetOrAdd(n, k => ([.. Enumerable.Range(0, k).Select(i => (float)Math.Cos(2 * Math.PI * i / k))], [.. Enumerable.Range(0, k).Select(i => (float)Math.Sin(2 * Math.PI * i / k))]));
        for (int i = 1, j = 0; i < n; i++)
        {
            var bit = n >> 1;
            for (; (j & bit) != 0; bit >>= 1) j ^= bit;
            j ^= bit;
            if (i < j) (v[2 * i], v[2 * i + 1], v[2 * j], v[2 * j + 1]) = (v[2 * j], v[2 * j + 1], v[2 * i], v[2 * i + 1]);
        }
        for (var len = 2; len <= n; len <<= 1)
            for (var i = 0; i < n; i += len)
                for (var k = 0; k < len / 2; k++)
                {
                    float c = cos[k * n / len], s = back ? sin[k * n / len] : -sin[k * n / len];
                    int a = 2 * (i + k), b = a + len;
                    float re = v[b] * c - v[b + 1] * s, im = v[b] * s + v[b + 1] * c;
                    (v[b], v[b + 1], v[a], v[a + 1]) = (v[a] - re, v[a + 1] - im, v[a] + re, v[a + 1] + im);
                }
    }
    public static void Flat(float[] v, int n, bool back)
    {
        for (var y = 0; y < n; y++) Row(v.AsSpan(2 * y * n, 2 * n), n, back);
        Span<float> line = stackalloc float[2 * n];
        for (var x = 0; x < n; x++)
        {
            for (var y = 0; y < n; y++) (line[2 * y], line[2 * y + 1]) = (v[2 * (y * n + x)], v[2 * (y * n + x) + 1]);
            Row(line, n, back);
            for (var y = 0; y < n; y++) (v[2 * (y * n + x)], v[2 * (y * n + x) + 1]) = (line[2 * y], line[2 * y + 1]);
        }
        if (back) for (var i = 0; i < v.Length; i++) v[i] /= n * n;
    }
    /// The spectra of two real pictures at once.
    public static void Pair(float[] a, float[] b, int n)
    {
        for (var i = 0; i < n * n; i++) a[2 * i + 1] = b[2 * i];
        Flat(a, n, false);
        var both = (float[])a.Clone();
        for (var y = 0; y < n; y++)
            for (var x = 0; x < n; x++)
            {
                int i = 2 * (y * n + x), j = 2 * ((n - y) % n * n + (n - x) % n);
                (a[i], a[i + 1]) = ((both[i] + both[j]) / 2, (both[i + 1] - both[j + 1]) / 2);
                (b[i], b[i + 1]) = ((both[i + 1] + both[j + 1]) / 2, (both[j] - both[i]) / 2);
            }
    }
    /// Sixteen numbers or so, so plainly.
    public static void Line(double[] v, bool back)
    {
        var n = v.Length / 2;
        var made = new double[v.Length];
        for (var k = 0; k < n; k++)
        {
            for (var i = 0; i < n; i++)
            {
                double a = (back ? 2 : -2) * Math.PI * (i * k % n) / n, c = Math.Cos(a), s = Math.Sin(a);
                made[2 * k] += v[2 * i] * c - v[2 * i + 1] * s;
                made[2 * k + 1] += v[2 * i] * s + v[2 * i + 1] * c;
            }
            if (back) (made[2 * k], made[2 * k + 1]) = (made[2 * k] / n, made[2 * k + 1] / n);
        }
        made.CopyTo(v, 0);
    }
}
