namespace Zmora.Rdzen;

/// How loud the finished sound is for a human ear, after ITU-R BS.1770 and EBU R128. The rules are those of Glosnosc.swift.
public sealed class Loud
{
    public const int Block = 64;                                    // peaks are kept for every 64 samples, about 1.3 ms
    public const double Target = -14;                               // Instagram and YouTube play films at about this level
    public static readonly double Ceiling = Math.Pow(10, -1 / 20.0);    // room for the encoder
    public const double Most = 12;                                  // more would only bring up hiss
    const double Press = 6;                                         // how much the highest peaks may be lowered
    public double? Lufs;                                            // nothing when there is silence
    public readonly List<float> Peaks = [];                         // true peaks, also those between samples
    public readonly List<double> Over = [];                         // moments at which the mix goes past full scale, one for a second at most
    public double Tail;                                             // level of the last 50 ms, 0...1
    public double Peak => Peaks.Count == 0 ? 0 : Peaks.Max();
    /// Decibels that bring the film to the target without breaking its peaks.
    public double Change => Lufs is > -55 and var v && Peak > 0 ? Math.Min(Target - v, Math.Min(Most, 20 * Math.Log10(Ceiling / Peak) + Press)) : 0;
    public double? After => Lufs + Change;
    public static string Text(double v) => (Math.Round(v) < 0 ? "−" : "") + $"{Math.Abs(v):0} LUFS";

    /// Listens to the finished sound of a part of the montage.
    public static Loud Hear(Montage m, double from, double to, CancellationToken stop = default, Action<double>? progress = null)
    {
        using var mix = new Miks(m, from, true);
        var meter = new LoudMeter();
        var piece = new float[Sciezka.Rate / 5 * 2];
        long all = (long)Math.Round((to - from) * Sciezka.Rate), done = 0;
        while (done < all)
        {
            stop.ThrowIfCancellationRequested();
            var part = piece.AsSpan(0, (int)Math.Min(piece.Length, (all - done) * 2));
            mix.Read(part);
            meter.Feed(part);
            done += part.Length / 2;
            progress?.Invoke((double)done / all);
        }
        return meter.Finish();
    }
}

/// Fed with stereo sound from its beginning.
public sealed class LoudMeter
{
    struct Filter
    {
        double a, b, c, d;
        /// Two filters of the standard at 48 kHz: the head, then low sounds.
        public double Run(double x)
        {
            var y = 1.53512485958697 * x + a;
            a = -2.69169618940638 * x + 1.69065929318241 * y + b;
            b = 1.19839281085285 * x - 0.73248077421585 * y;
            var z = y + c;
            c = -2 * y + 1.99004745483398 * z + d;
            d = y - 0.99007225036621 * z;
            return z;
        }
    }
    const int Taps = 12;
    /// Values between samples, at a quarter, a half and three quarters of the way.
    static readonly float[][] between = [.. new[] { 0.25, 0.5, 0.75 }.Select(f =>
    {
        double[] raw = [.. Enumerable.Range(0, Taps).Select(k => k - 5 - f).Select(x => (Math.Abs(x) < 1e-9 ? 1 : Math.Sin(Math.PI * x) / (Math.PI * x)) * (0.5 + 0.5 * Math.Cos(Math.PI * x / 6.5)))];
        return raw.Select(v => (float)(v / raw.Sum())).ToArray();
    })];

    readonly Loud found = new();
    Filter left, right;
    double energy;
    int count;
    readonly List<double> steps = [];
    readonly float[][] history = [new float[Taps - 1], new float[Taps - 1]];
    readonly Queue<float> recent = [];
    long position;

    public void Feed(ReadOnlySpan<float> s)
    {
        var n = s.Length / 2;
        if (n == 0) return;
        while (found.Peaks.Count <= (position + n - 1) / Loud.Block) found.Peaks.Add(0);
        var line = new float[n + Taps - 1];
        for (var side = 0; side < 2; side++)
        {
            history[side].CopyTo(line, 0);
            for (var i = 0; i < n; i++) line[i + Taps - 1] = s[2 * i + side];
            for (var i = 0; i < n; i++)
            {
                // The value i+5 lies in the middle of the twelve taps.
                var v = Math.Abs(line[i + 5]);
                foreach (var t in between)
                {
                    float y = 0;
                    for (var k = 0; k < Taps; k++) y += line[i + k] * t[k];
                    v = Math.Max(v, Math.Abs(y));
                }
                var at = (int)(Math.Max(0, position + i - 6) / Loud.Block);
                if (v > found.Peaks[at]) found.Peaks[at] = v;
            }
            line.AsSpan(n).CopyTo(history[side]);
        }
        for (var i = 0; i < n; i++)
        {
            float x = s[2 * i], y = s[2 * i + 1];
            if ((Math.Abs(x) > 1.001 || Math.Abs(y) > 1.001) && (position + i) / (double)Sciezka.Rate is var t && t - (found.Over.Count > 0 ? found.Over[^1] : -9) >= 1) found.Over.Add(t);
            double a = left.Run(x), b = right.Run(y);
            energy += a * a + b * b;
            if (++count < Sciezka.Rate / 10) continue;
            steps.Add(energy / count);
            (energy, count) = (0, 0);
        }
        foreach (var v in s[^Math.Min(s.Length, Sciezka.Rate / 10)..]) recent.Enqueue(v);
        while (recent.Count > Sciezka.Rate / 10) recent.Dequeue();
        position += n;
    }

    public Loud Finish()
    {
        if (recent.Count > 0) found.Tail = Math.Sqrt(recent.Average(v => (double)v * v));
        Feed(new float[24]);        // the last samples leave the taps
        static double Level(double v) => -0.691 + 10 * Math.Log10(Math.Max(v, 1e-12));
        // Blocks of 0.4 s, a new one every 0.1 s. Silence does not count, then neither does what is far below the rest.
        var all = Enumerable.Range(0, Math.Max(0, steps.Count - 3)).Select(k => (steps[k] + steps[k + 1] + steps[k + 2] + steps[k + 3]) / 4).Where(v => Level(v) > -70).ToList();
        if (all.Count > 0 && all.Where(v => Level(v) > Level(all.Average()) - 10).ToList() is { Count: > 0 } loud) found.Lufs = Level(loud.Average());
        return found;
    }
}

/// One gain for the whole film, and short dips under the peaks that would break.
public sealed class Evener
{
    readonly float[] nodes;         // gain at the borders of the 64-sample blocks

    Evener(float[] n) => nodes = n;

    /// Nothing when the sound is good as it is.
    public static Evener? Of(Loud l)
    {
        if (l.Lufs == null || Math.Abs(l.Change) <= 0.05 && l.Peak <= Loud.Ceiling) return null;
        // Kept in decibels: down in about 5 ms, back in about 150 ms.
        const double down = 1.6, up = 0.055;
        var n = new double[l.Peaks.Count + 1];
        Array.Fill(n, l.Change);
        for (var i = 0; i < l.Peaks.Count; i++)
        {
            if (l.Peaks[i] <= 0) continue;
            var fits = 20 * Math.Log10(Loud.Ceiling / l.Peaks[i]);
            (n[i], n[i + 1]) = (Math.Min(n[i], fits), Math.Min(n[i + 1], fits));
        }
        for (var i = n.Length - 2; i >= 0; i--) n[i] = Math.Min(n[i], n[i + 1] + down);
        for (var i = 1; i < n.Length; i++) n[i] = Math.Min(n[i], n[i - 1] + up);
        return new([.. n.Select(v => (float)Math.Pow(10, v / 20))]);
    }

    /// at: the stereo sample of the film that the piece begins with.
    public void Apply(Span<float> s, long at)
    {
        for (var i = 0; i < s.Length / 2; i++)
        {
            var k = (int)((at + i) / Loud.Block);
            var x = (at + i) % Loud.Block / (float)Loud.Block;
            var g = k + 1 < nodes.Length ? nodes[k] + (nodes[k + 1] - nodes[k]) * x : nodes[^1];
            s[2 * i] *= g;
            s[2 * i + 1] *= g;
        }
    }
}
