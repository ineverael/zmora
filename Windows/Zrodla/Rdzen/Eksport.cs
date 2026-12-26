using FFmpeg.AutoGen;
using Vortice.Direct3D11;
using Vortice.DXGI;
using ID3D11Texture2D = Vortice.Direct3D11.ID3D11Texture2D;

namespace Zmora.Rdzen;

public enum Quality { Normal, High, Top }
public enum Preset { Film, Instagram, Four, Own }

/// What the finished file is: Rec.709 SDR, or HLG when the user wants HDR. The rules are those of Eksport.swift.
public sealed record Delivery(bool Large, bool Hevc)
{
    public Preset Preset { get; init; } = Preset.Own;
    public Quality Quality { get; init; }
    /// 10 bits, HEVC only.
    public bool Deep { get; init; }
    /// HLG, HEVC in 10 bits only.
    public bool Hdr { get; init; }
    public static Delivery Of(Preset p, bool even = true) => new(p == Preset.Four, p == Preset.Four) { Preset = p, Even = even };
    public bool Bright => Hdr && Hevc && Preset == Preset.Own;
    public bool Ten => Hevc && (Deep || Bright);
    /// The finished sound is as loud as Instagram and YouTube play it.
    public bool Even { get; init; } = true;
    /// Bits a second. YouTube asks for 8 Mb/s in 1080p and 35–45 in 4K, so nothing here is below that.
    /// Twice as many frames are more alike, so they need half as much more, not twice.
    public long Rate(Shape shape, int fps)
    {
        if (Preset == Preset.Instagram) return fps > 30 ? 24_000_000 : 18_000_000;
        var (w, h) = Montage.Size(shape);
        double full = Hevc ? (Large ? 40 : 14) : (Large ? 50 : 20), much = Quality switch { Quality.Top => 3, Quality.High => 1.8, _ => 1 };
        return (long)(Math.Min(Hevc ? 160 : 200, Math.Max(8, full * much * w * h / 2_073_600) * (fps > 30 ? 1.5 : 1)) * 1_000_000);
    }
    public const int Sound = 256_000;
    public long Bytes(Shape shape, double seconds, int fps) => (long)((Rate(shape, fps) + Sound) * seconds / 8);
    public string Text(Montage m) => m.Size(Large) is var (w, h) ? Tr($"{w} × {h}  •  {m.Fps} kl./s  •  {(Hevc ? "HEVC" : "H.264")}{(Ten ? Tr(" 10 bitów") : "")}  •  ok. {Rate(m.Shape, m.Fps) / 1_000_000} Mb/s  •  {(Bright ? "HDR (HLG)" : "SDR")}") : "";
}

/// Writes the montage to a file on a card of its own, so the preview keeps working.
public sealed unsafe class Eksport : IDisposable
{
    const long Reserve = 500_000_000;

    /// Returns the name of the encoder that did the work.
    public static string Run(Montage montage, string path, Delivery d, Action<double>? progress = null, CancellationToken stop = default, Action<string>? stage = null)
    {
        if (montage.Clips.Count == 0) throw new Failure(Tr("Najpierw dodaj film."));
        path = Path.GetFullPath(path);
        if (Path.GetExtension(path).ToLowerInvariant() is not (".mp4" or ".mov")) throw new Failure(Tr("Wybierz nazwę pliku MOV albo MP4."));
        if (montage.Clips.Concat(montage.Layers.Select(l => l.Clip)).Select(c => c.Media).Concat(montage.Library).Concat(montage.Music).Any(m => !m.Missing && string.Equals(Path.GetFullPath(m.Path), path, StringComparison.OrdinalIgnoreCase)))
            throw new Failure(Tr("To oryginalny plik z projektu. Wybierz inną nazwę eksportu."));
        var folder = Path.GetDirectoryName(path)!;
        // Whole frames, so the fragment starts and ends exactly on a picture.
        var all = Math.Max(1, (long)Math.Round(montage.Length * montage.Fps));
        long from = 0, to = all;
        if (montage.Part is { } part) (from, to) = ((long)Math.Round(part.From * montage.Fps), Math.Min(all, (long)Math.Round(part.To * montage.Fps)));
        if (to <= from) throw new Failure(Tr("Fragment do eksportu jest za krótki."));
        var length = (double)(to - from) / montage.Fps;
        var need = d.Bytes(montage.Shape, length, montage.Fps) + Reserve;
        // A network folder has no drive letter, so its free space is not known.
        if (Path.GetPathRoot(path) is { Length: 3 } root && new DriveInfo(root).AvailableFreeSpace < need)
            throw new Failure(Tr($"Za mało miejsca na dysku. Potrzeba około {need / 1e9:0.0} GB."));

        // Written aside, so a break leaves neither half a film nor a lost previous one.
        var work = Path.Combine(folder, $"niepelne-{Guid.NewGuid():N}{Path.GetExtension(path)}");
        try
        {
            Zyroskop.Prepare(montage, stop);
            HashSet<string> made = [];
            // One file may be what the next one waits for.
            while (Podklad.Missing(montage).FirstOrDefault() is { } wait)
            {
                if (!made.Add(wait.Target)) throw new Failure(Tr("Film zmienił się podczas przeliczania."));
                stage?.Invoke(wait.Stage);
                wait.Make(stop, progress);
            }
            stage?.Invoke("Zapisuję film");
            string name;
            using (var e = new Eksport(montage, work, d)) { e.Write(from, to, progress, stop); name = e.video!.Name; }
            var back = Nagranie.Probe(work);
            if (Math.Abs(back.Duration - length) > 0.1 || back.Transfer != (d.Bright ? Transfer.Hlg : Transfer.Sdr) || (back.Width, back.Height) != montage.Size(d.Large)) throw new Failure(Tr("Zapisany plik jest niepełny. Spróbuj ponownie."));
            File.Move(work, path, true);
            progress?.Invoke(1);
            return name;
        }
        finally { File.Delete(work); }
    }

    readonly Montage montage;
    readonly Karta karta = new();
    readonly int width, height, fps;
    readonly bool ten, even, hdr;
    Koder? video;
    AVFormatContext* file;
    AVCodecContext* sound;
    AVStream* soundStream;
    AVPacket* packet = ffmpeg.av_packet_alloc();
    readonly List<IDisposable> kept = [];

    Eksport(Montage m, string path, Delivery d)
    {
        montage = m;
        (width, height) = m.Size(d.Large);
        fps = m.Fps;
        (ten, even, hdr) = (d.Ten, d.Even, d.Bright);
        karta.Hdr = hdr;
        try
        {
            fixed (AVFormatContext** f = &file) Av.Check(ffmpeg.avformat_alloc_output_context2(f, null, null, path), Tr("Nie można utworzyć pliku."));
            video = new(karta, file, new(width, height, d.Hevc, ten, d.Rate(m.Shape, fps), fps, new() { num = 1, den = fps },
                hdr ? Transfer.Hlg : Transfer.Sdr, hdr ? AVColorSpace.AVCOL_SPC_BT2020_NCL : AVColorSpace.AVCOL_SPC_BT709));
            OpenSound();
            Av.Check(ffmpeg.avio_open(&file->pb, path, ffmpeg.AVIO_FLAG_WRITE), Tr("Nie można zapisać w tym folderze."));
            AVDictionary* options = null;
            ffmpeg.av_dict_set(&options, "movflags", "+faststart", 0);
            var code = ffmpeg.avformat_write_header(file, &options);
            ffmpeg.av_dict_free(&options);
            Av.Check(code, Tr("Nie można zacząć zapisu."));
        }
        catch { Dispose(); throw; }
    }

    void OpenSound()
    {
        var found = ffmpeg.avcodec_find_encoder(AVCodecID.AV_CODEC_ID_AAC);
        sound = ffmpeg.avcodec_alloc_context3(found);
        sound->sample_fmt = AVSampleFormat.AV_SAMPLE_FMT_FLTP;
        sound->sample_rate = Sciezka.Rate;
        sound->bit_rate = Delivery.Sound;
        sound->time_base = new() { num = 1, den = Sciezka.Rate };
        ffmpeg.av_channel_layout_default(&sound->ch_layout, 2);
        if ((file->oformat->flags & ffmpeg.AVFMT_GLOBALHEADER) != 0) sound->flags |= ffmpeg.AV_CODEC_FLAG_GLOBAL_HEADER;
        Av.Check(ffmpeg.avcodec_open2(sound, found, null), Tr("Nie można uruchomić kodera dźwięku."));
        soundStream = Koder.Stream(file, sound);
    }

    [System.Runtime.InteropServices.DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint state);

    /// from, to: frames of the montage.
    void Write(long from, long to, Action<double>? progress, CancellationToken stop)
    {
        // The picture is drawn in half floats, exactly as in the preview, and only then turned into numbers for the encoder.
        var drawn = Keep(karta.Device.CreateTexture2D(new Texture2DDescription(Format.R16G16B16A16_Float, (uint)width, (uint)height, 1, 1, BindFlags.RenderTarget | BindFlags.ShaderResource)));
        var target = Keep(karta.Device.CreateRenderTargetView(drawn));
        var view = Keep(karta.Device.CreateShaderResourceView(drawn));
        // The whole sound is heard once before, because one gain fits only a film that is known to its end.
        var evener = even ? Evener.Of(Loud.Hear(montage, (double)from / fps, (double)to / fps, stop)) : null;
        using var mix = new Miks(montage, (double)from / fps, true);
        using var show = new Pokaz(karta, true);
        var frames = to - from;
        var samples = (long)Math.Round(frames * (double)Sciezka.Rate / fps);
        long given = 0;
        List<Tor> tracks = [];
        try
        {
            foreach (var pieces in Piece.Tracks(montage))
            {
                tracks.Add(new(karta, fps));
                tracks[^1].Reel.Seek(pieces, fps, (double)from / fps);
            }
            for (long n = 0; n < frames; n++)
            {
                stop.ThrowIfCancellationRequested();
                var t = (double)(from + n) / fps;
                foreach (var x in tracks)
                {
                    // Far enough for the motion blur of this frame.
                    while (!x.Finished && (x.Queue.Count == 0 || x.Tail <= t + 1.0 / fps + 0.002)) x.Add(x.Reel.Next());
                    x.Advance(t);
                }
                show.Draw(montage, t, c => Tor.Find(tracks, c, t, fps), target, width, height);
                karta.Encode(view, video!.Luma, video.Chroma, width, height, ten);
                video.Send(n);
                var due = Math.Min(samples, (n + 1) * Sciezka.Rate / fps);
                while (given < due) given += SendSound(mix, evener, given, samples);
                // The computer does not fall asleep before the end.
                if (n % 10 == 0) SetThreadExecutionState(1);
                if (n % 10 == 0) progress?.Invoke(0.99 * n / frames);
            }
            video!.End();
            Koder.Send(file, sound, soundStream, packet, null);
            Av.Check(ffmpeg.av_write_trailer(file), Tr("Nie można dokończyć pliku."));
        }
        finally { tracks.ForEach(x => x.Dispose()); }
    }

    T Keep<T>(T item) where T : IDisposable { kept.Add(item); return item; }

    int SendSound(Miks mix, Evener? evener, long at, long samples)
    {
        var n = (int)Math.Min(sound->frame_size, samples - at);
        Span<float> both = stackalloc float[n * 2];
        mix.Read(both);
        evener?.Apply(both, at);
        var f = ffmpeg.av_frame_alloc();
        try
        {
            f->format = (int)sound->sample_fmt;
            f->nb_samples = n;
            f->sample_rate = Sciezka.Rate;
            ffmpeg.av_channel_layout_copy(&f->ch_layout, &sound->ch_layout);
            Av.Check(ffmpeg.av_frame_get_buffer(f, 0), Tr("Brakuje pamięci."));
            float* l = (float*)f->data[0], r = (float*)f->data[1];
            for (var i = 0; i < n; i++) { l[i] = both[2 * i]; r[i] = both[2 * i + 1]; }
            f->pts = at;
            Koder.Send(file, sound, soundStream, packet, f);
        }
        finally { ffmpeg.av_frame_free(&f); }
        return n;
    }

    public void Dispose()
    {
        kept.Reverse<IDisposable>().ToList().ForEach(k => k.Dispose());
        kept.Clear();
        video?.Dispose();
        fixed (AVCodecContext** p = &sound) ffmpeg.avcodec_free_context(p);
        fixed (AVPacket** p = &packet) ffmpeg.av_packet_free(p);
        if (file != null)
        {
            if (file->pb != null) ffmpeg.avio_closep(&file->pb);
            ffmpeg.avformat_free_context(file);
            file = null;
        }
        karta.Dispose();
    }
}
