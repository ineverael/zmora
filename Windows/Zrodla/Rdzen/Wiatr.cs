using System.Collections.Concurrent;

namespace Zmora.Rdzen;

/// Wind on a microphone: strong, uneven, and deep. Its lowest part, where nobody speaks, says how much of it lies higher.
/// The rules are those of Wiatr.swift. Here it is taken out while the sound plays, so nothing waits and nothing is stored.
sealed class Wind(double strength)
{
    const int Window = 2048, Hop = 512;
    // The square root of a Hann window on both sides adds up to a constant.
    static readonly float[] shape = [.. Enumerable.Range(0, Window).Select(i => (float)Math.Sin(Math.PI * i / Window))];
    readonly float[] input = new float[Window * 2], tail = new float[Window * 2], v = new float[Window * 2], gains = [.. Enumerable.Repeat(1f, Window / 2 + 1)];
    int given = Hop, skip = Window / Hop - 1;
    internal delegate void Source(Span<float> to);

    /// Gives as many cleaned samples as asked, and reads a little ahead for them.
    public void Read(Span<float> output, Source source)
    {
        while (output.Length > 0)
        {
            if (given == Hop)
            {
                do Step(source); while (skip-- > 0);
                (given, skip) = (0, 0);
            }
            var n = Math.Min(output.Length / 2, Hop - given);
            ready.AsSpan(given * 2, n * 2).CopyTo(output);
            given += n;
            output = output[(n * 2)..];
        }
    }
    readonly float[] ready = new float[Hop * 2];

    void Step(Source source)
    {
        input.AsSpan(Hop * 2).CopyTo(input);
        source(input.AsSpan((Window - Hop) * 2));
        // Left and right go through one transform as its two parts. The gains are common, so the stereo picture stays.
        for (var i = 0; i < Window; i++) (v[2 * i], v[2 * i + 1]) = (input[2 * i] * shape[i], input[2 * i + 1] * shape[i]);
        Fft.Row(v, Window, false);
        Weigh();
        for (var k = 0; k <= Window / 2; k++)
        {
            v[2 * k] *= gains[k];
            v[2 * k + 1] *= gains[k];
            if (k is 0 or Window / 2) continue;
            v[2 * (Window - k)] *= gains[k];
            v[2 * (Window - k) + 1] *= gains[k];
        }
        Fft.Row(v, Window, true);
        for (var i = 0; i < Window; i++) { var k = shape[i] / Window / 2; tail[2 * i] += v[2 * i] * k; tail[2 * i + 1] += v[2 * i + 1] * k; }
        tail.AsSpan(0, Hop * 2).CopyTo(ready);
        tail.AsSpan(Hop * 2).CopyTo(tail);
        tail.AsSpan((Window - Hop) * 2).Clear();
    }

    void Weigh()
    {
        double Size(int k) { var m = (Window - k) % Window; return Math.Sqrt((v[2 * k] * v[2 * k] + v[2 * k + 1] * v[2 * k + 1] + v[2 * m] * v[2 * m] + v[2 * m + 1] * v[2 * m + 1]) / 2); }
        // 23 to 70 Hz.
        double deep = (Size(1) + Size(2) + Size(3)) / 3, floor = Math.Pow(10, -(6 + 20 * strength) / 20), cut = 70 + 50 * strength;
        for (var k = 0; k <= Window / 2; k++)
        {
            double f = k * (double)Sciezka.Rate / Window, g = 1;
            if (f < 4000)
            {
                var near = k > 0 ? Math.Max(Size(k), (Size(k - 1) + Size(k + 1)) / 2) : Size(k);
                var wind = deep * Math.Pow(50 / Math.Max(50, f), 1.25) * (0.6 + 0.9 * strength);
                g = Math.Max(floor, 1 - wind / Math.Max(near, 1e-9));
                var x = Math.Pow(Math.Max(1, f) / cut, 4);
                g *= floor + (1 - floor) * x / (1 + x);
            }
            // A gust is stopped at once, and let go slowly.
            gains[k] += (float)((g - gains[k]) * (g < gains[k] ? 0.8 : 0.35));
        }
    }
}

/// Where somebody speaks. The Mac asks its system, here it is worked out from the sound: a voice has a pitch that keeps moving,
/// and syllables that keep breaking it. Engines and wind have no syllables, notes of music do not glide.
// shortcut: singing and shouting far from the microphone may be missed. Use a trained model when that matters.
public static class Glos
{
    static readonly ConcurrentDictionary<string, Task<(double From, double To)[]>> known = [];
    static readonly SemaphoreSlim one = new(1);

    /// Moments of the whole recording with speech. Listened to once, in the background, one file after another.
    public static Task<(double From, double To)[]> Ask(Media m) => known.GetOrAdd(m.Path, _ => Task.Run(async () =>
    {
        await one.WaitAsync();
        // A broken sound has no speech, and is told of when it is played.
        try { return Listen(m); } catch (Failure) { return []; } finally { one.Release(); }
    }));

    const int Rate = 8000, Frame = Rate / 25, Step = Rate / 100, Short = Rate / 400, Long = Rate / 73;

    static (double From, double To)[] Listen(Media m)
    {
        if (!m.HasAudio || m.Missing) return [];
        using var sound = new Sciezka(m, 0);
        var piece = new float[Step * 6 * 2];
        float[] wide = new float[Frame + Long], deep = new float[Frame + Long];
        double high = 0, was = 0, a = 0, b = 0;
        List<(double Level, double Voiced, double Pitch)> frames = [];
        for (var n = (long)Math.Ceiling((m.Duration + 0.2) * 100); n > 0; n--)
        {
            sound.Read(piece);
            wide.AsSpan(Step).CopyTo(wide);
            deep.AsSpan(Step).CopyTo(deep);
            for (var i = 0; i < Step; i++)
            {
                double x = 0;
                for (var k = 0; k < 12; k++) x += piece[i * 12 + k] / 12;
                // Without what lies under 90 Hz, and for the pitch also without what lies over 900 Hz.
                (high, was) = (0.93 * (high + x - was), x);
                a += (high - a) * 0.5;
                b += (a - b) * 0.5;
                wide[^(Step - i)] = (float)high;
                deep[^(Step - i)] = (float)b;
            }
            frames.Add(Look(wide, deep));
        }
        List<(double From, double To)> spans = [];
        for (var at = 0; at + 100 <= frames.Count; at += 25)
        {
            if (!Speaks(frames.GetRange(at, 100))) continue;
            // The window is longer than a word, so its edges are not speech yet.
            double x = at / 100.0 + 0.2, y = Math.Min(m.Duration, at / 100.0 + 0.8);
            if (y <= x) continue;
            if (spans.Count > 0 && x <= spans[^1].To + 0.3) spans[^1] = (spans[^1].From, y); else spans.Add((x, y));
        }
        return [.. spans];
    }

    static (double Level, double Voiced, double Pitch) Look(float[] wide, float[] deep)
    {
        double loud = 0, own = 1e-9;
        for (var i = 0; i < Frame; i++) { loud += wide[^(i + 1)] * wide[^(i + 1)]; own += deep[i] * deep[i]; }
        Span<double> alike = stackalloc double[Long + 1];
        var moved = own;
        var best = Short;
        for (var lag = 1; lag <= Long; lag++)
        {
            moved += deep[Frame + lag - 1] * deep[Frame + lag - 1] - deep[lag - 1] * deep[lag - 1];
            if (lag < Short - 1) continue;
            var both = System.Numerics.Tensors.TensorPrimitives.Dot(deep.AsSpan(0, Frame), deep.AsSpan(lag, Frame));
            alike[lag] = both / Math.Sqrt(own * Math.Max(moved, 1e-9));
            // A longer lag has to be clearly better, or the pitch would fall by an octave.
            if (lag >= Short && lag < Long && alike[lag] > alike[best] + (lag > best * 1.5 ? 0.05 : 0)) best = lag;
        }
        double l = alike[best - 1], c = alike[best], r = alike[best + 1], bend = l - 2 * c + r;
        return (10 * Math.Log10(loud / Frame + 1e-10), c, Math.Log2(Rate / (best + (Math.Abs(bend) > 1e-9 ? Math.Clamp((l - r) / 2 / bend, -0.5, 0.5) : 0))));
    }

    static bool Speaks(List<(double Level, double Voiced, double Pitch)> f)
    {
        var loud = f.Select(x => x.Level).Order().ToArray();
        if (loud[90] < -50 || loud[90] - loud[10] < 9) return false;
        var voiced = f.Select(x => x.Voiced > 0.6 && x.Level > loud[90] - 25).ToArray();
        if (voiced.Count(x => x) is < 20 or > 97) return false;
        // How much the pitch glides from one frame to the next. Jumps are notes or mistakes.
        var glide = Enumerable.Range(1, f.Count - 1).Where(i => voiced[i] && voiced[i - 1]).Select(i => Math.Abs(f[i].Pitch - f[i - 1].Pitch)).Where(d => d < 0.15).Order().ToArray();
        return glide.Length >= 12 && glide[glide.Length / 2] > 0.004;
    }
}

/// Loudness of music under speech: down just before the words, up again slowly after them.
public static class Duck
{
    public const double Down = 0.3, Up = 0.7;
    public static double Gain(double t, IEnumerable<(double From, double To)> talk, double depth)
    {
        double g = 1;
        foreach (var (a, b) in talk) g = Math.Min(g, 1 - depth * Math.Clamp(t < a ? 1 - (a - t) / Down : t > b ? 1 - (t - b) / Up : 1, 0, 1));
        return g;
    }
}

public sealed partial record Montage
{
    /// Clips whose speech makes music quieter. Music and guide sounds never do.
    internal List<(Clip Clip, double At)> Speakers => !Layers.Any(l => l is { Sound: true, Duck: > 0, Off: false, Clip.Muted: false }) ? [] :
    [
        .. Clips.Select((c, i) => (c, Start(i))).Where(x => !Silent && !x.c.Muted && x.c.Volume > 0.01 && x.c.Media.HasAudio),
        .. Layers.Where(l => !l.Off && !l.Clip.Muted && l.Clip.Volume > 0.01 && !l.Guide && l.Duck <= 0 && l.Clip.Media.HasAudio && !IsMusic(l)).Select(l => Visible(l)).OfType<(double At, Clip Clip)>().Select(v => (v.Clip, v.At))
    ];

    /// Speech on the axis, with short breaks between words closed. What is not known yet is left out.
    internal static List<(double From, double To)> Talking(IEnumerable<(Clip Clip, double At)> speakers)
    {
        List<(double From, double To)> all = [], joined = [];
        foreach (var (c, at) in speakers)
            if (Glos.Ask(c.Media) is { IsCompletedSuccessfully: true } heard)
                foreach (var (a, b) in heard.Result)
                    if (Math.Max(a, c.Start) is var x && Math.Min(b, c.End) is var y && y - x > 0.05) all.Add((at + c.Moment(x), at + Math.Min(c.Length, c.Moment(y))));
        foreach (var x in all.Order())
            if (joined.Count > 0 && x.From - joined[^1].To < 1.2) joined[^1] = (joined[^1].From, Math.Max(joined[^1].To, x.To)); else joined.Add(x);
        return joined;
    }
}
