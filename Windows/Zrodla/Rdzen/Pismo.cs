using System.Drawing;
using System.Numerics;
using System.Text;
using System.Text.RegularExpressions;
using Vortice.Direct2D1;
using Vortice.Direct3D11;
using Vortice.DirectWrite;
using Vortice.DXGI;
using Vortice.Mathematics;

namespace Zmora.Rdzen;

/// Finished pictures of titles, the same drawing for every size of the film. Sizes are those of TitleArt in Napisy.swift.
public sealed class Pismo(Karta karta) : IDisposable
{
    sealed record Key(string Text, TitleLook Look, TitlePlace Place, (double, double)? Spot, double Size, bool Gold, int W, int H, double Clear);
    /// Place: of the whole picture in the frame, in its pixels from the top left corner.
    internal sealed record Made(ID3D11ShaderResourceView View, Rect Place);

    readonly IDWriteFactory letters = DWrite.DWriteCreateFactory<IDWriteFactory>();
    readonly List<(Key Key, Made Made)> made = [];
    ID2D1Device? device;
    ID2D1DeviceContext? context;

    /// How visible a title is at a moment.
    public static double Strength(Title t, (double From, double To) at, double now)
    {
        if (now < at.From - 0.0005 || now >= at.To - 0.0005) return 0;
        if (!t.Soft) return 1;
        var f = Math.Min(0.25, (at.To - at.From) / 3);
        return Math.Clamp(Math.Min((now - at.From + 1.0 / 60) / f, (at.To - now) / f), 0, 1);
    }

    /// Lays the titles of this moment over the picture.
    /// behind: only those that go behind a person, or only the others.
    public void Draw(Montage m, double now, ID3D11RenderTargetView target, int width, int height, bool? behind = null)
    {
        foreach (var t in m.Titles)
            if ((behind ?? t.Behind) == t.Behind && m.Shown(t) is { } at && Strength(t, at, now) is > 0 and var k)
            {
                // The text stands still, away from bars that come in at any time while it is seen.
                var clear = m.Bars.Select(m.VeilOf).OfType<Veil>().Where(v => v.From < at.To - 0.001 && v.To > at.From + 0.001).Select(v => v.Share).DefaultIfEmpty(0).Max();
                var made = Take(t, width, height, clear);
                karta.Stamp(made.View, new(made.Place.X, made.Place.Y, made.Place.Width, made.Place.Height), (float)k, target, width, height, true);
            }
    }

    Made Take(Title t, int w, int h, double clear)
    {
        var key = new Key(t.Text, t.Look, t.Place, t.Spot, t.Size, t.Gold, w, h, clear);
        if (made.Find(x => x.Key == key).Made is { } known) return known;
        if (made.Count >= 24) { made[0].Made.View.Dispose(); made.RemoveAt(0); }
        var fresh = Make(t, w, h, clear);
        made.Add((key, fresh));
        return fresh;
    }

    /// Where the letters lie, and their size. Phone films keep clear of the buttons that apps draw over them.
    internal (IDWriteTextLayout Layout, Rect Text, double Points) Layout(Title t, double w, double h, double clear = 0)
    {
        double least = Math.Min(w, h), wide = w * (h > w * 1.5 ? 0.8 : 0.84), points = least * (t.Look == TitleLook.Big ? 0.1 : 0.05) * t.Size;
        var tall = h > w * 1.5;
        // clear: the part of the height that cinema bars take at each edge.
        var away = clear > 0 ? h * (clear + 0.03) : 0;
        while (true)
        {
            using var format = letters.CreateTextFormat("Segoe UI", null, FontWeight.Bold, Vortice.DirectWrite.FontStyle.Normal, FontStretch.Normal, (float)points, "pl");
            format.TextAlignment = Vortice.DirectWrite.TextAlignment.Center;
            var layout = letters.CreateTextLayout(t.Text, format, (float)wide, 100000);
            var s = layout.Metrics;
            double edge = Math.Ceiling(away > 0 && t.Look == TitleLook.Box ? away + points * 0.28 : away), room = Math.Min(h * 0.6, h - 2 * edge);
            // A word wider than the line would be broken in the middle.
            if (s.Height <= room && layout.DetermineMinWidth() <= wide || points < least * 0.012)
            {
                double high = Math.Ceiling(s.Height), low = Math.Max(edge, h * (tall ? 0.2 : 0.08)), top = Math.Max(edge, h * (tall ? 0.14 : 0.08));
                var y = t.Place switch { TitlePlace.Top => top, TitlePlace.Middle => (h - high) / 2, _ => h - low - high };
                var x = Math.Round((w - wide) / 2) + s.Left;
                // The whole text stays in the frame.
                if (t.Spot is { } spot) (x, y) = (Math.Round(Math.Clamp(spot.X * w - s.Width / 2, 0, Math.Max(0, w - s.Width))), Math.Clamp(spot.Y * h - high / 2, 0, Math.Max(0, h - high)));
                return (layout, new((float)x, (float)Math.Round(y), s.Width, (float)high), points);
            }
            layout.Dispose();
            points *= 0.92;
        }
    }

    Made Make(Title t, int w, int h, double clear)
    {
        if (context == null)
        {
            using var dxgi = karta.Device.QueryInterface<IDXGIDevice>();
            device = D2D1.D2D1CreateDevice(dxgi, new CreationProperties { ThreadingMode = ThreadingMode.MultiThreaded });
            context = device.CreateDeviceContext(DeviceContextOptions.None);
        }
        var (layout, text, points) = Layout(t, w, h, clear);
        using var _ = layout;
        double pad = points * 0.7;
        float x = (float)Math.Floor(text.X - pad), y = (float)Math.Floor(text.Y - pad * 0.8);
        var box = new Rect(x, y, (float)Math.Ceiling(text.X + text.Width + pad) - x, (float)Math.Ceiling(text.Y + text.Height + pad * 0.8) - y);
        using var texture = karta.Device.CreateTexture2D(new Texture2DDescription(Format.B8G8R8A8_UNorm, (uint)Math.Max(1, box.Width), (uint)Math.Max(1, box.Height), 1, 1, BindFlags.RenderTarget | BindFlags.ShaderResource));
        using var surface = texture.QueryInterface<IDXGISurface>();
        using var bitmap = context.CreateBitmapFromDxgiSurface(surface, new BitmapProperties1(new(Format.B8G8R8A8_UNorm, Vortice.DCommon.AlphaMode.Premultiplied), 96, 96, BitmapOptions.Target | BitmapOptions.CannotDraw));
        using var ink = context.CreateSolidColorBrush(t.Gold ? new Color4(1, 0.84f, 0.3f, 1) : new Color4(1, 1, 1, 1));
        // The layout is as wide as the line, and the letters stand in its middle.
        var at = new Vector2((float)(text.X - layout.Metrics.Left - box.X), (float)(text.Y - box.Y));
        void Letters(ID2D1Image target)
        {
            context.Target = target;
            context.BeginDraw();
            // Shades of grey, because coloured edges of letters would not survive scaling.
            context.TextAntialiasMode = Vortice.Direct2D1.TextAntialiasMode.Grayscale;
            context.DrawTextLayout(at, layout, ink, DrawTextOptions.EnableColorFont);
            context.EndDraw().CheckError();
        }
        context.Target = bitmap;
        context.BeginDraw();
        context.Clear(new Color4(0, 0, 0, 0));
        if (t.Look == TitleLook.Box)
        {
            using var dark = context.CreateSolidColorBrush(new Color4(0, 0, 0, 0.62f));
            var r = (float)(points * 0.22);
            context.FillRoundedRectangle(new RoundedRectangle(new RectangleF((float)(text.X - points * 0.5 - box.X), (float)(text.Y - points * 0.28 - box.Y), (float)(text.Width + points), (float)(text.Height + points * 0.56)), r, r), dark);
            context.EndDraw().CheckError();
        }
        else
        {
            context.EndDraw().CheckError();
            using var shape = context.CreateCommandList();
            Letters(shape);
            shape.Close().CheckError();
            using var shadow = new Vortice.Direct2D1.Effects.Shadow(context) { BlurStandardDeviation = (float)(points * 0.14), Color = new Vector4(0, 0, 0, 0.85f) };
            shadow.SetInput(0, shape, true);
            context.Target = bitmap;
            context.BeginDraw();
            context.DrawImage(shadow, new Vector2(0, (float)(points * 0.04)));
            context.EndDraw().CheckError();
        }
        Letters(bitmap);
        context.Target = null;
        return new(karta.Device.CreateShaderResourceView(texture), box);
    }

    public void Dispose()
    {
        foreach (var (_, m) in made) m.View.Dispose();
        made.Clear();
        context?.Dispose();
        device?.Dispose();
        letters.Dispose();
    }
}

/// SRT files, also with commas, dots and the old Polish encoding.
public static class Srt
{
    public static List<(double From, double To, string Text)> Open(string path)
    {
        if (new FileInfo(path).Length > 5_000_000) throw new Failure(Tr("Nie można odczytać napisów."));
        var data = File.ReadAllBytes(path);
        string text;
        try { text = new UTF8Encoding(false, true).GetString(data); }
        catch (DecoderFallbackException) { text = CodePagesEncodingProvider.Instance.GetEncoding(1250)!.GetString(data); }
        var all = Read(text);
        return all.Count > 0 ? all : throw new Failure(Tr("W pliku nie ma napisów SRT."));
    }

    internal static List<(double From, double To, string Text)> Read(string raw)
    {
        static double? Seconds(string s)
        {
            var p = s.Trim().Replace(',', '.').Split(' ')[0].Split(':');
            double[] n = [.. p.Select(x => double.TryParse(x, System.Globalization.NumberStyles.AllowDecimalPoint, System.Globalization.CultureInfo.InvariantCulture, out var v) ? v : double.NaN)];
            return n.Length == 3 && n.All(double.IsFinite) ? n[0] * 3600 + n[1] * 60 + n[2] : null;
        }
        List<(double, double, string)> all = [];
        var lines = raw.Replace("\ufeff", "").Replace("\r\n", "\n").Replace('\r', '\n').Split('\n');
        for (var i = 0; i < lines.Length;)
        {
            var parts = lines[i++].Split("-->");
            if (parts.Length != 2 || Seconds(parts[0]) is not { } a || Seconds(parts[1]) is not { } b || b <= a) continue;
            List<string> text = [];
            while (i < lines.Length && lines[i].Trim() != "") text.Add(lines[i++]);
            var clean = Regex.Replace(string.Join("\n", text), @"<[^>]{1,40}>|\{\\[^}]{1,40}\}", "").Trim();
            if (clean != "") all.Add((a, b, clean.Length > Title.Most ? clean[..Title.Most] : clean));
        }
        return all;
    }
}
