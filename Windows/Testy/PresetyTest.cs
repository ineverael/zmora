using Zmora.Rdzen;

namespace Zmora.Testy;

/// Presets: the numbers are those given with the rules, counted apart from this code.
static class PresetyTest
{
    static bool Same(double a, double b, double by = 0.0001) => Math.Abs(a - b) < by;
    static Media Film(string name, double length, double fps = 30, int w = 1920, int h = 1080) => new($@"C:\brak ą\{name}.mp4", w, h, length, fps, 0, Transfer.Sdr, true, "h264", 0);
    static Media Photo(string name, int w = 4000, int h = 3000) => new($@"C:\brak ą\{name}.zdjecie-0a1b2c3d.mov", w, h, 600, 30, 0, Transfer.Sdr, false, "h264", 0);
    static readonly Media song = new(@"C:\brak ą\utwór.mp3", 0, 0, 90, 0, 0, Transfer.Sdr, true, "mp3", 0);
    static Beats.Found Pulse(double step, double from = 0.5, double to = 89) => new()
    {
        Hits = [.. Enumerable.Range(0, (int)((to - from) / step) + 1).Select(i => from + i * step)], Bars = [.. Enumerable.Range(0, (int)((to - from) / step / 4) + 1).Select(i => from + i * step * 4)], Entries = [(20.5, 0.9), (50.5, 0.4)]
    };
    static Formula Of(string id) => Formula.Built.First(p => p.Id == id);
    static Montage With(params Media[] films) => new Montage([]) { Library = films, Music = [song], Shape = Shape.Wide, Fps = 30 };
    static string Cuts(Cook.Dish d) => string.Join(" ", d.Montage.Clips.Select((_, i) => d.Montage.Start(i).ToString("0.00")));
    static string Told(Montage m) => string.Join(" ", m.Clips.Select(c => $"{c.Media.Name} {c.Start:0.0000}-{c.End:0.0000}"));

    public static void Run()
    {
        // Chance.
        foreach (var (a, b, c, v) in new[] { (0, 0, 0, 0.8833108082136426), (0, 1, 0, 0.3341265629558041), (1, 0, 0, 0.0663248384886971), (1, 131, 5, 0.7561075955484483), (2, 264, 37, 0.8543330418809226) })
            Check.That(Same(Cook.Chance(a, b, c), v, 1e-14), $"los {a},{b},{c}: {Cook.Chance(a, b, c):R}");

        Lengths();
        Pieces();
        Films();
        Edges();
        Pairs();
        Entry();
        Rated();
        Taught();
        Console.WriteLine($"OK   presety: {Formula.Built.Count}, wyglądów {Vibe.All.Count}");
    }

    static void Lengths()
    {
        double[] beats = [.. Enumerable.Range(0, 61).Select(i => i * 0.5)];
        double[] Take(string id, IReadOnlyList<double> grid, double? fall = null, double length = 30, int tempo = 1) => [.. Cook.Lay(Of(id), tempo, length, grid, fall, out _).Select(s => Math.Round(s.To - s.From, 4))];
        // How many shots, and how they begin. The last one may be longer or shorter.
        foreach (var (id, count, start) in new (string, int, double[])[]
        {
            ("fpv", 37, [1, 0.5, 0.5, 1, 0.5, 0.5, 2, 0.5, 0.5, 1, 1]), ("zjazd", 6, [4, 6, 4, 8, 4, 4]), ("sport", 31, [2, 0.5, 0.5, 1, 0.5, 0.5, 2, 1, 2]), ("rolka", 48, [0.5, 0.5, 1, 0.5, 0.5, 1, 0.5, 0.5, 0.5]),
            ("kino", 7, [4, 3.5, 5, 4, 4, 3.5, 6]), ("podroz", 20, [2, 1, 1, 2, 1.5, 1.5, 2]), ("zwiastun", 30, [1, 1, 0.5, 0.5, 1, 2, 1]), ("rodzinny", 9, [3.5, 3, 4, 3.5, 3, 4, 3.5, 3, 2.5]),
            ("spokojny", 6, [5, 4.5, 6, 5, 4.5, 5]), ("retro", 20, [2, 1, 2, 1]), ("noc", 20, [2, 1, 1, 2, 2]), ("zima", 8, [4, 3, 4, 4, 3, 4, 4, 4]), ("pokaz", 9, [4, 4, 2, 4, 4, 4, 2, 4, 2]),
            ("szybki", 45, [1, 0.5, 0.5, 1]), ("wspomnienia", 6, [5, 4.5, 5, 4.5, 5, 6]), ("album", 15, [2, 2, 2, 2]), ("stopklatka", 23, [2, 1, 1, 1, 1, 2, 1, 2])
        })
        {
            var all = Take(id, beats);
            Check.That(all.Length == count && Same(all.Sum(), 30) && all.Take(start.Length).SequenceEqual(start), $"długości {id}: {all.Length}: {string.Join(" ", all)}");
        }
        var drop = Take("drop", beats, 12);
        Check.That(drop.Length == 36 && drop.Take(6).All(v => v == 2) && drop.Skip(6).Take(11).SequenceEqual([1, 0.5, 0.5, 0.5, 0.5, 1, 0.5, 0.5, 0.5, 0.5, 1]), "drop " + string.Join(" ", drop));
        Check.That(Take("zjazd", []).SequenceEqual([4, 6, 4.5, 7, 4, 4.5]) && Take("pokaz", []).SequenceEqual([4, 4, 3, 4, 4, 4, 3, 4]), "bez muzyki");
        Check.That(Take("drop", [], 10.5).Take(5).SequenceEqual([2.5, 2.5, 2.5, 2.5, 0.5]), "drop bez muzyki " + string.Join(" ", Take("drop", [], 10.5)));
        Check.That(Take("fpv", beats, null, 15, 0).SequenceEqual([2, 1, 1, 2, 1, 1, 4, 1, 1, 1]), "spokojniej " + string.Join(" ", Take("fpv", beats, null, 15, 0)));

        double Unit(string id, int n, double slow) => Math.Round(Of(id).Shots[n].Unit(slow), 4);
        Check.That(Unit("fpv", 0, 1) == 0.7143 && Unit("drop", 1, 1) == 0.8333 && Unit("sport", 0, 0.5) == 1.1 && Unit("sport", 0, 1) == 0.75 && Unit("kino", 0, 0.5) == 1.4286 && Unit("kino", 0, 1) == 1, "jednostka");

        // The grid: holes filled, edges reached, a quick pulse halved.
        var grid = Cook.Grid([2, 2.5, 3, 4, 4.5, 5], [2.5], 0, 6);
        Check.That(grid.Count == 13 && grid.Select((v, i) => Same(v, i * 0.5)).All(x => x), "siatka " + string.Join(" ", grid));
        var quick = Cook.Grid(Enumerable.Range(0, 40).Select(i => i * 0.2), [0.2], 0, 8);
        Check.That(quick.Zip(quick.Skip(1)).All(p => Same(p.Second - p.First, 0.4)) && quick.Any(v => Same(v, 0.2)), "szybka siatka");
        Check.That(Cook.Grid([1, 2, 3], [], 0, 9).Count == 0 && Cook.Grid([1, 1.05, 1.1, 1.15, 1.2], [], 0, 9).Count == 0, "brak siatki");
    }

    static void Pieces()
    {
        List<int> Free(int n) => [.. Enumerable.Range(0, n)];
        Check.That(Cook.Spread(Free(20), 10, false, 1, _ => false).SequenceEqual([1, 4, 7, 10, 12, 15, 18]) && Cook.Spread(Free(20), 3, false, 2, _ => false).SequenceEqual([3, 10, 16])
            && Cook.Spread(Free(12), 9, true, 0, _ => false).SequenceEqual([1, 3, 5, 7, 9, 11]), "miejsca zdjęć");
        // A photo in a wide frame: the movement keeps the frame filled and goes the right way.
        var p = Photo("a");
        var box = new Box(0, 0, 1920, 1080);
        Check.That(Enumerable.Range(0, 4).Select(i => Drifting.Next(i, p, box)).SequenceEqual([Drift.Closer, Drift.Up, Drift.Away, Drift.Down]) && Drifting.Next(1, p, new(0, 0, 1080, 1920)) == Drift.Right, "ruch zdjęć");
        foreach (var d in Enum.GetValues<Drift>())
        {
            var (a, b) = d.Frames(0.18, p, (0.5, 0.45), box);
            Check.That(a.Valid && b.Valid && a != b, $"kadr {d} {a} {b}");
        }
        var (x, y) = Drift.Right.Frames(0.18, Photo("b", 4000, 1500), (0.5, 0.5), box);
        Check.That(x.X < y.X && Same(x.Zoom, 1.18) && Same(Drifting.Power(4), 0.18), $"w prawo {x} {y}");
        // Chosen by hand: what was set is read back, also for a photo shown whole, and a new shape of the film keeps the movement.
        foreach (var fit in new[] { Fit.Fill, Fit.Whole })
        foreach (var d in Enum.GetValues<Drift>().Select(d => (Drift?)d).Append(null))
        {
            Slot s = new(Shape.Wide, null);
            var c = new Clip(p, new()) { Start = 300, End = 304 }.Moved(d, 0.3, (0.5, 0.45), s, fit);
            Check.That(c.Movement(s) is var (got, much) && got == d && (d == null || Same(much, 0.3)), $"ruch {d} {fit} → {c.Movement(s)}");
            var tall = (With(p) with { Clips = [c] }).Reshaped(Shape.Tall, _ => (0.5, 0.45));
            Check.That(tall.Shape == Shape.Tall && tall.Clips[0].Movement(new(Shape.Tall, null)).Drift == d && tall.Reshaped(Shape.Wide, _ => (0, 0)).Clips[0] == tall.Clips[0], $"ruch {d} w pionie");
        }
        var row = (With(p) with { Clips = [.. Enumerable.Range(0, 4).Select(_ => new Clip(p, new()) { Start = 300, End = 304 }), new Clip(Film("f", 5), new())] }).DriftAll(_ => (0.5, 0.45));
        Check.That(row.Clips.Take(4).Select(c => c.Movement(new(Shape.Wide, null)).Drift).SequenceEqual([Drift.Closer, Drift.Up, Drift.Away, Drift.Down]) && row.Clips[4].Ends.IsEmpty, "różny ruch na zdjęciach");

        string[] files = [@"C:\ą\IMG_1.HEIC", @"C:\ą\img_1.MOV", @"C:\ą\IMG_2.jpg", @"C:\ą\IMG_3.JPG", @"C:\ą\film.mov"];
        var pairs = Still.Living(files, f => !f.Contains("IMG_3"));
        Check.That(pairs.Count == 2 && Still.Settle(files, pairs, false).SequenceEqual([files[0], files[2], files[3], files[4]]) && Still.Settle(files, pairs, true) is [var one, var two, _, _] && one.EndsWith("IMG_1.mov") && two.EndsWith("IMG_2.mov"), "Live Photos");
        Check.That(Order.Length("90") == 90 && Order.Length(" 1:30 ") == 90 && Order.Length("45 s") == 45 && Order.Length("2") == 5 && Order.Length("99:00") == 600 && new[] { "", "abc", "1:", "1:2:3", "-5", "1,5", "99999999999" }.All(t => Order.Length(t) == null), "długość z ręki");
        Check.That(Vibe.All.Count == 11 && Formula.Built.All(f => f.Look == null || Vibe.Find(f.Look) != null) && Vibe.All.All(v => v.Worn?.Valid != false && v.Tricks.All(t => t.Valid)), "wyglądy");
    }

    /// Every preset with every length and tempo, with music and without.
    static void Films()
    {
        Media[] films = [Film("a", 40), Film("b", 90, 60), Film("c", 25, 24, 1080, 1920), Film("d", 200, 120)], photos = [Photo("p1"), Photo("p2", 3000, 4000), Photo("p3")];
        var made = 0;
        foreach (var library in new[] { films, [.. films, .. photos], photos })
        foreach (var preset in Formula.Built)
        foreach (var seconds in new double[] { 5, 15, 30, 60, 100, 600, 0 })
        foreach (var tempo in new[] { 0, 1, 2 })
        foreach (var found in new[] { null, Pulse(0.5), Pulse(60.0 / 128) })
        {
            var order = new Order { Preset = preset.Id, Seconds = seconds, Tempo = tempo, Song = found == null ? null : song.Path, Words = "Pierwsza\nDruga" };
            var home = With(library);
            Cook.Dish Go(Order o) => new Cook(home, preset, o) { Found = found }.Make();
            var d = Go(order);
            var m = d.Montage;
            var at = $"{preset.Id} {seconds} {tempo} {(found == null ? "cisza" : found.Hits.Count)} {library.Length}";
            made++;
            Check.That(Told(m) == Told(Go(order).Montage), "powtarzalność " + at);
            Check.That(m.Clips.All(c => c.Length > 0.1 && c.TricksValid && c.Join?.Valid != false && c.Start >= -0.0001 && c.Frames.Values.Concat(c.Ends.Values).All(f => f.Valid)) && m.Clips.Zip(m.Clips.Skip(1)).All(p => (p.Second.Join?.Length ?? 0) <= 0.45 * Math.Min(p.First.Length, p.Second.Length) + 0.001), "ujęcia " + at);
            var pauses = d.Holds.Select(h => h.Clip).ToHashSet();
            var real = m.Clips.Where(c => !c.Media.Still && !pauses.Contains(c.Id)).ToList();
            Check.That(real.All(c => c.End <= c.Media.Duration + 0.0001), "poza nagraniem " + at);
            foreach (var g in real.GroupBy(c => c.Media.Path)) Check.That(g.OrderBy(c => c.Start).ToList() is var s && s.Zip(s.Skip(1)).All(p => p.First.End - p.Second.Start <= 0.0201), "powtórka " + at);
            Check.That(preset.Pairs || !Twice(d), "to samo zdjęcie w sąsiednich ujęciach " + at);
            // Thirty slowed frames in a second would repeat.
            Check.That(real.All(c => c.Slowest * c.Media.Fps >= Math.Min(30, c.Media.Fps) - 0.01), "za wolno " + at);
            if (found != null)
            {
                Check.That(m.Length <= song.Duration - d.From + 0.01 && m.Layers.Count(l => l.Sound) == 1, "dłuższy niż muzyka " + at);
                if (!d.Short && preset.Shots.All(s => s.Beats > 0) && library == films && real.Count == Cook.Lay(preset, tempo, m.Length, [.. d.Beats.Select(b => b.T)], d.Drop, out _).Count)
                    foreach (var (_, i) in m.Clips.Select((c, i) => (c, i)).Skip(1)) Check.That(d.Beats.Any(b => Same(b.T, m.Start(i), 0.02)), $"cięcie poza rytmem {m.Start(i)} {at}");
            }
            if (d.Drop is { } fall && fall < m.Length - 0.1) Check.That(m.Clips.Select((_, i) => m.Start(i)).Any(t => Same(t, fall, 0.02)), $"wejście {fall} {at}: {Cuts(d)}");
            if (preset.Bars) Check.That(m.Bars.Count == 1 && m.VeilOf(m.Bars[0]) is { } v && Same(v.From, 0) && Same(v.To, m.Length, 0.01), "pasy " + at);
            if (preset.Words != Caption.None) Check.That(m.Titles.Count == (preset.Words == Caption.Trailer ? 2 : 1) && m.Titles.All(t => t.Valid && m.Shown(t) != null), "napisy " + at);
            // Other shots: the same cuts, other places. Shots that had to be divided may fall otherwise.
            if (!d.Short && Go(order with { Seed = 1 }) is { Short: false } other && library == films && Cook.Lay(preset, tempo, m.Length, [.. d.Beats.Select(b => b.T)], d.Drop, out _).Count is var whole && whole == m.Clips.Count && whole == other.Montage.Clips.Count)
                Check.That(m.Clips.Zip(other.Montage.Clips).All(p => Same(p.First.Length, p.Second.Length, 0.001)) && Told(other.Montage) != Told(m), $"inne ujęcia {at}\n{Cuts(d)}\n{Cuts(other)}\n{Told(m) == Told(other.Montage)}");
        }
        // What the program writes, it can read.
        var all = new Cook(With(films), Of("drop"), new() { Preset = "drop", Song = song.Path }) { Found = Pulse(0.5) }.Make();
        Check.That(all.Drop is { } q && Same(all.From + q, 20.5), $"wejście w {all.From} + {all.Drop}");
        Check.That(new Cook(With([.. films, .. photos]), Of("album"), new() { Seconds = 15 }).Make().Montage.Layers.Any(l => l.Pane is { White: true, Gap: 18 }), "album");
        Console.WriteLine($"OK   {made} filmów z presetów");
    }

    /// The same photo twice on one screen or in shots next to each other.
    static bool Twice(Cook.Dish d)
    {
        var pauses = d.Holds.Select(h => h.Clip).ToHashSet();
        var shown = d.Montage.Clips.Select(c => d.Montage.Layers.Where(l => l.Anchor == c.Id && l.Pane != null).Select(l => l.Clip).DefaultIfEmpty(c).Where(x => x.Media.Still && !pauses.Contains(x.Id)).Select(x => x.Media.Path).ToList()).ToList();
        return shown.Any(s => s.Distinct().Count() < s.Count) || shown.Zip(shown.Skip(1)).Any(p => p.First.Intersect(p.Second).Any());
    }

    /// A montage saved as a preset: the same after reading, without a trace of the files, and a new film follows it.
    static void Taught()
    {
        var home = With(Film("a", 200), Film("tajny lot", 200));
        var rhythm = Pulse(0.5);
        var was = new Cook(home, Of("drop"), new() { Preset = "drop", Song = song.Path }) { Found = rhythm }.Make();
        var m = was.Montage.AddTitle("Szczyt", 3, 2, out _).AddBars(0, out _);
        var maps = new Grade { Contrast = 0.3, LutPath = "/C:/tajne/a.cube", Masks = [Mask.Fresh(true)] };
        m = m with
        {
            Clips = [.. m.Clips.Select((c, i) => i switch
            {
                1 => c with { Worn = null, Grade = maps, Tricks = [new(Trik.Punch, 0.5) { Hits = [c.Start + 0.2, c.End + 5] }, new(Trik.Flash, 0.5) { Hits = [c.End + 1] }] },
                _ when i == m.Clips.Count - 1 => c with { Speed = 2, SpeedEnd = 0.5, Knots = [new(c.Start + c.Span / 4, 1)], Volume = 0.4 },
                _ => c
            })]
        };
        var folder = Path.Combine(Path.GetTempPath(), "zmora-presety-" + Guid.NewGuid());
        try
        {
            var p = m.Preset("Moje loty", Keep.All, was.Beats);
            Check.That(p.Shots.Count == m.Clips.Count && p.Bars && p.Captions.Count == 1 && Same(p.Captions[0].At, 3, 0.01) && p.Shots.Count(s => s.Beats > 0) >= p.Shots.Count - 2, $"własny: {p.Shots.Count(s => s.Beats > 0)} z {p.Shots.Count} w rytmie");
            Check.That(p.Shots[1] is { Worn: { Style.Grade: { Contrast: 0.3, LutPath: null, Masks.Count: 0 } }, Tricks: [{ Kind: Trik.Punch, Hits: [var hit] }] } && Same(hit, 0.2) && p.Shots[^1].Knots is [var k] && Same(k.At, 0.25), "własny: wygląd, efekty, punkty");
            var shelf = new PresetShelf(folder);
            shelf.Save(p);
            File.WriteAllText(Path.Combine(folder, "u-zepsuty.json"), "{\"id\":\"u-zepsuty\",\"name\":\"x\",\"shots\":[{\"speed\":900}]}");
            var file = File.ReadAllText(Path.Combine(folder, p.Id + ".json"));
            Check.That(new PresetShelf(folder).Own is [var read] && read == p, "własny po odczycie");
            Check.That(!file.Contains("tajn") && !file.Contains("brak") && !file.Contains(".mp") && !file.Contains(":\\\\"), "ścieżki w presecie");

            var d = new Cook(home, p, new() { Preset = p.Id, Song = song.Path }) { Found = rhythm }.Make();
            Check.That(d.Montage.Clips[1].Worn == p.Shots[1].Worn && d.Montage.Titles is [{ Text: "Szczyt" }] && d.Montage.Bars.Count == 1 && d.Montage.Clips.Skip(1).Select((_, i) => d.Montage.Start(i + 1)).Count(t => d.Beats.Any(b => Same(b.T, t, 0.02))) >= d.Montage.Clips.Count - 3, "film z własnego presetu " + Cuts(d));
            Check.That(new Cook(home, p, new() { Preset = p.Id, Look = "bez" }).Make().Montage.Clips.All(c => c.Worn == null), "wybrany wygląd wygrywa z własnym");
            var bare = m.Preset("x", Keep.Joins, was.Beats);
            Check.That(bare.Shots.All(s => s is { Beats: 0, Secs: 3, Worn: null, Speed: 1, Tricks.Count: 0 }) && !bare.Bars && bare.Captions.Count == 0, "własny: tylko przejścia");
            shelf.Delete(p);
            Check.That(new PresetShelf(folder).Own.Count == 0, "usunięty preset");
        }
        finally { if (Directory.Exists(folder)) Directory.Delete(folder, true); }
        Console.WriteLine("OK   własny preset");
    }

    static bool Fails(Func<object> a) { try { a(); return false; } catch (Failure) { return true; } }

    /// Before and after: two and two in the order of the library, one line between them, the words over their halves.
    static void Pairs()
    {
        Media[] four = [Film("a", 40), Film("b", 90, 60), Photo("p1"), Film("c", 4)];
        foreach (var (shape, panes) in new[] { (Shape.Wide, Panes.Columns2), (Shape.Tall, Panes.Rows2) })
        {
            var home = With(four) with { Shape = shape };
            var d = new Cook(home, Of("przedpo"), new() { Seconds = 30, Song = song.Path }) { Found = Pulse(0.5) }.Make();
            var m = d.Montage;
            var seen = m.Layers.Where(l => !l.Sound).ToList();
            Check.That(m.Clips.Count == 2 && seen.Select(l => l.Clip.Media.Path).SequenceEqual(four.Select(f => f.Path)) && seen.All(l => l.Pane is { Gap: 6, White: true } p && p.Layout == panes), $"pary {shape} {Told(m)}");
            Check.That(Same(m.Clips[0].Length, 15) && Same(m.Clips[1].Length, 4) && d.Short, $"długości par {Told(m)}");
            Check.That(m.Titles.Select(t => t.Text).SequenceEqual(["Przed", "Po"]) && m.Titles.All(t => t.Valid && m.Shown(t) is { } s && Same(s.From, 0) && Same(s.To, m.Length, 0.01))
                && m.Titles.Select(t => t.Spot).SequenceEqual(shape == Shape.Wide ? [(0.25, 0.09), (0.75, 0.09)] : [(0.5, 0.07), (0.5, 0.07 + 0.5)]), "napisy par " + string.Join(" ", m.Titles.Select(t => t.Spot)));
        }
        Check.That(Fails(() => new Cook(With(four[0]), Of("przedpo"), new()).Make()), "jeden film to nie para");
        Check.That(Fails(() => new Cook(With(Film("x", 0.4), Film("y", 0.4)), Of("przedpo"), new()).Make()), "za krótkie na parę");
    }

    /// The entry of the music put where the user wants it. The song goes on beginning at the same moment.
    static void Entry()
    {
        var home = With(Film("a", 40), Film("b", 90, 60), Film("d", 200, 120));
        var order = new Order { Preset = "drop", Song = song.Path };
        Cook.Dish Go(Order o, Beats.Found? f) => new Cook(home, Of("drop"), o) { Found = f }.Make();
        var first = Go(order, Pulse(0.5));
        foreach (var place in new[] { 1, 5.2, 12, 29 })
        {
            var d = Go(order with { Begin = first.From, Drop = first.From + place }, Pulse(0.5));
            Check.That(Same(d.From, first.From) && d.Drop is { } at && Math.Abs(at - place) <= 0.26 && d.Montage.Clips.Select((_, i) => d.Montage.Start(i)).Any(t => Same(t, at, 0.02)), $"wejście na {place}: {d.From} {d.Drop} {Cuts(d)}");
            var quiet = Go(new() { Preset = "drop", Drop = place }, null);
            Check.That(quiet.Drop is { } q && Same(q, place) && quiet.Montage.Clips.Select((_, i) => quiet.Montage.Start(i)).Any(t => Same(t, q, 0.02)), $"wejście bez muzyki na {place}: {quiet.Drop} {Cuts(quiet)}");
        }
    }

    /// Recordings are looked through once, and what was found waits on the disk.
    static void Rated()
    {
        var dir = Directory.CreateTempSubdirectory("zmora-oceny-").FullName;
        var model = Osoby.Model;
        try
        {
            (Osoby.Model, Oko.Folder) = (Path.Combine(dir, "brak"), Path.Combine(dir, "Oceny"));
            var path = Path.Combine(dir, "ąę.mp4");
            // Blurred and dark at first, then sharp and bright.
            using (var p = System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo("ffmpeg", $"-hide_banner -v error -y -f lavfi -i testsrc2=s=640x360:r=30:d=24 -vf \"gblur=sigma=12:enable='lt(t,12)',eq=brightness=-0.35:enable='lt(t,12)'\" -c:v libx264 -preset ultrafast -pix_fmt yuv420p \"{path}\"") { UseShellExecute = false })!) p.WaitForExit();
            var film = Nagranie.Probe(path);
            var one = Oko.Rated(film);
            var file = Directory.GetFiles(Oko.Folder).Single();
            Check.That(one.Where(t => t.To <= 12).Average(t => t.Score) + 20 < one.Where(t => t.From >= 12).Average(t => t.Score), "ocena " + string.Join(" ", one.Select(t => t.Score)));
            var time = File.GetLastWriteTimeUtc(file);
            Check.That(Oko.Rated(film).SequenceEqual(one) && File.GetLastWriteTimeUtc(file) == time, "ocena z dysku");
            File.WriteAllText(file, File.ReadAllText(file)[..50]);
            Check.That(Oko.Rated(film).SequenceEqual(one) && Oko.Rated(film).SequenceEqual(one) && new FileInfo(file).Length > 50, "zepsuta ocena");
            var made = new Cook(With(film), Of("retro"), new() { Seconds = 6 }) { Takes = new Dictionary<string, IReadOnlyList<Take>> { [path] = one } }.Make().Montage;
            Check.That(made.Clips.All(c => c.Start >= 11.7), "wybiera lepszą połowę " + Told(made));
            // A changed film is looked through again.
            File.SetLastWriteTimeUtc(path, DateTime.UtcNow.AddMinutes(-5));
            Oko.Rated(film);
            Check.That(Directory.GetFiles(Oko.Folder).Length == 2, "zmieniony film");
        }
        finally { (Osoby.Model, Oko.Folder) = (model, null); Directory.Delete(dir, true); }
    }

    static void Edges()
    {
        static string? Fails(Func<object> a) { try { a(); return null; } catch (Failure f) { return f.Message; } }
        Check.That(Fails(() => new Cook(With(), Of("rolka"), new()).Make()) != null, "pusta biblioteka");
        var little = new Cook(With(Film("mały", 2)), Of("rolka"), new()).Make();
        Check.That(little.Short && little.Montage.Length <= 2.001, $"jeden film 2 s: {little.Montage.Length}");
        Check.That(!new Cook(With(Film("długi", 600)), Of("podroz"), new()).Make().Short, "jeden film 10 min");
        Check.That(!new Cook(With([.. Enumerable.Range(0, 200).Select(i => Photo("z" + i))]), Of("pokaz"), new()).Make().Short, "200 zdjęć");
        // Few photos: no repeats side by side, except when there is only one. A stop without films is a photo like any other.
        foreach (var n in new[] { 1, 2, 3, 5 })
        foreach (var id in new[] { "album", "stopklatka", "pokaz", "rolka" })
        foreach (var seed in Enumerable.Range(0, 6))
        {
            var few = new Cook(With([.. Enumerable.Range(0, n).Select(i => Photo("z" + i))]), Of(id), new() { Seconds = 15, Seed = seed }).Make();
            Check.That((n == 1 || !Twice(few)) && few.Montage.Clips.Count >= Math.Min(3, n), $"{id} z {n} zdjęć, ziarno {seed}: {Told(few.Montage)}");
            var mixed = new Cook(With([Film("krótki", 6), .. Enumerable.Range(0, n).Select(i => Photo("z" + i))]), Of(id), new() { Seconds = 30, Seed = seed }).Make();
            Check.That(n == 1 || !Twice(mixed), $"{id} z filmu i {n} zdjęć, ziarno {seed}: {Told(mixed.Montage)}");
        }
        // Only the marked part is used.
        var f = Film("x", 100);
        var part = new Cook(With(f), Of("rolka"), new() { Seconds = 15 }) { Parts = new Dictionary<string, (double, double)> { [f.Path] = (20, 45) } }.Make().Montage;
        Check.That(part.Clips.All(c => c.Start >= 20 && c.End <= 45.0001), "zaznaczony fragment " + Told(part));
        var brief = song with { Duration = 0.7 };
        Check.That(Fails(() => new Cook(With(f) with { Music = [brief] }, Of("rolka"), new() { Song = brief.Path }).Make()) == "Ta muzyka jest za krótka na film.", "krótka muzyka");
        Check.That(new Cook(With(f), Of("rolka"), new() { Song = song.Path }) { Found = new("brak") }.Make().Beats.Count == 0, "muzyka bez rytmu");
        // Beats tapped by the user win over the measured ones.
        var tapped = With(f) with { Taps = [.. Enumerable.Range(0, 20).Select(i => new Tap(1 + i * 0.8, i % 4 == 0, song.Path))] };
        Check.That(new Cook(tapped, Of("rolka"), new() { Song = song.Path }) { Found = Pulse(0.5) }.Make() is { From: 1 } own && Same(own.Beats[1].T, 0.8), "wystukany rytm");
        // The better place is chosen, and the film before is replaced whole.
        Take[] takes = [.. Enumerable.Range(0, 10).Select(i => new Take(i * 10, i * 10 + 10, 0.5, 0, 0, 0.1, 0.5, 0, 0, i == 6 ? 100 : 20) { People = 1, Middle = (0.9, 0.5) })];
        var seen = new Cook(With(f) with { Shape = Shape.Tall }, Of("podroz"), new() { Seconds = 2 }) { Takes = new Dictionary<string, IReadOnlyList<Take>> { [f.Path] = takes } }.Make().Montage;
        Check.That(seen.Clips[0].Start is >= 60 and < 70 && seen.Clips[0].Frame(new Slot(Shape.Tall, null)).X > 0.95, "najlepsze miejsce " + Told(seen));
        var old = With(f).Insert(f, 0, 5, 0);
        var now = new Cook(old, Of("kino"), new()).Make().Montage;
        Check.That(now.Clips.All(c => c.Id != old.Clips[0].Id) && now.Library.SequenceEqual(old.Library) && old.Clips.Count == 1, "poprzedni montaż");
    }
}
