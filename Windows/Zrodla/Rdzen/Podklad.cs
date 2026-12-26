using System.Security.Cryptography;
using System.Text;
using FFmpeg.AutoGen;

namespace Zmora.Rdzen;

/// Something that has to be worked out into a file of its own before a clip looks as it should.
abstract record Need(Media Media)
{
    public abstract string Stage { get; }
    /// Where the file is going to be.
    public abstract string Target { get; }
    /// The finished file, when there is one.
    public abstract string? Find();
    /// rest: called between pictures. It may wait, or throw when the file is no longer wanted.
    public abstract void Make(CancellationToken stop, Action<double>? progress = null, Action? rest = null);
}

/// Files made from recordings. They keep the times of the recording, so cuts need no correction, and only stand in for it: the project never names them.
static class Podklad
{
    /// They are large and easy to make again, so they do not travel with the user's settings.
    public static readonly string Usual = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Zmora", "Pomocnicze");
    public static string Folder { get; set; } = Usual;
    /// For tests of a full disk.
    internal static long? Room { get; set; }

    public static string Short(string s) => Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(s)))[..24];
    public static bool Made(string path) => string.Equals(Path.GetDirectoryName(path), Folder, StringComparison.OrdinalIgnoreCase);
    public static IEnumerable<string> Files(string start) => Directory.Exists(Folder) ? Directory.EnumerateFiles(Folder, start + "*.mov") : [];
    public static long Free(string? folder = null) => Room ?? (Path.GetPathRoot(Path.GetFullPath(folder ?? Folder)) is { Length: 3 } root ? new DriveInfo(root).AvailableFreeSpace : long.MaxValue);

    /// What a piece is read from. Files good only for the preview are taken when asked for.
    public static Piece Read(Montage m, Piece p, bool preview)
    {
        var c = p.Clip;
        if (preview && Erased.Hidden && c.Erased.Count > 0) return p;
        var clean = Erased.Clean(m, c);
        if (Dense.Of(m, c) is { } more && more.Best() is { } best) p = p with { File = more.Media with { Path = best.Path, Fps = c.Media.Fps * best.Times } };
        else if (c.Erased.Count > 0 && clean != null) p = p with { File = clean };
        else if (preview && Proxy.On && Proxy.Best(c.Media) is { } small) p = p with { File = c.Media with { Path = small, Start = 0 } };
        if (preview && Quiet.Of(m, c) is { } calm && calm.Find() is { } still) p = p with { File = p.File with { Path = still, Start = 0 }, Calm = true };
        return p;
    }

    public static IEnumerable<Clip> Seen(Montage m) => m.Clips.Concat(m.Layers.Where(l => !l.Sound).Select(l => l.Clip)).Where(c => !c.Media.Missing);
    /// What the finished film still waits for. A slowed clip asks for its frames only when its objects are gone.
    public static List<Need> Missing(Montage m) => [.. Seen(m).SelectMany(c => new Need?[] { Erased.Of(m, c), Dense.Of(m, c) }).OfType<Need>().Where(n => n.Find() == null).DistinctBy(n => n.Target)];

    /// Reads a recording from one moment to another and writes a film without sound, first aside, so a break leaves nothing.
    /// rate: bits for one picture. small, broken: what is said about a full disk before and during the work. draw: gets every picture and the one before it.
    public static unsafe void Write(Media film, string target, double from, double to, long bytes, string small, string broken, Func<Picture, Koder.Wish> wish, Action<Karta, Koder, Picture, Picture?> draw, CancellationToken stop, Action<double>? progress, Action? rest)
    {
        if (Free() < bytes + 1_000_000_000) throw new Failure(small);
        Directory.CreateDirectory(Folder);
        var partial = Path.Combine(Folder, $"niepelne-{Guid.NewGuid():N}.mov");
        AVFormatContext* file = null;
        Koder? koder = null;
        Picture? before = null;
        double first = 0, last = double.NegativeInfinity;
        try
        {
            using (var karta = new Karta())
            using (var source = new Nagranie(karta, film))
            {
                try
                {
                    source.Seek(from);
                    var count = 0;
                    while (source.Next() is { } p)
                    {
                        if (p.Source <= last) { p.Dispose(); continue; }
                        if (p.Source > to + 0.0005) { p.Dispose(); break; }
                        stop.ThrowIfCancellationRequested();
                        rest?.Invoke();
                        if (koder == null)
                        {
                            Av.Check(ffmpeg.avformat_alloc_output_context2(&file, null, null, partial), Tr("Nie można utworzyć pliku."));
                            koder = new(karta, file, wish(p));
                            Av.Check(ffmpeg.avio_open(&file->pb, partial, ffmpeg.AVIO_FLAG_WRITE), Tr("Nie można zapisać pliku pomocniczego."));
                            AVDictionary* options = null;
                            // The film begins in the middle of its time, and that beginning is written in these units.
                            ffmpeg.av_dict_set(&options, "movie_timescale", $"{Unit}", 0);
                            var code = ffmpeg.avformat_write_header(file, &options);
                            ffmpeg.av_dict_free(&options);
                            Av.Check(code, Tr("Nie można zacząć zapisu."));
                            first = p.Source;
                        }
                        draw(karta, koder, p, before);
                        before?.Dispose();
                        (before, last) = (p, p.Source);
                        if (++count % 5 == 0) progress?.Invoke(Math.Clamp((last - from) / Math.Max(0.1, to - from), 0, 0.99));
                        if (count % 300 == 0 && Free() < 500_000_000) throw new Failure(broken);
                    }
                    if (koder == null || last < Math.Min(to, film.Duration) - 0.15) throw new Failure(Tr("Nie można odczytać filmu do końca."));
                    koder.End();
                    Av.Check(ffmpeg.av_write_trailer(file), Tr("Nie można dokończyć pliku."));
                }
                finally
                {
                    before?.Dispose();
                    koder?.Dispose();
                    if (file != null)
                    {
                        if (file->pb != null) ffmpeg.avio_closep(&file->pb);
                        ffmpeg.avformat_free_context(file);
                    }
                }
            }
            if (Nagranie.Probe(partial) is var back && Math.Abs(back.Start - first) > 0.002) throw new Failure(Tr("Plik pomocniczy zapisał się niepełny. Spróbuj ponownie."));
            stop.ThrowIfCancellationRequested();
            try { File.Move(partial, target, true); }
            // Somebody else has just made the same one and already reads it.
            catch (IOException) when (File.Exists(target)) { }
            progress?.Invoke(1);
        }
        finally { File.Delete(partial); }
    }

    /// Times in these files are counted in this part of a second.
    public const int Unit = 90000;
    public static long At(double t) => (long)Math.Round(t * Unit);
    /// Bits for one picture. They are measured as if there were 60 a second, because encoders refuse to hear about 480.
    public static Koder.Wish Wish(int w, int h, bool ten, double bits, Codes codes, Transfer transfer) =>
        new(w, h, true, ten, (long)(bits * 60), 60, new() { num = 1, den = Unit }, transfer, codes.Space, codes.Full, true);
}
