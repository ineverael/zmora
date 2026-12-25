using FFmpeg.AutoGen;
using Vortice.Direct3D11;
using Vortice.DXGI;
using ID3D11Texture2D = Vortice.Direct3D11.ID3D11Texture2D;

namespace Zmora.Rdzen;

/// What the finished file is: Rec.709 SDR. HEVC is always written in 10 bits here.
public sealed record Delivery(bool Large, bool Hevc)
{
    /// Bits a second, the ordinary quality of Zmora for Mac.
    public long Rate(int fps) => (long)((Hevc ? (Large ? 40 : 14) : (Large ? 50 : 20)) * (fps > 30 ? 1.5 : 1) * 1_000_000);
    public const int Sound = 256_000;
    public long Bytes(double seconds, int fps) => (long)((Rate(fps) + Sound) * seconds / 8);
}

/// Writes the montage to a file on a card of its own, so the preview keeps working.
public sealed unsafe class Eksport : IDisposable
{
    const long Reserve = 500_000_000;

    /// Returns the name of the encoder that did the work.
    public static string Run(Montage montage, string path, Delivery d, Action<double>? progress = null, CancellationToken stop = default)
    {
        if (montage.Clips.Count == 0) throw new Failure("Najpierw dodaj film.");
        path = Path.GetFullPath(path);
        if (Path.GetExtension(path).ToLowerInvariant() is not (".mp4" or ".mov")) throw new Failure("Wybierz nazwę pliku MOV albo MP4.");
        if (montage.Clips.Concat(montage.Layers.Select(l => l.Clip)).Select(c => c.Media).Concat(montage.Library).Concat(montage.Music).Any(m => !m.Missing && string.Equals(Path.GetFullPath(m.Path), path, StringComparison.OrdinalIgnoreCase)))
            throw new Failure("To oryginalny plik z projektu. Wybierz inną nazwę eksportu.");
        var folder = Path.GetDirectoryName(path)!;
        var need = d.Bytes(montage.Length, montage.Fps) + Reserve;
        // A network folder has no drive letter, so its free space is not known.
        if (Path.GetPathRoot(path) is { Length: 3 } root && new DriveInfo(root).AvailableFreeSpace < need)
            throw new Failure($"Za mało miejsca na dysku. Potrzeba około {need / 1e9:0.0} GB.");

        // Written aside, so a break leaves neither half a film nor a lost previous one.
        var work = Path.Combine(folder, $"niepelne-{Guid.NewGuid():N}{Path.GetExtension(path)}");
        try
        {
            Zyroskop.Prepare(montage, stop);
            string name;
            using (var e = new Eksport(montage, work, d)) { e.Write(progress, stop); name = e.encoder; }
            var back = Nagranie.Probe(work);
            if (Math.Abs(back.Duration - montage.Length) > 0.1 || (back.Width, back.Height) != montage.Size(d.Large)) throw new Failure("Zapisany plik jest niepełny. Spróbuj ponownie.");
            File.Move(work, path, true);
            progress?.Invoke(1);
            return name;
        }
        finally { File.Delete(work); }
    }

    /// For tests of the way without a card's encoder.
    internal static bool ProcessorOnly { get; set; }

    readonly Montage montage;
    readonly Karta karta = new();
    readonly int width, height, fps;
    readonly bool ten;
    string encoder = "";
    AVFormatContext* file;
    AVCodecContext* video, sound;
    AVStream* videoStream, soundStream;
    AVBufferRef* pool;
    AVPacket* packet = ffmpeg.av_packet_alloc();
    SwsContext* sws;
    readonly List<IDisposable> kept = [];

    Eksport(Montage m, string path, Delivery d)
    {
        montage = m;
        (width, height) = m.Size(d.Large);
        fps = m.Fps;
        ten = d.Hevc;
        try
        {
            fixed (AVFormatContext** f = &file) Av.Check(ffmpeg.avformat_alloc_output_context2(f, null, null, path), "Nie można utworzyć pliku.");
            OpenVideo(d);
            OpenSound();
            Av.Check(ffmpeg.avio_open(&file->pb, path, ffmpeg.AVIO_FLAG_WRITE), "Nie można zapisać w tym folderze.");
            AVDictionary* options = null;
            ffmpeg.av_dict_set(&options, "movflags", "+faststart", 0);
            var code = ffmpeg.avformat_write_header(file, &options);
            ffmpeg.av_dict_free(&options);
            Av.Check(code, "Nie można zacząć zapisu.");
        }
        catch { Dispose(); throw; }
    }

    void OpenVideo(Delivery d)
    {
        var codec = d.Hevc ? "hevc" : "h264";
        // shortcut: Intel cards export on the processor. Add h264_qsv and hevc_qsv when someone needs them.
        string[] names = (ProcessorOnly ? 0 : karta.Vendor) switch
        {
            0x10DE => [codec + "_nvenc", d.Hevc ? "libx265" : "libx264"],
            0x1002 => [codec + "_amf", d.Hevc ? "libx265" : "libx264"],
            _ => [d.Hevc ? "libx265" : "libx264"]
        };
        var last = 0;
        foreach (var name in names)
        {
            var found = ffmpeg.avcodec_find_encoder_by_name(name);
            if (found == null) continue;
            var card = !name.StartsWith("lib");
            var c = ffmpeg.avcodec_alloc_context3(found);
            c->width = width;
            c->height = height;
            c->time_base = new() { num = 1, den = fps };
            c->framerate = new() { num = fps, den = 1 };
            c->sample_aspect_ratio = new() { num = 1, den = 1 };
            c->bit_rate = d.Rate(fps);
            c->rc_max_rate = d.Rate(fps) * 3 / 2;
            c->rc_buffer_size = (int)Math.Min(int.MaxValue, d.Rate(fps) * 2);
            c->gop_size = fps;
            c->color_range = AVColorRange.AVCOL_RANGE_MPEG;
            c->colorspace = AVColorSpace.AVCOL_SPC_BT709;
            c->color_primaries = AVColorPrimaries.AVCOL_PRI_BT709;
            c->color_trc = AVColorTransferCharacteristic.AVCOL_TRC_BT709;
            c->chroma_sample_location = AVChromaLocation.AVCHROMA_LOC_LEFT;
            if ((file->oformat->flags & ffmpeg.AVFMT_GLOBALHEADER) != 0) c->flags |= ffmpeg.AV_CODEC_FLAG_GLOBAL_HEADER;
            // Apple players open HEVC only under this name.
            if (d.Hevc) c->codec_tag = 'h' | 'v' << 8 | 'c' << 16 | '1' << 24;
            if (card)
            {
                if (pool == null) pool = Pool();
                c->pix_fmt = AVPixelFormat.AV_PIX_FMT_D3D11;
                c->hw_frames_ctx = ffmpeg.av_buffer_ref(pool);
            }
            else c->pix_fmt = ten ? AVPixelFormat.AV_PIX_FMT_YUV420P10LE : AVPixelFormat.AV_PIX_FMT_YUV420P;
            last = ffmpeg.avcodec_open2(c, found, null);
            if (last < 0) { ffmpeg.avcodec_free_context(&c); continue; }
            video = c;
            encoder = name;
            videoStream = Stream(c);
            videoStream->avg_frame_rate = c->framerate;
            return;
        }
        Av.Check(last < 0 ? last : ffmpeg.AVERROR_ENCODER_NOT_FOUND, "Nie można uruchomić kodera obrazu.");
    }

    AVBufferRef* Pool()
    {
        var p = ffmpeg.av_hwframe_ctx_alloc(karta.Hardware);
        var f = (AVHWFramesContext*)p->data;
        f->format = AVPixelFormat.AV_PIX_FMT_D3D11;
        f->sw_format = ten ? AVPixelFormat.AV_PIX_FMT_P010LE : AVPixelFormat.AV_PIX_FMT_NV12;
        f->width = width;
        f->height = height;
        ((AVD3D11VAFramesContext*)f->hwctx)->BindFlags = (uint)BindFlags.RenderTarget;
        var code = ffmpeg.av_hwframe_ctx_init(p);
        if (code < 0) { ffmpeg.av_buffer_unref(&p); Av.Check(code, "Karta graficzna nie przyjęła eksportu."); }
        return p;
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
        Av.Check(ffmpeg.avcodec_open2(sound, found, null), "Nie można uruchomić kodera dźwięku.");
        soundStream = Stream(sound);
    }

    AVStream* Stream(AVCodecContext* c)
    {
        var s = ffmpeg.avformat_new_stream(file, null);
        s->time_base = c->time_base;
        Av.Check(ffmpeg.avcodec_parameters_from_context(s->codecpar, c), "Nie można opisać pliku.");
        return s;
    }

    void Write(Action<double>? progress, CancellationToken stop)
    {
        // The picture is drawn in half floats, exactly as in the preview, and only then turned into numbers for the encoder.
        var drawn = Keep(karta.Device.CreateTexture2D(new Texture2DDescription(Format.R16G16B16A16_Float, (uint)width, (uint)height, 1, 1, BindFlags.RenderTarget | BindFlags.ShaderResource)));
        var target = Keep(karta.Device.CreateRenderTargetView(drawn));
        var view = Keep(karta.Device.CreateShaderResourceView(drawn));
        var coded = Keep(karta.Take(width, height, ten));
        ID3D11RenderTargetView Plane(Format f) => Keep(karta.Device.CreateRenderTargetView(coded.Texture, new RenderTargetViewDescription(coded.Texture, RenderTargetViewDimension.Texture2D, f)));
        var luma = Plane(ten ? Format.R16_UNorm : Format.R8_UNorm);
        var chroma = Plane(ten ? Format.R16G16_UNorm : Format.R8G8_UNorm);

        using var mix = new Miks(montage, 0, true);
        using var show = new Pokaz(karta, true);
        var frames = Math.Max(1, (long)Math.Round(montage.Length * fps));
        var samples = (long)Math.Round(frames * (double)Sciezka.Rate / fps);
        long given = 0;
        List<Tor> tracks = [];
        try
        {
            foreach (var pieces in Piece.Tracks(montage))
            {
                tracks.Add(new(karta, fps));
                tracks[^1].Reel.Seek(pieces, fps, 0);
            }
            for (long n = 0; n < frames; n++)
            {
                stop.ThrowIfCancellationRequested();
                var t = (double)n / fps;
                foreach (var x in tracks)
                {
                    // Far enough for the motion blur of this frame.
                    while (!x.Finished && (x.Queue.Count == 0 || x.Tail <= t + 1.0 / fps + 0.002)) x.Add(x.Reel.Next());
                    x.Advance(t);
                }
                show.Draw(montage, t, c => Tor.Find(tracks, c, t, fps), target, width, height);
                karta.Encode(view, luma, chroma, width, height, ten);
                SendPicture(coded, n);
                var due = Math.Min(samples, (n + 1) * Sciezka.Rate / fps);
                while (given < due) given += SendSound(mix, given, samples);
                if (n % 10 == 0) progress?.Invoke(0.99 * n / frames);
            }
            Send(video, videoStream, null);
            Send(sound, soundStream, null);
            Av.Check(ffmpeg.av_write_trailer(file), "Nie można dokończyć pliku.");
        }
        finally { tracks.ForEach(x => x.Dispose()); }
    }

    T Keep<T>(T item) where T : IDisposable { kept.Add(item); return item; }

    void SendPicture(Picture coded, long n)
    {
        var f = ffmpeg.av_frame_alloc();
        try
        {
            if (video->hw_frames_ctx != null)
            {
                Av.Check(ffmpeg.av_hwframe_get_buffer(pool, f, 0), "Brakuje pamięci karty graficznej.");
                var to = new ID3D11Texture2D((nint)f->data[0]);     // borrowed
                karta.Context.CopySubresourceRegion(to, (uint)(nint)f->data[1], 0, 0, 0, coded.Texture, 0);
            }
            else Download(coded, f);
            f->pts = n;
            f->color_range = video->color_range;
            f->colorspace = video->colorspace;
            f->color_primaries = video->color_primaries;
            f->color_trc = video->color_trc;
            Send(video, videoStream, f);
        }
        finally { ffmpeg.av_frame_free(&f); }
    }

    ID3D11Texture2D? staging;
    /// For an encoder that works on the processor.
    void Download(Picture coded, AVFrame* to)
    {
        var d = coded.Texture.Description;
        staging ??= Keep(karta.Device.CreateTexture2D(new Texture2DDescription(d.Format, d.Width, d.Height, 1, 1, BindFlags.None, ResourceUsage.Staging, CpuAccessFlags.Read)));
        karta.Context.CopyResource(staging, coded.Texture);
        if (sws == null)
            sws = ffmpeg.sws_getContext(width, height, ten ? AVPixelFormat.AV_PIX_FMT_P010LE : AVPixelFormat.AV_PIX_FMT_NV12, width, height, video->pix_fmt, (int)SwsFlags.SWS_POINT, null, null, null);
        to->format = (int)video->pix_fmt;
        to->width = width;
        to->height = height;
        Av.Check(ffmpeg.av_frame_get_buffer(to, 0), "Brakuje pamięci.");
        var map = karta.Context.Map(staging, 0, MapMode.Read);
        var data = new byte*[] { (byte*)map.DataPointer, (byte*)map.DataPointer + map.RowPitch * height, null, null };
        ffmpeg.sws_scale(sws, data, [(int)map.RowPitch, (int)map.RowPitch, 0, 0], 0, height, to->data.ToArray(), to->linesize.ToArray());
        karta.Context.Unmap(staging, 0);
    }

    int SendSound(Miks mix, long at, long samples)
    {
        var n = (int)Math.Min(sound->frame_size, samples - at);
        Span<float> both = stackalloc float[n * 2];
        mix.Read(both);
        var f = ffmpeg.av_frame_alloc();
        try
        {
            f->format = (int)sound->sample_fmt;
            f->nb_samples = n;
            f->sample_rate = Sciezka.Rate;
            ffmpeg.av_channel_layout_copy(&f->ch_layout, &sound->ch_layout);
            Av.Check(ffmpeg.av_frame_get_buffer(f, 0), "Brakuje pamięci.");
            float* l = (float*)f->data[0], r = (float*)f->data[1];
            for (var i = 0; i < n; i++) { l[i] = both[2 * i]; r[i] = both[2 * i + 1]; }
            f->pts = at;
            Send(sound, soundStream, f);
        }
        finally { ffmpeg.av_frame_free(&f); }
        return n;
    }

    /// Nothing as a frame means the end.
    void Send(AVCodecContext* c, AVStream* s, AVFrame* f)
    {
        Av.Check(ffmpeg.avcodec_send_frame(c, f), "Koder odrzucił klatkę.");
        while (true)
        {
            var code = ffmpeg.avcodec_receive_packet(c, packet);
            if (code == ffmpeg.AVERROR(ffmpeg.EAGAIN) || code == ffmpeg.AVERROR_EOF) return;
            Av.Check(code, "Koder przerwał pracę.");
            if (packet->duration == 0 && c == video) packet->duration = 1;
            ffmpeg.av_packet_rescale_ts(packet, c->time_base, s->time_base);
            packet->stream_index = s->index;
            Av.Check(ffmpeg.av_interleaved_write_frame(file, packet), "Nie można zapisać filmu. Sprawdź miejsce na dysku.");
        }
    }

    public void Dispose()
    {
        kept.Reverse<IDisposable>().ToList().ForEach(k => k.Dispose());
        kept.Clear();
        fixed (AVCodecContext** p = &video) ffmpeg.avcodec_free_context(p);
        fixed (AVCodecContext** p = &sound) ffmpeg.avcodec_free_context(p);
        fixed (AVBufferRef** p = &pool) ffmpeg.av_buffer_unref(p);
        fixed (AVPacket** p = &packet) ffmpeg.av_packet_free(p);
        fixed (SwsContext** p = &sws) ffmpeg.sws_free_context(p);
        if (file != null)
        {
            if (file->pb != null) ffmpeg.avio_closep(&file->pb);
            ffmpeg.avformat_free_context(file);
            file = null;
        }
        karta.Dispose();
    }
}
