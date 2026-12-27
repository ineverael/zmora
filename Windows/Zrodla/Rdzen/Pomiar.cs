using System.Text.Json.Nodes;
using Windows.Graphics.Imaging;
using Windows.Storage.Streams;

namespace Zmora.Rdzen;

// Numbers describe pictures and sound here, on this computer. The rules are those of Pomiar and Przeglad.swift.

/// Numbers of one picture, in display code values 0...1.
public sealed record Reading(double R, double G, double B, double P5, double P50, double P95, double Black, double White, double Colour, (double Share, double Light, double Colour)[] Families, float[] Luma)
{
    public double Light => 0.2126 * R + 0.7152 * G + 0.0722 * B;

    /// box: the film inside the frame, because bars around it do not count. Nothing when too little is left.
    public static Reading? Of(byte[] bgra, int w, int h, Box box)
    {
        static double Round(double v) => Math.Round(v, 4);
        int x0 = (int)Math.Floor(Round(Math.Max(0, box.X * w) + 1)), y0 = (int)Math.Floor(Round(Math.Max(0, box.Y * h) + 1));
        int x1 = (int)Math.Ceiling(Round(Math.Min(w, box.Right * w) - 1)), y1 = (int)Math.Ceiling(Round(Math.Min(h, box.Bottom * h) - 1));
        if (x1 - x0 < 2 || y1 - y0 < 2) return null;
        var n = (x1 - x0) * (y1 - y0);
        double r = 0, g = 0, b = 0, colour = 0;
        var bins = new int[256];
        var luma = new float[n];
        var families = new (double, double, double)[8];
        for (int y = y0, i = 0; y < y1; y++)
            for (var x = x0; x < x1; x++, i++)
            {
                var o = (y * w + x) * 4;
                var c = new Rgb(bgra[o + 2] / 255.0, bgra[o + 1] / 255.0, bgra[o] / 255.0);
                (r, g, b) = (r + c.R, g + c.G, b + c.B);
                double l = c.Luma, vivid = Math.Max(c.R, Math.Max(c.G, c.B)) - Math.Min(c.R, Math.Min(c.G, c.B));
                colour += vivid;
                var f = Bands.Pick(c);
                if (f.Strength > 0.5) { ref var k = ref families[f.Part > 0.5 ? f.B : f.A]; k = (k.Item1 + 1, k.Item2 + l, k.Item3 + vivid); }
                bins[Math.Min(255, (int)(l * 255 + 0.5))]++;
                luma[i] = (float)l;
            }
        double Level(double q) { var s = 0; for (var i = 0; i < 256; i++) { s += bins[i]; if (s >= q * n) return i / 255.0; } return 1; }
        return new(r / n, g / n, b / n, Level(0.05), Level(0.5), Level(0.95), bins[..5].Sum() / (double)n, bins[251..].Sum() / (double)n, colour / n, [.. families.Select(f => (f.Item1 / n, f.Item2 / n, f.Item3 / n))], luma);
    }

    public static Reading Mean(IReadOnlyList<Reading> all)
    {
        double M(Func<Reading, double> f) => all.Average(f);
        return new(M(x => x.R), M(x => x.G), M(x => x.B), M(x => x.P5), M(x => x.P50), M(x => x.P95), M(x => x.Black), M(x => x.White), M(x => x.Colour),
            [.. Enumerable.Range(0, 8).Select(i => (M(x => x.Families[i].Share), M(x => x.Families[i].Light), M(x => x.Families[i].Colour)))], []);
    }
    public double? Move(Reading? o) => o == null || o.Luma.Length != Luma.Length ? null : Luma.Zip(o.Luma, (a, b) => (double)Math.Abs(a - b)).Average();

    static double N(double v) => GradeText.Round(v);
    /// Only families that cover at least 2% of the picture.
    JsonObject Colours => new(Families.Select((f, i) => (f, i)).Where(x => x.f.Share >= 0.02).Select(x => KeyValuePair.Create(Bands.Keys[x.i], (JsonNode?)new JsonObject { ["udzial"] = N(x.f.Share), ["jasnosc"] = N(x.f.Light / x.f.Share), ["nasycenie"] = N(x.f.Colour / x.f.Share) })));
    public JsonObject Told => new()
    {
        ["jasnosc"] = N(Light), ["p5"] = N(P5), ["p50"] = N(P50), ["p95"] = N(P95), ["r"] = N(R), ["g"] = N(G), ["b"] = N(B), ["czern_przycieta"] = N(Black), ["biel_przycieta"] = N(White), ["nasycenie"] = N(Colour), ["barwy"] = Colours,
        ["cieplo_r_minus_b"] = N(R - B), ["zielen_minus_magenta"] = N(G - (R + B) / 2)
    };
    public JsonObject Against(Reading o) => new() { ["jasnosc"] = N(Light - o.Light), ["p5"] = N(P5 - o.P5), ["p95"] = N(P95 - o.P95), ["r"] = N(R - o.R), ["g"] = N(G - o.G), ["b"] = N(B - o.B), ["nasycenie"] = N(Colour - o.Colour) };
}

/// A part of the picture, 0...1 from its top left corner.
public sealed record Zone(string Name, Box Box)
{
    public static readonly Zone[] Grid = [.. from y in Enumerable.Range(0, 3) from x in Enumerable.Range(0, 4) select new Zone($"w{y + 1}k{x + 1}", new(x / 4.0, y / 3.0, 0.25, 1 / 3.0))];
    public Box Inside(Box p) => new(p.X + Box.X * p.Width, p.Y + Box.Y * p.Height, Box.Width * p.Width, Box.Height * p.Height);
}

public sealed record Measured(Reach.Item Item, Reading? Look, double Move, int Count, IReadOnlyList<(string Name, Reading Look)> Zones);

/// Quality of a source film, piece by piece.
public sealed record Take(double From, double To, double Sharp, double Shake, double Pan, double Motion, double Light, double Clipped, double Sound, double Score)
{
    /// How many people are seen, and where they are or whatever else catches the eye, in parts of the picture.
    public int People { get; init; }
    public (double X, double Y)? Middle { get; init; }
}

/// Draws single moments of a montage away from the window, with a card device of its own.
public sealed class Oko : IDisposable
{
    readonly object gate = new();
    readonly Dictionary<Guid, (string Path, Tor Tor)> open = [];
    Karta? karta;
    Pokaz? show;
    int rate;
    bool closed;

    byte[] Frame(Montage m, double t, int w, int h, bool titles)
    {
        ObjectDisposedException.ThrowIf(closed, this);
        karta ??= new();
        show ??= new(karta, true);
        if (rate != m.Fps) Release();
        rate = m.Fps;
        List<Tor> now = [];
        foreach (var p in Piece.Tracks(m).SelectMany(x => x).Where(p => t >= p.From - 1e-6 && t < p.To - 1e-6))
        {
            var id = p.Clip.Id;
            if (open.TryGetValue(id, out var there) && there.Path != p.File.Path) { there.Tor.Dispose(); open.Remove(id); }
            if (!open.TryGetValue(id, out there))
            {
                if (open.Count >= 6) Release(now);
                open[id] = there = (p.File.Path, new(karta, rate));
            }
            var x = there.Tor;
            while (x.Queue.TryDequeue(out var old)) old.Dispose();
            x.Forget();
            (x.Finished, x.Tail) = (false, 0);
            x.Reel.Seek([p with { Follows = false }], rate, t);
            while (!x.Finished && (x.Queue.Count == 0 || x.Tail <= t + 1.0 / rate + 0.002)) x.Add(x.Reel.Next());
            x.Advance(t);
            now.Add(x);
        }
        return Miniatury.Read(karta, w, h, view => show.Draw(m, t, c => Tor.Find(now, c, t, rate), view, w, h, titles));
    }
    void Release(List<Tor>? keep = null)
    {
        foreach (var (id, x) in open.ToList()) if (keep?.Contains(x.Tor) != true) { x.Tor.Dispose(); open.Remove(id); }
    }
    /// Films are open only while something is being drawn.
    T Work<T>(Func<T> work) { lock (gate) try { return work(); } finally { Release(); } }
    static (int, int) Size(Shape s, double most) => Montage.Size(s) is var (w, h) && most / Math.Max(w, h) is var k ? ((int)(w * k / 2) * 2, (int)(h * k / 2) * 2) : default;

    /// Moments of the finished film that are black, though nobody wanted them so.
    public List<(double From, double To)> Black(Montage m, IReadOnlyList<double> moments, CancellationToken stop, Action<double> progress) => Work(() =>
    {
        List<(double From, double To)> all = [];
        var last = false;
        var (w, h) = Size(m.Shape, 160);
        for (var n = 0; n < moments.Count; n++)
        {
            stop.ThrowIfCancellationRequested();
            var t = moments[n];
            var p = Frame(m, t, w, h, true);
            var lit = 0;
            for (var i = 0; i < p.Length; i += 4) if (Math.Max(p[i], Math.Max(p[i + 1], p[i + 2])) > 14) lit++;
            var black = lit < 0.002 * w * h && !Checkup.Meant(t, m);
            if (black) { if (last) all[^1] = (all[^1].From, t); else all.Add((t, t)); }
            last = black;
            progress((n + 1.0) / moments.Count);
        }
        return all;
    });

    // MARK: moments

    /// Moments well inside the allowed part, only where the item is really visible.
    public static List<double> Moments(Reach.Item i, Reach r, int count, bool all = false)
    {
        var slowest = Math.Min(i.Clip.Speed, i.Clip.SpeedEnd);
        if (i.Clip.Curved) slowest = Math.Min(slowest, i.Clip.Knots.Min(k => k.Speed));
        var edge = Math.Min((i.To - i.From) / 2, Math.Max(1.0 / 30, 1 / Math.Max(1, i.Clip.Media.Fps) / slowest) + 0.001);
        // A finer net first, then an even choice among visible moments.
        double a = i.From + edge, step = (i.To - edge - a) / (count * 8);
        var net = Enumerable.Range(0, count * 8).Select(k => a + (k + 0.5) * step).Where(t => all || r.Seen(i, i.Start + t)).ToList();
        var n = Math.Min(count, net.Count);
        return [.. Enumerable.Range(0, n).Select(k => net[Math.Min(net.Count - 1, (int)((k + 0.5) * net.Count / n))])];
    }
    /// An open shutter must not reach past the allowed part either.
    static bool Allowed(Reach.Item i, double t) => t >= i.From - 0.0005 && t + (i.To < i.Clip.Length - 0.0005 ? i.Clip.Blend / 30 : 0) < i.To;

    /// Place of the picture in the frame, in parts of the frame. A picture larger than its pane is seen only inside the pane.
    static Box Picture(Clip c, Slot s)
    {
        var (w, h) = Montage.Size(s.Shape);
        var r = s.Rect;
        var p = c.Frame(s).Place(c.Media.Width, c.Media.Height, r.Width, r.Height);
        double x0 = p.X + r.X, y0 = p.Y + r.Y, x1 = x0 + p.Width, y1 = y0 + p.Height;
        if (s.Pane != null) (x0, y0, x1, y1) = (Math.Max(x0, r.X), Math.Max(y0, r.Y), Math.Min(x1, r.Right), Math.Min(y1, r.Bottom));
        return new(x0 / w, y0 / h, (x1 - x0) / w, (y1 - y0) / h);
    }

    static Montage Each(Montage m, Func<Clip, Clip> f) => m with { Clips = [.. m.Clips.Select(f)], Layers = [.. m.Layers.Select(l => l.Sound ? l : l with { Clip = f(l.Clip) })] };
    /// Without anything that only decorates or moves the picture, so numbers tell of light and colour.
    static Montage Calm(Montage m) => Each(m, c => c with
    {
        Grade = c.Grade with { Grain = 0, Sharp = 0 }, GradeEnd = c.GradeEnd == null ? null : c.GradeEnd with { Grain = 0, Sharp = 0 }, Worn = c.Worn == null ? null : c.Worn with { Style = c.Worn.Style with { Grade = c.Worn.Style.Grade with { Grain = 0 }, Effects = new() } },
        Join = null, Smooth = false, Steady = 0, Gyro = null, Ends = c.Ends.Clear(), Tricks = [], Blend = 0, Rush = 0, RushEnd = 0
    }) with { Titles = [], Bars = [] };
    /// One item where it was recorded, not where it lies, and without what only partly covers it.
    static Montage Alone(Montage m, Guid id)
    {
        Clip Flat(Clip c) => c.Id == id ? c with { Spots = c.Spots.Clear() } : c;
        var k = m.Layers.ToList().FindIndex(l => l.Clip.Id == id);
        return m with { Clips = [.. m.Clips.Select(Flat)], Layers = [.. m.Layers.Where((l, i) => l.Sound || i <= k || l.Clip.Covers(new(m.Shape, l.Pane))).Select(l => l with { Clip = Flat(l.Clip) })] };
    }
    /// A dissolve shows material behind a cut and the neighbouring clip. Frames of one clip never do, the finished picture only where both clips are in the range.
    static Montage Visible(Reach r, Montage m, bool joined)
    {
        bool Whole(Guid id) => r.Items.Any(i => i.Id == id && i.Whole);
        return m with { Titles = joined ? m.Titles : [], Bars = joined ? m.Bars : [], Clips = [.. m.Clips.Select((c, k) => c.Join != null && !(joined && k > 0 && Whole(c.Id) && Whole(m.Clips[k - 1].Id)) ? c with { Join = null } : c)] };
    }

    // MARK: measuring

    /// tried: the montage with a correction that is only being tried.
    public List<Measured> Look(IReadOnlyList<Reach.Item> items, Reach r, Montage tried, int samples, IReadOnlyList<Zone> zones) => Work(() =>
    {
        var film = Calm(tried);
        var (w, h) = Size(film.Shape, zones.Count == 0 ? 240 : 480);
        return items.Select(i =>
        {
            var one = Alone(film, i.Id);
            var box = Picture(i.Clip, new(r.Montage.Shape, r.LayerOf(i)?.Pane));
            byte[]? Shot(double t) => Allowed(i, t) ? Frame(one, i.Start + t, w, h, false) : null;
            List<Reading> looks = [];
            List<double> moves = [];
            var parts = zones.Select(_ => new List<Reading>()).ToList();
            foreach (var t in Moments(i, r, samples))
            {
                if (Shot(t) is not { } f || Reading.Of(f, w, h, box) is not { } a) continue;
                looks.Add(a);
                for (var k = 0; k < zones.Count; k++) if (Reading.Of(f, w, h, zones[k].Inside(box)) is { } z) parts[k].Add(z);
                if (t + 0.2 < i.To - 0.04 && r.Seen(i, i.Start + t + 0.2) && Shot(t + 0.2) is { } g && a.Move(Reading.Of(g, w, h, box)) is { } d) moves.Add(d);
            }
            return new Measured(i, looks.Count == 0 ? null : Reading.Mean(looks), moves.Count == 0 ? 0 : moves.Average(), looks.Count, [.. zones.Zip(parts).Where(p => p.Second.Count > 0).Select(p => (p.First.Name, Reading.Mean(p.Second)))]);
        }).ToList();
    });

    /// Brightness and movement along one item.
    public List<(double T, double? Move, double Light)> Course(Reach.Item i, Reach r) => Work(() =>
    {
        var film = Alone(Calm(r.Montage), i.Id);
        var (w, h) = Size(film.Shape, 240);
        var box = Picture(i.Clip, new(r.Montage.Shape, r.LayerOf(i)?.Pane));
        double length = i.To - i.From;
        var n = Math.Clamp((int)(length / 0.25), 1, 60);
        Reading? At(double t) => t >= i.From && t < i.To - 0.001 && r.Seen(i, i.Start + t) ? Reading.Of(Frame(film, i.Start + t, w, h, false), w, h, box) : null;
        List<(double, double?, double)> all = [];
        for (var k = 0; k < n; k++)
        {
            var t = i.From + (k + 0.5) * length / n;
            // The pair looks forward, near the end back.
            if (At(t) is { } a) all.Add((t, a.Move(At(t + 0.2) ?? At(t - 0.2)), a.Light));
        }
        return all;
    });

    // MARK: pictures, only with the user's consent

    public List<(double T, byte[] Jpeg)> Shots(Reach.Item i, Reach r, Montage tried, IReadOnlyList<double> times, bool joined) => Work(() =>
    {
        var film = Visible(r, joined ? tried : Alone(tried, i.Id), joined);
        var (w, h) = Size(film.Shape, 640);
        var slot = new Slot(film.Shape, r.LayerOf(i)?.Pane);
        var whole = Montage.Size(film.Shape);
        var cut = slot.Pane == null ? new Box(0, 0, 1, 1) : new(slot.Rect.X / whole.Width, slot.Rect.Y / whole.Height, slot.Rect.Width / whole.Width, slot.Rect.Height / whole.Height);
        return times.Where(t => Allowed(i, t)).Select(t => (t, Jpeg(Frame(film, i.Start + t, w, h, joined), w, h, cut))).ToList();
    });

    /// Pictures of a film from the library, as it was recorded.
    public List<(double T, byte[] Jpeg)> Film(Media m, IReadOnlyList<double> times) => Work(() =>
    {
        var slot = new Slot(m.Height > m.Width ? Shape.Tall : Shape.Wide, null);
        var clip = new Clip(m, new()).With(slot, new Framing { Fit = Fit.Whole });
        var film = new Montage([clip]) { Shape = slot.Shape };
        var (w, h) = Size(slot.Shape, 640);
        return times.Select(t => (t, Jpeg(Frame(film, Math.Min(t, m.Duration - 0.05), w, h, false), w, h, Picture(clip, slot)))).ToList();
    });

    static byte[] Jpeg(byte[] bgra, int w, int h, Box part)
    {
        int x = (int)(part.X * w), y = (int)(part.Y * h), pw = Math.Clamp((int)Math.Round(part.Width * w), 1, w - x), ph = Math.Clamp((int)Math.Round(part.Height * h), 1, h - y);
        async Task<byte[]> Make()
        {
            using var s = new InMemoryRandomAccessStream();
            var e = await BitmapEncoder.CreateAsync(BitmapEncoder.JpegEncoderId, s, new BitmapPropertySet { ["ImageQuality"] = new(0.8f, Windows.Foundation.PropertyType.Single) });
            e.SetPixelData(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Ignore, (uint)w, (uint)h, 96, 96, bgra);
            e.BitmapTransform.Bounds = new() { X = (uint)x, Y = (uint)y, Width = (uint)pw, Height = (uint)ph };
            await e.FlushAsync();
            s.Seek(0);
            using var read = new MemoryStream();
            await s.AsStreamForRead().CopyToAsync(read);
            return read.ToArray();
        }
        return Task.Run(Make).GetAwaiter().GetResult();
    }

    // MARK: sound

    static double Decibels(double v) => v > 0.001 ? Math.Round(200 * Math.Log10(v)) / 10 : -60;

    /// Loudness of one item with its own volume and fades, only inside the allowed part.
    public static JsonObject Sound(Reach.Item i)
    {
        var c = i.Clip;
        if (c.Muted) return new() { ["element"] = i.Label, ["dzwiek"] = "wyciszony" };
        if (!c.Media.HasAudio) return new() { ["element"] = i.Label, ["dzwiek"] = "brak" };
        var peaks = Fale.Whole(c.Media);
        const double step = 0.05;
        // Only whole 20 ms pieces inside the allowed part. One more is skipped at each end, because resampling smears sound across a cut.
        int first = (int)Math.Ceiling(c.Source(i.From) * Fale.Rate - 0.001) + 1, last = Math.Min(peaks.Length - 1, (int)Math.Floor(c.Source(i.To) * Fale.Rate + 0.001) - 2);
        double up = c.FadeIn, down = c.FadeOut;
        if (up + down > c.Length) (up, down) = (up * c.Length / (up + down), down * c.Length / (up + down));
        List<double> values = [];
        for (var t = i.From; t < i.To - 0.001; t += step)
        {
            int a = Math.Max(first, (int)(c.Source(t) * Fale.Rate)), b = Math.Min(last, (int)(c.Source(Math.Min(i.To, t + step)) * Fale.Rate));
            var g = c.Volume * (up > 0.001 ? Math.Min(1, (t + step) / up) : 1) * (down > 0.001 ? Math.Min(1, (c.Length - t) / down) : 1);
            values.Add((a <= b ? peaks[a..(b + 1)].Max() : 0) * g);
        }
        JsonArray quiet = [];
        int? start = null;
        for (var k = 0; k <= values.Count; k++)
        {
            if (k < values.Count && values[k] < 0.0056) { start ??= k; continue; }
            if (start is { } s && (k - s) * step >= 0.5 && quiet.Count < 100) quiet.Add(new JsonArray(GradeText.Round(i.From + s * step), GradeText.Round(Math.Min(i.To, i.From + k * step))));
            start = null;
        }
        var block = Math.Max(10, (int)Math.Ceiling(values.Count / 120.0));
        return new()
        {
            ["element"] = i.Label, ["szczyt_db"] = Decibels(values.DefaultIfEmpty().Max()), ["krok_s"] = GradeText.Round(block * step), ["od_s"] = GradeText.Round(i.From),
            ["szczyty_db"] = new JsonArray([.. values.Chunk(block).Select(x => (JsonNode)Decibels(x.Max()))]), ["cisza_ponizej_minus_45_db_s"] = quiet
        };
    }

    // MARK: quality of source films

    static readonly Dictionary<string, Task<List<Take>>> surveys = [];
    static readonly SemaphoreSlim one = new(1);

    /// Films are looked through one after another. The same film is measured once.
    public static Task<List<Take>> Survey(Media m)
    {
        // With the model for people there is more to see, so the film is asked again.
        var key = $"{Zyroskop.Stamp(m.Path)}|{File.Exists(Osoby.Model)}";
        lock (surveys)
        {
            // A failed film may be tried again after the assistant has heard about it.
            if (surveys.TryGetValue(key, out var there) && !there.IsFaulted) return there;
            return surveys[key] = Task.Run(async () =>
            {
                await one.WaitAsync();
                try { return Rated(m); }
                finally { one.Release(); }
            });
        }
    }

    /// Where what was found stays for the next time. Nothing: only in memory.
    public static string? Folder { get; set; }
    sealed record Rating(bool People, List<Take> Takes);
    static readonly System.Text.Json.JsonSerializerOptions plain = new() { IncludeFields = true };

    internal static List<Take> Rated(Media m)
    {
        var file = Folder is { } d ? Path.Combine(d, Podklad.Short("1|" + Zyroskop.Stamp(m.Path)) + ".json") : null;
        Rating? r = null;
        // A broken note is simply made again.
        try { if (File.Exists(file)) r = System.Text.Json.JsonSerializer.Deserialize<Rating>(File.ReadAllText(file), plain); }
        catch (Exception e) when (e is System.Text.Json.JsonException or IOException or UnauthorizedAccessException) { }
        if (r?.Takes is not { Count: > 0 }) Keep(r = new(false, m.Still ? [new(0, m.Duration, 1, 0, 0, 0, 0.5, 0, -60, 60)] : Look(m)));
        if (!r.People && File.Exists(Osoby.Model))
            try
            {
                var all = Tracker.People(m, r.Takes.Select(t => m.Still ? Still.Middle : t.From + (t.To - t.From) * 0.45));
                // shortcut: only the largest person counts. The Mac takes the middle of all of them.
                Keep(r = new(true, [.. r.Takes.Zip(all, (t, b) => b is { } p ? t with { People = 1, Middle = (p.X + p.Width / 2, p.Y + p.Height / 2) } : t)]));
            }
            // Without people the numbers are still worth having.
            catch (Exception e) when (e is Failure or Microsoft.ML.OnnxRuntime.OnnxRuntimeException) { }
        return r.Takes;

        void Keep(Rating now)
        {
            if (file == null || now.Takes.Count == 0) return;
            try
            {
                Directory.CreateDirectory(Folder!);
                File.WriteAllText(file + ".nowe", System.Text.Json.JsonSerializer.Serialize(now, plain));
                File.Move(file + ".nowe", file, true);
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        }
    }

    /// Fine detail against edges: blur removes detail first. Only the strongest edges count, so grain does not look like detail.
    internal static double Sharpness(byte[] p, int w, int h)
    {
        int Slope(int i) { int x = p[i + 1] - p[i - 1], y = p[i + w] - p[i - w]; return x * x + y * y; }
        double edge = 0, fine = 0, strong = 0;
        var n = 0;
        for (var y = 1; y < h - 1; y += 2) for (var x = 1; x < w - 1; x += 2) { edge += Slope(y * w + x); n++; }
        var mean = edge / Math.Max(n, 1);
        // Nearly flat pictures hold nothing to judge.
        if (mean <= 4) return 0;
        for (var y = 1; y < h - 1; y += 2)
            for (var x = 1; x < w - 1; x += 2)
            {
                int i = y * w + x, e = Slope(i);
                if (e < mean * 2) continue;
                double a = 4 * p[i] - p[i - 1] - p[i + 1] - p[i - w] - p[i + w];
                fine += a * a;
                strong += e;
            }
        return strong > 0 ? Math.Clamp((Math.Sqrt(fine / strong) - 0.15) / 0.85, 0, 1) : 0;
    }
    /// How far one brightness profile moved against another, in pixels.
    internal static double Shift(double[] a, double[] b, int most = 24)
    {
        var n = a.Length;
        if (n <= most * 3) return 0;
        var mean = a.Average();
        if (a.Average(v => Math.Abs(v - mean)) <= 1) return 0;
        var cost = Enumerable.Range(-most, 2 * most + 1).Select(d => { var s = 0.0; for (var i = most; i < n - most; i++) s += Math.Abs(a[i] - b[i + d]); return s; }).ToArray();
        var k = Array.IndexOf(cost, cost.Min());
        if (k == 0 || k == cost.Length - 1) return k - most;
        double l = cost[k - 1], r = cost[k + 1], down = l + r - 2 * cost[k];
        return k - most + (down > 0.0001 ? (l - r) / (2 * down) : 0);
    }

    static List<Take> Look(Media m)
    {
        if (!m.HasPicture) throw new Failure(Tr("Brak obrazu."));
        using var karta = new Karta();
        using var film = new Nagranie(karta, m.Path);
        var k = Math.Min(1, 640.0 / Math.Max(m.Width, m.Height));
        int w = Math.Max(32, (int)(m.Width * k) / 2 * 2), h = Math.Max(32, (int)(m.Height * k) / 2 * 2);
        double length = Math.Max(1, Math.Ceiling(m.Duration / 60)), next = 0;
        var count = Math.Max(1, (int)Math.Ceiling(m.Duration / length));
        var all = Enumerable.Range(0, count).Select(_ => (Sharp: new List<double>(), Motion: new List<double>(), Light: new List<double>(), Lost: new List<double>(), Moves: new List<(double X, double Y)>(), Times: new List<double>())).ToArray();
        (byte[] P, double[] Across, double[] Down, double T)? old = null;
        film.Seek(0);
        while (true)
        {
            film.SkipUntil = next;
            using var picture = film.Next();
            if (picture == null) break;
            var t = picture.Time;
            next = t + 0.095;
            var bgra = Miniatury.Read(karta, w, h, view => karta.Draw(picture, m, null, view, w, h));
            var p = new byte[w * h];
            double[] across = new double[w], down = new double[h];
            double sum = 0;
            var lost = 0;
            for (int y = 0, i = 0; y < h; y++)
                for (var x = 0; x < w; x++, i++)
                {
                    // As brightness is written in a film, so the limits are those of the Mac.
                    var v = 16 + 219 * (0.2126 * bgra[i * 4 + 2] + 0.7152 * bgra[i * 4 + 1] + 0.0722 * bgra[i * 4]) / 255;
                    p[i] = (byte)Math.Round(v);
                    sum += v;
                    if (v is <= 20 or >= 233) lost++;
                    across[x] += v / h;
                    down[y] += v / w;
                }
            var s = all[Math.Clamp((int)(t / length), 0, count - 1)];
            s.Sharp.Add(Sharpness(p, w, h));
            s.Light.Add(Math.Clamp((sum / p.Length - 16) / 219, 0, 1));
            s.Lost.Add((double)lost / p.Length);
            if (old is { } o)
            {
                double diff = 0;
                for (var j = 0; j < p.Length; j += 3) diff += Math.Abs(p[j] - o.P[j]);
                s.Motion.Add(diff / (p.Length / 3) / 255);
                s.Moves.Add((Shift(o.Across, across) / w * 100, Shift(o.Down, down) / w * 100));
                s.Times.Add(t - o.T);
            }
            old = (p, across, down, t);
        }
        var sound = m.HasAudio ? Fale.Whole(m) : [];
        List<Take> takes = [];
        for (var i = 0; i < count; i++)
        {
            var s = all[i];
            if (s.Sharp.Count == 0) continue;
            double from = i * length, to = Math.Min(m.Duration, from + length), time = s.Times.Sum(), sx = s.Moves.Sum(v => v.X), sy = s.Moves.Sum(v => v.Y);
            var jumps = s.Moves.Zip(s.Moves.Skip(1), (a, b) => (b.X - a.X) * (b.X - a.X) + (b.Y - a.Y) * (b.Y - a.Y)).ToList();
            int a = (int)(from * Fale.Rate), b = Math.Min(sound.Length, (int)(to * Fale.Rate));
            takes.Add(new(from, to, s.Sharp.Average(), jumps.Count == 0 ? 0 : Math.Sqrt(jumps.Average()), time > 0 ? Math.Sqrt(sx * sx + sy * sy) / time : 0, s.Motion.DefaultIfEmpty().Average(), s.Light.Average(), s.Lost.Average(), a < b ? Decibels(sound[a..b].Max()) : -60, 0));
        }
        var order = takes.Select(t => t.Sharp).Order().ToList();
        var top = Math.Max(0.15, order.Count == 0 ? 0 : order[Math.Min(order.Count - 1, (int)(order.Count * 0.9))]);
        return [.. takes.Select(t => t with { Score = Score(t, top) })];
    }
    /// Focus counts most, then a steady hand, then exposure.
    static double Score(Take t, double top)
    {
        double focus = Math.Min(1, t.Sharp / top) * Math.Min(1, t.Sharp / 0.15), steady = 1 - Math.Min(1, t.Shake / 1.5);
        double dark = Math.Max(0, 0.22 - t.Light) / 0.22, bright = Math.Max(0, t.Light - 0.75) / 0.25, exposure = Math.Max(0, 1 - dark - bright - Math.Max(0, t.Clipped - 0.1) * 1.5);
        return Math.Round(100 * (0.45 * focus + 0.3 * steady + 0.25 * exposure));
    }

    public void Dispose()
    {
        lock (gate)
        {
            if (closed) return;
            closed = true;
            Release();
            show?.Dispose();
            karta?.Dispose();
        }
    }
}
