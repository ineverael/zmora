using System.Diagnostics;
using System.Text.Json.Nodes;
using Zmora.Rdzen;

namespace Zmora.Testy;

/// Music made in code, with known beats. The numbers are those of RytmTest.swift.
sealed class Tune
{
    public const int Hz = 44100;
    public readonly float[] S;
    ulong seed = 11;
    public Tune(double length) => S = new float[(int)(length * Hz)];
    public double Dice() { seed = unchecked(seed * 6364136223846793005 + 1442695040888963407); return (seed >> 33) / (double)(1L << 31) * 2 - 1; }
    public void Add(double t, double length, Func<double, double> f)
    {
        var a = (int)(t * Hz);
        for (var i = 0; i < (int)(length * Hz); i++) if (a + i >= 0 && a + i < S.Length) S[a + i] += (float)f(i / (double)Hz);
    }
    static double Sin(double f, double x) => Math.Sin(2 * Math.PI * f * x);
    public void Click(double t, double v = 0.7) => Add(t, 0.03, x => v * Sin(1500, x) * Math.Exp(-x * 150));
    public void Kick(double t, double v = 0.9) => Add(t, 0.25, x => v * Math.Sin(2 * Math.PI * (50 * x + 4 * (1 - Math.Exp(-x * 30)))) * Math.Exp(-x * 14));
    public void Snare(double t, double v = 0.6) { var r = Enumerable.Range(0, 8000).Select(_ => Dice()).ToArray(); Add(t, 0.18, x => v * (0.7 * r[Math.Min(7999, (int)(x * Hz))] + 0.3 * Sin(190, x)) * Math.Exp(-x * 22)); }
    public void Hat(double t, double v = 0.12) { var old = 0.0; var r = Enumerable.Range(0, 2300).Select(_ => { var d = Dice(); var x = d - old; old = d; return x; }).ToArray(); Add(t, 0.05, x => v * r[Math.Min(2299, (int)(x * Hz))] * Math.Exp(-x * 80)); }
    public void Chord(double a, double b, double v = 0.12) => Add(a, b - a, x => v * (Sin(220, x) + Sin(277.2, x) + Sin(329.6, x) + 0.5 * Sin(880, x) + 0.4 * Sin(1760, x)));
    public void Noise(double v) { for (var i = 0; i < S.Length; i++) S[i] += (float)(v * Dice()); }
    /// Hard, fast compression: level stays almost flat.
    public void Squash() { var e = 0.05; for (var i = 0; i < S.Length; i++) { double x = S[i]; e = Math.Max(Math.Abs(x), e * 0.9994); S[i] = (float)(Math.Tanh(x / Math.Max(0.03, e) * 1.5) * 0.85); } }
    public void Write(string path)
    {
        using var w = new NAudio.Wave.WaveFileWriter(path, new NAudio.Wave.WaveFormat(Hz, 16, 1));
        w.WriteSamples([.. S.Select(v => (short)(Math.Clamp(v, -1, 1) * 32000))], 0, S.Length);
    }
    public float[] Thin() { using var m = new Mono(Hz); return [.. m.Take(S, 1), .. m.Take([], 1)]; }
}

static class RytmTest
{
    static readonly string dir = Directory.CreateTempSubdirectory("zmora-rytm-").FullName;
    static string At(string n) => Path.Combine(dir, n);
    static List<double> Grid(double bpm, double first, double length) { List<double> g = []; for (var i = 0; first + i * 60 / bpm < length - 0.1; i++) g.Add(first + i * 60 / bpm); return g; }
    static Tune Drums(List<double> g, double length) { var t = new Tune(length); t.Chord(0, length); for (var i = 0; i < g.Count; i++) if (i % 2 == 0) t.Kick(g[i]); else t.Snare(g[i]); t.Squash(); return t; }
    static Beats.Curves Curves(Tune t) { var r = new Beats.Reader(); r.Add(t.Thin()); return r.Finish(); }
    static bool Fails(Action f) { try { f(); return false; } catch (Failure) { return true; } }
    static readonly Dictionary<string, Beats.Found> none = [];

    public static void Run()
    {
        try { Found(); Tapping(); Hearing(); Cutting(); Fitting(); File_(); }
        finally { Directory.Delete(dir, true); }
        Console.WriteLine("Rytm: OK");
    }

    /// Every wanted beat is found, nothing is added, and there is no constant shift.
    static Beats.Found Right(string what, Tune t, List<double> want, double? tempo = null, double limit = 0.03, Beats.Curves? curves = null)
    {
        var f = Beats.Find(curves ?? Curves(t), 0, t.S.Length / (double)Tune.Hz);
        Check.That(f.Reason == null, $"{what}: {f.Reason}");
        var e = want.Select(w => f.Hits.Select(h => h - w).MinBy(Math.Abs)).ToList();
        Check.That(e.All(x => Math.Abs(x) < limit) && Math.Abs(Beats.Middle(e)) < 0.008 && f.Hits.Count == want.Count, $"{what}: błąd {e.Max(Math.Abs)}, przesunięcie {Beats.Middle(e)}, uderzeń {f.Hits.Count} z {want.Count}");
        Check.That(tempo is not { } b || Math.Abs(f.Tempo - b) < 0.5, $"{what}: tempo {f.Tempo}");
        return f;
    }

    static void Found()
    {
        foreach (var b in new[] { 85.0, 120, 170 })
        {
            var beat = Grid(b, 0.17, 30);
            var click = new Tune(30);
            foreach (var x in beat) click.Click(x);
            Right($"kliknięcia {b}", click, beat, b);
            var other = Right($"perkusja {b}", Drums(beat, 30), beat, b).Other;
            Check.That(b == 85 || other is { } o && Math.Abs(o - b / 2) < 1, $"drugie tempo {other}");
        }
        for (var first = 0; first < 4; first++)
        {
            var beat = Grid(100, 0.3, 32);
            var bar = new Tune(32);
            bar.Chord(0, 32);
            for (var i = 0; i < beat.Count; i++) { bar.Kick(beat[i], i % 4 == first ? 1 : 0.4); bar.Snare(beat[i], 0.2); }
            var r = Right($"akcent {first}", bar, beat, 100);
            Check.That(Math.Abs(r.Bars[0] - beat[first]) < 0.03 && r.BarSure > 0.2 && r.Bars.Zip(r.Bars.Skip(1), (p, q) => q - p).All(d => Math.Abs(d - 2.4) < 0.05), $"początek taktu {first}: {r.Bars[0]} {r.BarSure}");
        }
        List<double> g = [];
        for (var x = 0.2; x < 39.8; x += 60 / (100 + 6 * x / 40)) g.Add(x);
        var t = new Tune(40);
        foreach (var x in g) t.Click(x);
        Right("tempo rosnące", t, g, limit: 0.04);
        Right("perkusja rosnąca", Drums(g, 40), g, limit: 0.04);
        g = Grid(120, 0.25, 32);
        t = new(32);
        for (var i = 0; i < g.Count; i++) { t.Hat(g[i], 0.3); if (g[i] > 8) { if (i % 2 == 0) t.Kick(g[i]); else t.Snare(g[i]); } }
        t.Chord(16.25, 32, 0.2);
        var f = Right("wejścia", t, g, 120);
        Check.That(f.Entries is [var a, var c] && Math.Abs(a.T - 8.25) < 0.03 && Math.Abs(c.T - 16.25) < 0.03, "mocne wejścia " + string.Join(" ", f.Entries));

        // No rhythm is said plainly.
        List<(string, Tune)> wrong = [("cisza", new(30))];
        t = new(30);
        t.Noise(0.3);
        wrong.Add(("szum", t));
        for (var s = 0; s < 5; s++)
        {
            t = new(30);
            for (var i = 0; i < s * 7; i++) t.Dice();
            for (var y = 0.4; y < 29; y += 0.65 + 0.45 * t.Dice()) t.Click(y);
            wrong.Add(($"nierówne {s}", t));
        }
        foreach (var (what, x) in wrong) Check.That(Beats.Find(Curves(x), 0, 30) is { Reason: not null, Hits.Count: 0 }, "zmyślony rytm: " + what);

        // Four minutes from a file, and nothing from outside the asked part shows in the result.
        g = Grid(170, 0.2, 240);
        t = new(240);
        for (var i = 0; i < g.Count; i++) if (i % 2 == 0) t.Kick(g[i]); else t.Snare(g[i]);
        t.Write(At("dluga.wav"));
        var clock = Stopwatch.StartNew();
        var all = Beats.Of(Nagranie.Probe(At("dluga.wav")));
        Right("4 minuty", t, g, 170, curves: all);
        Console.WriteLine($"  4 minuty dźwięku: {clock.Elapsed.TotalSeconds:0.00} s");
        Check.That(clock.Elapsed.TotalSeconds < 8, "czas mierzenia");
        Check.That(ReferenceEquals(all, Beats.Of(Nagranie.Probe(At("dluga.wav")))), "drugi raz z pamięci");
        var part = Beats.Find(all, 50, 65);
        for (var i = 0; i < t.S.Length; i++) if (i < 50 * Tune.Hz || i > 65 * Tune.Hz) t.S[i] = 0;
        foreach (var x in Grid(133, 0.1, 240)) if (x < 49.9 || x > 65.05) t.Click(x, 0.9);
        var twin = Beats.Find(Curves(t), 50, 65);
        Check.That(part.Reason == null && part.Hits.Count == twin.Hits.Count && part.Hits.Zip(twin.Hits).All(p => Math.Abs(p.First - p.Second) < 0.002) && part.Hits.All(h => h is >= 50 and < 65), "wynik zależy od dźwięku spoza zakresu");
        // MP3 and AAC begin with a little silence that the player leaves out. Beats must not move by it.
        foreach (var (name, codec) in new[] { ("muzyka.mp3", "libmp3lame"), ("muzyka.m4a", "aac") })
        {
            var beat = Grid(120, 0.25, 20);
            Drums(beat, 20).Write(At("krotka.wav"));
            using (var p = Process.Start("ffmpeg", $"-v error -y -i \"{At("krotka.wav")}\" -c:a {codec} -b:a 192k \"{At(name)}\"")) p.WaitForExit();
            Right(name, new(20), beat, 120, curves: Beats.Of(Nagranie.Probe(At(name))));
        }
    }

    static Media Film(double length) => new(@"C:\film.mp4", 1920, 1080, length, 30, 0, Transfer.Sdr, true, "h264", 0);
    static Media Song(double length, string path = @"C:\muzyka.wav") => new(path, 0, 0, length, 0, 0, Transfer.Sdr, true, "pcm", 0);

    static void Tapping()
    {
        // Beats of a song go with it.
        var m = new Montage([new(Film(30), new())]) { Music = [Song(60)] }.AddMusic(Song(60), 0, out var id).Slip(id, 10);
        for (var k = 0; k < 12; k++) m = m.Tap(new Tap(1 + k * 0.5 + (k % 2 == 0 ? 0.02 : -0.02), k % 4 == 0));
        m = m.Tap(new Tap(1.05));
        Check.That(m.Taps.Count == 12 && m.Taps[0] is { Path: @"C:\muzyka.wav", Strong: true } && Check.Same(m.Taps[0].T, 11.02) && m.Tapped.Count == 12 && !m.Tapped[1].Strong, "wystukane uderzenia");
        m = m.EvenTaps(out var bpm);
        Check.That(bpm is { } b && Math.Abs(b - 120) < 1 && m.Taps.Zip(m.Taps.Skip(1), (p, q) => q.T - p.T).All(d => Math.Abs(d - 0.5) < 0.005), $"wyrównanie {bpm}");
        m = m.MoveLayer(id, 2);
        Check.That(Check.Same(m.Tapped[0].T, m.Taps[0].T - 10 + 2) && m.Held(none).Count == 12, "uderzenia idą za piosenką");
        Check.That(m.SongStart == null && m.MoveLayer(id, 0).Change(id, l => l with { Guide = true }).SongStart is { } s && Check.Same(s, 10), "początek dla Instagrama");
        Check.That(new Montage([new(Film(30), new())]).Tap(new Tap(3, true)).Tapped.SequenceEqual([new Mark(3, true)]), "stukanie bez pliku");

        Check.That(Tap.Even(new[] { 0, 0.5, 1.01, 2.5, 3, 3.49 }.Select(t => new Tap(t))) is { Taps.Count: 6, Bpm: > 119 and < 121 }, "przerwa w stukaniu");
        Check.That(Tap.Even(new[] { 0, 0.4, 1.3, 1.6, 2.9, 3.2, 4.4 }.Select(t => new Tap(t))) == null, "nierówne stukanie");
        var beat = new Metro(90, 0.5, 3).Beats(10);
        Check.That(Check.Same(beat[0].T, 0.5) && beat[0].Strong && !beat[1].Strong && beat[3].Strong && Check.Same(beat[1].T - beat[0].T, 60 / 90.0) && beat[^1].T < 10, "metronom");
        Check.That(Check.Same(new Metro(120, 1.1).Beats(4)[0].T, 0.1) && !new Metro(10).Valid, "uderzenia przed początkiem");
        // The click is heard in the preview only, and exactly on the beat.
        var quiet = new Montage([new(Film(4) with { HasAudio = false }, new())]) { Metro = new(120, 0.5) };
        float Loud(bool final, double at) { using var x = new Miks(quiet, at, final); var p = new float[960]; x.Read(p); return p.Max(Math.Abs); }
        Check.That(Loud(false, 1) > 0.2 && Loud(false, 0.98) < 0.001 && Loud(false, 0.5) > Loud(false, 1) + 0.1 && Loud(true, 1) == 0, "klikanie");
        Check.That(Trick.Calmed([0.1, 0, 0.5, 0.7, 0.9]).SequenceEqual([0, 0.5, 0.9]), "najwyżej trzy na sekundę");
    }

    /// A song from a phone, heard by a microphone in a room: no bass, noise, quiet, and it starts after a while.
    static (Tune, List<double>) Room(double bpm, double first, double? song, double length = 26)
    {
        var g = Grid(bpm, first, length);
        var t = new Tune(length);
        t.Chord(song ?? 0, length, 0.1);
        for (var i = 0; i < g.Count; i++) { if (i % 2 == 0) t.Kick(g[i]); else t.Snare(g[i]); t.Hat(g[i]); if (i % 4 == 0) t.Click(g[i], 0.4); }
        // A phone speaker loses what lies low.
        float low = 0;
        for (var i = 0; i < t.S.Length; i++) { low += (t.S[i] - low) * 0.06f; t.S[i] = (t.S[i] - low) * 0.12f; }
        t.Noise(0.004);
        return (t, g);
    }

    static void Hearing()
    {
        foreach (var (bpm, first, song) in new (double, double, double?)[] { (96, 3.2, 3.2), (128, 2.5, 2.5), (140, 0.3, null) })
        {
            var (t, g) = Room(bpm, first, song);
            var h = Heard.Read(t.Thin());
            Check.That(Math.Abs(h.Bpm - bpm) < 0.5, $"tempo {h.Bpm} zamiast {bpm}");
            var off = g.Select(w => h.Beats.Min(b => Math.Abs(b.T - w))).Order().ToList();
            Check.That(off[off.Count * 9 / 10] < 0.035, $"uderzenia {bpm}");
            Check.That(song is { } s ? h.Began is { } b && Math.Abs(b - s) < 0.06 : h.Began == null, $"początek {h.Began} zamiast {song}");
            // The film is longer than the recording: the beat goes on, and keeps its place.
            var m = new Montage([new(Film(60), new())]) { Metro = new(), Taps = [new(1, true, "/muzyka.wav"), new(5)] }.Hear(h, 2, out var n);
            var mine = m.Taps.Where(x => x.Path == null).ToList();
            Check.That(n == mine.Count && m.Metro == null && m.Taps.Count == n + 1 && mine.All(x => x.T is >= 1.999 and < 60) && m.Rhythm.Count == n, $"na osi {n}");
            Check.That(Math.Abs(mine[0].T - 2) < 0.06 && mine[^1].T > 60 - 2 * h.Step && mine.Zip(mine.Skip(1), (p, q) => q.T - p.T).All(d => Math.Abs(d - 60 / bpm) < 0.05), "od głowicy do końca, równo");
            Check.That(mine.TakeLast(16).Count(x => x.Strong) is >= 3 and <= 8, "mocne uderzenia");
        }
        var bad = new Tune(12);
        bad.Noise(0.0005);
        Check.That(Fails(() => Heard.Read(bad.Thin())), "cisza przyjęta");
        bad.Noise(0.2);
        Check.That(Fails(() => Heard.Read(bad.Thin())), "szum przyjęty");
        Check.That(Fails(() => Heard.Read(Room(120, 0.5, 0.5, 5).Item1.Thin())), "za krótkie przyjęte");
        Check.That(Montage.Empty.Hear(new([new(1, true), new(1.5, false)], 0.5, 4, null, 1), 0, out var two).Taps.Select(x => x.T).SequenceEqual([0, 0.5]) && two == 2, "pusta oś");
    }

    static void Cutting()
    {
        var film = Film(60);
        var taps = Enumerable.Range(0, 80).Select(i => new Tap(i * 0.5, i % 4 == 0)).ToList();
        var m = new Montage([new(film, new()) { End = 40 }]) { Taps = taps };
        var beats = m.Pulse(none);
        Check.That(m.PaceFor(beats) == CutPace.Even && Montage.Empty.Pulse(none).Count == 0, "tempo dla jednego ujęcia");
        static IEnumerable<double> Edges(Montage x) => Enumerable.Range(1, x.Clips.Count).Select(x.Start);
        List<int> counts = [];
        foreach (var pace in new[] { CutPace.Calm, CutPace.Even, CutPace.Quick })
        {
            var r = m.ToRhythm(beats, pace).Result;
            counts.Add(r.Clips.Count);
            Check.That(Edges(r).All(e => beats.Any(b => Math.Abs(b.T - e) < 0.051 && (b.Strong || pace == CutPace.Quick))), $"{pace} poza uderzeniem");
            Check.That(r.Length is > 20 and < 25 && r.Clips[0].Start == 0 && Math.Abs(r.Clips[^1].End - 40) < 0.01 && r.Clips.Zip(r.Clips.Skip(1), (p, q) => q.Start - p.End).All(d => d > 0.25) && r.Taps == m.Taps, $"{pace} długość {r.Length}");
        }
        Check.That(counts[0] < counts[1] && counts[1] < counts[2], "gęstość " + string.Join(" ", counts));
        // A montage of short clips keeps every clip, and only their ends move.
        m = new Montage([.. new[] { (0.0, 2.3), (5, 8.1), (10, 11.7), (20, 24.6), (30, 30.3) }.Select(p => new Clip(film, new()) { Start = p.Item1, End = p.Item2 })]) { Taps = taps };
        var ends = m.ToRhythm(m.Pulse(none), CutPace.Ends).Result;
        Check.That(m.PaceFor(m.Pulse(none)) == CutPace.Ends && ends.Clips.Count == 5 && ends.Clips.Zip(m.Clips).All(p => p.First.Id == p.Second.Id && p.First.Start == p.Second.Start && p.First.End <= p.Second.End + 0.001), "montaż");
        Check.That(Edges(ends).SkipLast(1).All(e => beats.Any(b => Math.Abs(b.T - e) < 0.051)), "końce ujęć " + string.Join(" ", Edges(ends)));
        Check.That(Fails(() => ends.ToRhythm(m.Pulse(none), CutPace.Ends)) && Fails(() => m.ToRhythm([], CutPace.Even)) && Fails(() => Montage.Empty.ToRhythm(beats, CutPace.Even)), "odmowy cięć");
        var held = m.AddOverlay(film, 40, 41.5, 4, out _);
        Check.That(Math.Abs(held.ToRhythm(held.Pulse(none), CutPace.Ends).Result.Clips[1].Length - 3.1) < 0.001, "ujęcie pod przebitką");
        Check.That((m with { Taps = [.. Enumerable.Range(0, 30).Select(i => new Tap(i * 0.4))] }).Pulse(none).Count(x => x.Strong) == 8, "takty bez mocnych uderzeń");
    }

    static void Fitting()
    {
        // 120 a minute, sections of 16 beats with different chords: A B A B C B A.
        int[] order = [0, 1, 0, 1, 2, 1, 0];
        const double step = 0.5;
        var n = order.Length * 16;
        var length = n * step + 0.5;
        var t = new Tune(length);
        for (var i = 0; i < n; i++)
        {
            var x = 0.25 + i * step;
            if (i % 4 == 0) t.Kick(x); else if (i % 2 == 0) t.Snare(x);
            t.Hat(x, 0.3);
            var f = new[] { 220.0, 330, 494 }[order[i / 16]] * new[] { 1, 1.25, 1.5, 1.25 }[i % 4];
            t.Add(x, 0.45, z => 0.2 * Math.Sin(2 * Math.PI * f * z) * Math.Exp(-z * 3) + 0.05 * Math.Sin(2 * Math.PI * f * 4 * z));
        }
        t.Write(At("piosenka.wav"));
        var song = Nagranie.Probe(At("piosenka.wav"));
        var c = Beats.Of(song);
        var found = Beats.Find(c, 0, length);
        Check.That(found.Reason == null && Math.Abs(found.Tempo - 120) < 1, "tempo utworu");
        foreach (var want in new[] { 20, 33.3, 45, 80 })
        {
            var r = Refit.Find(c, found, 0, length, want);
            Check.That(Math.Abs(r.Length - want) < step * 2 + 0.05 && r.Pieces[0] is { From: 0, To: > 4 } && r.Pieces[^1].To == length && r.Pieces[^1].To - r.Pieces[^1].From > 3.5, $"długość {want}: {r.Length}");
            foreach (var (a, b) in r.Pieces.Zip(r.Pieces.Skip(1)))
            {
                double i = (a.To - 0.25) / step, j = (b.From - 0.25) / step;
                Check.That(Math.Abs(i - Math.Round(i)) < 0.09 && Math.Abs(j - Math.Round(j)) < 0.09 && ((int)Math.Round(i) - (int)Math.Round(j)) % 4 == 0, $"cięcie poza uderzeniem {i} {j}");
            }
            Check.That(r.Rough < 0.75 && r.Pieces.Count <= 6, $"podobne miejsca {want}: {r.Rough} {r.Pieces.Count}");
        }
        Check.That(Refit.Find(c, found, 0, length, length).Pieces.Count == 1 && Fails(() => Refit.Find(c, found, 0, length, 4)) && Fails(() => Refit.Find(c, new("cisza"), 0, length, 20)), "już pasuje i odmowy");

        var m = new Montage([new(Film(40) with { HasAudio = false }, new()) { End = 30 }]) { Music = [song] }.AddMusic(song, 2, out var id).Change(id, l => l with { Clip = l.Clip with { Volume = 0.6, FadeOut = 1 } });
        var ask = m.Refitting(id);
        Check.That(ask.From == 0 && Math.Abs(ask.To - length) < 0.05 && Check.Same(ask.Length, 28), "czego potrzeba " + ask);
        m = m.Fit(id, ask.Find(), out id);
        var all = m.Tune(id);
        var end = all[^1].At + all[^1].Clip.Length;
        Check.That(all.Count > 1 && all.Count == m.Layers.Count && all.All(l => l.Clip.Volume == 0.6) && all[^1].Clip.FadeOut >= 0.99 && Math.Abs(end - 30) < step * 2 + 0.05 && end <= 30.02, $"kawałki na osi, koniec {end}");
        // No gap at the joints. The notes themselves leave up to 50 ms of silence before a beat.
        using (var mix = new Miks(m, 0, true))
        {
            var heard = new float[30 * Sciezka.Rate * 2];
            mix.Read(heard);
            foreach (var l in all.Skip(1))
                for (var q = l.At - 0.4; q < l.At + 0.1; q += 0.1)
                    Check.That(heard.AsSpan((int)(q * Sciezka.Rate) * 2, Sciezka.Rate / 10 * 2).ToArray().Max(Math.Abs) > 0.005, $"przerwa w muzyce {q}");
        }
        m = m with { Clips = [m.Clips[0] with { End = 20 }] };
        ask = m.Refitting(id);
        Check.That(Check.Same(ask.Length, 18) && ask.From == 0 && Math.Abs(ask.To - length) < 0.05, "jeszcze raz");
        m = m.Fit(id, ask.Find(), out id);
        Check.That(m.Tune(id) is [.., var last] && Math.Abs(last.At + last.Clip.Length - 20) < step * 2 + 0.05 && m.Layers.Count == m.Tune(id).Count, "krótszy film");
        Check.That(Fails(() => (m with { Layers = [.. m.Layers.Select(l => l with { Locked = true })] }).Refitting(id)), "zablokowana muzyka");
    }

    /// Written as the Mac writes it, and read back the same.
    static void File_()
    {
        using (var p = Process.Start("ffmpeg", $"-v error -y -f lavfi -i color=gray:s=320x180:r=30:d=4 -c:v libx264 \"{At("obraz.mp4")}\"")) p.WaitForExit();
        var song = Nagranie.Probe(At("piosenka.wav"));
        var m = new Montage([new(Nagranie.Probe(At("obraz.mp4")), new())]) { Music = [song], Metro = new(98.5, 0.25, 3, false), Taps = [new(1, true), new(2.5, false, song.Path)] }.AddMusic(song, 0, out _);
        Projekt.Save(m, At("p.lumora"));
        var doc = (JsonObject)JsonNode.Parse(File.ReadAllText(At("p.lumora")))!;
        Check.That((int)doc["version"]! == 11 && doc["taps"]!.ToJsonString().StartsWith("[{\"t\":1,\"strong\":true},{\"t\":2.5,\"strong\":false,\"path\":\"/") && (string)doc["taps"]![1]!["path"]! == (string)doc["music"]![0]!["path"]!, "zapis rytmu " + doc["taps"]);
        Check.That(doc["metro"]!.ToJsonString() == "{\"bpm\":98.5,\"from\":0.25,\"bar\":3,\"click\":false}", "zapis metronomu");
        var back = Projekt.Build(doc, At("p.lumora")).Montage;
        Check.That(back.Taps.SequenceEqual(m.Taps) && back.Metro == m.Metro, "odczyt rytmu");
        doc["metro"]!["bpm"] = 10;
        Check.That(Fails(() => Projekt.Build(doc, At("p.lumora"))), "złe tempo przyjęte");
    }
}
