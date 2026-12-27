using System.Text.Json.Nodes;

namespace Zmora.Rdzen;

/// Presets: how long the shots are, how they move and what they look like. The films and the music are always the user's own.
/// The rules are those of Presety.swift of the iPhone. A change there needs the same change here.
public sealed record Shot(double Beats, double Secs)     // beats: 0 means seconds. Seconds: when there is no rhythm to follow
{
    public double Speed { get; init; } = 1;
    public double SpeedEnd { get; init; } = 1;
    public Many<Knot> Knots { get; init; }          // places as a part of the shot, 0...1
    public double Blend { get; init; }
    public double Rush { get; init; }
    public double RushEnd { get; init; }
    public double Zoom { get; init; } = 1;
    public double ZoomEnd { get; init; } = 1;
    public Join? Join { get; init; }
    public Worn? Worn { get; init; }                // a look of its own, only in presets of the user
    public Many<Trick> Tricks { get; init; }        // their moments are counted from the start of the shot
    public bool Hold { get; init; }                 // the film stops: the last picture of the shot before stands still
    public int Wall { get; init; } = 1;             // so many photos on the screen at once

    /// How long one second of the recording lasts at these speeds.
    public double Unit(double slowest)
    {
        double all = 0;
        Knot a = new(0, Math.Max(slowest, Speed));
        foreach (var k in Knots.Append(new(1, SpeedEnd)))
        {
            var b = k with { Speed = Math.Max(slowest, k.Speed) };
            all += 2 * (b.At - a.At) / (a.Speed + b.Speed);
            a = b;
        }
        return all;
    }
}

/// What to look for in the recordings.
public enum Taste { Best, Fast, Calm, People }
public enum Caption { None, Opening, Big, Trailer }
/// A title of a preset of the user, with its moment on the axis.
public sealed record Said(Title Title, double At);

public sealed record Formula(string Id, string Name, Many<Shot> Shots)
{
    public Many<Shot> Lead { get; init; }           // before the music comes in with full strength
    public Taste Taste { get; init; }
    public bool InOrder { get; init; }
    public bool Bars { get; init; }
    public bool Pairs { get; init; }                // two films beside each other, instead of the shots
    public double Voice { get; init; }              // how loud the films are under the music
    public Caption Words { get; init; }
    public string? Look { get; init; }
    public bool Stills { get; init; }               // meant for photos
    public Many<Said> Captions { get; init; }
    public bool Own { get; init; }                  // made by the user

    public static readonly IReadOnlyList<Formula> Built = Make();
    static Formula[] Make()
    {
        static Shot Ride(double b) => new(b, b * 0.5) { Blend = 0.5, Rush = 0.22, Speed = b >= 2 ? 1.8 : 1.2, SpeedEnd = b >= 2 ? 0.9 : 1.2 };
        static Shot Dash(double b, double secs, double v = 1.15) => new(b, secs) { Speed = v, SpeedEnd = 1.15, Blend = 0.8, Rush = 0.6, RushEnd = 0.6 };
        static Shot Hit(double b, params Trick[] t) => new(b, b * 0.5) { Blend = 0.4, Speed = 1.3, SpeedEnd = 1.1, Tricks = [.. t] };
        static Shot Hero(double b) => new(b, b * 0.5) { Speed = 2, SpeedEnd = 2, Knots = [new(0.35, 0.5), new(0.6, 0.5)], Blend = 0.4 };
        static Shot Slow(double secs, double v, Join? j = null) => new(0, secs) { Speed = v, SpeedEnd = v, ZoomEnd = 1.1, Join = j };
        static Shot Cut(double b, Join? j = null) => new(b, b * 0.5) { Join = j };
        static Shot Photo(double b, double secs, Join? j = null, params Trick[] t) => new(b, secs) { Join = j, Tricks = [.. t] };
        static Shot Stop(double b) => new(b, b * 0.5) { Hold = true, Tricks = [new(Trik.Flash, 0.8) { Hits = [0] }] };
        Join mix = new(Pass.Dissolve, 0.8), dark = new(Pass.Black, 0.6), jump = new(Pass.Zoom, 0.3), thrown = new(Pass.Whip, 0.3), soft = new(Pass.Dissolve, 1.1);
        return
        [
            new("fpv", "FPV", [.. new double[] { 2, 1, 1, 2, 1, 1, 4, 1, 1, 2 }.Select(Ride)]) { Taste = Taste.Fast, Look = "mocny" },
            // From the handlebars or behind another rider: long shots, a streak and rushing edges.
            new("zjazd", "Zjazd", [Dash(8, 4), Dash(12, 6), Dash(8, 4.5, 1.5), Dash(16, 7)]) { Taste = Taste.Fast, Look = "mocny" },
            new("drop", "Drop", [Hit(2, new(Trik.Flash, 0.7), new(Trik.Punch, 0.5), new(Trik.Shake, 0.35) { Hits = [0] }), Hit(1), Hit(1), Hit(1), Hit(1), Hit(2, new Trick(Trik.Punch, 0.4)), Hit(1), Hit(1), Hit(1), Hit(1)])
            {
                Lead = [new(4, 2.5) { Speed = 0.7, SpeedEnd = 0.7, ZoomEnd = 1.1, Join = new(Pass.Dissolve, 0.6) }], Taste = Taste.Fast, Look = "mocny"
            },
            new("sport", "Sport", [Hero(4), Hit(1), Hit(1), Hit(2), Hit(1), Hit(1), Hero(4), Hit(2)]) { Taste = Taste.Fast, Look = "reklama" },
            new("rolka", "Rolka", [Cut(1), Cut(1), Cut(2, jump), Cut(1), Cut(1), Cut(2, thrown), Cut(1), Cut(1)]) { Words = Caption.Big, Look = "reklama" },
            new("kino", "Kinowy", [Slow(4, 0.7), Slow(3.5, 0.7, mix), Slow(5, 0.7, mix), Slow(4, 0.7, mix)]) { Taste = Taste.Calm, Bars = true, Look = "filmowy" },
            new("podroz", "Podróż", [Cut(4), Cut(2), Cut(2), Cut(4, mix), Cut(3), Cut(3)]) { InOrder = true, Words = Caption.Opening, Look = "zachod" },
            new("zwiastun", "Zwiastun", [Cut(2), Cut(2, dark), Cut(1), Cut(1), Cut(2), Cut(4, dark)]) { Bars = true, Words = Caption.Trailer, Look = "mroczny" },
            new("rodzinny", "Rodzinny", [Slow(3.5, 1), Slow(3, 1, mix), Slow(4, 1, mix)]) { Taste = Taste.People, InOrder = true, Voice = 0.35, Look = "zachod" },
            new("spokojny", "Spokojny", [Slow(5, 0.6), Slow(4.5, 0.6, mix), Slow(6, 0.6, mix)]) { Taste = Taste.Calm, Look = "mgla" },
            new("przedpo", "Przed i po", [new(0, 6)]) { Pairs = true },
            new("retro", "Retro", [Cut(4), Cut(2), Cut(4), Cut(2, new(Pass.Burn, 0.5))]) { Look = "retro" },
            new("noc", "Noc", [Cut(4), Cut(2), Cut(2), Cut(4, dark)]) { Look = "noc" },
            new("zima", "Zima", [Slow(4, 0.8), Slow(3, 0.8), Slow(4, 0.8, mix)]) { Taste = Taste.Calm, Look = "zima" },
            new("stopklatka", "Stop-klatka", [Hit(4), Stop(2), Hit(2), Hit(2), Stop(2), Hit(4), Stop(2)]) { Taste = Taste.Fast, Look = "mocny" },
            new("pokaz", "Pokaz", [Photo(8, 4), Photo(8, 4, mix), Photo(4, 3, mix), Photo(8, 4, mix)]) { Taste = Taste.Calm, Stills = true },
            new("szybki", "Szybki pokaz",
            [
                Photo(2, 1, null, new Trick(Trik.Punch, 0.4) { Hits = [0] }), Photo(1, 0.5), Photo(1, 0.5), Photo(2, 1, jump), Photo(1, 0.5), Photo(1, 0.5),
                Photo(2, 1, null, new Trick(Trik.Flash, 0.6) { Hits = [0] }), Photo(1, 0.5), Photo(1, 0.5)
            ]) { Look = "mocny", Stills = true },
            new("wspomnienia", "Wspomnienia", [Photo(0, 5), Photo(0, 4.5, soft), Photo(0, 5, soft), Photo(0, 4.5, new(Pass.Burn, 0.9))])
            {
                Taste = Taste.People, InOrder = true, Voice = 0.35, Words = Caption.Opening, Look = "zachod", Stills = true
            },
            new("album", "Album", [new(4, 2.5) { Wall = 2 }, new(4, 2.5), new(4, 3) { Wall = 3 }, new(4, 2.5)]) { Stills = true }
        ];
    }
}

/// A look with film effects that a preset gives to every shot.
public sealed record Vibe(string Id, string Name, Worn? Worn, Many<Trick> Tricks)
{
    public static readonly IReadOnlyList<Vibe> All = Make();
    public static Vibe? Find(string? id) => All.FirstOrDefault(v => v.Id == id);
    static Vibe[] Make()
    {
        static Vibe One(string id, string name, string grade, Effects? e = null, params Trick[] tricks) =>
            new(id, name, new(new Style("p-" + id, name, GradeText.Read(JsonNode.Parse(grade), new())) { Effects = e ?? new() }), [.. tricks]);
        return
        [
            new("bez", "Bez zmian", null, []),
            One("mocny", "Mocny", """{"ekspozycja":-0.05,"kontrast":0.22,"cienie":0.06,"swiatla":-0.25,"nasycenie":0.16}"""),
            .. Style.Built.Select(s => new Vibe(s.Id, s.Name, new(s), [])),
            One("retro", "Retro", """{"ekspozycja":0.02,"temperatura":0.35,"kontrast":-0.12,"cienie":0.25,"swiatla":-0.4,"nasycenie":-0.32}""", new() { Leak = 0.35, Dust = 0.45, Tape = 0.25, Fringe = 0.25 }),
            One("noc", "Noc", """{"ekspozycja":-0.85,"temperatura":-0.3,"kontrast":0.2,"swiatla":-0.25,"nasycenie":-0.05}""", new() { Glow = 0.45, Halation = 0.35 }),
            One("zima", "Zima", """{"ekspozycja":0.08,"temperatura":-0.35,"kontrast":0.08,"swiatla":-0.25,"nasycenie":-0.2}""", null, new Trick(Trik.Snow, 0.5) { Side = 0.2 })
        ];
    }
}

/// What the user chose. The same films and the same order always give the same film.
public sealed record Order
{
    public string Preset { get; init; } = "fpv";
    public double Seconds { get; init; } = 30;      // 0 is the whole song
    public const double Least = 5, Most = 600;
    /// Accepts "90", "90 s" and "1:30". Nothing means that it is not a length.
    public static double? Length(string text)
    {
        var parts = text.Trim().TrimEnd('s', ' ').Split(':');
        if (parts.Length > 2 || !parts.All(p => p.Length is > 0 and < 5 && p.All(char.IsAsciiDigit))) return null;
        return Math.Clamp(parts.Aggregate(0, (sum, p) => sum * 60 + int.Parse(p)), Least, Most);
    }
    public string? Song { get; init; }
    public int Tempo { get; init; } = 1;            // calmer, usual, quicker
    public string? Look { get; init; }              // nothing means the preset's own
    public string Words { get; init; } = "";
    public int Seed { get; init; }
    public int Photos { get; init; } = 1;           // fewer, usual, more
    public double? Drop { get; init; }              // moments of the song file, shown by the user
    public double? Begin { get; init; }
}

/// A slow movement over a photo.
public enum Drift { Closer, Away, Left, Right, Up, Down }
public static class Drifting
{
    /// From which frame to which. The person or the main thing stays inside as long as it can.
    public static (Framing From, Framing To) Frames(this Drift d, double power, Media m, (double X, double Y) middle, Box frame, Fit fit = Fit.Fill)
    {
        var p = Math.Clamp(power, 0.02, 1);
        Framing At(double zoom, double dx = 0, double dy = 0)
        {
            Framing f = new() { Fit = fit, Zoom = zoom };
            var r = f.Place(m.Width, m.Height, frame.Width, frame.Height);
            double Mid(double c, double half, double part)
            {
                double go = Math.Abs(part) * p * 0.42 * half * 2, a = half + go, b = 1 - half - go;
                return (a < b ? Math.Clamp(c, a, b) : 0.5) + part * p * 0.42 * half * 2;
            }
            return f.Centred(Mid(middle.X, Math.Min(1, frame.Width / r.Width) / 2, dx), Mid(middle.Y, Math.Min(1, frame.Height / r.Height) / 2, dy), m.Width, m.Height, frame.Width, frame.Height);
        }
        return d switch
        {
            Drift.Closer => (At(1), At(1 + p)), Drift.Away => (At(1 + p), At(1)), Drift.Left => (At(1 + p, 1), At(1 + p, -1)), Drift.Right => (At(1 + p, -1), At(1 + p, 1)),
            Drift.Up => (At(1 + p, 0, 1), At(1 + p, 0, -1)), _ => (At(1 + p, 0, -1), At(1 + p, 0, 1))
        };
    }
    /// Different for every next photo. The way to the side goes where the photo has more to show.
    public static Drift Next(int n, Media m, Box frame)
    {
        var wide = (double)m.Width / m.Height >= frame.Width / frame.Height;
        return (n & 3) switch { 0 => Drift.Closer, 1 => wide ? Drift.Right : Drift.Up, 2 => Drift.Away, _ => wide ? Drift.Left : Drift.Down };
    }
    /// Longer photos have time to go further.
    public static double Power(double length) => Math.Min(0.24, 0.08 + 0.025 * length);

    public const double Usual = 0.14;
    /// Nothing means that the photo stands still.
    public static Clip Moved(this Clip c, Drift? drift, double power, (double X, double Y) middle, Slot s, Fit fit)
    {
        if (drift is { } d)
        {
            var (a, b) = d.Frames(power, c.Media, middle, s.Rect, fit);
            // A whole photo may have no room to go that way. One that fills the frame always has.
            if (a == b) (a, b) = d.Frames(power, c.Media, middle, s.Rect);
            return c.With(s, a).WithEnd(s, b);
        }
        return c.With(s, new Framing { Fit = fit }.Centred(middle.X, middle.Y, c.Media.Width, c.Media.Height, s.Rect.Width, s.Rect.Height)).WithEnd(s, null);
    }
    /// The movement as it can be read from the frames.
    public static (Drift? Drift, double Power) Movement(this Clip c, Slot s)
    {
        if (c.Ends.GetValueOrDefault(s.Key) is not { } b) return (null, Usual);
        var a = c.Frame(s);
        var p = Math.Max(0.02, Math.Max(a.Zoom, b.Zoom) - 1);
        double x = b.X - a.X, y = b.Y - a.Y;
        return (Math.Abs(b.Zoom - a.Zoom) > 0.004 ? b.Zoom > a.Zoom ? Drift.Closer : Drift.Away : Math.Abs(x) >= Math.Abs(y) ? x > 0 ? Drift.Right : Drift.Left : y > 0 ? Drift.Down : Drift.Up, p);
    }

    /// One photo of the main track gets the next movement in turn.
    public static Montage DriftOne(this Montage m, int i, int n, Func<Media, (double, double)> middle)
    {
        var c = m.Clips[i];
        var s = new Slot(m.Shape, null);
        return c.Media.Still ? m.Change(c.Id, x => x.Moved(Next(n, x.Media, s.Rect), Power(x.Length), middle(x.Media), s, Fit.Fill)) : m;
    }
    /// A different movement on every photo of the main track.
    public static Montage DriftAll(this Montage m, Func<Media, (double, double)> middle)
    {
        var n = 0;
        for (var i = 0; i < m.Clips.Count; i++) if (m.Clips[i].Media.Still) m = m.DriftOne(i, n++, middle);
        return m;
    }
    /// Every shape of the film has frames of its own, so photos that move get the same movement in the new one.
    public static Montage Reshaped(this Montage m, Shape shape, Func<Media, (double, double)> middle)
    {
        Slot was = new(m.Shape, null), now = new(shape, null);
        if (shape != m.Shape)
            foreach (var c in m.Clips.Concat(m.Layers.Where(l => !l.Sound && l.Pane == null).Select(l => l.Clip)))
                if (c.Media.Still && !c.Frames.ContainsKey(now.Key) && !c.Ends.ContainsKey(now.Key) && c.Movement(was) is ({ } d, var p))
                    m = m.Change(c.Id, x => x.Moved(d, p, middle(x.Media), now, x.Frame(was).Fills(was.Rect.Width, was.Rect.Height) ? Fit.Fill : Fit.Whole));
        return m with { Shape = shape };
    }
}

/// Puts a film together from a preset.
public sealed class Cook(Montage @base, Formula preset, Order order)
{
    /// Drop: on the axis. From: where the song begins. Holds: where a film stops, its picture is cut out afterwards.
    public sealed record Dish(Montage Montage, bool Short, double? Drop, IReadOnlyList<Mark> Beats, double From, IReadOnlyList<Pause> Holds);
    public sealed record Pause(Guid Clip, Media Film, double At);

    /// What was seen in the recordings, by their paths. Films not looked through yet are simply missing.
    public IReadOnlyDictionary<string, IReadOnlyList<Take>> Takes { get; init; } = new Dictionary<string, IReadOnlyList<Take>>();
    /// Parts of films marked by the user.
    public IReadOnlyDictionary<string, (double From, double To)> Parts { get; init; } = new Dictionary<string, (double, double)>();
    public Beats.Found? Found { get; init; }

    public static double Chance(int a, int b, int c)
    {
        unchecked
        {
            var h = (ulong)(a * 73856093L ^ b * 19349663L ^ c * 83492791L) + 0x9E3779B97F4A7C15;
            h = (h ^ (h >> 30)) * 0xBF58476D1CE4E5B9;
            h = (h ^ (h >> 27)) * 0x94D049BB133111EB;
            return ((h ^ (h >> 31)) >> 11) / (double)(1L << 53);
        }
    }
    static int Round(double v) => (int)Math.Round(v, MidpointRounding.AwayFromZero);

    /// Beats without holes, from one moment of the file to another. A very quick pulse counts every second one.
    public static List<double> Grid(IEnumerable<double> all, IReadOnlyList<double> strong, double from, double to)
    {
        var x = all.Order().ToList();
        if (x.Count < 4) return [];
        static double Middle(List<double> v) => v.Zip(v.Skip(1), (a, b) => b - a).Order().ElementAt((v.Count - 1) / 2);
        var step = Middle(x);
        if (step <= 0.1) return [];
        if (step < 0.3)
        {
            var odd = strong.Count > 0 ? Math.Max(0, x.FindIndex(v => Math.Abs(v - strong[0]) < 0.03)) % 2 : 0;
            x = [.. x.Where((_, i) => i % 2 == odd)];
            if (x.Count < 2) return [];
            step = Middle(x);
        }
        List<double> made = [];
        for (var t = x[0] - step; t >= from - 0.001; t -= step) made.Add(t);
        made.Reverse();
        foreach (var (p, q) in x.Zip(x.Skip(1)))
        {
            var n = Math.Max(1, Round((q - p) / step));
            for (var i = 0; i < n; i++) made.Add(p + (q - p) * i / n);
        }
        for (var t = x[^1]; t <= to + 0.001; t += step) made.Add(t);
        return [.. made.Where(t => t >= from - 0.001 && t <= to + 0.001)];
    }

    /// Lengths of the shots. First: the one that the music comes in with.
    public static List<(double From, double To, Shot Shot)> Lay(Formula preset, int tempo, double length, IReadOnlyList<double> beats, double? fall, out int? first)
    {
        double pace = tempo switch { <= 0 => 2, 1 => 1, _ => 0.5 }, stretch = tempo switch { <= 0 => 1.4, 1 => 1, _ => 0.65 };
        List<(double From, double To, Shot Shot)> slots = [];
        double t = 0;
        int i = 0, k = -1;
        var late = false;
        first = null;
        while (t < length - 0.05 && slots.Count < 600)
        {
            if (!late && fall is { } f && t >= f - 0.05) (late, i, first) = (true, 0, slots.Count);
            var list = !late && fall != null && preset.Lead.Count > 0 ? preset.Lead : preset.Shots;
            var s = list[i++ % list.Count];
            while (k + 1 < beats.Count && beats[k + 1] <= t + 0.02) k++;
            double to;
            if (s.Beats > 0 && k >= 0 && k + 1 < beats.Count)
            {
                var n = Math.Max(1, Round(s.Beats * pace));
                while (k + n < beats.Count && beats[k + n] - t < 0.36) n++;
                to = beats[Math.Min(beats.Count - 1, k + n)];
            }
            else
            {
                to = t + Math.Max(0.4, s.Secs * stretch);
                if (beats.Count > 0 && Near(beats, to) is var b && Math.Abs(b - to) < 0.6 && b - t >= 0.36) to = b;
            }
            if (to <= t + 0.1) to = t + Math.Max(0.4, s.Secs);
            if (!late && fall is { } g && to > g - 0.4) to = Math.Max(g, t + 0.2);
            if (length - to < Math.Max(0.36, (to - t) * 0.45)) to = length;
            slots.Add((t, to, s));
            t = to;
        }
        return slots;
    }
    static double Near(IReadOnlyList<double> beats, double t) => beats.Count == 0 ? t : beats.MinBy(b => Math.Abs(b - t));

    // MARK: worth of the recordings

    sealed record Room(int Film, Media Media, double From, double To);
    /// Summed up at every quarter of a second, so any part has its mean at once.
    sealed class Worth(List<double> sums)
    {
        public double Mean(double a, double b)
        {
            int i = Math.Clamp((int)(a * 4), 0, sums.Count - 2), j = Math.Min(sums.Count - 1, Math.Max(i + 1, (int)Math.Ceiling(b * 4)));
            return (sums[j] - sums[i]) / (j - i);
        }
    }
    IReadOnlyList<Take> Seen(Media m) => Takes.GetValueOrDefault(m.Path) ?? [];
    Dictionary<string, Worth> Judge(List<Media> films)
    {
        var moves = films.SelectMany(Seen).Select(t => t.Motion).Order().ToList();
        double Rank(double v)
        {
            if (moves.Count < 2) return 0.5;
            int low = 0, high = moves.Count;
            while (low < high) { var k = (low + high) / 2; if (moves[k] < v) low = k + 1; else high = k; }
            return (double)low / (moves.Count - 1);
        }
        Dictionary<string, Worth> made = [];
        foreach (var f in films)
        {
            var all = Seen(f);
            var crisp = Math.Max(0.15, all.Select(t => t.Sharp).Order().SkipLast(all.Count / 10).LastOrDefault());
            List<double> sums = [0];
            var n = 0;
            for (var i = 0; i < Math.Max(1, (int)Math.Ceiling(f.Duration * 4)); i++)
            {
                double t = (i + 0.5) / 4, v = 50;
                while (n + 1 < all.Count && t >= all[n].To) n++;
                if (all.Count > 0)
                {
                    var k = all[n];
                    var r = Rank(k.Motion);
                    v = preset.Taste switch
                    {
                        Taste.Best => k.Score * 0.8 + r * 20,
                        Taste.Calm => k.Score * 0.85 + (1 - r) * 15,
                        Taste.People => k.Score * 0.7 + (k.People > 0 ? 30 : 0),
                        // Flying shakes and blurs by nature, so speed counts most and only a really bad picture is left out.
                        _ => 60 * r + 25 * Math.Min(1, k.Sharp / crisp) + 15 * Math.Max(0, 1 - k.Clipped * 2) - (k.Light < 0.06 ? 40 : 0)
                    };
                }
                // The first and the last second is usually a hand on the button.
                if (f.Duration > 6 && (t < 1 || t > f.Duration - 1)) v -= 14;
                sums.Add(sums[^1] + v);
            }
            made[f.Path] = new(sums);
        }
        return made;
    }
    static (double X, double Y) Middle(List<Take> all) => (all.Average(t => t.Middle!.Value.X), all.Average(t => t.Middle!.Value.Y));
    /// The frame is always filled. What is cut off is chosen by where the person is, or whatever catches the eye.
    Framing Aim(Media m, double a, double b, Box frame, double zoom)
    {
        Framing f = new() { Fit = Fit.Fill, Zoom = zoom };
        var seen = Seen(m).Where(t => t.To > a && t.From < b && t.Middle != null).ToList();
        if (seen.Any(t => t.People > 0)) seen.RemoveAll(t => t.People == 0);
        return seen.Count > 0 && Middle(seen) is var (x, y) ? f.Centred(x, y, m.Width, m.Height, frame.Width, frame.Height) : f;
    }
    double Slowest(Media m) => m.Fps < @base.Fps * 1.3 ? 1 : Math.Max(0.25, @base.Fps / m.Fps);

    // MARK: the film

    public Dish Make(CancellationToken stop = default)
    {
        var all = @base.Library.Where(m => !m.Missing).ToList();
        List<Media> films = [.. all.Where(m => !m.Still)], photos = [.. all.Where(m => m.Still)];
        if (all.Count == 0) throw new Failure(Tr("Najpierw dodaj filmy albo zdjęcia do biblioteki."));
        // A part chosen by hand wins over the whole recording.
        List<Room> rooms = [.. films.Select((f, n) => Parts.TryGetValue(f.Path, out var p) ? new Room(n, f, Math.Max(0, p.From), Math.Min(f.Duration, p.To)) : new(n, f, 0, f.Duration))];

        // Music.
        var song = @base.Music.FirstOrDefault(m => m.Path == order.Song && !m.Missing);
        var taps = song == null ? [] : @base.Taps.Where(t => t.Path == song.Path).ToList();
        var tapped = taps.Count >= 4;
        var strong = tapped ? taps.Where(t => t.Strong).Select(t => t.T).Order().ToList() : [.. Found is { Reason: null } ? Found.Bars : []];
        List<double> beats = song == null ? [] : Grid(tapped ? taps.Select(t => t.T) : Found is { Reason: null } ? Found.Hits : [], strong, 0, song.Duration);
        var length = order.Seconds > 0 ? order.Seconds : song?.Duration ?? 30;
        var begin = song == null || beats.Count == 0 ? 0 : strong.Count > 0 ? Near(beats, strong[0]) : beats[0];
        double? fall = null;
        if (preset.Lead.Count > 0)
        {
            if (song != null)
            {
                var from = beats.Count > 0 ? beats[0] : 0;
                var entries = (Found?.Entries ?? []).Where(e => e.T >= from + 2 && e.T <= song.Duration - 4).ToList();
                var d = order.Drop ?? (entries.Count > 0 ? entries.MaxBy(e => e.Power).T : Math.Min(song.Duration - 1, from + Math.Min(length, song.Duration - from) * 0.35));
                begin = order.Begin ?? Near(beats, Math.Max(from, d - Math.Min(12, Math.Max(3, length * 0.4))));
                fall = Math.Max(0, Near(beats, d) - begin);
            }
            else fall = order.Drop is { } d ? Math.Min(length - 1, d) : length * 0.35;
        }
        if (song != null) length = Math.Min(length, song.Duration - begin);
        if (beats.Count > 0)
        {
            beats = [.. beats.Where(b => b >= begin - 0.001).Select(b => b - begin)];
            if (beats.Count > 0 && length < beats[^1] && beats.LastOrDefault(b => b <= length + 0.3) is > 2 and var end) length = end;
        }
        if (length < 1) throw new Failure(Tr("Ta muzyka jest za krótka na film."));

        var m = @base with { Clips = [], Layers = [], Titles = [], Bars = [], Marks = [], Metro = null, Chosen = null, Suit = false };
        var look = Vibe.Find(order.Look ?? preset.Look);
        var value = Judge(films);
        List<Pause> holds = [];
        Clip Dress(Clip c, Shot s)
        {
            List<Trick> t = [.. s.Tricks.Select(x =>
            {
                if (x.Hits.Count == 0) return x;
                Many<double> hits = [.. x.Hits.Select(h => h + c.Start + 0.0005).Where(h => h < c.End - 0.001)];
                return x with { Hits = hits.Count > 0 ? hits : [c.Start + 0.0005] };
            })];
            t.AddRange((look?.Tricks ?? []).Where(x => t.All(y => y.Kind != x.Kind)));
            c = c with { Worn = look == null ? s.Worn : look.Worn, Tricks = [.. t.Take(Trick.Most)] };
            return song == null ? c : c with { Muted = preset.Voice == 0, Volume = preset.Voice == 0 ? 1 : preset.Voice };
        }

        var less = false;
        if (preset.Pairs) Beside(); else InTurn();

        void Beside()
        {
            if (all.Count < 2) throw new Failure(Tr("Do tego presetu potrzeba dwóch filmów albo zdjęć. Pierwsze to „Przed”, drugie „Po”."));
            var layout = m.Shape == Shape.Tall ? Panes.Rows2 : Panes.Columns2;
            int n = all.Count / 2;
            double at = 0;
            for (var k = 0; k < n; k++)
            {
                (Media Media, double From, double To)[] two = [.. all.Skip(2 * k).Take(2).Select(f => f.Still ? (f, Still.Middle, Still.Middle + 120) : rooms.First(r => r.Media.Path == f.Path) is var r ? (f, r.From, r.To) : default)];
                var d = Math.Min((length - at) / (n - k), two.Min(x => x.To - x.From));
                if (beats.LastOrDefault(b => b <= at + d + 0.001) is var beat && beat - at >= 1) d = beat - at;
                if (d < 0.5) continue;
                List<Clip> cuts = [];
                foreach (var ((media, from, to), i) in two.Select((x, i) => (x, i)))
                {
                    var best = (Value: double.MinValue, From: from);
                    for (var a = from; a <= to - d + 0.0001; a += 0.5)
                    {
                        var v = (value.GetValueOrDefault(media.Path)?.Mean(a, a + d) ?? 50) + Chance(order.Seed, k * 2 + i, (int)(a * 2)) * (order.Seed == 0 ? 2 : 30);
                        if (v > best.Value) best = (v, a);
                        if (media.Still) break;
                    }
                    cuts.Add(Dress(new Clip(media, new()) { Start = best.From, End = Math.Min(to, best.From + d) }, preset.Shots[0]));
                }
                m = m with { Clips = [.. m.Clips, cuts[0] with { Id = Guid.NewGuid() }] };
                m = m.Split(cuts, layout, m.Clips.Count - 1, out var id).Line(id, 6, true);
                m = m with { Layers = [.. m.Layers.SkipLast(2), .. m.Layers.TakeLast(2).Select(l => new Slot(m.Shape, l.Pane) is var s ? l with { Clip = l.Clip.With(s, Aim(l.Clip.Media, l.Clip.Start, l.Clip.End, s.Rect, 1)) } : l)] };
                at = m.Length;
            }
            if (at <= 0) throw new Failure(Tr("Te filmy są za krótkie."));
            less = at < length - 1.5 && order.Seconds > 0;
            foreach (var (text, i) in new[] { Tr("Przed"), Tr("Po") }.Select((x, i) => (x, i)))
            {
                m = m.AddTitle(text, 0, at, out _);
                m = m.Change(m.Titles[^1] with { Look = TitleLook.Box, Place = TitlePlace.Top, Size = 0.8, Soft = false, Spot = Pane.Rows(layout) ? (0.5, 0.07 + 0.5 * i) : (0.25 + 0.5 * i, 0.09) });
            }
        }

        void InTurn()
        {
            var slots = Lay(preset, order.Tempo, length, beats, fall, out var first);

            // Which shots are photos.
            Dictionary<int, List<Media>> lens = [];
            List<Media> line = [];
            var turn = 0;
            // The next photo, never one of those shown right before. When only such are left, all come again in another order.
            Media? Photo(IEnumerable<Media> last)
            {
                bool Fits(Media x) => last.All(l => l.Path != x.Path);
                if (!line.Any(Fits) && turn < (films.Count == 0 || preset.Stills ? 3 : 1))
                {
                    var k = turn++;
                    line.AddRange(order.Seed == 0 && k == 0 || preset.InOrder ? photos : photos.Select((p, i) => (p, i)).OrderBy(x => Chance(order.Seed, k * 97 + x.i, 5)).Select(x => x.p));
                }
                var n = line.FindIndex(Fits);
                if (n < 0 && photos.Count == 1 && line.Count > 0) n = 0;
                if (n < 0) return null;
                var got = line[n];
                line.RemoveAt(n);
                return got;
            }
            void Share()
            {
                (lens, line, turn) = ([], [], 0);
                if (photos.Count == 0) return;
                List<int> open = [.. Enumerable.Range(0, slots.Count).Where(n => films.Count == 0 || !slots[n].Shot.Hold)], mine = open;
                if (films.Count > 0) mine = Spread([.. open.Where(n => n != first)], photos.Count, preset.Stills, order.Photos, n => strong.Any(s => Math.Abs(s - begin - slots[n].From) < 0.03));
                List<Media> last = [];
                foreach (var n in mine)
                {
                    List<Media> got = [];
                    for (var i = 0; i < Math.Min(slots[n].Shot.Wall, Math.Max(1, photos.Count - 1)); i++) if (Photo(last.Concat(got)) is { } x) got.Add(x);
                    if (got.Count == 0) break;
                    lens[n] = last = got;
                }
            }
            bool Held(int n) => slots[n].Shot.Hold && n > 0 && !lens.ContainsKey(n - 1) && !slots[n - 1].Shot.Hold && films.Count > 0;

            // Which place of which film.
            Dictionary<int, (Room Room, double From, double To)> taken = [];
            var splits = 0;
            bool Choose()
            {
                taken = [];
                Dictionary<int, double> spent = [];
                Share();
                // What the music comes in with is chosen first, so it gets the best place.
                foreach (var n in Enumerable.Range(0, slots.Count).OrderBy(n => n != first))
                {
                    stop.ThrowIfCancellationRequested();
                    if (lens.ContainsKey(n) || Held(n)) continue;
                    var s = slots[n];
                    double d = s.To - s.From, goal = s.From / length * films.Count;
                    (double Value, Room Room, double From, double To)? best = null;
                    for (var ri = 0; ri < rooms.Count; ri++)
                    {
                        var r = rooms[ri];
                        var span = d / s.Shot.Unit(Slowest(r.Media));
                        if (r.To - r.From < span - 0.0001) continue;
                        double free = r.To - r.From - span, step = Math.Max(0.2, free / 200), extra = 0;
                        var used = taken.Where(x => x.Value.Room.Media.Path == r.Media.Path).ToList();
                        if (films.Count > 1)
                        {
                            foreach (var k in new[] { n - 1, n + 1 }) if (taken.TryGetValue(k, out var by) && by.Room.Film == r.Film) extra -= 22;
                            extra -= 45 * spent.GetValueOrDefault(r.Film) / Math.Max(1, r.To - r.From) + used.Count * 3;
                            if (preset.InOrder) extra -= 30 * Math.Abs(r.Film + 0.5 - goal);
                        }
                        for (var a = r.From; a <= r.To - span + 0.0001; a += step)
                        {
                            var b = a + span;
                            if (used.All(x => Math.Min(x.Value.To, b) - Math.Max(x.Value.From, a) <= 0.02))
                            {
                                var v = value[r.Media.Path].Mean(a, b) + extra + Chance(order.Seed, n * 131 + ri, (int)(a * 5)) * (order.Seed == 0 ? 4 : 34);
                                if (used.Any(x => Math.Min(Math.Abs(x.Value.From - b), Math.Abs(x.Value.To - a)) < 0.8)) v -= 8;
                                if (preset.InOrder && used.Any(x => x.Key < n && x.Value.From > a)) v -= 25;
                                if (best == null || v > best.Value.Value) best = (v, r, a, Math.Min(r.To, b));
                            }
                            if (free < 0.0002) break;
                        }
                    }
                    if (best is { } c)
                    {
                        taken[n] = (c.Room, c.From, c.To);
                        spent[c.Room.Film] = spent.GetValueOrDefault(c.Room.Film) + c.To - c.From;
                        continue;
                    }
                    if (Photo([.. lens.GetValueOrDefault(n - 1) ?? [], .. lens.GetValueOrDefault(n + 1) ?? []]) is { } x2) { lens[n] = [x2]; continue; }
                    // No film is that long any more, so two shorter shots take its place.
                    if (d < 1.6 || splits >= 60) continue;
                    splits++;
                    double mid = (s.From + s.To) / 2, beat = Near(beats, mid), cut = beats.Count > 0 && Math.Abs(beat - mid) < d * 0.2 ? beat : mid;
                    slots[n] = s with { To = cut };
                    slots.Insert(n + 1, (cut, s.To, s.Shot));
                    if (first is { } q && n < q) first = q + 1;
                    return false;
                }
                return true;
            }
            while (!Choose()) { }

            // The film ends where there is nothing left to show.
            var count = Enumerable.Range(0, slots.Count).FirstOrDefault(n => !taken.ContainsKey(n) && !lens.ContainsKey(n) && !(Held(n) && taken.ContainsKey(n - 1)), slots.Count);
            if (count == 0) throw new Failure(Tr("Za mało filmów i zdjęć na ten preset. Dodaj więcej albo wybierz szybsze tempo."));
            var slot = new Slot(m.Shape, null);
            var shown = order.Seed;
            List<Clip> clips = [];
            List<(int Clip, List<Media> Photos, double Length)> walls = [];
            Clip Enter(Clip c, int n)
            {
                var (from, to, s) = slots[n];
                if (n > 0 && s.Join is { } j && j with { Length = Math.Min(j.Length, 0.45 * Math.Min(to - from, slots[n - 1].To - slots[n - 1].From)) } is { Valid: true } fit) c = c with { Join = fit };
                return Dress(c, s);
            }
            Clip Moving(Media p, double long_, Slot s)
            {
                var frame = s.Rect;
                var middle = Seen(p) is [{ Middle: { } at }, ..] ? at : (0.5, 0.45);
                var (a, b) = Drifting.Next(shown++, p, frame).Frames(Drifting.Power(long_), p, middle, frame);
                return new Clip(p, new()) { Start = Still.Middle, End = Still.Middle + long_ }.With(s, a).WithEnd(s, b);
            }
            for (var n = 0; n < count; n++)
            {
                var (from, to, s) = slots[n];
                var span = to - from;
                if (lens.TryGetValue(n, out var some))
                {
                    clips.Add(Enter(Moving(some[0], span, slot), n));
                    if (some.Count > 1) walls.Add((n, some, span));
                    continue;
                }
                if (Held(n))
                {
                    // The picture stands where the film stopped, comes a little closer and then the film goes on.
                    var was = clips[^1];
                    var f = was.Ends.GetValueOrDefault(slot.Key) ?? was.Frame(slot);
                    var c = Enter(new Clip(was.Media, new()) { Start = Still.Middle, End = Still.Middle + span }.With(slot, f).WithEnd(slot, f with { Zoom = Math.Min(4, f.Zoom * 1.1) }), n);
                    holds.Add(new(c.Id, was.Media, Math.Max(was.Start, was.End - 0.04)));
                    clips.Add(c);
                    continue;
                }
                var (room, a, b) = taken[n];
                var low = Slowest(room.Media);
                var made = new Clip(room.Media, new())
                {
                    Start = a, End = b, Speed = Math.Max(low, s.Speed), SpeedEnd = Math.Max(low, s.SpeedEnd), Knots = [.. s.Knots.Select(k => new Knot(a + k.At * (b - a), Math.Max(low, k.Speed)))],
                    Blend = s.Blend, Rush = s.Rush, RushEnd = s.RushEnd
                };
                // The place that stays sharp is the rider in front, when there is one.
                if ((s.Rush > 0 || s.RushEnd > 0) && Seen(room.Media).Where(t => t.To > a && t.From < b && t.People > 0 && t.Middle != null).ToList() is { Count: > 0 } people && Middle(people) is var (x, y))
                    made = made with { RushX = Math.Clamp(x, 0, 1), RushY = Math.Clamp(y, 0, 1) };
                made = made.With(slot, Aim(room.Media, a, b, slot.Rect, s.Zoom));
                if (s.ZoomEnd != s.Zoom) made = made.WithEnd(slot, Aim(room.Media, a, b, slot.Rect, s.ZoomEnd));
                clips.Add(Enter(made, n));
            }
            m = m with { Clips = clips };
            foreach (var (n, some, span) in walls)
            {
                var tall = m.Shape is Shape.Tall or Shape.Portrait;
                var layout = some.Count == 3 ? tall ? Panes.Rows3 : Panes.Columns3 : tall ? Panes.Rows2 : Panes.Columns2;
                m = m.Split([.. some.Select(p => Dress(new Clip(p, new()) { Start = Still.Middle, End = Still.Middle + span }, slots[n].Shot))], layout, n, out var id).Line(id, 18, true);
                var layers = m.Layers.ToList();
                for (var i = 0; i < some.Count; i++)
                {
                    var l = layers[^(some.Count - i)];
                    var go = Moving(some[i], span, new(m.Shape, l.Pane));
                    layers[^(some.Count - i)] = l with { Clip = l.Clip with { Frames = go.Frames, Ends = go.Ends } };
                }
                m = m with { Layers = layers };
            }
            less = count < slots.Count;
        }
        length = m.Length;

        // Music, words, bars.
        if (song != null)
        {
            m = m.AddMusic(song, 0, out _);
            var l = m.Layers[^1];
            m = m with { Layers = [.. m.Layers.SkipLast(1), l with { At = 0, Clip = l.Clip with { Start = begin, End = Math.Min(song.Duration, begin + length), Volume = 0.8, FadeOut = Math.Min(1.2, length / 4) } }] };
        }
        if (preset.Bars) { m = m.AddBars(0, out _); m = m.Change(m.Bars[0] with { Length = length, In = 0, Out = 0 }); }
        var lines = order.Words.Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        void Write(string text, double at, double long_, Func<Title, Title> f)
        {
            m = m.AddTitle(text.Length > Title.Most ? text[..Title.Most] : text, at, long_, out _);
            m = m.Change(f(m.Titles[^1] with { Place = TitlePlace.Middle }));
        }
        if (lines.Length > 0) switch (preset.Words)
        {
            case Caption.Opening: Write(string.Join('\n', lines), 0.3, Math.Min(3.2, length - 0.4), t => t); break;
            case Caption.Big: Write(string.Join('\n', lines), 0, Math.Min(2.2, length), t => t with { Look = TitleLook.Big, Size = 1.2, Soft = false }); break;
            case Caption.Trailer:
                var many = Math.Min(8, lines.Length);
                for (var n = 0; n < many; n++)
                {
                    var last = n == many - 1;
                    double part = length / many, l = Math.Min(last ? 2.6 : 1.7, part * 0.8);
                    Write(lines[n], last ? length - l - 0.2 : part * (n + 0.25), l, t => t with { Look = TitleLook.Big, Size = last ? 1.3 : 1 });
                }
                break;
        }
        foreach (var (said, at) in preset.Captions.Where(c => c.At < length - 0.4)) Write(said.Text, at, Math.Min(said.Length, length - at), t => said with { Id = t.Id, Pin = t.Pin, Length = t.Length });
        return new(m, less, fall, [.. beats.Where(b => b <= length + 0.001).Select(b => new Mark(b, strong.Any(s => Math.Abs(s - begin - b) < 0.03)))], begin, holds);
    }

    /// Places for photos among the free shots: spread evenly, and if a strong beat is near, right on it.
    public static List<int> Spread(IReadOnlyList<int> free, int photos, bool stills, int share, Func<int, bool> strong)
    {
        if (free.Count == 0) return [];
        double[] parts = stills ? [0.5, 0.75, 1] : [0.15, 0.33, 0.6];
        var k = Math.Max(1, Round(free.Count * parts[Math.Clamp(share, 0, 2)]));
        k = Math.Min(stills ? k : Math.Min(k, photos), free.Count);
        List<int> mine = [];
        for (var j = 0; j < k; j++)
        {
            var e = Math.Min(free.Count - 1, (int)((j + 0.5) / k * free.Count));
            var near = new[] { e, e - 1, e + 1 }.Where(i => i >= 0 && i < free.Count && !mine.Contains(free[i])).Select(i => free[i]).ToList();
            if (near.Count > 0) mine.Add(near.Any(strong) ? near.First(strong) : near[0]);
        }
        mine.Sort();
        return mine;
    }

    /// The whole work, with the pictures of stopped films. Folder: where films made of photos are kept.
    public Dish Serve(string folder, CancellationToken stop = default)
    {
        var d = Make(stop);
        foreach (var h in d.Holds)
        {
            stop.ThrowIfCancellationRequested();
            var still = Nagranie.Probe(Still.Freeze(h.Film, h.At, folder));
            d = d with { Montage = d.Montage with { Clips = [.. d.Montage.Clips.Select(c => c.Id == h.Clip ? c with { Media = still } : c)] } };
        }
        return d;
    }
}
