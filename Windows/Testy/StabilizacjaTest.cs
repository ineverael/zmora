using System.Diagnostics;
using Zmora.Rdzen;

namespace Zmora.Testy;

/// A forest filmed by a trembling hand that also slowly turns to the right, as in StabilizacjaTest.swift. Every picture is worked out from a known movement.
static class StabilizacjaTest
{
    const int W = 640, H = 360, Fps = 30, N = 90;
    static readonly string dir = Directory.CreateTempSubdirectory("zmora-stab-").FullName;
    static string At(string n) => Path.Combine(dir, n);

    // In points: the shift, the turn and the size.
    static (double X, double Y, double Turn, double Size) Way(double t) => (40 * t + 7 * Math.Sin(t * 19) + 4 * Math.Sin(t * 31 + 1), 6 * Math.Sin(t * 23 + 2), 0.012 * Math.Sin(t * 17), 0.01 * Math.Sin(t * 13));
    static double Wood(double x, double y) =>
        0.5 + 0.12 * Math.Sin(x * 0.11 + 2 * Math.Sin(y * 0.013)) + 0.1 * Math.Sin(y * 0.17 + 1.5 * Math.Sin(x * 0.021)) + 0.1 * Math.Sin(x * 0.043 - y * 0.037) + 0.08 * Math.Sin(x * 0.31 + y * 0.23) + 0.05 * Math.Sin(x * 0.019 + y * 0.011);
    static double Seen(double x, double y, double t)
    {
        var w = Way(t);
        double dx = x - W / 2.0 - w.X, dy = y - H / 2.0 - w.Y, c = Math.Cos(w.Turn) / Math.Exp(w.Size), s = Math.Sin(w.Turn) / Math.Exp(w.Size);
        return Wood(dx * c + dy * s + 2000, dy * c - dx * s + 900);
    }

    static void Film(string path, Func<int, int, int, double> light, string more = "")
    {
        using var p = Process.Start(new ProcessStartInfo("ffmpeg", $"-hide_banner -v error -y -f rawvideo -pix_fmt gray -s {W}x{H} -r {Fps} -i - -vf scale=out_range=tv:out_color_matrix=bt709,format=yuv420p -c:v libx264 -crf 10 -colorspace bt709 -color_range tv {more} \"{path}\"") { UseShellExecute = false, RedirectStandardInput = true })!;
        var frame = new byte[W * H];
        for (var n = 0; n < N; n++)
        {
            Parallel.For(0, H, y => { for (var x = 0; x < W; x++) frame[y * W + x] = (byte)Math.Round(Math.Clamp(light(x, y, n), 0, 1) * 255); });
            p.StandardInput.BaseStream.Write(frame);
        }
        p.StandardInput.Close();
        p.WaitForExit();
        Check.That(p.ExitCode == 0, "ffmpeg nie zrobił filmu");
    }
    /// How unevenly the picture moves from frame to frame, in points.
    static double Tremble(Func<double, (double X, double Y)> at)
    {
        var p = Enumerable.Range(3, N - 6).Select(n => at((double)n / Fps)).ToList();
        return Enumerable.Range(1, p.Count - 2).Average(i => Math.Sqrt(Math.Pow(p[i + 1].X - 2 * p[i].X + p[i - 1].X, 2) + Math.Pow(p[i + 1].Y - 2 * p[i].Y + p[i - 1].Y, 2)));
    }

    public static void Run()
    {
        try
        {
            string path = At("drgania.mp4"), car = At("auto.mp4"), cut = At("ciecie.mp4"), wall = At("sciana.mp4");
            Film(path, (x, y, n) => Seen(x + 0.5, y + 0.5, (double)n / Fps));
            var media = Nagranie.Probe(path);
            double Worst(Shake s)
            {
                var first = Way(s.Times[0]);
                var worst = 0.0;
                for (var i = 0; i < s.Times.Length; i++)
                {
                    var (w, m) = (Way(s.Times[i]), s.At(i));
                    worst = Math.Max(worst, Math.Max(Math.Abs(m.X * W - (w.X - first.X)), Math.Abs(m.Y * W - (w.Y - first.Y))));
                    Check.That(Math.Abs(m.Turn - (w.Turn - first.Turn)) < 0.004 && Math.Abs(m.Size - (w.Size - first.Size)) < 0.01, $"obrót albo wielkość w {s.Times[i]}: {m}");
                }
                return worst;
            }
            var shake = Shake.Measure(media, 0, 3);
            var off = Worst(shake);
            Check.That(shake.Times.Length == N && off < 3, $"droga kamery, błąd {off} punktu");
            // Something large moves on its own through the picture.
            Film(car, (x, y, n) => Math.Abs(x - 60 - 6 * n) < 90 && Math.Abs(y - 230) < 70 ? Wood(x - 6 * n + 700, y + 300) : Seen(x + 0.5, y + 0.5, (double)n / Fps));
            var other = Worst(Shake.Measure(Nagranie.Probe(car), 0, 3));
            Check.That(other < 6, $"auto w kadrze, błąd {other} punktu");
            // Two scenes in one recording, and a wall with nothing on it.
            Film(cut, (x, y, n) => n < 45 ? Seen(x, y, 0) : Wood(y * 1.7 + 5000, x * 0.6 - 3000));
            var two = Shake.Measure(Nagranie.Probe(cut), 0, 3);
            Check.That(Enumerable.Range(0, two.Times.Length).All(i => two.At(i) is var m && Math.Abs(m.X) + Math.Abs(m.Y) < 0.01), "cięcie w nagraniu wzięte za ruch");
            Film(wall, (x, y, n) => 0.5);
            var bare = Shake.Measure(Nagranie.Probe(wall), 0, 3);
            Check.That(Enumerable.Range(0, bare.Times.Length).All(i => bare.At(i) is var m && Math.Abs(m.X) + Math.Abs(m.Y) < 0.001), "gładka ściana się rusza");
            Console.WriteLine($"OK • stabilizacja z obrazu: błąd pomiaru {off:0.00} punktu, z autem w kadrze {other:0.00}, cięcie i gładka ściana");

            Zyroskop.Folder = At("pomiary");
            var clip = new Clip(media, new()) with { Steady = 1 };
            var calm = (Steady)Zyroskop.Take(clip, default, true)!;
            Check.That(Directory.GetFiles(Zyroskop.Folder).Length == 1 && Zyroskop.Zoom(clip, default) == calm.Zoom, "pomiar zapisany");
            (double, double) Middle(double t, bool still)
            {
                var (w, m) = (Way(t), still ? calm.At(t) : default);
                double c = Math.Cos(m.Turn) * Math.Exp(m.Size), s = Math.Sin(m.Turn) * Math.Exp(m.Size);
                return (c * w.X - s * w.Y + m.X * W, s * w.X + c * w.Y + m.Y * W);
            }
            double before = Tremble(t => Middle(t, false)), after = Tremble(t => Middle(t, true));
            Check.That(after < before / 4, $"drganie {before} → {after}");
            // The finished picture against one worked out straight from the movement.
            using var karta = new Karta();
            foreach (var t in new[] { 0.1, 0.8, 1.5, 2.6 })
            {
                var seen = ObrazTest.Frame(karta, new([clip]), t);
                var net = calm.Net(t);
                double Off(double moment)
                {
                    double e = 0;
                    var n = 0;
                    for (var j = 1; j < Glide.Lines - 1; j++)
                        for (var i = 1; i < Glide.Columns - 1; i++, n++)
                        {
                            var k = 2 * (j * Glide.Columns + i);
                            int x = i * W / (Glide.Columns - 1), y = j * H / (Glide.Lines - 1);
                            e += Math.Abs((seen[x, y].G + seen[x - 1, y].G + seen[x, y - 1].G + seen[x - 1, y - 1].G) / 4 - Seen(net[k] * W, net[k + 1] * H, moment));
                        }
                    return e / n;
                }
                Check.That(Off(t) < 0.02 && Off(t) < Off(t + 1.0 / Fps) * 0.5, $"obraz w {t}: {Off(t):0.0000}, sąsiednia klatka {Off(t + 1.0 / Fps):0.0000}");
            }
            foreach (var s in new[] { 0.2, 0.6, 1 })
            {
                var x = new Steady(shake, clip with { Steady = s });
                Check.That(x.Zoom >= 1 && x.Zoom <= Steady.Limits(s).Zoom * 1.021, $"powiększenie {x.Zoom}");
                foreach (var t in shake.Times) Check.That(x.Net(t).All(v => v is >= -0.001f and <= 1.001f), $"brzeg w {t} przy {s}");
            }
            // A violent shake is held less instead of showing edges.
            var wild = new Steady(new() { From = 0, To = 3, Tall = shake.Tall, Times = shake.Times, Way = [.. shake.Times.Select(t => new[] { 0.3 * Math.Sin(t * 20), 0, 0, 0 })] }, clip);
            Check.That(wild.Zoom < 1.33 && shake.Times.All(t => wild.Net(t).All(v => v is >= -0.001f and <= 1.001f)), "brzeg przy dużych drganiach");
            Console.WriteLine($"OK • stabilizacja z obrazu: drganie {before:0.0} → {after:0.0} punktu, obraz zgodny z wyliczonym, bez czarnych brzegów");

            // What the assistant may set on a film without a gyroscope.
            var idle = clip with { Steady = 0 };
            Clip Ask(SteadyChange x, Clip on) => Proposal.Steadied(on, x, "1");
            SteadyChange Set(double? force, bool? gyro = null, double? level = null) => new("1", force, gyro, null, null, level, null, null);
            bool Refused(SteadyChange x) { try { Ask(x, idle); return false; } catch (Failure) { return true; } }
            Check.That(Ask(Set(0.6), idle) is { Steady: 0.6, Gyro: null } && Ask(Set(0.5, false), clip with { Gyro = new() }) is { Steady: 0.5, Gyro: null } && Ask(Set(0), clip).Steady == 0, "stabilizacja z obrazu od asystenta");
            Check.That(Refused(Set(0.6, true)) && Refused(Set(0.6, null, 1)) && Refused(Set(0.6, false, 1)), "żyroskop przyjęty w filmie bez danych");

            using var stop = new CancellationTokenSource();
            stop.Cancel();
            var broken = false;
            try { Eksport.Run(new([clip with { Media = Nagranie.Probe(car) }]), At("x.mp4"), new(false, false), null, stop.Token); } catch (OperationCanceledException) { broken = true; }
            Check.That(broken, "przerwany pomiar przed eksportem");
        }
        finally { Zyroskop.Folder = null; try { Directory.Delete(dir, true); } catch (IOException) { } }
    }
}
