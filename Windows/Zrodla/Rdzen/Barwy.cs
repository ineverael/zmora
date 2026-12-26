using System.Collections;
using System.Collections.Immutable;
using System.Runtime.CompilerServices;

namespace Zmora.Rdzen;

// The formulas are those of Kolor, Barwy, Maski, Wykonczenie and Styl.swift. A change here needs the same change there.

/// A list that is equal to another one with the same things in it, so records that hold it compare by content.
[CollectionBuilder(typeof(Many), nameof(Many.Of))]
public readonly struct Many<T>(ImmutableArray<T> all) : IReadOnlyList<T>, IEquatable<Many<T>>
{
    ImmutableArray<T> All => all.IsDefault ? [] : all;
    public int Count => All.Length;
    public T this[int i] => All[i];
    public bool Equals(Many<T> o) => All.AsSpan().SequenceEqual(o.All.AsSpan());
    public override bool Equals(object? o) => o is Many<T> m && Equals(m);
    public override int GetHashCode() { var h = new HashCode(); foreach (var x in All) h.Add(x); return h.ToHashCode(); }
    public static bool operator ==(Many<T> a, Many<T> b) => a.Equals(b);
    public static bool operator !=(Many<T> a, Many<T> b) => !a.Equals(b);
    public Many<T> With(int i, T x) => new(All.SetItem(i, x));
    public Many<T> Add(T x) => new(All.Add(x));
    public Many<T> Without(int i) => new(All.RemoveAt(i));
    public ImmutableArray<T>.Enumerator GetEnumerator() => All.GetEnumerator();
    IEnumerator<T> IEnumerable<T>.GetEnumerator() => ((IEnumerable<T>)All).GetEnumerator();
    IEnumerator IEnumerable.GetEnumerator() => ((IEnumerable)All).GetEnumerator();
}
public static class Many { public static Many<T> Of<T>(ReadOnlySpan<T> all) => new([.. all]); }

public readonly record struct Dot(double X, double Y);

public readonly record struct Wheel(double X, double Y, double Level)
{
    /// Red points right, green and blue follow every 120°.
    public Rgb Rgb { get { var h = Math.Sqrt(3) / 2; return new(X + Level, -X / 2 + Y * h + Level, -X / 2 - Y * h + Level); } }
}

/// Correction of one family of colours. -1...1, zero changes nothing.
public readonly record struct Band(double Hue, double Saturation, double Light);

public static class Bands
{
    public static readonly string[] Keys = ["czerwony", "pomaranczowy", "zolty", "zielony", "morski", "niebieski", "fioletowy", "rozowy"];
    public static readonly string[] Names = ["Czerwony", "Pomarańczowy", "Żółty", "Zielony", "Morski", "Niebieski", "Fioletowy", "Różowy"];
    // Sky sits near 215°, skin near 25°, foliage between yellow and green.
    public static readonly double[] Centres = [0, 30, 60, 120, 170, 215, 270, 325];

    public static Many<Band> Set(Many<Band> list, int i, Func<Band, Band> f)
    {
        var b = (list.Count == 0 ? [.. new Band[8]] : list) is var full ? full.With(i, f(full[i])) : default;
        return b.All(x => x == default) ? [] : b;
    }
    static double Smooth(double a, double b, double v) { var t = Math.Clamp((v - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); }

    /// Two neighbouring families share every hue, together they always give one. Greys belong to nobody.
    public static (int A, int B, double Part, double Strength) Pick(Rgb c)
    {
        double x = c.R - (c.G + c.B) / 2, y = (c.G - c.B) * 0.8660254037844386, r = Math.Sqrt(x * x + y * y), top = Math.Max(c.R, Math.Max(c.G, c.B));
        if (r <= 0.0001 || top <= 0.0001) return (0, 1, 0, 0);
        var h = Math.Atan2(y, x) * 180 / Math.PI;
        if (h < 0) h += 360;
        var i = Math.Max(0, Array.FindLastIndex(Centres, v => v <= h));
        var next = i == 7 ? 360 : Centres[i + 1];
        return (i, (i + 1) % 8, Smooth(0, 1, (h - Centres[i]) / (next - Centres[i])), Smooth(0.06, 0.22, r / top) * Smooth(0.01, 0.04, r));
    }
    public static Rgb Apply(Many<Band> list, Rgb c)
    {
        var w = Pick(c);
        if (w.Strength <= 0) return c;
        Band a = list[w.A], b = list[w.B];
        double Mix(double p, double q) => (p * (1 - w.Part) + q * w.Part) * w.Strength;
        double turn = Mix(a.Hue, b.Hue) * Math.PI / 6, much = 1 + Mix(a.Saturation, b.Saturation), light = Math.Pow(2, Mix(a.Light, b.Light) * 0.7);
        double x = c.R - (c.G + c.B) / 2, y = (c.G - c.B) * 0.8660254037844386;
        double p = (x * Math.Cos(turn) - y * Math.Sin(turn)) * much, k = (x * Math.Sin(turn) + y * Math.Cos(turn)) * much / Math.Sqrt(3);
        var n = new Rgb(p * 2 / 3, -p / 3 + k, -p / 3 - k);
        // The same brightness as before, then the wanted one.
        var d = c.Luma - n.Luma;
        return n.Each(v => (v + d) * light);
    }
}

/// Monotone cubic, so a curve never overshoots its points.
public sealed class Curve
{
    readonly double[]? table;
    public Curve(Many<Dot> raw)
    {
        List<Dot> p = [];
        foreach (var d in raw.OrderBy(d => d.X)) if (p.Count == 0 || d.X - p[^1].X > 0.0005) p.Add(d);
        if (p.Count == 0 || p.All(d => Math.Abs(d.X - d.Y) <= 0.0005)) return;
        table = new double[1025];
        if (p.Count == 1) { Array.Fill(table, p[0].Y); return; }
        var n = p.Count;
        var s = Enumerable.Range(0, n - 1).Select(i => (p[i + 1].Y - p[i].Y) / (p[i + 1].X - p[i].X)).ToArray();
        var m = new double[n];
        (m[0], m[n - 1]) = (s[0], s[n - 2]);
        for (var i = 1; i < n - 1; i++) m[i] = s[i - 1] * s[i] <= 0 ? 0 : (s[i - 1] + s[i]) / 2;
        for (var i = 0; i < n - 1; i++)
        {
            if (s[i] == 0) { m[i] = m[i + 1] = 0; continue; }
            double a = m[i] / s[i], b = m[i + 1] / s[i], q = a * a + b * b;
            if (q > 9) { var k = 3 / Math.Sqrt(q); m[i] = k * a * s[i]; m[i + 1] = k * b * s[i]; }
        }
        for (int k = 0, i = 0; k <= 1024; k++)
        {
            var x = k / 1024.0;
            if (x <= p[0].X) { table[k] = p[0].Y; continue; }
            if (x >= p[n - 1].X) { table[k] = p[n - 1].Y; continue; }
            while (x > p[i + 1].X) i++;
            double h = p[i + 1].X - p[i].X, u = (x - p[i].X) / h, u2 = u * u, u3 = u2 * u;
            table[k] = (2 * u3 - 3 * u2 + 1) * p[i].Y + (u3 - 2 * u2 + u) * h * m[i] + (3 * u2 - 2 * u3) * p[i + 1].Y + (u3 - u2) * h * m[i + 1];
        }
    }
    public double At(double v)
    {
        if (table == null) return v;
        var x = Math.Clamp(v, 0, 1) * 1024;
        var i = Math.Min(1023, (int)x);
        return table[i] * (1 - (x - i)) + table[i + 1] * (x - i);
    }
}

/// A place in the picture with its own correction. Positions are parts of the upright picture, from its top left corner.
public sealed record Mask
{
    public const int Most = 4;
    public bool Oval { get; init; }
    public double X { get; init; } = 0.5;
    public double Y { get; init; } = 0.5;
    public double Width { get; init; } = 0.5;       // ovals only, the whole size
    public double Height { get; init; } = 0.6;
    public double Angle { get; init; }              // degrees clockwise. A gradient at 0 works above its line
    public double Soft { get; init; } = 0.4;        // gradient: length of the transition in picture heights, oval: part of the radius
    public bool Invert { get; init; }
    public Grade Grade { get; init; } = new();
    public bool? Follow { get; init; }              // goes with the object that the clip follows
    public static Mask Fresh(bool oval) => oval ? new() { Oval = true } : new() { Y = 0.45, Soft = 0.3 };
    public string Title => Oval ? "owal" : "gradient";
    public double Firm => Math.Max(0.01, Soft);
    public bool Valid => X is >= 0 and <= 1 && Y is >= 0 and <= 1 && Width is >= 0.05 and <= 2 && Height is >= 0.05 and <= 2 && Angle is >= -180 and <= 180 && Soft is >= 0 and <= 1
        && Grade.Masks.Count == 0 && Grade is { Vignette: 0, Grain: 0, Sharp: 0, LutPath: null, Log: false } && Grade.Valid;
    /// How strongly the correction works at one point of a picture of the given size, 0...1. The shader Masked does the same.
    public double Weight(double u, double v, double w, double h)
    {
        double dx = (u - X) * w, dy = (v - Y) * h, a = Angle * Math.PI / 180, c = Math.Cos(a), s = Math.Sin(a), t;
        if (!Oval) t = 0.5 + (dx * s - dy * c) / (Firm * h);
        else { double p = (dx * c + dy * s) * 2 / (Width * w), q = (dy * c - dx * s) * 2 / (Height * h); t = (1 - Math.Sqrt(p * p + q * q)) / Firm; }
        t = Math.Clamp(t, 0, 1);
        t = t * t * (3 - 2 * t);
        return Invert ? 1 - t : t;
    }
}

/// Movement of light and film faults over the picture. Everything 0...1, zero is off.
public sealed record Effects
{
    public double Glow { get; init; }       // soft light around bright places
    public double Halation { get; init; }   // red edge of strong lights
    public double Leak { get; init; }       // warm light coming in at the edges
    public double Dust { get; init; }       // specks and scratches
    public double Fringe { get; init; }     // colours apart near the edges
    public double Tape { get; init; }       // video cassette
    public static readonly (string Word, string Key, string Title, Func<Effects, double> Get, Func<Effects, double, Effects> Set)[] All =
    [
        ("poswiata", "glow", "Poświata", e => e.Glow, (e, v) => e with { Glow = v }), ("halacja", "halation", "Czerwona obwódka", e => e.Halation, (e, v) => e with { Halation = v }),
        ("przeblyski", "leak", "Przebłyski", e => e.Leak, (e, v) => e with { Leak = v }), ("kurz", "dust", "Kurz i rysy", e => e.Dust, (e, v) => e with { Dust = v }),
        ("rozjechanie", "fringe", "Rozjechane kolory", e => e.Fringe, (e, v) => e with { Fringe = v }), ("kaseta", "tape", "Kaseta VHS", e => e.Tape, (e, v) => e with { Tape = v })
    ];
    public bool Empty => this == new Effects();
    public bool Valid => All.All(x => x.Get(this) is >= 0 and <= 1);
    public static Effects operator *(Effects e, double k) => All.Aggregate(e, (n, x) => x.Set(n, x.Get(e) * k));
}

/// A ready look. It is a layer of its own over the correction, which it never touches.
public sealed record Style(string Id, string Name, Grade Grade)
{
    public Effects Effects { get; init; } = new();
    /// Black and white made after everything else, so families of colours still set the brightness.
    public bool Grey { get; init; }
    /// Copied from Styl.swift.
    static readonly System.Text.Json.Nodes.JsonArray ready = System.Text.Json.Nodes.JsonNode.Parse("""
        [{"id":"mroczny","nazwa":"Mroczny","korekcja":{"ekspozycja":-0.35,"temperatura":-0.05,"kontrast":0.18,"cienie":0.08,"swiatla":-0.55,"nasycenie":-0.11,"kola":{"cienie":{"x":-0.05,"y":-0.035},"srednie":{"x":-0.015,"y":-0.012},"swiatla":{"x":0.02,"y":0.006}},"krzywe":{"rgb":[[0,0.012],[0.2,0.145],[0.5,0.44],[0.8,0.73],[1,0.9]]},"barwy":{"zolty":{"odcien":-0.12,"nasycenie":-0.23,"jasnosc":-0.2},"zielony":{"odcien":0.12,"nasycenie":-0.3,"jasnosc":-0.25},"niebieski":{"odcien":-0.15,"nasycenie":-0.25,"jasnosc":-0.3},"morski":{"jasnosc":-0.05}},"winieta":0.32,"ziarno":0.08},"efekty":{}},
        {"id":"filmowy","nazwa":"Filmowy","korekcja":{"ekspozycja":-0.05,"temperatura":0.03,"kontrast":0.12,"cienie":0.08,"swiatla":-0.35,"nasycenie":-0.05,"kola":{"cienie":{"x":-0.05,"y":-0.03},"swiatla":{"x":0.055,"y":0.015}},"krzywe":{"rgb":[[0,0.03],[0.2,0.185],[0.5,0.5],[0.8,0.79],[1,0.95]]},"barwy":{"zolty":{"odcien":-0.12,"nasycenie":-0.12},"zielony":{"odcien":-0.2,"nasycenie":-0.25},"niebieski":{"odcien":-0.15,"nasycenie":-0.15,"jasnosc":-0.08}},"winieta":0.15,"ziarno":0.08},"efekty":{"poswiata":0.2,"halacja":0.2}},
        {"id":"zachod","nazwa":"Zachód słońca","korekcja":{"ekspozycja":-0.05,"temperatura":0.28,"odcien":0.04,"kontrast":0.06,"cienie":0.12,"swiatla":-0.4,"nasycenie":0.04,"kola":{"srednie":{"x":0.03,"y":0.01},"swiatla":{"x":0.08,"y":0.03}},"krzywe":{"rgb":[[0,0.035],[0.5,0.51],[1,0.95]]},"barwy":{"zolty":{"odcien":-0.25},"zielony":{"odcien":-0.35,"nasycenie":-0.25},"niebieski":{"nasycenie":-0.4}},"winieta":0.18},"efekty":{"poswiata":0.3,"przeblyski":0.25}},
        {"id":"reklama","nazwa":"Reklama","korekcja":{"ekspozycja":0.08,"kontrast":0.16,"cienie":0.12,"swiatla":-0.25,"nasycenie":0.12,"krzywe":{"rgb":[[0,0],[0.2,0.18],[0.5,0.52],[0.8,0.84],[1,1]]},"barwy":{"zielony":{"odcien":-0.1,"nasycenie":-0.08},"niebieski":{"nasycenie":0.08,"jasnosc":-0.1}}},"efekty":{}},
        {"id":"mgla","nazwa":"Mgła","korekcja":{"ekspozycja":0.12,"temperatura":-0.08,"kontrast":-0.22,"cienie":0.2,"swiatla":-0.2,"nasycenie":-0.32,"kola":{"cienie":{"x":-0.03,"y":-0.03}},"krzywe":{"rgb":[[0,0.09],[0.5,0.55],[1,0.95]]},"barwy":{"zielony":{"nasycenie":-0.25},"zolty":{"nasycenie":-0.25}}},"efekty":{"poswiata":0.25}},
        {"id":"czarnobialy","nazwa":"Czarno-biały","szary":true,"korekcja":{"kontrast":0.24,"cienie":0.05,"swiatla":-0.3,"krzywe":{"rgb":[[0,0.015],[0.2,0.16],[0.5,0.5],[0.8,0.83],[1,0.97]]},"barwy":{"zolty":{"jasnosc":-0.3},"zielony":{"jasnosc":-0.35}},"winieta":0.25,"ziarno":0.16},"efekty":{"kurz":0.1}}]
        """)!.AsArray();
    public static readonly IReadOnlyList<Style> Built = [.. ready.Select(d => new Style((string)d!["id"]!, (string)d["nazwa"]!, GradeText.Read(d["korekcja"], new()))
    {
        Grey = (bool?)d["szary"] ?? false, Effects = Effects.All.Aggregate(new Effects(), (e, x) => x.Set(e, (double?)d["efekty"]![x.Word] ?? 0))
    })];
    public bool Valid => Id.Length is > 0 and <= 80 && Name.Length is > 0 and <= 60 && Grade.Valid && Grade.Masks.Count == 0 && !Grade.Log && Effects.Valid;
}

/// A full copy lies in the clip, so changing or deleting a style on the list changes no film.
public sealed record Worn(Style Style)
{
    public double Strength { get; init; } = 1;
    public bool Valid => Style.Valid && Strength is >= 0 and <= 1;
    /// Colour of the style as one cube sees it.
    public Dye? Dye => Strength == 0 || Style.Grade.Plain == new Grade() && !Style.Grey ? null : new(Style.Grade.Plain, Style.Grey, Strength);
    public Effects Effects => Style.Effects * Strength;
    /// The clip's own vignette or grain wins over that of the style.
    public Grade Finish(Grade g)
    {
        var s = Style.Grade;
        if (g.Vignette == 0) g = g with { Vignette = s.Vignette * Strength, VignetteSize = s.VignetteSize };
        if (g.Grain == 0) g = g with { Grain = s.Grain * Strength, GrainSize = s.GrainSize };
        return g;
    }
}
public sealed record Dye(Grade Grade, bool Grey, double Strength);

public sealed partial record Grade
{
    public const int MostDots = 32;
    // The usual text of a record would go round its own parts for ever.
    public override string ToString() => GradeText.Write(this).ToJsonString();
    static readonly (Func<Grade, double> Get, Func<Grade, double, Grade> Set)[] numbers =
    [
        (g => g.Exposure, (g, v) => g with { Exposure = v }), (g => g.Temperature, (g, v) => g with { Temperature = v }), (g => g.Tint, (g, v) => g with { Tint = v }), (g => g.Contrast, (g, v) => g with { Contrast = v }),
        (g => g.Highlights, (g, v) => g with { Highlights = v }), (g => g.Shadows, (g, v) => g with { Shadows = v }), (g => g.Saturation, (g, v) => g with { Saturation = v }), (g => g.LutAmount, (g, v) => g with { LutAmount = v }),
        (g => g.Vignette, (g, v) => g with { Vignette = v }), (g => g.VignetteSize, (g, v) => g with { VignetteSize = v }), (g => g.Grain, (g, v) => g with { Grain = v }), (g => g.GrainSize, (g, v) => g with { GrainSize = v }), (g => g.Sharp, (g, v) => g with { Sharp = v })
    ];
    public bool Valid
    {
        get
        {
            static bool One(double v) => v is >= -1 and <= 1;
            static bool Part(double v) => v is >= 0 and <= 1;
            return Exposure is >= -6 and <= 6 && new[] { Temperature, Tint, Contrast, Highlights, Shadows, Saturation, Vignette }.All(One) && new[] { Lift, Gamma, Gain }.All(w => One(w.X) && One(w.Y) && One(w.Level))
                && new[] { LutAmount, VignetteSize, Grain, GrainSize, Sharp }.All(Part) && Bands.Count is 0 or 8 && Bands.All(b => One(b.Hue) && One(b.Saturation) && One(b.Light))
                && !(Profile != Profile.None && InputLutPath != null) && Masks.Count <= Mask.Most && Masks.All(m => m.Valid)
                && new[] { Master, Red, Green, Blue }.All(c => c.Count <= MostDots && c.All(d => Part(d.X) && Part(d.Y)));
        }
    }

    /// Only what one cube can hold.
    public Grade Plain => this with { Masks = [], Vignette = 0, VignetteSize = 0.5, Grain = 0, GrainSize = 0.3, Sharp = 0 };
    public bool Log => Profile != Profile.None || InputLutPath != null;
    /// A log recording with masks: first its light, then the masks, then the rest.
    public Grade Opening => InputLutPath != null ? new() { InputLut = InputLut, InputLutPath = InputLutPath } : Profile == Profile.None ? new() : new() { Profile = Profile, Exposure = Exposure, Temperature = Temperature, Tint = Tint };
    public Grade Closing => InputLutPath != null ? this with { Masks = [], InputLut = null, InputLutPath = null } : Profile == Profile.None ? this with { Masks = [] } : this with { Masks = [], Profile = Profile.None, Exposure = 0, Temperature = 0, Tint = 0 };
    /// Evening out of a clip: light and white balance. The rest is its look.
    public Grade Level => new() { Exposure = Exposure, Temperature = Temperature, Tint = Tint, Profile = Profile, InputLut = InputLut, InputLutPath = InputLutPath, Masks = Masks };
    public Grade Looking => this with { Exposure = 0, Temperature = 0, Tint = 0, Profile = Profile.None, InputLut = null, InputLutPath = null, Masks = [] };

    /// Both ends must be able to blend: one LUT and the same masks, which may move.
    public bool Matches(Grade o) => LutPath == o.LutPath && Profile == o.Profile && InputLutPath == o.InputLutPath && Masks.Count == o.Masks.Count
        && Masks.Zip(o.Masks).All(p => p.First.Oval == p.Second.Oval && p.First.Invert == p.Second.Invert && (p.First.Follow == true) == (p.Second.Follow == true));

    /// The look at a part of the way to another one. A clip split anywhere keeps exactly these looks at the cut.
    public static Grade Mix(Grade a, Grade b, double t)
    {
        if (t <= 0 || a == b) return a;
        if (t >= 1) return b;
        double Mid(double x, double y) => x + (y - x) * t;
        Wheel Turn(Wheel p, Wheel q) => new(Mid(p.X, q.X), Mid(p.Y, q.Y), Mid(p.Level, q.Level));
        var g = numbers.Aggregate(a, (n, k) => k.Set(n, Mid(k.Get(a), k.Get(b)))) with
        {
            Lift = Turn(a.Lift, b.Lift), Gamma = Turn(a.Gamma, b.Gamma), Gain = Turn(a.Gain, b.Gain),
            Master = Mix(a.Master, b.Master, t), Red = Mix(a.Red, b.Red, t), Green = Mix(a.Green, b.Green, t), Blue = Mix(a.Blue, b.Blue, t)
        };
        if (a.Bands.Count > 0 || b.Bands.Count > 0)
        {
            Many<Band> none = [.. new Band[8]], p = a.Bands.Count == 0 ? none : a.Bands, q = b.Bands.Count == 0 ? none : b.Bands;
            g = g with { Bands = [.. p.Zip(q, (x, y) => new Band(Mid(x.Hue, y.Hue), Mid(x.Saturation, y.Saturation), Mid(x.Light, y.Light)))] };
        }
        return g with
        {
            Masks = [.. a.Masks.Zip(b.Masks, (x, y) =>
            {
                static double Round(double v) => v > 180 ? v - 360 : v < -180 ? v + 360 : v;
                // The shorter way round.
                return x with
                {
                    X = Mid(x.X, y.X), Y = Mid(x.Y, y.Y), Width = Mid(x.Width, y.Width), Height = Mid(x.Height, y.Height), Soft = Mid(x.Soft, y.Soft),
                    Angle = Round(x.Angle + Round(y.Angle - x.Angle) * t), Grade = Mix(x.Grade, y.Grade, t)
                };
            })]
        };
    }
    static Many<Dot> Mix(Many<Dot> a, Many<Dot> b, double t)
    {
        if (a == b) return a;
        List<double> xs = [];
        foreach (var x in a.Concat(b).Select(d => d.X).Order()) if (xs.Count == 0 || x - xs[^1] > 0.0005) xs.Add(x);
        // A curve without points is a straight line from corner to corner.
        if (a.Count == 0 || b.Count == 0)
        {
            if (xs[0] > 0.0005) xs.Insert(0, 0);
            if (xs[^1] < 0.9995) xs.Add(1);
        }
        if (xs.Count > MostDots) xs = [.. Enumerable.Range(0, MostDots).Select(i => i / (MostDots - 1.0))];
        Curve p = new(a), q = new(b);
        static double At(Many<Dot> dots, Curve c, double x) { foreach (var d in dots) if (Math.Abs(d.X - x) <= 0.0005) return d.Y; return c.At(x); }
        return [.. xs.Select(x => { double u = At(a, p, x), v = At(b, q, x); return new Dot(x, Math.Clamp(u + (v - u) * t, 0, 1)); })];
    }

    /// The other end after a LUT or a mask was added, removed or changed at this one.
    public Grade Following(Grade now, Grade was)
    {
        var g = this;
        if (now.LutPath != was.LutPath || g.LutPath != now.LutPath) g = g with { Lut = now.Lut, LutPath = now.LutPath, LutAmount = now.LutAmount };
        g = g with { Profile = now.Profile, InputLut = now.InputLut, InputLutPath = now.InputLutPath };
        while (g.Masks.Count > now.Masks.Count)
        {
            // The removed one is the first that no longer agrees.
            var i = g.Masks.Count - 1;
            if (was.Masks.Count == g.Masks.Count) for (var k = was.Masks.Count - 1; k >= 0; k--) if (k >= now.Masks.Count || now.Masks[k] != was.Masks[k]) i = k;
            g = g with { Masks = g.Masks.Without(i) };
        }
        for (var i = 0; i < now.Masks.Count; i++)
        {
            var m = now.Masks[i];
            if (i >= g.Masks.Count) g = g with { Masks = g.Masks.Add(m) };
            else g = g with { Masks = g.Masks.With(i, g.Masks[i].Oval != m.Oval ? m : g.Masks[i] with { Invert = m.Invert, Follow = m.Follow }) };
        }
        return g;
    }
}

/// Colour that a cube holds: a correction, what the numbers of the recording mean, and a style over it.
/// Route and Worked: what the numbers are in an HDR film, and whether they are its own already.
public readonly record struct Paint(Grade Grade, Transfer Transfer = Transfer.Sdr, Dye? Dye = null, Route Route = Route.Plain, bool Worked = false)
{
    public bool Empty => (Route == Route.Plain ? Transfer == Transfer.Sdr : Worked || Transfer == Transfer.Hlg) && Dye == null && Grade == new Grade();
}

/// How a clip looks at one moment: its light, then masks, then the whole picture. Two cubes and the way between them when colour changes in time.
public sealed record Look(Paint Base, Paint BaseNext, Many<(Mask Mask, Paint Now, Paint Next)> Masks, Paint Whole, Paint WholeNext, float Part, Grade Finish, Effects Effects)
{
    /// A change of colour is drawn between this many exact looks. Between two of them the error is below one level of 8 bits.
    const int Steps = 8;
    /// The recording without its correction.
    public static Look Bare(Clip c) => new(default, default, [], new(new(), c.Media.Transfer), new(new(), c.Media.Transfer), 0, new(), new());
    /// hdr: for an HDR film.
    public static Look Of(Clip c, double part, bool hdr = false)
    {
        Grade a = c.Grade, now = a, b = a;
        var way = 0.0;
        if (c.GradeEnd is { } end && end != a)
        {
            double x = Math.Clamp(part, 0, 1) * Steps, i = Math.Min(Steps - 1, Math.Floor(x));
            (now, way) = (Grade.Mix(a, end, x / Steps), x - i);
            (a, b) = (Grade.Mix(c.Grade, end, i / Steps), Grade.Mix(c.Grade, end, (i + 1) / Steps));
        }
        var t = c.Media.Transfer;
        // Masks work on an ordinary picture, so a log or HDR recording becomes one first.
        var after = !hdr ? Route.Plain : a.InputLutPath != null ? Route.White : a.Profile != Profile.None ? Route.Scene : t != Transfer.Sdr ? Route.Hlg : Route.White;
        var first = a.Masks.Count > 0 && (a.Log || t != (hdr ? Transfer.Hlg : Transfer.Sdr));
        var dye = c.Worn?.Dye;
        Paint Open(Grade g) => first ? new(g.Opening, g.Log ? Transfer.Sdr : t, null, after) : new(new());
        Paint Close(Grade g) => first ? new(g.Closing.Plain, Transfer.Sdr, dye, after, true) : new(g.Plain, g.Log ? Transfer.Sdr : t, dye, after);
        return new(Open(a), Open(b), [.. now.Masks.Select((m, k) => (m, new Paint(a.Masks[k].Grade, Route: after, Worked: true), new Paint(b.Masks[k].Grade, Route: after, Worked: true))).Where(m => !m.Item2.Empty || !m.Item3.Empty)],
            Close(a), Close(b), (float)way, c.Worn?.Finish(now) ?? now, c.Worn?.Effects ?? new());
    }
}

/// Cubes on the graphics card. The preview gets them a moment later and until then shows the last known ones, the finished film waits.
sealed class Farby(Karta karta, Action? ready) : IDisposable
{
    const int Most = 96;
    readonly object gate = new();
    readonly Dictionary<Paint, (Vortice.Direct3D11.ID3D11ShaderResourceView Cube, long Used)> known = [];
    readonly Dictionary<(Guid Clip, int Place), Paint> asked = [], last = [];
    bool busy, closed;
    long tick;

    /// Called before every frame.
    public void Turn()
    {
        lock (gate)
        {
            tick++;
            if (known.Count <= Most) return;
            foreach (var (k, v) in known.Where(p => p.Value.Used < tick - 1).OrderBy(p => p.Value.Used).Take(known.Count - Most / 2).ToList()) { v.Cube.Dispose(); known.Remove(k); }
            if (last.Count > 1000) last.Clear();
        }
    }

    /// place: base, whole picture or a mask, so that a cube that is not ready yet is replaced by the last one of the same kind.
    public Vortice.Direct3D11.ID3D11ShaderResourceView? Take(Paint p, Guid clip, int place)
    {
        lock (gate)
        {
            var spot = (clip, place);
            if (p.Grade == null || p.Empty) { last.Remove(spot); asked.Remove(spot); return null; }
            if (known.TryGetValue(p, out var there)) { known[p] = there with { Used = tick }; last[spot] = p; asked.Remove(spot); return there.Cube; }
            if (ready != null)
            {
                // While a knob moves, colours that nobody waits for any more are not even begun.
                asked[spot] = p;
                if (!busy) { busy = true; Task.Run(Work); }
                if (!last.TryGetValue(spot, out var old) || !known.TryGetValue(old, out var still)) return null;
                known[old] = still with { Used = tick };
                return still.Cube;
            }
        }
        var made = Make(p);
        lock (gate) known[p] = (made, tick);
        return made;
    }

    Vortice.Direct3D11.ID3D11ShaderResourceView Make(Paint p) => karta.Cube(new Grader(p.Grade, p.Transfer, p.Dye, p.Route, p.Worked).Cube());

    void Work()
    {
        while (true)
        {
            Paint p;
            lock (gate)
            {
                if (closed || asked.Count == 0) { busy = false; Monitor.PulseAll(gate); return; }
                p = asked.Values.First();
            }
            var made = Make(p);
            lock (gate)
            {
                if (closed || !known.TryAdd(p, (made, tick))) made.Dispose();
                foreach (var k in asked.Where(a => a.Value == p).Select(a => a.Key).ToList()) { asked.Remove(k); last[k] = p; }
            }
            ready!();
        }
    }

    public void Dispose()
    {
        lock (gate)
        {
            closed = true;
            while (busy) Monitor.Wait(gate);
            foreach (var v in known.Values) v.Cube.Dispose();
            known.Clear();
        }
    }
}
