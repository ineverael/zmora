using Vortice.Direct3D11;
using Vortice.DXGI;

namespace Zmora.Rdzen;

/// One small picture of a clip in a look that is offered: the mean of a few moments, or half of it beside the plain picture.
public sealed record Probka(object Key, (Clip Clip, double T)[] Moments, bool Half = false)
{
    public const int Frames = 16;
    public const double Pace = 0.08;
    /// Those that change in time play under the pointer.
    public static bool Moves(Trik k) => k is not (Trik.Soft or Trik.Solo or Trik.Echo or Trik.Comic or Trik.Pixels or Trik.Mirror or Trik.Rays);

    /// The recording with its colour alone.
    static Clip Plain(Clip c) => new(c.Media, c.Grade) { Worn = c.Worn, End = 1000 };
    // Quiet effects are drawn stronger, or nobody would see them in a picture this small.
    static (Clip, double) One(Clip c, Trik k, double t, double? since) => (Plain(c) with
    {
        Tricks = [new(k, k is Trik.Rays or Trik.Shake or Trik.Push or Trik.Punch or Trik.Echo ? 1 : Trick.Usual(k)) { Side = k == Trik.Rays ? 0.4 : 0, Hits = since is { } s ? [t - s] : [] }]
    }, t);

    /// One picture has to tell what the effect is, so movement shows as a trace and an accent at its height.
    public static Probka Still(Clip c, Trik k) => k switch
    {
        Trik.Shake => new(k, [One(c, k, 0, 0), One(c, k, 0.21, 0), One(c, k, 0.47, 0), One(c, k, 0.8, 0)]),
        Trik.Push => new(k, [One(c, k, 0.1, 0.1)]),
        Trik.Punch => new(k, [One(c, k, 9, 9), One(c, k, 0.05, 0.05), One(c, k, 0, 0)]),
        Trik.Flash => new(k, [One(c, k, 0.05, 0.05)]),
        Trik.Lightning or Trik.Glitch or Trik.Negative => new(k, [One(c, k, 0.4, 0.02)]),
        // One half as it is, the other in the dark moment.
        Trik.Strobe => new(k, [One(c, k, 0.2, null), (Plain(c), 0.2)], true),
        _ => new(k, [One(c, k, 2, null)])
    };
    public static IEnumerable<Probka> Moving(Clip c, Trik k) => Enumerable.Range(0, Frames).Select(n => n * Pace).Select((t, n) => new Probka((k, n), [One(c, k, 2 + t, Trick.Timed(k) && k != Trik.Shake ? t : null)]));
    public static Probka Styled(Clip c, Style? s) => new(s?.Id ?? "", [(Plain(c) with { Worn = s == null ? null : new(s) }, 2)]);
}

public sealed partial class Miniatury
{
    readonly Stack<Action<Karta>> offers = [];
    Pokaz? show;

    /// One moment of the recording in many looks. The answers come on another thread, as soon as each is ready.
    public void Try(Media film, double source, IReadOnlyList<Probka> all, int high, CancellationToken stop, Action<object, Small> done)
    {
        lock (gate)
        {
            offers.Push(karta => Draw(karta, film, source, all, high, stop, done));
            Monitor.Pulse(gate);
        }
    }

    void Draw(Karta karta, Media m, double source, IReadOnlyList<Probka> all, int h, CancellationToken stop, Action<object, Small> done)
    {
        if (stop.IsCancellationRequested) return;
        var w = Math.Clamp(h * m.Width / m.Height, 16, 640);
        show ??= new(karta, true);
        using var film = new Nagranie(karta, m.Path);
        List<Picture> pictures = [];
        try
        {
            // The echo needs moments that differ.
            var echo = all.Any(p => p.Key is Trik.Echo);
            foreach (var back in echo ? new[] { 0.36, 0.24, 0.12, 0 } : [0.0])
            {
                if (back > 0 && source < back) continue;
                if (pictures.Count == 0) film.Seek(source - back); else film.SkipUntil = source - back;
                if (film.Next() is { } p) pictures.Insert(0, p);
            }
            if (pictures.Count == 0) return;
            Shots shots = new([pictures[0]], pictures.Skip(1).ToList());
            foreach (var p in all)
            {
                if (stop.IsCancellationRequested) return;
                var sum = new int[w * h * 4];
                for (var k = 0; k < p.Moments.Length; k++)
                {
                    var (clip, t) = p.Moments[k];
                    var one = Read(karta, w, h, view => show.Draw(new([clip]), t, _ => shots, view, w, h, false));
                    for (var i = 0; i < one.Length; i++) if (!p.Half || i / 4 % w < w / 2 == (k == 1)) sum[i] += one[i];
                }
                var n = p.Half ? 1 : p.Moments.Length;
                done(p.Key, new(w, h, [.. sum.Select(v => (byte)(v / n))]));
            }
        }
        finally { pictures.ForEach(p => p.Dispose()); }
    }

    internal static byte[] Read(Karta karta, int w, int h, Action<ID3D11RenderTargetView> draw)
    {
        using var target = karta.Device.CreateTexture2D(new Texture2DDescription(Format.B8G8R8A8_UNorm, (uint)w, (uint)h, 1, 1, BindFlags.RenderTarget));
        using var view = karta.Device.CreateRenderTargetView(target);
        using var back = karta.Device.CreateTexture2D(new Texture2DDescription(Format.B8G8R8A8_UNorm, (uint)w, (uint)h, 1, 1, BindFlags.None, ResourceUsage.Staging, CpuAccessFlags.Read));
        draw(view);
        karta.Context.CopyResource(back, target);
        var map = karta.Context.Map(back, 0);
        var all = new byte[w * h * 4];
        for (var y = 0; y < h; y++) System.Runtime.InteropServices.Marshal.Copy(map.DataPointer + y * (int)map.RowPitch, all, y * w * 4, w * 4);
        karta.Context.Unmap(back, 0);
        return all;
    }
}

/// Histogram and waveform of the finished preview frame, as ScopeData in Kompozytor.swift.
public sealed class Zakres
{
    public const int Wide = 320, High = 180;
    const int Bins = 128, Columns = 160, Rows = 100;
    readonly double[,] histogram = new double[3, Bins];     // red, green, blue
    readonly double[,] wave = new double[Columns, Rows];    // row 0 is black

    /// Tightly packed blue, green, red, alpha.
    public Zakres(byte[] p, int w = Wide, int h = High)
    {
        for (var i = 0; i < w * h; i++)
        {
            for (var c = 0; c < 3; c++) histogram[c, p[i * 4 + 2 - c] * Bins / 256]++;
            var luma = (0.2126 * p[i * 4 + 2] + 0.7152 * p[i * 4 + 1] + 0.0722 * p[i * 4]) / 255;
            wave[i % w * Columns / w, Math.Min(Rows - 1, (int)Math.Round(luma * (Rows - 1)))]++;
        }
        // Clipped black and white would flatten the rest.
        var top = 1.0;
        for (var c = 0; c < 3; c++) for (var k = 1; k < Bins - 1; k++) top = Math.Max(top, histogram[c, k]);
        for (var c = 0; c < 3; c++) for (var k = 0; k < Bins; k++) histogram[c, k] = Math.Min(1, histogram[c, k] / top);
        var tall = (double)h * w / Columns;
        for (var x = 0; x < Columns; x++) for (var y = 0; y < Rows; y++) wave[x, y] = Math.Min(1, wave[x, y] / tall * 8);
    }

    /// The drawing, blue, green, red, alpha.
    public byte[] Draw(bool waveform, int w, int h)
    {
        var o = new byte[w * h * 4];
        for (var y = 0; y < h; y++)
            for (var x = 0; x < w; x++)
            {
                var up = 1 - (y + 0.5) / h;
                Rgb c;
                if (waveform)
                {
                    var v = wave[x * Columns / w, Math.Min(Rows - 1, (int)(up * Rows))];
                    c = new Rgb(0.62, 0.72, 0.82) * (v < 0.02 ? 0 : v < 0.2 ? 0.3 : v < 0.6 ? 0.6 : 1);
                    if (Line(y, h)) c += Rgb.All(0.12);
                }
                else
                {
                    double at = x * (Bins - 1.0) / (w - 1);
                    var i = Math.Min(Bins - 2, (int)at);
                    double One(int k)
                    {
                        var v = Math.Sqrt(histogram[k, i]) + (Math.Sqrt(histogram[k, i + 1]) - Math.Sqrt(histogram[k, i])) * (at - i);
                        return up < v ? v - up < 3.0 / h ? 0.9 : 0.45 : 0;
                    }
                    c = new Rgb(One(0), One(1), One(2));
                    if (Line(x, w)) c += Rgb.All(0.12);
                }
                c = c.Clamped();
                (o[(y * w + x) * 4], o[(y * w + x) * 4 + 1], o[(y * w + x) * 4 + 2], o[(y * w + x) * 4 + 3]) = ((byte)(c.B * 255), (byte)(c.G * 255), (byte)(c.R * 255), 255);
            }
        return o;
        static bool Line(int v, int all) => v == all / 4 || v == all / 2 || v == all * 3 / 4;
    }
}
