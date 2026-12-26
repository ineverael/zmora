using System.Diagnostics;
using Zmora.Rdzen;

namespace Zmora.Testy;

/// Smaller copies for the preview, a project packed with its films, and tidying up, as in ProxyTest.swift and SprzatanieTest.swift.
static class PorzadkiTest
{
    static readonly string dir = Directory.CreateTempSubdirectory("zmora-porzadki-").FullName;
    static string At(string name) => Path.Combine(dir, name);
    static string Films => At("pomocnicze");
    static string? Refused(Action act) { try { act(); return null; } catch (Failure e) { return e.Message; } }

    static Media Film(string name, string args)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(At(name))!);
        using (var p = Process.Start(new ProcessStartInfo("ffmpeg", $"-hide_banner -v error -y {args} \"{At(name)}\"") { UseShellExecute = false })!) { p.WaitForExit(); Check.That(p.ExitCode == 0, "ffmpeg: " + name); }
        return Nagranie.Probe(At(name));
    }

    public static void Run()
    {
        var was = Podklad.Folder;
        Podklad.Folder = Films;
        try { Copies(); Tidy(); Pack(); }
        finally { (Podklad.Folder, Podklad.Room, Proxy.On) = (was, null, false); Directory.Delete(dir, true); }
    }

    static double Apart(Rgb[,] a, Rgb[,] b)
    {
        double s = 0;
        for (var y = 0; y < a.GetLength(1); y++) for (var x = 0; x < a.GetLength(0); x++) s += Math.Abs(a[x, y].R - b[x, y].R) + Math.Abs(a[x, y].G - b[x, y].G) + Math.Abs(a[x, y].B - b[x, y].B);
        return s / a.Length / 3;
    }

    static void Copies()
    {
        const string sdr = "-colorspace bt709 -color_primaries bt709 -color_trc bt709 -color_range tv", scale = "scale=out_color_matrix=bt709:out_range=tv";
        var film = Film("duzy.mp4", $"-f lavfi -i testsrc2=s=1920x1080:r=30:d=3 -f lavfi -i sine=700:d=3 -vf {scale},format=yuv420p -c:v libx264 -crf 14 {sdr} -c:a aac");
        var other = Film("inny.mp4", $"-f lavfi -i testsrc2=s=1280x720:r=25:d=1 -vf {scale},format=yuv420p -c:v libx264 {sdr}");
        var m = new Montage([new Clip(film, new()) { Start = 1.6, End = 2.4 }, new Clip(film, new()) { Start = 0.1, End = 0.9 }, new Clip(other, new())]);
        using var karta = new Karta();
        Proxy.On = true;
        Rgb[,] See(Montage x, double t, bool preview) => ObrazTest.Frame(karta, x, t, 640, 360, preview);
        See(m, 0.5, true);
        Check.That(!Directory.Exists(Films), "proxy bez zgody");

        var clock = Stopwatch.StartNew();
        new Proxy(film, 540).Make(default);
        var made = Proxy.Best(film)!;
        var small = Nagranie.Probe(made);
        Check.That(small is { Width: 960, Height: 540, HasAudio: false } && Math.Abs(small.Duration - 3) < 0.1 && Proxy.Best(other) == null, $"rozmiar {small}");
        Console.WriteLine($"  proxy 3 s 1080p w {clock.Elapsed.TotalSeconds:0.00} s");
        List<string> Read(bool preview) => [.. Piece.Tracks(m, preview).SelectMany(t => t).Select(p => p.File.Path)];
        Check.That(Read(true).SequenceEqual([made, made, other.Path]) && Read(false).SequenceEqual([film.Path, film.Path, other.Path]), "eksport z oryginału");
        // The same frame at the same time, also across cuts.
        var worst = 0.0;
        for (var t = 0.01; t < 1.6; t += 1 / 15.0) worst = Math.Max(worst, Apart(See(m, t, true), See(m, t, false)));
        Check.That(worst is > 0 and < 0.02, $"klatki z proxy {worst:0.0000}");
        new Proxy(film, 720).Make(default);
        Check.That(Nagranie.Probe(Proxy.Best(film)!).Height == 720, "720p przed 540p");
        Proxy.On = false;
        Check.That(!Read(true).Contains(made), "wyłączone");
        Proxy.On = true;

        // HDR keeps its numbers, so it is shown the same way. So does a phone film lying on its side.
        var hlg = Film("hlg.mov", "-f lavfi -i testsrc2=s=1920x1080:r=30:d=1 -vf scale=out_color_matrix=bt2020:out_range=tv,format=yuv420p10le,setparams=color_primaries=bt2020:color_trc=arib-std-b67:colorspace=bt2020nc:range=tv -c:v libx265 -x265-params log-level=error -tag:v hvc1");
        Film("lezy.mp4", $"-f lavfi -i testsrc2=s=1920x1080:r=30:d=1 -vf {scale},format=yuv420p -c:v libx264 {sdr}");
        var tall = Film("pion.mp4", $"-display_rotation 90 -i \"{At("lezy.mp4")}\" -c copy");
        Check.That(hlg is { Transfer: Transfer.Hlg, Ten: true } && tall is { Width: 1080, Height: 1920 }, $"filmy {hlg} {tall}");
        foreach (var x in new[] { hlg, tall })
        {
            new Proxy(x, 540).Make(default);
            var p = Nagranie.Probe(Proxy.Best(x)!);
            var one = new Montage([new Clip(x, new())]);
            Check.That(p.Transfer == x.Transfer && p.Ten == x.Ten && Math.Min(p.Width, p.Height) == 540 && Apart(See(one, 0.5, true), See(one, 0.5, false)) is var d and > 0 and < 0.02, $"{x.Name}: {p}");
        }
        Console.WriteLine($"OK • proxy: tylko na żądanie, te same klatki po cięciach ({worst:0.0000}), eksport z oryginału, HDR i pion");

        // A pause holds, a break leaves nothing, a full disk refuses.
        using var stop = new CancellationTokenSource();
        var waits = 0;
        var work = Task.Run(() => new Proxy(other, 540).Make(stop.Token, null, () => { waits++; while (true) { stop.Token.ThrowIfCancellationRequested(); Thread.Sleep(20); } }));
        Thread.Sleep(1500);
        Check.That(!work.IsCompleted && waits == 1 && Proxy.Best(other) == null, "pauza");
        stop.Cancel();
        Check.That(((Func<bool>)(() => { try { work.Wait(); return false; } catch (AggregateException e) { return e.InnerException is OperationCanceledException; } }))() && !Directory.EnumerateFiles(Films, "niepelne*").Any() && Proxy.Best(other) == null, "anulowanie");
        Podklad.Room = 1000;
        Check.That(Refused(() => new Proxy(other, 540).Make(default))?.StartsWith("Za mało miejsca na proxy") == true, "brak miejsca");
        Podklad.Room = null;
        File.SetLastWriteTimeUtc(film.Path, DateTime.UtcNow.AddMinutes(-9));
        Check.That(Proxy.Best(film) == null, "stare proxy po zmianie filmu");
        Console.WriteLine("OK • proxy: pauza, anulowanie, brak miejsca, zmiana filmu");
        Proxy.On = false;
    }

    static void Tidy()
    {
        string app = At("app"), docs = At("dokumenty"), bin = At("kosz"), stills = Path.Combine(app, "Obrazy");
        Podklad.Folder = At("proxy2");
        foreach (var d in new[] { stills, docs, bin, Podklad.Folder, Path.Combine(app, "zyroskop") }) Directory.CreateDirectory(d);
        var store = new Storage(app);
        string Put(string folder, string name, int n = 1000) { var f = Path.Combine(folder, name); File.WriteAllBytes(f, new byte[n]); return f; }
        string a = Put(stills, "lot.jpg.zdjecie-0a1b2c3d.mov", 5000), b = Put(stills, "las.jpg.zdjecie-11112222.mov", 7000), shared = Put(stills, "wspolny.jpg.zdjecie-33334444.mov"), nobody = Put(stills, "stary.jpg.zdjecie-55556666.mov", 300), here = Put(stills, "teraz.jpg.zdjecie-77778888.mov");
        string users = Put(stills, "moj film.mov"), original = Put(docs, "oryginal.mov");
        static Media M(string p) => new(p, 1920, 1080, 10, 30, 0, Transfer.Sdr, false, "h264", 0);
        static Montage Of(string? name, params string[] paths) => new Montage([.. paths.Select(p => new Clip(M(p), new()) { End = 1 })]) with { Name = name, Library = [.. paths.Select(M)] };
        Montage one = Of("Jeden", a, shared, original), two = Of("Dwa", b, shared), now = Of("Teraz", here);
        string fileOne = Path.Combine(docs, "Jeden.lumora"), fileTwo = Path.Combine(docs, "Dwa.lumora");
        Projekt.Save(one, fileOne);
        Projekt.Save(two, fileTwo);
        store.Remember(fileTwo, two);
        var copies = new Backups(Path.Combine(app, "Kopie"));
        var start = DateTime.Now.AddSeconds(-5000);
        foreach (var (p, k) in new[] { one, two, Of(null, a) }.Select((p, k) => (p, k))) copies.Store(p, null, true, start.AddSeconds(k * 200));
        string x24 = new('a', 24), pa = Put(Podklad.Folder, Proxy.Start(a) + "-540.mov"), old = Put(Podklad.Folder, $"proxy-{x24}-540.mov"), young = Put(Podklad.Folder, $"niepelne-{Guid.NewGuid():N}.mov"), broken = Put(Podklad.Folder, $"niepelne-{Guid.NewGuid():N}.mov");
        File.SetLastWriteTime(broken, DateTime.Now.AddDays(-2));
        var s = store.Look(now, null, [fileOne]);
        HashSet<string> Offered(IEnumerable<string> chosen, bool media = true, bool loose = false) => [.. s.Pieces([.. chosen], media, loose).Select(p => p.Path)];
        string idOne = s.Items.First(i => i.Name == "Jeden").Id, idTwo = s.Items.First(i => i.Name == "Dwa").Id, unnamed = s.Items.First(i => i.Kind == Storage.Kind.Copies).Id;
        string[] every = [.. s.Items.Select(i => i.Id)];
        Check.That(s.Items.Count == 4 && s.Items[0].Kind == Storage.Kind.Open && s.Items.First(i => i.Id == idOne).Copies.Count == 1 && s.Unreadable.Count == 0, "lista " + string.Join(", ", s.Items.Select(i => (i.Name, i.Kind))));
        // A film of another project, of the open montage and the user's own are never offered.
        Check.That(Offered([idOne]).Except(copies.List().Select(c => c.Path)).SequenceEqual([fileOne]), "tylko własne " + string.Join(", ", Offered([idOne])));
        Check.That(Offered([idOne, unnamed]) is var both && both.Contains(a) && both.Contains(pa) && !both.Contains(shared), "plik kopii bez nazwy");
        Check.That(Offered([idOne, idTwo, unnamed]).Contains(shared), "wspólny po usunięciu obu");
        Check.That(!Offered(every, true, true).Overlaps([users, original, here, young]), "cudze pliki");
        Check.That(Offered([], false, true).SetEquals([nobody, old, broken]), "niczyje " + string.Join(", ", Offered([], false, true)));
        Check.That(Offered([idOne], false).All(f => f.EndsWith(".lumora")), "bez mediów");
        Console.WriteLine("OK • porządki: własne pliki projektu, wspólne i cudze chronione, pliki niczyje");

        // A downloaded sound keeps its description as long as a project uses it.
        var sounds = Directory.CreateDirectory(Path.Combine(app, "Dzwieki")).FullName;
        string wind = Put(sounds, "wiatr-1.mp3"), told = Put(sounds, "wiatr-1.json"), rain = Put(sounds, "deszcz.mp3"), rains = Put(sounds, "deszcz.json");
        s = store.Look(now with { Layers = [new Layer(true, new(M(wind), new()) { End = 1 })] }, null, [fileOne]);
        Check.That(Offered(every, true, true) is var heard && heard.IsSupersetOf([rain, rains]) && !heard.Overlaps([wind, told]), "pobrane dźwięki");
        foreach (var f in new[] { wind, told, rain, rains }) File.Delete(f);

        // Made frames, steadied clips and measurements belong to the projects of their film.
        string[] mine = [Put(Podklad.Folder, Dense.Marks(a).First() + "-0-1000.mov"), Put(Podklad.Folder, Quiet.Start(a) + $"-{x24}.mov"), Put(Path.Combine(app, "zyroskop"), Zyroskop.Mark(a) + "-obraz.json")];
        string[] theirs = [Put(Podklad.Folder, Dense.Marks(here).Last() + "-500-1000.mov"), Put(Podklad.Folder, Quiet.Start(here) + $"-{x24}.mov"), Put(Path.Combine(app, "zyroskop"), Zyroskop.Mark(here) + ".json")];
        s = store.Look(now, null, [fileOne]);
        Check.That(Offered(every, true, true) is var freed && freed.IsSupersetOf(mine) && !freed.Overlaps(theirs) && !Offered([], true, true).Overlaps(mine), "dorobione klatki i podgląd");
        foreach (var f in mine.Concat(theirs)) File.Delete(f);
        // A project the program only remembers. Its disk is gone, and its files stay protected.
        var free = Enumerable.Range('A', 26).Select(c => $@"{(char)c}:\").First(r => !Directory.Exists(r));
        File.WriteAllText(Path.Combine(app, "Projekty.json"), System.Text.Json.JsonSerializer.Serialize(store.Recall().Append(new(free + "Daleki.lumora", "Daleki", [nobody]))));
        s = store.Look(now, null, []);
        Check.That(s.Items.Any(i => i is { Kind: Storage.Kind.Away, Name: "Daleki" }) && !Offered([], true, true).Contains(nobody) && s.Items.Any(i => i.Id == idTwo), "odłączony dysk");
        // Changed between the list and the click: the file is left alone.
        var list = s.Pieces([idTwo], true, false);
        Check.That(list.Any(p => p.Path == b), "zdjęcie projektu Dwa");
        var r = store.Remove(list, [idTwo], true, false, Of("Teraz", here, b), null, [], f => File.Move(f, Path.Combine(bin, Path.GetFileName(f))));
        Check.That(r.Failed.Count == 1 && File.Exists(b) && !File.Exists(fileTwo) && File.Exists(Path.Combine(bin, "Dwa.lumora")), $"ponowne sprawdzenie {r} {string.Join(", ", r.Failed)}");
        Check.That(store.Recall() is [{ Name: "Daleki" }] && new[] { shared, users, original, a }.All(File.Exists), "po usunięciu");
        // A damaged project stops everything but projects.
        var bad = Put(docs, "Zepsuty.lumora");
        s = store.Look(now, null, [bad]);
        Check.That(s.Unreadable.SequenceEqual(["Zepsuty.lumora"]) && Offered([unnamed], true, true).All(f => f.EndsWith(".lumora")), "uszkodzony projekt");
        File.Delete(bad);
        // Films that lie only on a Mac do not stop tidying, films missing here do.
        File.WriteAllText(bad, File.ReadAllText(fileOne).Replace(Projekt.Stored(original), "/Users/ja/daleko.mov").Replace(Projekt.Stored(a), "/Users/ja/a.mov"));
        s = store.Look(now, null, [bad]);
        Check.That(Offered([], false, true).Contains(old), "film tylko na Macu");
        File.Move(original, original + "x");
        s = store.Look(now, null, [fileOne]);
        Check.That(!Offered([], false, true).Contains(old), "brakujący film");
        Check.That(new Storage(At("puste")).Look(Montage.Empty, null, []).Items.Count == 1, "puste miejsce");

        var gone = Put(docs, $"zmora-test-{Guid.NewGuid():N}.mov", 10);
        Storage.Bin(gone);
        Check.That(!File.Exists(gone) && Refused(() => Storage.Bin(gone)) != null, "Kosz Windows");
        Console.WriteLine("OK • porządki: odłączony dysk, zmiana przed usunięciem, uszkodzony projekt, Kosz");
    }

    static void Pack()
    {
        // Two films of one name from two cards, music and a LUT.
        Media f1 = Film(@"x\DJI_0001.mp4", "-f lavfi -i color=red:s=320x180:r=30:d=1 -f lavfi -i sine=440:d=1 -c:v libx264 -pix_fmt yuv420p -c:a aac"), f2 = Film(@"y\DJI_0001.mp4", "-f lavfi -i color=blue:s=320x180:r=30:d=1 -c:v libx264 -pix_fmt yuv420p"), song = Film(@"x\muzyka.mp3", "-f lavfi -i sine=300:d=2");
        var table = At(@"x\ciepły.cube");
        File.WriteAllText(table, "LUT_3D_SIZE 2\n" + string.Join("\n", from b in new[] { 0, 1 } from g in new[] { 0, 1 } from r in new[] { 0, 1 } select $"{r} {g} {b}"));
        var m = new Montage([new Clip(f1, new()), new Clip(f2, new Grade { Lut = Lut.Load(table), LutPath = Projekt.Stored(table) })]) with { Name = "Lot", Library = [f1, f2], Music = [song] };
        var target = At("Lot na drugi komputer");
        Podklad.Room = 1000;
        Check.That(Refused(() => Projekt.Pack(m, null, target))?.StartsWith("Za mało miejsca") == true && !Directory.Exists(target), "brak miejsca");
        Podklad.Room = null;
        List<int> steps = [];
        Projekt.Pack(m, null, target, (n, _) => steps.Add(n));
        var media = Directory.EnumerateFiles(Path.Combine(target, "Media")).Select(f => Path.GetFileName(f)!).Order().ToList();
        Check.That(media.SequenceEqual(["ciepły.cube", "DJI_0001.mp4", "DJI_0001-2.mp4", "muzyka.mp3"]) || media.Order(StringComparer.Ordinal).SequenceEqual(new[] { "ciepły.cube", "DJI_0001.mp4", "DJI_0001-2.mp4", "muzyka.mp3" }.Order(StringComparer.Ordinal)), "zawartość " + string.Join(", ", media));
        Check.That(steps.SequenceEqual([1, 2, 3, 4]) && Projekt.PackSize(m, null) == Directory.EnumerateFiles(Path.Combine(target, "Media")).Sum(f => new FileInfo(f).Length), "postęp i rozmiar");
        Check.That(Refused(() => Projekt.Pack(m, null, target)) != null, "istniejący folder");
        // Another computer: another folder, no originals.
        Directory.CreateDirectory(At("inny"));
        var moved = At(@"inny\Komputer");
        Directory.Move(target, moved);
        Directory.Delete(At("x"), true);
        Directory.Delete(At("y"), true);
        var file = Path.Combine(moved, "Lot na drugi komputer.lumora");
        var (back, unseen) = Projekt.Build(Projekt.Read(file), file);
        Check.That(unseen.Length == 0 && back.Clips.Select(c => c.Media).Concat(back.Library).Concat(back.Music).All(x => !x.Missing && x.Path.StartsWith(moved)) && back.Clips[1].Grade.Lut != null && back.Clips.Select(c => c.Id).SequenceEqual(m.Clips.Select(c => c.Id)), "ścieżki " + string.Join(", ", unseen));
        using var karta = new Karta();
        Check.That(ObrazTest.Frame(karta, back, 0.5)[100, 100] is { R: > 0.6 } && ObrazTest.Frame(karta, back, 1.5)[100, 100] is { B: > 0.6 }, "obraz po przeniesieniu");
        Check.That(!Directory.EnumerateFileSystemEntries(dir, "niepelne*").Any(), "resztki");
        File.Delete(back.Clips[0].Media.Path);
        Check.That(Refused(() => Projekt.Pack(back, file, At("bez filmu")))?.Contains("Brakuje pliku DJI_0001") == true, "brak filmu");
        Console.WriteLine("OK • projekt z filmami, muzyką i LUT działa w innym miejscu bez oryginałów");
    }
}
