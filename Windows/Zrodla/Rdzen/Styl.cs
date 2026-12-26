using System.Text.Json;
using System.Text.Json.Nodes;

namespace Zmora.Rdzen;

/// The same words for colour as in Propozycja.swift: ready styles and the assistant are written with them.
public static class GradeText
{
    internal static readonly (string Word, Func<Grade, double> Get, Func<Grade, double, Grade> Set)[] Simple =
    [
        ("ekspozycja", g => g.Exposure, (g, v) => g with { Exposure = v }), ("temperatura", g => g.Temperature, (g, v) => g with { Temperature = v }), ("odcien", g => g.Tint, (g, v) => g with { Tint = v }), ("kontrast", g => g.Contrast, (g, v) => g with { Contrast = v }),
        ("swiatla", g => g.Highlights, (g, v) => g with { Highlights = v }), ("cienie", g => g.Shadows, (g, v) => g with { Shadows = v }), ("nasycenie", g => g.Saturation, (g, v) => g with { Saturation = v })
    ];
    internal static readonly (string Word, Func<Grade, Wheel> Get, Func<Grade, Wheel, Grade> Set)[] Wheels = [("cienie", g => g.Lift, (g, v) => g with { Lift = v }), ("srednie", g => g.Gamma, (g, v) => g with { Gamma = v }), ("swiatla", g => g.Gain, (g, v) => g with { Gain = v })];
    internal static readonly (string Word, Func<Grade, Many<Dot>> Get, Func<Grade, Many<Dot>, Grade> Set)[] Curves = [("rgb", g => g.Master, (g, v) => g with { Master = v }), ("r", g => g.Red, (g, v) => g with { Red = v }), ("g", g => g.Green, (g, v) => g with { Green = v }), ("b", g => g.Blue, (g, v) => g with { Blue = v })];
    internal static readonly (string Word, Func<Grade, double> Get, Func<Grade, double, Grade> Set, double Low)[] Finish =
    [
        ("winieta", g => g.Vignette, (g, v) => g with { Vignette = v }, -1), ("wielkosc_winiety", g => g.VignetteSize, (g, v) => g with { VignetteSize = v }, 0), ("ziarno", g => g.Grain, (g, v) => g with { Grain = v }, 0),
        ("wielkosc_ziarna", g => g.GrainSize, (g, v) => g with { GrainSize = v }, 0), ("wyostrzenie", g => g.Sharp, (g, v) => g with { Sharp = v }, 0)
    ];
    internal static readonly (string Word, Func<Mask, double> Get, Func<Mask, double, Mask> Set, double Low, double High)[] Places =
    [
        ("x", m => m.X, (m, v) => m with { X = v }, 0, 1), ("y", m => m.Y, (m, v) => m with { Y = v }, 0, 1), ("szerokosc", m => m.Width, (m, v) => m with { Width = v }, 0.05, 2), ("wysokosc", m => m.Height, (m, v) => m with { Height = v }, 0.05, 2),
        ("kat", m => m.Angle, (m, v) => m with { Angle = v }, -180, 180), ("miekkosc", m => m.Soft, (m, v) => m with { Soft = v }, 0, 1)
    ];
    static readonly string?[] profiles = [null, "apple_log", "apple_log_2", "d_log"];

    internal static double Round(double v) => Math.Round(v, 3);
    /// A number from outside, within its limits.
    internal static double Number(JsonNode? n, string name, double low, double high)
    {
        if (n is JsonValue v && v.GetValueKind() == JsonValueKind.Number && v.Deserialize<double>() is var d && double.IsFinite(d) && d >= low - 1e-9 && d <= high + 1e-9) return Math.Clamp(d, low, high);
        throw new Failure(FormattableString.Invariant($"Pole {name}: liczba od {low} do {high}."));
    }
    internal static bool Flag(JsonNode? n, string name) => n?.GetValueKind() switch { JsonValueKind.True => true, JsonValueKind.False => false, _ => throw new Failure($"Pole {name}: true albo false.") };
    internal static string Word(JsonNode? n) => n?.GetValueKind() == JsonValueKind.String ? n.GetValue<string>() : "";
    static string Short(string s, int n) => s.Length > n ? s[..n] : s;

    /// Labels of LUTs in place of their files, which the assistant never sees.
    public static JsonObject Write(Grade g, IReadOnlyList<LutShelf.Item>? luts = null)
    {
        string Label(string path) => luts?.FirstOrDefault(i => i.Path == path)?.Label ?? "ustawiony przez użytkownika";
        var o = new JsonObject();
        foreach (var (n, get, _) in Simple) o[n] = Round(get(g));
        JsonObject Group(IEnumerable<(string, JsonNode?)> all) => new(all.Where(p => p.Item2 != null).Select(p => KeyValuePair.Create(p.Item1, p.Item2)));
        void Put(string key, JsonObject all) { if (all.Count > 0) o[key] = all; }
        Put("kola", Group(Wheels.Select(w => (w.Word, (JsonNode?)(w.Get(g) is var v && v != default ? new JsonObject { ["x"] = Round(v.X), ["y"] = Round(v.Y), ["poziom"] = Round(v.Level) } : null)))));
        Put("krzywe", Group(Curves.Select(c => (c.Word, (JsonNode?)(c.Get(g) is { Count: > 0 } v ? new JsonArray([.. v.Select(d => new JsonArray(Round(d.X), Round(d.Y)))]) : null)))));
        Put("barwy", Group(g.Bands.Select((b, i) => (Bands.Keys[i], (JsonNode?)(b != default ? new JsonObject { ["odcien"] = Round(b.Hue), ["nasycenie"] = Round(b.Saturation), ["jasnosc"] = Round(b.Light) } : null)))));
        if (g.Masks.Count > 0) o["maski"] = new JsonArray([.. g.Masks.Select(Write)]);
        foreach (var (n, get, _, _) in Finish) if (get(g) != get(new())) o[n] = Round(get(g));
        if (g.Profile != Profile.None) o["profil"] = profiles[(int)g.Profile];
        if (g.InputLutPath != null) o["lut_wejsciowy"] = Label(g.InputLutPath);
        if (g.LutPath != null) (o["lut"], o["sila_lut"]) = (Label(g.LutPath), Round(g.LutAmount));
        return o;
    }
    static JsonObject Write(Mask m)
    {
        var o = new JsonObject { ["typ"] = m.Title, ["odwroc"] = m.Invert };
        foreach (var p in Places) if (m.Oval || p.Word is not ("szerokosc" or "wysokosc")) o[p.Word] = Round(p.Get(m));
        if (m.Follow == true) o["sledz"] = true;
        var g = Write(m.Grade);
        foreach (var (n, get, _) in Simple) if (Round(get(m.Grade)) == 0) g.Remove(n);
        o["korekcja"] = g;
        return o;
    }

    static Mask ReadMask(JsonNode? n)
    {
        if (n is not JsonObject d || Word(d["typ"]) is not ("gradient" or "owal") || d["korekcja"] is not JsonObject g) throw new Failure("Maska ma pola typ (gradient albo owal) i korekcja.");
        var m = Mask.Fresh(Word(d["typ"]) == "owal");
        foreach (var (key, v) in d)
        {
            if (key is "typ" or "korekcja") continue;
            if (key == "odwroc") m = m with { Invert = Flag(v, key) };
            else if (key == "sledz") m = m with { Follow = Flag(v, key) ? true : null };
            else if (Places.FirstOrDefault(p => p.Word == key) is { Word: not null } p && (m.Oval || key is not ("szerokosc" or "wysokosc"))) m = p.Set(m, Number(v, key, p.Low, p.High));
            else throw new Failure($"Nieznane pole maski „{Short(key, 20)}”.");
        }
        if (g.ContainsKey("maski")) throw new Failure("Maska nie może zawierać kolejnych masek.");
        if (Finish.Select(f => f.Word).Concat(["lut", "sila_lut", "profil", "lut_wejsciowy"]).Any(g.ContainsKey)) throw new Failure("Winieta, ziarno, profil i LUT działają na cały kadr, nie w masce.");
        return g.Count == 0 ? m : m with { Grade = Read(g, new()) };
    }

    /// Settings left out keep their present value.
    public static Grade Read(JsonNode? raw, Grade old, IReadOnlyList<LutShelf.Item>? luts = null)
    {
        if (raw is not JsonObject { Count: > 0 } d) throw new Failure("Brak ustawień w polu korekcja.");
        var g = old;
        LutShelf.Item Known(string label) => luts?.FirstOrDefault(i => i.Label.Equals(label, StringComparison.OrdinalIgnoreCase)) ?? throw new Failure($"Nie ma LUT „{Short(label, 12)}”. Sprawdź odczytaj_luty.");
        // The LUT first: a new one starts at full strength unless told otherwise.
        if (d["lut"] is { } l)
        {
            if (Word(l) is not { Length: > 0 } label) throw new Failure("Pole lut: oznaczenie z odczytaj_luty, np. L1, albo „brak”.");
            if (label.ToLowerInvariant() == "brak") g = g with { Lut = null, LutPath = null, LutAmount = 1 };
            else if (Known(label) is var i && i.Path != old.LutPath) g = g with { Lut = i.Load(), LutPath = i.Path, LutAmount = 1 };
        }
        if (d["profil"] is { } profile)
        {
            var k = Word(profile) == "brak" ? 0 : Array.IndexOf(profiles, Word(profile));
            if (k < 0) throw new Failure("Pole profil: apple_log, apple_log_2, d_log albo brak. D-Log M nie ma profilu: użyj lut_wejsciowy z tabelą producenta.");
            g = g with { Profile = (Profile)k };
            if (k > 0) g = g with { InputLut = null, InputLutPath = null };
        }
        if (d["lut_wejsciowy"] is { } input)
        {
            if (Word(input) is not { Length: > 0 } label) throw new Failure("Pole lut_wejsciowy: oznaczenie z odczytaj_luty, np. L1, albo „brak”.");
            if (label.ToLowerInvariant() == "brak") g = g with { InputLut = null, InputLutPath = null };
            else
            {
                if (d["profil"] is { } both && Word(both) != "brak") throw new Failure("Podaj profil albo lut_wejsciowy, nie oba naraz.");
                var i = Known(label);
                g = g with { Profile = Profile.None };
                if (i.Path != old.InputLutPath) g = g with { InputLut = i.Load(), InputLutPath = i.Path };
            }
        }
        if (d["sila_lut"] is { } force)
        {
            if (g.LutPath == null) throw new Failure("Pole sila_lut działa tylko z LUT. Podaj też lut.");
            g = g with { LutAmount = Number(force, "sila_lut", 0, 1) };
        }
        foreach (var (name, v) in d)
        {
            if (name is "lut" or "sila_lut" or "profil" or "lut_wejsciowy") continue;
            if (Finish.FirstOrDefault(f => f.Word == name) is { Word: not null } f) g = f.Set(g, Number(v, name, f.Low, 1));
            else if (Simple.FirstOrDefault(s => s.Word == name) is { Word: not null } s) g = s.Set(g, Number(v, name, name == "ekspozycja" ? -4 : -1, name == "ekspozycja" ? 4 : 1));
            else if (name == "kola" && v is JsonObject circles)
                foreach (var (part, n) in circles)
                {
                    if (Wheels.FirstOrDefault(w => w.Word == part) is not { Word: not null } w || n is not JsonObject o || o.Any(p => p.Key is not ("x" or "y" or "poziom"))) throw new Failure("Koła: cienie, srednie, swiatla z polami x, y, poziom.");
                    var was = w.Get(g);
                    double Part(string k, double usual) => o[k] is { } x ? Number(x, k, -1, 1) : usual;
                    g = w.Set(g, new(Part("x", was.X), Part("y", was.Y), Part("poziom", was.Level)));
                }
            else if (name == "barwy" && v is JsonObject colours)
                foreach (var (part, n) in colours)
                {
                    var i = Array.IndexOf(Bands.Keys, part);
                    if (i < 0 || n is not JsonObject o || o.Any(p => p.Key is not ("odcien" or "nasycenie" or "jasnosc"))) throw new Failure("Barwy: " + string.Join(", ", Bands.Keys) + " z polami odcien, nasycenie, jasnosc.");
                    double Part(string k, double usual) => o[k] is { } x ? Number(x, k, -1, 1) : usual;
                    g = g with { Bands = Bands.Set(g.Bands, i, b => new(Part("odcien", b.Hue), Part("nasycenie", b.Saturation), Part("jasnosc", b.Light))) };
                }
            else if (name == "maski")
            {
                if (v is not JsonArray { Count: <= Mask.Most } list) throw new Failure($"Pole maski: lista do {Mask.Most} masek.");
                // A mask sent back unchanged keeps the user's exact values, without rounding.
                g = g with { Masks = [.. list.Select((n, i) => i < old.Masks.Count && JsonNode.DeepEquals(n, Write(old.Masks[i])) ? old.Masks[i] : ReadMask(n))] };
            }
            else if (name == "krzywe" && v is JsonObject lines)
                foreach (var (part, n) in lines)
                {
                    if (Curves.FirstOrDefault(c => c.Word == part) is not { Word: not null } c || n is not JsonArray list || list.Count is not (0 or (>= 2 and <= 16)) || list.Any(p => p is not JsonArray { Count: 2 })) throw new Failure("Krzywe: rgb, r, g, b jako lista 2–16 punktów [x, y].");
                    g = c.Set(g, [.. list.Select(p => new Dot(Number(p![0], "x", 0, 1), Number(p[1], "y", 0, 1))).OrderBy(p => p.X)]);
                }
            else throw new Failure($"Nieznane ustawienie „{Short(name, 20)}”.");
        }
        return g;
    }
}

/// LUTs that the program knows: those used in the film and those the user has opened. The assistant sees only the labels.
public static class LutShelf
{
    /// The name without what Keep adds to it.
    public static string Title(string path) => System.Text.RegularExpressions.Regex.Replace(System.IO.Path.GetFileNameWithoutExtension(path), "-[0-9a-f]{8}$", "");
    /// Copies a table to the program's own folder, so a project does not lose it.
    public static Lut Keep(string file, string folder)
    {
        var data = File.ReadAllBytes(file);
        _ = new Lut(System.Text.Encoding.UTF8.GetString(data));
        var tag = Convert.ToHexStringLower(System.Security.Cryptography.SHA256.HashData(data).AsSpan(0, 4));
        var target = System.IO.Path.Combine(folder, $"{System.IO.Path.GetFileNameWithoutExtension(file)}-{tag}.cube");
        if (!File.Exists(target)) { Directory.CreateDirectory(folder); File.WriteAllBytes(target, data); }
        return Lut.Load(target);
    }
    public sealed record Item(string Label, string Name, string Path, Lut? Lut)
    {
        public Lut Load() => Lut ?? throw new Failure(Tr($"Brakuje pliku LUT {Label}."));
    }
    /// known: every table seen since the program was opened, so a label never changes its meaning.
    public static List<Item> Of(Montage m, IEnumerable<Lut> opened, List<string> known)
    {
        var used = m.Clips.Concat(m.Layers.Where(l => !l.Sound).Select(l => l.Clip)).SelectMany(c => new[] { c.Grade, c.GradeEnd, c.Worn?.Style.Grade }).OfType<Grade>().SelectMany(g => new[] { (g.LutPath, g.Lut), (g.InputLutPath, g.InputLut) }).Where(p => p.Item1 != null);
        return [.. used.Concat(opened.Select(l => ((string?)Projekt.Stored(l.Path), (Lut?)l))).DistinctBy(p => p.Item1).Select(p =>
        {
            var i = known.IndexOf(p.Item1!);
            if (i < 0) { i = known.Count; known.Add(p.Item1!); }
            return new Item($"L{i + 1}", Title(p.Item1!), p.Item1!, p.Item2);
        }).OrderBy(i => known.IndexOf(i.Path))];
    }
}

/// Styles saved by the user, one file for each, written as on the Mac. A damaged file is left alone and only mentioned.
public sealed class StyleShelf
{
    public const int Most = 100;
    readonly string folder;
    readonly Dictionary<string, string> files = [];
    public List<Style> Own { get; } = [];
    public List<string> Broken { get; } = [];

    public StyleShelf(string folder)
    {
        this.folder = folder;
        if (!Directory.Exists(folder)) return;
        foreach (var f in new DirectoryInfo(folder).GetFiles("*.json").OrderBy(f => f.CreationTimeUtc).ThenBy(f => f.Name))
            try
            {
                if (f.Length >= 1_000_000 || JsonNode.Parse(File.ReadAllText(f.FullName)) is not JsonObject o || Projekt.ReadStyle(o, f.FullName) is not { Valid: true } s || files.ContainsKey(s.Id) || Style.Built.Any(b => b.Id == s.Id)) throw new FormatException();
                files[s.Id] = f.FullName;
                Own.Add(s);
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException || Projekt.Broken(e)) { Broken.Add(f.Name); }
    }

    /// Labels for the assistant, which never sees the user's names.
    public string? Label(Style s) => Style.Built.Any(b => b.Id == s.Id) ? s.Id : Own.FindIndex(o => o.Id == s.Id) is >= 0 and var i ? $"U{i + 1}" : null;
    public Style? Find(string word) => Style.Built.FirstOrDefault(s => s.Id.Equals(word, StringComparison.OrdinalIgnoreCase) || s.Name.Equals(word, StringComparison.OrdinalIgnoreCase)) ?? Own.Where((_, i) => $"U{i + 1}".Equals(word, StringComparison.OrdinalIgnoreCase)).FirstOrDefault();

    public void Save(Style s)
    {
        if (!s.Valid || Style.Built.Any(b => b.Id == s.Id)) throw new Failure(Tr("Nie można zapisać tego stylu."));
        var known = files.TryGetValue(s.Id, out var target);
        if (!known && Own.Count >= Most) throw new Failure(Tr($"Możesz mieć najwyżej {Most} własnych stylów. Usuń któryś."));
        target ??= System.IO.Path.Combine(folder, $"styl-{Guid.NewGuid()}.json");
        Directory.CreateDirectory(folder);
        File.WriteAllText(target + ".tmp", Projekt.Write(s).ToJsonString());
        File.Move(target + ".tmp", target, true);
        files[s.Id] = target;
        if (Own.FindIndex(o => o.Id == s.Id) is >= 0 and var i) Own[i] = s; else Own.Add(s);
    }
    public void Delete(string id)
    {
        if (!files.Remove(id, out var f)) return;
        File.Delete(f);
        Own.RemoveAll(s => s.Id == id);
    }
}

public sealed partial record Clip
{
    /// The look of this clip as a style. A style that is already on the clip is saved as it is.
    public Style Styled(string raw, string? id = null)
    {
        var name = raw.Trim() is var n && n.Length > 60 ? n[..60] : n;
        if (name == "") throw new Failure(Tr("Wpisz nazwę stylu."));
        id ??= "u-" + Guid.NewGuid();
        if (Worn != null) return Worn.Style with { Id = id, Name = name };
        if (Grade.Looking == new Grade()) throw new Failure(Tr("To ujęcie ma tylko wyrównanie koloru. Najpierw ustaw wygląd, na przykład kontrast, koła albo krzywe."));
        return new(id, name, Grade.Looking);
    }
    /// The same picture, but its look becomes a style.
    public Clip Moved(string name) => Unmovable is { } why ? throw new Failure(why) : this with { Grade = Grade.Level, Worn = new(Styled(name)) };
    /// Why the look cannot move to a style without changing the picture.
    public string? Unmovable => Worn != null ? Tr("Ujęcie ma już styl.") : Grade.Masks.Count > 0 ? Tr("Ujęcie ma maski, które działają przed stylem.") : GradeEnd != null ? Tr("Kolor zmienia się w czasie, a styl jest stały.") : Grade.Looking == new Grade() ? Tr("Ujęcie ma samo wyrównanie, bez wyglądu.") : null;
}

/// Another version of a clip's colour, kept under a name.
public sealed record SavedLook(string Name, Grade From, Grade? To, Worn? Worn)
{
    public const int Most = 12;
    public bool Valid => Name.Length is > 0 and <= 60 && From.Valid && To?.Valid != false && To?.Matches(From) != false && Worn?.Valid != false;
}
public sealed partial record Clip
{
    public Many<SavedLook> Looks { get; init; }
    public bool LooksValid => Looks.Count <= SavedLook.Most && Looks.All(l => l.Valid) && Looks.Select(l => l.Name).Distinct().Count() == Looks.Count;
    /// Which saved version is on the clip now, or -1.
    public int Version { get { for (var i = 0; i < Looks.Count; i++) if (Looks[i] with { Name = "" } == new SavedLook("", Grade, GradeEnd, Worn)) return i; return -1; } }
    /// Saves the present colour. The same name replaces its old version.
    public Clip KeepLook(string raw)
    {
        var name = raw.Trim() is var n && n.Length > 60 ? n[..60] : n;
        if (name == "") throw new Failure(Tr("Wpisz nazwę wersji."));
        var now = new SavedLook(name, Grade, GradeEnd, Worn);
        for (var i = 0; i < Looks.Count; i++) if (Looks[i].Name.Equals(name, StringComparison.CurrentCultureIgnoreCase)) return this with { Looks = Looks.With(i, now) };
        return Looks.Count < SavedLook.Most ? this with { Looks = Looks.Add(now) } : throw new Failure(Tr($"Ujęcie może mieć najwyżej {SavedLook.Most} wersji koloru. Usuń którąś."));
    }
    /// Colour that is saved nowhere would be lost, so it is kept first.
    public Clip Wear(int i)
    {
        var (c, look) = (this, Looks[i]);
        if (Version < 0 && (Grade != new Grade() || GradeEnd != null || Worn != null) && Looks.Count < SavedLook.Most)
        {
            var n = 1;
            string Name() => "Poprzednia" + (n == 1 ? "" : $" {n}");
            while (Looks.Any(l => l.Name == Name())) n++;
            c = c with { Looks = Looks.Add(new(Name(), Grade, GradeEnd, Worn)) };
        }
        return c with { Grade = look.From, GradeEnd = look.To, Worn = look.Worn };
    }
}

/// Finds grey log recordings, as Flat in Nagranie.swift.
public static class Flat
{
    /// Tightly packed pictures of one film. Fog looks alike, so this can be wrong.
    public static bool Log(IEnumerable<byte[]> all)
    {
        double black = 1, white = 0, colour = 0;
        foreach (var px in all)
        {
            var y = new double[px.Length / 4];
            var c = 0.0;
            for (var i = 0; i < y.Length; i++)
            {
                double b = px[i * 4] / 255.0, g = px[i * 4 + 1] / 255.0, r = px[i * 4 + 2] / 255.0;
                y[i] = new Rgb(r, g, b).Luma;
                c += Math.Max(r, Math.Max(g, b)) - Math.Min(r, Math.Min(g, b));
            }
            if (y.Length == 0) continue;
            Array.Sort(y);
            (black, white, colour) = (Math.Min(black, y[y.Length / 100]), Math.Max(white, y[y.Length * 99 / 100]), Math.Max(colour, c / y.Length));
        }
        return black > 0.055 && white < 0.86 && white - black > 0.08 && colour < 0.2;
    }
}
