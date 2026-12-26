using System.Diagnostics;
using Zmora.Rdzen;

namespace Zmora.Testy;

/// Part of a film, settings of the file, HDR and the check before export, after HdrTest and KontrolaTest of the Mac.
static class EksportTest
{
    static readonly string dir = Directory.CreateTempSubdirectory("zmora-eksport-").FullName;
    static string At(string name) => Path.Combine(dir, name);
    static Media Film(string name, string args)
    {
        using (var p = Process.Start(new ProcessStartInfo("ffmpeg", $"-hide_banner -v error -y {args} \"{At(name)}\"") { UseShellExecute = false })!) { p.WaitForExit(); Check.That(p.ExitCode == 0, "ffmpeg: " + name); }
        return Nagranie.Probe(At(name));
    }
    /// Real numbers of a finished file in the middle, R'G'B' 0...1, read by another program.
    static Rgb Numbers(string path, double x, double t = 0.2)
    {
        var info = new ProcessStartInfo("ffmpeg", string.Create(System.Globalization.CultureInfo.InvariantCulture, $"-hide_banner -v error -ss {t} -i \"{path}\" -frames:v 1 -vf \"crop=16:16:iw*{x}-8:ih/2-8,format=yuv444p10le\" -f rawvideo -")) { UseShellExecute = false, RedirectStandardOutput = true };
        using var p = Process.Start(info)!;
        var all = new MemoryStream();
        p.StandardOutput.BaseStream.CopyTo(all);
        p.WaitForExit();
        var b = all.ToArray();
        double Code(int plane) => BitConverter.ToUInt16(b, (plane * 256 + 8 * 16 + 8) * 2);
        double y = (Code(0) - 64) / 876, cb = (Code(1) - 512) / 896, cr = (Code(2) - 512) / 896;
        return new(y + 1.4746 * cr, (y - 0.2627 * (y + 1.4746 * cr) - 0.0593 * (y + 1.8814 * cb)) / 0.678, y + 1.8814 * cb);
    }

    public static void Run()
    {
        try { Settings(); Piece(); Bright(); Checks(); }
        finally { Directory.Delete(dir, true); }
    }

    static void Settings()
    {
        Check.That(new Delivery(false, false).Rate(Shape.Wide, 30) == 20_000_000 && new Delivery(true, true).Rate(Shape.Wide, 60) == 60_000_000 && Delivery.Of(Preset.Instagram).Rate(Shape.Tall, 30) == 18_000_000, "ilość danych");
        Check.That(new Delivery(true, true) { Quality = Quality.Top }.Rate(Shape.Wide, 60) == 160_000_000 && new Delivery(false, true) { Quality = Quality.High }.Rate(Shape.Square, 30) == 14_175_000, "jakość");
        Check.That(!new Delivery(false, false) { Hdr = true, Deep = true }.Ten && !(Delivery.Of(Preset.Instagram) with { Hdr = true, Hevc = true }).Bright && new Delivery(false, true) { Hdr = true } is { Bright: true, Ten: true }, "kiedy HDR");
        var d = new Delivery(true, true) { Quality = Quality.High, Hdr = true, Even = false };
        Check.That(System.Text.Json.JsonSerializer.Deserialize<Delivery>(System.Text.Json.JsonSerializer.Serialize(d)) == d, "pamięć ustawień");
        var m = new Montage([new(new("x", 1920, 1080, 10, 30, 0, Transfer.Sdr, true, "h264", 0), new())]);
        Check.That(m.Part == null && (m with { Chosen = new(0, 10) }).Part == null && (m with { Chosen = new(4, 20) }).Part == new Fragment(4, 10) && (m with { Chosen = new(9.95, 20) }).Part == null, "fragment");
        Console.WriteLine("OK • ustawienia eksportu: jakość, Instagram, pamięć, fragment");
    }

    static void Piece()
    {
        // Brightness of a frame tells its number, and a beep begins at 1.5 s.
        var film = Film("kroki.mp4", "-f lavfi -i color=black:s=640x360:r=30:d=2,format=yuv420p,geq=lum='16+3*N':cb=128:cr=128 -f lavfi -i \"aevalsrc=0.2*sin(2000*PI*t)*gte(t\\,1.5):s=48000:d=2\" -c:v libx264 -crf 1 -colorspace bt709 -c:a aac");
        var m = new Montage([new(film, new()), new(film, new())]) with { Chosen = new(1.01, 2.5) };
        Eksport.Run(m, At("kawalek.mp4"), new(false, false) { Even = false });
        var back = Nagranie.Probe(At("kawalek.mp4"));
        double Step(double t) => (Numbers(back.Path, 0.5, t).G * 876 / 4) / 3;
        Check.That(Math.Abs(back.Duration - 1.5) < 0.05 && Math.Abs(Step(0) - 30) < 0.8 && Math.Abs(Step(0.99) - 0) < 0.8, $"fragment {back.Duration}: klatki {Step(0):0.0} i {Step(0.99):0.0}");
        var pcm = new float[Sciezka.Rate * 2 * 3 / 2];
        using (var s = new Sciezka(back, 0)) s.Read(pcm);
        Check.That(Math.Abs(Array.FindIndex(pcm, v => Math.Abs(v) > 0.03) / 96000.0 - 0.5) < 0.02, "dźwięk fragmentu");
        Console.WriteLine("OK • eksport fragmentu: klatki i dźwięk na swoich miejscach");
    }

    static void Bright()
    {
        // Grey steps with numbers of HLG, then the same as an ordinary film.
        const string bars = "-f lavfi -i color=black:s=640x360:r=30:d=0.6,format=yuv420p10le,geq=lum='64+876*(0.1+0.25*floor(X/160))':cb=512:cr=512,setparams=range=tv:";
        var hlg = Film("hlg.mov", $"{bars}color_primaries=bt2020:color_trc=arib-std-b67:colorspace=bt2020nc -c:v libx265 -x265-params log-level=error -crf 4 -tag:v hvc1");
        var plain = Film("zwykly.mov", $"{bars}color_primaries=bt709:color_trc=bt709:colorspace=bt709 -c:v libx265 -x265-params log-level=error -crf 4 -tag:v hvc1");
        Check.That(hlg.Transfer == Transfer.Hlg && plain.Transfer == Transfer.Sdr, "filmy do próby HDR");
        var d = new Delivery(false, true) { Hdr = true, Quality = Quality.Top };
        double[] Greys(Montage m, string name)
        {
            Eksport.Run(m, At(name), d);
            Check.That(Nagranie.Probe(At(name)) is { Transfer: Transfer.Hlg, Ten: true }, "opis pliku HDR");
            var all = Enumerable.Range(0, 4).Select(i => Numbers(At(name), 0.125 + 0.25 * i)).ToList();
            Check.That(all.All(c => Math.Abs(c.R - c.G) < 0.01 && Math.Abs(c.B - c.G) < 0.01), "szarość w HDR: " + string.Join(" ", all));
            return [.. all.Select(c => c.G)];
        }
        var same = Greys(new([new(hlg, new())]), "hdr.mov");
        Check.That(same.Select((v, i) => Math.Abs(v - 0.1 - 0.25 * i)).Max() < 0.01, "nagranie HDR bez zmian: " + string.Join(" ", same));
        // Windows alone has no encoder of 10 bits. Then the user is told what to choose, or an Intel card does it.
        Koder.ProcessorOnly = true;
        try { Check.That(Eksport.Run(new([new(hlg, new())]), At("bez.mov"), d) == "hevc_qsv", "koder 10 bitów"); }
        catch (Failure e) { Check.That(e.Message.Contains("H.264") && !File.Exists(At("bez.mov")), "odmowa HDR: " + e.Message); }
        finally { Koder.ProcessorOnly = false; }
        // √3·v·√paper up to half of HLG: an ordinary film keeps its steps below its white at 75%.
        var white = Greys(new([new(plain, new())]), "bialy.mov");
        Check.That(white[3] is > 0.66 and < 0.7 && white[0] is > 0.08 and < 0.095 && white[1] < white[2], "zwykły film w HDR: " + string.Join(" ", white));
        // A title is as white as an ordinary film, and a white join does not go over it.
        var m = new Montage([new(hlg, new() { Exposure = -8 })]).AddTitle("█████", 0.1, 0.5, out var id);
        m = m.Change(m.Titles[0] with { Look = TitleLook.Big, Place = TitlePlace.Middle, Soft = false, Size = 2 });
        Eksport.Run(m, At("napis.mov"), d);
        Check.That(Math.Abs(Numbers(At("napis.mov"), 0.5, 0.3).G - 0.75) < 0.02, "biały napis w HDR " + Numbers(At("napis.mov"), 0.5, 0.3));
        Console.WriteLine("OK • HDR: nagranie bez zmian, biel zwykłego filmu i napisu na 75%, jasna odmowa bez kodera");
    }

    static void Checks()
    {
        // Black from the third to the fourth second.
        var film = Film("ciemny.mp4", "-f lavfi -i color=gray:s=640x360:r=30:d=10,drawbox=c=black:t=fill:enable='between(n\\,90\\,119)' -f lavfi -i sine=440:r=48000:d=10 -c:v libx264 -pix_fmt yuv420p -c:a aac");
        var song = Film("muzyka.m4a", "-f lavfi -i sine=300:r=48000:d=8 -af volume=6 -c:a aac");
        Clip a = new(film, new()) { End = 2 }, b = new(film, new()) { Start = 5, End = 8, FadeOut = 0.5 };
        List<Flaw> See(Montage m, bool even = true) => Checkup.Run(m).Flaws(m, even);
        string Said(List<Flaw> f) => string.Join(" | ", f.Select(x => x.Text));
        var good = See(new([a, b]));
        Check.That(good.Count == 0, "dobry film: " + Said(good));
        var one = See(new([a with { End = 3 + 1 / 30.0 }, b]));
        Check.That(one is [{ Kind: FlawKind.Black, At: > 2.95 and < 3.05 }], "czarna klatka: " + Said(one));
        var part = See(new([a with { End = 4.5 }, b]));
        Check.That(part is [{ Kind: FlawKind.Black }] && part[0].Text.Contains("od 0:03,"), "czarny odcinek: " + Said(part));
        var meant = See(new([a, b with { Join = new(Pass.Black, 0.6) }]));
        Check.That(meant.Count == 0, "przejście przez czerń: " + Said(meant));
        var end = See(new([a, b with { FadeOut = 0 }]));
        Check.That(end is [{ Kind: FlawKind.Cut }] && end[0].Text.Contains("na końcu"), "urwany koniec: " + Said(end));
        var m = (new Montage([a, b]) with { Library = [film], Music = [song] }).AddMusic(song, 0, out var id);
        Montage Tuned(double fade) => m.Change(id, l => l with { Clip = l.Clip with { End = 3, FadeOut = fade } });
        var stop = See(Tuned(0));
        Check.That(stop is [{ Kind: FlawKind.Cut, At: > 0.9 and < 1.1 }] && stop[0].Text.StartsWith("Muzyka"), "urwana muzyka: " + Said(stop));
        Check.That(See(Tuned(1)).Count == 0, "wyciszona muzyka");
        var loud = Tuned(1) with { Clips = [a with { Volume = 2 }, b with { Volume = 2 }] };
        loud = loud with { Layers = [.. Enumerable.Range(0, 6).Select(k => loud.Layers[0] with { Id = Guid.NewGuid(), At = 0.13 * k, Clip = loud.Layers[0].Clip with { Id = Guid.NewGuid(), Volume = 2 } })] };
        Check.That(See(loud, false).Any(f => f.Kind == FlawKind.Loud) && See(loud).All(f => f.Kind != FlawKind.Loud), "przesterowanie: " + Said(See(loud, false)));

        // Sharpness against the size of the file, a lost file, a title under the buttons.
        var tall = Checkup.Quick(new Montage([a]) with { Shape = Shape.Tall }, false);
        Check.That(tall is [{ Kind: FlawKind.Small }] && tall[0].Text.Contains("5,3×"), "powiększenie: " + Said(tall));
        var big = new Media(film.Path, 1920, 1080, 10, 30, 0, Transfer.Sdr, true, "h264", 0);
        Check.That(Checkup.Quick(new([new(big, new())]), false).Count == 0 && Checkup.Quick(new([new(big, new())]), true) is [{ Kind: FlawKind.Small }], "1080p i 4K");
        var lost = Checkup.Quick(new([new(big, new() { LutPath = "/nie/ma.cube" })]), false);
        Check.That(lost is [{ Kind: FlawKind.Missing }] && lost[0].Text.Contains("ma.cube") && !lost[0].Text.Contains("/nie"), "brak pliku: " + Said(lost));
        Check.That(!Checkup.Covered(new("Góry", default)) && Checkup.Covered(new("Bardzo długi napis, który zajmuje całą szerokość ekranu telefonu od brzegu do brzegu", default)), "napis pod przyciskami");
        var hour = Checkup.Moments(new([.. Enumerable.Range(0, 100).Select(_ => new Clip(new("a", 1920, 1080, 36, 30, 0, Transfer.Sdr, true, "h264", 0), new()))]));
        Check.That(hour.Count < 460 && hour[^1] < 3600 && hour.Zip(hour.Skip(1)).All(p => p.First < p.Second), "liczba klatek " + hour.Count);
        Console.WriteLine("OK • kontrola filmu: czarne klatki, urwany i przesterowany dźwięk, powiększenie, brak pliku, napis pod przyciskami");
    }
}
