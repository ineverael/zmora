using System.Diagnostics;
using Zmora.Rdzen;

namespace Zmora.Testy;

/// Frames that were never recorded against real ones, as in PlynnieTest.swift.
static class PlynnieTest
{
    static readonly string dir = Directory.CreateTempSubdirectory("zmora-plynnie-").FullName;
    static string At(string name) => Path.Combine(dir, name);

    // A forest-like pattern without repetition.
    static double Hash(int x, int y) { unchecked { var n = (uint)(x * 374761393 + y * 668265263); n = (n ^ n >> 13) * 1274126177; return ((n ^ n >> 16) & 0xffff) / 65535.0; } }
    static double Soft(double x, double y)
    {
        int i = (int)Math.Floor(x), j = (int)Math.Floor(y);
        double u = x - i, v = y - j, a = u * u * (3 - 2 * u), b = v * v * (3 - 2 * v);
        return (Hash(i, j) * (1 - a) + Hash(i + 1, j) * a) * (1 - b) + (Hash(i, j + 1) * (1 - a) + Hash(i + 1, j + 1) * a) * b;
    }
    internal static double Wood(double x, double y) => 0.1 + 0.8 * (0.55 * Soft(x / 22, y / 22) + 0.45 * Soft(x / 8, y / 8));

    /// The picture runs 270 points a second. Its last third is another place, so there is a cut inside the recording.
    static Media Film(string name, int fps)
    {
        OsobaTest.Film(At(name), 640, 360, fps, fps * 3 / 2, (x, y, n) => { var t = (double)n / fps; var g = Wood(x + 270 * t + (t < 0.99 ? 0 : 5000), y + 60 * t); return (g, g, g); });
        return Nagranie.Probe(At(name));
    }
    static double Close(Rgb[,] a, Rgb[,] b) { double s = 0; for (var y = 0; y < 360; y++) for (var x = 0; x < 640; x++) s += Math.Pow(a[x, y].G - b[x, y].G, 2); return 10 * Math.Log10(640 * 360 / Math.Max(1e-9, s)); }
    static double Spread(Rgb[,] a) { double s = 0; foreach (var c in a) s += Math.Abs(c.G - 0.5); return s / a.Length; }
    static bool Rubbish => Directory.Exists(Podklad.Folder) && Directory.EnumerateFiles(Podklad.Folder, "niepelne*").Any();

    public static void Run()
    {
        var was = Podklad.Folder;
        Podklad.Folder = At("pomocnicze");
        try { Smooth(); }
        finally { (Podklad.Folder, Podklad.Room) = (was, null); Directory.Delete(dir, true); }
    }

    static void Smooth()
    {
        Media film = Film("las30.mp4", 30), truth = Film("las60.mp4", 60);
        using var karta = new Karta();
        var clip = new Clip(film, new()) { Start = 0.2, End = 1.3, Speed = 0.5, SpeedEnd = 0.5 };
        var plain = new Montage([clip]);
        Check.That(Podklad.Missing(plain).Count == 0, "bez włączenia nic");
        var p = plain.Change(clip.Id, c => c with { Smooth = true });
        Check.That(Podklad.Missing(p) is [Dense { Times: 2 }], "potrzeba");
        var real = new Montage([clip with { Media = truth }]);
        foreach (var processor in new[] { true, false })
        {
            Koder.ProcessorOnly = processor;
            var last = 0.0;
            var clock = Stopwatch.StartNew();
            try { Podklad.Missing(p)[0].Make(default, v => last = Math.Max(last, v)); } finally { Koder.ProcessorOnly = false; }
            Check.That(Podklad.Missing(p).Count == 0 && last == 1 && !Rubbish, "jeden plik");
            double worst = 99, repeated = 0;
            var n = 0;
            // Every second frame of the slowed film is a made one.
            for (var k = 5; k < 41; k += 4, n++)
            {
                var t = k / 30.0 + 0.001;
                var r = ObrazTest.Frame(karta, real, t);
                worst = Math.Min(worst, Close(ObrazTest.Frame(karta, p, t), r));
                repeated += Close(ObrazTest.Frame(karta, plain, t), r);
            }
            Check.That(worst > 28 && worst > repeated / n + 8, $"dorobione klatki {worst:0.0} dB, powtórzone {repeated / n:0.0} dB");
            // Across a cut in the recording there is one of the two places, not a mixture.
            var still = Spread(ObrazTest.Frame(karta, real, 0.3));
            for (var k = -2; k <= 2; k++) Check.That(Spread(ObrazTest.Frame(karta, p, 1.58 + k / 30.0)) is var s && s > still * 0.8, $"mieszanka na cięciu {k}: {s} {still}");
            Console.WriteLine($"OK • dorobione klatki ({(processor ? "procesor" : "karta")}, {clock.ElapsedMilliseconds} ms): najgorsza {worst:0.0} dB od prawdy, powtórzone {repeated / n:0.0} dB");
            if (processor) foreach (var f in Podklad.Files("plynne-").ToList()) File.Delete(f);
        }

        // Trims inside, a split and a gentler speed use the same file. A slower one does not.
        var q = p.Do(Cut.Split, 0.8);
        q = q.Change(q.Clips[1].Id, c => c with { Speed = 0.7, SpeedEnd = 1 });
        Check.That(q.Clips.Count == 2 && q.Clips.All(c => c.Smooth) && Podklad.Missing(q).Count == 0, "podział i nowa prędkość");
        Check.That(Podklad.Missing(q.Change(q.Clips[0].Id, c => c with { Speed = 0.25 })) is [Dense { Times: 4 }], "wolniejsze potrzebuje więcej klatek");
        var fast = p.Change(clip.Id, c => c with { Speed = 1, SpeedEnd = 1 });
        Check.That(Dense.Of(fast, fast.Clips[0]) == null && Dense.Of(fast with { Fps = 60 }, fast.Clips[0]) is { Times: 2 }, "30 w filmie 60");

        // The export makes what is missing and says so.
        q = p.Change(clip.Id, c => c with { Speed = 0.25 });
        List<string> stages = [];
        Eksport.Run(q, At("zwolnione.mp4"), new(false, false) { Even = false }, null, default, stages.Add);
        Check.That(stages is ["Dorabiam klatki", "Zapisuję film"] && Math.Abs(Nagranie.Probe(At("zwolnione.mp4")).Duration - q.Length) < 0.05, "eksport " + string.Join(", ", stages));

        // Ten bits and HDR stay what they were.
        using (var f = Process.Start(new ProcessStartInfo("ffmpeg", $"-hide_banner -v error -y -f lavfi -i color=black:s=640x360:r=30:d=1,format=yuv420p10le,geq=lum='64+876*0.6':cb=470:cr=550,setparams=range=tv:color_primaries=bt2020:color_trc=arib-std-b67:colorspace=bt2020nc -c:v libx265 -x265-params log-level=error -crf 4 -tag:v hvc1 \"{At("hlg.mov")}\"") { UseShellExecute = false })!) f.WaitForExit();
        var hlg = new Clip(Nagranie.Probe(At("hlg.mov")), new()) { Speed = 0.5, SpeedEnd = 0.5 };
        var bright = ObrazTest.Frame(karta, new([hlg]), 0.8)[320, 180];
        var soft = new Montage([hlg with { Smooth = true }]);
        Podklad.Missing(soft)[0].Make(default);
        Check.That(Nagranie.Probe(Podklad.Files("plynne-").MaxBy(File.GetLastWriteTimeUtc)!) is { Ten: true, Transfer: Transfer.Hlg }, "HDR w płynnym zwolnieniu");
        Check.That(ObrazTest.Frame(karta, soft, 0.8)[320, 180] is var now && Check.Far(now, bright) < 0.01, $"barwa {now} {bright}");

        // Breaking leaves nothing behind, a full disk is told in time.
        var big = Podklad.Missing(p.Change(clip.Id, c => c with { Speed = 0.12, SpeedEnd = 0.12 }))[0];
        using var stop = new CancellationTokenSource();
        bool Fails<T>(Action a) where T : Exception { try { a(); return false; } catch (T) { return true; } }
        Check.That(Fails<OperationCanceledException>(() => big.Make(stop.Token, _ => stop.Cancel())) && !Rubbish && big.Find() == null, "przerwanie");
        Podklad.Room = 1000;
        Check.That(Fails<Failure>(() => big.Make(default)), "brak miejsca");
        Podklad.Room = null;

        // The project remembers it.
        Projekt.Save(p, At("s.lumora"));
        var doc = Projekt.Read(At("s.lumora"));
        var (back, unseen) = Projekt.Build(doc, At("s.lumora"));
        Check.That(back.Clips[0].Smooth && unseen.Length == 0 && (int)doc["version"]! == 10 && !p.Clips[0].Bare.Smooth, "zapis");
        Console.WriteLine("OK • płynne zwolnienie: cięcie w nagraniu, podział bez liczenia od nowa, eksport, HDR, przerwanie, brak miejsca, zapis");
    }
}
