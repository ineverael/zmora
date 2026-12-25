using Zmora.Rdzen;

namespace Zmora.Testy;

/// A striped disc crosses a forest and grows a little. As SledzenieTest.swift.
static class SledzenieTest
{
    const int W = 640, H = 360, Fps = 30, N = 90;
    static (double X, double Y, double R) Way(double t) => (0.2 + 0.2 * t, 0.45 + 0.12 * Math.Sin(t * 2), 0.09 + 0.01 * t);
    static double Wood(double x, double y) => 0.5 + 0.2 * Math.Sin(x / 7 + 3 * Math.Sin(y / 31)) + 0.15 * Math.Sin(y / 5 + 2 * Math.Sin(x / 23)) + 0.1 * Math.Sin((x + y) / 3);

    public static void Run()
    {
        var path = Path.Combine(Path.GetTempPath(), $"zmora-slad-{Guid.NewGuid()}.mp4");
        try
        {
            OsobaTest.Film(path, W, H, Fps, N, (x, y, n) =>
            {
                var w = Way((double)n / Fps);
                double dx = x - w.X * W, dy = y - w.Y * H, r = w.R * W;
                if (dx * dx + dy * dy < r * r) return Math.Sin(dx / r * 12) * Math.Cos(dy / r * 7) > 0 ? (0.95, 0.75, 0.1) : (0.75, 0.1, 0.1);
                var g = Wood(x, y);
                return (g * 0.4, g * 0.7, g * 0.4);
            });
            var m = Nagranie.Probe(path);
            var at = Way(1.5);
            Box box = new(at.X - at.R, at.Y - at.R * W / H, 2 * at.R, 2 * at.R * W / H);
            var told = 0.0;
            var t = Tracker.Follow(m, 0, 3, 1.5, box, v => told = Math.Max(told, v));
            Check.That(t.Valid && t.Times.Count > 80 && t.Times[0] < 0.05 && t.Times[^1] > 2.9 && t.Lost == null && told > 0.9, $"ślad: {t.Times.Count} punktów, {t.Times[0]}–{t.Times[^1]}, zgubiony {t.Lost}, postęp {told}");
            double worst = 0, size = 0;
            for (var k = 1; k < 29; k++)
            {
                var (p, q) = (t.At(k / 10.0), Way(k / 10.0));
                (worst, size) = (Math.Max(worst, Math.Max(Math.Abs(p.X - q.X), Math.Abs(p.Y - q.Y))), Math.Max(size, Math.Abs(p.Size / (q.R / at.R) - 1)));
            }
            Check.That(worst < 0.02 && size < 0.1, $"błąd śladu {worst:0.0000}, wielkości {size:0.000}");
            Console.WriteLine($"OK • śledzenie w przód i w tył, największy błąd {worst * 100:0.0}% szerokości");
            Tied(m, t, box);
            Told(m, box).GetAwaiter().GetResult();
        }
        finally { File.Delete(path); }
    }

    /// Every picture is moved, enlarged and turned, differently in every moment.
    sealed class Shaken : ICalm
    {
        public double Zoom => 1.2;
        public double Plain => 1.2;
        public static (double X, double Y, double Turn) At(double t) => (0.04 * Math.Sin(t * 5), 0.03 * Math.Cos(t * 7), 0.1 * Math.Sin(t * 3));
        /// The point of the recording under a point of the finished picture.
        public static (double X, double Y) Under(double x, double y, double t)
        {
            var (a, b, turn) = At(t);
            double dx = (x - 0.5) * W / 1.2, dy = (y - 0.5) * H / 1.2, c = Math.Cos(turn), s = Math.Sin(turn);
            return (0.5 + a + (c * dx - s * dy) / W, 0.5 + b + (s * dx + c * dy) / H);
        }
        public float[] Net(double t)
        {
            var all = new float[Glide.Columns * Glide.Lines * 2];
            for (var i = 0; i < all.Length / 2; i++)
            {
                var (x, y) = Under((double)(i % Glide.Columns) / (Glide.Columns - 1), (double)(i / Glide.Columns) / (Glide.Lines - 1), t);
                (all[2 * i], all[2 * i + 1]) = ((float)x, (float)y);
            }
            return all;
        }
    }

    static void Tied(Media m, Trail t, Box box)
    {
        using var karta = new Karta();
        var at = Way(1.5);
        var dark = new Mask { Oval = true, X = at.X, Y = at.Y, Width = 0.3, Height = 0.5, Soft = 0.1, Follow = true, Grade = new() { Exposure = -4 } };
        var plain = new Clip(m, new());
        var c = plain with { Trail = t, Grade = new() { Masks = [dark] } };
        static Rgb Look(Rgb[,] p, double x, double y) => p[(int)(x * (p.GetLength(0) - 1)), (int)(y * (p.GetLength(1) - 1))];
        static double Light(Rgb p) => (p.R + p.G + p.B) / 3;
        foreach (var s in new[] { 0.3, 1.5, 2.7 })
        {
            var q = Way(s);
            var far = q.X > 0.5 ? 0.1 : 0.9;
            var (a, b) = (ObrazTest.Frame(karta, new([c]), s), ObrazTest.Frame(karta, new([plain]), s));
            Check.That(Look(a, q.X, q.Y).R < 0.35 && Look(b, q.X, q.Y).R > 0.6 && Math.Abs(Light(Look(a, far, 0.5)) - Light(Look(b, far, 0.5))) < 0.02, $"maska w {s}: {Look(a, q.X, q.Y)} {Look(b, q.X, q.Y)}");
        }
        // Speed and cuts: the moment of the recording decides.
        var fast = c with { Start = 1, Speed = 2, SpeedEnd = 2 };
        Check.That(Look(ObrazTest.Frame(karta, new([fast]), 0.8), Way(2.6).X, Way(2.6).Y).R < 0.35, "maska po cięciu i przyspieszeniu");
        // A tall frame keeps the object in the middle.
        var tall = new Montage([plain with { Trail = t, FrameFollows = true }]) with { Shape = Shape.Tall };
        foreach (var s in new[] { 0.6, 1.5, 2.4 })
        {
            var p = Look(ObrazTest.Frame(karta, tall, s, 360, 640), 0.5, Way(s).Y);
            Check.That(p.R > 0.6 && p.R > p.B + 0.3, $"kadr w {s}: {p}");
        }

        // In a steadied picture everything stays on the object, and what is put somewhere by hand stays there.
        var calm = new Shaken();
        var way = Follow.Of(plain with { Trail = t }, calm)!;
        for (var s = 0.3; s < 2.8; s += 0.35)
        {
            // The mask was put on the object, so its middle has to lie over the object.
            var on = way.On(dark, s);
            var (x, y) = Shaken.Under(on.X, on.Y, s);
            var q = Way(s);
            Check.That(Math.Abs(x - q.X) < 0.02 && Math.Abs(y - q.Y) < 0.03 && Math.Abs(on.Width / (dark.Width * 1.2 * q.R / at.R) - 1) < 0.1 && Math.Abs(on.Angle + Shaken.At(s).Turn * 180 / Math.PI) < 0.5, $"maska w ustabilizowanym obrazie w {s}: {x} {y} {on.Width} {on.Angle}, ma być {q}");
            var back = way.On(way.Back(on, s), s);
            Check.That(Math.Abs(back.X - on.X) + Math.Abs(back.Y - on.Y) + Math.Abs(back.Width - on.Width) < 1e-6, "maska przesunięta ręką");
        }
        var free = plain with { Trail = t, Rush = 0.5, RushX = 0.4, RushY = 0.6, Grade = new() { Masks = [dark with { Follow = null }] } };
        var tied = free.Tie(calm, 2, null, true).Tie(calm, 2, 0, true);
        var seen = Follow.Of(tied, calm)!;
        var (rx, ry) = seen.On(tied.RushX, tied.RushY, 2);
        var there = seen.On(tied.Grade.Masks[0], 2);
        Check.That(tied.SpotFollows && tied.MaskFollows && Math.Abs(rx - 0.4) + Math.Abs(ry - 0.6) < 1e-6 && Math.Abs(there.X - dark.X) + Math.Abs(there.Width - dark.Width) < 1e-6, "przypięcie bez skoku");
        var loose = tied.Tie(calm, 1, 0, false);
        Check.That(!loose.MaskFollows && Math.Abs(loose.Grade.Masks[0].X - seen.On(tied.Grade.Masks[0], 1).X) < 1e-6, "odpięcie bez skoku");
        var again = tied.Tracked(t with { From = 1 }, calm, 1);
        Check.That(Math.Abs(Follow.Of(again, calm)!.On(again.Grade.Masks[0], 1).X - loose.Grade.Masks[0].X) < 1e-6, "nowy ślad bez skoku");
        Console.WriteLine("OK • maska, kadr 9:16 i środek pędu idą za obiektem, także po cięciu, zmianie prędkości i stabilizacji");

        var file = Path.Combine(Path.GetTempPath(), "zmora-slad.lumora");
        var doc = Projekt.Write(new Montage([tied with { FrameFollows = true, Trail = t with { Lost = 2.5 } }]), file);
        var (read, unseen) = Projekt.Build((System.Text.Json.Nodes.JsonObject)System.Text.Json.Nodes.JsonNode.Parse(doc.ToJsonString())!, file);
        Check.That(read.Clips[0].Trail == t with { Lost = 2.5 } && read.Clips[0] is { FrameFollows: true, SpotFollows: true, MaskFollows: true } && unseen.Length == 0 && (int)doc["version"]! == 10, "zapis śladu");
        ((System.Text.Json.Nodes.JsonArray)doc["clips"]![0]!["trail"]!["xs"]!).RemoveAt(0);
        try { Projekt.Build(doc, file); Check.That(false, "przyjęto zepsuty ślad"); } catch (Failure) { }
        var end = read.Clips[0].Untracked;
        Check.That(end is { Trail: null, FrameFollows: false, SpotFollows: false, MaskFollows: false } && Projekt.Write(new Montage([end]), file)["clips"]![0]!["trail"] == null, "koniec śledzenia");
        // The history keeps a trail once, and gives it back.
        var old = new Montage([tied]);
        var later = Montage.Remembering("Próba", [], old, old.Change(tied.Id, x => x with { Volume = 0.5 }), DateTime.UtcNow);
        Check.That(later.Past[0].Was["clips"]![0]!["trail"] == null && Montage.Before(later.Past[0], file, later).Clips[0].Trail == t, "ślad w historii");
        try { Tracker.Follow(m, 0, 3, 1, new(1.2, 0, 0.1, 0.1)); Check.That(false, "przyjęto obiekt poza kadrem"); } catch (Failure) { }
        using var stop = new CancellationTokenSource();
        stop.Cancel();
        try { Tracker.Follow(m, 0, 3, 1.5, box, null, stop.Token); Check.That(false, "nie da się przerwać"); } catch (OperationCanceledException) { }
        Console.WriteLine("OK • zapis śladu, historia, odmowy, przerwanie");
    }

    static async Task Told(Media m, Box box)
    {
        var h = new AsystentTest.Host { Montage = new([new Clip(m, new() { Masks = [new() { Oval = true }] })]) };
        using var a = new Assistant(h);
        async Task<(bool Good, string Text)> Ask(string name, string fields)
        {
            var r = await a.Call(name, (System.Text.Json.Nodes.JsonObject)System.Text.Json.Nodes.JsonNode.Parse($"{{\"wersja\":\"{h.Reach().Revision}\",{fields}}}")!);
            return (r["isError"] == null, (string)r["content"]![0]!["text"]!);
        }
        Task<(bool Good, string Text)> Plan(string change) => Ask("zaproponuj_zmiany", "\"tytul\":\"Próba\",\"uzasadnienie\":\"Test\",\"zmiany\":[" + change + "]");
        var where = FormattableString.Invariant($"\"element\":\"1\",\"czas\":1.5,\"x\":{box.X + box.Width / 2},\"y\":{box.Y + box.Height / 2},\"szerokosc\":{box.Width},\"wysokosc\":{box.Height}");
        var found = await Ask("sledz_obiekt", where);
        var o = System.Text.Json.Nodes.JsonNode.Parse(found.Text)!;
        Check.That(found.Good && (string)o["slad"]! == "T1" && o["droga"]!.AsArray().Count == 11 && h.Montage.Clips[0].Trail == null, "ślad dla asystenta: " + found.Text);
        var done = await Plan("{\"typ\":\"sledzenie\",\"element\":\"1\",\"slad\":\"T1\",\"kadr_sledzi\":true,\"maski_sledza\":true}");
        Check.That(done.Good && h.Last!.Result.Clips[0] is { FrameFollows: true, MaskFollows: true, SpotFollows: false, Trail: not null } && h.Last.Lines.Single().Contains("idzie za nim: kadr, maska"), "śledzenie przez asystenta: " + done.Text);
        h.Montage = h.Last!.Result;
        var read = (await a.Call("odczytaj_montaz", []))["content"]![0]!["text"]!;
        Check.That((bool)System.Text.Json.Nodes.JsonNode.Parse((string)read!)!["elementy"]![0]!["sledzenie"]!["kadr"]!, "odczyt śledzenia");
        done = await Plan("{\"typ\":\"sledzenie\",\"element\":\"1\",\"slad\":\"brak\"}");
        Check.That(done.Good && h.Last!.Result.Clips[0].Trail == null, "koniec śledzenia przez asystenta: " + done.Text);
        foreach (var bad in new[] { "\"slad\":\"T9\",\"kadr_sledzi\":true", "\"kadr_sledzi\":true", "\"slad\":\"T1\"" })
            Check.That(!(await Plan("{\"typ\":\"sledzenie\",\"element\":\"1\"," + bad + "}")).Good, "przyjęto: " + bad);
        Console.WriteLine("OK • asystent: ślad, kadr i maska za obiektem, koniec śledzenia, odmowy");
    }
}
