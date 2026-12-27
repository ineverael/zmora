using System.Collections.Immutable;
using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Zmora.Rdzen;

/// The .lumora file of Zmora for Mac. What this program does not know stays in the file untouched.
/// The rules are those of Zrodla/Rdzen/Projekt.swift. A change there needs the same change here.
public static partial class Projekt
{
    const int Newest = 18;
    static readonly string[] Shapes = Slot.Shapes, Fits = ["auto", "fill", "whole"], Passes = ["dissolve", "black", "white", "whip", "zoom", "spin", "glitch", "burn"];
    static readonly string?[] Profiles = [null, "appleLog", "appleLog2", "dLog"];
    static readonly string[] Looks = ["plain", "box", "big"], Places = ["top", "middle", "bottom"];

    // MARK: opening

    /// The file as it is. Its films may lie elsewhere, so they are looked for before it is built.
    public static JsonObject Read(string file)
    {
        try
        {
            var doc = JsonNode.Parse(File.ReadAllText(file)) as JsonObject ?? throw new JsonException();
            if (Number(doc["version"]) is not (>= 1 and <= Newest)) throw new Failure(Tr("Ten projekt zapisała nowsza wersja Zmory. Tu nie da się go otworzyć."));
            _ = Films(doc);
            return doc;
        }
        catch (Exception e) when (Broken(e)) { throw new Failure(Tr("To nie jest prawidłowy projekt Zmory.")); }
    }

    internal static bool Broken(Exception e) => e is JsonException or InvalidOperationException or FormatException or ArgumentException or NullReferenceException or InvalidCastException;

    /// Films and sounds that are needed to play the montage, by the names used in the file.
    public static List<string> Films(JsonObject doc) => [.. Items(doc, "clips").Concat(Items(doc, "layers").Select(l => (JsonObject)l["clip"]!)).Select(c => Text(c["path"])!).Distinct()];
    static bool IsSound(JsonObject layer) => Text(layer["kind"]) switch { "audio" => true, "video" => false, _ => throw new FormatException() };

    /// Where a file named in the project lies on this computer: at its place, next to the project, or where packing puts it.
    public static string? Locate(string stored, string project)
    {
        if (FromStored(stored) is { } here && File.Exists(here)) return here;
        // A name written on a Mac may use other signs for the same letters.
        var name = stored[(stored.LastIndexOf('/') + 1)..].Normalize();
        var folder = Path.GetDirectoryName(Path.GetFullPath(project))!;
        return new[] { folder, Path.Combine(folder, Packed) }.Where(Directory.Exists).SelectMany(Directory.EnumerateFiles).FirstOrDefault(f => Path.GetFileName(f).Normalize().Equals(name, StringComparison.OrdinalIgnoreCase));
    }

    // The Mac refuses paths that do not begin with a slash, so C:\a.mp4 is written as /C:/a.mp4. There it only asks for the film.
    internal static string Stored(string path) => "/" + path.Replace('\\', '/');
    internal static string? FromStored(string s) => Regex.IsMatch(s, "^/([A-Za-z]:/|//)") ? s[1..].Replace('/', '\\') : null;

    /// Points every use of a film at its new place.
    public static void Relink(JsonObject doc, string old, string path) => Rename(doc, old, Stored(path));

    static void Rename(JsonObject doc, string old, string now)
    {
        if (old == now) return;
        if (Items(doc, "sources").Concat(Items(doc, "music")).Any(c => Text(c["path"]) == now)) throw new Failure(Tr($"Film {now[(now.LastIndexOf('/') + 1)..]} jest już w tym projekcie jako inny film."));
        void Walk(JsonNode? n)
        {
            if (n is JsonArray a) foreach (var i in a) Walk(i);
            if (n is not JsonObject o) return;
            if (Text(o["path"]) == old) o["path"] = now;
            foreach (var (_, v) in o) Walk(v);
        }
        Walk(doc);
    }

    /// The montage, and what in it cannot be seen or heard here.
    public static (Montage Montage, string[] Unseen) Build(JsonObject doc, string file)
    {
        try
        {
            SortedSet<string> unseen = [];
            Dictionary<string, Media> films = [];
            foreach (var stored in Films(doc)) films[stored] = Nagranie.Probe(Locate(stored, file) ?? throw new Failure(Tr("Brakuje pliku ") + stored));
            // The rest of the library may be missing.
            Media Known(JsonObject c)
            {
                var path = Text(c["path"])!;
                if (films.TryGetValue(path, out var m)) return m;
                try { if (Locate(path, file) is { } there) return films[path] = Nagranie.Probe(there); }
                catch (Failure) { }
                return films[path] = new(path, 0, 0, Number(c["end"])!.Value, 30, 0, Transfer.Sdr, true, "", 0);
            }
            Clip ReadClip(JsonObject c, bool main)
            {
                var media = Known(c);
                double start = Number(c["start"])!.Value, end = Number(c["end"])!.Value, volume = Number(c["volume"]) ?? 1, up = Number(c["fadeIn"]) ?? 0, down = Number(c["fadeOut"]) ?? 0;
                if (!(start >= 0) || !(end - start >= 0.001) || volume is not (>= 0 and <= 2) || !(up >= 0) || !(down >= 0)) throw new FormatException();
                if (main && !media.HasPicture) throw new Failure(Tr($"{media.Name} nie ma obrazu. To inny film."));
                if (end > media.Duration + 0.05) throw new Failure(Tr($"{media.Name} jest krótszy niż użyte fragmenty. To inny plik."));
                Join? join = ReadJoin(c["join"]);
                double speed = Number(c["speed"]) ?? 1, last = Number(c["speedEnd"]) ?? 1, steady = Number(c["steady"]) ?? 0;
                ImmutableArray<Knot> knots = [.. Items(c, "knots").Select(k => new Knot(Number(k["at"])!.Value, Number(k["speed"])!.Value))];
                double Part(string key, double usual = 0) => (Number(c[key]) ?? usual) is >= 0 and <= 1 and var v ? v : throw new FormatException();
                static bool Fast(double v) => v is >= 0.05 and <= 20;
                if (join != null && (join.Kind < 0 || !join.Valid) || !Fast(speed) || !Fast(last) || knots.Length > Knot.Most || knots.Any(k => !Fast(k.Speed)) || knots.Zip(knots.Skip(1)).Any(k => k.First.At >= k.Second.At) || steady is not (>= 0 and <= 1)) throw new FormatException();
                Grade grade = ReadGrade(c["grade"] as JsonObject, file, main ? unseen : []);
                Grade? last2 = c["gradeEnd"] is JsonObject e ? ReadGrade(e, file, []) : null;
                var worn = ReadWorn(c["worn"], file);
                Many<SavedLook> looks = [.. Items(c, "looks").Select(l => new SavedLook(Text(l["name"])!, ReadGrade(l["from"] as JsonObject, file, []), l["to"] is JsonObject t ? ReadGrade(t, file, []) : null, ReadWorn(l["worn"], file)))];
                Many<Trick> tricks = [.. Items(c, "tricks").Select(ReadTrick)];
                Many<Erase> erased = [.. Items(c, "erased").Select(ReadErase)];
                if (erased.Count > Erase.Most || erased.Select(x => x.Id).Distinct().Count() != erased.Count) throw new FormatException();
                if (last2 is { Valid: false } || last2?.Matches(grade) == false || worn is { Valid: false } || looks.Any(l => !l.Valid) || tricks.Any(t => t.Kind < 0)) throw new FormatException();
                var made = new Clip(media, grade)
                {
                    GradeEnd = last2, Worn = worn, Tricks = tricks, Looks = looks,
                    Id = Guid.Parse(Text(c["id"])!), Start = start, End = end, Volume = volume, Muted = Yes(c["muted"]), FadeIn = up, FadeOut = down, Rest = c,
                    Speed = speed, SpeedEnd = last, Knots = knots, Join = join, Frames = Each(c["frames"], ReadFraming), Ends = Each(c["ends"], ReadFraming), Spots = Each(c["spots"], ReadPlacing), Smooth = Yes(c["smooth"]), Steady = steady, Blend = Part("blend"), Rush = Part("rush"), RushEnd = Part("rushEnd"), RushX = Part("rushX", 0.5), RushY = Part("rushY", 0.5), Gyro = ReadGyro(c["gyro"]), Wind = Part("wind"),
                    Trail = ReadTrail(c["trail"]), FrameFollows = Yes(c["frameFollows"]), SpotFollows = Yes(c["spotFollows"]), Erased = erased
                };
                return Sound(made, made.TricksValid);
            }
            List<Clip> clips = [];
            foreach (var c in Items(doc, "clips")) clips.Add(ReadClip(c, true));
            var ids = clips.Select(c => c.Id).ToHashSet();
            if (ids.Count != clips.Count) throw new FormatException();
            List<Layer> layers = [];
            foreach (var l in Items(doc, "layers"))
            {
                var c = (JsonObject)l["clip"]!;
                Guid? anchor = Text(l["anchor"]) is { } a ? Guid.Parse(a) : null;
                var at = Number(l["at"])!.Value;
                if (anchor is { } g && !ids.Contains(g) || !(Math.Abs(at) < 360000)) throw new FormatException();
                Pane? pane = l["pane"] is JsonObject p ? new((Panes)Array.IndexOf(Slot.Layouts, Text(p["layout"])), (int)Number(p["index"])!.Value) { Gap = Number(p["gap"]) ?? 0, White = Yes(p["white"]) } : null;
                if (pane != null && (pane.Layout < 0 || !pane.Valid || IsSound(l))) throw new FormatException();
                layers.Add(new(IsSound(l), ReadClip(c, !IsSound(l)))
                {
                    Pane = pane,
                    Id = Guid.Parse(Text(l["id"])!), Anchor = anchor, At = at, Limit = Number(l["limit"]) ?? 0, Row = (int?)Number(l["row"]), Locked = Yes(l["locked"]), Off = Yes(l["off"]), Guide = Yes(l["guide"]), Duck = Number(l["duck"]) ?? 0, Rest = l
                });
                if (layers[^1].Duck is not (>= 0 and <= 1)) throw new FormatException();
            }
            if (layers.Select(l => l.Id).Distinct().Count() != layers.Count) throw new FormatException();
            List<Title> titles = [];
            foreach (var t in Items(doc, "titles"))
            {
                titles.Add(ReadTitle(t));
            }
            var marks = Items(doc, "marks").Select(m => new Marker(Text(m["name"])!, ReadPin(m["pin"])) { Id = Guid.Parse(Text(m["id"])!), Rest = m }).ToList();
            var bars = Items(doc, "bars").Select(b => new Bars(ReadPin(b["pin"]))
            {
                Id = Guid.Parse(Text(b["id"])!), Length = Number(b["length"]) ?? 4, Height = Number(b["height"]), In = Number(b["slideIn"]) ?? 0.7, Out = Number(b["slideOut"]) ?? 0.7, Rest = b
            }).ToList();
            if (bars.Any(b => !b.Valid)) throw new FormatException();
            // A tap knows its song by the path, which on this computer may be another one.
            var taps = Items(doc, "taps").Select(t => new Tap(Number(t["t"])!.Value, Yes(t["strong"]), Text(t["path"]) is { } p ? films.GetValueOrDefault(p)?.Path ?? p : null)).OrderBy(t => t.T).ToList();
            var metro = doc["metro"] is JsonObject r ? new Metro(Number(r["bpm"])!.Value, Number(r["from"])!.Value, (int)Number(r["bar"])!.Value, Yes(r["click"])) : null;
            if (taps.Count > Tap.Most || taps.Any(t => !(t.T >= 0)) || metro?.Valid == false) throw new FormatException();
            var shape = Array.IndexOf(Shapes, Text(doc["format"]) ?? Shapes[0]);
            var fps = (int)(Number(doc["fps"]) ?? 30);
            if (shape < 0 || fps is not (30 or 60)) throw new FormatException();
            var piece = doc["chosen"] is JsonObject x ? new Fragment(Number(x["from"])!.Value, Number(x["to"])!.Value) : null;
            if (piece?.Valid == false) throw new FormatException();
            // Files older than version 2 have no list of films, only the axis.
            var library = doc["sources"] is JsonArray ? Items(doc, "sources").Select(Known).ToList() : [];
            foreach (var c in clips) if (library.All(m => m.Path != c.Media.Path)) library.Add(c.Media);
            var main = doc["main"] as JsonObject;
            List<Past> past = [.. Items(doc, "past").Select(e => new Past(Guid.Parse(Text(e["id"])!), Epoch.AddSeconds(Number(e["date"])!.Value), Text(e["title"])!, [.. ((JsonArray)e["lines"]!).Select(l => Text(l)!)], [.. ((JsonArray)e["tinted"]!).Select(t => Guid.Parse(Text(t)!))], (JsonObject)e["was"]!.DeepClone())).TakeLast(Past.Most)];
            List<Media> songs = [.. Items(doc, "music").Select(Known)];
            return (new Montage(clips)
            {
                Taps = taps, Metro = metro,
                Library = library, Music = songs, Layers = layers, Titles = titles, Marks = marks, Bars = bars, Name = Text(doc["name"]), Shape = (Shape)shape, Fps = fps,
                Past = past, Chosen = piece, Four = Yes(doc["four"]), Suit = Yes(doc["suit"]), Locked = Yes(main?["locked"]), Hidden = Yes(main?["hidden"]), Silent = Yes(main?["silent"]), Rest = doc
            }, [.. unseen]);
        }
        catch (Exception e) when (Broken(e)) { throw new Failure(Tr("To nie jest prawidłowy projekt Zmory.")); }
    }

    static ImmutableDictionary<string, T> Each<T>(JsonNode? n, Func<JsonObject, T> read) =>
        n is not JsonObject o ? ImmutableDictionary<string, T>.Empty : o.All(p => Slot.Known(p.Key)) ? o.ToImmutableDictionary(p => p.Key, p => read((JsonObject)p.Value!)) : throw new FormatException();

    static T Sound<T>(T v, bool valid) => valid ? v : throw new FormatException();
    static Framing ReadFraming(JsonObject o)
    {
        var f = new Framing { Fit = (Fit)Array.IndexOf(Fits, Text(o["fit"])), Zoom = Number(o["zoom"])!.Value, X = Number(o["x"])!.Value, Y = Number(o["y"])!.Value };
        return Sound(f, f.Valid && f.Fit >= 0);
    }
    static JsonObject Write(Framing f) => new() { ["fit"] = Fits[(int)f.Fit], ["zoom"] = f.Zoom, ["x"] = f.X, ["y"] = f.Y };
    static Placing ReadPlacing(JsonObject o)
    {
        var p = new Placing { X = Number(o["x"]) ?? 0, Y = Number(o["y"]) ?? 0, Scale = Number(o["scale"]) ?? 1, Turn = Number(o["turn"]) ?? 0, Opacity = Number(o["opacity"]) ?? 1, Mirror = Yes(o["mirror"]) };
        return Sound(p, p.Valid);
    }
    static JsonObject Write(Placing p) => new() { ["x"] = p.X, ["y"] = p.Y, ["scale"] = p.Scale, ["turn"] = p.Turn, ["opacity"] = p.Opacity, ["mirror"] = p.Mirror };
    static Trail? ReadTrail(JsonNode? n)
    {
        if (n is not JsonObject o) return null;
        Many<double> Row(string key) => [.. ((JsonArray)o[key]!).Select(v => Number(v)!.Value)];
        var t = new Trail(Number(o["from"])!.Value, Number(o["width"])!.Value, Number(o["height"])!.Value, Row("times"), Row("xs"), Row("ys"), Row("sizes"), Number(o["lost"]));
        return Sound(t, t.Valid);
    }
    static JsonObject Write(Trail t)
    {
        static JsonArray Row(Many<double> v) => new([.. v.Select(x => (JsonNode)x)]);
        var o = new JsonObject { ["from"] = t.From, ["width"] = t.Width, ["height"] = t.Height, ["times"] = Row(t.Times), ["xs"] = Row(t.Xs), ["ys"] = Row(t.Ys), ["sizes"] = Row(t.Sizes) };
        Put(o, "lost", t.Lost);
        return o;
    }
    static readonly string[] Fillings = ["patch", "past", "drawn"];
    static Erase ReadErase(JsonObject o)
    {
        var e = new Erase(Number(o["x"])!.Value, Number(o["y"])!.Value, Number(o["width"])!.Value, Number(o["height"])!.Value)
        {
            Id = Guid.Parse(Text(o["id"])!), Trail = ReadTrail(o["trail"]), Round = Yes(o["round"]), Angle = Number(o["angle"])!.Value, Soft = Number(o["soft"])!.Value, Grow = Number(o["grow"])!.Value,
            Way = (Filling)Array.IndexOf(Fillings, Text(o["way"])), FromX = Number(o["fromX"])!.Value, FromY = Number(o["fromY"])!.Value
        };
        return Sound(e, e.Valid);
    }
    internal static JsonObject Write(Erase e)
    {
        var o = new JsonObject
        {
            ["id"] = Id(e.Id), ["x"] = e.X, ["y"] = e.Y, ["width"] = e.Width, ["height"] = e.Height, ["round"] = e.Round, ["angle"] = e.Angle, ["soft"] = e.Soft, ["grow"] = e.Grow,
            ["way"] = Fillings[(int)e.Way], ["fromX"] = e.FromX, ["fromY"] = e.FromY
        };
        Put(o, "trail", e.Trail is { } t ? Write(t) : null);
        return o;
    }
    static Gyro? ReadGyro(JsonNode? n)
    {
        if (n is not JsonObject o) return null;
        var g = new Gyro { Most = Number(o["most"]) ?? 1.3, Straight = Number(o["straight"]) ?? 0, Level = Number(o["level"]) ?? 0, Rows = o["rows"] == null || Yes(o["rows"]), Repair = Number(o["repair"]) ?? 0 };
        return Sound(g, g.Valid);
    }
    static JsonObject Write(Gyro g) => new() { ["most"] = g.Most, ["straight"] = g.Straight, ["level"] = g.Level, ["rows"] = g.Rows, ["repair"] = g.Repair };

    static Grade ReadGrade(JsonObject? g, string file, SortedSet<string> unseen)
    {
        if (g == null) return new();
        double At(string k) => Number(g[k]) ?? 0;
        var profile = Array.IndexOf(Profiles, Text(g["profile"]));
        if (profile < 0) throw new FormatException();
        Lut? Load(string? path)
        {
            if (path == null) return null;
            Lut? lut = null;
            try { if (Locate(path, file) is { } there) lut = Lut.Load(there); }
            catch (Exception e) when (e is Failure or IOException or UnauthorizedAccessException) { }
            if (lut == null) unseen.Add(Tr($"LUT {path[(path.LastIndexOf('/') + 1)..]} (brak pliku)"));
            return lut;
        }
        Wheel Turn(string k) => g[k] is JsonObject w ? new(Number(w["x"]) ?? 0, Number(w["y"]) ?? 0, Number(w["level"]) ?? 0) : default;
        Many<Dot> Dots(string k) => [.. Items(g, k).Select(d => new Dot(Number(d["x"])!.Value, Number(d["y"])!.Value))];
        string? lut = Text(g["lut"]), input = Text(g["inputLut"]);
        var made = new Grade
        {
            Exposure = At("exposure"), Temperature = At("temperature"), Tint = At("tint"), Contrast = At("contrast"), Highlights = At("highlights"),
            Shadows = At("shadows"), Saturation = At("saturation"), Vignette = At("vignette"), VignetteSize = Number(g["vignetteSize"]) ?? 0.5, Grain = At("grain"), GrainSize = Number(g["grainSize"]) ?? 0.3, Sharp = At("sharp"),
            Lut = Load(lut), LutPath = lut, LutAmount = Number(g["lutAmount"]) ?? 1, Profile = (Profile)profile, InputLut = Load(input), InputLutPath = input,
            Lift = Turn("lift"), Gamma = Turn("gamma"), Gain = Turn("gain"), Master = Dots("master"), Red = Dots("red"), Green = Dots("green"), Blue = Dots("blue"),
            Bands = [.. Items(g, "bands").Select(b => new Band(Number(b["hue"]) ?? 0, Number(b["saturation"]) ?? 0, Number(b["light"]) ?? 0))],
            Masks = [.. Items(g, "masks").Select(m => new Mask
            {
                Oval = Text(m["kind"]) switch { "oval" => true, "gradient" => false, _ => throw new FormatException() }, X = Number(m["x"])!.Value, Y = Number(m["y"])!.Value, Width = Number(m["width"])!.Value, Height = Number(m["height"])!.Value,
                Angle = Number(m["angle"])!.Value, Soft = Number(m["soft"])!.Value, Invert = Yes(m["invert"]), Follow = m["follow"] == null ? null : Yes(m["follow"]), Grade = ReadGrade(m["grade"] as JsonObject, file, unseen)
            })]
        };
        return Sound(made, made.Valid);
    }

    /// A style as the Mac keeps it, in a project and in a file of its own.
    internal static Style ReadStyle(JsonObject o, string file) => new(Text(o["id"])!, Text(o["name"])!, ReadGrade(o["grade"] as JsonObject, file, []))
    {
        Effects = Effects.All.Aggregate(new Effects(), (e, x) => x.Set(e, Math.Round(Number(o["effects"]?[x.Key]) ?? 0, 9))), Grey = Yes(o["grey"])
    };
    internal static JsonObject Write(Style s) => new()
    {
        ["id"] = s.Id, ["name"] = s.Name, ["grade"] = WriteGrade(s.Grade), ["grey"] = s.Grey, ["effects"] = new JsonObject(Effects.All.Select(x => KeyValuePair.Create(x.Key, (JsonNode?)x.Get(s.Effects))))
    };

    // MARK: parts that presets keep as well

    static Pin ReadPin(JsonNode? p) => new(Guid.Parse(Text(p!["clip"])!), Number(p["src"])!.Value);
    static JsonObject WritePin(Pin p) => new() { ["clip"] = Id(p.Clip), ["src"] = p.Source };
    static Join? ReadJoin(JsonNode? n) => n is JsonObject j ? new((Pass)Array.IndexOf(Passes, Text(j["kind"])), Number(j["length"])!.Value) : null;
    static JsonObject? Write(Join? j) => j is { } x ? new() { ["kind"] = Passes[(int)x.Kind], ["length"] = x.Length } : null;
    static Worn? ReadWorn(JsonNode? n, string file) => n is JsonObject w ? new(ReadStyle((JsonObject)w["style"]!, file)) { Strength = Number(w["strength"]) ?? 1 } : null;
    static JsonObject? Write(Worn? w) => w == null ? null : new() { ["style"] = Write(w.Style), ["strength"] = w.Strength };
    static Trick ReadTrick(JsonObject t) => new Trick((Trik)Array.IndexOf(Trick.Keys, Text(t["kind"])), Number(t["power"])!.Value) { Side = Number(t["side"]) ?? 0, Behind = Yes(t["behind"]), Hits = [.. ((t["hits"] as JsonArray) ?? []).Select(h => Number(h)!.Value)] };
    static JsonObject Write(Trick k) => new() { ["kind"] = Trick.Keys[(int)k.Kind], ["power"] = k.Power, ["side"] = k.Side, ["behind"] = k.Behind, ["hits"] = new JsonArray([.. k.Hits.Select(h => (JsonNode)h)]) };
    static Title ReadTitle(JsonObject t)
    {
        int look = Array.IndexOf(Looks, Text(t["look"]) ?? Looks[0]), place = Array.IndexOf(Places, Text(t["place"]) ?? Places[2]);
        if (look < 0 || place < 0) throw new FormatException();
        var made = new Title(Text(t["text"])!, ReadPin(t["pin"]))
        {
            Id = Guid.Parse(Text(t["id"])!), Length = Number(t["length"])!.Value, Look = (TitleLook)look, Place = (TitlePlace)place, Size = Number(t["size"]) ?? 1, Gold = Yes(t["gold"]), Behind = Yes(t["behind"]), Soft = t["soft"] == null || Yes(t["soft"]), Rest = t,
            Spot = Number(t["spotX"]) is { } right && Number(t["spotY"]) is { } down ? (right, down) : null
        };
        return Sound(made, made.Valid);
    }
    static JsonObject Write(Title t)
    {
        var o = Copy(t.Rest);
        (o["id"], o["text"], o["pin"], o["length"]) = (Id(t.Id), t.Text, WritePin(t.Pin), t.Length);
        (o["look"], o["place"], o["size"], o["gold"], o["soft"], o["behind"]) = (Looks[(int)t.Look], Places[(int)t.Place], t.Size, t.Gold, t.Soft, t.Behind);
        o.Remove("spotX");
        o.Remove("spotY");
        if (t.Spot is { } spot) (o["spotX"], o["spotY"]) = spot;
        return o;
    }

    // MARK: packing

    const string Packed = "Media";
    static readonly string[] Files = ["path", "lut", "inputLut"];
    static void Walk(JsonNode? n, Action<JsonObject, string, string> met)
    {
        if (n is JsonArray a) foreach (var i in a) Walk(i, met);
        if (n is not JsonObject o) return;
        foreach (var k in Files) if (o[k] is JsonValue v && v.TryGetValue<string>(out var s)) met(o, k, s);
        foreach (var (_, v) in o) Walk(v, met);
    }
    /// Every file named anywhere in a project.
    internal static HashSet<string> Named(JsonObject doc)
    {
        HashSet<string> all = [];
        Walk(doc, (_, _, s) => all.Add(s));
        return all;
    }
    /// What the montage needs as it is now, without what only its older states used.
    static List<(string Name, string? File)> Needed(JsonObject doc, string file)
    {
        var now = Copy(doc);
        now.Remove("past");
        return [.. Named(now).Order(StringComparer.Ordinal).Select(s => (s, Locate(s, file)))];
    }
    public static long PackSize(Montage m, string? home)
    {
        var file = home ?? Path.GetFullPath("x.lumora");
        return Needed(Write(m, file), file).Select(x => x.File).OfType<string>().Distinct().Sum(f => new FileInfo(f).Length);
    }

    /// A folder with the project and copies of everything it needs, for another computer. As in Sprzatanie.swift.
    public static void Pack(Montage m, string? home, string target, Action<int, int>? progress = null)
    {
        target = Path.GetFullPath(target);
        if (Directory.Exists(target) || File.Exists(target)) throw new Failure(Tr("Folder o tej nazwie już istnieje. Wybierz inną nazwę."));
        string name = Path.GetFileName(target), parent = Path.GetDirectoryName(target)!, file = Path.Combine(target, name + ".lumora");
        var doc = Write(m, home ?? file);
        var all = Needed(doc, home ?? file);
        if (all.Find(x => x.File == null).Name is { } lost) throw new Failure(Tr($"Brakuje pliku {lost[(lost.LastIndexOf('/') + 1)..]}. Najpierw go wskaż."));
        var files = all.Select(x => x.File!).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
        var bytes = files.Sum(f => new FileInfo(f).Length) + 1_000_000_000;
        if (Podklad.Free(parent) < bytes) throw new Failure(Tr($"Za mało miejsca. Potrzeba około {bytes / 1e9:0.0} GB."));
        var work = Path.Combine(parent, "niepelne-" + Guid.NewGuid());
        try
        {
            Directory.CreateDirectory(Path.Combine(work, Packed));
            Dictionary<string, string> names = new(StringComparer.OrdinalIgnoreCase);
            HashSet<string> taken = new(StringComparer.OrdinalIgnoreCase);
            foreach (var f in files)
            {
                progress?.Invoke(names.Count + 1, files.Count);
                var n = Path.GetFileName(f);
                for (var k = 2; !taken.Add(n); k++) n = $"{Path.GetFileNameWithoutExtension(f)}-{k}{Path.GetExtension(f)}";
                File.Copy(f, Path.Combine(work, Packed, n));
                names[f] = Stored(Path.Combine(target, Packed, n));
            }
            var now = all.ToDictionary(x => x.Name, x => names[x.File!]);
            Walk(doc, (o, k, s) => { if (now.TryGetValue(s, out var there)) o[k] = there; });
            (doc["name"], doc["home"]) = (name.Length > 120 ? name[..120] : name, Stored(file));
            Put(doc, Path.Combine(work, name + ".lumora"));
            // A virus scanner may still be reading what has just been written.
            for (var k = 0; ; k++)
                try { Directory.Move(work, target); break; }
                catch (Exception e) when (e is IOException or UnauthorizedAccessException && k < 10 && !Directory.Exists(target)) { Thread.Sleep(300); }
        }
        finally { if (Directory.Exists(work)) try { Directory.Delete(work, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } }
    }

    // MARK: saving

    public static void Save(Montage m, string file)
    {
        file = Path.GetFullPath(file);
        if (Path.GetExtension(file).ToLowerInvariant() != ".lumora") throw new Failure(Tr("Projekt musi mieć końcówkę .lumora."));
        Put(Write(m, file), file);
    }

    static void Put(JsonObject doc, string file)
    {
        var work = file + $".{Guid.NewGuid():N}.tmp";
        try
        {
            File.WriteAllText(work, doc.ToJsonString());
            File.Move(work, file, true);
        }
        finally { File.Delete(work); }
    }

    /// The montage as a working copy: with its own name, and the project file it belongs to, if any.
    internal static JsonObject Draft(Montage m, string? home, string file)
    {
        var doc = Write(m, home ?? file);
        Put(doc, "name", m.Name);
        if (home == null) doc.Remove("home");
        return doc;
    }
    public static void SaveDraft(Montage m, string? home, string file) => Put(Draft(m, home, file), file);
    /// The project file a working copy belongs to.
    public static string? Home(JsonObject doc) => Text(doc["home"]) is { } h ? FromStored(h) : null;

    /// The same montage. A film of the library gets a new number with every saving, and that says nothing.
    public static bool Alike(JsonObject a, JsonObject b)
    {
        static JsonObject Bare(JsonObject doc)
        {
            doc = JsonNode.Parse(doc.ToJsonString())!.AsObject();
            foreach (var k in new[] { "home", "version" }) doc.Remove(k);
            foreach (var i in Items(doc, "sources").Concat(Items(doc, "music"))) i.Remove("id");
            return doc;
        }
        return JsonNode.DeepEquals(Bare(a), Bare(b));
    }

    internal static JsonObject Write(Montage m, string file)
    {
        var doc = Copy(m.Rest);
        // First, so that a film with a new name gets it here as well.
        doc["past"] = new JsonArray([.. m.Past.Select(e => new JsonObject { ["id"] = Id(e.Id), ["date"] = (e.Date - Epoch).TotalSeconds, ["title"] = e.Title, ["lines"] = new JsonArray([.. e.Lines.Select(l => (JsonNode)l)]), ["was"] = e.Was.DeepClone(), ["tinted"] = new JsonArray([.. e.Tinted.Select(t => (JsonNode)Id(t))]) })]);
        // A film found next to the project keeps its Mac name, so the project still opens on both computers.
        foreach (var c in m.Clips.Concat(m.Layers.Select(l => l.Clip)))
            if (!c.Media.Missing && c.Rest != null && Text(c.Rest["path"]) is { } old && !Same(old, c.Media, file)) Rename(doc, old, Stored(c.Media.Path));
        string Named(Clip c) => c.Rest != null && Text(c.Rest["path"]) is { } old && Same(old, c.Media, file) ? old : Stored(c.Media.Path);
        // Pictures of the library first, so that a film used on the axis is written under the same name in both places.
        void Shelf(string key, IEnumerable<Media> all)
        {
            var was = Items(doc, key).ToList();
            var now = new JsonArray();
            foreach (var x in all)
                now.Add(was.FirstOrDefault(o => Same(Text(o["path"])!, x, file))?.DeepClone() ?? new JsonObject
                {
                    ["id"] = Id(Guid.NewGuid()), ["path"] = m.Clips.Concat(m.Layers.Select(l => l.Clip)).FirstOrDefault(c => c.Media.Path == x.Path) is { } user ? Named(user) : Stored(x.Path), ["start"] = 0.0, ["end"] = x.Duration
                });
            doc[key] = now;
        }
        Shelf("sources", m.Library);
        Shelf("music", m.Music);
        doc["clips"] = new JsonArray([.. m.Clips.Select(c => WriteClip(c, Named(c)))]);
        doc["layers"] = new JsonArray([.. m.Layers.Select(l =>
        {
            var o = Copy(l.Rest);
            o["id"] = Id(l.Id);
            o["kind"] = l.Sound ? "audio" : "video";
            o["clip"] = WriteClip(l.Clip, Named(l.Clip));
            Put(o, "anchor", l.Anchor is { } a ? Id(a) : null);
            o["at"] = l.At;
            o["limit"] = l.Limit;
            Put(o, "row", l.Row);
            Put(o, "pane", l.Pane is { } p ? new JsonObject { ["layout"] = Slot.Layouts[(int)p.Layout], ["index"] = p.Index, ["gap"] = p.Gap, ["white"] = p.White } : null);
            o["locked"] = l.Locked;
            o["off"] = l.Off;
            o["guide"] = l.Guide;
            o["duck"] = l.Duck;
            return o;
        })]);
        doc["titles"] = new JsonArray([.. m.Titles.Select(Write)]);
        doc["marks"] = new JsonArray([.. m.Marks.Select(k =>
        {
            var o = Copy(k.Rest);
            (o["id"], o["name"], o["pin"]) = (Id(k.Id), k.Name, WritePin(k.Pin));
            return o;
        })]);
        Put(doc, "chosen", m.Chosen is { } part ? new JsonObject { ["from"] = part.From, ["to"] = part.To } : null);
        doc["bars"] = new JsonArray([.. m.Bars.Select(b =>
        {
            var o = Copy(b.Rest);
            (o["id"], o["pin"], o["length"], o["slideIn"], o["slideOut"]) = (Id(b.Id), WritePin(b.Pin), b.Length, b.In, b.Out);
            Put(o, "height", b.Height);
            return o;
        })]);
        doc["taps"] = new JsonArray([.. m.Taps.Select(t =>
        {
            var o = new JsonObject { ["t"] = t.T, ["strong"] = t.Strong };
            if (t.Path is { } p) o["path"] = m.Clips.Concat(m.Layers.Select(l => l.Clip)).FirstOrDefault(c => c.Media.Path == p) is { } user ? Named(user) : m.Music.FirstOrDefault(x => x.Path == p) is { } x && Items(doc, "music").FirstOrDefault(i => Same(Text(i["path"])!, x, file)) is { } i ? Text(i["path"]) : p.StartsWith('/') ? p : Stored(p);
            return o;
        })]);
        Put(doc, "metro", m.Metro is { } beat ? new JsonObject { ["bpm"] = beat.Bpm, ["from"] = beat.From, ["bar"] = beat.Bar, ["click"] = beat.Click } : null);
        doc["main"] = new JsonObject { ["locked"] = m.Locked, ["hidden"] = m.Hidden, ["silent"] = m.Silent };
        (doc["four"], doc["suit"]) = (m.Four, m.Suit);
        doc["format"] = Shapes[(int)m.Shape];
        doc["fps"] = m.Fps;
        doc["name"] = Path.GetFileNameWithoutExtension(file) is var n && n.Length > 120 ? n[..120] : n;
        doc["home"] = Stored(file);
        // Older programs must refuse a file whose edits they would drop.
        var version = 2;
        var all = m.Clips.Concat(m.Layers.Select(l => l.Clip)).ToList();
        if (m.Layers.Count > 0 || m.Clips.Any(c => c.Grade != new Grade() || c.Volume != 1 || c.FadeIn > 0 || c.FadeOut > 0 || !c.Plain)) version = 3;
        if (all.Any(c => c.Grade.Bands.Count > 0)) version = 4;
        if (all.Any(c => c.Grade.Masks.Count > 0)) version = 5;
        if (m.Shape != Shape.Wide || all.Any(c => !c.Frames.IsEmpty)) version = 6;
        if (all.Any(c => c.Blend > 0 || c.Rush > 0 || c.RushEnd > 0)) version = 7;
        if (all.Any(c => c.Grade is not { Vignette: 0, Grain: 0, Sharp: 0 } || c.GradeEnd != null)) version = 8;
        if (m.Titles.Count > 0 || m.Marks.Count > 0 || m.Music.Count > 0 || m.Clips.Any(c => c.Join != null) || m.Layers.Any(l => l.Pane != null)) version = 9;
        if (m.Fps != 30 || all.Any(c => c.Grade.Log || c.Trail != null || c.Smooth)) version = 10;
        if (m.Four || m.Suit || m.Past.Count > 0 || m.Taps.Count > 0 || m.Metro != null || m.Layers.Any(l => l.Guide || l.Duck > 0) || all.Any(c => !c.Ends.IsEmpty || c.Steady > 0 || c.Wind > 0)) version = 11;
        if (all.Any(c => c.Worn != null)) version = 12;
        if (all.Any(c => c.Grade.Profile == Profile.DLog || c.Grade.InputLutPath != null)) version = 13;
        if (m.Bars.Count > 0) version = 14;
        if (all.Any(c => c.Erased.Count > 0)) version = 15;
        if (m.Locked || m.Hidden || m.Silent || m.Chosen != null || m.Layers.Any(l => l.Row != null || l.Locked || l.Off) || all.Any(c => !c.Knots.IsEmpty || !c.Spots.IsEmpty || c.Grade.Sharp > 0)) version = 16;
        if (m.Titles.Any(t => t.Behind) || m.Clips.Any(c => c.Join?.Kind >= Pass.Whip) || all.Any(c => c.Tricks.Count > 0)) version = 17;
        if (all.Any(c => c.Gyro != null)) version = 18;
        doc["version"] = Math.Max(version, (int)(Number(m.Rest?["version"]) ?? 1));
        return doc;
    }

    /// The Mac counts time from here.
    static readonly DateTime Epoch = new(2001, 1, 1, 0, 0, 0, DateTimeKind.Utc);
    static JsonObject Copy(JsonObject? o) => o == null ? [] : (JsonObject)o.DeepClone();

    /// A name in the file means this film.
    static bool Same(string stored, Media m, string project) => stored == Stored(m.Path) || (m.Missing ? stored == m.Path : string.Equals(Locate(stored, project), m.Path, StringComparison.OrdinalIgnoreCase));

    static JsonObject WriteClip(Clip c, string path)
    {
        var o = Copy(c.Rest);
        o["id"] = Id(c.Id);
        o["path"] = path;
        o["start"] = c.Start;
        o["end"] = c.End;
        (o["volume"], o["muted"], o["fadeIn"], o["fadeOut"]) = (c.Volume, c.Muted, Math.Min(c.FadeIn, c.Length), Math.Min(c.FadeOut, c.Length));
        (o["speed"], o["speedEnd"], o["steady"], o["wind"]) = (c.Speed, c.SpeedEnd, c.Steady, c.Wind);
        (o["blend"], o["rush"], o["rushEnd"], o["rushX"], o["rushY"]) = (c.Blend, c.Rush, c.RushEnd, c.RushX, c.RushY);
        o["smooth"] = c.Smooth;
        o["knots"] = new JsonArray([.. c.Knots.Select(k => new JsonObject { ["at"] = k.At, ["speed"] = k.Speed })]);
        Put(o, "join", Write(c.Join));
        o["frames"] = new JsonObject(c.Frames.Select(f => KeyValuePair.Create(f.Key, (JsonNode?)Write(f.Value))));
        o["ends"] = new JsonObject(c.Ends.Select(f => KeyValuePair.Create(f.Key, (JsonNode?)Write(f.Value))));
        o["spots"] = new JsonObject(c.Spots.Select(f => KeyValuePair.Create(f.Key, (JsonNode?)Write(f.Value))));
        Put(o, "gyro", c.Gyro is { } g ? Write(g) : null);
        Put(o, "trail", c.Trail is { } t ? Write(t) : null);
        (o["frameFollows"], o["spotFollows"]) = (c.FrameFollows, c.SpotFollows);
        o["erased"] = new JsonArray([.. c.Erased.Select(Write)]);
        o["grade"] = WriteGrade(c.Grade);
        // The Mac takes either a profile or the maker's table, and both ends of a changing colour built alike.
        Put(o, "gradeEnd", c.GradeEnd is { } end ? WriteGrade(end) : null);
        Put(o, "worn", Write(c.Worn));
        o["looks"] = new JsonArray([.. c.Looks.Select(l =>
        {
            var x = new JsonObject { ["name"] = l.Name, ["from"] = WriteGrade(l.From) };
            if (l.To != null) x["to"] = WriteGrade(l.To);
            if (Write(l.Worn) is { } w) x["worn"] = w;
            return x;
        })]);
        o["tricks"] = new JsonArray([.. c.Tricks.Select(Write)]);
        return o;
    }

    static JsonObject WriteGrade(Grade g)
    {
        var o = new JsonObject();
        foreach (var (k, w) in new[] { ("lift", g.Lift), ("gamma", g.Gamma), ("gain", g.Gain) }) o[k] = new JsonObject { ["x"] = w.X, ["y"] = w.Y, ["level"] = w.Level };
        foreach (var (k, c) in new[] { ("master", g.Master), ("red", g.Red), ("green", g.Green), ("blue", g.Blue) }) o[k] = new JsonArray([.. c.Select(d => new JsonObject { ["x"] = d.X, ["y"] = d.Y })]);
        o["bands"] = new JsonArray([.. g.Bands.Select(b => new JsonObject { ["hue"] = b.Hue, ["saturation"] = b.Saturation, ["light"] = b.Light })]);
        o["masks"] = new JsonArray([.. g.Masks.Select(m =>
        {
            var x = new JsonObject { ["kind"] = m.Oval ? "oval" : "gradient", ["x"] = m.X, ["y"] = m.Y, ["width"] = m.Width, ["height"] = m.Height, ["angle"] = m.Angle, ["soft"] = m.Soft, ["invert"] = m.Invert, ["grade"] = WriteGrade(m.Grade) };
            Put(x, "follow", m.Follow);
            return x;
        })]);
        foreach (var (k, v) in new[]
                 {
                     ("exposure", g.Exposure), ("temperature", g.Temperature), ("tint", g.Tint), ("contrast", g.Contrast), ("highlights", g.Highlights),
                     ("shadows", g.Shadows), ("saturation", g.Saturation), ("lutAmount", g.LutAmount),
                     ("vignette", g.Vignette), ("vignetteSize", g.VignetteSize), ("grain", g.Grain), ("grainSize", g.GrainSize), ("sharp", g.Sharp)
                 }) o[k] = v;
        Put(o, "lut", g.LutPath);
        Put(o, "profile", Profiles[(int)g.Profile]);
        if (g.Profile == Profile.None) Put(o, "inputLut", g.InputLutPath);
        return o;
    }

    static void Put(JsonObject o, string key, JsonNode? value) { if (value == null) o.Remove(key); else o[key] = value; }

    // MARK: reading the parts

    /// Something else in the project hangs on this clip.
    internal static bool Tied(JsonObject doc, Guid clip) => doc.Any(p => p.Key is not ("clips" or "sources" or "music" or "past" or "layers" or "titles" or "marks" or "bars") && p.Value?.ToJsonString().Contains(clip.ToString(), StringComparison.OrdinalIgnoreCase) == true);

    static bool Yes(JsonNode? n) => n?.GetValueKind() == JsonValueKind.True;
    static string Id(Guid g) => g.ToString().ToUpperInvariant();
    static IEnumerable<JsonObject> Items(JsonObject doc, string key) => doc[key] is JsonArray a ? a.Select(i => (JsonObject)i!) : [];
    static string? Text(JsonNode? n) => n?.GetValueKind() == JsonValueKind.String ? n.GetValue<string>() : null;
    static double? Number(JsonNode? n) => n?.GetValueKind() == JsonValueKind.Number ? double.Parse(n.ToJsonString(), CultureInfo.InvariantCulture) : null;

    /// Anything other than zeros, "no" and empty lists.
    static bool Used(JsonNode? n) => n switch
    {
        null => false,
        JsonArray a => a.Count > 0,
        JsonObject o => o.Any(p => Used(p.Value)),
        _ => n.GetValueKind() switch { JsonValueKind.Number => Number(n) != 0, JsonValueKind.False => false, _ => true }
    };
}
