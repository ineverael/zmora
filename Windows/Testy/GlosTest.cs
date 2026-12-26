using System.Runtime.InteropServices.WindowsRuntime;
using Zmora.Rdzen;

namespace Zmora.Testy;

/// Wind, speech and loudness, after WiatrTest and KontrolaTest of the Mac.
static class GlosTest
{
    const int Rate = 48000;
    static readonly string dir = Directory.CreateTempSubdirectory("zmora-glos-").FullName;
    static double Db(double v) => Math.Pow(10, v / 20);
    static bool Same(double? a, double b, double by) => a is { } x && Math.Abs(x - b) < by;

    static Media Sound(string name, double seconds, Func<int, double> f)
    {
        var path = Path.Combine(dir, name);
        using (var w = new NAudio.Wave.WaveFileWriter(path, new(Rate, 16, 2)))
            for (var i = 0; i < seconds * Rate; i++) { var v = (float)Math.Clamp(f(i), -1, 1); w.WriteSample(v); w.WriteSample(v * 0.5f); }
        return Nagranie.Probe(path);
    }
    static double[] Heard(Media m, double from, double seconds, double wind = 0)
    {
        using var s = new Sciezka(m, from, wind);
        var all = new float[(int)(seconds * Rate) * 2];
        // Uneven pieces, as the preview asks for them.
        for (var at = 0; at < all.Length; at += 1554) s.Read(all.AsSpan(at, Math.Min(1554, all.Length - at)));
        return [.. Enumerable.Range(0, all.Length / 2).Select(i => (double)all[2 * i])];
    }
    static (double Size, double Phase) Tone(ReadOnlySpan<double> s, double hz)
    {
        double a = 0, b = 0;
        for (var i = 0; i < s.Length; i++) { var x = 2 * Math.PI * hz * i / Rate; a += s[i] * Math.Cos(x); b += s[i] * Math.Sin(x); }
        return (2 * Math.Sqrt(a * a + b * b) / s.Length, Math.Atan2(b, a));
    }

    public static void Run()
    {
        try { Wind(); Speech(); Loudness(); }
        finally { Directory.Delete(dir, true); }
    }

    static uint seed = 7;
    static double Noise() { seed = seed * 1664525 + 1013904223; return (seed >> 8) / (double)(1 << 23) - 1; }

    static void Wind()
    {
        // Two voices of a tone under strong gusts.
        double brown = 0;
        var windy = Sound("wiatr.wav", 6, i =>
        {
            double t = (double)i / Rate, x = 2 * Math.PI * t;
            brown = brown * 0.996 + Noise() * 0.03;
            return 0.08 * Math.Sin(440 * x) + 0.06 * Math.Sin(1500 * x) + brown * (0.5 + 0.5 * Math.Sin(t * 2));
        });
        double[] a = Heard(windy, 1, 3), b = Heard(windy, 1, 3, 1);
        double Deep(double[] s) => Math.Sqrt(Enumerable.Range(0, 46).Sum(k => Math.Pow(Tone(s, 22 + 3 * k).Size, 2)));
        double less = 20 * Math.Log10(Deep(b) / Deep(a)), one = 20 * Math.Log10(Tone(b, 440).Size / Tone(a, 440).Size), two = 20 * Math.Log10(Tone(b, 1500).Size / Tone(a, 1500).Size);
        Check.That(less < -14 && Math.Abs(one) < 1.5 && Math.Abs(two) < 1, $"wiatr {less:0.0} dB, tony {one:0.0} {two:0.0}");
        Check.That(Math.Abs(Tone(a, 1500).Phase - Tone(b, 1500).Phase) < 0.05, "przesunięcie w czasie");
        var clean = Sound("czysty.wav", 3, i => 0.2 * Math.Sin(2 * Math.PI * 300 * i / Rate) + 0.1 * Math.Sin(2 * Math.PI * 2500 * i / Rate));
        Check.That(Math.Abs(20 * Math.Log10(Tone(Heard(clean, 0, 3, 0.5), 300).Size / Tone(Heard(clean, 0, 3), 300).Size)) < 0.5, "czysty dźwięk bez zmian");
        Console.WriteLine($"OK • szum wiatru ciszej o {-less:0} dB, głos bez zmian i w tym samym miejscu");
    }

    static void Speech()
    {
        // No speech in what a camera hears most often.
        double brown = 0, turn = 0;
        (string, Media)[] mute =
        [
            ("szum", Sound("szum.wav", 8, i => 0.2 * Noise())),
            ("wiatr", Sound("porywy.wav", 8, i => { brown = brown * 0.996 + Noise() * 0.05; return brown * (0.5 + 0.5 * Math.Sin(i * 3.0 / Rate)); })),
            ("silnik", Sound("silnik.wav", 8, i => { turn += (110 + 25 * Math.Sin(i * 2.0 / Rate)) / Rate; return 0.4 * (turn % 1 - 0.5) + 0.02 * Noise(); })),
            ("melodia", Sound("melodia.wav", 8, i => { var t = (double)i / Rate; var hz = 220 * Math.Pow(2, (int)(t * 4) * 5 % 12 / 12.0); return 0.4 * Math.Sin(2 * Math.PI * hz * t) * Math.Exp(-(t * 4 % 1) * 4); })),
            ("kroki", Sound("kroki.wav", 8, i => Noise() * Math.Exp(-(i * 2.0 / Rate % 1) * 15)))
        ];
        foreach (var (name, m) in mute) Check.That(Glos.Ask(m).Result.Length == 0, $"mowa w dźwięku „{name}”: " + string.Join(" ", Glos.Ask(m).Result));

        var voices = Windows.Media.SpeechSynthesis.SpeechSynthesizer.AllVoices;
        if (voices.Count == 0) { Console.WriteLine("BEZ PRÓBY • mowa: w tym Windows nie ma głosu"); return; }
        foreach (var v in voices)
        {
            using var talker = new Windows.Media.SpeechSynthesis.SpeechSynthesizer { Voice = v };
            var file = Path.Combine(dir, "glos.wav");
            using (var s = talker.SynthesizeTextToStreamAsync("Good morning everyone, today we are going to walk along the river and look at the old bridge.").GetAwaiter().GetResult().AsStreamForRead())
            using (var f = File.Create(file)) s.CopyTo(f);
            var raw = Nagranie.Probe(file);
            var voice = Heard(raw, 0, raw.Duration);
            int first = Array.FindIndex(voice, x => Math.Abs(x) > 0.02), last = Array.FindLastIndex(voice, x => Math.Abs(x) > 0.02);
            double from = 3 + (double)first / Rate, to = 3 + (double)last / Rate, all = 6 + raw.Duration;
            foreach (var noise in new[] { 0.0, 0.01 })
            {
                var talk = Sound($"mowa-{voices.ToList().IndexOf(v)}-{noise}.wav", all, i => (i - 3 * Rate is var k && k >= 0 && k < voice.Length ? voice[k] : 0) + noise * Noise());
                var spans = Glos.Ask(talk).Result;
                Check.That(spans.Length > 0 && Math.Abs(spans[0].From - from) < 0.6 && Math.Abs(spans[^1].To - to) < 0.7 && spans.Zip(spans.Skip(1)).All(x => x.Second.From - x.First.To < 1.2), $"{v.DisplayName}, szum {noise}: mowa od {from:0.0} do {to:0.0}, znaleziona {string.Join(" ", spans)}");
                if (noise > 0) continue;
                // Music goes down only under the words.
                var tune = Sound($"muzyka-{voices.ToList().IndexOf(v)}.wav", all, i => 0.3 * Math.Sin(2 * Math.PI * 880 * i / Rate));
                var film = new Media("obraz", 640, 360, all, 30, 0, Transfer.Sdr, false, "h264", 0);
                var m = new Montage([new(film, new())]) { Library = [film] }.AddMusic(tune, 0, out var id);
                m = m.Change(id, x => x with { Duck = 0.8 });
                m = m with { Library = [film, talk], Layers = [.. m.Layers, new Layer(true, new(talk, new()) { Volume = 0.02 }) { Anchor = m.Clips[0].Id }] };
                using var mix = new Miks(m, 0, true);
                var pcm = new float[(int)(all * Rate) * 2];
                for (var at = 0; at < pcm.Length; at += 1920) mix.Read(pcm.AsSpan(at, Math.Min(1920, pcm.Length - at)));
                double Loud(double t) => Tone([.. Enumerable.Range((int)(t * Rate), Rate / 5).Select(i => (double)pcm[2 * i])], 880).Size;
                double free = Loud(1), under = Loud((from + to) / 2), end = Loud(all - 0.5);
                Check.That(Math.Abs(under / free - 0.2) < 0.03 && Math.Abs(end / free - 1) < 0.02, $"muzyka {free:0.00} → {under:0.00} → {end:0.00}");
            }
        }
        Console.WriteLine($"OK • mowa ({voices.Count} głosów) znaleziona, muzyka pod nią cichnie do 20% i wraca");
    }

    static float[] Sine(double hz, double seconds, double level) => [.. Enumerable.Range(0, (int)(seconds * Rate)).SelectMany(i => { var v = (float)(level * Math.Sin(2 * Math.PI * hz * i / Rate)); return new[] { v, v }; })];
    static Loud Measure(int piece, params float[][] parts)
    {
        var m = new LoudMeter();
        float[] s = [.. parts.SelectMany(p => p)];
        for (var at = 0; at < s.Length; at += piece * 2) m.Feed(s.AsSpan(at, Math.Min(piece * 2, s.Length - at)));
        return m.Finish();
    }

    static void Loudness()
    {
        // Signals of EBU Tech 3341: a 1 kHz stereo sine reads as many LUFS as its peak has dBFS.
        foreach (var v in new[] { -23.0, -33 }) Check.That(Same(Measure(4096, Sine(1000, 20, Db(v))).Lufs, v, 0.1), "sinus " + v);
        var gate = Measure(777, Sine(1000, 10, Db(-72)), Sine(1000, 10, Db(-36)), Sine(1000, 60, Db(-23)), Sine(1000, 10, Db(-36)), Sine(1000, 10, Db(-72)));
        Check.That(Same(gate.Lufs, -23, 0.1), $"bramki {gate.Lufs}");
        Check.That(Same(Measure(4096, Sine(1000, 20, Db(-26)), Sine(1000, 20.1, Db(-20)), Sine(1000, 20, Db(-26))).Lufs, -23, 0.1), "zmienna głośność");
        // A sine at a quarter of the rate, sampled away from its tops: they lie between the samples.
        float[] hidden = [.. Enumerable.Range(0, Rate).SelectMany(i => { var v = (float)(0.5 * Math.Sin(Math.PI / 2 * i + Math.PI / 4)); return new[] { v, v }; })];
        Check.That(hidden.Max() < 0.36 && Same(Measure(4096, hidden).Peak, 0.5, 0.03), "szczyt między próbkami");
        var none = Measure(4096, new float[96000]);
        Check.That(none.Lufs == null && none.Change == 0 && Evener.Of(none) == null, "cisza");
        // Quiet with one bang: the gain is lifted, the bang is lowered without breaking.
        var s = Sine(400, 12, Db(-26));
        for (var i = 240000; i < 240480; i++) s[2 * i] = s[2 * i + 1] = (float)(0.9 * Math.Sin(i * 0.3));
        var was = Measure(4096, s);
        var e = Evener.Of(was)!;
        float[] once = [.. s], twice = [.. s];
        e.Apply(once, 0);
        const int half = 4096 * 5 + 13;
        e.Apply(twice.AsSpan(0, half * 2), 0);
        e.Apply(twice.AsSpan(half * 2), half);
        var now = Measure(4096, once);
        Check.That(twice.SequenceEqual(once) && now.Peak <= Loud.Ceiling * 1.01 && now.Lufs > was.Lufs + 4 && Same(now.Lufs, was.After!.Value, 2), $"huk {was.Lufs:0.0} → {now.Lufs:0.0}, szczyt {now.Peak:0.00}");
        // A real file comes to the target, from below and from above.
        var tone = Sound("ton.wav", 6, i => 0.5 * Math.Sin(2 * Math.PI * 440 * i / Rate));
        using (var p = System.Diagnostics.Process.Start("ffmpeg", $"-hide_banner -v error -y -f lavfi -i color=gray:s=640x360:r=30:d=6 -i \"{tone.Path}\" -c:v libx264 -pix_fmt yuv420p -c:a aac -b:a 256k \"{Path.Combine(dir, "ton.mp4")}\"")!) p.WaitForExit();
        var film = Nagranie.Probe(Path.Combine(dir, "ton.mp4"));
        double Written(double volume, bool even)
        {
            var o = Path.Combine(dir, $"plik-{volume}-{even}.mp4");
            Eksport.Run(new([new(film, new()) { Volume = volume }]), o, new(false, false) { Even = even });
            return Loud.Hear(new([new(Nagranie.Probe(o), new())]), 0, 6).Lufs!.Value;
        }
        double plain = Written(0.2, false), quiet = Written(0.2, true), loud = Written(2, true);
        Check.That(plain < -22 && Same(quiet, plain + Loud.Most, 0.5) || Same(quiet, Loud.Target, 0.4), $"cichy plik {plain:0.0} → {quiet:0.0}");
        Check.That(Same(loud, Loud.Target, 0.4), $"za głośny film ciszej: {loud:0.0}");
        Console.WriteLine($"OK • głośność zgodna z sygnałami EBU, plik {plain:0.0} → {quiet:0.0} LUFS, a głośny → {loud:0.0} LUFS");
    }
}
