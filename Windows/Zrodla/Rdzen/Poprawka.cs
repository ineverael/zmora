namespace Zmora.Rdzen;

// The rules are those of Poprawka.swift. A change there needs the same change here.

/// Some cameras take the trembling of motors for turning, among them a part of the DJI O4 Pro made in 2026. The picture knows better:
/// what is left between two frames after the gyroscope has had its say is its error. Errors are kept in the directions of the camera.
public sealed class Mend : IMeasured
{
    public const int Bands = 6;
    public double From { get; init; }
    public double To { get; init; }
    public double Gap { get; init; }                    // seconds between two bands of rows
    public double[] Times { get; init; } = [];          // the first band of every frame
    public float[][] Turns { get; init; } = [];         // for every pair of frames, three numbers for every band: turned too far by
    public float[][] Trust { get; init; } = [];         // for every pair, one number for every band

    public bool Valid => Times is { Length: > 1 } && Turns?.Length == Times.Length - 1 && Trust?.Length == Turns.Length && Gap is >= 0 and < 0.1 && Times.Zip(Times.Skip(1)).All(p => p.First < p.Second)
        && Turns.All(x => x?.Length == 3 * Bands && x.All(float.IsFinite)) && Trust.All(x => x?.Length == Bands && x.All(v => float.IsFinite(v) && v >= 0));

    /// The error in every band of every frame. Only its changes were seen, so the smallest errors that explain them are taken.
    V3[] Solve(double strength)
    {
        const int b = Bands;
        int n = Times.Length * b;
        // Errors slower than this many times a second stay, because a flight forward looks like slow turning.
        double step = (Times[^1] - Times[0]) / (Times.Length - 1), slowest = 8 * Math.Pow(0.1, strength), keep = Math.Pow(2 * Math.PI * slowest * step, 2);
        // A matrix with b numbers beside its diagonal.
        var m = new double[n * (b + 1)];
        var v = new V3[n];
        void Tie(int i, int j, double w) { m[i * (b + 1)] += w; m[j * (b + 1)] += w; m[j * (b + 1) + j - i] -= w; }
        for (var i = 0; i < n; i++) { m[i * (b + 1)] += keep + 1e-6; if (i + 1 < n) Tie(i, i + 1, 0.05); }
        for (var k = 0; k < Turns.Length; k++)
            for (var j = 0; j < b; j++)
            {
                double w = Trust[k][j];
                var x = new V3(Turns[k][3 * j], Turns[k][3 * j + 1], Turns[k][3 * j + 2]) * w;
                var i = k * b + j;
                Tie(i, i + b, w);
                (v[i], v[i + b]) = (v[i] + x, v[i + b] - x);
            }
        // Cholesky's way, inside the band.
        for (var i = 0; i < n; i++)
        {
            for (var d = Math.Min(b, i); d >= 0; d--)
            {
                var j = i - d;
                var s = m[i * (b + 1) + d];
                for (var k = Math.Max(0, i - b); k < j; k++) if (j - k <= b) s -= m[i * (b + 1) + i - k] * m[j * (b + 1) + j - k];
                m[i * (b + 1) + d] = d == 0 ? Math.Sqrt(Math.Max(1e-12, s)) : s / m[j * (b + 1)];
            }
            for (var k = Math.Max(0, i - b); k < i; k++) v[i] -= v[k] * m[i * (b + 1) + i - k];
            v[i] *= 1 / m[i * (b + 1)];
        }
        for (var i = n - 1; i >= 0; i--)
        {
            for (var k = i + 1; k < Math.Min(n, i + b + 1); k++) v[i] -= v[k] * m[k * (b + 1) + k - i];
            v[i] *= 1 / m[i * (b + 1)];
        }
        return v;
    }

    public Motion On(Motion m, double strength)
    {
        if (strength <= 0 || !Valid) return m;
        var x = Solve(strength);
        double Spot(int i) => Times[i / Bands] + Gap * (i % Bands);
        var turns = m.Turns.ToArray();
        for (int i = 0, k = 0; i < turns.Length; i++)
        {
            var t = m.Times[i];
            if (t < Spot(0) || t > Spot(x.Length - 1)) continue;
            while (k + 2 < x.Length && Spot(k + 1) <= t) k++;
            var d = x[k] + (x[k + 1] - x[k]) * Math.Clamp((t - Spot(k)) / Math.Max(1e-6, Spot(k + 1) - Spot(k)), 0, 1);
            if (d.Length is > 1e-9 and var a) turns[i] *= Turn.Around(a, d * (1 / a));
        }
        return new() { Lens = m.Lens, Readout = m.Readout, Frames = m.Frames, Times = m.Times, Turns = turns, Held = m.Held };
    }

    // MARK: measuring

    /// Right, Down: how the point moves when its ray turns about each axis.
    readonly record struct Look(int X, int Y, V3 Ray, V3 Right, V3 Down);

    sealed class Net
    {
        public readonly Look[][] Looks;
        public readonly int H;
        /// How many recorded pixels one of this net has.
        public readonly double K;
        readonly Lens l;
        public Net(Lens lens, int w, int h, int every)
        {
            (l, H, K) = (lens, h, lens.Width / w);
            Look At(int x, int y)
            {
                double u = ((x + 0.5) * K - l.Width / 2) / l.F, v = ((y + 0.5) * K - l.Height / 2) / l.F, r = Math.Max(1e-9, Math.Sqrt(u * u + v * v)), a = l.Angle(r), s = Math.Sin(a) / r;
                const double e = 1e-3;
                var d = new V3(u * s, v * s, Math.Cos(a));
                var o = Land(d);
                (double X, double Y) Sway(V3 axis) => Land(d + axis.Cross(d) * e) is var q ? ((q.X - o.X) / e, (q.Y - o.Y) / e) : default;
                var (sx, sy, sz) = (Sway(new(1, 0, 0)), Sway(new(0, 1, 0)), Sway(new(0, 0, 1)));
                return new(x, y, d, new(sx.X, sy.X, sz.X), new(sx.Y, sy.Y, sz.Y));
            }
            Looks = [.. Enumerable.Range(0, Bands).Select(b =>
            {
                List<Look> one = [];
                for (var y = Math.Max(2, h * b / Bands); y < Math.Min(h - 2, h * (b + 1) / Bands); y += Math.Max(1, every / 2)) for (var x = 2; x < w - 2; x += every) one.Add(At(x, y));
                return one.ToArray();
            })];
        }
        public (double X, double Y) Land(V3 d)
        {
            double s = Math.Max(1e-12, Math.Sqrt(d.X * d.X + d.Y * d.Y)), r = l.Bend(Math.Min(l.Limit, Math.Atan2(s, d.Z))) * l.F / s;
            return ((d.X * r + l.Width / 2) / K - 0.5, (d.Y * r + l.Height / 2) / K - 0.5);
        }
        public double F => l.F / K;
    }

    /// The turn that is still missing in one band, and how sure it is.
    static (V3 Turn, double Sure) Rest(Grey a, Grey b, Net net, int band, Turn[] was, Turn[] now, V3 start)
    {
        Turn Row(Turn[] q, double y)
        {
            var u = Math.Clamp(y / net.H * (q.Length - 1), 0, q.Length - 1);
            var i = Math.Min(q.Length - 2, (int)u);
            return Turn.Mix(q[i], q[i + 1], u - i);
        }
        var looks = net.Looks[band];
        // Where the gyroscope says each point went.
        var went = new V3[looks.Length];
        var line = -1;
        Turn qa = default, qb = default;
        for (var i = 0; i < looks.Length; i++)
        {
            if (looks[i].Y != line) { line = looks[i].Y; (qa, qb) = (Row(was, line), Row(now, line)); }
            var world = qa.Act(looks[i].Ray);
            went[i] = Row(now, net.Land(qb.Act(world)).Y).Act(world);
        }
        var o = start;
        var sure = 0.0;
        for (var round = 0; round < 4; round++)
        {
            double xx = 0, xy = 0, xz = 0, yy = 0, yz = 0, zz = 0;
            var v = default(V3);
            var n = 0;
            for (var i = 0; i < looks.Length; i++)
            {
                var (d, p) = (went[i], looks[i]);
                var q = net.Land(d + o.Cross(d));
                if (!b.At(q.X, q.Y, out var light, out var right, out var down)) continue;
                double e = light - a.P[p.Y * a.W + p.X], w = 1 / (1 + e * e / 64);
                var j = p.Right * right + p.Down * down;
                v -= j * (e * w);
                (xx, xy, xz, yy, yz, zz) = (xx + j.X * j.X * w, xy + j.X * j.Y * w, xz + j.X * j.Z * w, yy + j.Y * j.Y * w, yz + j.Y * j.Z * w, zz + j.Z * j.Z * w);
                n++;
            }
            if (n <= 60) return (start, 0);
            // A plain wall or sky says nothing, and then nothing is changed.
            var soft = net.F * net.F * n * 0.02;
            (xx, yy, zz) = (xx + soft, yy + soft, zz + soft);
            V3 A = new(xx, xy, xz), B = new(xy, yy, yz), C = new(xz, yz, zz);
            var step = (B.Cross(C) * v.X + C.Cross(A) * v.Y + A.Cross(B) * v.Z) * (1 / A.Dot(B.Cross(C)));
            o += step;
            sure = Math.Min(xx, Math.Min(yy, zz)) / (soft * 20);
            if (!(o.Length < 0.12)) return (start, 0);
            if (step.Length * net.F < 0.01) break;
        }
        return (o, Math.Min(1, sure));
    }

    public static Mend Measure(Media media, Motion g, double from, double to, Action<double>? progress = null, CancellationToken stop = default)
    {
        const int w = 960;
        var h = Math.Max(64, (int)Math.Round(w * g.Lens.Height / g.Lens.Width / 4) * 4);
        using var karta = new Karta();
        using var film = new Nagranie(karta, media.Path);
        Net fine = new(g.Lens, w, h, 6), rough = new(g.Lens, w / 2, h / 2, 4);
        Turn[] Rows(double t) => [.. Enumerable.Range(0, 13).Select(i => g.At(t + g.Readout * (i / 12.0 - 0.5)))];
        List<double> times = [];
        // Pairs are compared while the next pictures are read, a few at a time so the memory does not fill up.
        List<Task<(V3 Turn, double Sure)[]>> pairs = [];
        (double T, Grey Big, Grey Small)? last = null;
        film.Seek(from);
        while (film.Next() is { } picture)
        {
            using var _ = picture;
            stop.ThrowIfCancellationRequested();
            var t = picture.Source;
            if (t > to + 0.0005) break;
            // At its end a film gives its last picture once more.
            if (last is { } before && t <= before.T) break;
            var big = Grey.Of(karta, picture, media, w, h);
            var small = big.Half();
            if (last is { } old)
            {
                pairs.Add(Task.Run(() =>
                {
                    Turn[] was = Rows(old.T), now = [.. Rows(t).Select(q => q.Back)];
                    var found = new (V3 Turn, double Sure)[Bands];
                    Parallel.For(0, Bands, b => found[b] = Rest(old.Big, big, fine, b, was, now, Rest(old.Small, small, rough, b, was, now, default).Turn));
                    return found;
                }));
                if (pairs.Count > 6) pairs[^7].Wait(stop);
            }
            times.Add(t - g.Readout * (0.5 - 0.5 / Bands));
            last = (t, big, small);
            if (times.Count % 10 == 0) progress?.Invoke(Math.Clamp((t - from) / Math.Max(0.1, to - from), 0, 0.99));
        }
        var made = new Mend
        {
            From = from, To = to, Gap = g.Readout / Bands, Times = [.. times], Turns = [.. pairs.Select(x => x.Result.SelectMany(v => new[] { (float)v.Turn.X, (float)v.Turn.Y, (float)v.Turn.Z }).ToArray())],
            Trust = [.. pairs.Select(x => x.Result.Select(v => (float)v.Sure).ToArray())]
        };
        return made.Valid ? made : throw new Failure(Tr("Za mało klatek, żeby sprawdzić żyroskop."));
    }
}
