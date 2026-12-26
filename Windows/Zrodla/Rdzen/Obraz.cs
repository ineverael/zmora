using System.Collections.Immutable;

namespace Zmora.Rdzen;

// The rules are those of Kadr, Transformacja, Podzial, Pasy, Krzywa and Napisy.swift. A change there needs the same change here.

/// A place on a picture, from its top left corner.
public readonly record struct Box(double X, double Y, double Width, double Height)
{
    public double Right => X + Width;
    public double Bottom => Y + Height;
}

/// A point of a speed curve: a moment of the recording and the speed there.
public readonly record struct Knot(double At, double Speed)
{
    public const int Most = 12;
}

/// A whole curve: places are parts of the recorded fragment, 0...1.
public sealed record Pace(ImmutableArray<Knot> Points)
{
    public const double Slowest = 0.1, Fastest = 8;
    public Pace(params (double, double)[] p) : this([.. p.Select(x => new Knot(x.Item1, x.Item2))]) { }
    public Pace(Clip c) : this([new Knot(0, c.Speed), .. c.Inner.Select(k => new Knot((k.At - c.Start) / c.Span, k.Speed)), new Knot(1, c.SpeedEnd)]) { }

    public bool Valid => Points.Length is >= 2 and <= Knot.Most + 2 && Points[0].At == 0 && Points[^1].At == 1 && Points.All(p => p.Speed is >= Slowest and <= Fastest)
        && Points.Zip(Points.Skip(1)).All(p => p.Second.At - p.First.At >= 0.01);

    public static readonly (string Title, Pace Pace)[] Ready =
    [
        ("Szybko, wolno, szybko", new((0, 2.5), (0.38, 2.5), (0.46, 0.5), (0.58, 0.5), (0.66, 2.5), (1, 2.5))),
        ("Wolno, szybko, wolno", new((0, 0.6), (0.2, 0.6), (0.4, 4), (0.7, 4), (0.88, 0.6), (1, 0.6))),
        ("Rozpędza się", new((0, 0.6), (0.3, 0.8), (1, 4))),
        ("Zwalnia", new((0, 4), (0.7, 0.8), (1, 0.6))),
        ("Fala", new((0, 1), (0.25, 2.5), (0.5, 0.6), (0.75, 2.5), (1, 1)))
    ];
    public bool Like(Pace p) => p.Points.Length == Points.Length && Points.Zip(p.Points).All(x => Math.Abs(x.First.At - x.Second.At) < 0.01 && Math.Abs(x.First.Speed - x.Second.Speed) < 0.01);
}

public enum Fit { Auto, Fill, Whole }

/// How one clip sits in one format. Every format remembers its own.
public sealed record Framing
{
    public Fit Fit { get; init; }           // auto: the whole picture in a wide film, a filled frame in the others
    public double Zoom { get; init; } = 1;  // 1...4
    public double X { get; init; } = 0.5;   // which part shows when the picture is larger than the frame
    public double Y { get; init; } = 0.5;
    public bool Valid => Zoom is >= 1 and <= 4 && X is >= 0 and <= 1 && Y is >= 0 and <= 1;

    public bool Fills(double w, double h) => Fit == Fit.Fill || Fit == Fit.Auto && w <= h * 1.2;

    /// Place of the whole picture against the frame.
    public Box Place(double width, double height, double w, double h)
    {
        double a = w / width, b = h / height, k = (Fills(w, h) ? Math.Max(a, b) : Math.Min(a, b)) * Zoom, pw = width * k, ph = height * k;
        static double Start(double size, double room, double part) => size > room + 0.01 ? (room - size) * part : (room - size) / 2;
        return new(Start(pw, w, X), Start(ph, h, Y), pw, ph);
    }

    /// The same, with a point of the picture as near the middle of the frame as it can be.
    public Framing Centred(double x, double y, double width, double height, double w, double h)
    {
        var r = Place(width, height, w, h);
        static double Part(double c, double size, double room) => size > room + 0.01 ? Math.Clamp((c * size - room / 2) / (size - room), 0, 1) : 0.5;
        return this with { X = Part(x, r.Width, w), Y = Part(y, r.Height, h) };
    }

    public static Framing Mix(Framing a, Framing b, double k)
    {
        k = Math.Clamp(k, 0, 1);
        // Equal steps of size look even only when each one multiplies.
        return a with { Zoom = Math.Clamp(a.Zoom * Math.Pow(b.Zoom / a.Zoom, k), 1, 4), X = a.X + (b.X - a.X) * k, Y = a.Y + (b.Y - a.Y) * k };
    }
}

/// Where a finished picture lies in the frame: moved, scaled, turned, seen through.
public sealed record Placing
{
    public const double Small = 0.05, Large = 4;
    public double X { get; init; }          // from the middle of the frame, in parts of it, right and down
    public double Y { get; init; }
    public double Scale { get; init; } = 1;
    public double Turn { get; init; }       // degrees, clockwise
    public double Opacity { get; init; } = 1;
    public bool Mirror { get; init; }
    public bool Valid => X is >= -2 and <= 2 && Y is >= -2 and <= 2 && Scale is >= Small and <= Large && Turn is >= -360 and <= 360 && Opacity is >= 0 and <= 1;

    /// A point of the picture, in parts of it, as a point of the frame.
    public (double X, double Y) Point(double u, double v, double w, double h)
    {
        double a = Turn * Math.PI / 180, p = (Mirror ? 0.5 - u : u - 0.5) * w * Scale, q = (v - 0.5) * h * Scale;
        return (w * (0.5 + X) + p * Math.Cos(a) - q * Math.Sin(a), h * (0.5 + Y) + p * Math.Sin(a) + q * Math.Cos(a));
    }

    /// The nearest quarter turn, when it is close.
    public static double Settled(double turn, double within = 3)
    {
        var t = turn % 360;
        if (t > 180) t -= 360; else if (t < -180) t += 360;
        var near = Math.Round(t / 90) * 90;
        return Math.Abs(t - near) <= within ? near == -180 ? 180 : near : t;
    }

    /// A small picture in a corner. right, down: which one.
    public static Placing Corner(bool right, bool down, double w, double h, double scale = 0.35)
    {
        double edge = 0.04 * Math.Min(w, h), dx = 0.5 - scale / 2 - edge / w, dy = 0.5 - scale / 2 - edge / h;
        return new() { X = right ? dx : -dx, Y = down ? dy : -dy, Scale = scale };
    }
}

public enum Panes { Rows2, Rows3, Columns2, Columns3 }

/// One of several pictures at once. It belongs to an overlay, the clip under it stays as the background.
public sealed record Pane(Panes Layout, int Index)
{
    public double Gap { get; init; }        // line between panes, in pixels of a 1080 film
    public bool White { get; init; }
    public static int Count(Panes l) => l is Panes.Rows3 or Panes.Columns3 ? 3 : 2;
    public static bool Rows(Panes l) => l is Panes.Rows2 or Panes.Rows3;
    public static string Title(Panes l) => l switch { Panes.Rows2 => "2 rzędy", Panes.Rows3 => "3 rzędy", Panes.Columns2 => "2 kolumny", _ => "3 kolumny" };
    public bool Valid => Index >= 0 && Index < Count(Layout) && Gap is >= 0 and <= 20;
    public string Mark => $"{Index + 1}/{Count(Layout)}";

    static double Round(double v) => Math.Round(v, MidpointRounding.AwayFromZero);
    // Edges on whole, even pixels, so nothing shows between neighbours.
    double Edge(int i, double size) => i == 0 ? 0 : i == Count(Layout) ? size : Round(size * i / Count(Layout) / 2) * 2;

    /// The pane with its share of the line.
    public Box Full(double w, double h)
    {
        var size = Rows(Layout) ? h : w;
        double a = Edge(Index, size), b = Edge(Index + 1, size);
        return Rows(Layout) ? new(0, a, w, b - a) : new(a, 0, b - a, h);
    }
    public Box Rect(double w, double h)
    {
        var r = Full(w, h);
        double line = Round(Gap / 2) * 2, before = Math.Floor(line / 4) * 2, after = line - before, a = Index == 0 ? 0 : after, b = Index == Count(Layout) - 1 ? 0 : before;
        return Rows(Layout) ? r with { Y = r.Y + a, Height = r.Height - a - b } : r with { X = r.X + a, Width = r.Width - a - b };
    }
}

/// Where a clip is shown: the whole film or one pane. Each place remembers its own framing.
public readonly record struct Slot(Shape Shape, Pane? Pane)
{
    internal static readonly string[] Shapes = ["16:9", "9:16", "4:5", "1:1"], Layouts = ["rows2", "rows3", "columns2", "columns3"];
    public string Key => Shapes[(int)Shape] + (Pane == null ? "" : "|" + Layouts[(int)Pane.Layout]);
    public Box Rect { get { var (w, h) = Montage.Size(Shape); return Pane?.Rect(w, h) ?? new(0, 0, w, h); } }
    /// A pane is filled unless the user wants otherwise.
    public Framing Standard => Of(Key);
    internal static Framing Of(string key) => key.Contains('|') ? new() { Fit = Fit.Fill } : new();
    internal static bool Known(string key) => key.Split('|') is var p && Shapes.Contains(p[0]) && (p.Length == 1 || p.Length == 2 && Layouts.Contains(p[1]));
}

public enum Pass { Dissolve, Black, White, Whip, Zoom, Spin, Glitch, Burn }

/// How a clip comes in after the previous one. The length of the montage never changes.
public sealed record Join(Pass Kind, double Length = 0.5)
{
    public const double Least = 0.2, Most = 3;
    public static readonly string[] Titles = ["Przenikanie", "Przez czerń", "Przez biel", "Przerzut", "Zoom", "Obrót kadru", "Glitch", "Przepalenie światłem"];
    public bool Valid => Length is >= Least and <= Most;
    /// Both clips are seen at the same time, so each goes on past its edge.
    public bool Crosses => Kind is not (Pass.Black or Pass.White);
}

/// Black cinema bars that slide in from above and below.
public sealed record Bars(Pin Pin)
{
    public const double Low = 0.03, High = 0.3, Slide = 3, Shortest = 0.3;
    public const int Most = 500;
    public Guid Id { get; init; } = Guid.NewGuid();
    public double Length { get; init; } = 4;        // together with moving in and out
    public double? Height { get; init; }            // part of the picture's height for one bar, nothing means cinema
    public double In { get; init; } = 0.7;
    public double Out { get; init; } = 0.7;
    public System.Text.Json.Nodes.JsonObject? Rest { get; init; }
    public bool Valid => double.IsFinite(Pin.Source) && Length is >= Shortest and <= 3600 && Height is null or (>= Low and <= High) && In is >= 0 and <= Slide && Out is >= 0 and <= Slide;
    /// 2.39:1 inside a wide film. Upright films have no such shape, so a tenth looks right.
    public static double Cinema(Shape s) => s == Shape.Wide ? (1 - 16.0 / 9 / 2.39) / 2 : 0.1;
    public double Share(Shape s) => Height ?? Cinema(s);
}

/// Bars on the axis, with the time in which they stand still.
public readonly record struct Veil(double From, double To, double Share, double In, double Out)
{
    public static Veil Of(Bars b, (double From, double To) s, Shape shape)
    {
        double both = b.In + b.Out, k = both > s.To - s.From ? (s.To - s.From) / both : 1;
        return new(s.From, s.To, b.Share(shape), b.In * k, b.Out * k);
    }
    public (double From, double To) Shut => (From + In, Math.Max(From + In, To - Out));
    /// How far they are in, 0...1.
    public double Reach(double t)
    {
        if (t < From - 0.0005 || t >= To - 0.0005) return 0;
        var x = Math.Max(0, Math.Min(In > 0 ? (t - From) / In : 1, Out > 0 ? (To - t) / Out : 1));
        return x > 0.9995 ? 1 : x * x * (3 - 2 * x);
    }
}

/// Steadying by the camera's own gyroscope.
public sealed record Gyro
{
    public const double Least = 1.05, Greatest = 2;
    public double Most { get; init; } = 1.3;        // greatest enlargement that may hide the edges
    public double Straight { get; init; }           // how much the bend of the lens is taken out
    public double Level { get; init; }              // how much the horizon is kept level
    public bool Rows { get; init; } = true;         // every row of the picture has its own moment
    public double Repair { get; init; }             // how much the movement of the picture may correct the gyroscope
    public bool Valid => Most is >= Least and <= Greatest && Straight is >= 0 and <= 1 && Level is >= 0 and <= 1 && Repair is >= 0 and <= 1;
}
