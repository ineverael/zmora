using System.Collections.Immutable;
using System.Text.Json.Nodes;

namespace Zmora.Rdzen;

/// What is known about a film or a song before it is played. Width and height are those of the upright picture, zero for sound alone.
public sealed record Media(string Path, int Width, int Height, double Duration, double Fps, int Turn, Transfer Transfer, bool HasAudio, string Codec, double Start)
{
    public string Name => Rdzen.Still.Name(System.IO.Path.GetFileName(Path));
    /// Made of a photo.
    public bool Still => Rdzen.Still.Made(Path);
    public bool HasPicture => Width > 0;
    /// A file named in the project that is not on this computer.
    public bool Missing => Codec == "";
    /// More than 8 bits, and marked as a log recording usually is.
    public bool Ten { get; init; }
    public bool Log { get; init; }
}

/// A part of a film. Start and end are moments of the film itself, every other time is that of the axis.
public sealed partial record Clip(Media Media, Grade Grade)
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public double Start { get; init; }
    public double End { get; init; } = Media.Duration;
    public double Volume { get; init; } = 1;
    public bool Muted { get; init; }
    public double FadeIn { get; init; }
    public double FadeOut { get; init; }
    // Speed changes evenly from the start through the knots to the end. Equal values mean constant speed.
    public double Speed { get; init; } = 1;
    public double SpeedEnd { get; init; } = 1;
    public ImmutableArray<Knot> Knots { get; init; } = [];
    /// Framing by format, at the start of the clip and, when the frame moves, at its end.
    public ImmutableDictionary<string, Framing> Frames { get; init; } = ImmutableDictionary<string, Framing>.Empty;
    public ImmutableDictionary<string, Framing> Ends { get; init; } = ImmutableDictionary<string, Framing>.Empty;
    public ImmutableDictionary<string, Placing> Spots { get; init; } = ImmutableDictionary<string, Placing>.Empty;
    /// How it comes in after the previous clip, on the main track only.
    public Join? Join { get; init; }
    /// Motion blur: the part of one finished frame for which the shutter stays open.
    public double Blend { get; init; }
    /// Zoom blur at the edges, from its strength at the start to the strength at the end, around a point of the picture.
    public double Rush { get; init; }
    public double RushEnd { get; init; }
    public double RushX { get; init; } = 0.5;
    public double RushY { get; init; } = 0.5;
    /// Missing frames of slow motion are made, not repeated.
    public bool Smooth { get; init; }
    public double Steady { get; init; }
    /// How much wind is taken out of its sound.
    public double Wind { get; init; }
    public Gyro? Gyro { get; init; }
    /// The clip as it stands in the project file, with everything only the Mac understands. Never changed in place.
    public JsonObject? Rest { get; init; }

    // MARK: time

    public readonly record struct Stretch(double Time, double Length, double From, double Speed, double SpeedEnd)
    {
        public double Source(double t) => From + Speed * t + (SpeedEnd - Speed) * t * t / (2 * Length);
        public double Moment(double d)
        {
            if (Math.Abs(SpeedEnd - Speed) < 1e-9) return d / Speed;
            var k = (SpeedEnd - Speed) / (2 * Length);
            return 2 * d / (Speed + Math.Sqrt(Math.Max(0, Speed * Speed + 4 * k * d)));
        }
    }
    /// Only knots inside the clip count. Trimming may leave some outside, and pulling the edge back brings them to life.
    public IEnumerable<Knot> Inner => Knots.Where(k => k.At > Start + 0.001 && k.At < End - 0.001);
    public bool Curved => Inner.Any();
    public bool Constant => Speed == SpeedEnd && !Curved;
    public bool Plain => Speed == 1 && Constant;
    public List<Stretch> Stretches
    {
        get
        {
            List<Stretch> all = [];
            var a = new Knot(Start, Speed);
            double t = 0;
            foreach (var b in Inner.Append(new(End, SpeedEnd)))
            {
                all.Add(new(t, 2 * (b.At - a.At) / (a.Speed + b.Speed), a.At, a.Speed, b.Speed));
                t += all[^1].Length;
                a = b;
            }
            return all;
        }
    }
    public double Span => End - Start;
    public double Length => Plain ? Span : Stretches.Sum(s => s.Length);
    public double Slowest => Inner.Select(k => k.Speed).Append(Speed).Append(SpeedEnd).Min();
    public double Fastest => Inner.Select(k => k.Speed).Append(Speed).Append(SpeedEnd).Max();

    /// The moment of the film shown at a time of the clip. Beyond its edges it goes on at their speed.
    public double Source(double t)
    {
        if (Plain || t <= 0) return Start + Speed * t;
        var all = Stretches;
        var s = all.FindLast(x => x.Time <= t);
        var past = t - all[^1].Time - all[^1].Length;
        return past > 0 ? End + past * SpeedEnd : s.Source(Math.Min(s.Length, t - s.Time));
    }
    public double Rate(double t)
    {
        var s = t <= 0 ? new(0, 1, 0, Speed, Speed) : Stretches.FindLast(x => x.Time <= t);
        return s.Speed + (s.SpeedEnd - s.Speed) * Math.Min(1, (t - s.Time) / s.Length);
    }
    /// The other way round.
    public double Moment(double source)
    {
        if (Plain || source <= Start) return (source - Start) / Speed;
        if (source >= End) return Length + (source - End) / SpeedEnd;
        var s = Stretches.FindLast(x => x.From <= source);
        return s.Time + s.Moment(source - s.From);
    }

    /// The same material between two moments of the clip.
    public Clip Part(double a, double b)
    {
        var c = this;
        if (a > 0) c = c with { Join = null, Start = Source(a), Speed = Rate(a), Rush = Rushing(a), Frames = Frames.SetItems(Ends.Keys.Select(k => KeyValuePair.Create(k, Frame(k, a / Length)))) };
        if (b < Length) c = c with { End = Source(b), SpeedEnd = Rate(b), RushEnd = Rushing(b), Ends = Ends.SetItems(Ends.Keys.Select(k => KeyValuePair.Create(k, Frame(k, b / Length)))) };
        if (GradeEnd != null) c = c with { Grade = a > 0 ? Tinted(a / Length) : c.Grade, GradeEnd = b < Length ? Tinted(b / Length) : GradeEnd };
        if (!Knots.IsEmpty) c = c with { Knots = [.. c.Inner] };
        return c.Trimmed;
    }
    double Rushing(double t) => Rush == RushEnd ? Rush : Rush + (RushEnd - Rush) * t / Length;
    /// How many different frames fall into one open shutter.
    public int Samples(int fps) => Math.Clamp((int)Math.Round(Fastest * Media.Fps / fps * Blend, MidpointRounding.AwayFromZero), 1, 8);
    /// Fades never longer than the clip.
    internal Clip Trimmed => this with { FadeIn = Math.Min(FadeIn, Length), FadeOut = Math.Min(FadeOut, Length) };

    public Clip With(Pace p) => this with { Speed = p.Points[0].Speed, SpeedEnd = p.Points[^1].Speed, Knots = [.. p.Points.Skip(1).SkipLast(1).Select(k => new Knot(Start + k.At * Span, k.Speed))] };

    // MARK: place in the frame

    /// part: 0 at the start of the clip, 1 at its end.
    public Framing Frame(string key, double part)
    {
        var a = Frames.GetValueOrDefault(key) ?? Slot.Of(key);
        return Ends.TryGetValue(key, out var b) ? Framing.Mix(a, b, part) : a;
    }
    public Framing Frame(Slot s) => Frame(s.Key, 0);
    public Clip With(Slot s, Framing f) => this with { Frames = f == s.Standard ? Frames.Remove(s.Key) : Frames.SetItem(s.Key, f) };
    public Clip WithEnd(Slot s, Framing? f) => this with { Ends = f == null ? Ends.Remove(s.Key) : Ends.SetItem(s.Key, f) };
    public Placing Place(Slot s) => Spots.GetValueOrDefault(s.Key) ?? new();
    public Clip With(Slot s, Placing p) => this with { Spots = p == new Placing() ? Spots.Remove(s.Key) : Spots.SetItem(s.Key, p) };
    /// Only its film, time and sound.
    internal Clip Bare => this with { Grade = new(), GradeEnd = null, Worn = null, Tricks = [], Looks = [], Rest = null, Join = null, Frames = Frames.Clear(), Ends = Ends.Clear(), Spots = Spots.Clear(), Smooth = false, Steady = 0, Gyro = null, Blend = 0, Rush = 0, RushEnd = 0, RushX = 0.5, RushY = 0.5, Trail = null, FrameFollows = false, SpotFollows = false, Erased = [] };
    /// A placed picture leaves what is below it visible.
    public bool Covers(Slot s) => !Spots.ContainsKey(s.Key);
}

/// Sound under the clips, or a picture over them. An anchored one travels with its clip, music keeps its place on the axis.
public sealed record Layer(bool Sound, Clip Clip)
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public Guid? Anchor { get; init; }
    public double At { get; init; }
    public double Limit { get; init; } = Clip.Media.Duration;
    public int? Row { get; init; }
    public bool Locked { get; init; }
    public bool Off { get; init; }
    /// Part of the screen, nothing means the whole frame.
    public Pane? Pane { get; init; }
    /// Heard while editing, left out of the finished film.
    public bool Guide { get; init; }
    /// How much quieter this sound gets under speech.
    public double Duck { get; init; }
    public JsonObject? Rest { get; init; }
}

/// A moment of the recording inside one clip, so cuts and moves need no correction.
public readonly record struct Pin(Guid Clip, double Source);
public enum TitleLook { Plain, Box, Big }
public enum TitlePlace { Top, Middle, Bottom }

public sealed record Title(string Text, Pin Pin)
{
    public const int Most = 300;
    public Guid Id { get; init; } = Guid.NewGuid();
    public double Length { get; init; } = 3;
    public TitleLook Look { get; init; }
    public TitlePlace Place { get; init; } = TitlePlace.Bottom;
    /// The middle of the text in parts of the frame, when it lies elsewhere than the three usual places.
    public (double X, double Y)? Spot { get; init; }
    public double Size { get; init; } = 1;
    public bool Gold { get; init; }
    public bool Soft { get; init; } = true;
    /// A person in the picture covers it.
    public bool Behind { get; init; }
    public JsonObject? Rest { get; init; }
    public bool Valid => !string.IsNullOrWhiteSpace(Text) && Text.Length <= Most && double.IsFinite(Pin.Source) && Length is >= 0.2 and <= 3600 && Size is >= 0.5 and <= 2 && (Spot is null or { X: >= 0 and <= 1, Y: >= 0 and <= 1 });
    public string Line => string.Join(" ", Text.Split(['\n', '\r'], StringSplitOptions.RemoveEmptyEntries));
}

public sealed record Marker(string Name, Pin Pin)
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public JsonObject? Rest { get; init; }
}

/// Seconds of the axis.
public sealed record Fragment(double From, double To)
{
    public bool Valid => double.IsFinite(From) && double.IsFinite(To) && From >= 0 && To - From >= 0.1;
}

public enum Shape { Wide, Tall, Portrait, Square }
public enum Cut { First, Last, Split }

/// Clips one after another, sounds under them and titles over them. The rules are those of Edycja, Przesuwanie, Zamiana and Napisy.swift.
public sealed partial record Montage(IReadOnlyList<Clip> Clips)
{
    /// The part of the axis that is exported alone.
    public Fragment? Chosen { get; init; }
    /// The fragment as far as the film reaches now. Nothing when cutting left too little of it.
    public Fragment? Part => Chosen is { } f && Math.Min(f.To, Length) is var b && b - f.From >= 0.1 && (f.From > 0 || b < Length) ? new(f.From, b) : null;
    const double Least = 0.1;       // the shortest clip left by trimming, as on the Mac
    /// A new montage takes its shape from the first films.
    public static readonly Montage Empty = new([]) { Suit = true };

    public IReadOnlyList<Media> Library { get; init; } = [.. Clips.Select(c => c.Media).Distinct()];
    public IReadOnlyList<Media> Music { get; init; } = [];
    public IReadOnlyList<Layer> Layers { get; init; } = [];
    public IReadOnlyList<Title> Titles { get; init; } = [];
    public IReadOnlyList<Marker> Marks { get; init; } = [];
    public IReadOnlyList<Bars> Bars { get; init; } = [];
    public string? Name { get; init; }
    public Shape Shape { get; init; } = Clips.Count > 0 && Clips[0].Media.Height > Clips[0].Media.Width ? Shape.Tall : Shape.Wide;
    public int Fps { get; init; } = Clips.Count > 0 && Clips[0].Media.Fps > 45 ? 60 : 30;
    /// Meant for 4K. The preview does not depend on it.
    public bool Four { get; init; }
    public bool Suit { get; init; }
    // Switches of the main track.
    public bool Locked { get; init; }
    public bool Hidden { get; init; }
    public bool Silent { get; init; }
    /// The project file it came from. Never changed in place.
    public JsonObject? Rest { get; init; }
    public double Length => Clips.Sum(c => c.Length);

    public static (int Width, int Height) Size(Shape s) => s switch { Shape.Tall => (1080, 1920), Shape.Portrait => (1080, 1350), Shape.Square => (1080, 1080), _ => (1920, 1080) };
    public (int Width, int Height) Size(bool large) => Size(Shape) is var (w, h) && large ? (w * 2, h * 2) : (w, h);

    public double Start(int index) => Clips.Take(index).Sum(c => c.Length);
    public int Index(Guid id) { for (var i = 0; i < Clips.Count; i++) if (Clips[i].Id == id) return i; return -1; }

    /// Which clip is on screen, and where in it. The end of the film belongs to the last clip.
    public (int Index, double Local) Find(double t)
    {
        t = Math.Max(0, t);
        for (var i = 0; i < Clips.Count; i++)
        {
            if (t < Clips[i].Length || i == Clips.Count - 1) return (i, Math.Min(t, Clips[i].Length));
            t -= Clips[i].Length;
        }
        return (0, 0);
    }

    /// The clip goes on exactly where the previous one stopped, as after a split, so the film can simply play on.
    public bool Continues(int i) => i > 0 && i < Clips.Count && Clips[i].Join == null && Clips[i].Media.Path == Clips[i - 1].Media.Path && Math.Abs(Clips[i].Start - Clips[i - 1].End) < 0.0005;

    // Everything below gives a new montage, so undoing is only going back to the old one.

    // MARK: library

    /// music: films too give only their sound.
    public Montage Import(IEnumerable<Media> files, bool music = false)
    {
        List<Media> films = [.. Library], songs = [.. Music];
        foreach (var m in files) if ((m.HasPicture && !music ? films : songs) is var to && to.All(x => x.Path != m.Path)) to.Add(m);
        var next = this with { Library = films, Music = songs };
        var known = films.Where(f => !f.Missing).ToList();
        if (!Suit || known.Count == 0) return next;
        // Photos do not decide while there are films, and never about 4K.
        if (known.Any(f => !f.Still)) known.RemoveAll(f => f.Still);
        bool Most(Func<Media, bool> f) => known.Count(f) * 2 > known.Count;
        return next with { Suit = false, Shape = Most(m => m.Height > m.Width * 1.1) ? Shape.Tall : Shape.Wide, Fps = Most(m => m.Fps >= 49) ? 60 : 30, Four = Most(m => !m.Still && Math.Min(m.Width, m.Height) >= 2000) };
    }

    public bool Uses(Media m) => Clips.Any(c => c.Media.Path == m.Path) || Layers.Any(l => l.Clip.Media.Path == m.Path);

    /// Only the entry goes. The file on the disk is never touched.
    public Montage Forget(Media m)
    {
        if (Uses(m)) throw new Failure(Tr("Ten plik jest na osi. Najpierw usuń go z montażu."));
        return this with { Library = [.. Library.Where(x => x.Path != m.Path)], Music = [.. Music.Where(x => x.Path != m.Path)] };
    }

    // MARK: cutting

    Montage With(int i, params Clip[] clips) => this with { Clips = [.. Clips.Take(i), .. clips, .. Clips.Skip(i + 1)] };

    /// Puts a part of a film before the clip of this number.
    public Montage Insert(Media m, double from, double to, int at)
    {
        if (!(from >= 0) || to > m.Duration + 0.001 || !(to - from >= 0.001)) throw new Failure(Tr("Wybierz prawidłowy fragment filmu."));
        var clip = new Clip(m, new()) { Start = from, End = to };
        at = Math.Clamp(at, 0, Clips.Count);
        return this with { Library = Library.Any(x => x.Path == m.Path) ? Library : [.. Library, m], Clips = [.. Clips.Take(at), clip, .. Clips.Skip(at)] };
    }

    /// Cuts the clip under the moment, or drops what lies in it before the moment or after it.
    public Montage Do(Cut cut, double t)
    {
        var (i, local) = Find(t);
        if (Clips.Count == 0 || local < 0.05 || Clips[i].Length - local < 0.05) throw Edge();
        var c = Clips[i];
        if (cut != Cut.Split) return Shorten(i, cut == Cut.First, cut == Cut.First ? local : local - c.Length, true);
        Free(i);
        var left = c.Part(0, local) with { FadeOut = 0 };
        var right = c.Part(local, c.Length) with { Id = Guid.NewGuid(), FadeIn = 0 };
        // The new clip takes over what lies in it.
        Pin Moved(Pin p) => p.Clip == c.Id && p.Source >= right.Start - 0.0005 ? new(right.Id, p.Source) : p;
        IEnumerable<Layer> Divide(Layer l)
        {
            if (l.Anchor != c.Id) return [l];
            var around = Bound(l, c);
            if (l.At >= local || around && l.At >= local - 0.001) return [l with { Anchor = right.Id, At = Math.Max(0, l.At - local) }];
            if (!Detached(l, c) && !around || l.At + l.Clip.Length <= local + 0.001) return [l];
            return
            [
                l with { Clip = l.Clip.Part(0, local - l.At) with { FadeOut = 0 } },
                l with { Id = Guid.NewGuid(), Anchor = right.Id, At = 0, Clip = l.Clip.Part(local - l.At, l.Clip.Length) with { Id = Guid.NewGuid(), FadeIn = 0 } }
            ];
        }
        return (With(i, left, right) with { Layers = [.. Layers.SelectMany(Divide)] }).Pins(Moved);
    }

    /// Moves everything that is pinned to moments of recordings.
    Montage Pins(Func<Pin, Pin> to) => this with
    {
        Titles = [.. Titles.Select(x => x with { Pin = to(x.Pin) })], Marks = [.. Marks.Select(x => x with { Pin = to(x.Pin) })], Bars = [.. Bars.Select(x => x with { Pin = to(x.Pin) })]
    };

    internal static Failure Edge() => new(Tr("Ustaw głowicę wewnątrz wybranego ujęcia, co najmniej 0,05 s od brzegu."));

    /// Moves an edge of a clip to a moment of its film. Later clips follow, so no gap appears.
    public Montage Trim(int i, bool start, double source) => Shorten(i, start, Clips[i].Moment(source) - (start ? 0 : Clips[i].Length), false);

    /// by: seconds of the axis the edge goes to the right. A curve keeps its shape, a new part simply goes on at the speed of the edge.
    static Clip Trimmed(Clip c, bool start, double by, double most, double least = Least)
    {
        least = Math.Min(least, c.Length);
        if (start)
        {
            if (by >= 0) return c.Part(Math.Min(by, c.Length - least), c.Length);
            var n = c with { Start = Math.Max(0, c.Start + by * c.Speed) };
            return c.Curved && n.Start < c.Start - 0.002 && c.Knots.Length < Knot.Most ? n with { Knots = [new(c.Start, c.Speed), .. c.Inner] } : n;
        }
        if (by <= 0) return c.Part(0, Math.Max(least, c.Length + by));
        var e = c with { End = Math.Min(Math.Max(c.End, most), c.End + by * c.SpeedEnd) };
        return c.Curved && e.End > c.End + 0.002 && c.Knots.Length < Knot.Most ? e with { Knots = [.. c.Inner, new(c.End, c.SpeedEnd)] } : e;
    }

    /// cut: everything that hangs on the dropped part goes with it, not only the clip's own sound.
    Montage Shorten(int i, bool start, double by, bool cut)
    {
        Free(i);
        var old = Clips[i];
        var c = Trimmed(old, start, by, old.Media.Duration, cut ? 0 : Least) with { Join = old.Join };
        double lost = start ? old.Length - c.Length : 0, begin = Start(i);
        Layer? Follow(Layer l)
        {
            if (l.Anchor != old.Id) return l;
            var own = Detached(l, old) || Bound(l, old);
            if (start)
            {
                l = l with { At = l.At - lost };
                if (l.At >= 0) return l;
                if (lost <= 0 || !cut && !own) return l with { At = 0 };
                return l.At + l.Clip.Length > 0.001 ? l with { At = 0, Clip = l.Clip.Part(-l.At, l.Clip.Length) } : null;
            }
            if (c.Length >= old.Length) return l;
            if (own) return l.At >= c.Length - 0.001 ? null : l.At + l.Clip.Length > c.Length ? l with { Clip = l.Clip.Part(0, c.Length - l.At) } : l;
            return cut && l.At >= c.Length ? l with { Anchor = null, At = l.At + begin } : l;
        }
        return With(i, c) with { Layers = [.. Layers.Select(Follow).OfType<Layer>()] };
    }

    public Montage Remove(int i)
    {
        Free(i);
        var c = Clips[i];
        var begin = Start(i);
        return With(i) with
        {
            Layers = [.. Layers.Where(l => !Detached(l, c) && !Bound(l, c)).Select(l => l.Anchor == c.Id ? l with { Anchor = null, At = l.At + begin } : l)],
            Titles = [.. Titles.Where(x => x.Pin.Clip != c.Id)], Marks = [.. Marks.Where(x => x.Pin.Clip != c.Id)], Bars = [.. Bars.Where(x => x.Pin.Clip != c.Id)]
        };
    }

    /// Where a dragged clip lands: after every clip whose middle lies left of the pointer.
    public int Landing(int i, double t) => Enumerable.Range(0, Clips.Count).Count(k => k != i && Start(k) + Clips[k].Length / 2 < t);

    /// The clip whose middle half lies under a moment. Its edges belong to the places between clips.
    public int? Heart(double t, int except = -1)
    {
        if (t < 0 || t >= Length) return null;
        var (k, x) = Find(t);
        return k != except && x > Clips[k].Length * 0.25 && x < Clips[k].Length * 0.75 ? k : null;
    }

    /// to: the place in the film without this clip.
    public Montage Move(int i, int to)
    {
        if (to == i) return this;
        var all = Clips.ToList();
        all.RemoveAt(i);
        all.Insert(Math.Clamp(to, 0, all.Count), Clips[i]);
        return this with { Clips = all };
    }

    public Montage Swap(int i, int k)
    {
        var all = Clips.ToArray();
        // A transition belongs to its place between clips, not to the clip.
        (all[i], all[k]) = (Clips[k] with { Join = Clips[i].Join }, Clips[i] with { Join = Clips[k].Join });
        return this with { Clips = all };
    }

    /// Another film in the same place, with the same length, colour, sound settings and titles. enough: the new film was long enough.
    public Montage Replace(int i, Media m, double from, double to, out bool enough)
    {
        Free(i);
        var old = Clips[i];
        if (!(to - from >= 0.1)) throw new Failure(Tr("Ten film jest za krótki."));
        enough = to - from >= old.Span - 0.001;
        var span = Math.Min(old.Span, to - from);
        double Place(double source) => from + (source - old.Start) * span / old.Span;
        // What the Mac measured in the old picture does not fit the new one.
        var c = old with { Media = m, Start = from, End = from + span, Knots = [.. old.Knots.Select(k => k with { At = Place(k.At) })], Gyro = null, Tricks = [.. old.Tricks.Select(t => t with { Hits = [.. t.Hits.Select(Place).Where(h => h >= 0)] })], Rest = Without(old.Rest, "path", "erased", "trail", "frameFollows", "spotFollows") };
        c = c.Untracked.Trimmed;
        Pin Moved(Pin p) => p.Clip == old.Id ? new(old.Id, Place(p.Source)) : p;
        if (Layers.Any(l => Detached(l, old))) c = c with { Muted = false };
        return (With(i, c) with
        {
            Library = Library.Any(x => x.Path == m.Path) ? Library : [.. Library, m],
            Layers = [.. Layers.Where(l => !Detached(l, old) && (l.Anchor != old.Id || l.At < c.Length - 0.05))]
        }).Pins(Moved);
    }

    internal static JsonObject? Without(JsonObject? rest, params string[] keys)
    {
        if (rest == null) return null;
        var copy = (JsonObject)rest.DeepClone();
        foreach (var k in keys) copy.Remove(k);
        return copy;
    }

    /// Some changes over time from the Mac hang on their clips, and only the Mac knows how to cut them.
    void Free(int i)
    {
        if (Locked) throw new Failure(Shut);
        var id = Clips[i].Id;
        if (Rest != null && Projekt.Tied(Rest, id)) throw new Failure(Tr("Z tym ujęciem wiąże się coś, co zna tylko wersja na Maca. Tu można je przesunąć i zmienić mu kolor, ale przyciąć i usunąć tylko na Macu."));
    }

    // MARK: sounds and other layers

    static bool Detached(Layer l, Clip from) => l.Sound && l.Anchor == from.Id && l.Clip.Media.Path == from.Media.Path;
    /// Lies within its clip and must never run into the next one: wind from the Mac, or a part of a divided screen.
    bool Bound(Layer l, Clip over) => l.Anchor == over.Id && l.At >= 0 && l.At + l.Clip.Length <= over.Length + 0.001
        && (l.Sound ? Library.All(m => m.Path != l.Clip.Media.Path) : l.Pane != null);

    public Layer? LayerOf(Guid? id) => id is { } g ? Layers.FirstOrDefault(l => l.Id == g) : null;
    public bool IsMusic(Layer l) => l.Sound && l.Anchor == null && (Music.Any(m => m.Path == l.Clip.Media.Path) || Library.All(m => m.Path != l.Clip.Media.Path));
    public double Origin(Layer l) => (l.Anchor is { } a && Index(a) is >= 0 and var i ? Start(i) : 0) + l.At;

    /// The part of a layer that lies on the main track, with its place on the axis.
    public (double At, Clip Clip)? Visible(Layer l)
    {
        double start = Origin(l), a = Math.Max(0, start), b = Math.Min(Length, start + l.Clip.Length);
        if (b - a < 1.0 / 60) return null;
        return (a, a == start && b == start + l.Clip.Length ? l.Clip : l.Clip.Part(a - start, b - start));
    }

    Montage Layered(Guid id, Func<Layer, Layer> change)
    {
        if (LayerOf(id) is not { } l) return this;
        if (l.Locked) throw new Failure(Shut);
        return this with { Layers = [.. Layers.Select(x => x.Id == id ? change(x) : x)] };
    }
    public Montage Change(Guid layer, Func<Layer, Layer> change) => Layered(layer, change);

    (Guid?, double) Hook(double t)
    {
        if (Clips.Count == 0) return (null, t);
        var (i, local) = Find(t);
        return (Clips[i].Id, local);
    }

    public Montage AddMusic(Media m, double t, out Guid id)
    {
        if (!m.HasAudio) throw new Failure(Tr("Ten plik nie ma dźwięku."));
        var l = new Layer(true, new(m, new())) { At = Math.Max(0, Math.Min(t, Length - 0.05)) };
        id = l.Id;
        return this with { Layers = [.. Layers, l] };
    }

    public Montage DetachSound(int i, out Guid id)
    {
        Free(i);
        var c = Clips[i];
        if (c.Muted) throw new Failure(Tr("To ujęcie jest wyciszone."));
        if (!c.Media.HasAudio) throw new Failure(Tr("To ujęcie nie ma dźwięku."));
        var l = new Layer(true, c.Bare with { Id = Guid.NewGuid() }) { Anchor = c.Id };
        id = l.Id;
        return With(i, c with { Muted = true }) with { Layers = [.. Layers, l] };
    }

    public Montage RemoveLayer(Guid id)
    {
        if (LayerOf(id) is { Locked: true }) throw new Failure(Shut);
        return this with { Layers = [.. Layers.Where(l => l.Id != id)] };
    }

    public Montage MoveLayer(Guid id, double t) => Layered(id, l =>
    {
        t = Math.Max(0, Math.Min(t, Length - 0.05));
        if (l.Anchor == null) return l with { At = t };
        var (anchor, at) = Hook(t);
        return l with { Anchor = anchor, At = at };
    });

    /// by: seconds the edge goes to the right.
    public Montage TrimLayer(Guid id, bool start, double by) => Layered(id, l =>
    {
        if (start) by = Math.Max(by, -Origin(l));
        var c = Trimmed(l.Clip, start, by, l.Limit);
        return l with { At = l.At + (start ? l.Clip.Length - c.Length : 0), Clip = c };
    });

    public Montage CutLayer(Guid id, double t, Cut cut)
    {
        if (LayerOf(id) is not { } l) return this;
        var x = t - Origin(l);
        if (x < 0.05 || l.Clip.Length - x < 0.05) throw Edge();
        if (cut != Cut.Split) return TrimLayer(id, cut == Cut.First, cut == Cut.First ? x : x - l.Clip.Length);
        if (l.Locked) throw new Failure(Shut);
        var (anchor, at) = l.Anchor == null ? (null, l.At + x) : l.Pane != null ? (l.Anchor, l.At + x) : Hook(t);
        Layer a = l with { Clip = l.Clip.Part(0, x) with { FadeOut = 0 } }, b = l with { Id = Guid.NewGuid(), Anchor = anchor, At = at, Clip = l.Clip.Part(x, l.Clip.Length) with { Id = Guid.NewGuid(), FadeIn = 0 } };
        return this with { Layers = [.. Layers.SelectMany(y => y.Id == id ? new[] { a, b } : [y])] };
    }

    /// Plays another part of a song at the same place of the axis.
    public Montage Slip(Guid id, double start) => Layered(id, l =>
    {
        var c = l.Clip;
        var a = Math.Clamp(start, 0, Math.Max(0, l.Limit - 0.1));
        var end = c.End > l.Limit - 0.01 ? l.Limit : Math.Min(l.Limit, a + c.Span);
        return l with { Clip = c with { Start = a, End = end, Knots = [.. c.Knots.Select(k => k with { At = k.At + a - c.Start })] } };
    });

    /// Rows of sounds, 0 right under the main track, or of pictures, 0 right over it. Locked and switched off ones never share a row with others.
    public Dictionary<Guid, int> Rows(bool sound)
    {
        List<(Layer L, double From, double To, int Row)> all = [];
        foreach (var l in Layers.Where(l => l.Sound == sound))
        {
            double a = Origin(l), b = a + l.Clip.Length;
            bool Meets((Layer L, double From, double To, int Row) x) => a < x.To - 0.001 && b > x.From + 0.001;
            var r = Math.Max(l.Row ?? 0, sound ? 0 : all.Where(Meets).Select(x => x.Row + 1).DefaultIfEmpty(0).Max());
            while (all.Any(x => x.Row == r && (Meets(x) || x.L.Locked != l.Locked || x.L.Off != l.Off))) r++;
            all.Add((l, a, b, r));
        }
        var used = all.Select(x => x.Row).Distinct().Order().ToList();
        return all.ToDictionary(x => x.L.Id, x => used.IndexOf(x.Row));
    }

    /// Changes every layer of one row. Rows stay as they are seen.
    public Montage ChangeRow(bool sound, int row, Func<Layer, Layer> change)
    {
        var rows = Rows(sound);
        return this with { Layers = [.. Layers.Select(l => l.Sound != sound ? l : (rows[l.Id] == row ? change(l) : l) with { Row = rows[l.Id] })] };
    }

    public static string Shut => Tr("Ta ścieżka jest zablokowana. Kliknij kłódkę przy ścieżce, żeby ją odblokować.");

    /// Did an edit touch something that the user locked?
    public bool Breaks(Montage old)
    {
        if (old.Locked && !Clips.SequenceEqual(old.Clips)) return true;
        return old.Layers.Where(l => l.Locked).Any(l => LayerOf(l.Id) is not { } n || n.Clip != l.Clip || n.Guide != l.Guide || n.Duck != l.Duck || n.Pane != l.Pane
            || Math.Abs(Origin(n) - old.Origin(l)) > 0.001 && (n.Anchor != l.Anchor || Math.Abs(n.At - l.At) > 0.001));
    }

    // MARK: titles and markers

    public Pin PinAt(double t)
    {
        var (i, local) = Find(t);
        // The very end of a clip shows nothing, so a moment on a cut belongs to the next one.
        if (i + 1 < Clips.Count && Clips[i].Length - local < 0.001) (i, local) = (i + 1, 0);
        return new(Clips[i].Id, Math.Clamp(Clips[i].Source(local), Clips[i].Start, Clips[i].End));
    }

    /// Where a pinned moment lies on the axis, or nothing when it was cut off.
    public double? Moment(Pin p) => Index(p.Clip) is >= 0 and var i && p.Source >= Clips[i].Start - 0.0005 && p.Source < Clips[i].End + 0.0005
        ? Start(i) + Clips[i].Moment(Math.Clamp(p.Source, Clips[i].Start, Clips[i].End)) : null;

    /// Start and end on the axis. A title whose beginning was cut off starts with its clip.
    public (double From, double To)? Shown(Title t) => Shown(t.Pin, t.Length);
    (double From, double To)? Shown(Pin pin, double length)
    {
        if (Index(pin.Clip) is not (>= 0 and var i) || pin.Source >= Clips[i].End - 0.0005) return null;
        var c = Clips[i];
        var from = Start(i) + Math.Max(0, c.Moment(pin.Source));
        var to = Math.Min(Length, from + length + Math.Min(0, c.Moment(pin.Source)));
        return to - from >= 0.1 ? (from, to) : null;
    }

    public Montage AddTitle(string text, double t, double length, out Guid id)
    {
        if (Length < 0.2) throw new Failure(Tr("Najpierw dodaj ujęcie, nad którym ma być napis."));
        if (Titles.Count >= 2000) throw new Failure(Tr("Ten montaż ma już 2000 napisów."));
        var at = Math.Clamp(t, 0, Length - 0.2);
        var n = new Title(text, PinAt(at)) { Length = Math.Clamp(length, 0.2, Math.Min(3600, Math.Max(0.2, Length - at))) };
        id = n.Id;
        return this with { Titles = [.. Titles, n] };
    }

    public Montage Change(Title t) => this with { Titles = [.. Titles.Select(x => x.Id == t.Id ? t : x)] };

    public Montage MoveTitle(Guid id, double t)
    {
        if (Titles.FirstOrDefault(x => x.Id == id) is not { } n || Shown(n) is not { } s) return this;
        // A title cut at its beginning moves as it is seen.
        if (n.Pin.Source < Clips[Index(n.Pin.Clip)].Start - 0.0005) n = n with { Length = Math.Max(0.2, s.To - s.From) };
        return Change(n with { Pin = PinAt(Math.Clamp(t, 0, Math.Max(0, Length - 0.2))) });
    }

    public Montage TrimTitle(Guid id, bool start, double t)
    {
        if (Titles.FirstOrDefault(x => x.Id == id) is not { } n || Shown(n) is not { } s) return this;
        if (!start)
        {
            var m = MoveTitle(id, s.From);
            return m.Change(m.Titles.First(x => x.Id == id) with { Length = Math.Clamp(Math.Min(t, Length) - s.From, 0.2, 3600) });
        }
        var from = Math.Clamp(t, 0, Math.Max(0, s.To - 0.2));
        return Change(n with { Pin = PinAt(from), Length = Math.Max(0.2, s.To - from) });
    }

    /// Every title that begins before the end of the film, and how many were left out.
    public (Montage, int Lost) AddSubtitles(IEnumerable<(double From, double To, string Text)> all)
    {
        var (m, lost) = (this, 0);
        foreach (var (from, to, text) in all)
            if (from < Length - 0.2 && to - from >= 0.2 && m.Titles.Count < 2000) m = m.AddTitle(text, from, to - from, out _); else lost++;
        return (m, lost);
    }

    public Montage ToggleMark(double t)
    {
        if (Clips.Count == 0) return this;
        if (Marks.FirstOrDefault(m => Moment(m.Pin) is { } x && Math.Abs(x - t) < 0.04) is { } there) return this with { Marks = [.. Marks.Where(m => m != there)] };
        if (Marks.Count >= 2000) return this;
        var k = Marks.Count + 1;
        while (Marks.Any(m => m.Name == Tr($"Znacznik {k}"))) k++;
        return this with { Marks = [.. Marks, new(Tr($"Znacznik {k}"), PinAt(t))] };
    }
}
