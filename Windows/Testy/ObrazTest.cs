using System.Diagnostics;
using Vortice.Direct3D11;
using Vortice.DXGI;
using Zmora.Rdzen;

namespace Zmora.Testy;

/// Speed, framing, overlays, panes, transitions, bars and finishing: first the rules, then what is really drawn.
static class ObrazTest
{
    static Failure? Refused(Action a) { try { a(); return null; } catch (Failure e) { return e; } }
    static bool Near(double a, double b, double by = 0.002) => Math.Abs(a - b) < by;

    public static void Rules()
    {
        Media Film(string n, double d) => new($@"C:\f\{n}", 1920, 1080, d, 30, 0, Transfer.Sdr, true, "h264", 0);
        // Time of a clip and of its film, there and back.
        var c = new Clip(Film("a", 10), new()) with { Start = 1, End = 9 };
        foreach (var (_, p) in Pace.Ready)
        {
            var x = c.With(p);
            Check.That(p.Valid && p.Like(new Pace(x)) && Near(x.Source(x.Length), 9) && Enumerable.Range(0, 50).All(i => Near(x.Moment(x.Source(i * x.Length / 49)), i * x.Length / 49)), "krzywa tam i z powrotem");
            var (l, e) = (x.Part(0, x.Length * 0.4), x.Part(x.Length * 0.4, x.Length));
            Check.That(Near(l.Length + e.Length, x.Length) && Near(l.End, e.Start) && Enumerable.Range(0, 40).All(i => i * x.Length / 39 is var t && Near(t < l.Length ? l.Source(t) : e.Source(t - l.Length), x.Source(t))), "podział krzywej zmienił film");
            // The speed is the slope of the film's time.
            Check.That(Near((x.Source(1.001) - x.Source(0.999)) / 0.002, x.Rate(1), 0.02), "szybkość na krzywej");
        }
        Check.That(Near(c.With(new Pace((0, 2), (1, 2))).Length, 4), "dwa razy szybciej");

        var m = new Montage([new(Film("a", 10), new()), new(Film("b", 4), new())]);
        var two = m.DetachSound(0, out var own).AddTitle("raz", 4, 2, out _).Speed(m.Clips[0].Id, new((0, 2), (1, 2)));
        Check.That(Near(two.Length, 9) && Near(two.LayerOf(own)!.Clip.Length, 5) && two.LayerOf(own)!.Clip.Speed == 2 && two.Shown(two.Titles[0]) is (2, 4), $"prędkość z dźwiękiem i napisem: {two.LayerOf(own)}");
        Check.That(Near(two.Trim(0, true, 4).Length, 7) && Near(two.Do(Cut.Split, 2).Clips[1].Start, 4), "cięcie przyspieszonego");
        Check.That(Refused(() => m.Speed(m.Clips[0].Id, new((0, 20), (1, 1)))) != null, "zła prędkość");

        // The razor cuts what it touches, not what lies under the needle.
        var lay = m.AddOverlay(Film("c", 5), 0, 5, 1, out var top);
        Check.That(lay.Slice(m.Clips[1].Id, 12).Clips.Count == 3 && lay.Slice(top, 3) is var cutTop && cutTop.Layers.Count == 2 && cutTop.Clips.Count == 2 && Near(cutTop.LayerOf(top)!.Clip.Length, 2), "żyletka");
        Check.That(Refused(() => lay.Slice(top, 1.02)) != null && Refused(() => lay.Slice(m.Clips[0].Id, 9.98)) != null, "żyletka przy brzegu");
        var shut = lay.Change(top, l => l with { Locked = true });
        Check.That((shut with { Layers = [.. shut.Layers.Select(l => l with { Pane = new(Panes.Rows2, 0) })] }).Breaks(shut), "miejsce zablokowanej przebitki");
        foreach (var least in new[] { 0.01, 0.1, 0.25 }) Check.That(Skala.At(Skala.Place(1, least), least) == 1 && Near(Skala.At(0, least), least) && Near(Skala.At(1, least), 20), "skala osi");

        // Contents of a clip and the cut between two.
        var s = m.Do(Cut.First, 2).Do(Cut.Last, 6);
        Check.That(s.Slack(s.Clips[0].Id) == (-2, 2) && s.Slide(s.Clips[0].Id, 9).Clips[0] is { Start: 4, End: 10 }, "zawartość ujęcia");
        Check.That(s.Roll(1, 1) is var r && Near(r.Length, s.Length) && Near(r.Clips[0].End, 9) && Near(r.Clips[1].Start, 1), "cięcie między ujęciami");

        // Overlays.
        var o = m.AddOverlay(Film("c", 5), 0, 3, 2, out var up);
        Check.That(o.LayerOf(up) is { Sound: false, At: 2, Clip.Muted: true } && o.Stack(3) is { Main: false, Over.Count: 1 } && o.Stack(6) is { Main: true, Over.Count: 0 }, "przebitka");
        var small = o.Change(up, l => l with { Clip = l.Clip.With(o.SlotOf(l.Clip.Id), Placing.Corner(true, true, 16, 9)) });
        Check.That(small.Stack(3) is { Main: true, Over.Count: 1 }, "pod małym obrazem widać film");
        o = o.AddOverlay(Film("d", 5), 0, 3, 3, out var second);
        Check.That(o.Rows(false) is var rows && rows[up] == 0 && rows[second] == 1 && o.Step(second, false).Rows(false) is var turned && turned[up] == 1 && turned[second] == 0 && o.Step(second, false).Stack(3.5).Over.Single().Id == up, "kolejność przebitek");
        var lifted = m.Insert(Film("c", 5), 0, 5, 1).DetachSound(1, out var with).AddTitle("na c", 11, 1, out _).Lift(1, 2, out var free);
        Check.That(lifted.Clips.Count == 2 && Near(lifted.Origin(lifted.LayerOf(free)!), 2) && Near(lifted.Origin(lifted.LayerOf(with)!), 2) && lifted.Shown(lifted.Titles[0]) is var (from, _) && Near(from, 3), "ujęcie na ścieżkę wyżej");
        Check.That(lifted.Lower(free, 2) is { Clips.Count: 3 } low && low.Clips[2].Id == lifted.LayerOf(free)!.Clip.Id && Refused(() => new Montage([m.Clips[0]]).Lift(0, 0, out _)) != null, "przebitka na główną ścieżkę");

        // A divided screen.
        var split = m.Split([new(Film("c", 5), new()), new(Film("d", 3), new())], Panes.Columns2, 0, out var left);
        Check.That(split.Layers is [{ Pane.Index: 0 }, { Pane.Index: 1 }] && split.Layers.All(l => Near(l.Clip.Length, 3)) && split.Stack(1) is { Main: false, Over.Count: 2 } && split.Stack(4) is { Main: true, Over.Count: 0 }, "podział ekranu");
        Check.That(split.Line(left, 8, true).Layers.All(l => l.Pane is { Gap: 8, White: true }) && split.SetPane(left, null).LayerOf(left)!.Pane == null && Refused(() => split.Split([new(Film("c", 5), new()), new(Film("d", 3), new())], Panes.Rows2, 0, out _)) != null, "linia podziału");
        Check.That(new Pane(Panes.Rows3, 1) { Gap = 6 }.Rect(1080, 1920) is { X: 0, Y: 644, Width: 1080, Height: 634 }, $"pole {new Pane(Panes.Rows3, 1) { Gap = 6 }.Rect(1080, 1920)}");

        // Transitions and bars.
        var j = m with { Clips = [m.Clips[0], m.Clips[1] with { Join = new(Pass.Dissolve, 3) }] };
        Check.That(j.Joint(1) is { Length: 3 } && (j with { Clips = [j.Clips[0].Part(0, 1), j.Clips[1]] }).Joint(1) is { Length: 1 } && Piece.Tracks(j) is [[{ To: 11.5 }], [{ From: 8.5 }]], "przejście");
        var b = m.AddBars(2, out var id);
        Check.That(b.Shown(b.Bars[0]) is (2, 6) && Near(b.Cover(4, 1000), 128) && b.Cover(1, 1000) == 0 && b.Cover(2.35, 1000) is > 60 and < 68 && Refused(() => b.AddBars(3, out _)) != null, $"pasy {b.Cover(4, 1000)} {b.Cover(2.35, 1000)}");
        Check.That(b.TrimBars(id, false, 5) is var t5 && t5.Shown(t5.Bars[0]) is (2, 5) && b.MoveBars(id, 11) is var moved && moved.Shown(moved.Bars[0]) is (10, 14) && b.Remove(0).Bars.Count == 0, "przesuwanie pasów");
        Check.That(o.AddBars(o.LayerOf(up)!, out _) is var over && over.VeilOf(over.Bars[0])!.Value.Shut is var (f, t) && Near(f, 2) && Near(t, 5), "pasy na przebitkę");
        Console.WriteLine("OK • prędkość, przebitki, podział ekranu, przejścia, pasy: zasady");
    }

    static readonly string dir = Directory.CreateTempSubdirectory("zmora-obraz-").FullName;
    static Media Make(string name, string source, string more = "")
    {
        var path = Path.Combine(dir, name);
        using var p = Process.Start(new ProcessStartInfo("ffmpeg", $"-hide_banner -v error -y -f lavfi -i {source} {more} -c:v libx264 -crf 8 -pix_fmt yuv420p -g 15 -colorspace bt709 -color_range tv \"{path}\"") { UseShellExecute = false })!;
        p.WaitForExit();
        Check.That(p.ExitCode == 0, "ffmpeg nie zrobił pliku " + name);
        return Nagranie.Probe(path);
    }

    /// One frame of a montage, drawn as in the export.
    internal static Rgb[,] Frame(Karta karta, Montage m, double t, int w = 640, int h = 360, bool preview = false)
    {
        using var texture = karta.Device.CreateTexture2D(new Texture2DDescription(Format.R32G32B32A32_Float, (uint)w, (uint)h, 1, 1, BindFlags.RenderTarget));
        using var view = karta.Device.CreateRenderTargetView(texture);
        using var back = karta.Device.CreateTexture2D(new Texture2DDescription(Format.R32G32B32A32_Float, (uint)w, (uint)h, 1, 1, BindFlags.None, ResourceUsage.Staging, CpuAccessFlags.Read));
        using var show = new Pokaz(karta, true);
        List<Tor> tracks = [];
        foreach (var p in Piece.Tracks(m, preview))
        {
            var x = new Tor(karta, m.Fps);
            tracks.Add(x);
            x.Reel.Seek(p, m.Fps, t);
            while (!x.Finished && (x.Queue.Count == 0 || x.Tail <= t + 1.0 / m.Fps + 0.002)) x.Add(x.Reel.Next());
            x.Advance(t);
        }
        show.Draw(m, t, c => Tor.Find(tracks, c, t, m.Fps), view, w, h);
        tracks.ForEach(x => x.Dispose());
        karta.Context.CopyResource(back, texture);
        var map = karta.Context.Map(back, 0);
        var all = new Rgb[w, h];
        var row = new float[w * 4];
        for (var y = 0; y < h; y++)
        {
            System.Runtime.InteropServices.Marshal.Copy(map.DataPointer + y * (int)map.RowPitch, row, 0, row.Length);
            for (var x = 0; x < w; x++) all[x, y] = new(row[x * 4], row[x * 4 + 1], row[x * 4 + 2]);
        }
        karta.Context.Unmap(back, 0);
        return all;
    }

    /// Colour in places and in time, styles and effects, as they are really drawn.
    static void Coloured(Karta karta)
    {
        double Far(Rgb[,] a, Rgb[,] b) => a.Cast<Rgb>().Zip(b.Cast<Rgb>()).Average(p => (Math.Abs(p.First.R - p.Second.R) + Math.Abs(p.First.G - p.Second.G) + Math.Abs(p.First.B - p.Second.B)) / 3);
        var film = Make("wzor.mp4", "testsrc2=s=640x360:r=30:d=4", "-vf eq=saturation=0.7");
        Clip a = new(film, new()) { End = 3 }, b = new(film, new()) { Start = 1, End = 3 };
        var m = new Montage([a, b]);
        Montage With(Func<Clip, Clip> f) => m with { Clips = [f(a), b] };
        Rgb[,] was = Frame(karta, m, 1.2), late = Frame(karta, m, 4.5);

        // A mask, a colour half way and a style give the same as the formulas.
        Grade inside = new() { Exposure = -1.2, Saturation = -0.5 }, all = new() { Contrast = 0.3, Gain = new(0.2, 0.1, 0) };
        var mask = Mask.Fresh(true) with { X = 0.4, Angle = 25, Width = 0.6, Grade = inside };
        Grader spot = new(inside), whole = new(all);
        void Same(Rgb[,] f, Func<int, int, Rgb, Rgb> want, string what)
        {
            for (var y = 5; y < 360; y += 37) for (var x = 5; x < 640; x += 41)
                    if (want(x, y, was[x, y]) is var w && Check.Far(f[x, y], w) > 0.02) Check.That(false, $"{what} w {x},{y}: {f[x, y]} zamiast {w}");
        }
        Rgb Masked(Rgb c, double k) => whole.Apply(c * (1 - k) + spot.Apply(c) * k);
        Same(Frame(karta, With(c => c with { Grade = all with { Masks = [mask] } }), 1.2), (x, y, c) => Masked(c, mask.Weight((x + 0.5) / 640, (y + 0.5) / 360, 640, 360)), "owal");
        var line = Mask.Fresh(false) with { Angle = 40, Invert = true, Grade = inside };
        Same(Frame(karta, With(c => c with { Grade = all with { Masks = [line] } }), 1.2), (x, y, c) => Masked(c, line.Weight((x + 0.5) / 640, (y + 0.5) / 360, 640, 360)), "gradient");
        var end = new Grade { Exposure = 1, Contrast = -0.2 };
        var half = new Grader(Grade.Mix(all, end, 0.4));
        Same(Frame(karta, With(c => c with { Grade = all, GradeEnd = end }), 1.2), (_, _, c) => half.Apply(c), "zmiana koloru");
        var split = With(c => c with { Grade = all, GradeEnd = end }).Do(Cut.Split, 2);
        Check.That(split.Clips[0].GradeEnd == split.Clips[1].Grade && Far(Frame(karta, split, 1.2), Frame(karta, With(c => c with { Grade = all, GradeEnd = end }), 1.2)) < 0.004, "zmiana koloru po podziale");
        foreach (var s in Style.Built)
        {
            var worn = Frame(karta, With(c => c with { Worn = new(s) }), 1.2);
            Check.That(Far(worn, was) > 0.01 && (!s.Grey || worn[200, 200] is var g && Check.Same(g.R, g.B, 0.06)), "styl " + s.Name);
        }
        foreach (var x in Effects.All)
            foreach (var t in new[] { 1.2, 1.5 })
            {
                var seen = Frame(karta, With(c => c with { Worn = new(new Style("u", "u", new()) { Effects = x.Set(new(), 1) }) }), t);
                // Light at the edges comes and goes, so it may be missing in one of the two moments.
                if (x.Key is not ("leak" or "dust") || t > 1.3) Check.That(Far(seen, Frame(karta, m, t)) > (x.Key is "dust" ? 0.00003 : 0.0008), $"nie widać: {x.Title} {Far(seen, Frame(karta, m, t))}");
            }

        // Every effect is seen in its own clip and moment only, and the same moment always looks the same.
        foreach (var k in Enum.GetValues<Trik>())
        {
            // They need a person, see OsobaTest.
            if (Trick.Personal(k)) continue;
            var x = new Trick(k, 0.8) { Hits = Trick.Timed(k) && k != Trik.Strobe ? [1.17] : [] };
            var q = With(c => c with { Tricks = [x] });
            Check.That(q.Clips[0].TricksValid, "zasady: " + x.Title);
            var now = Frame(karta, q, 1.2);
            if (k == Trik.Push) now = Frame(karta, q, 1.5);
            var plain = k == Trik.Push ? Frame(karta, m, 1.5) : was;
            Check.That(Far(now, plain) > 0.004, $"nie widać: {x.Title} {Far(now, plain)}");
            Check.That(Far(Frame(karta, q, 4.5), late) == 0, "drugie ujęcie bez zmian: " + x.Title);
            if (x.Hits.Count > 0) Check.That(Far(Frame(karta, q, 1), Frame(karta, m, 1)) < 0.002, "za wcześnie: " + x.Title);
            if (x.Hits.Count > 0 && k != Trik.Push) Check.That(Far(Frame(karta, q, 2.5), Frame(karta, m, 2.5)) < 0.004, "nie znika: " + x.Title);
            if (k != Trik.Push) Check.That(Far(Frame(karta, q, 1.2), now) == 0, "powtarzalne: " + x.Title);
            if (Environment.GetEnvironmentVariable("ZMORA_OBRAZY") is { } shots) Write(Path.Combine(shots, Trick.Keys[(int)k] + ".ppm"), now);
        }
        var twice = System.Text.RegularExpressions.Regex.Matches(Karta.Shaders, @"^\s*(?:static )?(?:void|bool|float\d?(?:x\d)?) (\w+)\(", System.Text.RegularExpressions.RegexOptions.Multiline).GroupBy(f => f.Groups[1].Value).Where(g => g.Count() > 1).Select(g => g.Key).ToList();
        Check.That(twice.Count == 0, "dwa shadery o jednej nazwie: " + string.Join(", ", twice));
        // Small pictures of every effect and style on offer, and the numbers of the scopes.
        using (var small = new Miniatury())
        {
            var got = new System.Collections.Concurrent.ConcurrentDictionary<object, Miniatury.Small>();
            Probka[] wanted = [.. Enum.GetValues<Trik>().Select(k => Probka.Still(a, k)), .. Style.Built.Select(s => Probka.Styled(a, s)), .. Probka.Moving(a, Trik.Snow), Probka.Styled(a, null)];
            using var last = new ManualResetEventSlim();
            small.Try(film, 1.2, wanted, 60, default, (k, p) => { got[k] = p; if (k is "") last.Set(); });
            Check.That(last.Wait(20000) && got.Count == wanted.Length, $"miniatury: {got.Count} z {wanted.Length}");
            var usual = got[""].Bgra;
            foreach (var (k, p) in got) Check.That(k is "" or Trik.Soft or Trik.Solo || p.Width == 106 && p.Bgra.Zip(usual).Average(v => Math.Abs(v.First - v.Second)) > 1, $"miniatura taka sama jak zwykły obraz: {k}");
        }
        var grey = new byte[Zakres.Wide * Zakres.High * 4];
        Array.Fill(grey, (byte)128);
        var scope = new Zakres(grey).Draw(true, 160, 100);
        Check.That(scope[(49 * 160 + 80) * 4] > 150 && scope[(20 * 160 + 80) * 4] < 40, "przebieg szarej klatki leży w połowie");
        // The echo: white turns black after 1.5 s and still shows a moment later, but not at the very start of a clip.
        var blink = Make("mig.mp4", "color=black:s=320x180:r=30:d=3", "-vf \"drawbox=x=0:y=0:w=320:h=180:color=white:t=fill:enable='lt(t,1.5)'\"");
        var trail = new Montage([new Clip(blink, new()) { Tricks = [new(Trik.Echo, 1)] }]);
        double Light(double t, Montage n) => Frame(karta, n, t, 320, 180)[160, 90].G;
        Check.That(Light(1.55, trail) > 0.1 && Light(2.5, trail) < 0.02 && Light(0.02, trail) > 0.95 && Light(1.55, new([trail.Clips[0].Part(1.52, 3)])) < 0.02 && Light(0.05, new([trail.Clips[0].Part(1.52, 3)])) < 0.02, $"echo {Light(1.55, trail)}");
        // Moments stay with the picture.
        var hit = a with { Tricks = [new(Trik.Flash, 1) { Hits = a.Pinned([1, 2]) }] };
        Check.That((hit with { Speed = 2, SpeedEnd = 2 }) is var quick && quick.Hits(quick.Tricks[0]) is [0.5, 1] && hit.Part(1.5, 3) is var rest && Near(rest.Hits(rest.Tricks[0]).Single(), 0.5) && Near(m.Replace(0, film, 0.5, 3.5, out _).Length, m.Length), "chwile efektów");
        Console.WriteLine("OK • kolor w miejscach i w czasie, style, 18 efektów, echo");
    }
    static void Write(string file, Rgb[,] f)
    {
        using var o = File.Create(file);
        o.Write(System.Text.Encoding.ASCII.GetBytes($"P6 {f.GetLength(0)} {f.GetLength(1)} 255\n"));
        for (var y = 0; y < f.GetLength(1); y++) for (var x = 0; x < f.GetLength(0); x++) o.Write([(byte)Math.Clamp(f[x, y].R * 255, 0, 255), (byte)Math.Clamp(f[x, y].G * 255, 0, 255), (byte)Math.Clamp(f[x, y].B * 255, 0, 255)]);
    }

    public static void Drawn()
    {
        try
        {
            using var karta = new Karta();
            // Red on the left half, green on the right. Then plain blue, and a film whose brightness counts its frames.
            var half = Make("pol.mp4", "color=red:s=640x360:r=30:d=4", "-vf \"drawbox=x=320:y=0:w=320:h=360:color=lime:t=fill\"");
            var blue = Make("niebieski.mp4", "color=blue:s=640x360:r=30:d=4");
            var grey = Make("szary.mp4", "color=gray:s=640x360:r=30:d=4");
            var count = Make("licznik.mp4", "color=black:s=320x180:r=30:d=4", "-vf \"geq=lum=16+N*2:cb=128:cr=128\"");
            string At(Rgb[,] f, double x, double y)
            {
                var c = f[(int)(x * f.GetLength(0)), (int)(y * f.GetLength(1))];
                char One(double v) => v > 0.9 ? '1' : v < 0.1 ? '0' : v is > 0.4 and < 0.6 ? '½' : '?';
                return $"{One(c.R)}{One(c.G)}{One(c.B)}";
            }
            void See(Montage m, double t, string what, params (double X, double Y, string Want)[] at)
            {
                var f = Frame(karta, m, t);
                foreach (var (x, y, want) in at) Check.That(At(f, x, y) == want, $"{what}: w {x},{y} jest {f[(int)(x * 640), (int)(y * 360)]} zamiast {want}");
            }
            Clip a = new(half, new()) { End = 2 }, b = new(blue, new()) { Start = 1, End = 3 };
            var m = new Montage([a, b]);
            See(m, 1, "zwykłe ujęcie", (0.25, 0.5, "100"), (0.75, 0.5, "010"));

            // Framing: twice as large, from the left. Then a move to the right.
            var slot = new Slot(Shape.Wide, null);
            See(m with { Clips = [a.With(slot, new Framing { Zoom = 2, X = 0 }), b] }, 1, "powiększenie", (0.1, 0.5, "100"), (0.95, 0.5, "100"));
            See(m with { Clips = [a.With(slot, new Framing { Zoom = 2, X = 0 }).WithEnd(slot, new Framing { Zoom = 2, X = 1 }), b] }, 1.96, "ruch kadru", (0.1, 0.5, "010"), (0.95, 0.5, "010"));
            var tall = m with { Shape = Shape.Tall };
            var whole = Frame(karta, tall with { Clips = [a.With(new Slot(Shape.Tall, null), new Framing { Fit = Fit.Whole }), b] }, 1, 360, 640);
            Check.That(At(whole, 0.5, 0.1) == "000" && At(whole, 0.1, 0.5) == "100" && At(Frame(karta, tall, 1, 360, 640), 0.1, 0.05) == "100", "cały obraz w pionie");

            // Placing.
            var turned = new Placing { Turn = 90 };
            See(m with { Clips = [a.With(slot, turned), b] }, 1, "obrót", (0.5, 0.1, "100"), (0.5, 0.9, "010"), (0.05, 0.5, "000"));
            See(m with { Clips = [a.With(slot, new Placing { Mirror = true }), b] }, 1, "odbicie", (0.25, 0.5, "010"), (0.75, 0.5, "100"));
            var over = m.AddOverlay(blue, 0, 1, 0.5, out var id);
            See(over.Change(id, l => l with { Clip = l.Clip.With(slot, Placing.Corner(true, true, 640, 360)) }), 1, "mały obraz", (0.85, 0.85, "001"), (0.25, 0.5, "100"), (0.99, 0.99, "010"));
            See(over.Change(id, l => l with { Clip = l.Clip.With(slot, new Placing { Opacity = 0.5 }) }), 1, "krycie", (0.25, 0.5, "½0½"));
            See(over, 1, "przebitka", (0.25, 0.5, "001"));
            See(over, 1.6, "za przebitką", (0.25, 0.5, "100"));

            // Panes, with a white line.
            var panes = m.Split([new(blue, new()), new(half, new())], Panes.Columns2, 0, out var first).Line(first, 20, true);
            See(panes, 1, "pola", (0.2, 0.5, "001"), (0.5, 0.5, "111"), (0.6, 0.5, "100"), (0.95, 0.5, "010"));

            // Bars.
            See(m.AddBars(0, out _), 1.5, "pasy", (0.25, 0.05, "000"), (0.25, 0.95, "000"), (0.25, 0.5, "100"));

            // Transitions: at both ends they are the clips themselves.
            foreach (var kind in Enum.GetValues<Pass>())
            {
                var j = m with { Clips = [a, b with { Join = new(kind, 1) }] };
                See(j, 1.4, kind + " przed", (0.1, 0.5, "100"), (0.9, 0.5, "010"));
                See(j, 2.6, kind + " po", (0.1, 0.5, "001"), (0.9, 0.5, "001"));
                var start = Frame(karta, j, 1.5);
                if (kind != Pass.Burn) Check.That(At(start, 0.2, 0.5) == "100", kind + ": początek przejścia " + start[128, 180]);
                var mid = Frame(karta, j, 2);
                if (kind == Pass.Dissolve) Check.That(At(mid, 0.2, 0.5) == "½0½", "środek przenikania " + mid[128, 180]);
                if (kind is Pass.Black or Pass.White) Check.That(At(mid, 0.2, 0.5) == (kind == Pass.Black ? "000" : "111"), $"{kind}: środek {mid[128, 180]}");
            }

            // Speed: the brightness tells which frame of the film it is.
            int Number(Montage x, double t) => (int)Math.Round(Frame(karta, x, t, 320, 180)[160, 90].G * 219 / 2);
            var fast = new Montage([new Clip(count, new()) with { Speed = 2, SpeedEnd = 2 }]);
            Check.That(Near(fast.Length, 2) && Number(fast, 0.5) == 30 && Number(fast, 1.5) == 90 && Number(new([new Clip(count, new()) with { Speed = 0.5, SpeedEnd = 0.5 }]), 3) == 45, $"klatki przy prędkości: {Number(fast, 0.5)} {Number(fast, 1.5)}");
            var curve = new Montage([new Clip(count, new()).With(Pace.Ready[0].Pace)]);
            for (var t = 0.1; t < curve.Length - 0.1; t += 0.2) Check.That(Math.Abs(Number(curve, t) - curve.Clips[0].Source(t) * 30) <= 1.1, $"krzywa w {t:0.0}: {Number(curve, t)} zamiast {curve.Clips[0].Source(t) * 30:0.0}");
            var smear = Frame(karta, new([new Clip(count, new()) with { Speed = 4, SpeedEnd = 4, Blend = 1 }]), 0.5, 320, 180)[160, 90].G * 219 / 2;
            Check.That(smear is > 60.7 and < 62.5, $"smuga z klatek 60–63: {smear:0.0}");

            // Finishing.
            Montage Grey(Grade g, Func<Clip, Clip>? f = null) => new([(f ?? (c => c))(new(grey, g))]);
            var plain = Frame(karta, Grey(new()), 1)[320, 180].G;
            var dark = Frame(karta, Grey(new() { Vignette = 1 }), 1);
            Check.That(Near(dark[320, 180].G, plain, 0.01) && dark[2, 2].G < plain * 0.35, $"winieta {dark[320, 180].G:0.00} {dark[2, 2].G:0.00}");
            double Spread(Rgb[,] f) { var all = f.Cast<Rgb>().Select(c => c.G).ToList(); var mean = all.Average(); return Math.Sqrt(all.Average(v => (v - mean) * (v - mean))); }
            Rgb[,] g1 = Frame(karta, Grey(new() { Grain = 1 }), 1), g2 = Frame(karta, Grey(new() { Grain = 1 }), 1), g3 = Frame(karta, Grey(new() { Grain = 1 }), 1 + 1.0 / 30);
            Check.That(Spread(g1) is > 0.02 and < 0.2 && g1.Cast<Rgb>().SequenceEqual(g2.Cast<Rgb>()) && !g1.Cast<Rgb>().SequenceEqual(g3.Cast<Rgb>()), $"ziarno {Spread(g1):0.000}");
            // An edge: sharpened it goes past both sides, rushed it melts away from the middle.
            var soft = Make("brzeg.mp4", "color=0x606060:s=640x360:r=30:d=2", "-vf \"drawbox=x=500:y=0:w=140:h=360:color=0xa0a0a0:t=fill,gblur=2\"");
            Rgb[,] Edge(Grade g, double rush = 0) => Frame(karta, new([new Clip(soft, g) with { Rush = rush, RushEnd = rush }]), 1);
            double Step(Rgb[,] f, int from, int to) => Enumerable.Range(from, to - from).Max(x => Math.Abs(f[x + 1, 180].G - f[x, 180].G));
            double usual = Step(Edge(new()), 480, 520);
            Check.That(Step(Edge(new() { Sharp = 1 }), 480, 520) > usual * 1.15 && Step(Edge(new(), 1), 480, 520) < usual * 0.6, $"wyostrzenie i pęd: {usual:0.000} {Step(Edge(new() { Sharp = 1 }), 480, 520):0.000} {Step(Edge(new(), 1), 480, 520):0.000}");
            Coloured(karta);
            Console.WriteLine("OK • rysowanie: kadr, transformacja, przebitki, pola, pasy, 8 przejść, prędkość, smuga, pęd, winieta, ziarno, wyostrzenie");
        }
        finally { try { Directory.Delete(dir, true); } catch (IOException) { } }
    }
}
