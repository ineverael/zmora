using System.Text.Json.Nodes;
using Zmora.Rdzen;

namespace Zmora.Testy;

/// Cutting and the project file, without a card or real films where possible.
static class ProjektTest
{
    static Failure? Refused(Action a) { try { a(); return null; } catch (Failure e) { return e; } }
    static string Plan(Montage m) => string.Join(" ", m.Clips.Select(c => FormattableString.Invariant($"{c.Media.Name}:{c.Start:0.##}-{c.End:0.##}")));

    public static void Cutting()
    {
        Media Film(string n, double d) => new($@"C:\f\{n}", 1920, 1080, d, 30, 0, Transfer.Sdr, true, "h264", 0);
        var m = new Montage([new(Film("a", 10), new()), new(Film("b", 4), new())]);
        var s = m.Do(Cut.Split, 3);
        Check.That(Plan(s) == "a:0-3 a:3-10 b:0-4" && s.Continues(1) && !s.Continues(2) && s.Length == 14, "podział: " + Plan(s));
        Check.That(s.Clips.Select(c => c.Id).Distinct().Count() == 3 && s.Clips[0].Id == m.Clips[0].Id, "podział: numery ujęć");
        Check.That(Plan(s.Do(Cut.Split, 5)) == "a:0-3 a:3-5 a:5-10 b:0-4", "drugi podział");
        Check.That(Plan(s.Do(Cut.First, 5)) == "a:0-3 a:5-10 b:0-4" && Plan(s.Do(Cut.Last, 5)) == "a:0-3 a:3-5 b:0-4", "przycięcie do igły");
        Check.That(Plan(s.Trim(1, true, -5)) == "a:0-3 a:0-10 b:0-4" && Plan(s.Trim(1, false, 99)) == "a:0-3 a:3-10 b:0-4" && Plan(s.Trim(1, false, 0)) == "a:0-3 a:3-3.1 b:0-4", "granice przycinania");
        Check.That(Plan(s.Move(0, 2)) == "a:3-10 b:0-4 a:0-3" && Plan(s.Move(2, 0)) == "b:0-4 a:0-3 a:3-10" && s.Move(1, 1) == s && Plan(s.Swap(0, 2)) == "b:0-4 a:3-10 a:0-3", "przesuwanie");
        Check.That(Plan(s.Remove(1)) == "a:0-3 b:0-4" && s.Remove(0).Remove(0).Remove(0).Clips.Count == 0, "usuwanie");
        Check.That(new[] { 0, 0.02, 3, 13.99 }.All(t => Refused(() => s.Do(Cut.Split, t)) != null) && Refused(() => Montage.Empty.Do(Cut.Split, 0)) != null, "podział na brzegu");
        var tall = new Montage([new(Film("t", 5) with { Width = 1080, Height = 1920, Fps = 60 }, new()), m.Clips[0]]);
        Check.That(tall.Move(0, 1) is { Shape: Shape.Tall, Fps: 60 }, "przesuwanie zmieniło kształt filmu");
        Check.That(s.Landing(2, 1) == 0 && s.Landing(2, 2) == 1 && s.Landing(-1, 99) == 3 && s.Heart(6.5) == 1 && s.Heart(3.5) == null && s.Heart(6.5, 1) == null, "gdzie spada ujęcie");
        Console.WriteLine("OK • podział, przycinanie, przesuwanie, usuwanie");

        // What hangs on clips. The song starts in the first clip and must not move; the sound taken from a clip follows it.
        var song = Film("piosenka", 30) with { Width = 0, Height = 0 };
        string Sounds(Montage x) => string.Join(" ", x.Layers.Select(l => FormattableString.Invariant($"{l.Clip.Media.Name}@{x.Origin(l):0.##}:{l.Clip.Start:0.##}-{l.Clip.End:0.##}")));
        string Words(Montage x) => string.Join(" ", x.Titles.Select(t => x.Shown(t) is { } w ? FormattableString.Invariant($"{t.Text}:{w.From:0.##}-{w.To:0.##}") : t.Text + ":-"));
        var h = m.DetachSound(0, out var own).AddMusic(song, 2, out var music).AddTitle("raz", 1, 3, out var one).AddTitle("dwa", 11, 5, out var two).ToggleMark(6);
        Check.That(h.Clips[0].Muted && Sounds(h) == "a@0:0-10 piosenka@2:0-30" && Words(h) == "raz:1-4 dwa:11-14" && h.Marks[0].Name == "Znacznik 1" && h.ToggleMark(6.01).Marks.Count == 0, $"dodawanie: {Sounds(h)} {Words(h)}");
        var x = h.Do(Cut.Split, 2);
        Check.That(Sounds(x) == "a@0:0-2 a@2:2-10 piosenka@2:0-30" && Words(x) == "raz:1-4 dwa:11-14" && x.Moment(x.Marks[0].Pin) == 6 && x.Marks[0].Pin.Clip == x.Clips[1].Id, $"podział z dźwiękiem: {Sounds(x)} {Words(x)}");
        x = h.Do(Cut.First, 2);
        Check.That(Sounds(x) == "a@0:2-10 piosenka@2:0-30" && Words(x) == "raz:0-2 dwa:9-12" && x.Moment(x.Marks[0].Pin) == 4, $"ucięty początek: {Sounds(x)} {Words(x)}");
        x = h.Do(Cut.Last, 5);
        Check.That(Sounds(x) == "a@0:0-5 piosenka@2:0-30" && Words(x) == "raz:1-4 dwa:6-9" && x.Moment(x.Marks[0].Pin) == null, $"ucięty koniec: {Sounds(x)} {Words(x)}");
        Check.That(Sounds(h.Remove(0)) == "piosenka@2:0-30" && Words(h.Remove(0)) == "dwa:1-4" && Sounds(h.Move(0, 1)) == "a@4:0-10 piosenka@2:0-30" && Words(h.Move(0, 1)) == "raz:5-8 dwa:1-4", $"usunięte ujęcie: {Sounds(h.Remove(0))} {Words(h.Move(0, 1))}");
        Check.That(Sounds(h.TrimLayer(music, true, 3)) == "a@0:0-10 piosenka@5:3-30" && Sounds(h.TrimLayer(music, true, -9)) == "a@0:0-10 piosenka@2:0-30" && Sounds(h.TrimLayer(music, false, -20)) == "a@0:0-10 piosenka@2:0-10", "przycinanie muzyki");
        Check.That(Sounds(h.MoveLayer(music, 7)) == "a@0:0-10 piosenka@7:0-30" && Sounds(h.MoveLayer(own, 12)) == "a@12:0-10 piosenka@2:0-30" && Sounds(h.Slip(music, 5)) == "a@0:0-10 piosenka@2:5-30", "przesuwanie dźwięku");
        Check.That(Sounds(h.CutLayer(music, 4, Cut.Split)) == "a@0:0-10 piosenka@2:0-2 piosenka@4:2-30" && Sounds(h.CutLayer(music, 4, Cut.First)) == "a@0:0-10 piosenka@4:2-30" && Refused(() => h.CutLayer(music, 2, Cut.Split)) != null, "cięcie muzyki");
        Check.That(Words(h.MoveTitle(one, 9)) == "raz:9-12 dwa:11-14" && Words(h.TrimTitle(one, true, 2)) == "raz:2-4 dwa:11-14" && Words(h.TrimTitle(one, false, 2)) == "raz:1-2 dwa:11-14", $"przesuwanie napisu: {Words(h.MoveTitle(one, 9))}");
        var rows = h.Rows(true);
        Check.That(rows[own] == 0 && rows[music] == 1 && h.Remove(0).Rows(true)[music] == 0, "ścieżki dźwięku");
        // A lock.
        var shut = h.ChangeRow(true, 1, l => l with { Locked = true });
        Check.That(Refused(() => shut.RemoveLayer(music)) != null && Refused(() => shut.MoveLayer(music, 1)) != null && !shut.Remove(1).Breaks(shut) && Refused(() => (h with { Locked = true }).Remove(0)) != null && h.Move(0, 1).Breaks(h with { Locked = true }), "zablokowana ścieżka");
        // Another film in the place of the first one, longer and shorter than it.
        x = h.Replace(0, Film("c", 60), 20, 60, out var enough);
        Check.That(enough && Plan(x) == "c:20-30 b:0-4" && !x.Clips[0].Muted && Sounds(x) == "piosenka@2:0-30" && Words(x) == Words(h) && x.Clips[0].Id == h.Clips[0].Id, $"podmiana: {Plan(x)} {Sounds(x)} {Words(x)}");
        x = h.Replace(0, Film("c", 60), 20, 25, out enough);
        Check.That(!enough && Plan(x) == "c:20-25 b:0-4" && Words(x) == "raz:0.5-3.5 dwa:6-9", $"podmiana na krótszy: {Plan(x)} {Words(x)}");
        Check.That(Refused(() => h.Forget(song)) != null && h.RemoveLayer(music).Forget(song).Music.Count == 0, "usuwanie z biblioteki");
        // Two seconds of a film in place of one, and titles from a file.
        var srt = Srt.Read("\ufeff1\r\n00:00:01,000 --> 00:00:02,500\r\n<i>Dzień</i>\r\ndobry\r\n\r\n2\r\n00:00:13.950 --> 00:00:15.000\r\nza późno\r\n\r\nzły --> wiersz\r\n");
        var (read, lost) = m.AddSubtitles(srt);
        Check.That(srt.Count == 2 && lost == 1 && read.Titles.Single() is { Text: "Dzień\ndobry", Length: 1.5 }, "napisy z pliku");
        // Several at once: order, layers over their clips, new numbers.
        var three = new Montage([new(Film("a", 10), new()) { End = 4 }, new(Film("b", 10), new()) { Start = 2, End = 4 }, new(Film("c", 10), new()) { End = 6 }]).AddOverlay(Film("b", 10), 0, 1, 7, out var over);
        var ids = three.Clips.Select(c => c.Id).ToArray();
        Check.That(three.Copy(new HashSet<Guid> { ids[2], ids[0] }) is { Layers.Count: 0 } some && some.Clips.Select(c => c.Id).SequenceEqual([ids[0], ids[2]]), "kopia bez przebitki");
        var more = three.Copy(new HashSet<Guid> { ids[0], ids[2], over });
        x = three.Paste(more, 6, out var added);
        Check.That(more.Count == 3 && Math.Abs(more.Layers[0].At - 5) < 1e-9 && added.Count == 3 && Plan(x) == "a:0-4 b:2-4 a:0-4 c:0-6 c:0-6" && Math.Abs(x.Origin(x.Layers[1]) - 11) < 1e-9 && x.Clips.Select(c => c.Id).Distinct().Count() == 5, "wklejenie: " + Plan(x) + " " + Sounds(x));
        var lone = x.Paste(three.Copy(new HashSet<Guid> { over }), 1, out _);
        Check.That(lone.Layers.Count == 3 && Math.Abs(lone.Origin(lone.Layers[2]) - 1) < 1e-9 && lone.Layers[2].Anchor == x.Clips[0].Id, "wklejona przebitka");
        Check.That(x.Remove(added) is { Layers.Count: 1 } gone && Plan(gone) == Plan(three) && Refused(() => Montage.Empty.Paste(three.Copy(new HashSet<Guid> { over }), 0, out _)) != null, "usunięcie wielu");
        Check.That(Sounds(h.Paste(h.Copy(new HashSet<Guid> { h.Clips[0].Id }), 14, out _)) == "a@0:0-10 piosenka@2:0-30 a@14:0-10", "kopia z odłączonym dźwiękiem");
        Console.WriteLine("OK • dźwięk, napisy i znaczniki idą za ujęciami, blokada ścieżek, SRT");
    }

    const string Grade0 = """{"exposure":0.5,"temperature":0,"tint":0,"contrast":0.25,"highlights":0,"shadows":0,"saturation":-1,"lift":{"x":0,"y":0,"level":0},"gamma":{"x":0,"y":0.1,"level":0},"gain":{"x":0,"y":0,"level":0},"master":[],"red":[],"green":[],"blue":[],"lutAmount":0.5,"lut":"/Users/ja/Luty/zimny.cube","bands":[],"masks":[],"vignette":0,"vignetteSize":0.5,"grain":0,"grainSize":0.3,"sharp":0,"profile":"appleLog"}""";
    const string A = "11111111-AAAA-4AAA-8AAA-111111111111", B = "22222222-BBBB-4BBB-8BBB-222222222222";

    /// Laid out as Swift writes it: whole numbers without a dot, large letters in identifiers, nothing in place of an empty optional.
    static string Mac(string film) => $$$$"""
        {"version":9,"fps":60,"four":true,"suit":false,"format":"9:16","name":"Góry","home":"/Users/ja/Filmy/Góry.lumora",
         "clips":[{"id":"{{{{A}}}}","path":"{{{{film}}}}","start":0.5,"end":1.5,"muted":false,"volume":1,"fadeIn":0,"fadeOut":0,"speed":1,"speedEnd":1,"grade":{{{{Grade0}}}},"frames":{},"nowosc":7},
                  {"id":"{{{{B}}}}","path":"{{{{film}}}}","start":1,"end":2,"volume":0.5,"speed":1,"speedEnd":1,"fadeOut":0.9,"join":{"kind":"dissolve","length":0.5},"grade":{{{{Grade0}}}}}],
         "sources":[{"id":"33333333-CCCC-4CCC-8CCC-333333333333","path":"{{{{film}}}}","start":0,"end":2}],
         "layers":[],"music":[],"marks":[],"bars":[],"past":[{"id":"0E0E0E0E-0000-4000-8000-000000000001","date":788000000.5,"title":"Kolor","lines":["raz"],"tinted":["0E0E0E0E-0000-4000-8000-000000000002"],"was":{"clips":[{"path":"{{{{film}}}}"}]}}],"taps":[],"main":{"locked":false,"hidden":false,"silent":false},
         "titles":[{"id":"44444444-DDDD-4DDD-8DDD-444444444444","text":"Szczyt","pin":{"clip":"{{{{A}}}}","src":0.6},"length":1}]}
        """;

    public static void Files(string dir, string film)
    {
        string At(string n) => Path.Combine(dir, n);
        // A montage of this program, saved and read back.
        Directory.CreateDirectory(At("projekty"));
        var file = At(@"projekty\własny.lumora");
        var cube = At("obrót.cube");
        File.WriteAllText(cube, "LUT_3D_SIZE 2\n" + string.Join("\n", Enumerable.Range(0, 8).Select(i => $"{i >> 2 & 1} {i & 1} {i >> 1 & 1}")));
        var media = Nagranie.Probe(film);
        var m = new Montage([new(media, new() { Exposure = 0.3, Lut = Lut.Load(cube), LutPath = Projekt.Stored(cube), LutAmount = 0.7, Profile = Profile.DLog })]).Do(Cut.Split, 1.2).Move(1, 0);
        Projekt.Save(m, file);
        var (back, unseen) = Projekt.Build(Projekt.Read(file), file);
        Check.That(Plan(back) == Plan(m) && unseen.Length == 0 && back.Clips.Select(c => c.Id).SequenceEqual(m.Clips.Select(c => c.Id)), $"zapis i odczyt: {Plan(back)}; {string.Join(", ", unseen)}");
        Check.That(back.Clips[0].Grade is { Exposure: 0.3, LutAmount: 0.7, Profile: Profile.DLog, Lut.Name: "obrót" }, "kolor po odczycie");
        var doc = Projekt.Read(file);
        // Without these the Mac refuses the file.
        Check.That((int)doc["version"]! == 13 && doc["sources"]!.AsArray().Count == 1 && ((string)doc["clips"]![0]!["path"]!).StartsWith("/") && ((string)doc["clips"]![0]!["grade"]!["lut"]!).StartsWith("/")
            && new[] { "exposure", "temperature", "tint", "contrast", "highlights", "shadows", "saturation", "lutAmount", "lift", "gamma", "gain", "master", "red", "green", "blue" }.All(k => doc["clips"]![0]!["grade"]![k] != null), "plik dla Maca");
        Check.That(Refused(() => Projekt.Save(m, film)) != null && Nagranie.Probe(film) == media, "projekt zapisany na filmie");
        Check.That(Directory.GetFiles(At("projekty")).Length == 1, "zapis zostawił plik roboczy");

        // A project from the Mac. The film lies next to it, under a name written with other signs.
        var name = "żaba.mp4".Normalize(System.Text.NormalizationForm.FormD);
        const string there = "/Users/ja/Filmy/";
        File.Copy(film, At(@"projekty\żaba.mp4"));
        file = At(@"projekty\Góry.lumora");
        File.WriteAllText(file, Mac(there + name));
        (back, unseen) = Projekt.Build(Projekt.Read(file), file);
        Check.That(back is { Shape: Shape.Tall, Fps: 60 } && Plan(back) == "żaba.mp4:0.5-1.5 żaba.mp4:1-2" && back.Clips[0].Grade is { Contrast: 0.25, Saturation: -1, Lut: null, Profile: Profile.AppleLog }, "projekt z Maca: " + Plan(back));
        Check.That(unseen.Length == 1 && back.Joint(1) is { Kind: Pass.Dissolve, Length: 0.5 } && back.Titles.Single().Text == "Szczyt" && back.Clips[1] is { Volume: 0.5, FadeOut: 0.9 } && back.Name == "Góry" && back.Four && unseen.Any(u => u.Contains("zimny.cube")), "czego nie widać: " + string.Join(", ", unseen));
        var barred = JsonNode.Parse(Mac(there + name).Replace("\"nowosc\":7", $"\"gradeEnd\":{Grade0}"))!.AsObject();
        var (held, _) = Projekt.Build(barred, file);
        Check.That(held.Clips[0].GradeEnd is { Exposure: 0.5 } && held.Do(Cut.Split, 0.5).Clips[0].GradeEnd != null && Refused(() => held.Remove(0)) == null, "ujęcie ze zmianą koloru");

        // Saved without changes it is the same file. Only the name and place of the project are new.
        string Same(JsonNode n) { var o = (JsonObject)n.DeepClone(); foreach (var k in new[] { "home", "name", "version" }) o.Remove(k); return o.ToJsonString(); }
        bool Equal(JsonNode a, JsonNode b) => a switch
        {
            JsonObject x => b is JsonObject y && x.Count == y.Count && x.All(p => p.Value is { } v && y[p.Key] is { } w && Equal(v, w)),
            JsonArray x => b is JsonArray y && x.Count == y.Count && x.Zip(y).All(p => Equal(p.First!, p.Second!)),
            _ => a.GetValueKind() == System.Text.Json.JsonValueKind.Number ? double.Parse(a.ToJsonString(), System.Globalization.CultureInfo.InvariantCulture) == double.Parse(b.ToJsonString(), System.Globalization.CultureInfo.InvariantCulture) : a.ToJsonString() == b.ToJsonString()
        };
        // Only what a field that was not there means by itself may be added.
        JsonNode Bare(JsonNode n)
        {
            if (n is JsonObject o)
            {
                foreach (var (k, v) in o.ToList())
                {
                    if (v != null) Bare(v);
                    if (v is JsonObject { Count: 0 } or JsonArray { Count: 0 } || k is "rushX" or "rushY" or "speed" or "speedEnd") o.Remove(k);
                    if (v is JsonValue && (v.ToJsonString() is "false" or "0" or "0.0" || k == "volume" && v.ToJsonString() is "1" or "1.0" && k == "volume")) o.Remove(k);
                }
                if (o["look"]?.ToJsonString() == "\"plain\"") foreach (var k in new[] { "look", "place", "size", "soft" }) o.Remove(k);
            }
            if (n is JsonArray a) foreach (var i in a) if (i != null) Bare(i);
            return n;
        }
        var before = Bare(JsonNode.Parse(Same(Projekt.Read(file)))!);
        Projekt.Save(back, file);
        var after = Bare(JsonNode.Parse(Same(Projekt.Read(file)))!);
        Check.That(Equal(before, after), "zapis zmienił projekt z Maca:\n" + before + "\n" + after);
        Check.That((int)Projekt.Read(file)["version"]! == 11, "wersja projektu z Maca");

        // Edited here, it keeps what belongs to the other parts.
        var cut = back.Do(Cut.Split, 1.5);
        Projekt.Save(cut with { Clips = [cut.Clips[0], cut.Clips[1], cut.Clips[2] with { Grade = new() }] }, file);
        var c = Projekt.Read(file)["clips"]!.AsArray();
        Check.That(c.Count == 3 && c[1]!["join"] != null && c[2]!["join"] == null && (double)c[1]!["fadeOut"]! == 0 && (double)c[2]!["fadeOut"]! == 0.5 && (string?)c[0]!["grade"]!["lut"] == "/Users/ja/Luty/zimny.cube" && c[2]!["grade"]!["lut"] == null,
            "podział ujęcia z Maca: " + c);

        // Everything new at once, there and back.
        var full = (Montage.Empty with { Name = "x", Suit = false, Shape = Shape.Square }).Import([media]).Insert(media, 0, 2, 0).AddTitle("Dwa\nwiersze", 0.5, 1, out _).ToggleMark(1).DetachSound(0, out var own).ChangeRow(true, 0, l => l with { Off = true });
        full = full.Change(full.Titles[0] with { Look = TitleLook.Big, Place = TitlePlace.Top, Gold = true, Soft = false, Size = 1.5 }).Import([media], true).AddMusic(media, 0.25, out var mine) with { Silent = true, Chosen = new(0.5, 1.5) };
        full = full.Change(mine, l => l with { Guide = true, Duck = 0.6, Clip = l.Clip with { Volume = 0.3, Wind = 0.4, FadeIn = 0.5, FadeOut = 0.25 } });
        file = At(@"projekty\pełny.lumora");
        Projekt.Save(full, file);
        (back, unseen) = Projekt.Build(Projekt.Read(file), file);
        Check.That(unseen.Length == 0 && back.Chosen == new Fragment(0.5, 1.5) && back is { Silent: true, Hidden: false, Four: false, Suit: false, Shape: Shape.Square, Name: "pełny" } && back.Library.SequenceEqual(full.Library) && back.Music.SequenceEqual(full.Music)
            && back.Titles.Select(t => t with { Rest = null }).SequenceEqual(full.Titles) && back.Marks.Select(k => k with { Rest = null }).SequenceEqual(full.Marks)
            && back.Layers.Zip(full.Layers).All(p => (p.First.Id, p.First.Anchor, p.First.At, p.First.Limit, p.First.Row, p.First.Off, p.First.Guide, p.First.Duck) == (p.Second.Id, p.Second.Anchor, p.Second.At, p.Second.Limit, p.Second.Row, p.Second.Off, p.Second.Guide, p.Second.Duck)
                && p.First.Clip is var y && p.Second.Clip is var z && (y.Id, y.Volume, y.FadeIn, y.FadeOut, y.Start, y.End, y.Muted, y.Wind) == (z.Id, z.Volume, z.FadeIn, z.FadeOut, z.Start, z.End, z.Muted, z.Wind))
            && (int)Projekt.Read(file)["version"]! == 16, "pełny projekt po odczycie: " + File.ReadAllText(file));

        // Every kind of colour, style and effect.
        var look = new Grade
        {
            Exposure = 0.2, Lift = new(0.1, -0.2, 0.05), Gamma = new(0, 0.1, 0), Gain = new(0.3, 0, -0.1), Master = [new(0, 0.1), new(0.5, 0.45), new(1, 1)], Blue = [new(0, 0), new(1, 0.8)],
            Bands = Bands.Set([], 5, b => b with { Hue = -0.3, Light = 0.2 }), InputLut = Lut.Load(cube), InputLutPath = Projekt.Stored(cube), Masks = [Mask.Fresh(true) with { Angle = 30, Invert = true, Grade = new() { Exposure = -1 } }, Mask.Fresh(false)]
        };
        var clip = new Clip(media, look)
        {
            GradeEnd = look with { Exposure = 1 }, Worn = new(new("u-1", "Mój", new() { Contrast = 0.2, Grain = 0.1 }) { Effects = new() { Glow = 0.4, Tape = 0.2 }, Grey = true }) { Strength = 0.6 },
            Tricks = [new(Trik.Snow, 0.7) { Side = -0.5, Behind = true }, new(Trik.Flash, 1) { Hits = [0.25, 1] }]
        };
        file = At(@"projekty\barwny.lumora");
        Projekt.Save(new Montage([clip]) with { Titles = [new Title("za", new(clip.Id, 0)) { Behind = true, Spot = (0.25, 0.09) }] }, file);
        (back, unseen) = Projekt.Build(Projekt.Read(file), file);
        Check.That(back.Clips[0] is var one && one.Grade == clip.Grade && one.GradeEnd == clip.GradeEnd && one.Worn == clip.Worn && one.Tricks == clip.Tricks && back.Titles.Single() is { Behind: true, Spot: (0.25, 0.09) } && unseen is [] && (int)Projekt.Read(file)["version"]! == 17, "kolor, styl i efekty po odczycie: " + File.ReadAllText(file));
        foreach (var bad in new[] { clip with { Tricks = [new(Trik.Snow, 0)] }, clip with { Tricks = [new(Trik.Flash, 1) { Hits = [1, 0.5] }] }, clip with { GradeEnd = new() }, clip with { Grade = look with { Gain = new(2, 0, 0) }, GradeEnd = null } })
        {
            Projekt.Save(new Montage([bad]), file);
            Check.That(Refused(() => Projekt.Build(Projekt.Read(file), file)) != null, "przyjęte złe wartości");
        }

        // Elsewhere the film has to be pointed at, and then the project knows its new place.
        file = At("sam.lumora");
        File.WriteAllText(file, Mac(there + name));
        Check.That(Projekt.Films(Projekt.Read(file)) is [var lost] && Projekt.Locate(lost, file) == null, "brakujący film");
        doc = Projekt.Read(file);
        Projekt.Relink(doc, there + name, film);
        (back, _) = Projekt.Build(doc, file);
        Projekt.Save(back, file);
        var text = File.ReadAllText(file);
        Check.That(Plan(Projekt.Build(Projekt.Read(file), file).Montage) == Plan(back) && !text.Contains("/Users/ja/Filmy") && Projekt.Films(Projekt.Read(file))[0] == Projekt.Stored(film), "wskazany film: " + text);

        Copies(dir, back);

        foreach (var bad in new[] { "", "[]", "{}", "{\"version\":19,\"clips\":[]}", "{\"version\":1,\"clips\":[{}]}", "{\"version\":1,\"clips\":[7]}", Mac(there + name).Replace("\"start\":0.5", "\"start\":-1"), Mac(there + name).Replace("\"end\":1.5", "\"end\":\"x\""), Mac(there + name).Replace("\"end\":1.5", "\"end\":50") })
        {
            File.WriteAllText(At(@"projekty\zły.lumora"), bad);
            Check.That(Refused(() => Projekt.Build(Projekt.Read(At(@"projekty\zły.lumora")), At(@"projekty\zły.lumora"))) != null, "przyjęty zły projekt: " + bad);
        }
        Console.WriteLine("OK • projekt: zapis i odczyt, projekt z Maca bez strat, brakujący film, złe pliki");
    }

    /// Working copies: how often, how many, and what they say about the project.
    static void Copies(string dir, Montage m)
    {
        var folder = Path.Combine(dir, "Kopie");
        var b = new Backups(folder) { Keep = 3 };
        var start = new DateTime(2027, 1, 15, 8, 0, 0);
        var n = m with { Fps = m.Fps == 30 ? 60 : 30, Name = "Inny" };
        Check.That(b.Store(m, null, now: start) && !b.Store(n, null, now: start.AddSeconds(10)) && b.Store(n, null, true, start.AddSeconds(20)), "kopie: odstęp");
        Check.That(!b.Store(n, null, true, start.AddSeconds(30)) && !b.Store(Montage.Empty, null, true, start.AddSeconds(300)), "kopia bez zmian");
        var foreign = Path.Combine(folder, "moj-film.lumora");
        Projekt.Save(m, foreign);
        for (var i = 1; i <= 5; i++) b.Store(n = n with { Silent = !n.Silent }, null, now: start.AddSeconds(i * 200));
        Check.That(b.List().Count == 3 && File.Exists(foreign), "kopie: limit");
        var newest = b.List()[0].Path;
        Check.That(b.Name(newest) == "Inny" && Projekt.Home(Projekt.Read(newest)) == null && Projekt.Build(Projekt.Read(newest), newest).Montage is var back && back.Silent == n.Silent && Plan(back) == Plan(n), "kopie: odczyt");
        // The last state knows its project, and whether anything has changed since it was saved.
        var home = Path.Combine(dir, "zapisany.lumora");
        var last = Path.Combine(dir, "Ostatni.lumora");
        Projekt.Save(m, home);
        m = m with { Name = "zapisany" };
        Projekt.SaveDraft(m, home, last);
        Check.That(Projekt.Home(Projekt.Read(last)) == home && Projekt.Alike(Projekt.Read(last), Projekt.Read(home)), "ostatni stan po zapisie");
        Projekt.SaveDraft(m with { Silent = !m.Silent }, home, last);
        Check.That(!Projekt.Alike(Projekt.Read(last), Projekt.Read(home)), "ostatni stan po zmianie");
        Console.WriteLine("OK • kopie robocze");
    }
}
