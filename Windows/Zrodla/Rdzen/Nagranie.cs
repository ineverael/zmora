using System.Runtime.InteropServices;
using FFmpeg.AutoGen;
using Vortice.Direct3D11;
using Vortice.DXGI;
using Vortice.Mathematics;
using ID3D11Texture2D = Vortice.Direct3D11.ID3D11Texture2D;

namespace Zmora.Rdzen;

/// Pictures of one film, in order. The original file is only read.
public sealed unsafe class Nagranie : IDisposable
{
    public Media Media { get; }
    /// Frames that end before this moment are decoded but not given out.
    public double SkipUntil;
    public int Skipped { get; private set; }

    readonly Karta karta;
    readonly int stream;
    readonly AVRational unit;
    AVFormatContext* file;
    AVCodecContext* codec;
    AVPacket* packet = ffmpeg.av_packet_alloc();
    AVFrame* frame = ffmpeg.av_frame_alloc(), last = ffmpeg.av_frame_alloc(), plain = ffmpeg.av_frame_alloc();
    SwsContext* sws;
    ID3D11Texture2D? staging;
    bool ending, given;

    /// Reads what kind of film it is, without a graphics card.
    public static Media Probe(string path)
    {
        // The static constructor of Karta points FFmpeg at its libraries.
        System.Runtime.CompilerServices.RuntimeHelpers.RunClassConstructor(typeof(Karta).TypeHandle);
        var f = Open(path);
        try
        {
            var picture = Picture(f);
            if (picture >= 0) return Describe(f, path, picture);
            // Music. A cover inside the file is not a film.
            var n = ffmpeg.av_find_best_stream(f, AVMediaType.AVMEDIA_TYPE_AUDIO, -1, -1, null, 0);
            if (n < 0) throw new Failure(Tr("Ten plik nie ma obrazu ani dźwięku."));
            var s = f->streams[n];
            var duration = s->duration > 0 ? s->duration * ffmpeg.av_q2d(s->time_base) : f->duration / (double)ffmpeg.AV_TIME_BASE;
            if (!(duration > 0)) throw new Failure(Tr("Plik nie podaje swojej długości."));
            var start = s->start_time == ffmpeg.AV_NOPTS_VALUE ? 0 : s->start_time * ffmpeg.av_q2d(s->time_base);
            return new(path, 0, 0, duration, 0, 0, Transfer.Sdr, true, ffmpeg.avcodec_get_name(s->codecpar->codec_id), start);
        }
        finally { ffmpeg.avformat_close_input(&f); }
    }

    internal static AVFormatContext* Open(string path)
    {
        AVFormatContext* f = null;
        Av.Check(ffmpeg.avformat_open_input(&f, path, null, null), Tr($"Nie można otworzyć pliku {Path.GetFileName(path)}."));
        var code = ffmpeg.avformat_find_stream_info(f, null);
        if (code < 0) { ffmpeg.avformat_close_input(&f); Av.Check(code, Tr($"Nie można odczytać pliku {Path.GetFileName(path)}.")); }
        return f;
    }

    static int Picture(AVFormatContext* f)
    {
        var s = ffmpeg.av_find_best_stream(f, AVMediaType.AVMEDIA_TYPE_VIDEO, -1, -1, null, 0);
        return s >= 0 && (f->streams[s]->disposition & ffmpeg.AV_DISPOSITION_ATTACHED_PIC) != 0 ? -1 : s;
    }

    static int Best(AVFormatContext* f) => Picture(f) is >= 0 and var s ? s : throw new Failure(Tr("Ten plik nie ma obrazu."));

    static Media Describe(AVFormatContext* f, string path, int stream)
    {
        var s = f->streams[stream];
        var p = s->codecpar;
        var turn = 0;
        var side = ffmpeg.av_packet_side_data_get(p->coded_side_data, p->nb_coded_side_data, AVPacketSideDataType.AV_PKT_DATA_DISPLAYMATRIX);
        if (side != null)
        {
            var angle = ffmpeg.av_display_rotation_get(*(int_array9*)side->data);
            if (double.IsFinite(angle)) turn = ((int)Math.Round(-angle / 90) * 90 % 360 + 360) % 360;
        }
        double width = p->width, height = p->height;
        if (width < 2 || height < 2) throw new Failure(Tr("Ten plik nie ma obrazu."));
        if (s->sample_aspect_ratio is { num: > 0, den: > 0 } a) width *= (double)a.num / a.den;
        if (turn is 90 or 270) (width, height) = (height, width);
        var fps = s->avg_frame_rate.num > 0 ? ffmpeg.av_q2d(s->avg_frame_rate) : 30;
        var duration = s->duration > 0 ? s->duration * ffmpeg.av_q2d(s->time_base) : f->duration / (double)ffmpeg.AV_TIME_BASE;
        if (!(duration > 0)) throw new Failure(Tr("Plik nie podaje długości filmu."));
        var transfer = p->color_trc switch
        {
            AVColorTransferCharacteristic.AVCOL_TRC_ARIB_STD_B67 => Transfer.Hlg,
            AVColorTransferCharacteristic.AVCOL_TRC_SMPTE2084 => Transfer.Pq,
            _ => Transfer.Sdr
        };
        var start = s->start_time == ffmpeg.AV_NOPTS_VALUE ? 0 : s->start_time * ffmpeg.av_q2d(s->time_base);
        var sound = ffmpeg.av_find_best_stream(f, AVMediaType.AVMEDIA_TYPE_AUDIO, -1, stream, null, 0) >= 0;
        return new(path, (int)Math.Round(width), (int)Math.Round(height), duration, fps, turn, transfer, sound, ffmpeg.avcodec_get_name(p->codec_id), start)
        {
            Ten = (p->format >= 0 ? ffmpeg.av_pix_fmt_desc_get((AVPixelFormat)p->format)->comp[0].depth : p->bits_per_raw_sample) > 8,
            Log = p->color_trc is AVColorTransferCharacteristic.AVCOL_TRC_UNSPECIFIED && p->color_primaries == AVColorPrimaries.AVCOL_PRI_BT2020
        };
    }

    public Nagranie(Karta karta, string path) : this(karta, path, null) { }
    /// A file made from a recording keeps the times of the recording, and does not begin at its beginning.
    internal Nagranie(Karta karta, Media known) : this(karta, known.Path, Podklad.Made(known.Path) ? known : null) { }
    Nagranie(Karta karta, string path, Media? known)
    {
        this.karta = karta;
        try
        {
            file = Open(path);
            stream = Best(file);
            Media = known ?? Describe(file, path, stream);
            var s = file->streams[stream];
            unit = s->time_base;
            for (var i = 0; i < file->nb_streams; i++) if (i != stream) file->streams[i]->discard = AVDiscard.AVDISCARD_ALL;
            var decoder = ffmpeg.avcodec_find_decoder(s->codecpar->codec_id);
            if (decoder == null) throw new Failure(Tr($"Zmora nie zna kodeka {Media.Codec}."));
            codec = ffmpeg.avcodec_alloc_context3(decoder);
            Av.Check(ffmpeg.avcodec_parameters_to_context(codec, s->codecpar), Tr("Nie można przygotować dekodera."));
            codec->pkt_timebase = unit;
            // FFmpeg takes the graphics card when it knows the format, and the processor for the rest, such as ProRes.
            codec->hw_device_ctx = ffmpeg.av_buffer_ref(karta.Hardware);
            codec->extra_hw_frames = 4;
            // Every thread keeps pictures of its own on the card, and in 4K giving out that memory stops the preview for a moment.
            var bits = ffmpeg.av_pix_fmt_desc_get((AVPixelFormat)s->codecpar->format);
            var simple = bits != null && bits->log2_chroma_w == 1 && bits->log2_chroma_h == 1;
            codec->thread_count = simple && s->codecpar->codec_id switch
            {
                AVCodecID.AV_CODEC_ID_H264 => bits->comp[0].depth == 8,
                AVCodecID.AV_CODEC_ID_HEVC or AVCodecID.AV_CODEC_ID_AV1 or AVCodecID.AV_CODEC_ID_VP9 => bits->comp[0].depth <= 10,
                _ => false
            } ? 1 : 0;
            Av.Check(ffmpeg.avcodec_open2(codec, decoder, null), Tr($"Nie można otworzyć dekodera {Media.Codec}."));
        }
        catch { Dispose(); throw; }
    }

    /// True once a frame came from the graphics card.
    public bool OnCard { get; private set; }

    public void Seek(double t)
    {
        t = Math.Clamp(t, 0, Media.Duration);
        var at = (long)((t + Media.Start) / ffmpeg.av_q2d(unit));
        var second = (long)(1 / ffmpeg.av_q2d(unit));
        ffmpeg.av_packet_unref(packet);
        for (long from = at, step = second / 2; ; from -= step, step *= 2)
        {
            Av.Check(ffmpeg.av_seek_frame(file, stream, from, ffmpeg.AVSEEK_FLAG_BACKWARD), Tr("Nie można przewinąć filmu."));
            // FFmpeg looks at the times of decoding, so it may stop at a key frame that is seen only after the moment asked for.
            while (ffmpeg.av_read_frame(file, packet) >= 0 && packet->stream_index != stream) ffmpeg.av_packet_unref(packet);
            if (packet->data == null || packet->pts == ffmpeg.AV_NOPTS_VALUE || packet->pts <= at || from <= Media.Start / ffmpeg.av_q2d(unit)) break;
            ffmpeg.av_packet_unref(packet);
        }
        ffmpeg.avcodec_flush_buffers(codec);
        if (packet->data != null) ffmpeg.avcodec_send_packet(codec, packet);
        ffmpeg.av_packet_unref(packet);
        ffmpeg.av_frame_unref(last);
        ending = given = false;
        SkipUntil = t;
    }

    double Time(AVFrame* f) => f->best_effort_timestamp * ffmpeg.av_q2d(unit) - Media.Start;

    /// The next frame, or nothing at the end.
    public Picture? Next()
    {
        while (true)
        {
            var code = ffmpeg.avcodec_receive_frame(codec, frame);
            if (code == ffmpeg.AVERROR(ffmpeg.EAGAIN))
            {
                Feed();
                continue;
            }
            if (code == ffmpeg.AVERROR_EOF)
            {
                // Asked for a moment behind the last frame: the last one stays on screen.
                if (given || last->data[0] == null) return null;
                given = true;
                return Copy(last);
            }
            Av.Check(code, Tr("Uszkodzona klatka filmu."));
            var length = frame->duration > 0 ? frame->duration * ffmpeg.av_q2d(unit) : 1 / Media.Fps;
            if (Time(frame) + length <= SkipUntil + 0.0005)
            {
                if (given) Skipped++;
                ffmpeg.av_frame_unref(last);
                ffmpeg.av_frame_move_ref(last, frame);
                continue;
            }
            given = true;
            var p = Copy(frame);
            ffmpeg.av_frame_unref(frame);
            return p;
        }
    }

    void Feed()
    {
        while (!ending)
        {
            if (ffmpeg.av_read_frame(file, packet) < 0)
            {
                ending = true;
                ffmpeg.avcodec_send_packet(codec, null);
                return;
            }
            var mine = packet->stream_index == stream;
            // One broken packet costs one frame, not the whole film.
            if (mine) ffmpeg.avcodec_send_packet(codec, packet);
            ffmpeg.av_packet_unref(packet);
            if (mine) return;
        }
    }

    Picture Copy(AVFrame* f)
    {
        int w = f->width & ~1, h = f->height & ~1;
        Picture p;
        if (f->format == (int)AVPixelFormat.AV_PIX_FMT_D3D11)
        {
            OnCard = true;
            // Borrowed from FFmpeg, so it is not disposed here.
            var source = new ID3D11Texture2D((nint)f->data[0]);
            p = karta.Take(w, h, source.Description.Format == Format.P010);
            karta.Context.CopySubresourceRegion(p.Texture, 0, 0, 0, 0, source, (uint)(nint)f->data[1], new Vortice.Mathematics.Box(0, 0, 0, w, h, 1));
            p.Codes = new(default, false, source.Description.Format == Format.P010);
        }
        else p = Upload(f, w, h);
        var space = f->colorspace;
        if (space == AVColorSpace.AVCOL_SPC_UNSPECIFIED) space = f->height < 720 ? AVColorSpace.AVCOL_SPC_SMPTE170M : AVColorSpace.AVCOL_SPC_BT709;
        p.Codes = p.Codes with { Space = space, Full = f->color_range == AVColorRange.AVCOL_RANGE_JPEG };
        p.Source = p.Time = Time(f);
        p.Piece = null;
        return p;
    }

    /// A frame decoded by the processor.
    Picture Upload(AVFrame* f, int w, int h)
    {
        var deep = ffmpeg.av_pix_fmt_desc_get((AVPixelFormat)f->format)->comp[0].depth > 8;
        var format = deep ? AVPixelFormat.AV_PIX_FMT_P010LE : AVPixelFormat.AV_PIX_FMT_NV12;
        if (sws == null)
        {
            sws = ffmpeg.sws_alloc_context();
            sws->threads = 0;
            sws->flags = (uint)SwsFlags.SWS_BILINEAR;
        }
        ffmpeg.av_frame_unref(plain);
        plain->format = (int)format;
        plain->width = f->width;
        plain->height = f->height;
        plain->colorspace = f->colorspace;
        plain->color_range = f->color_range;
        plain->color_primaries = f->color_primaries;
        plain->color_trc = f->color_trc;
        Av.Check(ffmpeg.sws_scale_frame(sws, plain, f), Tr("Nie można przygotować klatki."));

        var p = karta.Take(w, h, deep);
        p.Codes = new(default, false, deep);
        var d = p.Texture.Description;
        if (staging == null || staging.Description.Width != d.Width || staging.Description.Height != d.Height || staging.Description.Format != d.Format)
        {
            staging?.Dispose();
            staging = karta.Device.CreateTexture2D(new Texture2DDescription(d.Format, d.Width, d.Height, 1, 1, BindFlags.None, ResourceUsage.Staging, CpuAccessFlags.Write));
        }
        var map = karta.Context.Map(staging, 0, MapMode.Write);
        var row = w * (deep ? 2 : 1);
        for (var plane = 0; plane < 2; plane++)
            for (var y = 0; y < h >> plane; y++)
                Buffer.MemoryCopy(plain->data[(uint)plane] + y * plain->linesize[(uint)plane], (byte*)map.DataPointer + (plane * h + y) * map.RowPitch, map.RowPitch, row);
        karta.Context.Unmap(staging, 0);
        karta.Context.CopyResource(p.Texture, staging);
        return p;
    }

    public void Dispose()
    {
        fixed (AVPacket** p = &packet) ffmpeg.av_packet_free(p);
        fixed (AVFrame** p = &frame) ffmpeg.av_frame_free(p);
        fixed (AVFrame** p = &last) ffmpeg.av_frame_free(p);
        fixed (AVFrame** p = &plain) ffmpeg.av_frame_free(p);
        fixed (AVCodecContext** p = &codec) ffmpeg.avcodec_free_context(p);
        fixed (AVFormatContext** p = &file) ffmpeg.avformat_close_input(p);
        fixed (SwsContext** p = &sws) ffmpeg.sws_free_context(p);
        staging?.Dispose();
        staging = null;
    }
}
