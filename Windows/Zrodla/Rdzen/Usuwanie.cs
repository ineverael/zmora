using Vortice.Direct3D11;
using Vortice.DXGI;

namespace Zmora.Rdzen;

// Things taken out of a recording. The rules and the numbers are those of Usuwanie.swift.

public enum Filling { Patch, Past, Drawn }

/// A thing taken out of a recording. Positions are parts of the upright picture, from its top left corner.
public sealed record Erase(double X, double Y, double Width, double Height)
{
    public Guid Id { get; init; } = Guid.NewGuid();
    /// Nothing: the place stays still in the frame, like a spot on the lens. X, Y and the size are those at its first moment.
    public Trail? Trail { get; init; }
    public bool Round { get; init; } = true;
    public double Angle { get; init; }          // degrees clockwise
    public double Soft { get; init; } = 0.15;
    public double Grow { get; init; } = 0.1;
    public Filling Way { get; init; } = Filling.Past;
    public double FromX { get; init; }          // patch only: the way to a clean place
    public double FromY { get; init; }

    public const int Most = 4;
    public const double Smallest = 0.005;
    public static readonly string[] Titles = ["Łatka", "Tło z innych chwil", "Dorysowanie AI"];
    public bool Valid
    {
        get
        {
            static bool In(double v, double low, double high) => v >= low && v <= high;
            return In(X, 0, 1) && In(Y, 0, 1) && In(Width, Smallest, 1) && In(Height, Smallest, 1) && In(Angle, -180, 180) && In(Soft, 0, 1) && In(Grow, 0, 1) && In(FromX, -1, 1) && In(FromY, -1, 1) && Trail?.Valid != false && Enum.IsDefined(Way);
        }
    }
    /// Moments at which the place of the object is known. Beyond them nothing is guessed.
    public (double From, double To) Known => Trail is not { } t ? (-1e6, 1e6) : (t.Times[0] - 0.06, Math.Max(t.Times[0], Math.Min(t.Lost ?? double.MaxValue, t.Times[^1])) + 0.06);
    /// The moment of the recording from which the object is lost before the end of a clip.
    public double? LostAt(Clip c) => Known.To < c.End - 0.1 ? Known.To : null;

    /// The object was pointed at again after it had been lost. The two ways become one.
    public Erase Rejoin(Trail again, Box box)
    {
        if (Trail is not { } t || again.Times.Count == 0) throw new Failure(Tr("Ten obiekt stoi w miejscu, nie ma czego wskazywać ponownie."));
        var end = Known.To - 0.06;
        var next = Enumerable.Range(0, again.Times.Count).Where(i => again.Times[i] > end + 0.0005).ToList();
        if (next.Count == 0) throw new Failure(Tr("Wskaż obiekt dalej, po chwili, w której się zgubił."));
        var first = again.Times[next[0]];
        if (first - end >= 0.35) throw new Failure(Tr($"Między {end:0.0} s a {first:0.0} s nagrania nadal nie wiadomo, gdzie jest obiekt. Wskaż go bliżej miejsca, w którym się zgubił."));
        var (was, now) = (t.At(t.From), again.At(again.From));
        var k = Math.Clamp(Math.Sqrt(box.Width * box.Height / (Width * Height)), 0.05, 20) * was.Size / now.Size;
        var keep = Enumerable.Range(0, t.Times.Count).Where(i => t.Times[i] <= end + 0.0005).ToList();
        // In the numbers of the old way: its middle at the first moment belongs to the middle of the object.
        double dx = box.X + box.Width / 2 - X + was.X - now.X, dy = box.Y + box.Height / 2 - Y + was.Y - now.Y;
        t = t with
        {
            Times = [.. keep.Select(i => t.Times[i]), .. next.Select(i => again.Times[i])], Xs = [.. keep.Select(i => t.Xs[i]), .. next.Select(i => again.Xs[i] + dx)], Ys = [.. keep.Select(i => t.Ys[i]), .. next.Select(i => again.Ys[i] + dy)],
            Sizes = [.. keep.Select(i => t.Sizes[i]), .. next.Select(i => Math.Clamp(again.Sizes[i] * k, 0.05, 20))], Lost = again.Lost
        };
        return t.Valid ? this with { Trail = t } : throw new Failure(Tr("Śledzenie się nie udało. Wskaż obiekt jeszcze raz."));
    }
    /// Small things are followed together with a little of what is around them.
    public static Box Wide(Box b) => new(b.X + b.Width / 2 - Math.Max(0.03, b.Width * 1.15) / 2, b.Y + b.Height / 2 - Math.Max(0.03, b.Height * 1.15) / 2, Math.Max(0.03, b.Width * 1.15), Math.Max(0.03, b.Height * 1.15));
}

public sealed partial record Clip
{
    /// Things taken out of the recording, before its colour and frame.
    public Many<Erase> Erased { get; init; }
}

/// What came out, in numbers and in plain words. Cover: part of the place whose real background is seen at some moment. Error: how badly the surroundings fit.
sealed record Verdict(Filling Way, double Cover = 1, double Error = 0)
{
    public const double Fits = 0.42, Enough = 0.9;
    public bool Good => Error < Fits && (Way != Filling.Past || Cover >= Enough);
    static string Bad => Tr("Tego miejsca nie da się czysto wypełnić. Spróbuj przyciąć ujęcie, zmienić kadr albo przykryć je przebitką.");
    /// For somebody who tries one way after another: what is wrong with this one only.
    public string Short => Text.Replace(Bad, Tr("Spróbuj innego sposobu."));
    public string Text
    {
        get
        {
            var part = $"{Math.Floor(Cover * 100)}%";
            return Way switch
            {
                Filling.Patch => Good ? Tr("Łatka z czystego miejsca obok. Pasuje do otoczenia.") : Tr("Łatka nie pasuje do otoczenia. ") + Bad,
                Filling.Past when Cover < 0.02 => Tr("Obiekt zasłania to miejsce przez całe ujęcie, więc tła nigdy nie było widać. ") + Bad,
                Filling.Past when Error >= Fits => Tr($"Tło widać w {part} miejsca, ale bliskie i dalekie rzeczy przesuwają się różnie. Wynik będzie pływał. ") + Bad,
                Filling.Past => Tr($"Tło widać w {part} miejsca.") + (Cover < Enough ? Tr(" Reszta będzie rozmyta. ") + Bad : ""),
                _ => (Cover < 0.02 ? Tr("Tła nigdy nie było widać. ") : Tr($"Prawdziwe tło widać w {part} miejsca. ")) + Tr("Resztę wymyśla AI.") + (Error >= Fits ? Tr(" Otoczenie rusza się nierówno, więc wynik może pływać.") : "")
            };
        }
    }
}

/// Fills a hole in a square picture. Red, green and blue one after another, 0...1. The hole is 1.
interface IPainter
{
    int Side { get; }
    float[] Paint(float[] picture, float[] hole);
}

/// A recording, or a part of it, without its objects, as a file. It comes before every other work on the clip.
sealed record Erased(Media Media, double From, double To, Many<Erase> All) : Need(Media)
{
    public const double Spare = 1.5, Longest = 120;
    public const string Name = "Usuwam obiekt";
    public override string Stage => Name;
    /// The preview shows recordings as they were.
    public static bool Hidden { get; set; }
    /// Gives the model that draws, when it is on this computer.
    public static Func<IPainter?> Painter { get; set; } = () => null;

    public static Erased? Of(Montage m, Clip c)
    {
        if (c.Erased.Count == 0 || !c.Media.HasPicture || c.Media.Missing) return null;
        var (before, after) = m.Beyond(c);
        return new(c.Media, Math.Max(0, c.Start - before), Math.Min(c.Media.Duration, c.End + after), c.Erased);
    }
    /// What the clip is really made of: its film, or the one without objects. Nothing while that one is not ready.
    public static Media? Clean(Montage m, Clip c) => Of(m, c) is not { } e ? c.Media : e.Best() is { } f ? c.Media with { Path = f.Path, Start = 0, Duration = Math.Min(c.Media.Duration, f.To) } : null;

    /// Beginning of names of every file made from a film.
    public static string Start(string path) => "usuniete-" + Podklad.Short("1|" + Zyroskop.Stamp(path));
    string Key => Start(Media.Path) + "-" + Podklad.Short(string.Join("|", All.Select(e => Projekt.Write(e with { Id = default, FromX = e.Way == Filling.Patch ? e.FromX : 0, FromY = e.Way == Filling.Patch ? e.FromY : 0 }).ToJsonString())));
    double First => Math.Max(0, From - Spare);
    double Last => Math.Min(Media.Duration, To + Spare);
    public override string Target => Path.Combine(Podklad.Folder, $"{Key}-{Math.Round(First * 1000)}-{Math.Round(Last * 1000)}.mov");
    /// A longer file serves as well.
    (string Path, double To)? Best()
    {
        foreach (var f in Podklad.Files(Key))
            if (Path.GetFileNameWithoutExtension(f).Split('-') is [_, _, _, var a, var b] && int.TryParse(a, out var from) && int.TryParse(b, out var to) && from / 1000.0 <= From + 0.002 && to / 1000.0 >= To - 0.002) return (f, to / 1000.0);
        return null;
    }
    public override string? Find() => Best()?.Path;

    static double Bits(int w, int h, double fps) => Math.Min(w * (double)h * 0.25, 400e6 / Math.Max(24, fps));

    public override void Make(CancellationToken stop, Action<double>? progress = null, Action? rest = null)
    {
        if (Find() != null) return;
        if (To - From > Longest) throw new Failure(TooLong);
        var painter = Painter();
        if (painter == null && All.Any(e => e.Way == Filling.Drawn)) throw new Failure(NoModel);
        double from = First, to = Last;
        var target = Target;
        var bytes = (long)((to - from) * Math.Max(24, Media.Fps) * Bits(Media.Width, Media.Height, Media.Fps) / 8 * 1.1);
        if (Podklad.Free() < bytes + 1_000_000_000) throw new Failure(Small(bytes));
        var x = new Eraser(Media, All) { Tick = () => { stop.ThrowIfCancellationRequested(); rest?.Invoke(); } };
        x.Study(from, to, v => progress?.Invoke(v * 0.35));
        for (var n = 0; n < All.Count; n++) if (All[n] is { Way: Filling.Patch, FromX: 0, FromY: 0 }) x.Patch(n, true);
        x.Collect(from, to, progress: v => progress?.Invoke(0.35 + 0.15 * v));
        if (painter != null) x.Invent(painter, from, to);
        Write(x, Media, target, from, to, bytes, v => progress?.Invoke(v < 1 ? 0.5 + 0.49 * v : 1), stop, rest);
        if (target != Target) { File.Delete(target); throw new Failure(Tr("Film zmienił się podczas przeliczania.")); }
    }
    static string TooLong => Tr("Usuwanie działa w ujęciach do 2 minut nagrania. Podziel ujęcie.");
    static string NoModel => Tr("Dorysowanie wymaga pobranego modelu AI.");
    static string Small(long bytes) => Tr($"Za mało miejsca na usunięcie obiektu. Potrzeba około {Math.Max(0.1, bytes / 1e9):0.0} GB i 1 GB zapasu.");

    static void Write(Eraser x, Media m, string target, double from, double to, long bytes, Action<double>? progress, CancellationToken stop, Action? rest)
    {
        Ferry? ferry = null;
        try
        {
            Podklad.Write(m, target, from, to, bytes, Small(bytes), Tr("Kończy się miejsce na dysku. Przerwano usuwanie obiektu."),
                p => Podklad.Wish(x.Width, x.Height, p.Codes.Ten, Bits(x.Width, x.Height, m.Fps), p.Codes, m.Transfer),
                (karta, koder, p, _) =>
                {
                    ferry ??= new(karta, x.Width, x.Height);
                    var plate = ferry.Down(p);
                    x.Draw(plate, p.Source);
                    ferry.Up(plate, koder.Sheet);
                    koder.Send(Podklad.At(p.Source));
                }, stop, progress, rest);
        }
        finally { ferry?.Dispose(); }
    }

    /// Two seconds of a small picture. File: a film in the folder of helpers, from one moment of the recording to another.
    public sealed record Trial(Erase Erase, Verdict Verdict, double? Lost, string File, double From, double To);

    /// Looks at the whole clip, so the numbers hold for all of it. n: the object in question, among all of them. choose: Zmora picks the way.
    public static Trial Try(Media m, double from, double to, Many<Erase> all, int n, double at, bool choose, Action<double>? progress = null, CancellationToken stop = default)
    {
        var e = all[n];
        double a = Math.Max(0, from - Spare), b = Math.Min(m.Duration, to + Spare);
        if (b - a > Longest + 2 * Spare) throw new Failure(TooLong);
        var painter = Painter();
        var x = new Eraser(m, all, 960) { Tick = stop.ThrowIfCancellationRequested };
        x.Study(a, b, v => progress?.Invoke(v * 0.6));
        var past = x.Judge(n);
        var v = new Verdict(e.Way, past.Cover, past.Error);
        if (choose)
        {
            v = v with { Way = Filling.Past };
            if (!v.Good)
            {
                var p = x.Patch(n, true);
                if (p < Verdict.Fits && x.Moves[n] is { } q) (v, e) = (new(Filling.Patch, Error: p), e with { FromX = q.X, FromY = q.Y });
                else if (painter != null) v = v with { Way = Filling.Drawn };
            }
        }
        else if (e.Way == Filling.Patch)
        {
            var own = e.FromX != 0 || e.FromY != 0;
            var p = x.Patch(n, !own);
            if (!own) e = x.Moves[n] is { } q ? e with { FromX = q.X, FromY = q.Y } : throw new Failure(Tr("Obok nie ma czystego miejsca na łatkę."));
            v = new(Filling.Patch, Error: p);
        }
        e = e with { Way = v.Way };
        x.Ways[n] = v.Way;
        if (painter == null && x.Ways.Contains(Filling.Drawn)) throw new Failure(NoModel);
        double low = Math.Max(a, Math.Min(at - 1, b - 2)), high = Math.Min(b, low + 2);
        // Trials left by an earlier run.
        foreach (var f in Podklad.Files("proba-").Where(f => File.GetLastWriteTimeUtc(f) < DateTime.UtcNow.AddDays(-1)).ToList()) Drop(f);
        var file = Path.Combine(Podklad.Folder, $"proba-{Guid.NewGuid():N}.mov");
        x.Collect(low, high, progress: v => progress?.Invoke(0.6 + 0.1 * v));
        if (painter != null) x.Invent(painter, low, high);
        Write(x, m, file, low, high, 50_000_000, v => progress?.Invoke(0.7 + 0.3 * v), stop, null);
        return new(e, v, e.Trail != null && e.Known.To < to - 0.1 ? e.Known.To : null, file, low, high);
    }
    /// The preview may still be reading it.
    public static void Drop(string file) { try { File.Delete(file); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } }
}

/// Trials made for the assistant. They wait here until a proposal uses them.
static class EraseShelf
{
    public sealed record Key(Guid Clip, string Path, double Low, double High, double At, Box Box, bool Still, Filling? Way, bool Round, Many<Erase> Others);
    static readonly List<(Key Key, Task<Erased.Trial> Work)> all = [];

    /// known: the way of the object, when it has been followed already. One work for one question, a failed one may be tried again.
    public static Task<Erased.Trial> Ask(Key k, Media m, Trail? known)
    {
        lock (all)
        {
            var i = all.FindIndex(x => x.Key == k);
            if (i >= 0 && !all[i].Work.IsFaulted) return all[i].Work;
            var work = Task.Run(() =>
            {
                var e = new Erase(k.Box.X, k.Box.Y, k.Box.Width, k.Box.Height) { Round = k.Round, Way = k.Way ?? Filling.Past };
                if (!k.Still) e = e with { Trail = known ?? Tracker.Follow(m, k.Low - Erased.Spare, k.High + Erased.Spare, k.At, Erase.Wide(new(e.X - e.Width / 2, e.Y - e.Height / 2, e.Width, e.Height))) };
                return Erased.Try(m, k.Low, k.High, k.Others.Add(e), k.Others.Count, k.At, k.Way == null);
            });
            if (i >= 0) all[i] = (k, work); else all.Add((k, work));
            return work;
        }
    }
    public static string Label(Key k) { lock (all) return $"W{all.FindIndex(x => x.Key == k) + 1}"; }
    public static (Key Key, Erased.Trial Trial)? Find(string label)
    {
        lock (all) return (label.StartsWith('W') || label.StartsWith('w')) && int.TryParse(label.AsSpan(1), out var n) && n >= 1 && n <= all.Count && all[n - 1].Work.IsCompletedSuccessfully ? (all[n - 1].Key, all[n - 1].Work.Result) : null;
    }
}

/// One frame in ordinary memory: brightness, then pairs of colour, in 8 bits or the upper 10 of 16.
sealed class Plate(int width, int height, bool ten)
{
    public readonly int Width = width, Height = height, Row = width * (ten ? 2 : 1);
    public readonly bool Ten = ten;
    public bool Full;           // brightness goes from 0 to 255, not from 16 to 235
    public readonly byte[] Data = new byte[width * height * 3 / 2 * (ten ? 2 : 1)];

    public Tile Tile(int x, int y, int w, int h)
    {
        var c = new Tile(x, y, w, h);
        for (var p = 0; p < 2; p++)
        {
            var to = p == 0 ? c.Luma : c.Chroma;
            for (var j = 0; j < h >> p; j++)
            {
                var line = Data.AsSpan((p * Height + (y >> p) + j) * Row, Row);
                if (Ten) System.Runtime.InteropServices.MemoryMarshal.Cast<byte, ushort>(line).Slice(x, w).CopyTo(to.AsSpan(j * w));
                else for (var i = 0; i < w; i++) to[j * w + i] = (ushort)(line[x + i] << 8);
            }
        }
        return c;
    }
    /// Averages of squares, so both passes see exactly the same small picture.
    public Small Small(int k)
    {
        int w = Width / (2 * k) * 2, h = Height / (2 * k) * 2, n = w / 2;
        float[] y = new float[w * h], u = new float[n * h / 2], v = new float[n * h / 2];
        var part = 1f / (k * k) / 65535 * (Ten ? 1 : 256);
        void Rows(int plane, int rows, Action<int, int> f) => Parallel.For(0, rows, j => f(j, (plane * Height + j * k) * Row));
        uint Sum(int at, int i, int step, int off)
        {
            uint all = 0;
            for (var b = 0; b < k; b++)
            {
                var line = Data.AsSpan(at + b * Row, Row);
                if (Ten) { var s = System.Runtime.InteropServices.MemoryMarshal.Cast<byte, ushort>(line); for (var a = 0; a < k; a++) all += s[(i * k + a) * step + off]; }
                else for (var a = 0; a < k; a++) all += line[(i * k + a) * step + off];
            }
            return all;
        }
        Rows(0, h, (j, at) => { for (var i = 0; i < w; i++) y[j * w + i] = Sum(at, i, 1, 0) * part; });
        Rows(1, h / 2, (j, at) => { for (var i = 0; i < n; i++) (u[j * n + i], v[j * n + i]) = (Sum(at, i, 2, 0) * part, Sum(at, i, 2, 1) * part); });
        return new(w, h, y, u, v);
    }
    /// f takes a plane and a pixel of it, gives a weight and one or two values, 0...65535.
    public void Write(int x0, int y0, int w, int h, Func<int, int, int, (double M, double A, double B)> f)
    {
        for (var p = 0; p < 2; p++)
        {
            var plane = p;
            Parallel.For(0, h >> p, j =>
            {
                var y = (y0 >> plane) + j;
                var line = Data.AsSpan((plane * Height + y) * Row, Row);
                for (var i = 0; i < w >> plane; i++)
                {
                    var x = (x0 >> plane) + i;
                    var v = f(plane, x, y);
                    if (!(v.M > 0)) continue;
                    if (plane == 0) Set(line, x, v.A, v.M); else { Set(line, 2 * x, v.A, v.M); Set(line, 2 * x + 1, v.B, v.M); }
                }
            });
        }
    }
    void Set(Span<byte> line, int at, double v, double m)
    {
        if (!Ten) { double o = line[at]; line[at] = (byte)Math.Clamp(Math.Round(o + (v / 256 - o) * m), 0, 255); return; }
        ref var q = ref System.Runtime.InteropServices.MemoryMarshal.Cast<byte, ushort>(line)[at];
        double was = q >> 6;
        q = (ushort)((int)Math.Clamp(Math.Round(was + (v / 64 - was) * m), 0, 1023) << 6);
    }
}

/// Carries frames between the card and ordinary memory, smaller ones when a smaller size is asked for.
sealed unsafe class Ferry(Karta karta, int width, int height) : IDisposable
{
    Plate? plate;
    ID3D11Texture2D? down, up;
    Picture? less;
    ID3D11RenderTargetView? luma, chroma;

    public Plate Down(Picture p)
    {
        var d = p.Texture.Description;
        var ten = d.Format == Format.P010;
        if (plate?.Ten != ten)
        {
            Free();
            plate = new(width, height, ten);
            ID3D11Texture2D Stage(CpuAccessFlags way) => karta.Device.CreateTexture2D(new Texture2DDescription(d.Format, (uint)width, (uint)height, 1, 1, BindFlags.None, ResourceUsage.Staging, way));
            (down, up) = (Stage(CpuAccessFlags.Read), Stage(CpuAccessFlags.Write));
        }
        plate!.Full = p.Codes.Full;
        if (d.Width != width || d.Height != height)
        {
            if (less == null)
            {
                less = karta.Take(width, height, ten);
                ID3D11RenderTargetView Plane(Format f) => karta.Device.CreateRenderTargetView(less.Texture, new RenderTargetViewDescription(less.Texture, RenderTargetViewDimension.Texture2D, f));
                (luma, chroma) = (Plane(ten ? Format.R16_UNorm : Format.R8_UNorm), Plane(ten ? Format.R16G16_UNorm : Format.R8G8_UNorm));
            }
            karta.Through("SmallY", default, default, luma!, width, height, p.Luma);
            karta.Through("SmallC", default, default, chroma!, width / 2, height / 2, p.Chroma);
            p = less;
        }
        karta.Context.CopyResource(down!, p.Texture);
        var map = karta.Context.Map(down!, 0, MapMode.Read);
        for (var y = 0; y < height * 3 / 2; y++) new ReadOnlySpan<byte>((byte*)map.DataPointer + y * map.RowPitch, plate.Row).CopyTo(plate.Data.AsSpan(y * plate.Row));
        karta.Context.Unmap(down!, 0);
        return plate;
    }
    public void Up(Plate from, Picture to)
    {
        var map = karta.Context.Map(up!, 0, MapMode.Write);
        for (var y = 0; y < height * 3 / 2; y++) from.Data.AsSpan(y * from.Row, from.Row).CopyTo(new((byte*)map.DataPointer + y * map.RowPitch, from.Row));
        karta.Context.Unmap(up!, 0);
        karta.Context.CopyResource(to.Texture, up!);
    }
    void Free() { luma?.Dispose(); chroma?.Dispose(); less?.Dispose(); down?.Dispose(); up?.Dispose(); (luma, chroma, less, down, up) = (null, null, null, null, null); }
    public void Dispose() => Free();
}

/// Brightness and pairs of colour in 16 bits, cut out around a place. Pixels of the full picture, even numbers.
sealed class Tile(int x, int y, int w, int h)
{
    public readonly int X = x, Y = y, W = w, H = h;
    public ushort[] Luma = new ushort[w * h], Chroma = new ushort[w * h / 2];
}
