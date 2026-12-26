using System.Runtime.InteropServices;
using FFmpeg.AutoGen;
using NAudio.CoreAudioApi;
using NAudio.Wave;

namespace Zmora.Rdzen;

/// Sound of one film as 48 kHz stereo. Missing sound is silence, so it always keeps pace with the picture.
sealed unsafe class Sciezka : IDisposable
{
    public const int Rate = 48000;
    readonly int stream = -1;
    readonly double origin;
    AVFormatContext* file;
    AVCodecContext* codec;
    SwrContext* swr;
    AVPacket* packet = ffmpeg.av_packet_alloc();
    AVFrame* frame = ffmpeg.av_frame_alloc();
    float[] ready = new float[Rate];
    int from, to;       // samples waiting in ready, in floats
    long position;      // the next moment to give out, in stereo samples from the start of the film
    bool ending;
    readonly Wind? cleaner;
    public double Wind { get; }

    /// wind: how much of its hum is taken out, 0...1.
    public Sciezka(Media m, double t, double wind = 0)
    {
        origin = m.Start;
        Wind = wind;
        // Heard from a little earlier, so that it knows the wind already.
        var lead = wind > 0 && m.HasAudio ? Math.Min(Math.Max(0, t), 0.3) : 0;
        t -= lead;
        position = (long)Math.Round(t * Rate);
        if (!m.HasAudio) { ending = true; return; }
        try
        {
            file = Nagranie.Open(m.Path);
            AVCodec* decoder = null;
            stream = ffmpeg.av_find_best_stream(file, AVMediaType.AVMEDIA_TYPE_AUDIO, -1, -1, &decoder, 0);
            if (stream < 0 || decoder == null) { ending = true; return; }
            for (var i = 0; i < file->nb_streams; i++) if (i != stream) file->streams[i]->discard = AVDiscard.AVDISCARD_ALL;
            codec = ffmpeg.avcodec_alloc_context3(decoder);
            Av.Check(ffmpeg.avcodec_parameters_to_context(codec, file->streams[stream]->codecpar), Tr("Nie można przygotować dźwięku."));
            codec->pkt_timebase = file->streams[stream]->time_base;
            Av.Check(ffmpeg.avcodec_open2(codec, decoder, null), Tr("Nie można otworzyć dźwięku."));
            // A little earlier, because a compressed sound needs a moment to begin.
            if (t > 0) ffmpeg.av_seek_frame(file, stream, (long)((Math.Max(0, t - 0.1) + origin) / ffmpeg.av_q2d(codec->pkt_timebase)), ffmpeg.AVSEEK_FLAG_BACKWARD);
        }
        catch { Dispose(); throw; }
        if (wind <= 0) return;
        cleaner = new(wind);
        if ((int)Math.Round(lead * Rate) is > 0 and var n) Read(new float[n * 2]);
    }

    public void Read(Span<float> output) { if (cleaner == null) Raw(output); else cleaner.Read(output, Raw); }

    void Raw(Span<float> output)
    {
        while (output.Length > 0)
        {
            if (from == to && !Decode())
            {
                output.Clear();
                position += output.Length / 2;
                return;
            }
            var n = Math.Min(output.Length, to - from);
            ready.AsSpan(from, n).CopyTo(output);
            from += n;
            position += n / 2;
            output = output[n..];
        }
    }

    bool Decode()
    {
        while (!ending)
        {
            var code = ffmpeg.avcodec_receive_frame(codec, frame);
            if (code == ffmpeg.AVERROR(ffmpeg.EAGAIN))
            {
                if (ffmpeg.av_read_frame(file, packet) < 0) ffmpeg.avcodec_send_packet(codec, null);
                else
                {
                    if (packet->stream_index == stream) ffmpeg.avcodec_send_packet(codec, packet);
                    ffmpeg.av_packet_unref(packet);
                }
                continue;
            }
            if (code < 0) { ending = true; break; }
            if (Convert()) return true;
        }
        return false;
    }

    bool Convert()
    {
        if (swr == null)
        {
            AVChannelLayout stereo;
            ffmpeg.av_channel_layout_default(&stereo, 2);
            fixed (SwrContext** s = &swr)
                Av.Check(ffmpeg.swr_alloc_set_opts2(s, &stereo, AVSampleFormat.AV_SAMPLE_FMT_FLT, Rate, &frame->ch_layout, (AVSampleFormat)frame->format, frame->sample_rate, 0, null), Tr("Nieznany układ dźwięku."));
            if (frame->ch_layout.nb_channels == 1)
            {
                // By itself FFmpeg makes a single channel quieter by 3 dB.
                var both = stackalloc double[] { 1, 1 };
                Av.Check(ffmpeg.swr_set_matrix(swr, both, 1), Tr("Nieznany układ dźwięku."));
            }
            Av.Check(ffmpeg.swr_init(swr), Tr("Nieznany układ dźwięku."));
        }
        // Where this piece belongs. What the converter still holds comes before it.
        var held = ffmpeg.swr_get_delay(swr, Rate);
        var at = frame->best_effort_timestamp == ffmpeg.AV_NOPTS_VALUE ? position
            : (long)Math.Round((frame->best_effort_timestamp * ffmpeg.av_q2d(codec->pkt_timebase) - origin) * Rate) - held;
        var room = ffmpeg.swr_get_out_samples(swr, frame->nb_samples);
        var gap = at - position;
        // Small differences are only rounding.
        if (Math.Abs(gap) < Rate / 100 && given) gap = 0;
        var silence = (int)Math.Clamp(gap, 0, Rate * 10);
        if (ready.Length < (silence + room) * 2) ready = new float[(silence + room) * 2];
        ready.AsSpan(0, silence * 2).Clear();
        int n;
        fixed (float* p = ready)
        {
            var o = (byte*)(p + silence * 2);
            n = Av.Check(ffmpeg.swr_convert(swr, &o, room, frame->extended_data, frame->nb_samples), Tr("Nie można przeliczyć dźwięku."));
        }
        from = (int)Math.Min(gap < 0 ? -gap : 0, n) * 2;
        to = (silence + n) * 2;
        given |= from < to;
        return from < to;
    }
    bool given;

    public void Dispose()
    {
        fixed (AVPacket** p = &packet) ffmpeg.av_packet_free(p);
        fixed (AVFrame** p = &frame) ffmpeg.av_frame_free(p);
        fixed (SwrContext** p = &swr) ffmpeg.swr_free(p);
        fixed (AVCodecContext** p = &codec) ffmpeg.avcodec_free_context(p);
        fixed (AVFormatContext** p = &file) ffmpeg.avformat_close_input(p);
    }
}

/// Sound of a clip whose speed is not 1, at its usual pitch. Short pieces of the recording are laid over each other,
/// each one moved by up to 12 ms to where it fits best what is already there.
sealed class Rozciaganie : IDisposable
{
    const int Hop = Sciezka.Rate / 50, Window = 2 * Hop, Search = Sciezka.Rate * 12 / 1000;
    readonly Clip clip;
    readonly Sciezka sound;
    readonly double begin;          // the clip's own time of the first sample given out
    long block;                     // pieces laid so far
    float[] held = new float[Sciezka.Rate * 2];
    long first;                     // the sample of the recording at the beginning of held
    int count;                      // stereo samples in held
    readonly float[] laid = new float[Window * 2];
    int given = Hop;                // of the finished half
    long last;                      // where the piece before this one was taken

    public Rozciaganie(Clip c, double t)
    {
        (clip, begin) = (c, t);
        first = Middle(0) - Hop - Search;
        sound = new(c.Media, first / (double)Sciezka.Rate, c.Wind);
        // The first piece only fills the overlap.
        Lay();
    }

    /// The moment of the recording heard in the middle of a piece.
    long Middle(long k) => (long)Math.Round(clip.Source(begin + (double)k * Hop / Sciezka.Rate) * Sciezka.Rate);

    /// Makes the recording ready in memory from one sample to another.
    void Need(long from, long to)
    {
        if (from > first)
        {
            var gone = (int)Math.Min(from - first, count);
            held.AsSpan(gone * 2, (count - gone) * 2).CopyTo(held);
            (first, count) = (first + gone, count - gone);
            // A fast clip leaves something out between two pieces.
            Span<float> dump = stackalloc float[2048];
            while (first < from) { var n = (int)Math.Min(1024, from - first); sound.Read(dump[..(n * 2)]); first += n; }
        }
        var more = (int)(to - first) - count;
        if (more <= 0) return;
        if ((count + more) * 2 > held.Length) Array.Resize(ref held, (count + more) * 4);
        sound.Read(held.AsSpan(count * 2, more * 2));
        count += more;
    }

    void Lay()
    {
        long want = Middle(block) - Hop, at = want;
        Need(Math.Min(want - Search, block == 0 ? want : last + Hop), Math.Max(want + Window + Search, block == 0 ? 0 : last + Hop + Window));
        ReadOnlySpan<float> all = held;
        if (block > 0)
        {
            // The recording goes on after the last piece like this. The new one should look the same.
            var like = all.Slice((int)(last + Hop - first) * 2, Hop * 2);
            double Alike(long x, int step, ReadOnlySpan<float> all, ReadOnlySpan<float> like)
            {
                var b = all.Slice((int)(x - first) * 2, Hop * 2);
                double both = 0, own = 1e-6;
                for (var i = 0; i < b.Length; i += 2 * step) { double l = b[i] + b[i + 1], r = like[i] + like[i + 1]; both += l * r; own += l * l; }
                return both / Math.Sqrt(own);
            }
            var best = double.MinValue;
            for (var x = want - Search; x <= want + Search; x += 8) if (Alike(x, 4, all, like) is var v && v > best) (best, at) = (v, x);
            var near = at;
            best = double.MinValue;
            for (var x = Math.Max(want - Search, near - 7); x <= Math.Min(want + Search, near + 7); x++) if (Alike(x, 1, all, like) is var v && v > best) (best, at) = (v, x);
        }
        laid.AsSpan(Hop * 2, Hop * 2).CopyTo(laid);
        laid.AsSpan(Hop * 2, Hop * 2).Clear();
        var piece = all.Slice((int)(at - first) * 2, Window * 2);
        for (var i = 0; i < Window; i++)
        {
            var k = (float)(0.5 - 0.5 * Math.Cos(Math.PI * (i + 0.5) / Hop));
            laid[2 * i] += piece[2 * i] * k;
            laid[2 * i + 1] += piece[2 * i + 1] * k;
        }
        last = at;
        block++;
    }

    public void Read(Span<float> output)
    {
        while (output.Length > 0)
        {
            if (given == Hop) { Lay(); given = 0; }
            var n = Math.Min(output.Length / 2, Hop - given);
            laid.AsSpan(given * 2, n * 2).CopyTo(output);
            given += n;
            output = output[(n * 2)..];
        }
    }
    public void Dispose() => sound.Dispose();
}

/// Sound of the whole montage from a chosen moment: clips and the sounds under them, with their volume and fades.
sealed class Miks : IDisposable
{
    /// From and To: stereo samples of the axis. Begin: where the clip's own time begins, later than From when a dissolve shows more of it.
    sealed class Voice(Clip clip, long from, long to, long begin) : IDisposable
    {
        public readonly Clip Clip = clip;
        public readonly long From = from, To = to, Begin = begin;
        public Voice? Before;       // this clip goes straight on from that one
        public Sciezka? Open;
        public Rozciaganie? Bent;
        public bool Dead;
        /// Seconds of rising and falling, and whether another sound crosses with it.
        public double Up = clip.FadeIn, Down = clip.FadeOut;
        public bool CrossUp, CrossDown;
        public double Duck;
        public void Dispose() { Open?.Dispose(); Bent?.Dispose(); (Open, Bent) = (null, null); }
    }

    readonly List<Voice> voices = [];
    readonly List<Mark> clicks = [];
    readonly bool final;
    long position;
    float[] piece = [];
    readonly List<(Clip Clip, double At)> speakers = [];
    List<Task> listening = [];
    List<(double From, double To)> talk = [];

    /// final: for the finished film, without the sounds that only help in editing, and with every problem told.
    public Miks(Montage montage, double start, bool final = false)
    {
        this.final = final;
        static long Sample(double t) => (long)Math.Round(t * Sciezka.Rate);
        position = Sample(start);
        if (!final && montage.Metro is { Click: true } metro) clicks = metro.Beats(montage.Length);
        Voice? last = null;
        for (var i = 0; i < montage.Clips.Count; i++)
        {
            var c = montage.Clips[i];
            var at = montage.Start(i);
            double Half(int k, bool crosses) => montage.Joint(k) is { } j && j.Crosses == crosses ? j.Length / 2 : 0;
            double before = Half(i, true), after = Half(i + 1, true);
            var v = c.Muted || montage.Silent ? null : new Voice(c, Sample(at - before), Sample(montage.Start(i + 1) + after), Sample(at))
            {
                Before = montage.Continues(i) ? last : null,
                Up = Math.Max(c.FadeIn, Math.Max(2 * before, Half(i, false))), Down = Math.Max(c.FadeOut, Math.Max(2 * after, Half(i + 1, false))),
                CrossUp = before > 0 && 2 * before >= c.FadeIn, CrossDown = after > 0 && 2 * after >= c.FadeOut
            };
            if (v != null) voices.Add(v);
            last = v;
        }
        foreach (var l in montage.Layers.Where(l => !l.Off && !l.Clip.Muted && !(final && l.Guide)))
            if (montage.Visible(l) is { } v) voices.Add(new(v.Clip, Sample(v.At), Sample(v.At + v.Clip.Length), Sample(v.At)) { Duck = l.Sound ? l.Duck : 0 });
        speakers = montage.Speakers;
        listening = [.. speakers.Select(s => Glos.Ask(s.Clip.Media)).Distinct()];
        if (final) Task.WaitAll([.. listening]);
        talk = Montage.Talking(speakers);
    }

    public void Read(Span<float> output)
    {
        output.Clear();
        var n = output.Length / 2;
        // The preview does not wait. Music goes down as soon as it is known where.
        if (listening.RemoveAll(t => t.IsCompleted) > 0) talk = Montage.Talking(speakers);
        if (piece.Length < output.Length) piece = new float[output.Length];
        foreach (var v in voices)
        {
            long a = Math.Max(position, v.From), b = Math.Min(position + n, v.To);
            if (b <= a || v.Dead) continue;
            var part = piece.AsSpan(0, (int)(b - a) * 2);
            try
            {
                if (!v.Clip.Plain) (v.Bent ??= new(v.Clip, (a - v.Begin) / (double)Sciezka.Rate)).Read(part);
                else
                {
                    if (v.Open == null)
                    {
                        // After a split the same sound simply goes on.
                        if (v.Before?.Open is { } same && a == v.From && same.Wind == v.Clip.Wind) (v.Open, v.Before.Open) = (same, null);
                        else v.Open = new(v.Clip.Media, v.Clip.Start + (a - v.Begin) / (double)Sciezka.Rate, v.Clip.Wind);
                    }
                    v.Open.Read(part);
                }
            }
            catch (Failure) when (!final) { v.Dead = true; continue; }
            double from = a / (double)Sciezka.Rate, to = b / (double)Sciezka.Rate;
            if (v.Duck > 0 && talk.FindAll(x => x.From - Duck.Down < to && x.To + Duck.Up > from) is { Count: > 0 } near)
                for (var i = 0; i < part.Length; i += 2)
                {
                    var g = (float)Duck.Gain(from + i / 2 / (double)Sciezka.Rate, near, v.Duck);
                    part[i] *= g;
                    part[i + 1] *= g;
                }
            Add(v, a, part, output[((int)(a - position) * 2)..]);
        }
        Click(output);
        position += n;
        foreach (var v in voices)
        {
            if (v.To <= position && (v.Open ?? (object?)v.Bent) != null && !voices.Any(x => x.Before == v && x.Clip.Plain && x.To > position && x.Open == null)) v.Dispose();
        }
    }

    /// The metronome: a short tone on every beat, higher on the strong ones.
    void Click(Span<float> output)
    {
        const int length = Sciezka.Rate / 20;
        foreach (var m in clicks)
        {
            var s = (long)Math.Round(m.T * Sciezka.Rate) - position;
            if (s + length <= 0) continue;
            if (s >= output.Length / 2) break;
            for (var i = Math.Max(0, s); i < Math.Min(output.Length / 2, s + length); i++)
            {
                var x = (i - s) / (double)Sciezka.Rate;
                var v = (float)((m.Strong ? 0.5 : 0.3) * Math.Exp(-x * 90) * Math.Sin(2 * Math.PI * (m.Strong ? 1760 : 1175) * x));
                output[(int)i * 2] += v;
                output[(int)i * 2 + 1] += v;
            }
        }
    }

    static void Add(Voice v, long at, Span<float> part, Span<float> output)
    {
        var c = v.Clip;
        double up = v.Up, down = v.Down, whole = (v.To - v.From) / (double)Sciezka.Rate;
        if (up + down > whole) (up, down) = (up * whole / (up + down), down * whole / (up + down));
        var volume = (float)c.Volume;
        if (up <= 0.001 && down <= 0.001)
        {
            for (var i = 0; i < part.Length; i++) output[i] += part[i] * volume;
            return;
        }
        for (var i = 0; i < part.Length; i += 2)
        {
            double t = (at - v.From + i / 2) / (double)Sciezka.Rate, k = 1;
            if (up > 0.001) k = Math.Min(k, Level(t / up, v.CrossUp));
            if (down > 0.001) k = Math.Min(k, Level((whole - t) / down, v.CrossDown));
            var g = volume * (float)Math.Max(0, k);
            output[i] += part[i] * g;
            output[i + 1] += part[i + 1] * g;
        }
    }

    // Two different sounds keep their loudness when the middle of the crossing is at 71%, not at half.
    static double Level(double k, bool crosses) => !crosses || k >= 1 ? k : k < 0.5 ? k * 2 * 0.7071 : 0.7071 + (k - 0.5) * 2 * 0.2929;

    public void Dispose() { foreach (var v in voices) v.Dispose(); }
}

/// Plays the sound and tells the time. The picture follows the sound, because the ear notices a jump sooner than the eye.
sealed class Glosnik : IDisposable
{
    readonly WasapiOut output;
    readonly BufferedWaveProvider buffer;
    readonly Miks mix;
    readonly Thread feeder;
    readonly double start;
    readonly float[] piece = new float[Sciezka.Rate / 50 * 2];
    readonly byte[] bytes;
    volatile bool stop;
    readonly List<(float Left, float Right)> peaks = [];     // one for every piece

    /// The loudest moment of what is just heard, 1 is the most a film can hold.
    public (float Left, float Right) Peak
    {
        get { lock (peaks) return peaks.ElementAtOrDefault((int)Math.Max(0, (Time - start) * 50)); }
    }

    public Glosnik(Montage montage, double start)
    {
        this.start = start;
        bytes = new byte[piece.Length * 4];
        mix = new(montage, start);
        buffer = new(WaveFormat.CreateIeeeFloatWaveFormat(Sciezka.Rate, 2)) { BufferDuration = TimeSpan.FromSeconds(2) };
        output = new(AudioClientShareMode.Shared, true, 60);
        try
        {
            for (var i = 0; i < 10; i++) Fill();
            output.Init(buffer);
            output.Play();
        }
        catch { output.Dispose(); mix.Dispose(); throw; }
        feeder = new(Feed) { IsBackground = true, Name = "Zmora.dzwiek", Priority = ThreadPriority.AboveNormal };
        feeder.Start();
    }

    void Fill()
    {
        mix.Read(piece);
        float l = 0, r = 0;
        for (var i = 0; i < piece.Length; i += 2) (l, r) = (Math.Max(l, Math.Abs(piece[i])), Math.Max(r, Math.Abs(piece[i + 1])));
        lock (peaks) peaks.Add((l, r));
        Buffer.BlockCopy(piece, 0, bytes, 0, bytes.Length);
        buffer.AddSamples(bytes, 0, bytes.Length);
    }

    void Feed()
    {
        try
        {
            while (!stop)
                if (buffer.BufferedDuration.TotalSeconds < 1) Fill(); else Thread.Sleep(10);
        }
        // A broken sound track leaves silence; the clock goes on.
        catch (Failure) { }
    }

    public double Time => start + output.GetPosition() / (double)output.OutputWaveFormat.AverageBytesPerSecond;

    public void Dispose()
    {
        stop = true;
        feeder.Join();
        output.Dispose();
        mix.Dispose();
    }
}
