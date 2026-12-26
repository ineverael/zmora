using System.Buffers.Binary;
using System.Text;

namespace Zmora.Rdzen;

// The rules are those of Zyroskop.swift. A change there needs the same change here.

public readonly record struct V3(double X, double Y, double Z)
{
    public static V3 operator +(V3 a, V3 b) => new(a.X + b.X, a.Y + b.Y, a.Z + b.Z);
    public static V3 operator -(V3 a, V3 b) => new(a.X - b.X, a.Y - b.Y, a.Z - b.Z);
    public static V3 operator *(V3 a, double k) => new(a.X * k, a.Y * k, a.Z * k);
    public double Dot(V3 b) => X * b.X + Y * b.Y + Z * b.Z;
    public V3 Cross(V3 b) => new(Y * b.Z - Z * b.Y, Z * b.X - X * b.Z, X * b.Y - Y * b.X);
    public double Length => Math.Sqrt(Dot(this));
}

/// A turn. Quaternions of .NET have too few digits for a long recording in 4K.
public readonly record struct Turn(double X, double Y, double Z, double W)
{
    public static readonly Turn None = new(0, 0, 0, 1);
    public static Turn Around(double angle, V3 a) => Math.Sin(angle / 2) is var s ? new(a.X * s, a.Y * s, a.Z * s, Math.Cos(angle / 2)) : default;
    public double Dot(Turn b) => X * b.X + Y * b.Y + Z * b.Z + W * b.W;
    public Turn Back => new(-X, -Y, -Z, W);
    public Turn Unit => this * (1 / Math.Sqrt(Dot(this)));
    /// The same turn, written so that it lies close to another one.
    public Turn Near(Turn b) => Dot(b) < 0 ? this * -1 : this;
    public static Turn operator *(Turn a, double k) => new(a.X * k, a.Y * k, a.Z * k, a.W * k);
    public static Turn operator +(Turn a, Turn b) => new(a.X + b.X, a.Y + b.Y, a.Z + b.Z, a.W + b.W);
    public static Turn operator *(Turn a, Turn b) => new(
        a.W * b.X + a.X * b.W + a.Y * b.Z - a.Z * b.Y, a.W * b.Y - a.X * b.Z + a.Y * b.W + a.Z * b.X,
        a.W * b.Z + a.X * b.Y - a.Y * b.X + a.Z * b.W, a.W * b.W - a.X * b.X - a.Y * b.Y - a.Z * b.Z);
    public V3 Act(V3 v)
    {
        double x = 2 * (Y * v.Z - Z * v.Y), y = 2 * (Z * v.X - X * v.Z), z = 2 * (X * v.Y - Y * v.X);
        return new(v.X + W * x + Y * z - Z * y, v.Y + W * y + Z * x - X * z, v.Z + W * z + X * y - Y * x);
    }
    /// Close turns: a straight line between them is as good as the arc.
    public static Turn Mix(Turn a, Turn b, double k) => (a * (1 - k) + b.Near(a) * k).Unit;
}

/// A fisheye lens in the way of OpenCV. Lengths are in pixels of the recorded picture.
public sealed record Lens(double F, double A, double B, double C, double D, double Width, double Height)
{
    /// How far from the middle a ray lands, for its angle from the axis, both without the focal length.
    public double Bend(double a) { var q = a * a; return a * (1 + q * (A + q * (B + q * (C + q * D)))); }
    double Slope(double a) { var q = a * a; return 1 + q * (3 * A + q * (5 * B + q * (7 * C + q * 9 * D))); }
    double? limit;
    /// The widest angle at which the lens still tells one ray from another.
    public double Limit
    {
        get
        {
            if (limit is { } known) return known;
            var a = 0.0;
            while (a < 1.55 && Slope(a + 0.01) > 0.05) a += 0.01;
            return (limit = a).Value;
        }
    }
    public double Angle(double r)
    {
        var most = Bend(Limit);
        if (r >= most) return Limit + (r - most);
        // Newton's steps, kept between two angles that surely lie on both sides.
        double low = 0, high = Limit, a = Math.Min(r, Limit) * 0.8;
        for (var i = 0; i < 40; i++)
        {
            var e = Bend(a) - r;
            if (e > 0) high = a; else low = a;
            var n = a - e / Slope(a);
            if (!(n > low && n < high)) n = (low + high) / 2;
            if (Math.Abs(n - a) < 1e-10) return n;
            a = n;
        }
        return a;
    }
}

/// How the camera turned while it recorded, as the camera itself wrote it down. Directions follow the picture: x to the right, y down, z away from the camera.
public sealed class Motion
{
    public required Lens Lens;
    public double Readout;              // seconds from the first to the last row of a picture
    public required double[] Frames;    // when each picture is shown, in seconds of the recording
    public required double[] Times;
    public required Turn[] Turns;       // from the camera to the world, whose z points down
    public bool Held;                   // the camera has steadied its picture already

    public bool Valid => Times.Length > 1 && Times.Length == Turns.Length && Frames.Length > 1 && double.IsFinite(Lens.F) && Lens.F > 50 && Lens.Width > 0 && Lens.Height > 0
        && Readout is >= 0 and < 0.2 && Times.Zip(Times.Skip(1)).All(p => p.First < p.Second);

    public Turn At(double t) => At(Times, Turns, t);
    internal static Turn At(double[] times, Turn[] turns, double t)
    {
        if (t <= times[0]) return turns[0];
        if (t >= times[^1]) return turns[^1];
        int low = 0, high = times.Length - 1;
        while (high - low > 1) { var m = (low + high) / 2; if (times[m] <= t) low = m; else high = m; }
        return Turn.Mix(turns[low], turns[high], (t - times[low]) / (times[high] - times[low]));
    }

    /// Nothing when the file has no such data. A failure when it has, but cannot be used.
    public static Motion? Read(string path, double from = double.NegativeInfinity, double to = double.PositiveInfinity) => Dji.Read(path, from, to);
}

/// The tables of an MP4 file, only as much as is needed to find one track.
sealed class Boxes(string path) : IDisposable
{
    public sealed record Track(long[] Offsets, int[] Sizes, double[] Times);
    public static Failure Broken => new(Tr("Dane z żyroskopu w tym pliku są uszkodzone."));
    readonly FileStream file = File.OpenRead(path);

    public ReadOnlyMemory<byte> Bytes(long at, long n)
    {
        if (n < 0 || at < 0 || at > file.Length || n > file.Length - at) throw Broken;
        var d = new byte[n];
        file.Position = at;
        file.ReadExactly(d);
        return d;
    }
    public static long U32(ReadOnlyMemory<byte> d, long i) => i >= 0 && i + 4 <= d.Length ? BinaryPrimitives.ReadUInt32BigEndian(d.Span[(int)i..]) : 0;
    static long U64(ReadOnlyMemory<byte> d, long i) => i >= 0 && i + 8 <= d.Length ? BinaryPrimitives.ReadInt64BigEndian(d.Span[(int)i..]) : 0;
    static string Name(ReadOnlyMemory<byte> d, int i) => i + 4 <= d.Length ? Encoding.Latin1.GetString(d.Span.Slice(i, 4)) : "";

    static IEnumerable<(string Name, ReadOnlyMemory<byte> Data)> Each(ReadOnlyMemory<byte> d)
    {
        for (var i = 0; i + 8 <= d.Length;)
        {
            long n = U32(d, i), h = 8;
            if (n == 1) (n, h) = (U64(d, i + 8), 16); else if (n == 0) n = d.Length - i;
            if (n < h || n > d.Length - i) yield break;
            yield return (Name(d, i + 4), d.Slice(i + (int)h, (int)(n - h)));
            i += (int)n;
        }
    }
    static ReadOnlyMemory<byte>? Find(ReadOnlyMemory<byte> d, params string[] way)
    {
        foreach (var step in way)
        {
            var found = Each(d).Where(x => x.Name == step).Select(x => (ReadOnlyMemory<byte>?)x.Data).FirstOrDefault();
            if (found == null) return null;
            d = found.Value;
        }
        return d;
    }
    ReadOnlyMemory<byte>? Contents()
    {
        for (long at = 0; at + 8 <= file.Length;)
        {
            var h = Bytes(at, Math.Min(16, file.Length - at));
            long n = U32(h, 0), head = 8;
            if (n == 1) (n, head) = (U64(h, 8), 16); else if (n == 0) n = file.Length - at;
            if (n < head || n > file.Length - at) return null;
            if (Name(h, 4) == "moov") return n < 200_000_000 ? Bytes(at + head, n - head) : throw Broken;
            at += n;
        }
        return null;
    }

    /// The first track of a kind. Every count is checked against the space it needs, so a damaged table cannot ask for more memory than the file has.
    public Track? Take(string code)
    {
        if (Contents() is not { } moov) return null;
        foreach (var (name, trak) in Each(moov))
        {
            if (name != "trak" || Find(trak, "mdia", "minf", "stbl") is not { } table || Find(table, "stsd") is not { } kind || Name(kind, 12) != code) continue;
            (ReadOnlyMemory<byte> Data, int Count)? Rows(string box, int width) => Find(table, box) is { } d && U32(d, 4) is var n && 8 + n * width <= d.Length ? (d, (int)n) : null;
            if (Find(trak, "mdia", "mdhd") is not { Length: > 0 } head || Find(table, "stsz") is not { } size || Rows("stts", 8) is not { } time || Rows("stsc", 12) is not { Count: > 0 } runs) throw Broken;
            double scale = U32(head, head.Span[0] == 1 ? 20 : 12);
            long count = U32(size, 8), one = U32(size, 4);
            if (scale <= 0 || count is <= 0 or >= 50_000_000 || one <= 0 && 12 + 4 * count > size.Length || one > int.MaxValue) throw Broken;
            var chunks = Rows("stco", 4) is { } c ? Enumerable.Range(0, c.Count).Select(i => U32(c.Data, 8 + 4 * i)) : Rows("co64", 8) is { } big ? Enumerable.Range(0, big.Count).Select(i => U64(big.Data, 8 + 8 * i)) : [];
            int Size(int i) => (int)Math.Min(int.MaxValue, one > 0 ? one : U32(size, 12 + 4 * i));
            List<long> offsets = [];
            int run = 0, k = 0;
            foreach (var start in chunks)
            {
                while (run + 1 < runs.Count && U32(runs.Data, 8 + 12 * (run + 1)) <= k + 1) run++;
                var at = start;
                for (var i = U32(runs.Data, 12 + 12 * run); i > 0 && offsets.Count < count; i--) { offsets.Add(at); at += Size(offsets.Count - 1); }
                k++;
            }
            // An edit list says which moment of the track is the beginning of the film.
            double shift = 0;
            if (Find(trak, "edts", "elst") is { Length: > 0 } e && U32(e, 4) == 1) shift = Math.Max(0, e.Span[0] == 1 ? U64(e, 16) : (int)U32(e, 12));
            List<double> times = [];
            double now = 0;
            for (var i = 0; i < time.Count; i++)
            {
                double d = U32(time.Data, 12 + 8 * i);
                for (var n = U32(time.Data, 8 + 8 * i); n > 0 && times.Count < count; n--) { times.Add((now - shift) / scale); now += d; }
            }
            if (offsets.Count != count || times.Count != count) throw Broken;
            return new([.. offsets], [.. Enumerable.Range(0, (int)count).Select(Size)], [.. times]);
        }
        return null;
    }
    public void Dispose() => file.Dispose();
}

/// Messages in the way of Protocol Buffers.
sealed class Fields
{
    readonly List<(int Key, object Value)> all = [];
    public IEnumerable<ReadOnlyMemory<byte>> Every(int n) => all.Where(x => x.Key == n).Select(x => x.Value).OfType<ReadOnlyMemory<byte>>();

    public static Fields? Read(ReadOnlyMemory<byte> data)
    {
        var f = new Fields();
        var d = data.Span;
        var i = 0;
        static ulong? Number(ReadOnlySpan<byte> d, ref int i)
        {
            ulong v = 0;
            for (var s = 0; i < d.Length && s < 64; s += 7) { var c = d[i++]; v |= (ulong)(c & 127) << s; if (c < 128) return v; }
            return null;
        }
        while (i < d.Length)
        {
            if (Number(d, ref i) is not { } key || key >> 3 is 0 or >= 1 << 29) return null;
            var n = (int)(key >> 3);
            switch (key & 7)
            {
                case 0: if (Number(d, ref i) is not { } v) return null; f.all.Add((n, v)); break;
                case 1: if (d.Length - i < 8) return null; i += 8; break;
                case 2: if (Number(d, ref i) is not { } l || l > (ulong)(d.Length - i)) return null; f.all.Add((n, data.Slice(i, (int)l))); i += (int)l; break;
                case 5: if (d.Length - i < 4) return null; f.all.Add((n, BinaryPrimitives.ReadSingleLittleEndian(d[i..]))); i += 4; break;
                default: return null;
            }
        }
        return f;
    }
    object? Value(int n) => all.Find(x => x.Key == n).Value;
    public ReadOnlyMemory<byte>? Data(int n) => Value(n) as ReadOnlyMemory<byte>?;
    public Fields? Part(params int[] way) { var f = this; foreach (var n in way) f = f?.Data(n) is { } d ? Read(d) : null; return f; }
    public ulong? Number(int n) => Value(n) as ulong?;
    public double? Float(int n) => Value(n) is float v && float.IsFinite(v) ? v : null;
    /// A zero is not written down at all.
    public double Raw(int n) => Value(n) is float v ? v : 0;
}

/// Cameras of DJI that write "djmd": the layout is the same in the drones, air units and Action cameras, but not in the 360 ones.
/// Field numbers come from telemetry-parser by Adrian Ulrich Eddy and others (MIT or Apache 2.0).
static class Dji
{
    /// From the axes of the picture to the body of the camera: ahead, right, down.
    public static readonly Turn Mount = new(0.5, 0.5, 0.5, 0.5);

    public static Motion? Read(string path, double from, double to)
    {
        using var boxes = new Boxes(path);
        if (boxes.Take("djmd") is not { } track) return null;
        Fields? Sample(int i) => track.Sizes[i] < 4_000_000 ? Fields.Read(boxes.Bytes(track.Offsets[i], track.Sizes[i])) : null;
        var first = Sample(0);
        if (first?.Part(1) is not { } clip || first.Part(2, 3) is not { } stream) throw Boxes.Broken;
        var name = clip.Part(1)?.Data(1) is { } text ? Encoding.UTF8.GetString(text.Span).ToLowerInvariant() : "";
        if (name.Contains("oq101") || name.Contains("wa530")) return null;
        // When the camera steadies the picture itself, most models write neither the lens nor the movement. That is said here, so it is not taken for a file without data.
        if (clip.Part(9)?.Number(1) is > 0 && clip.Part(3)?.Data(1) == null) return new() { Lens = new(1, 0, 0, 0, 0, 1, 1), Frames = [], Times = [], Turns = [], Held = true };
        // Some models write only part of it. Without the lens there is nothing to work with.
        if (clip.Part(8)?.Float(1) is not { } f || clip.Part(3)?.Data(1) is not { } bend || stream.Number(1) is not (> 0 and < 20000 and var w) || stream.Number(2) is not (> 0 and < 20000 and var h)) return null;
        // The list is packed inside a message of its own.
        var k = Enumerable.Range(0, bend.Length / 4).Select(i => (double)BinaryPrimitives.ReadSingleLittleEndian(bend.Span[(4 * i)..])).ToArray();
        if (k.Length < 4 || k.Any(v => !(Math.Abs(v) < 10))) throw Boxes.Broken;
        double rate = clip.Part(10)?.Number(1) ?? 2000, readout = (clip.Part(4)?.Number(1) ?? 0) / 1e9;
        if (rate is < 50 or > 100000) throw Boxes.Broken;

        List<(double Shown, double Stamp, double Offset, List<Turn?> Turns)> packets = [];
        int bad = 0, seen = 0;
        for (var i = 0; i < track.Times.Length; i++)
        {
            if (track.Times[i] < from || track.Times[i] > to) continue;
            seen++;
            Fields? frame = null;
            // One spoiled frame is passed over, its neighbours fill the gap.
            try { frame = Sample(i)?.Part(3); } catch (Failure) { }
            if (frame?.Part(1)?.Number(2) is not { } stamp || frame.Part(3, 2) is not { } imu) { bad++; continue; }
            List<Turn?> turns = [.. imu.Every(3).Select(d =>
            {
                if (Fields.Read(d) is not { } q) return (Turn?)null;
                var v = new Turn(q.Raw(2), q.Raw(3), q.Raw(4), q.Raw(1));
                return Math.Abs(Math.Sqrt(v.Dot(v)) - 1) < 0.05 ? v.Unit * Mount : null;
            })];
            if (turns.Count == 0) { bad++; continue; }
            packets.Add((track.Times[i], stamp / 1e6, imu.Float(4) ?? 0, turns));
        }
        if (seen == 0) throw new Failure(Tr("W tym fragmencie nie ma danych z żyroskopu."));
        if (packets.Count == 0) return null;
        if (packets.Count < 2 || bad * 4 >= seen) throw Boxes.Broken;
        // A slow motion recording plays longer than it took.
        var paces = packets.Zip(packets.Skip(1)).Where(p => p.Second.Stamp > p.First.Stamp && p.Second.Shown > p.First.Shown).Select(p => (p.Second.Shown - p.First.Shown) / (p.Second.Stamp - p.First.Stamp)).Order().ToList();
        if (paces.Count == 0 || paces[paces.Count / 2] is not (>= 0.05 and <= 20 and var pace)) throw Boxes.Broken;
        var step = pace / rate;
        List<double> times = [];
        List<Turn> all = [];
        for (var i = 0; i < packets.Count; i++)
        {
            var p = packets[i];
            double start = p.Shown - p.Offset * step, gap = step;
            // Readings run evenly up to the first one of the next frame.
            if (i + 1 < packets.Count && packets[i + 1] is var n && (n.Shown - n.Offset * step - start) / p.Turns.Count is var g && Math.Abs(g - step) < step * 0.2) gap = g;
            for (var j = 0; j < p.Turns.Count; j++)
            {
                var t = start + j * gap;
                if (p.Turns[j] is not { } q || times.Count > 0 && !(t > times[^1])) continue;
                times.Add(t);
                all.Add(all.Count > 0 ? q.Near(all[^1]) : q);
            }
        }
        var m = new Motion
        {
            Lens = new(f, k[0], k[1], k[2], k[3], w, h), Readout = readout * pace, Frames = [.. packets.Select(p => p.Shown)], Times = [.. times], Turns = [.. all], Held = (clip.Part(9)?.Number(1) ?? 0) != 0
        };
        return m.Valid ? m : throw Boxes.Broken;
    }
}
