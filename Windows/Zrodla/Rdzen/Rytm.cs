using FFmpeg.AutoGen;
using NAudio.Dsp;

namespace Zmora.Rdzen;

/// Beats of music, found from changes of timbre, so loud, evenly compressed music works too. The rules and numbers are those of Rytm.swift.
public static class Beats
{
    public const double Hz = 22050, Step = Hop / Hz;
    public const int Window = 1024, Hop = 220, Pad = 1536, Coarse = 8;
    /// A window reacts a little before its middle passes the attack.
    internal const double Lead = 0.002;

    /// Curves of a whole file, about 100 values a second.
    public sealed class Curves
    {
        public readonly List<float> Onset = [], Low = [], Level = [];                                          // how much new sound begins, the same in the bass, dB
        public readonly List<float>[] Bands = [.. Enumerable.Range(0, Coarse).Select(_ => new List<float>())];  // dB
        internal static double Opens(int k) => (k * Hop - Pad) / Hz;
        internal static double Time(double k) => (k * Hop - Pad + Window / 2.0) / Hz + Lead;
    }

    /// Takes mono sound at 22050 Hz piece by piece.
    public sealed class Reader
    {
        static readonly float[] hann = [.. Enumerable.Range(0, Window).Select(i => (float)(Math.Sqrt(2.0 / 3) * (1 - Math.Cos(2 * Math.PI * i / Window))))];
        static readonly int[] edges = Edges();
        static readonly int deep = Math.Max(1, Array.FindIndex(edges, e => e * Hz / Window > 170));
        readonly List<float> rest = [.. new float[Pad]];    // silence before the file begins
        readonly Queue<float[]> before = [];
        readonly Complex[] line = new Complex[Window];
        readonly Curves curves = new();

        /// Bands grow with pitch, at least one line of the spectrum each.
        static int[] Edges()
        {
            List<int> e = [2];
            for (var i = 1; i <= 26; i++) e.Add(Math.Max(e[^1] + 1, (int)Math.Round(40 * Math.Pow(9000.0 / 40, i / 26.0) * Window / Hz)));
            return [.. e];
        }

        public void Add(ReadOnlySpan<float> s)
        {
            rest.AddRange(s);
            int n = edges.Length - 1, at = 0;
            for (; at + Window <= rest.Count; at += Hop)
            {
                for (var i = 0; i < Window; i++) line[i] = new() { X = rest[at + i] * hann[i] };
                FastFourierTransform.FFT(true, 10, line);
                var now = new float[n];
                var wide = new float[Coarse];
                float total = 0, rise = 0, bass = 0;
                for (var b = 0; b < n; b++)
                {
                    float sum = 0;
                    // Four times, because Apple's transform gives twice the usual values.
                    for (var k = edges[b]; k < Math.Min(Window / 2, edges[b + 1]); k++) sum += 4 * (line[k].X * line[k].X + line[k].Y * line[k].Y);
                    total += sum;
                    wide[b * Coarse / n] += sum;
                    now[b] = MathF.Log10(1 + 20000 * sum);
                }
                if (before.Count == 2)
                {
                    var old = before.Dequeue();
                    for (var b = 0; b < n; b++) { var d = Math.Max(0, now[b] - old[b]); rise += d; if (b < deep) bass += d; }
                }
                before.Enqueue(now);
                curves.Onset.Add(rise / n);
                curves.Low.Add(bass / deep);
                curves.Level.Add(10 * MathF.Log10(total + 1e-7f));
                for (var i = 0; i < Coarse; i++) curves.Bands[i].Add(10 * MathF.Log10(wide[i] + 1e-6f));
            }
            rest.RemoveRange(0, at);
        }
        public Curves Finish() { Add(new float[Window]); return curves; }
    }

    /// Times are seconds of the recording. Reason is set when there is no rhythm.
    public sealed record Found(string? Reason = null)
    {
        public IReadOnlyList<double> Hits { get; init; } = [];
        public IReadOnlyList<double> Bars { get; init; } = [];
        public IReadOnlyList<(double T, double Power)> Entries { get; init; } = [];
        public double Tempo { get; init; }
        public double? Other { get; init; }
        public double Sure { get; init; }
        public double BarSure { get; init; }
    }

    static float[] Smooth(float[] v, double s)
    {
        var r = Math.Max(1, (int)Math.Ceiling(s * 3));
        var k = Enumerable.Range(-r, 2 * r + 1).Select(i => (float)Math.Exp(-0.5 * Math.Pow(i / s, 2))).ToArray();
        var sum = k.Sum();
        var o = new float[v.Length];
        for (var i = 0; i < v.Length; i++)
            for (var j = Math.Max(-r, -i); j <= Math.Min(r, v.Length - 1 - i); j++) o[i] += v[i + j] * k[j + r] / sum;
        return o;
    }
    static float Top(float[] v, int k, int around)
    {
        var top = 0f;
        for (var i = Math.Max(0, k - around); i <= Math.Min(v.Length - 1, k + around); i++) top = Math.Max(top, v[i]);
        return top;
    }
    internal static double Middle(IEnumerable<double> all) { var s = all.Order().ToList(); return s[s.Count / 2]; }

    /// Only sound between two moments of the file is used, so nothing outside can show in the result.
    public static Found Find(Curves c, double from, double to)
    {
        const double end = Window / Hz;
        if (c.Onset.Count == 0) return new("brak dźwięku");
        var start = from <= 0.002 ? 0 : Math.Max(0, (int)((from * Hz + Pad) / Hop) + 1);
        var stop = Math.Min(c.Onset.Count, (int)((to * Hz + Pad - Window) / Hop) + 1);
        while (stop > start && Curves.Opens(stop - 1) + end > to + 0.03) stop--;
        // The first two frames compare with frames outside.
        int a = start == 0 ? 0 : start + 2, n = stop - a;
        if (n * Step < 4) return new("za krótki fragment, potrzeba co najmniej 4 s");
        var level = c.Level.GetRange(a, n);
        var loud = level.Max();
        if (loud <= -50) return new("cisza");
        // Slow changes away, then one common scale.
        var raw = Smooth([.. c.Onset.GetRange(a, n)], 1.2);
        var x = raw.Zip(Smooth(raw, 30), (p, q) => Math.Max(0, p - q)).ToArray();
        var dev = MathF.Sqrt(x.Sum(v => v * v) / n);
        if (dev <= 0.0005) return new("brak wyraźnych uderzeń");
        for (var i = 0; i < n; i++) x[i] = Math.Min(6, x[i] / dev);

        // Tempo: how well the curve repeats itself, in windows, so small drifts do not blur it.
        int least = (int)(60 / 200.0 / Step), most = (int)Math.Ceiling(1 / Step), span = Math.Min(n, (int)(10 / Step)), far = Math.Min(most + 2, span / 2), count = 0;
        var ac = new double[most + 3];
        for (var w = 0; w <= n - span; w += Math.Max(1, span / 2))
        {
            var y = x[w..(w + span)];
            var mean = y.Sum() / span;
            for (var i = 0; i < span; i++) y[i] -= mean;
            var zero = y.Sum(v => v * v);
            if (zero <= span * 0.02f) continue;
            for (var l = least - 2; l <= far; l++)
            {
                float v = 0;
                for (var i = 0; i < span - l; i++) v += y[i] * y[i + l];
                ac[l] += v / zero * span / (span - l);
            }
            count++;
        }
        if (count == 0) return new("brak wyraźnych uderzeń");
        for (var i = 0; i < ac.Length; i++) ac[i] /= count;
        static double Bpm(double l) => 60 / (l * Step);
        static double Taste((double Lag, double Power) p) => p.Power * Math.Exp(-0.5 * Math.Pow(Math.Log2(Bpm(p.Lag) / 120) / 0.9, 2));
        List<(double Lag, double Power)> peaks = [];
        for (var l = least - 1; l < far; l++)
        {
            if (!(ac[l] > 0.05 && ac[l] >= ac[l - 1] && ac[l] > ac[l + 1])) continue;
            var down = ac[l - 1] + ac[l + 1] - 2 * ac[l];
            var lag = l + (down < 0 ? (ac[l - 1] - ac[l + 1]) / (2 * down) : 0);
            if (Bpm(lag) is >= 59 and <= 202) peaks.Add((lag, ac[l]));
        }
        if (peaks.Count == 0) return new("nierówne uderzenia");
        var best = peaks.MaxBy(Taste);
        // Twice as fast when the beats between are nearly as strong.
        if (peaks.Where(p => Math.Abs(p.Lag / (best.Lag / 2) - 1) < 0.05).OrderByDescending(p => p.Power).Take(1).ToList() is [var h] && h.Power > best.Power * 0.72) best = h;
        var others = peaks.Where(p => Math.Abs(p.Lag / best.Lag - 1) > 0.1).ToList();

        // Beats: the chain that meets the strongest beginnings with even steps. Steps may drift.
        var period = best.Lag;
        var local = Smooth(x, Math.Max(1, period / 32));
        int near = (int)(period / 2), wide = (int)(period * 2);
        var cost = Enumerable.Range(0, wide + 1).Select(d => (float)(-60 * Math.Pow(Math.Log(Math.Max(1, d) / period), 2))).ToArray();
        var score = (float[])local.Clone();
        var back = Enumerable.Repeat(-1, n).ToArray();
        for (var i = 0; i < n; i++)
        {
            var top = float.NegativeInfinity;
            var who = -1;
            for (var d = near; d <= wide && i - d >= 0; d++) if (score[i - d] + cost[d] is var v && v > top) (top, who) = (v, i - d);
            if (who >= 0 && top > 0) { score[i] += top; back[i] = who; }
        }
        List<int> chain = [];
        for (var i = Enumerable.Range(Math.Max(0, n - (int)period), n - Math.Max(0, n - (int)period)).MaxBy(i => score[i]); i >= 0; i = back[i]) chain.Add(i);
        chain.Reverse();
        // Beats in silence before and after the music are not beats.
        var typical = Middle(chain.Select(k => (double)Top(local, k, 3)));
        while (chain.Count > 0 && Top(local, chain[0], 3) < typical * 0.3) chain.RemoveAt(0);
        while (chain.Count > 0 && Top(local, chain[^1], 3) < typical * 0.3) chain.RemoveAt(chain.Count - 1);
        if (chain.Count < 6) return new("za mało równych uderzeń");
        // To the nearest real beginning of a sound.
        var hit = 0;
        List<double> exact = [];
        foreach (var k in chain)
        {
            int low = Math.Max(1, k - 4), high = Math.Min(n - 2, k + 4), m = low;
            for (var i = low + 1; i <= high; i++) if (x[i] > x[m]) m = i;
            if (low > high || x[m] < Math.Max(0.4, typical * 0.3)) { exact.Add(k); continue; }
            hit++;
            double down = x[m - 1] + x[m + 1] - 2 * x[m];
            exact.Add(m + (down < 0 ? Math.Clamp((x[m - 1] - x[m + 1]) / (2 * down), -0.5, 0.5) : 0));
        }
        var steps = exact.Zip(exact.Skip(1), (p, q) => q - p).ToList();
        var middle = Middle(steps);
        double even = steps.Count(s => Math.Abs(s / middle - 1) < 0.12) / (double)steps.Count, share = hit / (double)chain.Count, sure = Math.Clamp(best.Power * 1.15, 0, 1) * share * even;
        if (best.Power < 0.24 || share < 0.55 || even < 0.7 || sure < 0.2) return new("uderzenia są nierówne albo zbyt słabe");
        // The mean step is exact even where single frames are not.
        var tempo = Bpm((exact[^1] - exact[0]) / (exact.Count - 1));
        var beats = exact.Select(k => Curves.Time(k + a)).ToList();
        // A beat exactly at the cut has no silence before it to be heard against, so it is added from the step.
        if (start > 0 && 2 * beats[0] - beats[1] is var guess && Math.Abs(guess - from) < 0.05 && level.Take(8).Max() > loud - 25)
        {
            beats.Insert(0, Math.Max(from, guess));
            exact.Insert(0, exact[0] - steps[0]);
        }
        // Bars of four: the bass and the accent decide.
        var bass = Smooth([.. c.Low.GetRange(a, n)], 1.2);
        double[] Powers(float[] v) => [.. exact.Select(k => (double)Top(v, (int)Math.Round(k), 3))];
        double[] deep = Powers(bass), whole = Powers(raw);
        double deepMean = Math.Max(1e-6, deep.Average()), wholeMean = Math.Max(1e-6, whole.Average());
        var sums = Enumerable.Range(0, 4).Select(p => Enumerable.Range(0, exact.Count).Where(i => i % 4 == p).Select(i => 0.65 * deep[i] / deepMean + 0.35 * whole[i] / wholeMean).DefaultIfEmpty(0).Average()).ToArray();
        var order = Enumerable.Range(0, 4).OrderByDescending(p => sums[p]).ToArray();
        // Strong entries: the sound after a beat is clearly fuller than in the bars before it.
        var marks = exact.Select(k => Math.Clamp((int)Math.Round(k), 0, n)).ToArray();
        double[]? Sound(int i, int j)
        {
            int p = marks[Math.Max(0, i)], q = j < marks.Length ? marks[j] : Math.Min(n, marks[^1] + (int)middle);
            return q - p < 8 ? null : [.. c.Bands.Select(b => (double)b.GetRange(a + p, q - p).Average())];
        }
        var jumps = new double[marks.Length];
        for (var i = 2; i < marks.Length - 1; i++)
            if (Sound(i - 8, i) is { } old && Sound(i, i + 4) is { } now) jumps[i] = old.Zip(now, (o, w) => Math.Clamp(w - o, 0, 20)).Average();
        return new()
        {
            Hits = beats, Tempo = tempo, Sure = sure, Other = others.Count > 0 ? tempo * best.Lag / others.MaxBy(Taste).Lag : null,
            Bars = [.. beats.Where((_, i) => i % 4 == order[0])], BarSure = exact.Count >= 8 ? Math.Clamp((sums[order[0]] - sums[order[1]]) * 1.5, 0, 1) : 0,
            Entries = [.. Enumerable.Range(0, jumps.Length).Where(i => jumps[i] >= 2.5 && jumps[i] >= jumps[Math.Max(0, i - 4)..Math.Min(jumps.Length, i + 5)].Max())
                .Select(i => (beats[i], Math.Min(1, jumps[i] / 10))).OrderByDescending(e => e.Item2).Take(40).OrderBy(e => e.Item1)]
        };
    }

    // MARK: files

    static readonly Dictionary<string, Lazy<Curves>> known = [];

    /// Curves of a file stay in memory between questions, like the waveforms. Waits until they are read.
    public static Curves Of(Media m)
    {
        var file = new FileInfo(m.Path);
        if (!file.Exists) throw new Failure(Tr("Brakuje pliku z dźwiękiem."));
        var key = $"{m.Path}|{file.Length}|{file.LastWriteTimeUtc.Ticks}";
        Lazy<Curves> one;
        lock (known)
        {
            if (known.Count > 20) known.Clear();
            if (!known.TryGetValue(key, out one!)) known[key] = one = new(() => Read(m));
        }
        try { return one.Value; }
        // A failure must not be remembered.
        catch { lock (known) known.Remove(key); throw; }
    }
    /// Beats of the used part of a recording.
    public static Found Whole(Clip c) => Find(Of(c.Media), c.Start, c.End);

    static Curves Read(Media m)
    {
        if (!m.HasAudio) return new();
        var r = new Reader();
        using var sound = new Sciezka(m, 0);
        using var thin = new Mono(Sciezka.Rate);
        var piece = new float[Sciezka.Rate / 5 * 2];
        for (var left = (long)Math.Ceiling(m.Duration * Sciezka.Rate); left > 0;)
        {
            var part = piece.AsSpan(0, (int)Math.Min(left, piece.Length / 2) * 2);
            sound.Read(part);
            r.Add(thin.Take(part, 2));
            left -= part.Length / 2;
        }
        r.Add(thin.Take([], 1));
        return r.Finish();
    }
}

/// Turns sound into one channel at 22050 Hz, as the measuring of beats needs it.
sealed unsafe class Mono : IDisposable
{
    readonly int rate;
    SwrContext* swr;
    public Mono(int rate)
    {
        this.rate = rate;
        System.Runtime.CompilerServices.RuntimeHelpers.RunClassConstructor(typeof(Karta).TypeHandle);
        AVChannelLayout one;
        ffmpeg.av_channel_layout_default(&one, 1);
        fixed (SwrContext** s = &swr)
            Av.Check(ffmpeg.swr_alloc_set_opts2(s, &one, AVSampleFormat.AV_SAMPLE_FMT_FLT, (int)Beats.Hz, &one, AVSampleFormat.AV_SAMPLE_FMT_FLT, rate, 0, null), Tr("Nieznany układ dźwięku."));
        Av.Check(ffmpeg.swr_init(swr), Tr("Nieznany układ dźwięku."));
    }
    /// An empty piece gives what is still held.
    public ReadOnlySpan<float> Take(ReadOnlySpan<float> s, int channels)
    {
        var mixed = new float[s.Length / channels];
        for (var i = 0; i < mixed.Length; i++) { for (var k = 0; k < channels; k++) mixed[i] += s[i * channels + k]; mixed[i] /= channels; }
        var ready = new float[(int)((mixed.Length + ffmpeg.swr_get_delay(swr, rate)) * Beats.Hz / rate) + 64];
        fixed (float* i = mixed, o = ready)
        {
            byte* into = (byte*)o, from = (byte*)i;
            var n = Av.Check(ffmpeg.swr_convert(swr, &into, ready.Length, mixed.Length == 0 ? null : &from, mixed.Length), Tr("Nie można przeliczyć dźwięku."));
            return ready.AsSpan(0, n);
        }
    }
    public void Dispose() { fixed (SwrContext** p = &swr) ffmpeg.swr_free(p); }
}
