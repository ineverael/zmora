using System.Globalization;
using System.Text;
using Zmora.Rdzen;

namespace Zmora.Testy;

static class Check
{
    public static void That(bool ok, string what)
    {
        if (ok) return;
        Console.WriteLine("BŁĄD: " + what);
        Environment.Exit(1);
    }
    public static bool Same(double a, double b, double e = 0.0001) => Math.Abs(a - b) < e;
    public static double Far(Rgb a, Rgb b) => Math.Max(Math.Abs(a.R - b.R), Math.Max(Math.Abs(a.G - b.G), Math.Abs(a.B - b.B)));
}

/// The same expectations as in Testy/KolorTest.swift and DlogTest.swift.
static class KolorTest
{
    public static void Run()
    {
        Rgb grey = Rgb.All(0.4), skin = new(0.75, 0.55, 0.45);
        static Rgb G(Grade g, Rgb c) => new Grader(g).Apply(c);
        static double V(Grade g, double v) => G(g, Rgb.All(v)).R;

        Check.That(Check.Far(G(new(), skin), skin) < 1e-9 && new Grader(new()).Empty, "neutralna korekcja");
        Check.That(Check.Same(Math.Pow(V(new() { Exposure = 1 }, 0.4), 2.4), 2 * Math.Pow(0.4, 2.4), 1e-6), "ekspozycja o 1 EV");
        var warm = G(new() { Temperature = 0.5 }, grey);
        Check.That(warm.R > 0.4 && warm.B < 0.4 && G(new() { Tint = 0.5 }, grey).G < 0.4, "balans bieli");
        var c = new Grade { Contrast = 0.5 };
        Check.That(V(c, 0.7) > 0.7 && V(c, 0.2) < 0.2 && Check.Same(V(c, 0.435), 0.435), "kontrast");
        var sh = new Grade { Shadows = 1 };
        var hi = new Grade { Highlights = -1 };
        Check.That(V(sh, 0.15) > 0.2 && Check.Same(V(sh, 0.95), 0.95, 0.001) && V(hi, 0.9) < 0.75 && Check.Same(V(hi, 0.3), 0.3, 0.001), "cienie i światła");
        var flat = G(new() { Saturation = -1 }, skin);
        Check.That(Check.Same(flat.R, flat.G) && Check.Same(flat.R, skin.Luma), "nasycenie");
        foreach (var x in new[] { -1.0, 1 })
            foreach (var g in new[] { new Grade { Shadows = x }, new() { Highlights = x }, new() { Contrast = x }, new() { Shadows = x, Highlights = -x } })
                for (int i = 1; i <= 200; i++)
                    Check.That(V(g, i / 200.0) >= V(g, (i - 1) / 200.0) - 1e-9, $"odwrócone tony {g} {i}");

        // Wheels, curves and families of colours.
        var red = G(new() { Lift = new(0.4, 0, 0) }, Rgb.All(0.1));
        Check.That(red.R > 0.15 && red.B < 0.1 && V(new() { Lift = new(0, 0, 0.4) }, 1) == 1 && V(new() { Gain = new(0, 0, 0.2) }, 0.5) == 0.55 && Check.Same(V(new() { Gamma = new(0, 0, 0.5) }, 0.25), Math.Pow(0.25, Math.Pow(2, -0.5))), $"koła {red}");
        var curve = new Grade { Master = [new(0, 0), new(0.25, 0.1), new(0.75, 0.9), new(1, 1)], Red = [new(0, 0), new(1, 0.5)] };
        Check.That(Check.Same(G(curve, Rgb.All(0.25)).G, 0.1, 0.001) && Check.Same(G(curve, Rgb.All(0.25)).R, 0.05, 0.001) && Enumerable.Range(1, 100).All(i => G(curve, Rgb.All(i / 100.0)).G >= G(curve, Rgb.All((i - 1) / 100.0)).G), "krzywe");
        Rgb sky = new(0.35, 0.55, 0.85);
        var deep = new Grade { Bands = Bands.Set([], 5, x => x with { Saturation = 0.4 }) };
        Check.That(G(deep, sky) is var s1 && s1.B - s1.R > 0.6 && Check.Same(s1.Luma, sky.Luma, 0.002) && Check.Far(G(deep, skin), skin) < 0.002 && Check.Far(G(deep, grey), grey) < 1e-9 && Bands.Set(deep.Bands, 5, _ => default).Count == 0, $"barwy {G(deep, sky)}");
        Check.That(new Grade { Bands = [.. new Band[8]], Master = [] } != new Grade() && new Grade { Master = [new(0, 0)] } == new Grade { Master = [new(0, 0)] }, "porównanie korekcji");

        // Masks: full inside, half on the edge of the transition, nothing far away.
        var m = Mask.Fresh(true) with { Width = 0.5, Height = 0.5, Soft = 1 };
        Check.That(m.Weight(0.5, 0.5, 1600, 900) == 1 && m.Weight(0.9, 0.5, 1600, 900) == 0 && Check.Same(m.Weight(0.625, 0.5, 1600, 900), 0.5) && (m with { Invert = true }).Weight(0.5, 0.5, 1600, 900) == 0 && Check.Same(Mask.Fresh(false).Weight(0.2, 0.45, 1600, 900), 0.5) && Mask.Fresh(false).Weight(0.2, 0.1, 1600, 900) == 1, "maski");

        // Colour in time.
        Grade first = new() { Exposure = -1, Master = [new(0, 0), new(0.5, 0.3), new(1, 1)], Masks = [Mask.Fresh(true) with { Angle = 170 }] }, to = new() { Exposure = 1, Bands = deep.Bands, Masks = [Mask.Fresh(true) with { Angle = -170, X = 1 }] };
        var mid = Grade.Mix(first, to, 0.5);
        Check.That(first.Matches(to) && mid.Exposure == 0 && mid.Bands[5].Saturation == 0.2 && Math.Abs(mid.Masks[0].Angle) == 180 && mid.Masks[0].X == 0.75 && Check.Same(mid.Master[1].Y, 0.4) && mid.Valid && Grade.Mix(first, to, 1) == to, "kolor w połowie drogi");
        Check.That(to.Following(first with { Masks = [] }, first).Masks.Count == 0 && to.Following(first with { Masks = first.Masks.Add(Mask.Fresh(false)) }, first) is { Masks.Count: 2, Exposure: 1 } && !first.Matches(to with { Masks = [] }), "drugi koniec idzie za pierwszym");

        // A style over a correction, and its strength.
        var dyed = new Grader(new() { Exposure = 0.3 }, Transfer.Sdr, new(new() { Contrast = 0.3 }, true, 1)).Apply(skin);
        Check.That(Check.Same(dyed.R, dyed.B) && new Grader(new(), Transfer.Sdr, new(new() { Exposure = 1 }, false, 0.5)).Apply(grey) is var halfway && Check.Same(halfway.R, (0.4 + V(new() { Exposure = 1 }, 0.4)) / 2) && Style.Built.Count == 6 && Style.Built.All(x => x.Valid && x.Grade != new Grade()), "styl");

        // Red and blue swapped.
        var text = new StringBuilder("TITLE \"zamiana\"\n# komentarz\nLUT_3D_SIZE 17\nDOMAIN_MIN 0 0 0\nDOMAIN_MAX 1 1 1\n");
        for (var b = 0; b < 17; b++) for (var g = 0; g < 17; g++) for (var r = 0; r < 17; r++)
                    text.Append(CultureInfo.InvariantCulture, $"{b / 16.0} {g / 16.0} {r / 16.0}\n");
        var swap = new Lut(text.ToString());
        Check.That(Check.Far(G(new() { Lut = swap }, skin), new(0.45, 0.55, 0.75)) < 0.001 && Check.Same(G(new() { Lut = swap, LutAmount = 0.5 }, skin).R, 0.6, 0.001), "LUT");
        foreach (var bad in new[] { "LUT_1D_SIZE 2\n0 0 0\n1 1 1", "LUT_3D_SIZE 2\n0 0 0", "śmieci", "" })
        {
            var refused = false;
            try { _ = new Lut(bad); } catch (Failure) { refused = true; }
            Check.That(refused, "zły LUT przyjęty: " + bad);
        }

        // Versions of a clip's colour: saved, replaced under the same name, put on without losing the present one.
        var kept = new Clip(new("x.mp4", 1920, 1080, 10, 30, 0, Transfer.Sdr, true, "h264", 0), new() { Exposure = 0.5 }).KeepLook(" ciepła ");
        Check.That(kept.Version == 0 && (kept with { Grade = new() { Exposure = 1 } }).KeepLook("CIEPŁA").Looks is { Count: 1 } one && one[0].From.Exposure == 1, "zapis wersji koloru");
        var worn = (kept with { Grade = new() { Contrast = 0.2 } }).Wear(0);
        Check.That(worn.Version == 0 && worn.Grade.Exposure == 0.5 && worn.Looks.Count == 2 && worn.Looks[1] is { Name: "Poprzednia", From.Contrast: 0.2 } && worn.LooksValid, "założenie wersji koloru");
        byte[] Grey(params int[] all) => [.. Enumerable.Range(0, 400).SelectMany(i => Enumerable.Repeat((byte)all[i % all.Length], 4))];
        Check.That(Flat.Log([Grey(60, 100, 150, 190)]) && !Flat.Log([Grey(0, 100, 150, 255)]) && !Flat.Log([]), "rozpoznanie nagrania log");
        var place = Path.Combine(Path.GetTempPath(), "zmora-luty-" + Guid.NewGuid());
        Directory.CreateDirectory(place);
        File.WriteAllText(Path.Combine(place, "zamiana.cube"), text.ToString());
        var stored = LutShelf.Keep(Path.Combine(place, "zamiana.cube"), Path.Combine(place, "luty"));
        List<string> known = [];
        Check.That(LutShelf.Title(stored.Path) == "zamiana" && LutShelf.Keep(Path.Combine(place, "zamiana.cube"), Path.Combine(place, "luty")).Path == stored.Path
            && LutShelf.Of(Montage.Empty, [stored], known) is [{ Label: "L1" }] && LutShelf.Of(Montage.Empty, [stored], known)[0].Label == "L1", "półka z LUT");
        Directory.Delete(place, true);

        // Code values of 18% grey published by Apple and DJI land at 0.42 on an ordinary screen.
        Check.That(Check.Same(V(new() { Profile = Profile.AppleLog }, 0.4883), 0.42, 0.01), "Apple Log: szarość 18%");
        Check.That(Check.Same(V(new() { Profile = Profile.DLog }, 0.3988), 0.42, 0.01), "D-Log: szarość 18%");
        var hlg = new Grader(new(), Transfer.Hlg);
        Check.That(!hlg.Empty && Check.Far(hlg.Apply(Rgb.All(0.5)), Rgb.All(0.3835)) < 0.002 && Check.Same(hlg.Apply(Rgb.All(1)).G, 1, 0.002), "HLG na zwykłym ekranie");

        // An HDR film: ordinary white at 75%, an HDR recording untouched, a tiny correction changes only a tiny bit, light of a log recording above white.
        Rgb H(Grade g, Rgb c, Transfer t, Route r, bool worked = false) => new Grader(g, t, null, r, worked).Apply(c);
        Check.That(Check.Far(H(new(), Rgb.All(1), Transfer.Sdr, Route.White), Rgb.All(0.75)) < 1e-6 && Check.Far(H(new(), Rgb.All(0), Transfer.Sdr, Route.White), Rgb.All(0)) < 1e-6, "biel w HDR");
        Rgb[] colours = [Rgb.All(0.1), Rgb.All(0.38), Rgb.All(0.75), Rgb.All(0.95), new(0.7, 0.3, 0.25), new(0.3, 0.7, 0.35), new(0.25, 0.3, 0.7), new(0.6, 0.5, 0.4)];
        foreach (var q in colours)
        {
            Check.That(H(new(), q, Transfer.Hlg, Route.Hlg) == q && Check.Far(H(new() { Contrast = 0.004 }, q, Transfer.Hlg, Route.Hlg), q) < 0.03, $"HDR bez zmian {q}");
            Check.That(H(new() { Saturation = -1 }, q, Transfer.Hlg, Route.Hlg) is var mono && (q.R != q.B || Math.Abs(mono.R - mono.B) < 0.03), $"HDR bez nasycenia {mono}");
        }
        foreach (var (light, code) in new[] { (0.18, 0.4883), (0.18, 0.3988) })
            Check.That(Check.Same(H(new() { Profile = code > 0.45 ? Profile.AppleLog : Profile.DLog }, Rgb.All(code), Transfer.Sdr, Route.Scene).G, Light.Glow(light), 0.01), "szarość log w HDR");
        Check.That(H(new() { Profile = Profile.AppleLog }, Rgb.All(0.95), Transfer.Sdr, Route.Scene).G is > 0.85 and < 1, "światła log w HDR");
        // With a mask the result outside it is the same.
        Grade log = new() { Profile = Profile.AppleLog, Exposure = 0.5, Contrast = 0.2 };
        foreach (var v in new[] { 0.3, 0.5, 0.7 })
            Check.That(Check.Far(H(log, Rgb.All(v), Transfer.Sdr, Route.Scene), H(log.Closing, H(log.Opening, Rgb.All(v), Transfer.Sdr, Route.Scene), Transfer.Sdr, Route.Scene, true)) < 0.002, "log z maską w HDR");
        Console.WriteLine("OK • kolor: korekcja, LUT, profile log, HLG, film HDR");
    }
}
