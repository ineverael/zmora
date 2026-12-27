using System.Runtime.InteropServices.WindowsRuntime;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using FFmpeg.AutoGen;
using Windows.Graphics.Imaging;

namespace Zmora.Rdzen;

/// A photo on the axis. It is copied once into a film that stands still, so everything that works on films works on it too.
/// The photo itself is only read.
public static partial class Still
{
    public const double Span = 600;         // the most one photo can last
    public const double Middle = 300;       // a clip begins here, so both of its edges can be pulled out
    public const double Length = 4;
    public static readonly double[] Lengths = [3, 4, 6, 10];
    public static readonly string[] Files = [".jpg", ".jpeg", ".png", ".heic", ".heif", ".webp", ".avif", ".tif", ".tiff", ".bmp", ".gif"];
    const double Longest = 4096, Pixels = 8_800_000;
    const long Room = 125_000_000;

    [GeneratedRegex(@"(?<=.)\.zdjecie-[0-9a-f]{8}(-[0-9]+)?\.mov$")] private static partial Regex Mark();
    public static bool Made(string path) => Mark().IsMatch(path[(path.LastIndexOfAny(['/', '\\']) + 1)..]);
    /// What the user reads in place of the name of the made file.
    public static string Name(string file) => Mark().Replace(file, "");
    public static bool Photo(string path) => Files.Contains(Path.GetExtension(path).ToLowerInvariant());
    public static (int Width, int Height) Size(double w, double h)
    {
        var k = Math.Min(1, Math.Min(Longest / Math.Max(w, h), Math.Sqrt(Pixels / (w * h))));
        return (Math.Max(2, (int)(w * k / 2) * 2), Math.Max(2, (int)(h * k / 2) * 2));
    }
    /// The part of a source that goes to the axis when nobody has chosen another.
    public static (double From, double To) Range(Media m) => m.Still ? (Math.Max(0, Math.Min(Middle, m.Duration - Length)), Math.Min(m.Duration, Middle + Length)) : (0, m.Duration);

    /// Live Photos: a photo with a film of the same name beside it, about three seconds long.
    public static List<(string Photo, string Film)> Living(IEnumerable<string> paths, Func<string, bool> brief) =>
        [.. paths.Where(p => Path.GetExtension(p).ToLowerInvariant() is ".heic" or ".jpg" or ".jpeg").DistinctBy(p => Path.ChangeExtension(p, null), StringComparer.OrdinalIgnoreCase).Select(p => (p, Path.ChangeExtension(p, ".mov"))).Where(p => brief(p.Item2))];
    /// One of the two goes to the library, never both.
    public static string[] Settle(IEnumerable<string> paths, IReadOnlyList<(string Photo, string Film)> pairs, bool films)
    {
        string Turn(string p) => pairs.FirstOrDefault(x => new[] { x.Photo, x.Film }.Contains(p, StringComparer.OrdinalIgnoreCase)) is { Photo: not null } x ? films ? x.Film : x.Photo : p;
        return [.. paths.Select(Turn).Distinct(StringComparer.OrdinalIgnoreCase)];
    }

    /// Gives the path of the film. The same photo is made only once.
    public static string Make(string photo, string folder, long? free = null)
    {
        var name = Path.GetFileName(photo);
        byte[] data;
        try { data = File.ReadAllBytes(photo); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { throw new Failure(Tr($"Nie można odczytać zdjęcia {name}.")); }
        var tag = Convert.ToHexStringLower(SHA256.HashData(data))[..8];
        var title = Path.GetFileNameWithoutExtension(photo) is var n && n.Length > 80 ? n[..80] : n;
        var target = Path.Combine(folder, $"{(title == "" || title.StartsWith('.') ? Tr("zdjęcie") : title)}.zdjecie-{tag}.mov");
        if (File.Exists(target)) return target;
        var (pixels, w, h) = Read(data, name).GetAwaiter().GetResult();
        return Keep(pixels, w, h, target, free);
    }

    /// One picture of a film as a photo. Its place in the name keeps pictures of one film apart.
    public static string Freeze(Media film, double t, string folder)
    {
        var tag = Convert.ToHexStringLower(SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(FormattableString.Invariant($"{Zyroskop.Stamp(film.Path)}|{t:0.00}"))))[..8];
        var title = Path.GetFileNameWithoutExtension(film.Name);
        var target = Path.Combine(folder, $"{(title.Length > 80 ? title[..80] : title)}.zdjecie-{tag}.mov");
        if (File.Exists(target)) return target;
        var (w, h) = Size(film.Width, film.Height);
        using var karta = new Karta();
        using var reader = new Nagranie(karta, film.Path);
        var g = new Grader(new(), film.Transfer);
        using var cube = g.Empty ? null : karta.Cube(g.Cube());
        reader.Seek(t);
        using var picture = reader.Next() ?? throw new Failure(Tr("Nie udało się zatrzymać filmu."));
        return Keep(Miniatury.Read(karta, w, h, view => karta.Draw(picture, film, cube, view, w, h)), w, h, target, null);
    }

    static string Keep(byte[] pixels, int w, int h, string target, long? free)
    {
        var folder = Path.GetDirectoryName(target)!;
        Directory.CreateDirectory(folder);
        if (free is { } f ? f < Room : Path.GetPathRoot(Path.GetFullPath(folder)) is { Length: 3 } root && new DriveInfo(root).AvailableFreeSpace < Room) throw new Failure(Tr("Za mało miejsca na dysku, żeby dodać zdjęcie."));
        var work = Path.Combine(folder, $"niepelne-{Guid.NewGuid()}.mov");
        try
        {
            Write(pixels, w, h, work);
            File.Move(work, target, true);
            return target;
        }
        finally { File.Delete(work); }
    }

    /// Turned the way it was taken, in sRGB, and made smaller already while reading. What is transparent becomes black.
    static async Task<(byte[] Bgra, int Width, int Height)> Read(byte[] data, string name)
    {
        try
        {
            using var stream = new MemoryStream(data).AsRandomAccessStream();
            var photo = await BitmapDecoder.CreateAsync(stream);
            if (Math.Min(photo.PixelWidth, photo.PixelHeight) < 64) throw new Failure(Tr($"To zdjęcie jest za małe: {name}."));
            var (w, h) = Size(photo.PixelWidth, photo.PixelHeight);
            // The size is that of the picture before it is turned.
            var small = new BitmapTransform { ScaledWidth = (uint)w, ScaledHeight = (uint)h, InterpolationMode = BitmapInterpolationMode.Fant };
            var pixels = await photo.GetPixelDataAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied, small, ExifOrientationMode.RespectExifOrientation, ColorManagementMode.ColorManageToSRgb);
            return photo.OrientedPixelWidth == photo.PixelWidth ? (pixels.DetachPixelData(), w, h) : (pixels.DetachPixelData(), h, w);
        }
        // Windows tells of a broken picture and of a missing codec with errors of many kinds.
        catch (Exception e) when (e is not Failure)
        {
            throw new Failure(Path.GetExtension(name).ToLowerInvariant() is ".heic" or ".heif" or ".avif"
                ? Tr($"Windows nie umie otworzyć zdjęcia {name}. Zainstaluj ze sklepu Microsoft Store „Rozszerzenia obrazów HEIF” i „Rozszerzenia wideo HEVC” albo zapisz zdjęcie jako JPG.")
                : Tr($"Zmora nie zna tego formatu zdjęcia: {name}."));
        }
    }

    /// Two equal frames, far apart. One frame alone would make a film shorter than a blink.
    static unsafe void Write(byte[] bgra, int w, int h, string path)
    {
        var bad = Tr("Nie można zapisać zdjęcia jako ujęcia.");
        System.Runtime.CompilerServices.RuntimeHelpers.RunClassConstructor(typeof(Karta).TypeHandle);
        AVFormatContext* file = null;
        AVCodecContext* codec = null;
        SwsContext* sws = null;
        AVFrame* from = ffmpeg.av_frame_alloc(), to = ffmpeg.av_frame_alloc();
        var packet = ffmpeg.av_packet_alloc();
        try
        {
            Av.Check(ffmpeg.avformat_alloc_output_context2(&file, null, "mov", path), bad);
            var found = ffmpeg.avcodec_find_encoder_by_name("prores_ks");
            codec = ffmpeg.avcodec_alloc_context3(found);
            (codec->width, codec->height) = (w, h);
            codec->time_base = new() { num = 1, den = 600 };
            codec->pix_fmt = AVPixelFormat.AV_PIX_FMT_YUV422P10LE;
            codec->color_range = AVColorRange.AVCOL_RANGE_MPEG;
            codec->colorspace = AVColorSpace.AVCOL_SPC_BT709;
            codec->color_primaries = AVColorPrimaries.AVCOL_PRI_BT709;
            codec->color_trc = AVColorTransferCharacteristic.AVCOL_TRC_BT709;
            codec->flags |= ffmpeg.AV_CODEC_FLAG_GLOBAL_HEADER;
            AVDictionary* options = null;
            ffmpeg.av_dict_set(&options, "profile", "hq", 0);
            var code = ffmpeg.avcodec_open2(codec, found, &options);
            ffmpeg.av_dict_free(&options);
            Av.Check(code, bad);
            var s = ffmpeg.avformat_new_stream(file, null);
            s->time_base = codec->time_base;
            Av.Check(ffmpeg.avcodec_parameters_from_context(s->codecpar, codec), bad);
            Av.Check(ffmpeg.avio_open(&file->pb, path, ffmpeg.AVIO_FLAG_WRITE), bad);
            Av.Check(ffmpeg.avformat_write_header(file, null), bad);

            (from->width, from->height, from->format) = (w, h, (int)AVPixelFormat.AV_PIX_FMT_BGRA);
            (to->width, to->height, to->format) = (w, h, (int)codec->pix_fmt);
            Av.Check(ffmpeg.av_frame_get_buffer(from, 0), bad);
            Av.Check(ffmpeg.av_frame_get_buffer(to, 0), bad);
            for (var y = 0; y < h; y++) System.Runtime.InteropServices.Marshal.Copy(bgra, y * w * 4, (nint)(from->data[0] + y * from->linesize[0]), w * 4);
            sws = ffmpeg.sws_getContext(w, h, AVPixelFormat.AV_PIX_FMT_BGR0, w, h, codec->pix_fmt, (int)(SwsFlags.SWS_BICUBIC | SwsFlags.SWS_ACCURATE_RND | SwsFlags.SWS_FULL_CHR_H_INP), null, null, null);
            var table = *(int_array4*)ffmpeg.sws_getCoefficients(ffmpeg.SWS_CS_ITU709);
            Av.Check(ffmpeg.sws_setColorspaceDetails(sws, table, 1, table, 0, 0, 1 << 16, 1 << 16), bad);
            Av.Check(ffmpeg.sws_scale(sws, from->data.ToArray(), from->linesize.ToArray(), 0, h, to->data.ToArray(), to->linesize.ToArray()), bad);
            to->color_range = codec->color_range;
            to->colorspace = codec->colorspace;
            foreach (var t in new double?[] { 0, Middle, null })
            {
                if (t is { } x) to->pts = (long)(x * 600);
                Av.Check(ffmpeg.avcodec_send_frame(codec, t == null ? null : to), bad);
                while ((code = ffmpeg.avcodec_receive_packet(codec, packet)) >= 0)
                {
                    packet->duration = (long)((Span - Middle) * 600);
                    ffmpeg.av_packet_rescale_ts(packet, codec->time_base, s->time_base);
                    packet->stream_index = 0;
                    Av.Check(ffmpeg.av_interleaved_write_frame(file, packet), bad);
                }
                if (code != ffmpeg.AVERROR(ffmpeg.EAGAIN) && code != ffmpeg.AVERROR_EOF) Av.Check(code, bad);
            }
            Av.Check(ffmpeg.av_write_trailer(file), bad);
        }
        finally
        {
            ffmpeg.sws_free_context(&sws);
            ffmpeg.av_packet_free(&packet);
            ffmpeg.av_frame_free(&from);
            ffmpeg.av_frame_free(&to);
            ffmpeg.avcodec_free_context(&codec);
            if (file != null)
            {
                if (file->pb != null) ffmpeg.avio_closep(&file->pb);
                ffmpeg.avformat_free_context(file);
            }
        }
    }
}

public sealed partial record Montage
{
    /// How long a photo stays on the screen. Later clips follow.
    public Montage ShowStill(Guid id, double seconds)
    {
        if (Index(id) is >= 0 and var i) return Shorten(i, false, seconds - Clips[i].Length, false);
        return Layers.FirstOrDefault(l => l.Clip.Id == id) is { } l ? TrimLayer(l.Id, false, seconds - l.Clip.Length) : this;
    }
}
