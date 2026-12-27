using System.Collections.Immutable;
using System.Globalization;
using System.Security.Cryptography;
using System.Text;

namespace Zmora.Rdzen;

// The rules are those of Propozycja, Dodatki, DodatkiOs and DodatkiEfekty.swift.

public enum Sort { Ujecie, Przebitka, Dzwiek }

/// What the assistant may see and touch: items of the montage cut to the chosen range. No paths and no names leave this place.
public sealed class Reach
{
    /// Label: "2" a clip, "P1" an overlay, "D1" a separate sound. From and To: the allowed part, in the item's own seconds.
    public sealed record Item(string Label, Clip Clip, double Start, double From, double To, Sort Kind)
    {
        public Guid Id => Clip.Id;
        public bool Whole => From < 0.0005 && To > Clip.Length - 0.0005;
        public string Name => Kind switch { Sort.Ujecie => "Ujęcie ", Sort.Przebitka => "Przebitka ", _ => "Dźwięk " } + Label;
    }
    /// A film of the library that the user marked for the assistant.
    public sealed record Film(string Label, Media Media);

    public Montage Montage { get; }
    public (double From, double To)? Range { get; }
    public IReadOnlyList<Film> Films { get; }
    public IReadOnlyList<Film> Tunes { get; }
    public IReadOnlyList<Item> Items { get; }
    public string Revision { get; }
    public double Low => Range?.From ?? 0;
    public double High => Range?.To ?? Montage.Length;

    public Reach(Montage m, (double, double)? range, IReadOnlySet<string> shared)
    {
        (Montage, Range) = (m, range);
        Film[] Marked(IReadOnlyList<Media> all, string letter) => [.. all.Select((f, i) => new Film($"{letter}{i + 1}", f)).Where(f => shared.Contains(f.Media.Path) && !f.Media.Missing)];
        (Films, Tunes) = (Marked(m.Library, "F"), Marked(m.Music, "M"));
        List<Item> all = [];
        void Add(string label, Clip c, double at, Sort kind)
        {
            double a = Math.Max(at, Low), b = Math.Min(at + c.Length, High);
            if (b - a >= 1.0 / 60) all.Add(new(label, c, at, a - at, b - at, kind));
        }
        var names = m.Numbers;
        for (var i = 0; i < m.Clips.Count; i++) Add(names[m.Clips[i].Id], m.Clips[i], m.Start(i), Sort.Ujecie);
        foreach (var l in m.Layers) if (m.Visible(l) is { } v && !(l.Sound && v.Clip.Muted)) Add(names[l.Id], v.Clip, v.At, l.Sound ? Sort.Dzwiek : Sort.Przebitka);
        Items = all;
        var doc = Projekt.Write(m with { Past = [] }, @"C:\x.lumora");
        // The library gets new numbers with every writing.
        foreach (var k in new[] { "sources", "music", "past" }) doc.Remove(k);
        var text = FormattableString.Invariant($"{doc.ToJsonString()}|{Low}|{High}|") + string.Join("|", m.Library.Concat(m.Music).Select(f => f.Path + shared.Contains(f.Path)));
        Revision = Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(text)).AsSpan(0, 5));
    }

    static bool Same(string a, string b) => a.Equals(b, StringComparison.OrdinalIgnoreCase);
    public Item Take(string label) => Items.FirstOrDefault(i => Same(i.Label, label)) ?? throw new Failure($"Nie ma elementu „{Mowa.Cut(label, 12)}” w wybranym zakresie.");
    public Film TakeFilm(string label) => Films.FirstOrDefault(i => Same(i.Label, label)) ?? throw new Failure($"Film „{Mowa.Cut(label, 12)}” nie jest zaznaczony do przejrzenia w zakładce AI.");
    public Film TakeTune(string label) => Tunes.FirstOrDefault(i => Same(i.Label, label)) ?? throw new Failure($"Utwór „{Mowa.Cut(label, 12)}” nie jest zaznaczony do przejrzenia w zakładce AI.");
    public Layer? LayerOf(Item i) => Montage.Layers.FirstOrDefault(l => l.Clip.Id == i.Id);
    /// Is the picture of this item visible at a moment of the axis?
    public bool Seen(Item i, double t) => Montage.Stack(t) is var (main, over) && (i.Kind == Sort.Ujecie ? main : over.Any(l => l.Clip.Id == i.Id));
}

/// Numbers and moments as the user reads them.
static class Mowa
{
    public static string Cut(string s, int n) => s.Length > n ? s[..n] : s;
    public static string Percent(double v) => $"{Math.Round(v * 100, MidpointRounding.AwayFromZero)}%";
    public static string Comma(double v, string format = "0.##") => v.ToString(format, CultureInfo.InvariantCulture).Replace('.', ',');
    public static string Times(double v) => Comma(Math.Round(v, 2)) + "×";
    public static string Clock(double t) => (long)Math.Floor(Math.Max(0, t) * 1000 + 0.501) is var v ? $"{v / 60000:00}:{v / 1000 % 60:00}.{v % 1000:000}" : "";
    public static string Short(double t) => Clock(t).Replace(".000", "");
    public static string Pace(double a, double b) => Math.Abs(a - b) < 0.0005 ? Times(a) : $"{Times(a)} → {Times(b)}";
    public static string Signed(double v) => (v < 0 ? "-" : "+") + Math.Abs(Math.Round(v, 2)).ToString("0.00", CultureInfo.InvariantCulture);
    /// Words from outside, without anything that could disturb the window.
    public static string Clean(string s, int most) => Cut(new string([.. s.Where(c => !char.IsControl(c) && char.GetUnicodeCategory(c) != UnicodeCategory.Format)]).Trim(), most);
    /// Numbers inside messages for the assistant.
    public static string Text(FormattableString s) => FormattableString.Invariant(s);
}

/// The parts of a proposal, so the user can take its cuts and leave its colour.
public enum Part { Shots, Cuts, Colour, Effects, Frame, Sound, Text }

public abstract record Change(Part Part)
{
    /// Clips and overlays it speaks of, so none of them is changed and removed at once.
    public virtual IEnumerable<string> About => [];
    public static string Title(Part p) => p switch
    {
        Part.Shots => "Dodane i zamienione ujęcia", Part.Cuts => "Cięcia i prędkość", Part.Colour => "Kolor i styl", Part.Effects => "Efekty", Part.Frame => "Kadr i format", Part.Sound => "Dźwięk i muzyka", _ => "Napisy, przejścia i pasy"
    };
}
public abstract record OnItem(string Label, Part Part) : Change(Part) { public override IEnumerable<string> About => [Label]; }

/// Motion blur asked for. Settings left out keep their present value.
public sealed record Blur(double? Blend = null, double? Rush = null, double? RushEnd = null, double? X = null, double? Y = null)
{
    public bool Empty => this == new Blur();
    public Clip On(Clip c) => c with { Blend = Blend ?? c.Blend, Rush = Rush ?? c.Rush, RushEnd = RushEnd ?? c.RushEnd, RushX = X ?? c.RushX, RushY = Y ?? c.RushY };
    public static bool Same(Clip a, Clip b) => new[] { a.Blend - b.Blend, a.Rush - b.Rush, a.RushEnd - b.RushEnd, a.RushX - b.RushX, a.RushY - b.RushY }.All(d => Math.Abs(d) < 0.0005);
    /// For a clip that already has these settings.
    public string Text(Clip c)
    {
        List<string> d = [];
        if (Blend != null) d.Add("smuga " + Mowa.Percent(c.Blend));
        if (Rush != null || RushEnd != null) d.Add("pęd " + Mowa.Percent(c.Rush) + (c.Rush == c.RushEnd ? "" : " → " + Mowa.Percent(c.RushEnd)));
        if (X != null || Y != null) d.Add($"środek pędu {Mowa.Percent(c.RushX)} od lewej, {Mowa.Percent(c.RushY)} od góry");
        return string.Join(", ", d);
    }
}
/// Speed of one part of a clip. Times are the clip's own seconds before the whole proposal.
public sealed record Ramp(double From, double To, double Start, double End, Blur Blur);
/// A track from the library. Fields left out take the whole track.
public sealed record Track(double? From, double? To, double At, double Volume, double FadeIn, double? FadeOut, string? Instead);
public sealed record SplitPart(string Film, double From, double Enter, double Start, double End, Framing? Frame, Grade? Grade);
public sealed record Placement(bool Reset, (bool Right, bool Down)? Corner, double? X, double? Y, double? Scale, double? Turn, double? Opacity, bool? Mirror)
{
    public Placing On(Placing old, double w, double h)
    {
        if (Reset) return new();
        var p = old;
        if (Corner is { } c && Placing.Corner(c.Right, c.Down, w, h, Scale ?? 0.35) is var k) p = p with { X = k.X, Y = k.Y, Scale = k.Scale };
        return p with { X = X ?? p.X, Y = Y ?? p.Y, Scale = Scale ?? p.Scale, Turn = Turn ?? p.Turn, Opacity = Opacity ?? p.Opacity, Mirror = Mirror ?? p.Mirror };
    }
    public static string Text(Placing p)
    {
        List<string> d = ["wielkość " + Mowa.Percent(p.Scale)];
        if (p.Turn != 0) d.Add($"obrót {Math.Round(p.Turn)}°");
        if (p.X != 0 || p.Y != 0) d.Add($"przesunięcie w prawo {Mowa.Percent(p.X)}, w dół {Mowa.Percent(p.Y)}");
        if (p.Opacity < 1) d.Add("krycie " + Mowa.Percent(p.Opacity));
        if (p.Mirror) d.Add("odbicie lustrzane");
        return string.Join(", ", d);
    }
}
public sealed record Dressing(Style? Style, string? Label, bool Remove, double? Strength, ImmutableDictionary<string, double> Effects)
{
    public Worn? On(Worn? old)
    {
        if (Remove) return null;
        var w = Style != null ? new(Style) : old ?? throw new Failure("nie ma jeszcze stylu. Podaj pole styl, np. mroczny.");
        var fx = Rdzen.Effects.All.Aggregate(w.Style.Effects, (e, x) => Effects.TryGetValue(x.Word, out var v) ? x.Set(e, v) : e);
        return w with { Strength = Strength ?? w.Strength, Style = w.Style with { Effects = fx } };
    }
    /// names: for the user, who sees the names of their own styles.
    public string Text(bool names)
    {
        if (Remove) return "bez stylu";
        List<string> d = [(Style == null ? "siła stylu" : Label?.StartsWith('U') == true && !names ? "styl " + Label : $"styl „{Style.Name}”") + (Strength is { } s ? " " + Mowa.Percent(s) : Style == null ? " bez zmian" : "")];
        d.AddRange(Rdzen.Effects.All.Where(x => Effects.ContainsKey(x.Word)).Select(x => $"{x.Title.ToLowerInvariant()} {Mowa.Percent(Effects[x.Word])}"));
        return string.Join(", ", d);
    }
}
/// Speeds of a separate sound: its own, those of the picture over it, or from one to another.
public sealed record Tempo(bool Picture, double Start = 1, double End = 1);

/// An ambient sound under a clip. File: the whole recording. From and To are seconds of the clip, Skip of the recording. More: clips after the first one, over which it goes on.
public sealed record Ambient(string Label, Recording Sound, Media File, double? From, double? To, double Skip, double Volume, double? FadeIn, double? FadeOut, Tempo Tempo, IReadOnlyList<string> More);

public sealed record ShapeChange(Shape Shape) : Change(Part.Frame);
public sealed record RateChange(int Fps) : Change(Part.Frame);
public sealed record GradeChange(string Label, Grade From, Grade? To) : OnItem(Label, Part.Colour);
public sealed record SoundChange(string Label, double? Volume, double? FadeIn, double? FadeOut) : OnItem(Label, Part.Sound);
public sealed record RemoveChange(string Label, double From, double To) : OnItem(Label, Part.Cuts);
public sealed record SpeedChange(string Label, IReadOnlyList<Ramp> Ramps) : OnItem(Label, Part.Cuts);
public sealed record BlurChange(string Label, Blur Blur) : OnItem(Label, Part.Cuts);
/// A whole clip or overlay.
public sealed record DropChange(string Label) : Change(Part.Cuts);
public sealed record FrameChange(string Label, Framing? Framing, bool End) : OnItem(Label, Part.Frame);
public sealed record AddChange(string Film, double From, double To, Framing? Framing) : Change(Part.Shots);
public sealed record AmbientChange(string Label, Ambient Sound) : OnItem(Label, Part.Sound) { public override IEnumerable<string> About => Sound.More.Prepend(Label); }
public sealed record SilenceChange(string Label) : Change(Part.Sound);
public sealed record TempoChange(string Label, Tempo Tempo) : OnItem(Label, Part.Sound);
public sealed record MusicChange(string Tune, Track Track) : Change(Part.Sound);
public sealed record SplitChange(string Label, Panes Layout, double Gap, bool White, double? Until, IReadOnlyList<SplitPart> Parts) : OnItem(Label, Part.Shots);
public sealed record UnsplitChange(string Label) : Change(Part.Shots);
/// A new title over a clip, or changes to one that is already there. Times in seconds of the clip.
public sealed record TitleChange(string? Label, string? Element, string? Text, double? From, double? To, TitlePlace? Place, TitleLook? Look, double? Size, bool? Gold, bool? Behind = null) : Change(Part.Text) { public override IEnumerable<string> About => Element == null ? [] : [Element]; }
public sealed record UntitleChange(string Label) : Change(Part.Text);
public sealed record JoinChange(string Label, Join? Join) : OnItem(Label, Part.Text);
public sealed record MarkChange(string Label, double At, string Name) : OnItem(Label, Part.Text);
/// Without items: everything in the allowed range.
public sealed record StyleChange(IReadOnlyList<string>? Items, Dressing Style) : Change(Part.Colour) { public override IEnumerable<string> About => Items ?? []; }
public sealed record KeepStyleChange(string Label, string Name) : OnItem(Label, Part.Colour);
public sealed record KeepLookChange(string Label, string Name) : OnItem(Label, Part.Colour);
public sealed record WearLookChange(string Label, int Number) : OnItem(Label, Part.Colour);
public sealed record SteadyChange(string Label, double? Strength, bool? Gyro, double? Most, double? Straight, double? Level, bool? Rows, double? Repair) : OnItem(Label, Part.Frame);
/// No trail: the end of following.
public sealed record TrackChange(string Label, Trail? Trail, bool? Frame, bool? Spot, bool? Masks) : OnItem(Label, Part.Frame);
/// A thing taken out after a trial, and one brought back.
public sealed record EraseChange(string Label, Erase Erase, bool Good) : OnItem(Label, Part.Frame);
public sealed record UneraseChange(string Label, int Number) : OnItem(Label, Part.Frame);
public sealed record WindChange(string Label, double Power) : OnItem(Label, Part.Sound);
public sealed record SmoothChange(string Label, bool On) : OnItem(Label, Part.Cuts);
public sealed record DuckChange(string Label, double Power) : OnItem(Label, Part.Sound);
public sealed record GuideChange(string Label, bool On) : OnItem(Label, Part.Sound);
public sealed record MetroChange(Metro? Metro) : Change(Part.Sound);
/// The song was listened to before, the plan says which pieces of it stay.
public sealed record FitChange(string Label, Refit.Plan Plan) : OnItem(Label, Part.Sound);
/// Nothing means the whole film.
public sealed record FragmentChange(Fragment? Fragment) : Change(Part.Cuts);
public sealed record SwapChange(string Label, string Other) : OnItem(Label, Part.Shots) { public override IEnumerable<string> About => [Label, Other]; }
public sealed record ReplaceChange(string Label, string Film, double From) : OnItem(Label, Part.Shots);
public sealed record BarsChange(string? Label, string? Element, string? Over, double? From, double? To, bool Cinema, double? Height, double? In, double? Out) : Change(Part.Text) { public override IEnumerable<string> About => new[] { Element, Over }.OfType<string>(); }
public sealed record UnbarsChange(string Label) : Change(Part.Text);
public sealed record PlaceChange(string Label, Placement Placement) : OnItem(Label, Part.Frame);
public sealed record RowChange(string Label, int Row, double? At) : OnItem(Label, Part.Shots);
public sealed record TurnChange(string Label, bool On, bool? Sound) : OnItem(Label, Part.Frame);
public sealed record LockChange(string Label) : OnItem(Label, Part.Frame);
public sealed record CurveChange(string Label, Pace Pace) : OnItem(Label, Part.Cuts);
public sealed record SlideChange(string Label, double By) : OnItem(Label, Part.Cuts);
public sealed record RollChange(string Label, double By) : OnItem(Label, Part.Cuts);
/// Times: seconds from the start of the clip as it is now, empty: without moments.
public sealed record TrickChange(IReadOnlyList<string> Items, Trik Kind, double? Power, double? Side, IReadOnlyList<double>? Times, bool? Behind = null) : Change(Part.Effects) { public override IEnumerable<string> About => Items; }
public sealed record UntrickChange(IReadOnlyList<string> Items, Trik? Kind) : Change(Part.Effects) { public override IEnumerable<string> About => Items; }

public sealed partial record Montage
{
    /// One name for the user, on the axis, and for the assistant: 1, 2… clips, P1… overlays, D1… separate sounds.
    public Dictionary<Guid, string> Numbers
    {
        get
        {
            Dictionary<Guid, string> d = [];
            for (var i = 0; i < Clips.Count; i++) d[Clips[i].Id] = $"{i + 1}";
            int over = 0, sound = 0;
            foreach (var l in Layers) d[l.Id] = l.Sound ? $"D{++sound}" : $"P{++over}";
            return d;
        }
    }
    /// An added sound that lies under a clip, neither music nor the clip's own.
    public bool IsAmbient(Layer l) => l.Sound && l.Anchor != null && Library.All(m => m.Path != l.Clip.Media.Path);

    /// The start stays in place. The end moves with the speed, but never into the next clip. early: the recording is too short to reach the previous end.
    public Montage Paced(Guid layer, Tempo tempo, out bool early)
    {
        var l = LayerOf(layer) ?? throw new Failure(Tr("Brak dźwięku."));
        var c = l.Clip;
        var host = l.Anchor is { } a && Index(a) is >= 0 and var i ? Clips[i] : null;
        double was = c.Length, spare = Math.Max(c.End, l.Limit) - c.Start, room = host == null ? double.PositiveInfinity : host.Length - l.At, length, used;
        if (room <= 0.05) throw new Failure(Tr("Ten dźwięk zaczyna się poza swoim ujęciem."));
        if (tempo.Picture)
        {
            if (host == null) throw new Failure(Tr("Ten dźwięk nie należy do żadnego ujęcia."));
            var from = host.Source(l.At);
            double Far(double span) => from + span >= host.End - 0.0001 ? room : host.Moment(from + span) - l.At;
            length = Math.Min(room, Math.Min(Math.Max(was, Far(c.Span)), Far(spare)));
            used = Math.Min(spare, host.Source(l.At + length) - from);
            var part = host.Part(l.At, l.At + length);
            c = c with { Speed = host.Rate(l.At), SpeedEnd = host.Rate(l.At + length), Knots = [.. part.Inner.Select(k => new Knot(c.Start + k.At - from, k.Speed))] };
        }
        else
        {
            var mean = (tempo.Start + tempo.End) / 2;
            length = Math.Min(room, Math.Min(Math.Max(was, c.Span / mean), spare / mean));
            used = length * mean;
            c = c with { Speed = tempo.Start, SpeedEnd = tempo.End, Knots = [] };
        }
        early = length < Math.Min(was, room) - 0.02;
        return Change(layer, x => x with { Clip = (c with { End = c.Start + Math.Min(used, spare) }).Trimmed });
    }
}

/// A suggestion waits for the user. Nothing here touches the open montage.
public sealed class Proposal
{
    public enum State { Czeka, Przyjeta, Odrzucona, Niewazna }
    public Guid Id { get; private init; } = Guid.NewGuid();
    public string Title { get; }
    public string Reason { get; }
    /// What it was made of, so a part of it can be worked out again.
    public IReadOnlyList<Change> Changes { get; }
    public Reach Reach { get; }
    public Montage Base => Reach.Montage;
    public Montage Result { get; }
    /// For the assistant, with labels in place of names, and the same for the user.
    public IReadOnlyList<string> Lines { get; }
    public IReadOnlyList<string> Shown { get; }
    /// Looks that go to the user's list of styles together with the change.
    public IReadOnlyList<Style> Keeps { get; }

    public IReadOnlyList<Part> Parts => [.. Changes.Select(c => c.Part).Distinct().Order()];
    /// The same proposal with only some of its parts. It is worked out from the beginning, so what is left is always a proper montage.
    public Proposal Taking(IReadOnlySet<Part> some)
    {
        if (some.Count == 0) throw new Failure(Tr("Zaznacz co najmniej jedną część."));
        return Parts.All(some.Contains) ? this : new(Title, Reason, [.. Changes.Where(c => some.Contains(c.Part))], Reach) { Id = Id };
    }

    sealed class Op(Reach.Item item, double from, double to, Ramp? speed)
    {
        public readonly Reach.Item Item = item;
        public double From = from, To = to;
        public readonly Ramp? Speed = speed;
    }

    // The state of the work. The montage is replaced step by step, the reach always tells the times from before the proposal.
    readonly Reach r;
    readonly Montage p;
    Montage n;
    readonly List<string> lines = [], shown = [];
    readonly List<Style> keeps = [];
    readonly HashSet<(string, string)> once = [];

    void Say(string line, string? user = null) { lines.Add(line); shown.Add(user ?? line); }
    /// One kind of change at most once for one item.
    void Once(string what, string label, string problem) { if (!once.Add((what, label.ToUpperInvariant()))) throw new Failure(problem); }
    Reach.Item Whole(string label, bool picture = true)
    {
        var i = r.Take(label);
        if (!i.Whole) throw new Failure($"Element {i.Label} wystaje poza wybrany zakres.");
        if (picture && i.Kind == Sort.Dzwiek) throw new Failure($"Element {i.Label} to dźwięk, nie ma obrazu.");
        return i;
    }
    Clip Now(Reach.Item i) => n.ClipOf(i.Id) ?? throw new Failure($"Brak elementu {i.Label}.");
    void Edit(Reach.Item i, Func<Clip, Clip> f) => n = n.Change(i.Id, f);
    bool Timed(string label) => Changes.Any(c => c is RemoveChange or SpeedChange && ((OnItem)c).Label.Equals(label, StringComparison.OrdinalIgnoreCase) || c is DropChange d && d.Label.Equals(label, StringComparison.OrdinalIgnoreCase));
    void Free(Reach.Item i) { if (Timed(i.Label)) throw new Failure($"Element {i.Label} ma w tej propozycji także cięcie lub zmianę prędkości. Zaproponuj to osobno."); }
    Slot Place(Reach.Item i) => new(n.Shape, r.LayerOf(i)?.Pane);
    (Reach.Item, Layer) Song(string label)
    {
        var i = Whole(label, false);
        return i.Kind == Sort.Dzwiek && n.Layers.FirstOrDefault(l => l.Clip.Id == i.Id) is { } l && n.IsMusic(l) ? (i, l) : throw new Failure($"Element {i.Label} to nie muzyka na osi. Podaj np. D1.");
    }

    public Proposal(string title, string reason, IReadOnlyList<Change> changes, Reach reach)
    {
        if (changes.Count is 0 or > 200) throw new Failure("Podaj od 1 do 200 zmian.");
        (Changes, Reach, r, p, n) = (changes, reach, reach, reach.Montage, reach.Montage);

        // The new shape first, because framing belongs to it.
        var shapes = changes.OfType<ShapeChange>().ToList();
        if (shapes.Count > 1) throw new Failure("Podaj jeden format.");
        if (shapes.Count == 1 && shapes[0].Shape != p.Shape) { n = n with { Shape = shapes[0].Shape }; Say($"Format {Slot.Shapes[(int)p.Shape]} → {Slot.Shapes[(int)n.Shape]}"); }
        var rates = changes.OfType<RateChange>().ToList();
        if (rates.Count > 1 || rates.Any(x => x.Fps is not (30 or 60))) throw new Failure("Podaj jedną liczbę klatek: 30 albo 60.");
        if (rates.Count == 1 && rates[0].Fps != p.Fps) { n = n with { Fps = rates[0].Fps }; Say($"Film {p.Fps} → {n.Fps} kl./s"); }

        // Old splits go first, so one proposal can replace them.
        foreach (var c in changes.OfType<UnsplitChange>())
        {
            var i = r.Take(c.Label);
            var owner = i.Kind == Sort.Ujecie ? i.Id : r.LayerOf(i)?.Anchor;
            var old = n.Layers.Where(l => l.Pane != null && l.Anchor == owner).ToList();
            if (owner == null || old.Count == 0) throw new Failure($"Nad elementem {i.Label} nie ma podziału ekranu.");
            if (old.Any(l => r.Items.FirstOrDefault(x => x.Id == l.Clip.Id) is { } x ? !x.Whole : p.Visible(l) != null)) throw new Failure("Podział wystaje poza wybrany zakres.");
            n = n with { Layers = [.. n.Layers.Except(old)] };
            Say($"Ujęcie {p.Numbers[owner.Value]} • usunięcie podziału ekranu");
        }

        // Overlays that go disappear at once, clips after everything that is told in the old times.
        List<Reach.Item> dropped = [];
        foreach (var c in changes.OfType<DropChange>())
        {
            var i = Whole(c.Label, false);
            if (i.Kind == Sort.Dzwiek) throw new Failure("Typ usun_ujecie działa na ujęcia i przebitki. Dźwięk otoczenia usuwa usun_dzwiek, muzykę usuwa użytkownik.");
            if (r.LayerOf(i)?.Pane != null) throw new Failure($"Element {i.Label} to pole podziału ekranu. Cały podział usuwa usun_podzial.");
            Once("drop", i.Label, $"Element {i.Label} jest usuwany dwa razy.");
            if (changes.Any(x => x.About.Contains(i.Label, StringComparer.OrdinalIgnoreCase))) throw new Failure($"Element {i.Label} jest w tej propozycji usuwany i zmieniany.");
            dropped.Add(i);
            if (i.Kind != Sort.Przebitka) continue;
            n = n with { Layers = [.. n.Layers.Where(l => l.Clip.Id != i.Id)] };
            Say($"{i.Name} • usunięcie całej przebitki ({Mowa.Comma(i.Clip.Length, "0.0")} s)");
        }

        List<Op> ops = [];
        foreach (var c in changes.OrderBy(c => c is UnbarsChange ? 0 : 1)) Apply(c, ops, dropped);
        Cuts(ops);
        Gaps(ops, dropped);
        // These change what lies in a place, so they go after everything that speaks of the old one.
        foreach (var c in changes) Late(c);
        foreach (var c in changes.OfType<AddChange>())
        {
            var f = r.TakeFilm(c.Film);
            if (c.From < -0.0005 || c.To > f.Media.Duration + 0.0005 || c.To - c.From < 0.2 || c.Framing?.Valid == false) throw new Failure(Mowa.Text($"Fragment filmu {f.Label} musi leżeć między 0 a {f.Media.Duration:0.000} s i trwać co najmniej 0,2 s."));
            n = n.Insert(f.Media, Math.Max(0, c.From), Math.Min(f.Media.Duration, c.To), n.Clips.Count);
            if (c.Framing != null) n = n.Change(n.Clips[^1].Id, x => x.With(new Slot(n.Shape, null), c.Framing));
            string Line(string name) => $"{name} • dodanie {Mowa.Clock(c.From)}–{Mowa.Clock(c.To)} ({Mowa.Comma(c.To - c.From, "0.0")} s)";
            Say(Line("Film " + f.Label), Line(f.Media.Name));
        }
        foreach (var c in changes.OfType<MusicChange>()) Lay(c);
        if (dropped.Any(i => i.Kind == Sort.Ujecie))
        {
            if (n.Clips.Count == 0) Say("Oś będzie pusta");
            else foreach (var l in n.Layers.Where(l => p.LayerOf(l.Id) != null && p.Visible(l) != null && n.Visible(l) == null)) Say($"{(l.Sound ? "Dźwięk" : "Przebitka")} {p.Numbers[l.Id]} • wypadnie za koniec filmu");
        }
        if (n == p && keeps.Count == 0) throw new Failure("Te ustawienia już obowiązują. Nie ma czego zmieniać.");
        if (n.Breaks(p)) throw new Failure("Ta propozycja zmienia coś na zablokowanej ścieżce. Pomiń te elementy albo poproś użytkownika, żeby kliknął kłódkę przy ścieżce.");
        (Result, Lines, Shown, Keeps, Title, Reason) = (n, lines, shown.ConvertAll(Slowa.Line), keeps, Mowa.Clean(title, 80), Mowa.Clean(reason, 600));
        if (Title == "") throw new Failure("Podaj krótki tytuł propozycji.");
    }

    // MARK: changes in place

    int Written(string label) => Enumerable.Range(0, p.Titles.Count).Where(k => $"N{k + 1}".Equals(label, StringComparison.OrdinalIgnoreCase) && p.Shown(p.Titles[k]) is { } s && s.To > r.Low && s.From < r.High)
        .Cast<int?>().FirstOrDefault() ?? throw new Failure($"Nie ma napisu „{Mowa.Cut(label, 12)}” w wybranym zakresie.");
    Bars Barred(string label) => Enumerable.Range(0, p.Bars.Count).Where(k => $"B{k + 1}".Equals(label, StringComparison.OrdinalIgnoreCase) && p.Shown(p.Bars[k]) is { } s && s.To > r.Low && s.From < r.High)
        .Select(k => n.Bars.FirstOrDefault(b => b.Id == p.Bars[k].Id)).OfType<Bars>().FirstOrDefault() ?? throw new Failure($"Nie ma pasów „{Mowa.Cut(label, 12)}” w wybranym zakresie.");
    static string Line(string text) => Mowa.Cut(string.Join(" ", text.Split('\n', StringSplitOptions.RemoveEmptyEntries)), 60);
    /// Does an overlay lie over this part of the axis?
    bool Covered(double low, double high, IReadOnlyList<Reach.Item> dropped) => p.Layers.Any(l => !l.Sound && dropped.All(d => d.Id != l.Clip.Id) && p.Visible(l) is { } v && v.At < high - 0.001 && v.At + v.Clip.Length > low + 0.001);

    void Apply(Change change, List<Op> ops, List<Reach.Item> dropped)
    {
        switch (change)
        {
            case GradeChange c:
            {
                var i = Whole(c.Label);
                Once("grade", i.Label, $"Dwie korekcje dla elementu {i.Label}.");
                var end = c.To == c.From ? null : c.To;
                if (!c.From.Valid || end?.Valid == false || end?.Matches(c.From) == false) throw new Failure("Nieprawidłowa korekcja koloru. Na końcu ujęcia muszą być te same maski i ten sam LUT co na początku, inne mogą być tylko ustawienia.");
                if (c.From == i.Clip.Grade && end == i.Clip.GradeEnd) break;
                var d = Differences(i.Clip.Grade, c.From);
                // The user reads where the change leads, compared with the beginning.
                if (end != null) d.Add("zmiana w czasie, na końcu: " + string.Join(", ", Differences(c.From, end)));
                else if (i.Clip.GradeEnd != null) d.Add("kolor bez zmiany w czasie");
                Edit(i, x => x with { Grade = c.From, GradeEnd = end });
                Say($"{i.Name} • {(d.Count == 0 ? "drobna zmiana koloru" : string.Join(", ", d))}");
                break;
            }
            case StyleChange c:
            {
                var pictures = r.Items.Where(i => i.Kind != Sort.Dzwiek).ToList();
                var items = c.Items?.Select(l => Whole(l)).ToList() ?? [.. pictures.Where(i => i.Whole)];
                if (items.Count == 0) throw new Failure("W wybranym zakresie nie ma całego ujęcia.");
                if (items.DistinctBy(i => i.Id).Count() != items.Count) throw new Failure("To samo ujęcie jest podane dwa razy.");
                var done = 0;
                foreach (var i in items)
                    try { var old = Now(i).Worn; if (c.Style.On(old) is var now && now != old) { done++; Edit(i, x => x with { Worn = now }); } }
                    catch (Failure x) { throw new Failure($"{i.Name} {x.Message}"); }
                if (done == 0) break;
                var left = c.Items == null ? pictures.Where(i => !i.Whole).Select(i => i.Label).ToList() : [];
                var who = c.Items == null ? r.Range == null ? "Cały film" : "Cały zakres" : items.Count == 1 ? items[0].Name : "Elementy " + string.Join(", ", items.Select(i => i.Label));
                var rest = left.Count == 0 ? "" : ". Bez ujęć na granicy zakresu: " + string.Join(", ", left);
                Say($"{who} • {c.Style.Text(false)}{rest}", $"{who} • {c.Style.Text(true)}{rest}");
                break;
            }
            case KeepStyleChange c:
            {
                var i = Whole(c.Label);
                var s = Now(i).Styled(Mowa.Clean(c.Name, 60));
                keeps.Add(s);
                Say($"{i.Name} • zapis wyglądu jako styl „{s.Name}”. Cofnięcie tej zmiany nie usunie stylu z listy");
                break;
            }
            case KeepLookChange c:
            {
                var i = Whole(c.Label);
                var name = Mowa.Clean(c.Name, 60);
                Edit(i, x => x.KeepLook(name));
                Say($"{i.Name} • zapis obecnego koloru jako wersja „{name}”");
                break;
            }
            case WearLookChange c:
            {
                var i = Whole(c.Label);
                var x = Now(i);
                if (c.Number < 1 || c.Number > x.Looks.Count) throw new Failure(x.Looks.Count == 0 ? $"Ujęcie {i.Label} nie ma zapisanych wersji koloru." : $"Ujęcie {i.Label} ma wersje od 1 do {x.Looks.Count}.");
                if (x.Version == c.Number - 1) break;
                Edit(i, y => y.Wear(c.Number - 1));
                Say($"{i.Name} • wersja koloru „{x.Looks[c.Number - 1].Name}”");
                break;
            }
            case SoundChange c:
            {
                var i = Whole(c.Label, false);
                if (i.Clip.Muted) throw new Failure($"Element {i.Label} jest wyciszony.");
                Once("sound", i.Label, $"Dwie zmiany dźwięku dla elementu {i.Label}.");
                var most = Math.Max(0.1, i.Clip.Length);
                if (c.Volume is < 0 or > 2 || c.FadeIn > most || c.FadeOut > most) throw new Failure("Głośność od 0 do 2, narastanie i zanikanie od 0 do długości elementu.");
                List<string> d = [];
                if (c.Volume is { } v && v != i.Clip.Volume) d.Add($"głośność {Mowa.Percent(i.Clip.Volume)} → {Mowa.Percent(v)}");
                if (c.FadeIn is { } a && a != i.Clip.FadeIn) d.Add($"narastanie {Mowa.Comma(i.Clip.FadeIn, "0.0")} → {Mowa.Comma(a, "0.0")} s");
                if (c.FadeOut is { } b && b != i.Clip.FadeOut) d.Add($"zanikanie {Mowa.Comma(i.Clip.FadeOut, "0.0")} → {Mowa.Comma(b, "0.0")} s");
                if (d.Count == 0) break;
                Edit(i, x => x with { Volume = c.Volume ?? x.Volume, FadeIn = c.FadeIn ?? x.FadeIn, FadeOut = c.FadeOut ?? x.FadeOut });
                Say($"{i.Name} • {string.Join(", ", d)}");
                break;
            }
            case AmbientChange { Sound: var s } c:
            {
                var all = c.About.Select(r.Take).ToList();
                var (i, last) = (all[0], all[^1]);
                if (all.Any(x => x.Kind != Sort.Ujecie)) throw new Failure("Dźwięk otoczenia można dodać tylko do ujęcia z głównej ścieżki.");
                if (all.Zip(all.Skip(1)).Any(x => p.Index(x.Second.Id) != p.Index(x.First.Id) + 1)) throw new Failure("Pole elementy: podaj ujęcia, które leżą na osi jedno po drugim.");
                if (all.Find(x => Timed(x.Label)) is { } cut) throw new Failure($"Ujęcie {cut.Label} ma w tej propozycji także cięcie lub zmianę prędkości, więc czasy dźwięku byłyby niejednoznaczne. Najpierw zaproponuj cięcie lub prędkość, a dźwięk po zastosowaniu.");
                if (all.Skip(1).Any(x => x.From >= 0.0005) || all.SkipLast(1).Any(x => x.To <= x.Clip.Length - 0.0005)) throw new Failure("Te ujęcia wystają poza wybrany zakres.");
                double a = s.From ?? i.From, b = s.To ?? last.To;
                static Failure Outside(Reach.Item x) => new(Mowa.Text($"Dźwięk w ujęciu {x.Label} musi leżeć między {x.From:0.000} a {x.To:0.000} s i trwać co najmniej 0,2 s."));
                if (a < i.From - 0.0005 || a >= i.To) throw Outside(i);
                if (b > last.To + 0.0005 || b <= last.From) throw Outside(last);
                // One layer for each clip. The recording goes on from one to the next.
                var parts = all.Select((x, k) =>
                {
                    double from = k == 0 ? Math.Max(a, x.From) : 0, to = k == all.Count - 1 ? Math.Min(b, x.To) : x.Clip.Length;
                    return (Item: x, At: from, Long: to - from, Speed: s.Tempo.Picture ? x.Clip.Rate(from) : 1, End: s.Tempo.Picture ? x.Clip.Rate(to) : 1);
                }).ToList();
                var whole = parts.Sum(x => x.Long);
                if (whole < 0.2 || parts.Any(x => x.Long <= 0.001)) throw Outside(i);
                var own = s.Tempo == new Tempo(false);
                if (!s.Tempo.Picture)
                {
                    var done = 0.0;
                    double Speed() => s.Tempo.Start + (s.Tempo.End - s.Tempo.Start) * done / whole;
                    for (var k = 0; k < parts.Count; k++)
                    {
                        var from = Speed();
                        done += parts[k].Long;
                        parts[k] = parts[k] with { Speed = from, End = Speed() };
                    }
                }
                var need = parts.Sum(x => x.Long * (x.Speed + x.End) / 2);
                if (s.File.Duration - s.Skip < need - 0.0005) throw new Failure(Mowa.Text($"Nagranie {s.Label} ma {s.File.Duration:0.0} s, a potrzeba {need:0.0} s") + (s.Skip > 0 ? Mowa.Text($" od {s.Skip:0.0} s nagrania") : "") + (own ? "" : " przy tej prędkości") + ". Wybierz dłuższe nagranie albo krótszy odcinek od–do.");
                double head = parts[0].Long, tail = parts[^1].Long;
                if (s.Volume is < 0 or > 2 || (s.FadeIn ?? 0) > head || (s.FadeOut ?? 0) > tail) throw new Failure(all.Count == 1 ? "Głośność od 0 do 2, narastanie i zanikanie od 0 do długości dźwięku." : "Głośność od 0 do 2. Narastanie musi się zmieścić w pierwszym ujęciu, a zanikanie w ostatnim.");
                double Soft(double edge, double other) => Math.Min(Math.Min(1, whole / 3), Math.Min(edge, Math.Max(0, whole - other)));
                var rise = s.FadeIn ?? Soft(head, s.FadeOut ?? 0);
                var fall = s.FadeOut ?? Soft(tail, rise);
                var at = s.Skip;
                foreach (var (x, k) in parts.Select((x, k) => (x, k)))
                {
                    var stop = Math.Min(s.File.Duration, at + x.Long * (x.Speed + x.End) / 2);
                    var clip = new Clip(s.File, new()) { Start = at, End = stop, Volume = s.Volume, Speed = x.Speed, SpeedEnd = x.End, FadeIn = k == 0 ? rise : 0, FadeOut = k == parts.Count - 1 ? fall : 0 };
                    n = n with { Layers = [.. n.Layers, new Layer(true, clip) { Anchor = x.Item.Id, At = x.At }] };
                    at = stop;
                }
                var tempo = own ? "" : ", prędkość " + (all.Count > 1 && s.Tempo.Picture ? "jak obraz" : Mowa.Pace(parts[0].Speed, parts[^1].End) + (s.Tempo.Picture ? " jak obraz" : ""));
                Say($"{(all.Count == 1 ? i.Name : $"Ujęcia {i.Label}–{last.Label}")} • dźwięk „{s.Sound.Title}” ({s.Sound.Author}, CC0), {Mowa.Short(parts[0].At)}–{Mowa.Short(parts[^1].At + tail)}{(s.Skip > 0 ? $", od {Mowa.Short(s.Skip)} nagrania" : "")}, {Mowa.Percent(s.Volume)}{tempo}");
                break;
            }
            case SilenceChange c:
            {
                var i = Whole(c.Label, false);
                if (i.Kind != Sort.Dzwiek || r.LayerOf(i) is not { } l || !p.IsAmbient(l)) throw new Failure("Usunąć można tylko dodany dźwięk otoczenia. Muzykę i dźwięk ujęcia usuwa użytkownik.");
                Gone(i);
                n = n with { Layers = [.. n.Layers.Where(x => x.Id != l.Id)] };
                Say($"{i.Name} • usunięcie dźwięku");
                break;
            }
            case TempoChange c:
            {
                var i = Whole(c.Label, false);
                if (r.LayerOf(i) is not { } l || !l.Sound && l.Pane == null) throw new Failure($"Element {i.Label} nie jest osobnym dźwiękiem ani polem podziału.");
                if (l.Sound && !p.IsMusic(l) && !p.IsAmbient(l)) throw new Failure($"Dźwięk {i.Label} pochodzi z ujęcia i rozjechałby się z obrazem. Zmień prędkość samego ujęcia.");
                if (c.Tempo.Picture && (l.Anchor == null || l.Pane != null)) throw new Failure("Muzyka nie należy do żadnego ujęcia, a pole podziału ma własny film. Podaj start i koniec zamiast tempo.");
                Once("tempo", i.Label, $"Dwie prędkości dla elementu {i.Label}.");
                if (l.Anchor is { } a && p.Numbers.TryGetValue(a, out var under) && Timed(under)) throw new Failure($"Ujęcie pod dźwiękiem {i.Label} ma w tej propozycji także cięcie lub zmianę prędkości. Zaproponuj to osobno.");
                if (n.LayerOf(l.Id) == null) break;
                var next = n.Paced(l.Id, c.Tempo, out var early);
                Clip old = l.Clip, now = next.LayerOf(l.Id)!.Clip;
                if (Math.Abs(now.Speed - old.Speed) < 0.0005 && Math.Abs(now.SpeedEnd - old.SpeedEnd) < 0.0005) break;
                n = next;
                Say($"{i.Name} • prędkość {Mowa.Pace(old.Speed, old.SpeedEnd)} → {Mowa.Pace(now.Speed, now.SpeedEnd)}{(c.Tempo.Picture ? " jak obraz" : "")}, długość {Mowa.Short(old.Length)} → {Mowa.Short(now.Length)}{(early ? ". Nagranie skończy się wcześniej niż dotąd" : "")}");
                break;
            }
            case MetroChange c:
                Once("metronom", "", "Podaj jeden metronom.");
                if (c.Metro == n.Metro) break;
                n = n with { Metro = c.Metro };
                Say(c.Metro is { } tick ? $"Metronom {Mowa.Comma(tick.Bpm, "0.#")} uderzeń na minutę, słychać go tylko w podglądzie" : "Bez metronomu");
                break;
            case SmoothChange c:
            {
                var i = Whole(c.Label, false);
                if (i.Kind == Sort.Dzwiek) throw new Failure($"Element {i.Label} to dźwięk, nie ma klatek.");
                Once("smooth", i.Label, $"Dwa ustawienia płynnego zwolnienia dla elementu {i.Label}.");
                if (i.Clip.Smooth == c.On) break;
                n = n.Change(i.Id, x => x with { Smooth = c.On });
                Say(i.Name + (c.On ? " • płynne zwolnienie, Zmora dorobi brakujące klatki" : " • bez płynnego zwolnienia"));
                break;
            }
            case WindChange c:
            {
                var i = Whole(c.Label, false);
                if (Now(i).Wind == c.Power) break;
                if (i.Clip.Muted && c.Power > 0) throw new Failure($"Element {i.Label} jest wyciszony.");
                Edit(i, x => x with { Wind = c.Power });
                Say(i.Name + (c.Power == 0 ? " • bez usuwania wiatru" : " • usuwanie szumu wiatru " + Mowa.Percent(c.Power)));
                break;
            }
            case DuckChange c:
            {
                var (i, l) = Song(c.Label);
                if (l.Duck == c.Power) break;
                n = n.Change(l.Id, x => x with { Duck = c.Power });
                Say(i.Name + (c.Power == 0 ? " • muzyka nie cichnie pod mową" : " • muzyka cichnie pod mową o " + Mowa.Percent(c.Power)));
                break;
            }
            case GuideChange c:
            {
                var (i, l) = Song(c.Label);
                if (l.Guide == c.On) break;
                n = n.Change(l.Id, x => x with { Guide = c.On });
                Say(i.Name + (c.On ? " • tylko do montażu, gotowy film nie będzie miał tej muzyki" : " • muzyka będzie w gotowym filmie"));
                break;
            }
            case MusicChange c:
            {
                var f = r.TakeTune(c.Tune);
                var t = c.Track;
                double a = t.From ?? 0, b = t.To ?? f.Media.Duration;
                if (b > f.Media.Duration + 0.0005 || b - a < 0.5) throw new Failure(Mowa.Text($"Fragment utworu {f.Label} musi leżeć między 0 a {f.Media.Duration:0.000} s i trwać co najmniej 0,5 s."));
                if (t.Volume is < 0 or > 2 || t.FadeIn + (t.FadeOut ?? 0) > b - a) throw new Failure("Głośność od 0 do 2, narastanie i zanikanie razem najwyżej tyle, ile trwa utwór.");
                if (t.Instead is not { } old) break;
                var i = r.Take(old);
                if (i.Kind != Sort.Dzwiek || r.LayerOf(i) is not { } l || !p.IsMusic(l)) throw new Failure("Pole zastap: element z muzyką, np. D1.");
                Gone(i);
                n = n with { Layers = [.. n.Layers.Where(x => x.Id != l.Id)] };
                break;
            }
            case FrameChange c:
            {
                var i = Whole(c.Label);
                var slot = Place(i);
                if (c.Framing?.Valid == false) throw new Failure($"Nieprawidłowy kadr elementu {i.Label}.");
                Once(c.End ? "frame end" : "frame", i.Label, $"Dwa kadry dla elementu {i.Label}.");
                var x = Now(i);
                if (!c.End)
                {
                    if (c.Framing == null || x.Frame(slot) == c.Framing) break;
                    Edit(i, y => y.With(slot, c.Framing));
                    Say($"{i.Name} • nowy kadr {Slot.Shapes[(int)n.Shape]}");
                    break;
                }
                var now = c.Framing == x.Frame(slot) ? null : c.Framing;
                if (now == x.Ends.GetValueOrDefault(slot.Key)) break;
                Edit(i, y => y.WithEnd(slot, now));
                Say(i.Name + (now == null ? " • kadr bez ruchu" : " • płynny ruch kadru do końca ujęcia"));
                break;
            }
            case PlaceChange c:
            {
                var i = Whole(c.Label);
                var slot = Place(i);
                var old = Now(i).Place(slot);
                var now = c.Placement.On(old, slot.Rect.Width, slot.Rect.Height);
                if (now == old) break;
                if (!now.Valid) throw new Failure("Nieprawidłowa transformacja.");
                Edit(i, x => x.With(slot, now));
                Say($"{i.Name} • transformacja: {(now == new Placing() ? "bez zmian obrazu" : Placement.Text(now))}");
                break;
            }
            case TrackChange c:
            {
                var i = Whole(c.Label);
                Once("track", i.Label, $"Dwa śledzenia dla elementu {i.Label}.");
                var old = Now(i);
                var now = c.Trail == null ? old.Untracked : old with { Trail = c.Trail, FrameFollows = c.Frame ?? old.FrameFollows, SpotFollows = c.Spot ?? old.SpotFollows };
                if (c.Trail != null && c.Masks is { } on) now = now.MasksFollow(on);
                if (now == old) break;
                Edit(i, _ => now);
                if (c.Trail is not { } t) { Say($"{i.Name} • koniec śledzenia"); break; }
                var goes = string.Join(", ", new[] { now.FrameFollows ? "kadr" : null, now.SpotFollows ? "środek pędu" : null, now.MaskFollows ? "maska" : null }.OfType<string>());
                if (goes == "") throw new Failure("Podaj, co ma iść za obiektem: kadr_sledzi, ped_sledzi albo maski_sledza. Maski śledzą dopiero, gdy ujęcie je ma.");
                Say($"{i.Name} • śledzenie obiektu, idzie za nim: {goes}" + (t.LostIn(old) is { } gone ? ". Obiekt ginie w " + Mowa.Short(gone) : ""));
                break;
            }
            case EraseChange c:
            {
                var i = Whole(c.Label);
                if (Now(i).Erased.Count >= Erase.Most || Now(i).Erased.Any(e => e.Id == c.Erase.Id)) throw new Failure("Tego obiektu nie można dodać jeszcze raz.");
                Edit(i, x => x with { Erased = x.Erased.Add(c.Erase) });
                Say($"{i.Name} • usunięcie obiektu, {Erase.Titles[(int)c.Erase.Way].ToLowerInvariant().Replace("ai", "AI")}" + (c.Erase.Way == Filling.Drawn ? ". To tło wymyśli AI" : "") + (c.Good ? ". Efekt po przeliczeniu" : ". Uwaga, próba wyszła słabo"));
                break;
            }
            case UneraseChange c:
            {
                var i = Whole(c.Label);
                if (c.Number > i.Clip.Erased.Count || i.Clip.Erased[c.Number - 1] is not { } old || Now(i).Erased.All(e => e.Id != old.Id)) throw new Failure($"Element {i.Label} nie ma usuniętego obiektu numer {c.Number}.");
                Edit(i, x => x with { Erased = [.. x.Erased.Where(e => e.Id != old.Id)] });
                Say($"{i.Name} • przywrócenie obiektu {c.Number}");
                break;
            }
            case SteadyChange c:
            {
                var i = Whole(c.Label);
                var old = Now(i);
                var now = Steadied(old, c, i.Label);
                if (now == old) break;
                Edit(i, _ => now);
                var g = now.Gyro;
                Say($"{i.Name} • " + (now.Steady == 0 ? "bez stabilizacji" : $"stabilizacja {Mowa.Percent(now.Steady)}" + (g == null ? "" : $" z żyroskopu, powiększenie do {Math.Round((g.Most - 1) * 100)}%" + (g.Straight > 0 ? $", prostowanie obiektywu {Mowa.Percent(g.Straight)}" : "")
                    + (g.Level > 0 ? $", trzymanie poziomu {Mowa.Percent(g.Level)}" : "") + (g.Repair > 0 ? $", poprawka żyroskopu {Mowa.Percent(g.Repair)}" : "") + (g.Rows ? "" : ", bez usuwania falowania"))));
                break;
            }
            case BlurChange c:
            {
                var i = Whole(c.Label);
                Once("blur", i.Label, $"Dwa rozmycia dla elementu {i.Label}.");
                var now = c.Blur.On(i.Clip);
                if (Blur.Same(now, i.Clip)) break;
                Edit(i, c.Blur.On);
                Say($"{i.Name} • {c.Blur.Text(now)}");
                break;
            }
            case JoinChange c:
            {
                var i = r.Take(c.Label);
                var k = p.Index(i.Id);
                if (i.Kind != Sort.Ujecie) throw new Failure("Przejścia są tylko między ujęciami z głównej ścieżki.");
                if (k == 0) throw new Failure("To pierwsze ujęcie. Przejście podaje się dla ujęcia, które wchodzi po poprzednim.");
                if (i.From > 0.0005 || !r.Items.Any(x => x.Id == p.Clips[k - 1].Id && x.To > x.Clip.Length - 0.0005)) throw new Failure($"Granica przed ujęciem {i.Label} nie leży w wybranym zakresie.");
                if (c.Join?.Valid == false) throw new Failure("Długość przejścia od 0,2 do 3 s.");
                if (p.Clips[k].Join == c.Join) break;
                Edit(i, x => x with { Join = c.Join });
                Say($"{i.Name} • {(c.Join == null ? "bez przejścia" : $"przejście: {Join.Titles[(int)c.Join.Kind].ToLowerInvariant()} {Mowa.Comma(c.Join.Length)} s")}");
                break;
            }
            case MarkChange c:
            {
                var i = r.Take(c.Label);
                var name = Mowa.Clean(c.Name, 80);
                if (i.Kind != Sort.Ujecie || c.At < i.From - 0.0005 || c.At > i.To + 0.0005 || name == "") throw new Failure("Znacznik: nazwa i chwila od w ujęciu z głównej ścieżki.");
                n = n with { Marks = [.. n.Marks, new(name, new(i.Id, i.Clip.Source(Math.Clamp(c.At, 0, i.Clip.Length))))] };
                Say($"{i.Name} • znacznik „{name}” w {Mowa.Short(c.At)}");
                break;
            }
            case TitleChange c: Titled(c); break;
            case UntitleChange c:
            {
                var t = p.Titles[Written(c.Label)];
                Once("title", c.Label, $"Dwie zmiany napisu {c.Label}.");
                n = n with { Titles = [.. n.Titles.Where(x => x.Id != t.Id)] };
                Say($"Napis {c.Label.ToUpperInvariant()} • usunięcie „{Line(t.Text)}”");
                break;
            }
            case BarsChange c: Barring(c); break;
            case UnbarsChange c:
            {
                var b = Barred(c.Label);
                n = n with { Bars = [.. n.Bars.Where(x => x.Id != b.Id)] };
                Say($"Pasy {c.Label.ToUpperInvariant()} • usunięcie");
                break;
            }
            case SplitChange c: Divide(c); break;
            case TrickChange or UntrickChange: Tricks(change); break;
            case CurveChange c:
            {
                var i = Whole(c.Label);
                Free(i);
                if (i.Clip.Media.Still) throw new Failure($"Element {i.Label} to zdjęcie, nie ma prędkości.");
                if (r.LayerOf(i)?.Pane != null) throw new Failure("Krzywa działa na ujęcia i przebitki, nie na pola podziału ani dźwięk.");
                var x = Now(i);
                if (new Pace(x).Points.SequenceEqual(c.Pace.Points)) break;
                n = n.Speed(i.Id, c.Pace);
                Say($"{i.Name} • krzywa prędkości: {string.Join(" → ", c.Pace.Points.Select(k => Mowa.Times(k.Speed)))}");
                break;
            }
            case SlideChange c:
            {
                var i = Whole(c.Label, false);
                Free(i);
                var (low, high) = n.Slack(i.Id);
                if (c.By < low - 0.001 || c.By > high + 0.001) throw new Failure(Mowa.Text($"Nagranie elementu {i.Label} ma zapas od {low:0.000} do {high:0.000} s."));
                var before = n;
                n = n.Slide(i.Id, c.By);
                if (n != before) Say($"{i.Name} • pokazuje nagranie {(c.By > 0 ? "późniejsze" : "wcześniejsze")} o {Mowa.Comma(Math.Abs(c.By), "0.00")} s");
                break;
            }
            case RemoveChange c:
            {
                var i = r.Take(c.Label);
                if (i.Kind != Sort.Ujecie) throw new Failure("Skracać można tylko ujęcia z głównej ścieżki.");
                if (c.From < i.From - 0.0005 || c.To > i.To + 0.0005 || c.To - c.From < 0.05) throw new Failure(Mowa.Text($"Fragment ujęcia {i.Label} musi leżeć między {i.From:0.000} a {i.To:0.000} s i trwać co najmniej 0,05 s."));
                if (Covered(i.Start + c.From, i.Start + c.To, dropped)) throw new Failure($"Nad fragmentem ujęcia {i.Label} leży przebitka. Zostaw ten fragment albo poproś użytkownika o przesunięcie przebitki.");
                ops.Add(new(i, Math.Max(c.From, i.From), Math.Min(c.To, i.To), null));
                break;
            }
            case SpeedChange c:
            {
                var i = r.Take(c.Label);
                var length = i.Clip.Length;
                if (i.Kind != Sort.Ujecie) throw new Failure("Prędkość można zmienić tylko w ujęciach z głównej ścieżki.");
                if (!i.Whole) throw new Failure($"Ujęcie {i.Label} wystaje poza wybrany zakres. Prędkość można zmienić tylko w ujęciu, które mieści się w nim w całości.");
                if (c.Ramps.Count is 0 or > 50) throw new Failure("Podaj od 1 do 50 odcinków prędkości.");
                if (c.Ramps.Any(x => !x.Blur.Empty)) Once("blur", i.Label, $"Dwa rozmycia dla elementu {i.Label}. Podaj je w odcinkach prędkości albo osobno.");
                // Only detached sound is worked out again with the picture, so an overlay would slide.
                if (!c.Ramps.All(x => x.To <= length + 0.001 && Holds(i, Math.Max(0, x.From), Math.Min(length, x.To), x)) && Covered(i.Start, i.Start + length, dropped))
                    throw new Failure($"Nad ujęciem {i.Label} leży przebitka, która przesunęłaby się względem obrazu. Zostaw prędkość albo poproś użytkownika o przesunięcie przebitki.");
                foreach (var x in c.Ramps)
                {
                    if (x.From < -0.0005 || x.To > length + 0.001 || x.To - x.From < 0.0995) throw new Failure(Mowa.Text($"Odcinek prędkości ujęcia {i.Label} musi leżeć między 0 a {length:0.000} s i trwać co najmniej 0,1 s."));
                    if (x.Start is < 0.1 or > 8 || x.End is < 0.1 or > 8) throw new Failure("Prędkość od 0,1 do 8.");
                    ops.Add(new(i, Math.Max(0, x.From), Math.Min(length, x.To), x));
                }
                break;
            }
        }
    }

    void Gone(Reach.Item i)
    {
        Once("gone", i.Label, $"Dźwięk {i.Label} jest usuwany dwa razy.");
        if (Changes.Any(c => c is SoundChange or TempoChange && ((OnItem)c).Label.Equals(i.Label, StringComparison.OrdinalIgnoreCase))) throw new Failure("Ten sam dźwięk jest w tej propozycji usuwany i zmieniany.");
    }

    internal static Clip Steadied(Clip c, SteadyChange s, string label)
    {
        var strength = s.Strength ?? c.Steady;
        if (strength == 0) return c with { Steady = 0, Gyro = null };
        var tuned = s.Most != null || s.Straight != null || s.Level != null || s.Rows != null || s.Repair != null;
        if (s.Gyro == false) return tuned ? throw new Failure("Pola najwieksze_powiekszenie, prostowanie, horyzont, falowanie, poprawka_zyroskopu działają tylko z żyroskopem.") : c with { Steady = strength, Gyro = null };
        // The gyroscope is better, so it is chosen when steadying is switched on.
        var asked = s.Gyro == true || tuned;
        if (!asked && (c.Steady > 0 || c.Gyro != null)) return c with { Steady = strength };
        if (Zyroskop.Checked(c.Media) is var state && state != GyroState.Ready)
            return !asked ? c with { Steady = strength } : throw new Failure(state == GyroState.Held ? $"Element {label}: kamera sama ustabilizowała to nagranie, więc żyroskopu nie da się użyć." : $"Element {label} nie ma danych z żyroskopu. Zostaje stabilizacja z obrazu, bez pola zyroskop.");
        var g = c.Gyro ?? new();
        return c with { Steady = strength, Gyro = g with { Most = s.Most ?? g.Most, Straight = s.Straight ?? g.Straight, Level = s.Level ?? g.Level, Rows = s.Rows ?? g.Rows, Repair = s.Repair ?? g.Repair } };
    }

    void Titled(TitleChange c)
    {
        var t = c.Label == null ? new("", default) : p.Titles[Written(c.Label)];
        if (c.Label != null) Once("title", c.Label, $"Dwie zmiany napisu {c.Label}.");
        if (c.Text != null) t = t with { Text = string.Join("\n", c.Text.Replace("\r", "").Split('\n').Select(x => Mowa.Clean(x, Rdzen.Title.Most))) };
        string who;
        if (c.Element != null)
        {
            var i = r.Take(c.Element);
            if (i.Kind != Sort.Ujecie) throw new Failure("Napis należy do ujęcia z głównej ścieżki. Podaj jego numer.");
            double a = c.From ?? i.From, last = r.High - i.Start, b = c.To ?? Math.Min(p.Length - i.Start, a + t.Length);
            if (a < i.From - 0.0005 || a >= i.To - 0.05 || b - a < 0.2 || b > last + 0.0005) throw new Failure(Mowa.Text($"Napis w ujęciu {i.Label} musi leżeć między {i.From:0.000} a {last:0.000} s i trwać co najmniej 0,2 s."));
            t = t with { Pin = new(i.Id, i.Clip.Source(Math.Max(0, a))), Length = b - a };
            who = $"{i.Name} • napis „{Line(t.Text)}”, {Mowa.Short(a)}–{Mowa.Short(b)}";
        }
        else
        {
            if (c.Label == null) throw new Failure("Nowy napis potrzebuje pola element.");
            if (c.From != null || c.To != null) throw new Failure("Zmiana czasu napisu potrzebuje pola element.");
            who = $"Napis {c.Label.ToUpperInvariant()} • „{Line(t.Text)}”";
        }
        t = t with { Place = c.Place ?? t.Place, Spot = c.Place == null ? t.Spot : null, Look = c.Look ?? t.Look, Size = c.Size ?? t.Size, Gold = c.Gold ?? t.Gold, Behind = c.Behind ?? t.Behind };
        if (!t.Valid) throw new Failure($"Pole tekst: od 1 do {Rdzen.Title.Most} znaków.");
        if (n.Titles.FirstOrDefault(x => x.Id == t.Id) is { } old) { if (old == t) return; n = n.Change(t); }
        else if (n.Titles.Count >= 2000) throw new Failure(Tr("Ten montaż ma już 2000 napisów.")); else n = n with { Titles = [.. n.Titles, t] };
        Say(who + (t.Behind ? ", za osobą" : ""));
    }

    /// Places are those before the whole proposal, like the ones of titles.
    void Barring(BarsChange c)
    {
        var b = c.Label == null ? new Bars(default(Pin)) : Barred(c.Label);
        var before = b;
        var who = c.Label == null ? "" : $"Pasy {c.Label.ToUpperInvariant()}";
        b = b with { Height = c.Cinema ? null : c.Height ?? b.Height, In = c.In ?? b.In, Out = c.Out ?? b.Out };
        // Only bars differ from the open montage here, so its clips give the right times.
        var m = p with { Bars = [.. n.Bars.Where(x => x.Id != b.Id)], Shape = n.Shape };
        if (c.Over != null)
        {
            var i = r.Take(c.Over);
            if (i.Kind == Sort.Dzwiek) throw new Failure($"Element {i.Label} to dźwięk. Pole przebitka to np. P1.");
            if (!i.Whole) throw new Failure($"Element {i.Label} wystaje poza wybrany zakres.");
            var made = m.AddBars(new Layer(false, i.Clip) { At = i.Start }, out var id).Bars.First(x => x.Id == id);
            // Moving in and out may be asked for, but never longer than the free place.
            double into = Math.Min(c.In ?? made.In, made.In), away = Math.Min(c.Out ?? made.Out, made.Out), start = Math.Max(0, i.Start - into);
            b = b with { In = into, Out = away, Pin = p.PinAt(start), Length = made.Length - (made.In - into) - (made.Out - away) };
            who = c.Label == null ? $"{i.Name} • pasy kinowe" : $"{who} • na element {i.Label}";
        }
        else if (c.Element != null)
        {
            var i = r.Take(c.Element);
            if (i.Kind != Sort.Ujecie) throw new Failure("Pasy liczą się od ujęcia z głównej ścieżki. Podaj jego numer albo pole przebitka.");
            double a = c.From ?? i.From, last = r.High - i.Start, e = c.To ?? Math.Min(last, a + b.Length);
            if (a < i.From - 0.0005 || a >= i.To - 0.05 || e - a < Bars.Shortest - 0.0005 || e > last + 0.0005) throw new Failure(Mowa.Text($"Pasy w ujęciu {i.Label} muszą leżeć między {i.From:0.000} a {last:0.000} s i trwać co najmniej 0,3 s."));
            b = b with { Pin = new(i.Id, i.Clip.Source(Math.Max(0, a))), Length = Math.Max(Bars.Shortest, e - a) };
            who = $"{(c.Label == null ? $"{i.Name} • pasy kinowe" : who + " •")} {Mowa.Short(a)}–{Mowa.Short(e)}";
        }
        if (!b.Valid) throw new Failure("Nieprawidłowe pasy.");
        if (c.Label != null && b == before) return;
        if (m.Shown(b) is not { } s) throw new Failure("Nieprawidłowe miejsce pasów.");
        if (m.Bars.Any(x => m.Shown(x) is { } o && o.From < s.To - 0.002 && o.To > s.From + 0.002)) throw new Failure("Pasy nachodzą na inne pasy. Zmień czas albo usuń tamte typem usun_pasy.");
        n = c.Label == null ? n with { Bars = [.. n.Bars, b] } : n.Change(b);
        if (b.Height != before.Height) who += ", wysokość " + (b.Height is { } h ? Mowa.Percent(h) : "kinowa");
        if ((c.In != null || c.Out != null) && c.Over == null) who += $", wsuwanie {Mowa.Comma(b.In, "0.0")} s, wysuwanie {Mowa.Comma(b.Out, "0.0")} s";
        Say(who);
    }

    void Divide(SplitChange c)
    {
        var i = r.Take(c.Label);
        if (i.Kind != Sort.Ujecie) throw new Failure("Podział ekranu leży nad ujęciem z głównej ścieżki. Podaj jego numer.");
        if (Timed(i.Label)) throw new Failure($"Ujęcie {i.Label} ma w tej propozycji także cięcie lub zmianę prędkości. Zaproponuj to najpierw, a podział po zastosowaniu.");
        if (c.Parts.Count != Pane.Count(c.Layout)) throw new Failure($"Ten układ ma pól: {Pane.Count(c.Layout)}, a podano {c.Parts.Count}.");
        var end = Math.Min(c.Until ?? i.To, i.To);
        if ((c.Until ?? end) > i.To + 0.0005 || c.Parts.Any(x => x.Enter < i.From - 0.0005 || end - x.Enter < 0.2)) throw new Failure(Mowa.Text($"Podział w ujęciu {i.Label} musi leżeć między {i.From:0.000} a {i.To:0.000} s, a każde pole trwać co najmniej 0,2 s."));
        double low = i.Start + c.Parts.Min(x => x.Enter), high = i.Start + end;
        if (n.Layers.FirstOrDefault(l => !l.Sound && n.Visible(l) is { } v && v.At < high - 0.001 && v.At + v.Clip.Length > low + 0.001) is { } there)
            throw new Failure(there.Pane == null ? $"Nad ujęciem {i.Label} leży przebitka na cały kadr. Wybierz inne ujęcie." : $"Nad ujęciem {i.Label} jest już podział ekranu. Dodaj usun_podzial albo wybierz inne ujęcie.");
        List<string> mine = [], theirs = [];
        for (var k = 0; k < c.Parts.Count; k++)
        {
            var x = c.Parts[k];
            var f = r.TakeFilm(x.Film);
            double at = Math.Max(0, x.Enter), length = end - at, need = length * (x.Start + x.End) / 2;
            if (x.From + need > f.Media.Duration + 0.0005) throw new Failure(Mowa.Text($"Filmowi {f.Label} od {x.From:0.00} s brakuje {x.From + need - f.Media.Duration:0.00} s. Potrzeba {need:0.00} s nagrania. Zacznij wcześniej, zwolnij albo skróć podział."));
            var slot = new Slot(n.Shape, new Pane(c.Layout, k) { Gap = c.Gap, White = c.White });
            var clip = new Clip(f.Media, x.Grade ?? new()) { Start = x.From, End = Math.Min(f.Media.Duration, x.From + need), Muted = true, Speed = x.Start, SpeedEnd = x.End };
            if (x.Frame != null) clip = clip.With(slot, x.Frame);
            if (!clip.Grade.Valid || x.Frame?.Valid == false) throw new Failure($"Nieprawidłowy kadr lub korekcja filmu {f.Label}.");
            n = n with { Layers = [.. n.Layers, new Layer(false, clip) { Anchor = i.Id, At = at, Pane = slot.Pane }] };
            string One(string name) => $"{name} od {Mowa.Short(at)}{(x.Start == 1 && x.End == 1 ? "" : " z prędkością " + Mowa.Pace(x.Start, x.End))}{(x.Grade == null ? "" : " z korekcją")}";
            mine.Add(One(f.Label));
            theirs.Add(One($"„{f.Media.Name}”"));
        }
        var who = $"{i.Name} • podział na {Pane.Title(c.Layout)}: ";
        Say(who + string.Join(", ", mine), who + string.Join(", ", theirs));
    }

    void Tricks(Change change)
    {
        var items = change.About.Select(l => Whole(l)).ToList();
        if (items.DistinctBy(i => i.Id).Count() != items.Count) throw new Failure("To samo ujęcie jest podane dwa razy.");
        List<(Reach.Item Item, string Text)> done = [];
        foreach (var i in items)
        {
            var old = Now(i);
            Clip now;
            if (change is TrickChange c)
            {
                if (c.Times?.Where(t => t >= i.Clip.Length).Cast<double?>().FirstOrDefault() is { } far) throw new Failure(Mowa.Text($"Chwila {far:0.00} s leży poza ujęciem {i.Label}, które trwa {i.Clip.Length:0.000} s."));
                if (old.Find(c.Kind) == null && old.Tricks.Count >= Trick.Most) throw new Failure($"Element {i.Label} ma już {Trick.Most} efektów. Najpierw któryś usuń.");
                var t = old.Find(c.Kind) ?? Trick.Fresh(c.Kind);
                // Moments are told in the time of the clip before cuts, and pinned to its recording.
                t = t with { Power = c.Power ?? t.Power, Side = c.Side ?? t.Side, Behind = c.Behind ?? t.Behind, Hits = c.Times == null ? t.Hits : i.Clip.Pinned(c.Times) };
                now = old.With(t);
                if (now != old) done.Add((i, $"efekt: {t.Title.ToLowerInvariant()} {Mowa.Percent(t.Power)}{(t.Side == 0 ? "" : t.Side < 0 ? ", w lewo" : ", w prawo")}{(t.Behind ? ", za osobą" : "")}{(t.Hits.Count == 0 ? "" : $", chwile: {t.Hits.Count}")}"));
            }
            else
            {
                var kind = ((UntrickChange)change).Kind;
                now = old with { Tricks = [.. old.Tricks.Where(t => kind != null && t.Kind != kind)] };
                if (now.Tricks != old.Tricks) done.Add((i, "bez efektu: " + string.Join(", ", old.Tricks.Where(t => !now.Tricks.Contains(t)).Select(t => t.Title.ToLowerInvariant()))));
            }
            Edit(i, _ => now);
        }
        // The same thing done to many clips is one line.
        if (done.Count > 1 && done.All(d => d.Text == done[0].Text)) Say($"Elementy {string.Join(", ", done.Select(d => d.Item.Label))} • {done[0].Text}");
        else foreach (var (i, text) in done) Say($"{i.Name} • {text}");
    }

    // MARK: cuts and speeds

    // Speeds that already hold would only split the clip.
    static bool Holds(Reach.Item i, double a, double b, Ramp x) => Math.Abs(i.Clip.Rate(a) - x.Start) < 0.0005 && Math.Abs(i.Clip.Rate(b) - x.End) < 0.0005;
    static bool Blurs(Reach.Item i, double a, double b, Ramp x) => i.Clip.Part(a, b) is var c && !Blur.Same(x.Blur.On(c), c);

    void Cuts(List<Op> ops)
    {
        ops.Sort((a, b) => (a.Item.Start + a.From).CompareTo(b.Item.Start + b.From));
        for (var k = 1; k < ops.Count; k++)
        {
            Op x = ops[k - 1], y = ops[k];
            if (x.Item.Id != y.Item.Id) continue;
            var both = x.Speed == null && y.Speed == null;
            if (y.From <= x.To - (both ? -0.0005 : 0.001))
                throw new Failure(both ? $"Usuwane fragmenty ujęcia {x.Item.Label} nachodzą na siebie." : x.Speed != null && y.Speed != null ? $"Odcinki prędkości ujęcia {x.Item.Label} nachodzą na siebie." : $"Odcinek prędkości ujęcia {x.Item.Label} nachodzi na usuwany fragment.");
            // Leftovers too short to be a clip of their own join the neighbouring speed.
            if (!both && y.From - x.To < 0.05) if (y.Speed != null) y.From = x.To; else x.To = y.From;
        }
        foreach (var o in ops.Where(o => o.Speed != null))
        {
            if (o.From < 0.05) o.From = 0;
            if (o.Item.Clip.Length - o.To < 0.05) o.To = o.Item.Clip.Length;
        }
        ops.RemoveAll(o => o.Speed is { } x && Holds(o.Item, o.From, o.To, x) && !Blurs(o.Item, o.From, o.To, x));
        foreach (var g in ops.GroupBy(o => o.Item.Id))
            if (g.First().Item.Clip.Length - g.Where(o => o.Speed == null).Sum(o => o.To - o.From) < 0.05) throw new Failure($"Całe ujęcie {g.First().Item.Label} usuwa typ usun_ujecie, bez od i do.");
        if (ops.Count > 0 && n.Locked) throw new Failure("Główna ścieżka jest zablokowana. Poproś użytkownika, żeby kliknął przy niej kłódkę.");
        // From the end, so earlier times stay true. The leftmost part keeps the clip's identity.
        foreach (var o in ops.AsEnumerable().Reverse())
        {
            var k = n.Index(o.Item.Id);
            double at = n.Start(k), length = n.Clips[k].Length, a = o.From, b = o.To;
            try
            {
                if (o.Speed is { } x)
                {
                    if (length - b > 0.0005) n = n.Do(Cut.Split, at + b);
                    if (a > 0.0005) { n = n.Do(Cut.Split, at + a); k++; }
                    var here = n.Clips[k].Id;
                    if (!Holds(o.Item, a, b, x)) n = n.Speed(here, new((0, x.Start), (1, x.End)));
                    n = n.Change(here, x.Blur.On);
                    continue;
                }
                bool first = a < 0.05, untouched = Math.Abs(length - o.Item.Clip.Length) < 0.0005, last = length - b < (untouched ? 0.05 : 0.0005);
                if (first && last)
                {
                    // Everything before the next part goes. That part now opens the clip, with its fade.
                    if (untouched || k + 1 >= n.Clips.Count) throw Montage.Edge();
                    var opening = n.Clips[k];
                    n = n.Remove(k);
                    n = n.Change(n.Clips[k].Id, c => (c with { FadeIn = opening.FadeIn }).Trimmed);
                }
                else if (first) n = n.Do(Cut.First, at + b);
                else if (last) n = n.Do(Cut.Last, at + a);
                else n = n.Do(Cut.Split, at + b).Do(Cut.Last, at + a);
            }
            catch (Failure x) when (x.Message == Montage.Edge().Message) { throw new Failure($"Z ujęcia {o.Item.Label} musi zostać co najmniej 0,05 s z każdej strony cięcia. Całe ujęcie usuwa typ usun_ujecie."); }
        }
        var rough = false;
        var faint = Changes.OfType<BlurChange>().Any(c => c.Blur.Blend > 0 && n.ClipOf(r.Take(c.Label).Id) is { } x && x.Samples(p.Fps) < 2);
        foreach (var o in ops)
        {
            var time = $"{Mowa.Clock(o.From)}–{Mowa.Clock(o.To)}";
            if (o.Speed is not { } x) { Say($"{o.Item.Name} • usunięcie {time} ({Mowa.Comma(o.To - o.From, "0.0")} s)"); continue; }
            var blur = Blurs(o.Item, o.From, o.To, x) ? x.Blur.Text(x.Blur.On(o.Item.Clip.Part(o.From, o.To))) : "";
            if (Holds(o.Item, o.From, o.To, x)) Say($"{o.Item.Name} • {time}: {blur}");
            else Say($"{o.Item.Name} • prędkość {time}: {Mowa.Pace(x.Start, x.End)}{(blur == "" ? "" : ", " + blur)}");
            var slow = Math.Min(x.Start, x.End);
            rough |= slow < 1 && !o.Item.Clip.Media.Still && !(o.Item.Clip.Smooth || Changes.OfType<SmoothChange>().Any(c => c.On && r.Take(c.Label).Id == o.Item.Id)) && slow * o.Item.Clip.Media.Fps < 23.9;
            faint |= x.Blur.Blend > 0 && Math.Max(x.Start, x.End) * o.Item.Clip.Media.Fps / p.Fps * x.Blur.Blend < 1.5;
        }
        if (rough) Say("Zwolnienie może nie być płynne");
        if (faint) Say("Smuga będzie prawie niewidoczna przy tej prędkości");
    }

    /// Whole clips that go, and what goes with them, so nothing disappears without a word.
    void Gaps(List<Op> ops, List<Reach.Item> dropped)
    {
        var gaps = dropped.Where(i => i.Kind == Sort.Ujecie).OrderBy(i => i.Start).ToList();
        var numbers = p.Numbers;
        foreach (var i in gaps)
        {
            // A split belongs to its clip, also when it reaches past the end of it.
            n = n with { Layers = [.. n.Layers.Where(l => l.Pane == null || l.Anchor != i.Id)] };
            n = n.Remove(n.Index(i.Id));
            List<string> with = [.. p.Titles.Select((t, k) => (t, k)).Where(x => x.t.Pin.Clip == i.Id && n.Titles.All(t => t.Id != x.t.Id)).Select(x => $"napis N{x.k + 1}"),
                .. p.Bars.Select((b, k) => (b, k)).Where(x => x.b.Pin.Clip == i.Id && n.Bars.All(b => b.Id != x.b.Id)).Select(x => $"pasy B{x.k + 1}")];
            if (p.Layers.Any(l => l.Pane != null && l.Anchor == i.Id)) with.Add("podział ekranu");
            with.AddRange(p.Layers.Where(l => l.Sound && l.Anchor == i.Id && n.LayerOf(l.Id) == null).Select(l => $"dźwięk {numbers[l.Id]}"));
            if (p.Marks.Count(m => m.Pin.Clip == i.Id) is > 0 and var marks) with.Add(marks == 1 ? "znacznik" : "znaczniki");
            Say($"{i.Name} • usunięcie całego ujęcia ({Mowa.Comma(i.Clip.Length, "0.0")} s){(with.Count == 0 ? "" : ". Razem z nim: " + string.Join(", ", with))}");
            foreach (var l in p.Layers.Where(l => l.Anchor == i.Id && n.LayerOf(l.Id) != null && p.Visible(l) != null)) Say($"{(l.Sound ? "Dźwięk" : "Przebitka")} {numbers[l.Id]} • zostaje w swoim miejscu na osi");
        }
        if (ops.Count + gaps.Count == 0) return;
        var early = ops.Select(o => o.Item.Start).Concat(gaps.Select(g => g.Start)).Min();
        if (p.Layers.Any(l => l.Sound && l.Anchor == null)) Say("Muzyka zostaje w swoim miejscu na osi");
        if (p.Layers.Any(l => !l.Sound && l.Anchor == null && l.At > early)) Say("Przebitka bez ujęcia pod spodem zostaje w swoim miejscu na osi");
    }

    // MARK: places on the axis

    Reach.Item Main(string label)
    {
        var i = Whole(label, false);
        if (i.Kind != Sort.Ujecie) throw new Failure($"Element {i.Label} nie leży na głównej ścieżce.");
        Free(i);
        return i;
    }

    void Late(Change change)
    {
        switch (change)
        {
            case SwapChange c:
            {
                Reach.Item x = Main(c.Label), y = Main(c.Other);
                if (x.Id == y.Id || n.Index(x.Id) < 0 || n.Index(y.Id) < 0) throw new Failure("Podaj dwa różne ujęcia z głównej ścieżki.");
                n = n.Swap(n.Index(x.Id), n.Index(y.Id));
                Say($"Ujęcia {x.Label} i {y.Label} • zamiana miejscami");
                break;
            }
            case FragmentChange c:
                Once("fragment", "", "Podaj jeden fragment do eksportu.");
                if (n.Chosen == c.Fragment) break;
                n = n with { Chosen = c.Fragment };
                Say(c.Fragment is { } f0 ? $"Eksport tylko fragmentu {Mowa.Clock(f0.From)}–{Mowa.Clock(f0.To)}" : "Eksport całego filmu");
                break;
            case ReplaceChange c:
            {
                var i = Main(c.Label);
                var f = r.TakeFilm(c.Film);
                if (c.From >= f.Media.Duration - 0.2) throw new Failure(Mowa.Text($"Pole od musi leżeć w filmie {f.Label}, między 0 a {f.Media.Duration:0.000} s."));
                n = n.Replace(n.Index(i.Id), f.Media, c.From, f.Media.Duration, out var enough);
                string Text(string name) => $"{i.Name} • podmiana na {name} od {Mowa.Clock(c.From)}{(enough ? "" : ". Film jest krótszy, więc ujęcie się skróci")}";
                Say(Text("film " + f.Label), Text($"„{f.Media.Name}”"));
                break;
            }
            case RowChange c:
            {
                var i = Whole(c.Label, false);
                Free(i);
                if (c.At >= n.Length - 0.05) throw new Failure(Mowa.Text($"Pole start_na_osi: od 0 do {n.Length:0.000} s."));
                if (n.Index(i.Id) is >= 0 and var k)
                {
                    if (c.Row == 0) throw new Failure($"Ujęcie {i.Label} już leży na głównej ścieżce. Kolejność zmienia typ zamien.");
                    var t = c.At ?? n.Start(k);
                    n = n.Lift(k, t, out _, c.Row - 1);
                    Say($"{i.Name} • na ścieżkę {c.Row} nad główną, od {Mowa.Clock(t)}. Dalsza część głównej ścieżki przesunie się w lewo");
                    break;
                }
                var l = n.Layers.FirstOrDefault(x => x.Clip.Id == i.Id) ?? throw new Failure($"Brak elementu {i.Label}.");
                if (l.Pane != null) throw new Failure($"Element {i.Label} to pole podziału ekranu.");
                if (c.Row == 0)
                {
                    if (l.Sound) throw new Failure("Dźwięk nie może leżeć na głównej ścieżce.");
                    n = n.Lower(l.Id, n.Landing(-1, c.At ?? n.Origin(l)));
                    Say($"{i.Name} • na główną ścieżkę. Dalsze ujęcia przesuną się w prawo");
                    break;
                }
                var before = n;
                if (c.At is { } at) n = n.MoveLayer(l.Id, at);
                if (n.Rows(l.Sound)[l.Id] != c.Row - 1) n = n.Place(l.Id, c.Row - 1);
                if (n != before) Say($"{i.Name} • na ścieżkę {c.Row}{(c.At is { } x ? ", od " + Mowa.Clock(x) : "")}");
                break;
            }
            case TurnChange c:
            {
                var i = Whole(c.Label, false);
                if (n.Layers.FirstOrDefault(x => x.Clip.Id == i.Id) is { } l)
                {
                    if (c.Sound != null) throw new Failure("Pole czesc jest tylko dla głównej ścieżki.");
                    if (l.Off == !c.On) break;
                    n = n.ChangeRow(l.Sound, n.Rows(l.Sound)[l.Id], x => x with { Off = !c.On });
                    Say($"Ścieżka z elementem {i.Label}{(c.On ? " • włączona" : " • wyłączona w podglądzie i w filmie")}");
                    break;
                }
                if (c.Sound is not { } sound) throw new Failure("Dla głównej ścieżki podaj pole czesc: obraz albo dzwiek.");
                var old = n;
                n = sound ? n with { Silent = !c.On } : n with { Hidden = !c.On };
                if (n != old) Say($"Główna ścieżka • {(sound ? "dźwięk" : "obraz")}{(c.On ? " włączony" : " wyłączony w podglądzie i w filmie")}");
                break;
            }
            case LockChange c:
            {
                var i = Whole(c.Label, false);
                if (n.Layers.FirstOrDefault(x => x.Clip.Id == i.Id) is { } l)
                {
                    if (l.Locked) break;
                    n = n.ChangeRow(l.Sound, n.Rows(l.Sound)[l.Id], x => x with { Locked = true });
                    Say($"Ścieżka z elementem {i.Label} • zablokowana");
                }
                else if (!n.Locked) { n = n with { Locked = true }; Say("Główna ścieżka • zablokowana"); }
                break;
            }
            case FitChange c:
            {
                var (i, l) = Song(c.Label);
                Once("dopasuj", i.Label, $"Dwa dopasowania elementu {i.Label}.");
                var was = n;
                n = n.Fit(l.Id, c.Plan, out _);
                if (n != was) Say($"Muzyka {i.Label} • dopasowana do długości filmu, miejsc połączenia: {c.Plan.Pieces.Count - 1}");
                break;
            }
            case RollChange c:
            {
                var i = Main(c.Label);
                var k = n.Index(i.Id);
                if (k <= 0) throw new Failure("Podaj ujęcie z głównej ścieżki, które ma przed sobą inne ujęcie.");
                if (r.Items.FirstOrDefault(x => x.Id == n.Clips[k - 1].Id) is not { Whole: true } j) throw new Failure($"Ujęcie przed elementem {i.Label} nie leży w wybranym zakresie.");
                Free(j);
                var before = n;
                n = n.Roll(k, c.By);
                var moved = n.Start(k) - before.Start(k);
                if (Math.Abs(moved - c.By) > 0.02) throw new Failure(Mowa.Text($"To cięcie można przesunąć najwyżej o {moved:0.000} s w tę stronę."));
                Say($"Cięcie przed ujęciem {i.Label} • {(c.By > 0 ? "później" : "wcześniej")} o {Mowa.Comma(Math.Abs(moved), "0.00")} s");
                break;
            }
        }
    }

    void Lay(MusicChange c)
    {
        var f = r.TakeTune(c.Tune);
        var t = c.Track;
        if (t.At >= n.Length - 0.2) throw new Failure(Mowa.Text($"Muzyka musi zacząć się przed końcem montażu, który po zmianach ma {n.Length:0.000} s. Najpierw dodaj ujęcia."));
        if (t.Instead == null && n.Layers.FirstOrDefault(n.IsMusic) is { } there) Say($"Na osi jest już muzyka {n.Numbers[there.Id]}. Będzie słychać obie");
        double a = t.From ?? 0, b = Math.Min(f.Media.Duration, t.To ?? f.Media.Duration);
        n = n.AddMusic(f.Media, t.At, out var id);
        // Music cut by the end of the film should not stop abruptly.
        var fade = t.FadeOut ?? (t.At + b - a > n.Length + 0.01 ? Math.Min(1.5, (n.Length - t.At) / 4) : 0);
        n = n.Change(id, l => l with { At = t.At, Clip = l.Clip with { Start = a, End = b, Volume = t.Volume, FadeIn = t.FadeIn, FadeOut = fade } });
        string Text(string name) => $"Muzyka {name} • od {Mowa.Short(a)} utworu, na osi od {Mowa.Short(t.At)}, {Mowa.Percent(t.Volume)}{(t.Instead == null ? "" : ", zamiast " + t.Instead.ToUpperInvariant())}";
        Say(Text(f.Label), Text($"„{f.Media.Name}”"));
    }

    // MARK: colour in words

    public static List<string> Differences(Grade a, Grade b)
    {
        List<string> d = [];
        static string Polish(string s) => s.Replace("swiatla", "światła").Replace("odcien", "odcień").Replace("srednie", "średnie").Replace("wielkosc_", "wielkość ");
        foreach (var (name, get, _) in GradeText.Simple) if (Math.Abs(get(a) - get(b)) > 0.0001) d.Add($"{Polish(name)} {Mowa.Signed(get(a))} → {Mowa.Signed(get(b))}");
        foreach (var (name, get, _) in GradeText.Wheels) if (get(a) != get(b)) d.Add("koło " + Polish(name));
        foreach (var (name, get, _) in GradeText.Curves) if (get(a) != get(b)) d.Add("krzywa " + name.ToUpperInvariant());
        for (var i = 0; i < 8; i++)
        {
            Band x = a.Bands.Count == 0 ? default : a.Bands[i], y = b.Bands.Count == 0 ? default : b.Bands[i];
            var parts = new[] { ("odcień", x.Hue, y.Hue), ("nasycenie", x.Saturation, y.Saturation), ("jasność", x.Light, y.Light) }.Where(v => Math.Abs(v.Item2 - v.Item3) > 0.0001).Select(v => $"{v.Item1} {Mowa.Signed(v.Item2)} → {Mowa.Signed(v.Item3)}").ToList();
            if (parts.Count > 0) d.Add($"{Bands.Names[i].ToLowerInvariant()}: {string.Join(" i ", parts)}");
        }
        for (var i = 0; i < Math.Max(a.Masks.Count, b.Masks.Count); i++)
        {
            if (i >= b.Masks.Count) { d.Add($"usunięta maska {i + 1} ({a.Masks[i].Title})"); continue; }
            var y = b.Masks[i];
            var x = i < a.Masks.Count ? a.Masks[i] : null;
            if (x == y) continue;
            List<string> parts = x != null && y with { Grade = x.Grade } != x ? ["nowe miejsce lub kształt"] : [];
            parts.AddRange(Differences(x?.Grade ?? new(), y.Grade));
            d.Add($"{(x == null ? "nowa maska" : "maska")} {i + 1} ({y.Title}){(parts.Count == 0 ? "" : ": " + string.Join(" i ", parts))}");
        }
        foreach (var (name, get, _, _) in GradeText.Finish) if (Math.Abs(get(a) - get(b)) > 0.0001) d.Add($"{Polish(name)} {Mowa.Percent(get(a))} → {Mowa.Percent(get(b))}");
        if (a.Profile != b.Profile) d.Add(b.Profile switch { Profile.None => "bez profilu nagrania", Profile.AppleLog => "profil Apple Log", Profile.AppleLog2 => "profil Apple Log 2", _ => "profil D-Log" });
        if (a.InputLutPath != b.InputLutPath) d.Add(b.InputLutPath == null ? "bez tabeli od producenta" : $"tabela od producenta „{LutShelf.Title(b.InputLutPath)}”");
        if (a.LutPath != b.LutPath) d.Add(b.LutPath == null ? "bez LUT" : $"LUT „{LutShelf.Title(b.LutPath)}” {Mowa.Percent(b.LutAmount)}");
        else if (Math.Abs(a.LutAmount - b.LutAmount) > 0.0001) d.Add($"siła LUT {Mowa.Percent(a.LutAmount)} → {Mowa.Percent(b.LutAmount)}");
        return d;
    }
}
