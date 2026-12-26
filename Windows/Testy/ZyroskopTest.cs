using System.Buffers.Binary;
using System.Diagnostics;
using System.Text;
using Zmora.Rdzen;

namespace Zmora.Testy;

/// A drone made of numbers, as in ZyroskopTest.swift: every picture is worked out from a known turn of the camera, row by row, through a known lens.
static class ZyroskopTest
{
    const int W = 640, H = 360, Fps = 30, N = 90;
    const double Readout = 0.02, Rate = 1000;
    static readonly Lens lens = new(300, 0.12, 0.05, -0.03, 0.002, W, H);
    static readonly string dir = Directory.CreateTempSubdirectory("zmora-zyro-").FullName;
    static string At(string n) => Path.Combine(dir, n);

    /// To the world, whose z points down. The camera flies level and slowly turns right.
    static Turn Body(double t)
    {
        double yaw = 0.25 * t + 0.02 * Math.Sin(19 * t) + 0.006 * Math.Sin(60 * t), pitch = -0.1 + 0.025 * Math.Sin(23 * t + 1) + 0.005 * Math.Sin(71 * t), roll = 0.03 * Math.Sin(17 * t + 2);
        return Turn.Around(yaw, new(0, 0, 1)) * Turn.Around(pitch, new(0, 1, 0)) * Turn.Around(roll, new(1, 0, 0));
    }
    static Turn Real(double t) => Body(t) * Dji.Mount;
    static double World(V3 d)
    {
        double a = Math.Atan2(d.Y, d.X) * 40, b = Math.Asin(Math.Clamp(d.Z, -1, 1)) * 40;
        return 0.5 + 0.15 * Math.Sin(a) + 0.15 * Math.Sin(b * 1.3 + 1) + 0.1 * Math.Sin(a * 0.7 + b * 0.9) + 0.08 * Math.Sin(a * 0.31 - b * 0.4);
    }
    static V3 Ray(double x, double y, double zoom = 1)
    {
        double u = (x - W / 2) / (lens.F * zoom), v = (y - H / 2) / (lens.F * zoom), r = Math.Max(1e-9, Math.Sqrt(u * u + v * v)), a = lens.Angle(r), s = Math.Sin(a) / r;
        return new(u * s, v * s, Math.Cos(a));
    }

    static void Film(string path)
    {
        using var p = Process.Start(new ProcessStartInfo("ffmpeg", $"-hide_banner -v error -y -f rawvideo -pix_fmt gray -s {W}x{H} -r {Fps} -i - -vf scale=out_range=tv:out_color_matrix=bt709,format=yuv420p -c:v libx264 -crf 6 -colorspace bt709 -color_range tv \"{path}\"") { UseShellExecute = false, RedirectStandardInput = true })!;
        var rays = Enumerable.Range(0, W * H).Select(i => Ray(i % W + 0.5, i / W + 0.5)).ToArray();
        var frame = new byte[W * H];
        for (var n = 0; n < N; n++)
        {
            Parallel.For(0, H, y =>
            {
                var q = Real((double)n / Fps + Readout * ((y + 0.5) / H - 0.5));
                for (var x = 0; x < W; x++) frame[y * W + x] = (byte)Math.Round(World(q.Act(rays[y * W + x])) * 255);
            });
            p.StandardInput.BaseStream.Write(frame);
        }
        p.StandardInput.Close();
        p.WaitForExit();
        Check.That(p.ExitCode == 0, "ffmpeg nie zrobił lotu");
    }

    // Messages as the camera writes them.
    static byte[] Number(ulong v) { List<byte> d = []; while (v > 127) { d.Add((byte)(v & 127 | 128)); v >>= 7; } d.Add((byte)v); return [.. d]; }
    static byte[] Put(int n, long v) => [.. Number((ulong)n << 3), .. Number((ulong)v)];
    static byte[] Put(int n, byte[] d) => [.. Number((ulong)n << 3 | 2), .. Number((ulong)d.Length), .. d];
    static byte[] Put(int n, double v) => [.. Number((ulong)n << 3 | 5), .. BitConverter.GetBytes((float)v)];
    static byte[] All(params byte[][] parts) => [.. parts.SelectMany(p => p)];

    static byte[][] Messages(bool held = false, Func<double, Turn>? wrong = null)
    {
        const double early = 0.02;
        const int step = (int)Rate / Fps, late = 5;
        return [.. Enumerable.Range(0, N).Select(i =>
        {
            var t = (double)i / Fps;
            int first = i == 0 ? 0 : (int)((t + early) * Rate) - late, next = i + 1 < N ? (int)(((i + 1.0) / Fps + early) * Rate) - late : (int)((t + early) * Rate) + step + 20;
            var imu = All(Put(1, 1), Put(2, i), All([.. Enumerable.Range(first, next - first).Select(j => Body(j / Rate - early) * (wrong?.Invoke(j / Rate - early) ?? Turn.None) is var q ? Put(3, All(Put(1, q.W), Put(2, q.X), Put(3, q.Y), Put(4, q.Z))) : [])]), Put(4, (t + early) * Rate - first));
            var head = i > 0 ? [] : All(
                Put(1, All(Put(1, Put(1, Encoding.UTF8.GetBytes("dvtm_test.proto"))), Put(3, Put(1, All([.. new[] { lens.A, lens.B, lens.C, lens.D }.Select(v => BitConverter.GetBytes((float)v))]))),
                    Put(4, Put(1, (long)(Readout * 1e9))), Put(8, Put(1, lens.F)), Put(9, Put(1, held ? 1L : 0)), Put(10, Put(1, (long)Rate)))),
                Put(2, Put(3, All(Put(1, (long)W), Put(2, (long)H), Put(3, (double)Fps)))));
            return All(head, Put(3, All(Put(1, All(Put(1, i), Put(2, 1_000_000 + (long)Math.Round(t * 1e6)))), Put(3, Put(2, imu)))));
        })];
    }

    static byte[] B32(long v) { var d = new byte[4]; BinaryPrimitives.WriteUInt32BigEndian(d, (uint)v); return d; }
    static byte[] Box(string n, params byte[][] d) => All(d) is var x ? All(B32(x.Length + 8), Encoding.ASCII.GetBytes(n), x) : [];
    /// Puts the messages into a film as one more track. The old table of contents becomes empty space.
    static void Add(byte[][] messages, string film, string result)
    {
        var file = File.ReadAllBytes(film);
        long U(int i) => BinaryPrimitives.ReadUInt32BigEndian(file.AsSpan(i));
        var at = 0;
        while (Encoding.ASCII.GetString(file, at + 4, 4) != "moov") at += (int)U(at);
        var old = file[(at + 8)..(at + (int)U(at))];
        var scale = BinaryPrimitives.ReadUInt32BigEndian(old.AsSpan(old.AsSpan().IndexOf("mvhd"u8) + 16));
        "free"u8.CopyTo(file.AsSpan(at + 4));
        long start = file.Length + 8, n = messages.Length, lasts = n * 2000;
        var zero = B32(0);
        var table = All(Box("stsd", zero, B32(1), Box("djmd", new byte[6], [0, 1])), Box("stts", zero, B32(1), B32(n), B32(2000)), Box("stsc", zero, B32(1), B32(1), B32(n), B32(1)),
            Box("stsz", zero, zero, B32(n), All([.. messages.Select(m => B32(m.Length))])), Box("stco", zero, B32(1), B32(start)));
        var info = All(Box("nmhd", zero), Box("dinf", Box("dref", zero, B32(1), Box("url ", B32(1)))), Box("stbl", table));
        var trak = Box("trak", Box("tkhd", B32(1), zero, zero, B32(99), zero, B32(lasts * scale / 60000), new byte[16], All([.. new long[] { 65536, 0, 0, 0, 65536, 0, 0, 0, 0x40000000 }.Select(B32)]), zero, zero),
            Box("mdia", Box("mdhd", zero, zero, zero, B32(60000), B32(lasts), B32(0x55c40000)), Box("hdlr", zero, zero, "meta"u8.ToArray(), new byte[13]), Box("minf", info)));
        File.WriteAllBytes(result, All(file, Box("mdat", messages), Box("moov", old, trak)));
    }

    static double Between(Turn a, Turn b) => 2 * Math.Acos(Math.Min(1, Math.Abs(a.Dot(b))));
    static Failure? Refused(Action a) { try { a(); return null; } catch (Failure e) { return e; } }

    public static void Run()
    {
        try
        {
            string plain = At("lot.mp4"), path = At("lot-dji.mp4");
            Film(plain);
            var messages = Messages();
            Add(messages, plain, path);
            var m = Motion.Read(path)!;
            Check.That(m.Lens.F == 300 && Math.Abs(m.Lens.A - 0.12) < 1e-6 && Math.Abs(m.Readout - 0.02) < 1e-5 && m.Frames.Length == N && Math.Abs(m.Frames[30] - 1) < 1e-6 && !m.Held, $"dane kamery {m.Lens} {m.Readout} {m.Frames.Length} {m.Frames[30]} {m.Held}");
            var worst = Enumerable.Range(0, 290).Max(k => Between(m.At(k / 100.0 + 0.0013), Real(k / 100.0 + 0.0013)));
            Check.That(worst < 0.0006, $"obrót kamery, błąd {worst}");
            for (var r = 0.0; r < 1.3; r += 0.05) Check.That(Math.Abs(m.Lens.Bend(m.Lens.Angle(r)) - r) < 1e-6, $"obiektyw {r}");
            Check.That(Motion.Read(path, 1, 2) is { Frames.Length: < 33 } bit && Between(bit.At(1.5), Real(1.5)) < 0.0006, "fragment");

            // Files without the data, spoiled ones, and ones already steadied by the camera.
            Check.That(Motion.Read(plain) == null, "film bez danych");
            var bad = At("zepsuty.mp4");
            var whole = File.ReadAllBytes(path);
            var dice = new Random(7);
            var tail = messages.Sum(x => x.Length) + 3000;
            for (var k = 0; k < 150; k++)
            {
                var d = whole.ToArray();
                if (k % 10 == 0) d = d[..^dice.Next(1, tail)]; else for (var i = dice.Next(1, 40); i > 0; i--) d[^(1 + dice.Next(k % 2 == 0 ? 3000 : tail))] = (byte)dice.Next(256);
                File.WriteAllBytes(bad, d);
                Refused(() => Check.That(Motion.Read(bad) is not { } x || x.Valid && x.Turns.All(q => Math.Abs(q.Dot(q) - 1) < 1e-6), "zepsute dane przyjęte"));
            }
            byte[][] Holes(int from, int to) => [.. messages.Select((x, i) => i >= from && i < to ? new byte[] { 255, 255, 255 } : x)];
            Add(Holes(10, 60), plain, bad);
            Check.That(Refused(() => Motion.Read(bad)) != null, "dziurawe dane");
            Add(Holes(40, 41), plain, bad);
            Check.That(Motion.Read(bad)?.Valid == true, "jedna zepsuta klatka");
            Add(Messages(true), plain, At("wlasna.mp4"));
            Check.That(Motion.Read(At("wlasna.mp4"))!.Held, "stabilizacja kamery");
            Console.WriteLine($"OK • żyroskop: dane z pliku kamery, błąd {worst * 180 / Math.PI:0.0000}°, 150 zepsutych plików");

            // The finished picture against one worked out straight from the calm camera.
            using var karta = new Karta();
            var c = new Clip(Nagranie.Probe(path), new()) with { Steady = 0.6, Gyro = new() };
            double Compare(Montage x, string what, params double[] spots)
            {
                var sum = 0.0;
                foreach (var t in spots)
                {
                    var (i, local) = x.Find(t);
                    var g = (Glide)Zyroskop.Take(x.Clips[i], default, true)!;
                    var seen = ObrazTest.Frame(karta, x, t);
                    var shown = Math.Floor(x.Clips[i].Source(local) * Fps + 0.002 * Fps) / Fps;
                    double Off(double moment)
                    {
                        var q = g.Aim(moment);
                        double e = 0;
                        var n = 0;
                        for (var y = 4; y < 356; y += 7) for (var u = 4; u < 636; u += 7, n++) e += Math.Abs(seen[u, y].G - World(q.Act(Ray(u + 0.5, y + 0.5, g.Zoom))));
                        return e / n;
                    }
                    double off = Off(shown), other = Math.Min(shown > 0 ? Off(shown - 1.0 / Fps) : 1, Off(shown + 1.0 / Fps));
                    Check.That(off < 0.012 && off < other * 0.5, $"{what} w {t}: {off:0.0000}, sąsiednia klatka {other:0.0000}");
                    sum += off;
                }
                return sum / spots.Length;
            }
            var a = Compare(new([c]), "zwykłe", 0.01, 0.45, 0.99, 1.52, 2.2, 2.95);
            Clip Other() => c with { Id = Guid.NewGuid() };
            var b = Compare(new([Other() with { Start = 0.4137, End = 1.3 }, Other() with { Start = 1.21, End = 2.1, Speed = 0.5, SpeedEnd = 0.5 }, Other() with { Start = 0.1, End = 2.9, Speed = 1.3, SpeedEnd = 2.7 }]), "cięcia i prędkość", 0.02, 0.31, 0.87, 0.9, 1.4, 2.61, 2.7, 3, 3.5, 4);
            Console.WriteLine($"OK • żyroskop: gotowy obraz zgodny z wyliczonym, różnica {a:0.0000}, po cięciach i zmianach prędkości {b:0.0000}");

            // A file made for the preview shows the same, without bending anything while it plays.
            var folder = Podklad.Folder;
            (Podklad.Folder, Quiet.On) = (At("pomocnicze"), true);
            try
            {
                var film = new Montage([c with { Start = 0.4, End = 2.1, Speed = 0.5, SpeedEnd = 0.5, Smooth = true }]);
                Check.That(Quiet.All(film).Count == 0, "najpierw brakujące klatki");
                Podklad.Missing(film)[0].Make(default);
                var need = Quiet.All(film).Single();
                need.Make(default);
                Check.That(need.Find() != null && Piece.Tracks(film, true)[0][0].Calm && !Piece.Tracks(film)[0][0].Calm && Quiet.All(film.Change(c.Id, x => x with { Steady = 0.9 })).Single().Find() == null, "plik do podglądu");
                foreach (var t in new[] { 0.01, 1.03, 1.05, 3.2 })
                {
                    Rgb[,] x = ObrazTest.Frame(karta, film, t), y = ObrazTest.Frame(karta, film, t, preview: true);
                    double e = 0;
                    for (var v = 0; v < 360; v++) for (var u = 0; u < 640; u++) e += Math.Abs(x[u, v].G - y[u, v].G);
                    Check.That(e / 640 / 360 < 0.006, $"gotowy plik różni się w {t}: {e / 640 / 360}");
                }
                Quiet.Tidy(film.Clips[0].Media, [], 0);
                Check.That(need.Find() == null, "porządki");
                Console.WriteLine("OK • żyroskop: gotowy plik do podglądu pokazuje to samo");
            }
            finally { (Podklad.Folder, Quiet.On) = (folder, false); }

            double Rough(Func<double, Turn> f)
            {
                var q = m.Frames.Select(f).ToList();
                var s = q.Zip(q.Skip(1)).Select(p => p.First.Back * p.Second.Near(p.First)).ToList();
                return s.Zip(s.Skip(1)).Average(p => Math.Sqrt(Math.Pow(p.First.X - p.Second.X, 2) + Math.Pow(p.First.Y - p.Second.Y, 2) + Math.Pow(p.First.Z - p.Second.Z, 2)));
            }
            foreach (var g in new Gyro[] { new(), new() { Most = 1.1 }, new() { Straight = 1 }, new() { Level = 1 }, new() { Most = 1.6, Straight = 0.5, Level = 1, Rows = false } })
                foreach (var s in new[] { 0.2, 1.0 })
                {
                    var x = new Glide(m, c with { Steady = s }, g);
                    foreach (var t in m.Frames) Check.That(x.Net(t).All(v => v is >= 0 and <= 1), $"brzeg w {t} przy {g} {s}");
                    Check.That(x.Zoom <= x.Plain * g.Most * 1.08, $"powiększenie {x.Zoom} przy {g}");
                    if (g.Most > 1.25) Check.That(Rough(x.Aim) / Rough(m.At) is < 0.3 and var k, $"drganie zostało: {Rough(x.Aim) / Rough(m.At)} przy {g} {s}");
                    if (g.Level == 1 && s == 1) foreach (var t in m.Frames[5..85]) Check.That(x.Aim(t).Back.Act(new(0, 0, 1)) is var d && Math.Abs(Math.Atan2(d.X, d.Y)) < 0.02, $"horyzont w {t}");
                }
            // A quick roll of 90° there and back: it must not enlarge the whole clip, nor show the edges.
            var flip = new Motion { Lens = m.Lens, Readout = m.Readout, Frames = m.Frames, Times = m.Times,
                Turns = [.. m.Times.Zip(m.Turns, (t, q) => q * Turn.Around(Math.PI / 2 * Math.Exp(-Math.Pow((t - 1.5) / 0.08, 2)), new(1, 0, 0)))] };
            foreach (var s in new[] { 0.3, 1.0 })
            {
                var x = new Glide(flip, c with { Steady = s }, new());
                Check.That(x.Zoom <= x.Plain * new Gyro().Most * 1.03, $"powiększenie przy obrocie {x.Zoom}");
                foreach (var t in m.Frames) Check.That(x.Net(t).All(v => v is >= -0.002f and <= 1.002f), $"brzeg przy obrocie w {t}: {x.Net(t).Min()}…{x.Net(t).Max()}");
            }
            Check.That(Refused(() => Zyroskop.Take(new Clip(Nagranie.Probe(plain), new()) with { Steady = 1, Gyro = new() }, default, true)) != null, "eksport bez danych");
            Console.WriteLine("OK • żyroskop: drganie poniżej 30%, brzegi, powiększenie, horyzont");

            // A gyroscope that takes the motors for movement. The picture never trembled like that.
            var ill = At("zly.mp4");
            Turn Wrong(double t)
            {
                var e = Dji.Mount.Act(new(0.006 * Math.Sin(2 * Math.PI * 21 * t), 0.009 * Math.Sin(2 * Math.PI * 13 * t + 1), 0.007 * Math.Sin(2 * Math.PI * 17 * t + 2)));
                return e.Length > 0 ? Turn.Around(e.Length, e * (1 / e.Length)) : Turn.None;
            }
            Add(Messages(wrong: Wrong), plain, ill);
            // What matters is trembling, so a slow drift of the difference is left out.
            static double Trembling(Motion x)
            {
                var d = Enumerable.Range(10, 260).Select(k => k / 100.0).Select(t => (Real(t).Back * x.At(t)).Near(Turn.None)).Select(q => new V3(2 * q.X, 2 * q.Y, 2 * q.Z)).ToList();
                return Math.Sqrt(d.Zip(d.Skip(4)).Average(p => Math.Pow((p.Second - p.First).Length, 2))) * 180 / Math.PI;
            }
            var sick = Motion.Read(ill)!;
            double before = Trembling(sick), after = Trembling(Mend.Measure(Nagranie.Probe(ill), sick, 0, 3).On(sick, 1)), good = Trembling(Mend.Measure(Nagranie.Probe(path), m, 0, 3).On(m, 1));
            Check.That(after < before * 0.35, $"poprawka żyroskopu: {before}° → {after}°");
            Check.That(good < 0.12, $"dobry żyroskop zepsuty: {good}°");
            // Through the same door as the window and the finished film, with the result kept for the next time.
            Zyroskop.Folder = At("poprawki");
            var mended = new Clip(Nagranie.Probe(ill), new()) with { Steady = 1, Gyro = new() { Repair = 1 } };
            Check.That(Zyroskop.Take(mended, default, true) != null && Directory.GetFiles(Zyroskop.Folder).Length == 1, "poprawka zapisana");
            var kept = System.Text.Json.JsonSerializer.Deserialize<List<Mend>>(File.ReadAllText(Directory.GetFiles(Zyroskop.Folder)[0]))!;
            Check.That(kept.Count == 1 && Trembling(kept[0].On(sick, 1)) < before * 0.35, "poprawka odczytana");
            Zyroskop.Folder = null;
            using var stop = new CancellationTokenSource();
            stop.Cancel();
            var broken = false;
            try { Mend.Measure(Nagranie.Probe(ill), sick, 0, 3, null, stop.Token); } catch (OperationCanceledException) { broken = true; }
            Check.That(broken, "przerwanie poprawki");
            Console.WriteLine($"OK • żyroskop: zły poprawiony z obrazu {before:0.00}° → {after:0.00}°, dobry zostaje dobry {good:0.000}°");
        }
        finally { try { Directory.Delete(dir, true); } catch (IOException) { } }
    }
}
