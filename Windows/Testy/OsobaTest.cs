using System.Diagnostics;
using Zmora.Rdzen;

namespace Zmora.Testy;

/// A drawn figure walks in front of a striped wall. What the model finds has to be the figure and not the wall.
static class OsobaTest
{
    const int W = 640, H = 360, Fps = 30, N = 60;

    static double Middle(int n) => 230 + 2.0 * n;
    static bool Figure(double x, double y, int n)
    {
        x -= Middle(n);
        bool In(double cx, double cy, double rx, double ry) => (x - cx) * (x - cx) / rx / rx + (y - cy) * (y - cy) / ry / ry < 1;
        return In(0, 105, 34, 45) || Math.Abs(x) < 15 && y is > 130 and < 185 || In(0, 262, 92, 95) || y > 262 && Math.Abs(x) < 92;
    }
    static (double, double, double) Colour(double x, double y, int n)
    {
        if (!Figure(x, y, n)) return Math.Floor((x + y) / 40) % 2 == 0 ? (0.25, 0.55, 0.35) : (0.35, 0.65, 0.45);
        x -= Middle(n);
        // Hair, eyes, mouth, skin and a jumper.
        if (y < 78 || Math.Abs(x) > 28 && y < 105) return (0.18, 0.11, 0.07);
        if (y is > 97 and < 103 && Math.Abs(Math.Abs(x) - 12) < 5) return (0.1, 0.1, 0.12);
        if (y is > 126 and < 131 && Math.Abs(x) < 11) return (0.65, 0.25, 0.25);
        var shade = 1 - 0.25 * Math.Abs(x) / 92;
        return y < 172 ? (0.87 * shade, 0.67 * shade, 0.55 * shade) : (0.2 * shade, 0.25 * shade, 0.6 * shade);
    }

    /// A film drawn point by point.
    internal static void Film(string path, int w, int h, int fps, int frames, Func<double, double, int, (double R, double G, double B)> colour)
    {
        using (var p = Process.Start(new ProcessStartInfo("ffmpeg", $"-hide_banner -v error -y -f rawvideo -pix_fmt rgb24 -s {w}x{h} -r {fps} -i - -vf scale=out_range=tv:out_color_matrix=bt709,format=yuv420p -c:v libx264 -crf 12 -colorspace bt709 -color_range tv \"{path}\"") { UseShellExecute = false, RedirectStandardInput = true })!)
        {
            var frame = new byte[w * h * 3];
            for (var n = 0; n < frames; n++)
            {
                Parallel.For(0, h, y => { for (var x = 0; x < w; x++) { var (r, g, b) = colour(x, y, n); var i = (y * w + x) * 3; (frame[i], frame[i + 1], frame[i + 2]) = ((byte)(r * 255), (byte)(g * 255), (byte)(b * 255)); } });
                p.StandardInput.BaseStream.Write(frame);
            }
            p.StandardInput.Close();
            p.WaitForExit();
        }
    }

    public static void Run()
    {
        var path = Path.Combine(Path.GetTempPath(), $"zmora-osoba-{Guid.NewGuid()}.mp4");
        try
        {
            Film(path, W, H, Fps, N, Colour);
            using var karta = new Karta();
            var clip = new Clip(Nagranie.Probe(path), new());
            const double t = 1;
            var n1 = (int)(t * Fps);
            Rgb[,] Shot(params Trick[] all) => ObrazTest.Frame(karta, new([clip with { Tricks = [.. all] }]), t);
            // How much two pictures differ on the figure and away from it.
            (double On, double Off) Apart(Rgb[,] a, Rgb[,] b)
            {
                double on = 0, off = 0;
                int i = 0, j = 0;
                for (var y = 4; y < H; y += 4)
                    for (var x = 4; x < W - 4; x += 4)
                    {
                        var d = Math.Abs(a[x, y].R - b[x, y].R) + Math.Abs(a[x, y].G - b[x, y].G) + Math.Abs(a[x, y].B - b[x, y].B);
                        // The edge itself belongs a little to both.
                        var near = new[] { (-12, 0), (12, 0), (0, -12), (0, 12) }.Select(o => Figure(x + o.Item1, y + o.Item2, n1)).ToArray();
                        if (near.All(v => v)) { on += d; i++; } else if (!near.Any(v => v)) { off += d; j++; }
                    }
                return (on / i, off / j);
            }
            var rated = Oko.Rated(clip.Media);
            Check.That(rated.All(k => k.People == 1 && k.Middle is { } c && Math.Abs(c.X - Middle((int)((k.From + (k.To - k.From) * 0.45) * Fps)) / W) < 0.05), "osoba w ocenie: " + string.Join(" ", rated.Select(k => k.Middle)));
            var was = Shot();
            foreach (var (name, all) in new (string, Trick)[] { ("rozmyte tło", new(Trik.Soft, 1)), ("kolorowa osoba", new(Trik.Solo, 1)), ("śnieg za osobą", new(Trik.Snow, 1) { Behind = true }), ("mgła za osobą", new(Trik.Fog, 1) { Behind = true }) })
            {
                var (on, off) = Apart(Shot(all), was);
                Check.That(off > 0.04 && on < off * 0.35, $"{name}: na osobie {on:0.000}, obok {off:0.000}");
            }
            // The same snow without the switch lies on the figure too.
            Check.That(Apart(Shot(new Trick(Trik.Snow, 1)), was) is var open && open.On > open.Off * 0.5, $"śnieg przed osobą: {open}");
            Title big = new("MMMMMM", new(clip.Id, 0)) { Look = TitleLook.Big, Place = TitlePlace.Middle, Size = 2, Soft = false };
            double Letters(bool behind)
            {
                var a = ObrazTest.Frame(karta, new Montage([clip]) with { Titles = [big with { Behind = behind }] }, t);
                return Apart(a, was).On;
            }
            Check.That(Letters(true) < Letters(false) * 0.35, $"napis za osobą: {Letters(true):0.000}, przed {Letters(false):0.000}");
            // The figure walks from 230 to 350, so in the middle of its way it is at 290.
            var (px, py) = Tracker.Middle(clip) ?? throw new Exception("nie widać osoby");
            var tall = new Framing { Fit = Fit.Fill }.Centred(px, py, W, H, 1080, 1920);
            Check.That(Math.Abs(px * W - 290) < 25 && Math.Abs(tall.Place(W, H, 1080, 1920) is var r ? r.X + px * r.Width - 540 : 99) < 1, $"kadr na osobę {px * W:0} {tall}");
            // Before the user has fetched the model, the export says what to do.
            var model = Osoby.Model;
            try
            {
                Osoby.Model = path + ".nie-ma";
                var soft = new Montage([clip with { Tricks = [new(Trik.Soft, 1)] }]);
                var told = "";
                try { Eksport.Run(soft, path + ".film.mp4", new(false, false)); } catch (Failure e) { told = e.Message; }
                Check.That(told.Contains("Śledź osobę") && !File.Exists(path + ".film.mp4"), "eksport bez modelu: " + told);
            }
            finally { Osoby.Model = model; }
            Console.WriteLine("OK • osoba w kadrze: kadr na osobę, rozmyte tło, kolorowa osoba, śnieg, mgła i napis za osobą");
        }
        finally { File.Delete(path); }
    }
}
