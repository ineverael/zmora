using System.Diagnostics;
using System.Text.Json.Nodes;
using Zmora.Rdzen;

namespace Zmora.Testy;

/// Things taken out of films drawn from a formula, so the background behind them is known exactly. As in UsuwanieTest.swift.
static class UsuwanieTest
{
    static readonly string dir = Directory.CreateTempSubdirectory("zmora-usuwanie-").FullName;
    static string At(string name) => Path.Combine(dir, name);
    const int W = 640, H = 360, Fps = 25;

    /// back and thing: seconds, x, y.
    static Media Film(string name, Func<double, double, double, double> back, Func<double, double, double, bool> thing, int frames = 50)
    {
        OsobaTest.Film(At(name), W, H, Fps, frames, (x, y, n) => { double t = (double)n / Fps, g = thing(t, x, y) ? ((int)x / 6 + (int)y / 6) % 2 == 0 ? 0.95 : 0.05 : back(t, x, y); return (g, g, g); });
        return Nagranie.Probe(At(name));
    }
    static Media Again(string from, string name, string before, string how)
    {
        using var p = Process.Start(new ProcessStartInfo("ffmpeg", $"-hide_banner -v error -y {before} -i \"{At(from)}\" {how} \"{At(name)}\"") { UseShellExecute = false })!;
        p.WaitForExit();
        return Nagranie.Probe(At(name));
    }
    static double Wood(double x, double y) => PlynnieTest.Wood(x + 900, y + 900);

    /// Brightness of every frame, 0...1.
    static List<(double T, float[] Y)> Frames(string path)
    {
        using var karta = new Karta();
        using var film = new Nagranie(karta, Nagranie.Probe(path));
        List<(double, float[])> all = [];
        Ferry? ferry = null;
        film.Seek(0);
        while (film.Next() is { } picture)
        {
            using var p = picture;
            var d = p.Texture.Description;
            ferry ??= new(karta, (int)d.Width, (int)d.Height);
            var s = ferry.Down(p).Small(1);
            all.Add((p.Source, [.. s.Y[0].Select(v => (v * 256 - 16) / 219)]));
        }
        ferry?.Dispose();
        return all;
    }
    /// Errors: in the place of the object, in the worst frame, and well beside it.
    static (double Inside, double Worst, double Beside) Miss(List<(double T, float[] Y)> all, Func<double, double, double, double> back, Func<double, (double X, double Y)> middle, double r)
    {
        double a = 0, n = 0, b = 0, m = 0, worst = 0;
        foreach (var f in all)
        {
            var (cx, cy) = middle(f.T);
            double one = 0, q = 0;
            for (var y = 0; y < H; y++)
                for (var x = 0; x < W; x++)
                {
                    double far = Math.Sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy)), d = f.Y[y * W + x] - back(f.T, x, y);
                    if (far < r) (one, q) = (one + d * d, q + 1); else if (far > r * 2) (b, m) = (b + d * d, m + 1);
                }
            if (q > 0) worst = Math.Max(worst, Math.Sqrt(one / q));
            (a, n) = (a + one, n + q);
        }
        return (Math.Sqrt(a / Math.Max(1, n)), worst, Math.Sqrt(b / Math.Max(1, m)));
    }
    static Trail Way(int frames, double w, double h, Func<double, (double X, double Y)> at)
    {
        var t = Enumerable.Range(0, frames).Select(i => (double)i / Fps).ToList();
        return new(0, w, h, [.. t], [.. t.Select(x => at(x).X)], [.. t.Select(x => at(x).Y)], [.. t.Select(_ => 1.0)], null);
    }
    static string Make(Media m, Many<Erase> e, double from = 0.2, double to = 1.8)
    {
        var need = new Erased(m, from, to, e);
        need.Make(default);
        return need.Find() ?? throw new Exception("brak pliku");
    }
    static string Shown(Montage m) => Podklad.Read(m, new(m.Clips[0], 0, m.Clips[0].Length, 0), true).File.Path;
    static string? Refuses(Action f) { try { f(); return null; } catch (Failure e) { return e.Message; } }

    /// Fills with something easy to recognise.
    sealed class Brush : IPainter
    {
        public int Calls;
        public int Side => 128;
        public float[] Paint(float[] p, float[] hole) { Calls++; return [.. p.Select((v, i) => hole[i % (128 * 128)] > 0.5 ? 0.62f : v)]; }
    }

    public static void Run()
    {
        var was = Podklad.Folder;
        Podklad.Folder = At("pomocnicze");
        try { Past(); Hard(); Drawn(); Project(); Told().GetAwaiter().GetResult(); Model(); }
        finally { (Podklad.Folder, Erased.Painter, Erased.Hidden) = (was, () => null, false); Directory.Delete(dir, true); }
    }

    static void Past()
    {
        // The camera passes a wall, the object goes its own way.
        static double Back(double t, double x, double y) => Wood(x + 90 * t, y + 14 * t);
        static (double X, double Y) Middle(double t) => (200 + 60 * t, 170 + 10 * Math.Sin(t * 3));
        var m = Film("sciana.mp4", Back, (t, x, y) => { var c = Middle(t); return Math.Sqrt((x - c.X) * (x - c.X) + (y - c.Y) * (y - c.Y)) < 24; });
        var e = new Erase(200 / 640.0, 170 / 360.0, 0.08, 50 / 360.0) { Trail = Way(50, 0.08, 0.14, t => { var c = Middle(t); return (c.X / W, c.Y / H); }) };
        var before = Miss(Frames(m.Path), Back, Middle, 22);
        var q = Miss(Frames(Make(m, [e])), Back, Middle, 22);
        Check.That(before.Inside > 0.2 && q.Inside < 0.014 && q.Worst < 0.02 && q.Beside < before.Beside + 0.004, $"tło z innych chwil {q}, przed {before}");
        // The same film with ten bits, then lying on its side both ways.
        var deep = Again("sciana.mp4", "gleboki.mp4", "", "-c:v libx265 -x265-params log-level=error -crf 8 -pix_fmt yuv420p10le -tag:v hvc1");
        var made = Make(deep, [e]);
        q = Miss(Frames(made), Back, Middle, 22);
        Check.That(deep.Ten && Nagranie.Probe(made).Ten && q.Inside < 0.016, $"10 bitów {q}");
        foreach (var turn in new[] { 90, 270 })
        {
            var side = Again("sciana.mp4", $"bok{turn}.mp4", $"-display_rotation {turn}", "-c copy");
            (double X, double Y) Up(double t) { var c = Middle(t); return Follow.Upright(side.Turn, c.X / W, c.Y / H); }
            var u = Up(0);
            var f = Make(side, [new Erase(u.X, u.Y, 50 / 360.0, 0.08) { Trail = Way(50, 0.14, 0.08, Up) }]);
            q = Miss(Frames(f), Back, Middle, 22);
            Check.That(side.Turn is 90 or 270 && q.Inside < 0.014, $"film na boku {side.Turn} {q}");
        }
        Console.WriteLine($"OK • usuwanie: tło z innych chwil (błąd {q.Inside:0.0000}, bez zmian obok {q.Beside:0.0000}), 10 bitów, film na boku");
    }

    static void Hard()
    {
        // A patch on a smooth sky whose light changes.
        static double Sky(double t, double x, double y) => 0.35 + 0.0006 * x + 0.0009 * y + 0.1 * Math.Sin(t * 1.5);
        static (double X, double Y) Middle(double t) => (330 + 20 * t, 150);
        var m = Film("niebo.mp4", Sky, (t, x, y) => { var c = Middle(t); return Math.Sqrt((x - c.X) * (x - c.X) + (y - c.Y) * (y - c.Y)) < 20; });
        var e = new Erase(330 / 640.0, 150 / 360.0, 0.07, 0.12) { Way = Filling.Patch, Trail = Way(50, 0.07, 0.12, t => { var c = Middle(t); return (c.X / W, c.Y / H); }) };
        var q = Miss(Frames(Make(m, [e])), Sky, Middle, 18);
        Check.That(q.Inside < 0.01 && q.Worst < 0.012, $"łatka {q}");
        // The same place is covered all the time: nothing to take the background from.
        var still = Film("stoi.mp4", (_, x, y) => Wood(x, y), (_, x, y) => Math.Sqrt((x - 300) * (x - 300) + (y - 180) * (y - 180)) < 26);
        var t = Erased.Try(still, 0.2, 1.8, [new Erase(300 / 640.0, 0.5, 0.09, 0.16)], 0, 1, true);
        Check.That(!t.Verdict.Good && t.Verdict.Way == Filling.Past && t.Verdict.Cover < 0.02 && t.Verdict.Text.Contains("nigdy nie było widać") && File.Exists(t.File) && t.To - t.From > 1.9, $"nigdy nie było widać {t.Verdict}");
        // The tracker lost the object: from there on the picture stays as it was.
        var lost = e with { Trail = e.Trail! with { Lost = 1.2 } };
        t = Erased.Try(m, 0.2, 1.8, [lost], 0, 1, false);
        Check.That(t.Lost is > 1.24 and < 1.28 && t.Erase.FromX != 0, $"zgubiony od {t.Lost}");
        var all = Frames(t.File);
        Check.That(Miss([.. all.Where(f => f.T + t.From < 1.1)], (s, x, y) => Sky(s + t.From, x, y), s => Middle(s + t.From), 16).Inside < 0.03 && Miss([.. all.Where(f => f.T + t.From > 1.4)], (s, x, y) => Sky(s + t.From, x, y), s => Middle(s + t.From), 16).Inside > 0.3, "po zgubieniu bez zmian");
        Console.WriteLine($"OK • usuwanie: łatka (błąd {q.Inside:0.0000}), tło nigdy nie widziane, zgubiony obiekt");
    }

    static void Drawn()
    {
        static double Back(double t, double x, double y) => Wood(x + 20 * t, y);
        var m = Film("rysuj.mp4", Back, (_, x, y) => Math.Abs(x - 300) < 40 && Math.Abs(y - 180) < 30);
        var e = new Erase(300 / 640.0, 0.5, 82 / 640.0, 62 / 360.0) { Round = false, Way = Filling.Drawn };
        Check.That(Refuses(() => Make(m, [e]))?.Contains("modelu AI") == true, "brak modelu");
        var brush = new Brush();
        Erased.Painter = () => brush;
        var all = Frames(Make(m, [e], 0, 2));
        var flat = Enumerable.Range(290, 15).Select(x => all[25].Y[180 * W + x]).ToList();
        Check.That(brush.Calls is 1 or 2 && flat.Max() - flat.Min() < 0.04 && Math.Abs(flat[7] - 0.62) < 0.04, $"dorysowane, wywołań {brush.Calls}, {flat.Min()}–{flat.Max()}");
        // Real background where it was seen: what the right edge hides at the end lay beside it at the beginning.
        double s = 0, n = 0;
        for (var y = 160; y < 200; y++) for (var x = 324; x < 336; x++) { s += Math.Pow(all[^2].Y[y * W + x] - Back(all[^2].T, x, y), 2); n++; }
        Check.That(Math.Sqrt(s / n) < 0.04, $"prawdziwe tam, gdzie było widać {Math.Sqrt(s / n)}");
        Erased.Painter = () => null;
        Console.WriteLine($"OK • usuwanie: dorysowanie, wywołań modelu {brush.Calls}");
    }

    static void Project()
    {
        var m = Nagranie.Probe(At("sciana.mp4"));
        var e = new Erase(0.4, 0.5, 0.08, 0.14) { Trail = Way(50, 0.08, 0.14, t => (0.4 + 0.1 * t, 0.5)), Angle = 12.5 };
        var clip = new Clip(m, new()) { Start = 0.3, End = 1.7 };
        var p = new Montage([clip]).Change(clip.Id, c => c with { Erased = [e] });
        // Written and read, with the names the Mac uses.
        var file = At("a.lumora");
        Projekt.Save(p, file);
        var text = File.ReadAllText(file);
        Check.That(text.Contains("\"erased\"") && text.Contains("\"way\": \"past\"") | text.Contains("\"way\":\"past\"") && text.Contains("\"fromX\""), "zapis");
        var back = Projekt.Build(Projekt.Read(file), file);
        Check.That(back.Montage.Clips[0].Erased == p.Clips[0].Erased && back.Unseen.Length == 0, "odczyt");
        // The preview shows the recording until the file is there. Slow motion waits for it.
        var slow = p.Change(clip.Id, c => c with { Smooth = true, Speed = 0.4, SpeedEnd = 0.4 });
        Check.That(Podklad.Missing(slow) is [Erased] && Erased.Clean(slow, slow.Clips[0]) == null, "najpierw usuwanie");
        Podklad.Missing(slow)[0].Make(default);
        Check.That(Podklad.Missing(slow) is [Dense d] && d.Media.Path.Contains("usuniete-"), "potem płynne zwolnienie");
        Podklad.Missing(slow)[0].Make(default);
        Check.That(Podklad.Missing(slow).Count == 0 && Podklad.Missing(p).Count == 0, "wszystko gotowe");
        Check.That(Shown(p).Contains("usuniete-"), "podgląd bez obiektu");
        Erased.Hidden = true;
        Check.That(Shown(p) == m.Path, "podgląd przed usunięciem");
        Erased.Hidden = false;
        // A changed film needs new files, a shorter clip does not.
        Check.That(Podklad.Missing(p.Change(clip.Id, c => c with { Start = 0.6 })).Count == 0, "krótsze ujęcie");
        // Pointed at again after it was lost.
        var lost = e with { Trail = e.Trail! with { Lost = 0.8 } };
        var again = Way(50, 0.08, 0.14, t => (0.4 + 0.1 * t, 0.5)) with { From = 1, Times = [.. Enumerable.Range(21, 29).Select(i => i / 25.0)], Xs = [.. Enumerable.Range(21, 29).Select(i => 0.4 + i * 0.004)], Ys = [.. Enumerable.Repeat(0.5, 29)], Sizes = [.. Enumerable.Repeat(1.0, 29)] };
        var whole = lost.Rejoin(again, new(0.46, 0.43, 0.08, 0.14));
        Check.That(whole.Trail!.Lost == null && Math.Abs(whole.Trail.At(1.6).X - 0.56) < 0.005 && whole.LostAt(clip) == null && lost.LostAt(clip) != null, "wskazany ponownie");
        Check.That(Refuses(() => lost.Rejoin(again with { Times = [.. again.Times.Select(t => t + 0.5)] }, new(0.46, 0.43, 0.08, 0.14))) != null, "za daleko");
        Console.WriteLine("OK • usuwanie: projekt, kolejność plików, podgląd, ponowne wskazanie");
    }

    static async Task Told()
    {
        // Here the object is followed as well, so its own pattern has to go with it.
        OsobaTest.Film(At("idzie.mp4"), W, H, Fps, 50, (x, y, n) =>
        {
            double t = (double)n / Fps, cx = 200 + 60 * t, cy = 170 + 10 * Math.Sin(t * 3), u = x - cx, v = y - cy;
            return Math.Sqrt(u * u + v * v) < 24 ? (0.9, 0.3 + 0.3 * PlynnieTest.Wood(u + 5000, v + 5000), 0.1) : (Wood(x + 90 * t, y + 14 * t), Wood(x + 90 * t, y + 14 * t), Wood(x + 90 * t, y + 14 * t));
        });
        var m = Nagranie.Probe(At("idzie.mp4"));
        var h = new AsystentTest.Host { Montage = new([new Clip(m, new()) { Start = 0.2, End = 1.8 }]) };
        using var a = new Assistant(h);
        async Task<(bool Good, string Text, int Parts)> Ask(string name, string fields)
        {
            var r = await a.Call(name, (JsonObject)JsonNode.Parse($"{{\"wersja\":\"{h.Reach().Revision}\",{fields}}}")!);
            return (r["isError"] == null, (string)r["content"]![0]!["text"]!, r["content"]!.AsArray().Count);
        }
        Task<(bool Good, string Text, int Parts)> Plan(string change) => Ask("zaproponuj_zmiany", "\"tytul\":\"Próba\",\"uzasadnienie\":\"Test\",\"zmiany\":[" + change + "]");
        // The film begins at 0.2 s of the recording.
        const string where = "\"element\":\"1\",\"czas\":0.5,\"x\":0.378,\"y\":0.494,\"szerokosc\":0.08,\"wysokosc\":0.14,\"ksztalt\":\"owal\"";
        var found = await Ask("sprawdz_usuniecie", where);
        var o = JsonNode.Parse(found.Text)!;
        Check.That(found.Good && (string)o["proba"]! == "W1" && (string)o["sposob"]! == "tlo" && (bool)o["dobry_wynik"]!, "próba dla asystenta: " + found.Text);
        Check.That(!(await Ask("sprawdz_usuniecie", where + ",\"sposob\":\"dorysuj\"")).Good && !(await Ask("sprawdz_usuniecie", where + ",\"slad\":\"T9\"")).Good, "odmowy próby");
        if (!h.FramesAllowed) Check.That(!(await Ask("sprawdz_usuniecie", where + ",\"klatki\":true")).Good, "klatki bez zgody");
        var done = await Plan("{\"typ\":\"usun_obiekt\",\"element\":\"1\",\"proba\":\"W1\"}");
        Check.That(done.Good && h.Last!.Result.Clips[0].Erased.Count == 1 && h.Last.Lines.Single().Contains("tło z innych chwil. Efekt po przeliczeniu"), "usunięcie przez asystenta: " + done.Text);
        Check.That(!(await Plan("{\"typ\":\"usun_obiekt\",\"element\":\"1\",\"proba\":\"W7\"}")).Good, "przyjęto nieznaną próbę");
        h.Montage = h.Last!.Result;
        var read = JsonNode.Parse((string)(await a.Call("odczytaj_montaz", []))["content"]![0]!["text"]!)!["elementy"]![0]!["usuniete_obiekty"]![0]!;
        Check.That((int)read["numer"]! == 1 && (string)read["stan"]! == "jeszcze nie policzone", "odczyt usuniętych");
        done = await Plan("{\"typ\":\"cofnij_usuniecie\",\"element\":\"1\",\"numer\":1}");
        Check.That(done.Good && h.Last!.Result.Clips[0].Erased.Count == 0, "przywrócenie: " + done.Text);
        Check.That(!(await Plan("{\"typ\":\"cofnij_usuniecie\",\"element\":\"1\",\"numer\":2}")).Good, "przyjęto zły numer");
        Console.WriteLine("OK • asystent: próba usunięcia, usunięcie, przywrócenie, odmowy");
    }

    /// Answers with the same bytes to every question.
    sealed class Server(byte[] data) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage r, CancellationToken stop) => Task.FromResult(new HttpResponseMessage { Content = new ByteArrayContent(data) });
    }
    static void Model()
    {
        byte[] good = [.. Enumerable.Range(0, 300_000).Select(i => (byte)(i * 7))];
        var sum = Convert.ToHexStringLower(System.Security.Cryptography.SHA256.HashData(good));
        var m = new PaintModel(At("model")) { Bytes = good.Length, Sha256 = sum };
        var bad = good.ToArray();
        bad[1000]++;
        foreach (var data in new[] { bad, good[..^1], [.. good, 1] })
            Check.That(Refuses(() => m.Get(_ => { }, default, new Server(data)).GetAwaiter().GetResult())?.Contains("sumę kontrolną") == true && !m.Ready && Directory.GetFiles(At("model")).Length == 0, "zły plik odrzucony");
        var last = 0.0;
        m.Get(v => last = v, default, new Server(good)).GetAwaiter().GetResult();
        Check.That(m.Ready && last == 1 && Directory.GetFiles(At("model")).Length == 1, "pobrany model");
        m.Remove(File.Delete);
        Check.That(!m.Ready && m.Painter() == null, "usunięty model");
        Console.WriteLine("OK • usuwanie: model sprawdzany co do bajtu");

        // The real one only where somebody has it: 208 MB do not belong to the tests.
        if (Environment.GetEnvironmentVariable("ZMORA_LAMA") is not { Length: > 0 } path) return;
        const int n = 512;
        float[] picture = new float[3 * n * n], hole = new float[n * n];
        double Back(int x, int y) => 0.3 + 0.0008 * x + 0.15 * Math.Sin(y / 9.0);
        for (var y = 0; y < n; y++) for (var x = 0; x < n; x++)
        {
            var i = y * n + x;
            hole[i] = Math.Abs(x - 256) < 50 && Math.Abs(y - 256) < 50 ? 1 : 0;
            for (var c = 0; c < 3; c++) picture[c * n * n + i] = hole[i] > 0 ? 1 : (float)(Back(x, y) - 0.05 * c);
        }
        using var lama = new LamaPainter(path);
        lama.Paint(picture, hole);
        var clock = Stopwatch.StartNew();
        var o = lama.Paint(picture, hole);
        double e = 0, k = 0;
        for (var y = 0; y < n; y++) for (var x = 0; x < n; x++) if (hole[y * n + x] > 0) for (var c = 0; c < 3; c++) { e += Math.Pow(o[c * n * n + y * n + x] - (Back(x, y) - 0.05 * c), 2); k++; }
        Console.WriteLine($"   LaMa: {clock.ElapsedMilliseconds} ms, błąd {Math.Sqrt(e / k):0.000}, od {o.Min():0.000} do {o.Max():0.000}");
        Check.That(Math.Sqrt(e / k) < 0.08, "prawdziwy model dorysowuje pasy");
    }
}
