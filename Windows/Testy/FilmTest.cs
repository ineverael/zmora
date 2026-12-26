using System.Diagnostics;
using Vortice.Direct3D11;
using Vortice.DXGI;
using Zmora.Rdzen;

namespace Zmora.Testy;

/// Real files through the real path. Films are made with ffmpeg.exe, which only these tests need.
static class FilmTest
{
    static readonly string dir = Directory.CreateTempSubdirectory("zmora-test-").FullName;
    static string At(string name) => Path.Combine(dir, name);

    static void Make(string name, string args)
    {
        using var p = Process.Start(new ProcessStartInfo("ffmpeg", $"-hide_banner -v error -y {args} \"{At(name)}\"") { UseShellExecute = false })!;
        p.WaitForExit();
        Check.That(p.ExitCode == 0, "ffmpeg nie zrobił pliku " + name);
    }

    /// Colours at given places (0...1) of a finished picture.
    static Rgb[] Look(Karta k, Picture? p, Media m, Grade g, params (double X, double Y)[] at)
    {
        const int w = 960, h = 540;
        using var t = k.Device.CreateTexture2D(new Texture2DDescription(Format.R32G32B32A32_Float, w, h, 1, 1, BindFlags.RenderTarget));
        using var view = k.Device.CreateRenderTargetView(t);
        using var back = k.Device.CreateTexture2D(new Texture2DDescription(Format.R32G32B32A32_Float, w, h, 1, 1, BindFlags.None, ResourceUsage.Staging, CpuAccessFlags.Read));
        var grader = new Grader(g, m.Transfer);
        using var cube = grader.Empty ? null : k.Cube(grader.Cube());
        k.Draw(p, m, cube, view, w, h);
        k.Context.CopyResource(back, t);
        var map = k.Context.Map(back, 0);
        var all = at.Select(a =>
        {
            var c = new float[4];
            System.Runtime.InteropServices.Marshal.Copy(map.DataPointer + (int)(a.Y * h) * (int)map.RowPitch + (int)(a.X * w) * 16, c, 0, 4);
            return new Rgb(c[0], c[1], c[2]);
        }).ToArray();
        k.Context.Unmap(back, 0);
        return all;
    }

    static Rgb First(Karta k, string path, double t, Grade g)
    {
        using var f = new Nagranie(k, path);
        f.Seek(t);
        using var p = f.Next();
        return Look(k, p, f.Media, g, (0.5, 0.5))[0];
    }

    public static void Run()
    {
        try
        {
            using var karta = new Karta();
            Console.WriteLine("Karta: " + karta.Name);
            Colours(karta);
            Moments(karta);
            Finished(karta);
            Pieces(karta);
            Sounds();
            Words(karta);
            ProjektTest.Files(dir, At("a.mp4"));
            Playing();
            Speed(karta);
        }
        finally { Directory.Delete(dir, true); }
    }

    static void Colours(Karta karta)
    {
        const string tags = "-colorspace bt709 -color_primaries bt709 -color_trc bt709 -color_range tv";
        const string patch = "-f lavfi -i color=0xBF8C73:s=1920x1080:r=30:d=0.5,format=gbrp,scale=out_color_matrix=bt709:out_range=tv";
        Rgb skin = new(0xBF / 255.0, 0x8C / 255.0, 0x73 / 255.0);
        var look = new Grade { Exposure = 0.4, Temperature = 0.3, Contrast = 0.2, Highlights = -0.4, Shadows = 0.3, Saturation = 0.25 };
        // H.264 and HEVC go through the card, ProRes and 4:2:2 through the processor.
        foreach (var (name, args, card) in new[]
                 {
                     ("h264.mp4", "-c:v libx264 -crf 5 -pix_fmt yuv420p", true), ("hevc10.mp4", "-c:v libx265 -crf 5 -pix_fmt yuv420p10le -x265-params log-level=error", true),
                     ("prores.mov", "-c:v prores_ks -profile:v 3 -pix_fmt yuv422p10le", false)
                 })
        {
            Make(name, $"{patch} {args} {tags}");
            using var f = new Nagranie(karta, At(name));
            using var p = f.Next();
            Check.That(f.OnCard == card, $"{name}: dekoder {(card ? "nie jest" : "jest")} na karcie");
            var plain = Look(karta, p, f.Media, new(), (0.5, 0.5))[0];
            Check.That(Check.Far(plain, skin) < 0.012, $"{name}: kolor {plain} zamiast {skin}");
            var graded = Look(karta, p, f.Media, look, (0.5, 0.5))[0];
            Check.That(Check.Far(graded, new Grader(look).Apply(plain)) < 0.008, $"{name}: korekcja na karcie {graded}");
        }
        // A turned film: red was on top, so after a quarter clockwise it is on the right.
        Make("prosto.mp4", $"-f lavfi -i color=red:s=640x360:r=30:d=0.5 -vf drawbox=y=ih/2:h=ih/2:color=blue:t=fill,format=yuv420p -c:v libx264");
        Make("obrot.mp4", $"-display_rotation -90 -i \"{At("prosto.mp4")}\" -c copy");
        using (var f = new Nagranie(karta, At("obrot.mp4")))
        using (var p = f.Next())
        {
            Check.That(f.Media is { Turn: 90, Width: 360, Height: 640 }, $"obrót {f.Media}");
            var c = Look(karta, p, f.Media, new(), (0.45, 0.5), (0.55, 0.5), (0.1, 0.5));
            Check.That(c[1].R > 0.8 && c[0].B > 0.8 && c[2] == Rgb.All(0), "obrócony film: " + string.Join(" ", c));
        }
        Console.WriteLine("OK • obraz: H.264, HEVC 10-bit, ProRes, korekcja na karcie, obrót");
    }

    // Brightness of the whole frame tells its number: 60 frames, each brighter by 3.
    const string Steps = "-f lavfi -i color=black:s=640x360:r=30:d=2,format=yuv420p,geq=lum='16+3*N':cb=128:cr=128";
    static double Number(Rgb c) => c.G * 219 / 3;

    static void Moments(Karta karta)
    {
        Make("kroki.mp4", $"{Steps} -c:v libx264 -crf 1 -g 60 -bf 3 -colorspace bt709");
        foreach (var n in new[] { 0, 1, 17, 44, 59 })
        {
            var seen = Number(First(karta, At("kroki.mp4"), n / 30.0 + 0.001, new()));
            Check.That(Math.Abs(seen - n) < 0.4, $"przewinięcie do klatki {n}, widać {seen:0.0}");
        }
        // Close to every key frame, which is decoded before it is seen.
        Make("gesto.mp4", $"{Steps} -c:v libx264 -crf 1 -g 15 -bf 6 -b_strategy 0 -sc_threshold 0 -colorspace bt709");
        for (var n = 0; n < 60; n++)
        {
            var seen = Number(First(karta, At("gesto.mp4"), n / 30.0 + 0.001, new()));
            Check.That(Math.Abs(seen - n) < 0.4, $"klatka {n} przy kluczowej, widać {seen:0.0}");
        }
        Check.That(Math.Abs(Number(First(karta, At("kroki.mp4"), 2, new())) - 59) < 0.4, "koniec filmu");
        Console.WriteLine("OK • przewijanie co do klatki");
    }

    static void Finished(Karta karta)
    {
        // A beep in the second half of every film, exactly from frame 30.
        Make("a.mp4", $"{Steps} -f lavfi -i \"aevalsrc=0.2*sin(2000*PI*t)*gte(t\\,1):s=44100:d=2\" -c:v libx264 -crf 1 -colorspace bt709 -c:a aac");
        Make("cisza.mp4", $"{Steps} -c:v libx264 -crf 1 -colorspace bt709");
        Clip a = new(Nagranie.Probe(At("a.mp4")), new()), b = new(Nagranie.Probe(At("cisza.mp4")), new() { Saturation = -1 });
        var m = new Montage([b, a, b]);
        foreach (var (d, way) in new[] { (new Delivery(false, false), 0), (new(true, true), 0), (new(false, false), 1), (new(false, true), 1), (new(false, false), 2), (new(false, true), 2) })
        {
            (Koder.WindowsOnly, Koder.ProcessorOnly) = (way == 1, way == 2);
            var path = At($"gotowy-{d.Hevc}.mp4");
            var name = Eksport.Run(m, path, d);
            var back = Nagranie.Probe(path);
            if (way == 2) Check.That(name == (d.Hevc ? "libkvazaar" : "h264_mf"), "koder na procesor: " + name);
            Check.That(back.HasAudio && Math.Abs(back.Duration - 6) < 0.05 && back.Fps is > 29.9 and < 30.1, $"plik {back}");
            foreach (var n in new[] { 0, 45, 60, 75, 119, 121, 179 })
            {
                var seen = Number(First(karta, path, n / 30.0 + 0.001, new()));
                Check.That(Math.Abs(seen - n % 60) < 1.2, $"{name}: w klatce {n} widać {seen:0.0}");
            }
            // The beep has to start with frame 90 and end with the second film.
            var pcm = new float[6 * Sciezka.Rate * 2];
            using (var s = new Sciezka(back, 0)) s.Read(pcm);
            int first = Array.FindIndex(pcm, v => Math.Abs(v) > 0.03) / 2, last = Array.FindLastIndex(pcm, v => Math.Abs(v) > 0.03) / 2;
            Check.That(Math.Abs(first / 48000.0 - 3) < 0.02 && Math.Abs(last / 48000.0 - 4) < 0.03, $"{name}: dźwięk od {first / 48000.0:0.000} do {last / 48000.0:0.000} s");
            Console.WriteLine($"OK • eksport {name}{(way == 2 ? " (procesor)" : "")}: {back.Width} × {back.Height}, klatki i dźwięk na swoich miejscach");
        }
        Koder.ProcessorOnly = false;
        var refused = false;
        try { Eksport.Run(m, At("a.mp4"), new(false, false)); } catch (Failure) { refused = true; }
        Check.That(refused, "eksport na oryginał");
        using var stop = new CancellationTokenSource();
        var broken = false;
        try { Eksport.Run(m, At("przerwany.mp4"), new(false, false), v => { if (v > 0.3) stop.Cancel(); }, stop.Token); } catch (OperationCanceledException) { broken = true; }
        Check.That(broken && !File.Exists(At("przerwany.mp4")) && Directory.GetFiles(dir, "niepelne-*").Length == 0, "przerwany eksport zostawił plik");
        Console.WriteLine("OK • oryginał chroniony, przerwany eksport nic nie zostawia");
    }

    /// Which picture of its film is seen in every frame of a montage made of parts.
    static void Pieces(Karta karta)
    {
        Clip a = new(Nagranie.Probe(At("a.mp4")), new());
        // Frames 0-14, 15-29 going straight on, 45-59 and 6-20 of the same film.
        var m = new Montage([.. new[] { a with { End = 0.5 }, a with { Start = 0.5, End = 1, Grade = new() { Exposure = 0.0001 } }, a with { Start = 1.5 }, a with { Start = 0.2, End = 0.7 } }.Select(c => c with { Id = Guid.NewGuid() })]);
        int Wanted(int n) => n < 30 ? n : n < 45 ? n + 15 : n - 39;
        Eksport.Run(m, At("czesci.mp4"), new(false, false));
        using (var f = new Nagranie(karta, At("czesci.mp4")))
            for (var n = 0; n < 60; n++)
            {
                using var p = f.Next();
                Check.That(p != null, $"części: brak klatki {n}");
                var seen = Number(Look(karta, p, f.Media, new(), (0.5, 0.5))[0]);
                Check.That(Math.Abs(seen - Wanted(n)) < 1.2, $"części: w klatce {n} widać {seen:0.0} zamiast {Wanted(n)}");
            }
        // The beep sounds from 1 s of the film, so only in the third part.
        var pcm = new float[2 * Sciezka.Rate * 2];
        using (var s = new Miks(m, 0)) s.Read(pcm);
        int first = Array.FindIndex(pcm, v => Math.Abs(v) > 0.03) / 2, last = Array.FindLastIndex(pcm, v => Math.Abs(v) > 0.03) / 2;
        Check.That(Math.Abs(first / 48000.0 - 1) < 0.005 && Math.Abs(last / 48000.0 - 1.5) < 0.005, $"części: dźwięk od {first / 48000.0:0.000} do {last / 48000.0:0.000} s");
        // A split alone must not be heard.
        float[] whole = new float[pcm.Length], split = new float[pcm.Length];
        using (var s = new Miks(new([a]), 0)) s.Read(whole);
        using (var s = new Miks(new Montage([a]).Do(Cut.Split, 1.3), 0)) s.Read(split);
        Check.That(whole.SequenceEqual(split), "podział słychać");
        Console.WriteLine("OK • części filmu: każda klatka i dźwięk na swoim miejscu");
    }

    /// Volume, fades and sounds under the clips, measured as the loudness at given moments.
    static void Sounds()
    {
        Make("ton.m4a", "-f lavfi -i aevalsrc=0.5*sin(880*PI*t):s=44100:d=4 -c:a aac");
        Make("okladka.mp3", $"-i \"{At("ton.m4a")}\" -i \"{At("kroki.mp4")}\" -map 0:a -map 1:v -frames:v 1 -c:v mjpeg -disposition:v attached_pic -c:a libmp3lame");
        Media tone = Nagranie.Probe(At("ton.m4a")), film = Nagranie.Probe(At("cisza.mp4"));
        Check.That(tone is { HasPicture: false, HasAudio: true } && Math.Abs(tone.Duration - 4) < 0.1 && !Nagranie.Probe(At("okladka.mp3")).HasPicture, $"plik z dźwiękiem {tone}");
        var m = Montage.Empty.Import([film, tone]);
        Check.That(m.Library.Count == 1 && m.Music.Count == 1 && m is { Suit: false, Shape: Shape.Wide, Fps: 30 }, "biblioteka");
        m = m.Insert(film, 0, 2, 0).Insert(film, 0, 2, 1).AddMusic(tone, 1, out var id);
        static double Loud(Montage m, double t, bool final = false)
        {
            var b = new float[960 * 2];
            using var s = new Miks(m, t, final);
            s.Read(b);
            return b.Max(v => Math.Abs(v));
        }
        void Heard(Montage x, double t, double want, string what, bool final = false) { var v = Loud(x, t, final); Check.That(Math.Abs(v - want) < 0.02, $"{what}: w {t} s słychać {v:0.000} zamiast {want:0.000}"); }
        Montage With(Func<Clip, Clip> f) => m.Change(id, l => l with { Clip = f(l.Clip) });
        Heard(m, 0.5, 0, "przed muzyką"); Heard(m, 1.5, 0.5, "muzyka"); Heard(m, 3.9, 0.5, "koniec muzyki"); Heard(m, 4.1, 0, "za filmem");
        Heard(With(c => c with { Volume = 0.4 }), 2, 0.2, "głośność"); Heard(With(c => c with { Volume = 2 }), 2, 1, "głośność 200%"); Heard(With(c => c with { Muted = true }), 2, 0, "wyciszenie");
        Heard(m.ChangeRow(true, 0, l => l with { Off = true }), 2, 0, "wyłączona ścieżka");
        // The film ends while the music lasts, so the fade ends with the film.
        var fades = With(c => c with { FadeIn = 1, FadeOut = 1 });
        Heard(fades, 1.49, 0.25, "narastanie"); Heard(fades, 2.5, 0.5, "między"); Heard(fades, 3.49, 0.26, "zanikanie");
        var guide = m.Change(id, l => l with { Guide = true });
        Heard(guide, 2, 0.5, "tylko do montażu"); Heard(guide, 2, 0, "tylko do montażu w pliku", true);
        // The clip's own sound: the beep sounds from 1 s of the film.
        var beep = new Montage([new(Nagranie.Probe(At("a.mp4")), new())]);
        Heard(beep, 1.5, 0.2, "ujęcie"); Heard(beep with { Silent = true }, 1.5, 0, "wyłączony dźwięk ujęć");
        var apart = beep.DetachSound(0, out var own);
        Heard(apart, 1.5, 0.2, "odłączony dźwięk"); Heard(apart.RemoveLayer(own), 1.5, 0, "usunięty odłączony dźwięk");
        // Speed changes the length, not the pitch: 440 Hz stays 440 Hz, evenly loud, and what is heard keeps to the picture.
        (double Pitch, double Low, double High) Pitch(Montage x, double t, double length)
        {
            var b = new float[(int)(length * Sciezka.Rate) * 2];
            using var s = new Miks(x, t);
            s.Read(b);
            var up = Enumerable.Range(1, b.Length / 2 - 1).Count(i => b[2 * i - 2] < 0 && b[2 * i] >= 0);
            var peaks = b.Chunk(960).Select(c => c.Max(Math.Abs)).ToList();
            return (up / length, peaks.Min(), peaks.Max());
        }
        foreach (var pace in new Pace[] { new((0, 2), (1, 2)), new((0, 0.5), (1, 0.5)), new((0, 0.6), (1, 4)), new((0, 8), (1, 8)) })
        {
            var x = m.Change(id, l => l with { At = 0, Clip = l.Clip.With(pace) });
            var h = Pitch(x, 0.05, Math.Min(3.9, x.LayerOf(id)!.Clip.Length) - 0.15);
            Check.That(Math.Abs(h.Pitch - 440) < 6 && h.Low > 0.45 && h.High < 0.56, $"dźwięk przy prędkości {pace.Points[0].Speed}–{pace.Points[^1].Speed}: {h}");
        }
        foreach (var k in new[] { 2, 0.5 }) { var x = beep.Speed(beep.Clips[0].Id, new((0, k), (1, k))); Check.That(Loud(x, 0.94 / k) < 0.05 && Loud(x, 1.06 / k) > 0.15, $"dźwięk rozjechał się z obrazem przy {k}×: {Loud(x, 0.94 / k):0.00} {Loud(x, 1.06 / k):0.00}"); }
        // Transitions: two sounds cross, and through black both are gone for a moment.
        Make("ton-film.mp4", $"-f lavfi -i color=gray:s=320x180:r=30:d=4 -i \"{At("ton.m4a")}\" -c:v libx264 -c:a copy -shortest");
        var sung = Nagranie.Probe(At("ton-film.mp4"));
        var voices = new Montage([new(sung, new()) { End = 2 }, new(sung, new()) { Start = 2, End = 4, Join = new(Pass.Dissolve, 1) }]);
        Heard(voices, 1.2, 0.5, "przed przenikaniem"); Heard(voices, 3, 0.5, "po przenikaniu"); Check.That(Loud(voices, 1.98) is > 0.3 and < 0.75, $"przenikanie dźwięku {Loud(voices, 1.98)}");
        Heard(voices with { Clips = [voices.Clips[0], voices.Clips[1] with { Join = new(Pass.Black, 1) }] }, 1.99, 0.01, "dźwięk przez czerń");
        // An overlay is heard when its own sound is switched on.
        var laid = voices with { Silent = true };
        laid = laid.AddOverlay(sung, 0, 1, 1, out var top);
        Heard(laid, 1.5, 0, "wyciszona przebitka"); Heard(laid.Change(top, l => l with { Clip = l.Clip with { Muted = false } }), 1.5, 0.5, "dźwięk przebitki");
        // A missing song leaves the rest in peace while editing, but the finished film must not go without it.
        var lost = beep.AddMusic(tone with { Path = At("nie-ma.m4a") }, 0, out _);
        Heard(lost, 1.5, 0.2, "brak utworu");
        var told = false;
        try { Loud(lost, 1.5, true); } catch (Failure) { told = true; }
        Check.That(told, "eksport bez utworu nic nie powiedział");
        Eksport.Run(fades, At("muzyka.mp4"), new(false, false) { Even = false });
        var pcm = new float[4 * Sciezka.Rate * 2];
        using (var s = new Sciezka(Nagranie.Probe(At("muzyka.mp4")), 0)) s.Read(pcm);
        double Top(double t) => pcm.AsSpan((int)(t * Sciezka.Rate) * 2, 1920).ToArray().Max(v => Math.Abs(v));
        Check.That(Top(0.5) < 0.01 && Math.Abs(Top(1.49) - 0.25) < 0.03 && Math.Abs(Top(2.5) - 0.5) < 0.03 && Top(3.95) < 0.05, $"muzyka w pliku: {Top(0.5):0.00} {Top(1.49):0.00} {Top(2.5):0.00} {Top(3.95):0.00}");
        Console.WriteLine("OK • dźwięk: muzyka, głośność, narastanie, zanikanie, wyciszanie, odłączanie, okładka w MP3");
    }

    /// Titles stand where they should, in every shape, and fade.
    static void Words(Karta karta)
    {
        using var words = new Pismo(karta);
        // Which part of the frame is touched by a white title over black.
        (double Top, double Bottom, double Left, double Right, double Light) See(Title t, int w, int h, double now = 1)
        {
            var m = new Montage([new(Nagranie.Probe(At("a.mp4")), new())]);
            m = m with { Titles = [t with { Pin = new(m.Clips[0].Id, 0) }] };
            using var texture = karta.Device.CreateTexture2D(new Texture2DDescription(Format.B8G8R8A8_UNorm, (uint)w, (uint)h, 1, 1, BindFlags.RenderTarget));
            using var view = karta.Device.CreateRenderTargetView(texture);
            using var back = karta.Device.CreateTexture2D(new Texture2DDescription(Format.B8G8R8A8_UNorm, (uint)w, (uint)h, 1, 1, BindFlags.None, ResourceUsage.Staging, CpuAccessFlags.Read));
            karta.Context.ClearRenderTargetView(view, new Vortice.Mathematics.Color4(0, 0, 0, 1));
            words.Draw(m, now, view, w, h);
            karta.Context.CopyResource(back, texture);
            var map = karta.Context.Map(back, 0);
            var row = new byte[w * 4];
            double top = h, bottom = 0, left = w, right = 0, light = 0;
            for (var y = 0; y < h; y++)
            {
                System.Runtime.InteropServices.Marshal.Copy(map.DataPointer + y * (int)map.RowPitch, row, 0, row.Length);
                for (var x = 0; x < w; x++)
                {
                    light = Math.Max(light, row[x * 4 + 1] / 255.0);
                    if (row[x * 4 + 1] < 100) continue;
                    (top, bottom, left, right) = (Math.Min(top, y), Math.Max(bottom, y), Math.Min(left, x), Math.Max(right, x));
                }
            }
            karta.Context.Unmap(back, 0);
            return (top / h, bottom / h, left / w, right / w, light);
        }
        var t = new Title("Szczyt o świcie", default) { Soft = false };
        foreach (var (w, h) in new[] { (1920, 1080), (1080, 1920), (640, 360) })
        {
            var tall = h > w;
            var low = See(t, w, h);
            Check.That(low.Light > 0.98 && low.Bottom < (tall ? 0.81 : 0.93) && low.Top > (tall ? 0.72 : 0.8) && Math.Abs(low.Left + low.Right - 1) < 0.02 && low.Left > 0.1, $"napis na dole {w}×{h}: {low}");
            var high = See(t with { Place = TitlePlace.Top }, w, h);
            Check.That(high.Top > (tall ? 0.13 : 0.075) && high.Bottom < 0.25, $"napis na górze {w}×{h}: {high}");
            var mid = See(t with { Place = TitlePlace.Middle, Look = TitleLook.Box }, w, h);
            Check.That(Math.Abs(mid.Top + mid.Bottom - 1) < 0.05, $"napis na środku {w}×{h}: {mid}");
        }
        double Wide((double, double, double Left, double Right, double) x) => x.Right - x.Left;
        Check.That(Wide(See(t with { Look = TitleLook.Big }, 1920, 1080)) / Wide(See(t, 1920, 1080)) is > 1.9 and < 2.1, "duży napis nie jest dwa razy większy");
        var much = See(t with { Text = string.Join(" ", Enumerable.Repeat("Najdłuższynapisświata", 14)), Size = 2 }, 1920, 1080);
        Check.That(much.Left > 0.07 && much.Right < 0.93 && much.Bottom - much.Top < 0.62, $"długi napis wychodzi poza kadr: {much}");
        // Three seconds, but the film is two seconds long.
        var soft = t with { Soft = true };
        Check.That(See(soft, 640, 360, 0.05).Light is > 0.2 and < 0.35 && See(soft, 640, 360, 1.95).Light is > 0.15 and < 0.25 && See(soft, 640, 360, 1).Light > 0.98, $"łagodne wejście: {See(soft, 640, 360, 0.05).Light:0.00} {See(soft, 640, 360, 1.95).Light:0.00}");
        // In the finished file it is seen only when its time comes.
        Clip c = new(Nagranie.Probe(At("cisza.mp4")), new() { Exposure = -10 });
        var film = new Montage([c]).AddTitle("ZMORA", 1, 0.5, out var id);
        film = film.Change(film.Titles[0] with { Look = TitleLook.Big, Place = TitlePlace.Middle, Size = 2, Soft = false });
        Eksport.Run(film, At("napis.mp4"), new(false, false));
        double Bright(double at)
        {
            using var f = new Nagranie(karta, At("napis.mp4"));
            f.Seek(at);
            using var p = f.Next();
            return Look(karta, p, f.Media, new(), [.. Enumerable.Range(0, 300).Select(i => (0.2 + i * 0.002, 0.5))]).Max(x => x.G);
        }
        Check.That(Bright(0.9) < 0.1 && Bright(1.02) > 0.9 && Bright(1.45) > 0.9 && Bright(1.55) < 0.1, $"napis w pliku: {Bright(0.9):0.00} {Bright(1.02):0.00} {Bright(1.45):0.00} {Bright(1.55):0.00}");
        Console.WriteLine("OK • napisy: miejsce, wielkość, długi tekst, łagodne wejście, gotowy plik");
    }

    static void Playing()
    {
        Clip a = new(Nagranie.Probe(At("a.mp4")), new()), lost = a with { Media = a.Media with { Path = At("nie-ma.mp4") } };
        using var player = new Odtwarzacz();
        // Every clip of a montage has its own number. Without sound: nobody wants to hear the test tone.
        static Montage Of(params Clip[] all) => new([.. all.Select(c => c with { Id = Guid.NewGuid(), Volume = 0 })]);
        var told = "";
        player.Problem += t => told = t;
        void Wait(Func<bool> ready, double seconds, string what)
        {
            var w = Stopwatch.StartNew();
            while (!ready()) { Check.That(w.Elapsed.TotalSeconds < seconds, what + $", {player.Position:0.00} s, {player.Stats}"); Thread.Sleep(5); }
        }
        player.Load(Of(a, a), 0);
        Thread.Sleep(600);
        player.Play();
        // A sleeping sound card needs up to a second to wake.
        Wait(() => player.Position > 0.5, 4, "odtwarzanie nie ruszyło");
        var watch = Stopwatch.StartNew();
        Wait(() => player.Position > 3, 5, "odtwarzanie przez cięcie");
        Check.That(watch.Elapsed.TotalSeconds is > 2.3 and < 2.7, $"tempo odtwarzania {watch.Elapsed.TotalSeconds:0.00} s");
        Wait(() => !player.Playing, 3, "koniec filmu nie zatrzymał odtwarzania");
        var s = player.Stats;
        Check.That(told == "" && s.Shown + s.Lost is > 115 and <= 121 && s.Lost < 12, $"klatki {s} {told}");
        // Parts of one film: straight on, back and forth.
        player.Load(Of(a with { End = 0.8 }, a with { Start = 0.8 }, a with { Start = 0.3, End = 1.2 }, a with { Start = 1, End = 1.8 }, a with { End = 0.5 }), 0);
        Thread.Sleep(600);
        player.Play();
        Wait(() => player.Position > 0.2, 4, "części nie ruszyły");
        Wait(() => !player.Playing, 6, "części nie doszły do końca");
        var parts = player.Stats;
        Check.That(told == "" && parts.Shown + parts.Lost is > 118 and <= 128 && parts.Lost < 6, $"klatki części {parts} {told}");
        // Dragging an edge loads a new montage with every move of the mouse.
        for (var i = 0; i < 60; i++) { player.Load(Of(a, a).Trim(0, true, i / 40.0), 0); Thread.Sleep(8); }
        Wait(() => player.Position == 0 && player.Stats.Shown > 0, 2, "przeciąganie brzegu");
        // A film that has disappeared is reported, and the rest still plays.
        player.Load(Of(a, lost), 2.5);
        Wait(() => told.Contains("nie-ma"), 3, "brak filmu bez komunikatu");
        player.Seek(0);
        player.Play();
        Wait(() => player.Stats.Shown > 20, 3, "po błędzie podgląd nie wrócił");
        Console.WriteLine($"OK • odtwarzanie: tempo, cięcie, koniec, brakujący film (zgubione {s.Lost}), części jednego filmu (zgubione {parts.Lost})");
    }

    static void Speed(Karta karta)
    {
        // Noise makes the file as heavy as a real recording.
        Make("4k60.mp4", "-f lavfi -i testsrc2=s=3840x2160:r=60:d=5,noise=alls=12:allf=t,format=p010le -c:v hevc_nvenc -b:v 100M -g 60 -tag:v hvc1");
        var look = new Grade { Exposure = 0.4, Contrast = 0.2, Saturation = 0.25 };
        using var film = new Nagranie(karta, At("4k60.mp4"));
        using var target = karta.Device.CreateTexture2D(new Texture2DDescription(Format.B8G8R8A8_UNorm, 1920, 1080, 1, 1, BindFlags.RenderTarget));
        using var view = karta.Device.CreateRenderTargetView(target);
        using var back = karta.Device.CreateTexture2D(new Texture2DDescription(Format.B8G8R8A8_UNorm, 1920, 1080, 1, 1, BindFlags.None, ResourceUsage.Staging, CpuAccessFlags.Read));
        using var cube = karta.Cube(new Grader(look).Cube());
        var watch = Stopwatch.StartNew();
        var n = 0;
        while (film.Next() is { } p)
        {
            using (p) karta.Draw(p, film.Media, cube, view, 1920, 1080);
            // Waits for the card, otherwise only the orders would be measured.
            karta.Context.CopyResource(back, target);
            karta.Context.Map(back, 0);
            karta.Context.Unmap(back, 0);
            n++;
        }
        Console.WriteLine($"Odczyt i obraz 4K HEVC 10-bit 100 Mb/s: {n / watch.Elapsed.TotalSeconds:0} kl./s ({n} klatek)");
        watch.Restart();
        var bake = new Grader(look).Cube();
        Console.WriteLine($"Nowa korekcja: {watch.Elapsed.TotalMilliseconds:0} ms");
        watch.Restart();
        var name = Eksport.Run(new([new(film.Media, look)]), At("szybki.mp4"), new(true, true));
        Console.WriteLine($"Eksport 4K60 HEVC ({name}): {n / watch.Elapsed.TotalSeconds:0} kl./s");
    }
}
