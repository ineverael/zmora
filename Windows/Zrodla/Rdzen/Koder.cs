using FFmpeg.AutoGen;
using Vortice.Direct3D11;
using Vortice.DXGI;
using ID3D11Texture2D = Vortice.Direct3D11.ID3D11Texture2D;

namespace Zmora.Rdzen;

/// Pictures on their way into a film: through the encoder of the card when there is one, else through what Windows has.
sealed unsafe class Koder : IDisposable
{
    /// unit: what times are counted in. quick: a file for this computer only, where speed counts more than size. transfer, space: what the numbers mean.
    public sealed record Wish(int Width, int Height, bool Hevc, bool Ten, long Rate, int Fps, AVRational Unit, Transfer Transfer = Transfer.Sdr, AVColorSpace Space = AVColorSpace.AVCOL_SPC_BT709, bool Full = false, bool Quick = false);

    /// For tests of the ways without the encoder of an NVIDIA or AMD card, and without any card.
    internal static bool WindowsOnly { get; set; }
    internal static bool ProcessorOnly { get; set; }
    public string Name { get; private set; } = "";
    /// The picture that is drawn and then sent.
    public Picture Sheet { get; }
    public ID3D11RenderTargetView Luma { get; }
    public ID3D11RenderTargetView Chroma { get; }

    readonly Karta karta;
    readonly Wish w;
    readonly AVFormatContext* file;
    AVCodecContext* codec;
    AVStream* stream;
    AVBufferRef* pool;
    AVPacket* packet = ffmpeg.av_packet_alloc();
    SwsContext* sws;
    ID3D11Texture2D? staging;

    public Koder(Karta karta, AVFormatContext* file, Wish w)
    {
        this.karta = karta;
        this.file = file;
        this.w = w;
        Sheet = karta.Take(w.Width, w.Height, w.Ten);
        ID3D11RenderTargetView Plane(Format f) => karta.Device.CreateRenderTargetView(Sheet.Texture, new RenderTargetViewDescription(Sheet.Texture, RenderTargetViewDimension.Texture2D, f));
        Luma = Plane(w.Ten ? Format.R16_UNorm : Format.R8_UNorm);
        Chroma = Plane(w.Ten ? Format.R16G16_UNorm : Format.R8G8_UNorm);
        try { Open(); }
        catch { Dispose(); throw; }
    }

    void Open()
    {
        var kind = w.Hevc ? "hevc" : "h264";
        string? own = (WindowsOnly || ProcessorOnly ? 0 : karta.Vendor) switch { 0x10DE => "_nvenc", 0x1002 => "_amf", _ => null };
        List<(string Name, bool Hard)> names = own == null ? [] : [(kind + own, false)];
        // Windows takes only 8 bits, and has HEVC only where a card has it, so without one the processor does it. A file for this computer may be anything that is read well.
        // shortcut: hevc_qsv for Intel was never tried on such a card, so it stands only where nothing else could do the work.
        if (w.Ten) names.Add(w.Quick ? ("prores_ks", false) : ("hevc_qsv", false));
        else if (w.Hevc && !w.Quick) names.AddRange([("hevc_mf", true), ("libkvazaar", false)]);
        else names.AddRange([("h264_mf", true), ("h264_mf", false)]);
        var last = 0;
        foreach (var (name, hard) in names)
        {
            if (hard && ProcessorOnly) continue;
            var found = ffmpeg.avcodec_find_encoder_by_name(name);
            if (found == null) continue;
            var c = ffmpeg.avcodec_alloc_context3(found);
            (c->width, c->height) = (w.Width, w.Height);
            c->time_base = w.Unit;
            c->framerate = new() { num = w.Fps, den = 1 };
            c->sample_aspect_ratio = new() { num = 1, den = 1 };
            c->bit_rate = w.Rate;
            c->rc_max_rate = w.Rate * 3 / 2;
            c->rc_buffer_size = (int)Math.Min(int.MaxValue, w.Rate * 2);
            // Short groups of frames make scrubbing light.
            c->gop_size = w.Quick ? 15 : w.Fps;
            if (w.Quick) c->max_b_frames = 0;
            c->color_range = w.Full ? AVColorRange.AVCOL_RANGE_JPEG : AVColorRange.AVCOL_RANGE_MPEG;
            c->colorspace = w.Space;
            var wide = w.Space == AVColorSpace.AVCOL_SPC_BT2020_NCL;
            c->color_primaries = wide ? AVColorPrimaries.AVCOL_PRI_BT2020 : AVColorPrimaries.AVCOL_PRI_BT709;
            c->color_trc = w.Transfer switch { Transfer.Hlg => AVColorTransferCharacteristic.AVCOL_TRC_ARIB_STD_B67, Transfer.Pq => AVColorTransferCharacteristic.AVCOL_TRC_SMPTE2084, _ => AVColorTransferCharacteristic.AVCOL_TRC_BT709 };
            c->chroma_sample_location = AVChromaLocation.AVCHROMA_LOC_LEFT;
            if ((file->oformat->flags & ffmpeg.AVFMT_GLOBALHEADER) != 0) c->flags |= ffmpeg.AV_CODEC_FLAG_GLOBAL_HEADER;
            // Apple players open HEVC only under this name.
            if (w.Hevc && name is not ("prores_ks" or "h264_mf")) c->codec_tag = 'h' | 'v' << 8 | 'c' << 16 | '1' << 24;
            if (own != null && name.EndsWith(own))
            {
                if (pool == null) pool = Pool();
                c->pix_fmt = AVPixelFormat.AV_PIX_FMT_D3D11;
                c->hw_frames_ctx = ffmpeg.av_buffer_ref(pool);
            }
            else
            {
                c->pix_fmt = name == "prores_ks" ? AVPixelFormat.AV_PIX_FMT_YUV422P10LE : name == "libkvazaar" ? AVPixelFormat.AV_PIX_FMT_YUV420P : w.Ten ? AVPixelFormat.AV_PIX_FMT_P010LE : AVPixelFormat.AV_PIX_FMT_NV12;
                if (name.StartsWith("h264")) c->profile = ffmpeg.AV_PROFILE_H264_HIGH;
                if (hard) ffmpeg.av_opt_set_int(c->priv_data, "hw_encoding", 1, 0);
                // Evenly good pictures, however close to each other their times are.
                if (w.Quick && name == "h264_mf") { ffmpeg.av_opt_set(c->priv_data, "rate_control", "quality", 0); ffmpeg.av_opt_set_int(c->priv_data, "quality", 75, 0); }
            }
            last = ffmpeg.avcodec_open2(c, found, null);
            if (last < 0) { ffmpeg.avcodec_free_context(&c); continue; }
            codec = c;
            Name = name;
            stream = Stream(file, c);
            if (w.Unit.num == 1 && w.Unit.den == w.Fps) stream->avg_frame_rate = c->framerate;
            return;
        }
        if (w.Hevc && !w.Quick) throw new Failure(w.Ten ? Tr("Ten komputer nie umie zapisać HEVC w 10 bitach ani HDR. W oknie eksportu wybierz „Własne”, wyłącz 10 bitów i HDR albo wybierz H.264.") : Tr("Ten komputer nie umie zapisać HEVC. W oknie eksportu wybierz „Własne” i kodek H.264."));
        Av.Check(last < 0 ? last : ffmpeg.AVERROR_ENCODER_NOT_FOUND, Tr("Nie można uruchomić kodera obrazu."));
    }

    AVBufferRef* Pool()
    {
        var p = ffmpeg.av_hwframe_ctx_alloc(karta.Hardware);
        var f = (AVHWFramesContext*)p->data;
        f->format = AVPixelFormat.AV_PIX_FMT_D3D11;
        f->sw_format = w.Ten ? AVPixelFormat.AV_PIX_FMT_P010LE : AVPixelFormat.AV_PIX_FMT_NV12;
        (f->width, f->height) = (w.Width, w.Height);
        ((AVD3D11VAFramesContext*)f->hwctx)->BindFlags = (uint)BindFlags.RenderTarget;
        var code = ffmpeg.av_hwframe_ctx_init(p);
        if (code < 0) { ffmpeg.av_buffer_unref(&p); Av.Check(code, Tr("Karta graficzna nie przyjęła eksportu.")); }
        return p;
    }

    public static AVStream* Stream(AVFormatContext* file, AVCodecContext* c)
    {
        var s = ffmpeg.avformat_new_stream(file, null);
        s->time_base = c->time_base;
        Av.Check(ffmpeg.avcodec_parameters_from_context(s->codecpar, c), Tr("Nie można opisać pliku."));
        return s;
    }

    /// The sheet, or a picture just like it, for a moment in units.
    public void Send(long at, Picture? other = null)
    {
        var p = other ?? Sheet;
        var f = ffmpeg.av_frame_alloc();
        try
        {
            if (codec->hw_frames_ctx != null)
            {
                Av.Check(ffmpeg.av_hwframe_get_buffer(pool, f, 0), Tr("Brakuje pamięci karty graficznej."));
                var to = new ID3D11Texture2D((nint)f->data[0]);     // borrowed
                karta.Context.CopySubresourceRegion(to, (uint)(nint)f->data[1], 0, 0, 0, p.Texture, 0);
            }
            else Download(p, f);
            f->pts = at;
            (f->color_range, f->colorspace, f->color_primaries, f->color_trc) = (codec->color_range, codec->colorspace, codec->color_primaries, codec->color_trc);
            Send(file, codec, stream, packet, f);
        }
        finally { ffmpeg.av_frame_free(&f); }
    }
    public void End() => Send(file, codec, stream, packet, null);

    /// For an encoder that works on the processor.
    void Download(Picture p, AVFrame* to)
    {
        var d = p.Texture.Description;
        staging ??= karta.Device.CreateTexture2D(new Texture2DDescription(d.Format, d.Width, d.Height, 1, 1, BindFlags.None, ResourceUsage.Staging, CpuAccessFlags.Read));
        karta.Context.CopyResource(staging, p.Texture);
        if (sws == null) sws = ffmpeg.sws_getContext(w.Width, w.Height, w.Ten ? AVPixelFormat.AV_PIX_FMT_P010LE : AVPixelFormat.AV_PIX_FMT_NV12, w.Width, w.Height, codec->pix_fmt, (int)SwsFlags.SWS_POINT, null, null, null);
        to->format = (int)codec->pix_fmt;
        (to->width, to->height) = (w.Width, w.Height);
        Av.Check(ffmpeg.av_frame_get_buffer(to, 0), Tr("Brakuje pamięci."));
        var map = karta.Context.Map(staging, 0, MapMode.Read);
        var data = new byte*[] { (byte*)map.DataPointer, (byte*)map.DataPointer + map.RowPitch * w.Height, null, null };
        ffmpeg.sws_scale(sws, data, [(int)map.RowPitch, (int)map.RowPitch, 0, 0], 0, w.Height, to->data.ToArray(), to->linesize.ToArray());
        karta.Context.Unmap(staging, 0);
    }

    /// Nothing as a frame means the end.
    public static void Send(AVFormatContext* file, AVCodecContext* c, AVStream* s, AVPacket* packet, AVFrame* f)
    {
        Av.Check(ffmpeg.avcodec_send_frame(c, f), Tr("Koder odrzucił klatkę."));
        while (true)
        {
            var code = ffmpeg.avcodec_receive_packet(c, packet);
            if (code == ffmpeg.AVERROR(ffmpeg.EAGAIN) || code == ffmpeg.AVERROR_EOF) return;
            Av.Check(code, Tr("Koder przerwał pracę."));
            if (packet->duration == 0 && c->codec_type == AVMediaType.AVMEDIA_TYPE_VIDEO) packet->duration = Math.Max(1, ffmpeg.av_rescale_q(1, ffmpeg.av_inv_q(c->framerate), c->time_base));
            ffmpeg.av_packet_rescale_ts(packet, c->time_base, s->time_base);
            packet->stream_index = s->index;
            Av.Check(ffmpeg.av_interleaved_write_frame(file, packet), Tr("Nie można zapisać filmu. Sprawdź miejsce na dysku."));
        }
    }

    public void Dispose()
    {
        Luma.Dispose();
        Chroma.Dispose();
        Sheet.Dispose();
        staging?.Dispose();
        fixed (AVCodecContext** p = &codec) ffmpeg.avcodec_free_context(p);
        fixed (AVBufferRef** p = &pool) ffmpeg.av_buffer_unref(p);
        fixed (AVPacket** p = &packet) ffmpeg.av_packet_free(p);
        fixed (SwsContext** p = &sws) ffmpeg.sws_free_context(p);
    }
}
