using System.Globalization;
using System.Numerics;

namespace Zmora.Rdzen;

// The formulas are those of Zrodla/Rdzen/Kolor.swift and Profile.swift. A change here needs the same change there.

public readonly record struct Rgb(double R, double G, double B)
{
    public static Rgb All(double v) => new(v, v, v);
    public static Rgb operator +(Rgb a, Rgb b) => new(a.R + b.R, a.G + b.G, a.B + b.B);
    public static Rgb operator *(Rgb a, Rgb b) => new(a.R * b.R, a.G * b.G, a.B * b.B);
    public static Rgb operator *(Rgb a, double k) => new(a.R * k, a.G * k, a.B * k);
    public Rgb Each(Func<double, double> f) => new(f(R), f(G), f(B));
    public Rgb Clamped() => new(Math.Clamp(R, 0, 1), Math.Clamp(G, 0, 1), Math.Clamp(B, 0, 1));
    public double Luma => 0.2126 * R + 0.7152 * G + 0.0722 * B;
}

/// Correction of one clip. The default value changes nothing.
public sealed partial record Grade
{
    public double Exposure { get; init; }       // stops
    public double Temperature { get; init; }    // the rest: -1...1
    public double Tint { get; init; }
    public double Contrast { get; init; }
    public double Highlights { get; init; }
    public double Shadows { get; init; }
    public double Saturation { get; init; }
    // Finish of the visible picture. A positive vignette darkens the edges, a negative one lightens them.
    public double Vignette { get; init; }
    public double VignetteSize { get; init; } = 0.5;
    public double Grain { get; init; }
    public double GrainSize { get; init; } = 0.3;
    public double Sharp { get; init; }
    public Lut? Lut { get; init; }
    public double LutAmount { get; init; } = 1;
    public Profile Profile { get; init; }
    /// The table as the project file names it. It stays there also when the file itself is missing here.
    public string? LutPath { get; init; }
    // Wheels, curves (red, green and blue after the common one) and families of colours, none or all eight.
    public Wheel Lift { get; init; }
    public Wheel Gamma { get; init; }
    public Wheel Gain { get; init; }
    public Many<Dot> Master { get; init; }
    public Many<Dot> Red { get; init; }
    public Many<Dot> Green { get; init; }
    public Many<Dot> Blue { get; init; }
    public Many<Band> Bands { get; init; }
    /// The maker's table for a log recording, in place of a profile and also before every correction.
    public Lut? InputLut { get; init; }
    public string? InputLutPath { get; init; }
    /// Corrections of chosen places, before the correction of the whole picture.
    public Many<Mask> Masks { get; init; }
}

public enum Profile { None, AppleLog, AppleLog2, DLog }

/// What the numbers in the file mean when no log profile is chosen.
public enum Transfer { Sdr, Hlg, Pq }

/// What a picture is in an HDR film: an HDR recording, an ordinary one, or a log one already turned into HLG. Plain: an ordinary film.
public enum Route { Plain, Hlg, White, Scene }

/// Three columns, as in the Swift version.
public readonly record struct Matrix3(Rgb X, Rgb Y, Rgb Z)
{
    public static readonly Matrix3 Identity = new(new(1, 0, 0), new(0, 1, 0), new(0, 0, 1));
    public static Rgb operator *(Matrix3 m, Rgb v) => m.X * v.R + m.Y * v.G + m.Z * v.B;
    public static Matrix3 operator *(Matrix3 a, Matrix3 b) => new(a * b.X, a * b.Y, a * b.Z);
    public Matrix3 Inverse()
    {
        static Rgb Cross(Rgb a, Rgb b) => new(a.G * b.B - a.B * b.G, a.B * b.R - a.R * b.B, a.R * b.G - a.G * b.R);
        Rgb a = Cross(Y, Z), b = Cross(Z, X), c = Cross(X, Y);
        var k = 1 / (X.R * a.R + X.G * a.G + X.B * a.B);
        return new(new Rgb(a.R, b.R, c.R) * k, new Rgb(a.G, b.G, c.G) * k, new Rgb(a.B, b.B, c.B) * k);
    }
}

public static class Light
{
    static Matrix3 Primaries((double, double) r, (double, double) g, (double, double) b)
    {
        static Rgb Xyz((double x, double y) p) => new(p.x / p.y, 1, (1 - p.x - p.y) / p.y);
        var m = new Matrix3(Xyz(r), Xyz(g), Xyz(b));
        var s = m.Inverse() * Xyz((0.3127, 0.3290));
        return new(m.X * s.R, m.Y * s.G, m.Z * s.B);
    }
    static readonly Matrix3 Wide = Primaries((0.708, 0.292), (0.170, 0.797), (0.131, 0.046));   // Rec.2020
    static readonly Matrix3 Narrow = Primaries((0.64, 0.33), (0.30, 0.60), (0.15, 0.06));       // Rec.709
    static readonly Matrix3 ToNarrow = Narrow.Inverse() * Wide, ToWide = Wide.Inverse() * Narrow;
    static readonly Matrix3 Wide2 = Wide.Inverse() * Primaries((0.725, 0.301), (0.221, 0.814), (0.068, -0.076));
    static readonly Matrix3 Gamut = Wide.Inverse() * Primaries((0.71, 0.31), (0.21, 0.88), (0.09, -0.08));

    static double Hlg(double e)
    {
        var x = Math.Max(0, e);
        return x <= 1.0 / 12 ? Math.Sqrt(3 * x) : 0.17883277 * Math.Log(12 * x - 0.28466892) + 0.55991073;
    }
    static double FromHlg(double h)
    {
        var x = Math.Max(0, h);
        return x <= 0.5 ? x * x / 3 : (Math.Exp((x - 0.55991073) / 0.17883277) + 0.28466892) / 12;
    }
    // shortcut: PQ is taken as a 1000-nit HLG picture, channel by channel. Replace it when somebody compares it with the original.
    static double FromPq(double v)
    {
        var p = Math.Pow(Math.Clamp(v, 0, 1), 1 / 78.84375);
        var nits = 10000 * Math.Pow(Math.Max(0, p - 0.8359375) / (18.8515625 - 18.6875 * p), 1 / 0.1593017578125);
        return Math.Pow(Math.Min(1, nits / 1000), 1 / 1.2);
    }
    // How macOS shows HLG on an ordinary screen, measured with grey steps.
    static readonly double[] Steps = [0, 0.095, 0.191, 0.274, 0.348, 0.419, 0.512, 0.635, 0.792, 1];
    static double Shown(double v)
    {
        var x = Math.Clamp(v, 0, 1) * 9;
        var i = Math.Min(8, (int)x);
        return Steps[i] + (Steps[i + 1] - Steps[i]) * (x - i);
    }
    /// An HDR recording as a picture for an ordinary screen.
    public static Rgb ToSdr(Rgb c, Transfer t) =>
        (ToNarrow * c.Each(t == Transfer.Hlg ? FromHlg : FromPq)).Each(e => Shown(Hlg(e)));

    static double Decode(double c, Profile p)
    {
        if (p == Profile.DLog) return c <= 0.14 ? (c - 0.0929) / 6.025 : (Math.Pow(10, 3.89616 * c - 2.27752) - 0.0108) / 0.9892;
        const double low = -0.05641088, edge = 0.01, sharp = 47.28711236;
        if (c >= sharp * (edge - low) * (edge - low)) return Math.Pow(2, (c - 0.69336945) / 0.08550479) - 0.00964052;
        return c > 0 ? Math.Sqrt(c / sharp) + low : low;
    }
    // Light of the scene for an ordinary screen: 18% grey lands at 0.42, light 12 times stronger than white at 1.
    static double Screen(double r)
    {
        var x = Math.Pow(Math.Max(0, r), 0.8);
        return Math.Min(1, 1.0523 * x / (x + 0.3818));
    }
    static Rgb Lit(Rgb c, Profile p, Rgb gains) => ToNarrow * (p switch { Profile.AppleLog2 => Wide2, Profile.DLog => Gamut, _ => Matrix3.Identity } * c.Each(v => Decode(v, p))) * gains;
    /// Exposure and white balance of a log recording work on its light, so highlights come back.
    public static Rgb Develop(Rgb c, Profile p, Rgb gains) => Lit(c, p, gains).Each(Screen);

    // MARK: an HDR film. Its numbers are HLG in Rec.2020. The formulas are those of Profile.swift.

    /// White of an ordinary film lies at 75% of HLG, so highlights have room above it.
    public const double White = 0.75;
    static readonly double Paper = FromHlg(White);
    static double Scene(double s) => Math.Clamp(s, 0, 0.9999) is var x ? Math.Pow(0.3818 * x / (1.0523 - x), 1.25) : 0;
    // The same light in HLG. Up to white exactly, above it the brightest places bend gently.
    const double Bend = 0.615;
    static readonly double Far = Math.Log(12);
    internal static double Glow(double r) => r <= 1 ? Hlg(r * Paper) : White + 0.25 * (1 - Math.Exp(-Bend * Math.Min(Far, Math.Log(r)))) / (1 - Math.Exp(-Bend * Far));
    static double Unglow(double h) => h <= White ? FromHlg(h) / Paper : Math.Exp(-Math.Log(1 - Math.Min(1, (h - White) / 0.25) * (1 - Math.Exp(-Bend * Far))) / Bend);
    static Rgb Bright(Rgb c) => c.Each(v => Math.Max(0, v));

    public static Rgb ToHdr(Rgb c) => (ToWide * c.Each(v => v * v * Paper)).Each(Hlg);
    public static Rgb PqToHdr(Rgb c) => c.Each(v => Hlg(FromPq(v)));
    public static Rgb DevelopHdr(Rgb c, Profile p, Rgb gains) => Bright(ToWide * Lit(c, p, gains)).Each(Glow);

    /// An HDR film is corrected through the picture seen in the preview. What has no place in that picture is kept beside it.
    public static Rgb Through(Rgb h, Route route, Func<Rgb, Rgb> grade)
    {
        double View(double e) => route switch { Route.Hlg => Shown(Hlg(e)), Route.White => Math.Sqrt(e / Paper), _ => Screen(Unglow(Hlg(e))) };
        double Back(double s) => route switch { Route.Hlg => FromHlg(Unshown(s)), Route.White => s * s * Paper, _ => FromHlg(Glow(Scene(s))) };
        Rgb e = h.Each(FromHlg), n = Bright(ToNarrow * e), rest = e + ToWide * n * -1, now = grade(n.Each(View)).Each(Back);
        var k = Math.Min(4, (now.R + now.G + now.B) / Math.Max(1e-6, n.R + n.G + n.B));
        return (ToWide * now + rest * k).Each(Hlg).Clamped();
    }
    static double Unshown(double s)
    {
        var i = Array.FindIndex(Steps, 1, x => x >= s);
        return i < 0 ? 1 : (i - 1 + Math.Max(0, s - Steps[i - 1]) / (Steps[i] - Steps[i - 1])) / 9;
    }
}

public sealed class Lut
{
    readonly int size;
    readonly Rgb low, high;
    readonly Vector3[] values;
    public string Name { get; }
    public string Path { get; private init; } = "";

    static readonly Dictionary<string, (DateTime Written, Lut Lut)> known = new(StringComparer.OrdinalIgnoreCase);
    /// The same table for the same file, so corrections that use it compare as equal.
    public static Lut Load(string path)
    {
        var written = File.GetLastWriteTimeUtc(path);
        lock (known)
        {
            if (known.TryGetValue(path, out var there) && there.Written == written) return there.Lut;
            var lut = new Lut(File.ReadAllText(path), System.IO.Path.GetFileNameWithoutExtension(path)) { Path = path };
            known[path] = (written, lut);
            return lut;
        }
    }

    public Lut(string text, string name = "")
    {
        Name = name;
        low = Rgb.All(0); high = Rgb.All(1);
        var all = new List<Vector3>();
        foreach (var raw in text.Split('\n', '\r'))
        {
            var line = raw.Trim();
            if (line.Length == 0 || line[0] == '#' || line.StartsWith("TITLE")) continue;
            var w = line.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
            if (w[0] == "LUT_1D_SIZE") throw new Failure(Tr("To jest LUT 1D. Zmora obsługuje pliki .cube 3D."));
            if (w[0] == "LUT_3D_SIZE" && w.Length == 2)
            {
                if (!int.TryParse(w[1], out size) || size is < 2 or > 129) throw new Failure(Tr("Nieobsługiwany rozmiar LUT."));
                continue;
            }
            var n = new double[3];
            var numbers = w.Length >= 3;
            for (var i = 0; i < 3 && numbers; i++)
                numbers = double.TryParse(w[w.Length - 3 + i], NumberStyles.Float, CultureInfo.InvariantCulture, out n[i]) && double.IsFinite(n[i]);
            if (numbers && w[0] == "DOMAIN_MIN") low = new(n[0], n[1], n[2]);
            else if (numbers && w[0] == "DOMAIN_MAX") high = new(n[0], n[1], n[2]);
            else if (numbers && w.Length == 3) all.Add(new((float)n[0], (float)n[1], (float)n[2]));
            else if (!char.IsLetter(w[0][0])) throw new Failure(Tr("Uszkodzony plik LUT."));
        }
        if (size < 2 || all.Count != size * size * size || high.R <= low.R || high.G <= low.G || high.B <= low.B) throw new Failure(Tr("Plik LUT jest niepełny."));
        values = [.. all];
    }

    public Rgb Apply(Rgb c)
    {
        double Place(double v, double a, double b) => Math.Clamp((v - a) / (b - a), 0, 1) * (size - 1);
        double x = Place(c.R, low.R, high.R), y = Place(c.G, low.G, high.G), z = Place(c.B, low.B, high.B);
        int i = (int)x, j = (int)y, k = (int)z;
        Vector3 At(int a, int b, int d) => values[Math.Min(size - 1, i + a) + size * (Math.Min(size - 1, j + b) + size * Math.Min(size - 1, k + d))];
        Vector3 Row(int b, int d) => Vector3.Lerp(At(0, b, d), At(1, b, d), (float)(x - i));
        Vector3 Plane(int d) => Vector3.Lerp(Row(0, d), Row(1, d), (float)(y - j));
        var v = Vector3.Lerp(Plane(0), Plane(1), (float)(z - k));
        return new(v.X, v.Y, v.Z);
    }
}

/// Every operation maps one colour to another, so the whole grade bakes into a single cube.
public sealed class Grader
{
    public const int Size = 64;
    readonly Grade g;
    readonly Transfer transfer;
    readonly Route route;
    readonly bool worked, bare;
    readonly Rgb light, gains, lift, power, top;
    readonly Curve master, red, green, blue;
    readonly Dye? dye;
    readonly Grader? after;     // a style, made of another correction of the same kind

    /// worked: the numbers are already those of the HDR film.
    public Grader(Grade grade, Transfer transfer = Transfer.Sdr, Dye? dye = null, Route route = Route.Plain, bool worked = false)
    {
        g = grade;
        (this.route, this.worked, bare) = (route, worked, dye == null && g.Closing.Plain == new Grade());
        this.dye = dye;
        if (dye != null) after = new(dye.Grade);
        this.transfer = transfer;
        light = new Rgb(Math.Pow(2, g.Temperature * 0.5), Math.Pow(2, -g.Tint * 0.4), Math.Pow(2, -g.Temperature * 0.5)) * Math.Pow(2, g.Exposure);
        // Rec.709 display gamma 2.4: a gain in light is a gain in code values.
        gains = g.Profile == Profile.None ? light.Each(v => Math.Pow(v, 1 / 2.4)) : Rgb.All(1);
        lift = g.Lift.Rgb * 0.25;
        power = g.Gamma.Rgb.Each(v => Math.Pow(2, -v));
        top = g.Gain.Rgb.Each(v => 1 + v * 0.5);
        (master, red, green, blue) = (new(g.Master), new(g.Red), new(g.Green), new(g.Blue));
    }

    /// Nothing to do, so the picture may skip the cube.
    public bool Empty => new Paint(g, transfer, dye, route, worked).Empty;

    public Rgb Apply(Rgb c)
    {
        if (route != Route.Plain) return Hdr(c);
        if (g.InputLutPath != null || g.InputLut != null) c = g.InputLut?.Apply(c.Clamped()).Clamped() ?? c;
        else if (g.Profile != Profile.None) c = Light.Develop(c, g.Profile, light);
        else if (transfer != Transfer.Sdr) c = Light.ToSdr(c, transfer);
        return Correct(c);
    }

    Rgb Hdr(Rgb c)
    {
        if (!worked)
        {
            // A table gives an ordinary picture, so its white is ordinary white.
            if (g.InputLutPath != null || g.InputLut != null) return Light.ToHdr(Correct(g.InputLut?.Apply(c.Clamped()).Clamped() ?? c));
            if (g.Profile != Profile.None) c = Light.DevelopHdr(c, g.Profile, light);
            else if (transfer == Transfer.Sdr) return Light.ToHdr(Correct(c));
            else if (transfer == Transfer.Pq) c = Light.PqToHdr(c);
        }
        return bare ? c : Light.Through(c, route, Correct);
    }

    Rgb Correct(Rgb c)
    {
        c = Develop(c);
        var plain = c.Clamped();
        if (dye == null) return plain;
        // The style gets what the correction made too bright as well, so it can bring a sky back.
        var s = after!.Develop(c);
        if (dye.Grey) s = Rgb.All(s.Each(v => Math.Max(0, v)).Luma);
        return plain * (1 - dye.Strength) + s.Clamped() * dye.Strength;
    }

    static double Smooth(double a, double b, double v)
    {
        var t = Math.Clamp((v - a) / (b - a), 0, 1);
        return t * t * (3 - 2 * t);
    }

    Rgb Develop(Rgb c)
    {
        c *= gains;
        if (g.Contrast != 0) c = c.Each(v => (v - 0.435) * Math.Pow(2, g.Contrast) + 0.435);
        if (g.Shadows != 0 || g.Highlights != 0)
        {
            var y = c.Luma;
            if (y > 0.0001)
            {
                var u = Math.Min(1, y);
                var d = g.Shadows * 0.9 * u * Math.Pow(1 - u, 4) + g.Highlights * 0.25 * Smooth(0.4, 1, y);
                c *= Math.Max(0, y + d) / y;
            }
        }
        c = new Rgb(c.R * top.R + lift.R * (1 - c.R), c.G * top.G + lift.G * (1 - c.G), c.B * top.B + lift.B * (1 - c.B)).Each(v => Math.Max(0, v));
        if (power != Rgb.All(1)) c = new(Math.Pow(c.R, power.R), Math.Pow(c.G, power.G), Math.Pow(c.B, power.B));
        if (g.Saturation != 0)
        {
            var y = c.Luma;
            c = c.Each(v => y + (v - y) * (1 + g.Saturation));
        }
        if (g.Bands.Count > 0) c = Bands.Apply(g.Bands, c).Each(v => Math.Max(0, v));
        c = new(red.At(master.At(c.R)), green.At(master.At(c.G)), blue.At(master.At(c.B)));
        if (g.Lut != null) c = c * (1 - g.LutAmount) + g.Lut.Apply(c) * g.LutAmount;
        return c;
    }

    /// RGBA half floats, red changes fastest.
    public Half[] Cube()
    {
        var data = new Half[Size * Size * Size * 4];
        Parallel.For(0, Size, b =>
        {
            var i = b * Size * Size * 4;
            for (var gr = 0; gr < Size; gr++)
                for (var r = 0; r < Size; r++, i += 4)
                {
                    var v = Apply(new Rgb(r, gr, b) * (1.0 / (Size - 1)));
                    data[i] = (Half)v.R; data[i + 1] = (Half)v.G; data[i + 2] = (Half)v.B; data[i + 3] = Half.One;
                }
        });
        return data;
    }
}

/// A problem told to the user in plain words.
public sealed class Failure(string message) : Exception(message);
