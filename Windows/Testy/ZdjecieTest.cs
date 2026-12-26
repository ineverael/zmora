using Zmora.Rdzen;

namespace Zmora.Testy;

/// Photos on the axis, after ObrazTest of the Mac.
static class ZdjecieTest
{
    static readonly string dir = Directory.CreateTempSubdirectory("zmora-zdjecie-").FullName, home = Path.Combine(dir, "Obrazy");
    static string At(string name) => Path.Combine(dir, name);
    static bool Same(double a, double b, double by = 0.01) => Math.Abs(a - b) < by;
    static bool Fails(Action a) { try { a(); return false; } catch (Failure) { return true; } }
    static void Make(string name, string args)
    {
        using var p = System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo("ffmpeg", $"-hide_banner -v error -y {args} \"{At(name)}\"") { UseShellExecute = false })!;
        p.WaitForExit();
        Check.That(p.ExitCode == 0, "ffmpeg nie zrobił pliku " + name);
    }
    static string Halves(int w, int h, string more = "") => $"-f lavfi -i color=0x3380CC:s={w}x{h}:d=0.1 -vf \"format=rgb24,drawbox=x=iw/2:w=iw/2:color=0xCC7333:t=fill{more}\" -frames:v 1";
    static Rgb Seen(Karta k, Montage m, double t, double x, double y = 0.5) => ObrazTest.Frame(k, m, t)[(int)(x * 640), (int)(y * 360)];

    public static void Run()
    {
        try { Try(); }
        finally { Directory.Delete(dir, true); }
    }

    static void Try()
    {
        Rgb left = new(0.2, 0.502, 0.8), right = new(0.8, 0.451, 0.2);
        var photo = At("Góry 1.png");
        Make("Góry 1.png", Halves(1920, 1080));
        var before = File.ReadAllBytes(photo);
        var film = Still.Make(photo, home);
        var m = Nagranie.Probe(film);
        Check.That(m.Still && m.Name == "Góry 1" && !Still.Made(photo) && Still.Make(photo, home) == film && Directory.GetFiles(home).Length == 1, "nazwa " + film);
        Check.That(Still.Name("Góry 1.zdjecie-0a1b2c3d-2.mov") == "Góry 1" && !Still.Made("/x/zdjecie.mov") && !Still.Made("/x/a.zdjecie-xyz.mov") && !Still.Made("/x/.zdjecie-0a1b2c3d.mov"), "nazwy po spakowaniu");
        Check.That(Same(m.Duration, 600) && !m.HasAudio && m is { Width: 1920, Height: 1080, Transfer: Transfer.Sdr } && Still.Range(m) == (300, 304), $"film ze zdjęcia {m}");
        Check.That(Still.Size(8064, 6048) == (3424, 2568) && Still.Size(12000, 2000) == (4096, 682) && Still.Size(1001, 667) == (1000, 666), "wielkości");
        Check.That(Still.Photo("a.HEIC") && Still.Photo("a.jpg") && !Still.Photo("a.mov") && !Still.Photo("a.pdf"), "rodzaje plików");

        using var karta = new Karta();
        using (var f = new Nagranie(karta, film)) { f.Seek(302); using var x = f.Next(); Check.That(Same(x!.Time, 300), $"klatka {x!.Time}"); }
        Make("film.mp4", "-f lavfi -i color=0x1A991A:s=640x360:r=30:d=2 -c:v libx264 -pix_fmt yuv420p");
        var green = Nagranie.Probe(At("film.mp4"));
        var p = new Montage([]) { Library = [green] }.Insert(green, 0, 1, 0).Insert(m, 300, 304, 1).Insert(green, 1, 2, 2);
        var id = p.Clips[1].Id;
        var slot = new Slot(p.Shape, null);
        p = p.Change(id, c => c with { Join = new(Pass.Dissolve, 0.4), Frames = c.Frames.SetItem(slot.Key, new Framing { Zoom = 1 }), Ends = c.Ends.SetItem(slot.Key, new Framing { Zoom = 3 }) });
        foreach (var t in new[] { 1.3, 2.5, 4.7 }) Check.That(Check.Far(Seen(karta, p, t, 0.05), left) < 0.02, $"kolor zdjęcia w {t}: {Seen(karta, p, t, 0.05)}");
        // Through a file, played in order: the edge between the colours goes away from the middle a little with every moment.
        var made = At("gotowy.mp4");
        Eksport.Run(p, made, new(false, false));
        var back = new Montage([new(Nagranie.Probe(made), new())]);
        Check.That(Same(back.Length, 6, 0.05), $"długość {back.Length}");
        p = p.Change(id, c => c with { Frames = c.Frames.SetItem(slot.Key, new Framing { Zoom = 1, X = 0 }), Ends = c.Ends.SetItem(slot.Key, new Framing { Zoom = 2, X = 0 }) });
        Eksport.Run(p, made, new(false, false));
        back = new([new(Nagranie.Probe(made), new())]);
        List<double> places = [];
        for (var t = 1.5; t <= 4.5; t += 0.5)
        {
            var f = ObrazTest.Frame(karta, back, t);
            places.Add(Enumerable.Range(0, 640).TakeWhile(x => f[x, 180].R < 0.5).Count());
        }
        Check.That(places.Zip(places.Skip(1)).All(x => Math.Abs(x.Second - x.First) is > 4 and < 120) && Math.Abs(places[^1] - places[0]) > 60, "ruch w pliku: " + string.Join(" ", places));
        Check.That(Check.Far(Seen(karta, back, 5.7, 0.5), new(0.1, 0.6, 0.1)) < 0.03, "film po zdjęciu");
        Console.WriteLine("OK • zdjęcie jako ujęcie: barwy, przenikanie, płynny najazd w gotowym pliku");

        Check.That(Same(p.ShowStill(id, 10) is var longer ? longer.Clips[1].Length : 0, 10) && Same(longer.Length, 12) && Same(longer.ShowStill(id, 3).Clips[1].Length, 3), "długość");
        var early = p.ShowStill(id, 3).Trim(1, true, 295);
        Check.That(Same(early.Clips[1].Length, 8) && early.Clips[1].Start == 295, "początek w lewo");
        var cut = early.Do(Cut.Split, early.Start(1) + 2);
        Check.That(cut.Clips.Count == 4 && cut.Clips[2].Media.Still && Check.Far(Seen(karta, cut, 7, 0.02), left) < 0.02, "podział");
        var over = p.AddOverlay(m, 300, 301, 0.1, out var layer);
        Check.That(Same(over.ShowStill(over.LayerOf(layer)!.Clip.Id, 0.5).LayerOf(layer)!.Clip.Length, 0.5), "przebitka ze zdjęcia");

        // Turned by the camera: the left side comes to the top.
        Make("lezy.jpg", Halves(1600, 1200) + " -q:v 2");
        var jpg = File.ReadAllBytes(At("lezy.jpg"));
        byte[] exif = [0xFF, 0xE1, 0, 34, .. "Exif\0\0"u8, .. "MM\0*"u8, 0, 0, 0, 8, 0, 1, 1, 0x12, 0, 3, 0, 0, 0, 1, 0, 6, 0, 0, 0, 0, 0, 0];
        File.WriteAllBytes(At("pion.jpg"), [.. jpg[..2], .. exif, .. jpg[2..]]);
        var tall = Nagranie.Probe(Still.Make(At("pion.jpg"), home));
        Check.That(tall is { Width: 1200, Height: 1600 }, $"obrót aparatu {tall.Width}×{tall.Height}");
        var alone = new Montage([]) { Suit = true }.Import([tall]);
        Check.That(alone is { Shape: Shape.Tall, Four: false, Fps: 30 } && (alone with { Suit = true }).Import([green]).Shape == Shape.Wide, "ustawienia z filmów");
        var upright = new Montage([new(tall, new()) { Start = 300, End = 301 }]) { Shape = Shape.Wide };
        Check.That(Check.Far(Seen(karta, upright, 0.5, 0.5, 0.2), left) < 0.03 && Check.Far(Seen(karta, upright, 0.5, 0.5, 0.8), right) < 0.03, "góra zdjęcia");

        // Wide colours of a phone. The smallest photo, too small for some cards, is read as well.
        Make("p3.png", "-f lavfi -i color=0x998066:s=400x400:d=0.1 -vf \"format=rgb24,setparams=color_primaries=smpte432:color_trc=iec61966-2-1,iccgen\" -frames:v 1");
        var wide = Seen(karta, new([new(Nagranie.Probe(Still.Make(At("p3.png"), home)), new()) { Start = 300, End = 301 }]), 0.5, 0.5);
        Check.That(wide.R is > 0.605 and < 0.65 && Math.Abs(wide.B - 0.39) < 0.03, $"Display P3 {wide}");
        Make("drobne.png", Halves(64, 64));
        Check.That(Check.Far(Seen(karta, new([new(Nagranie.Probe(Still.Make(At("drobne.png"), home)), new()) { Start = 300, End = 301 }]), 0.5, 0.4), left) < 0.03, "najmniejsze zdjęcie");
        Make("duze.jpg", "-f lavfi -i testsrc2=s=4032x3024:d=0.1 -frames:v 1 -q:v 2");
        var began = System.Diagnostics.Stopwatch.StartNew();
        var big = Nagranie.Probe(Still.Make(At("duze.jpg"), home));
        Console.WriteLine($"OK • 12 megapikseli w {began.Elapsed.TotalSeconds:0.0} s, {new FileInfo(big.Path).Length / 1e6:0.0} MB");
        Check.That((big.Width, big.Height) == Still.Size(4032, 3024), "12 megapikseli");

        File.WriteAllText(At("nie.jpg"), "to nie zdjęcie");
        Make("male.png", Halves(20, 20));
        Make("inne.png", Halves(300, 300));
        Check.That(Fails(() => Still.Make(At("nie.jpg"), home)) && Fails(() => Still.Make(At("male.png"), home)) && Fails(() => Still.Make(At("inne.png"), home, 1000)), "złe zdjęcia");
        Check.That(Directory.GetFiles(home).All(Still.Made) && File.ReadAllBytes(photo).SequenceEqual(before), "bez resztek, oryginał bez zmian");
        Console.WriteLine("OK • długość, podział, przebitka, obrót, Display P3, złe pliki, oryginał bez zmian");
    }
}
