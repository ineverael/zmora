namespace Zmora.Rdzen;

public enum Trik { Snow, Rain, Fog, Lightning, Rays, Soft, Solo, Shake, Push, Punch, Flash, Glitch, Strobe, Negative, Echo, Film, Comic, Pixels, Kaleidoscope, Mirror }

/// An effect on one clip. The rules are those of Sztuczki.swift.
public sealed record Trick(Trik Kind, double Power)
{
    public const int Most = 6, MostHits = 200;
    public double Side { get; init; }               // -1 to the left, 1 to the right
    public bool Behind { get; init; }               // behind the person
    public Many<double> Hits { get; init; }         // moments of the recording, so cuts and speed do not move them away from the picture

    public static readonly string[] Keys = ["snow", "rain", "fog", "lightning", "rays", "soft", "solo", "shake", "push", "punch", "flash", "glitch", "strobe", "negative", "echo", "film", "comic", "pixels", "kaleidoscope", "mirror"];
    /// Names used by the assistant.
    public static readonly string[] Words = ["snieg", "deszcz", "mgla", "blyskawica", "promienie", "rozmyte_tlo", "kolorowa_osoba", "trzesienie", "najazd", "uderzenie", "blysk", "glitch", "stroboskop", "negatyw", "echo", "film_8mm", "komiks", "piksele", "kalejdoskop", "lustro"];
    public static readonly string[] Titles = ["Śnieg", "Deszcz", "Mgła i dym", "Błyskawica", "Promienie światła", "Rozmyte tło", "Kolorowa osoba", "Trzęsienie kamery", "Szybki najazd", "Uderzenie obrazu", "Błysk", "Glitch", "Stroboskop", "Negatyw", "Echo ruchu", "Stary film 8 mm", "Komiks", "Piksele", "Kalejdoskop", "Lustro"];
    public static readonly (string Title, Trik[] Kinds)[] Groups =
    [
        ("Pogoda", [Trik.Snow, Trik.Rain, Trik.Fog, Trik.Lightning, Trik.Rays]), ("Osoba i tło", [Trik.Soft, Trik.Solo]), ("Ruch", [Trik.Shake, Trik.Push, Trik.Punch]),
        ("Akcenty", [Trik.Flash, Trik.Glitch, Trik.Strobe, Trik.Negative, Trik.Echo]), ("Styl obrazu", [Trik.Film, Trik.Comic, Trik.Pixels, Trik.Kaleidoscope, Trik.Mirror])
    ];
    /// Moments far enough from each other, at most three in a second.
    public static List<double> Calmed(IEnumerable<double> times)
    {
        List<double> all = [];
        foreach (var t in times.Order()) if (all.Count == 0 || t - all[^1] >= 1.0 / 3 - 0.0005) all.Add(t);
        return all;
    }
    public string Title => Titles[(int)Kind];
    /// Lies in the air, so it can go behind a person.
    public static bool Airy(Trik k) => k is Trik.Snow or Trik.Rain or Trik.Fog;
    /// Has a side: wind, or where the light comes from.
    public static bool Sided(Trik k) => Airy(k) || k == Trik.Rays;
    /// Without moments it happens once, at the start of the clip.
    public static bool Short(Trik k) => k is Trik.Push or Trik.Punch or Trik.Flash;
    /// Can happen at chosen moments. Those that are not short also work over the whole clip.
    public static bool Timed(Trik k) => Short(k) || k is Trik.Shake or Trik.Glitch or Trik.Negative or Trik.Lightning;
    /// Needs a person found in the picture.
    public static bool Personal(Trik k) => k is Trik.Soft or Trik.Solo;
    public static double Usual(Trik k) => k is Trik.Snow or Trik.Rain ? 0.6 : 0.5;
    public static Trick Fresh(Trik k) => new(k, Usual(k));

    public bool Valid => Power is > 0 and <= 1 && Side is >= -1 and <= 1 && (Side == 0 || Sided(Kind)) && (!Behind || Airy(Kind)) && Hits.Count <= MostHits && (Hits.Count == 0 || Timed(Kind))
        && Hits.All(h => h is >= 0 and < 360000) && Hits.Zip(Hits.Skip(1)).All(p => p.First < p.Second);
}

/// An effect as it stands at one moment. Since: seconds from the last chosen moment, Count: which one it was.
public readonly record struct TrickNow(Trik Kind, double Power, double Side = 0, double? Since = null, int Count = 0, bool Behind = false);

public sealed partial record Clip
{
    public Many<Trick> Tricks { get; init; }
    public Worn? Worn { get; init; }
    /// The look at the end of the clip, when colour changes over its time.
    public Grade? GradeEnd { get; init; }

    public bool TricksValid => Tricks.Count <= Trick.Most && Tricks.Select(t => t.Kind).Distinct().Count() == Tricks.Count && Tricks.All(t => t.Valid);
    public Trick? Find(Trik k) => Tricks.FirstOrDefault(t => t.Kind == k);
    public Clip With(Trick t)
    {
        for (var i = 0; i < Tricks.Count; i++) if (Tricks[i].Kind == t.Kind) return this with { Tricks = Tricks.With(i, t) };
        return Tricks.Count < Rdzen.Trick.Most ? this with { Tricks = Tricks.Add(t) } : this;
    }
    public Clip Without(Trik k) => this with { Tricks = [.. Tricks.Where(t => t.Kind != k)] };
    /// Moments of the clip's own time, for those that lie in it.
    public List<double> Hits(Trick t) => [.. t.Hits.Where(h => h >= Start - 0.0005 && h < End).Select(h => Moment(Math.Max(Start, h)))];
    /// From moments of the clip's own time.
    public Many<double> Pinned(IEnumerable<double> times)
    {
        List<double> all = [];
        foreach (var t in times.Order()) if (t >= 0 && t < Length && Source(t) is var s && (all.Count == 0 || s > all[^1] + 0.001)) all.Add(s);
        return [.. all.Take(Rdzen.Trick.MostHits)];
    }
    /// How strongly earlier pictures show through.
    public double Echo => Find(Trik.Echo)?.Power ?? 0;

    /// t: seconds from the start of the clip.
    public List<TrickNow> TricksNow(double t)
    {
        List<TrickNow> all = [];
        foreach (var x in Tricks)
        {
            var shortly = Rdzen.Trick.Short(x.Kind);
            if (x.Hits.Count == 0 && !shortly) { all.Add(new(x.Kind, x.Power, x.Side, Behind: x.Behind)); continue; }
            var hits = x.Hits.Count == 0 ? [0] : Hits(x);
            var i = hits.FindLastIndex(h => h <= t + 0.0005);
            if (i >= 0) all.Add(new(x.Kind, x.Power, x.Side, Math.Max(0, t - hits[i]), i, x.Behind));
        }
        return all;
    }

    // MARK: colour over time

    /// part: 0 at the start of the clip, 1 at its end.
    public Grade Tinted(double part) => GradeEnd == null ? Grade : Grade.Mix(Grade, GradeEnd, part);

    /// Changes one end of the colour. The other keeps to the same LUT and masks.
    public Clip Graded(Grade g, bool end = false) => GradeEnd == null ? this with { Grade = g } : end ? this with { Grade = Grade.Following(g, GradeEnd), GradeEnd = g } : this with { Grade = g, GradeEnd = GradeEnd.Following(g, Grade) };
}
