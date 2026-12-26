using System.Runtime.InteropServices.WindowsRuntime;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Microsoft.UI.Xaml.Shapes;
using Windows.System;
using Windows.UI;
using Zmora.Rdzen;

namespace Zmora;

/// A colour wheel with its brightness below, as WheelView in KolorOkno.swift.
sealed partial class Kolo : UserControl
{
    const double Size = 70;
    static WriteableBitmap? face;
    readonly Ellipse dot = new() { Width = 8, Height = 8, Fill = new SolidColorBrush(Microsoft.UI.Colors.White), IsHitTestVisible = false };
    readonly Rectangle bar = new() { Height = 3, Fill = Look.Brush("Copper") };
    readonly Ellipse knob = new() { Width = 10, Height = 10, Fill = Look.Grey(0.85), Stroke = new SolidColorBrush(Microsoft.UI.Colors.Black) };
    readonly TextBlock number = new() { FontSize = 11.5, HorizontalAlignment = HorizontalAlignment.Center };
    Wheel now;

    /// Red on the right, the others against the clock, paler towards the middle.
    static WriteableBitmap Face()
    {
        const int n = 140;
        var p = new byte[n * n * 4];
        for (var y = 0; y < n; y++)
            for (var x = 0; x < n; x++)
            {
                double u = (x + 0.5) / n * 2 - 1, v = 1 - (y + 0.5) / n * 2, r = Math.Sqrt(u * u + v * v), h = (Math.Atan2(v, u) / Math.PI * 3 + 6) % 6;
                var edge = Math.Clamp((1 - r) * n / 2, 0, 1);
                double One(double shift) { var k = Math.Clamp(Math.Abs((h + shift) % 6 - 3) - 1, 0, 1); var c = k * 0.5 + 0.045; return (c + (0.25 - c) * Math.Clamp(1 - r, 0, 1)) * edge; }
                var i = (y * n + x) * 4;
                (p[i], p[i + 1], p[i + 2], p[i + 3]) = ((byte)(One(2) * 255), (byte)(One(4) * 255), (byte)(One(0) * 255), (byte)(edge * 255));
            }
        var b = new WriteableBitmap(n, n);
        using (var s = b.PixelBuffer.AsStream()) s.Write(p);
        return b;
    }

    public Kolo(string title, Wheel wheel, Action<Wheel> live, Action<Wheel> commit)
    {
        now = wheel;
        var circle = new Canvas { Width = Size, Height = Size, Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent), Children = { new Image { Source = face ??= Face(), Width = Size, Height = Size }, dot } };
        var level = new Canvas { Width = Size, Height = 16, Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent), Children = { new Rectangle { Width = Size, Height = 3, Fill = Look.Grey(0.2) }, bar, knob } };
        Canvas.SetTop(level.Children[0], 6.5);
        Canvas.SetTop(bar, 6.5);
        Canvas.SetTop(knob, 3);
        Content = new StackPanel { Spacing = 4, HorizontalAlignment = HorizontalAlignment.Center, Children = { new TextBlock { Text = title, FontSize = 11.5, HorizontalAlignment = HorizontalAlignment.Center }, circle, level, number } };
        ToolTipService.SetToolTip(this, Tr("Przeciągnij, aby zabarwić. Suwak zmienia jasność. Dwuklik zeruje."));
        AutomationProperties.SetName(this, title);
        void Set(Wheel w) { now = w; Draw(); live(w); }
        Pull(circle, p =>
        {
            double x = (p.X - Size / 2) / (Size / 2), y = (Size / 2 - p.Y) / (Size / 2), r = Math.Max(1, Math.Sqrt(x * x + y * y));
            Set(now with { X = x / r, Y = y / r });
        }, () => commit(now with { X = 0, Y = 0 }));
        Pull(level, p => Set(now with { Level = Math.Clamp((p.X - 5) / (Size - 10) * 2 - 1, -1, 1) is var v && Math.Abs(v) < 0.03 ? 0 : v }), () => commit(now with { Level = 0 }));
        // Arrows move the colour, with Shift the brightness.
        IsTabStop = UseSystemFocusVisuals = true;
        KeyDown += (_, e) =>
        {
            double x = e.Key == VirtualKey.Right ? 0.02 : e.Key == VirtualKey.Left ? -0.02 : 0, y = e.Key == VirtualKey.Up ? 0.02 : e.Key == VirtualKey.Down ? -0.02 : 0;
            if (x == 0 && y == 0) return;
            e.Handled = true;
            var w = Look.Down(VirtualKey.Shift) ? now with { Level = Math.Clamp(now.Level + x + y, -1, 1) } : now with { X = now.X + x, Y = now.Y + y };
            if (w.X * w.X + w.Y * w.Y <= 1) Set(w);
        };
        KeyUp += (_, _) => { if (now != wheel) commit(now); };
        Draw();

        void Pull(UIElement on, Action<Windows.Foundation.Point> to, Action zero)
        {
            Windows.Foundation.Point? from = null;
            var moved = false;
            on.PointerPressed += (_, e) => { if (on.CapturePointer(e.Pointer)) (from, moved) = (e.GetCurrentPoint(on).Position, false); e.Handled = true; };
            on.PointerMoved += (_, e) =>
            {
                if (from is not { } f) return;
                var p = e.GetCurrentPoint(on).Position;
                if (!moved && Math.Abs(p.X - f.X) + Math.Abs(p.Y - f.Y) < 1.5) return;
                moved = true;
                to(p);
            };
            void Up(object s, PointerRoutedEventArgs e) { if (from == null) return; from = null; on.ReleasePointerCapture(e.Pointer); if (moved) commit(now); }
            on.PointerReleased += Up;
            on.PointerCaptureLost += Up;
            on.DoubleTapped += (_, _) => zero();
        }
    }

    void Draw()
    {
        Canvas.SetLeft(dot, Size / 2 + now.X * Size / 2 - 4);
        Canvas.SetTop(dot, Size / 2 - now.Y * Size / 2 - 4);
        double mid = Size / 2, x = 5 + (now.Level + 1) / 2 * (Size - 10);
        Canvas.SetLeft(knob, x - 5);
        Canvas.SetLeft(bar, Math.Min(mid, x));
        bar.Width = Math.Abs(x - mid);
        number.Text = now.Level.ToString("+0.00;-0.00;+0.00");
        number.Foreground = Look.Brush(now.Level == 0 ? "Faint" : "Gold");
    }
}

/// A curve with points to drag, as CurveView in KolorOkno.swift.
sealed partial class KrzywaBarw : UserControl
{
    const double High = 130;
    readonly Canvas face = new() { Height = High, Background = new SolidColorBrush(Microsoft.UI.Colors.Black) };
    Many<Dot> now;
    int? held;
    readonly Color colour;
    static Many<Dot> Full(Many<Dot> p) => p.Count == 0 ? [new(0, 0), new(1, 1)] : p;

    public KrzywaBarw(Many<Dot> points, Color colour, Action<Many<Dot>> live, Action<Many<Dot>> commit)
    {
        (now, this.colour) = (points, colour);
        Content = new Border { BorderBrush = Look.Brush("Line"), BorderThickness = new(1), CornerRadius = new(4), Child = face };
        HorizontalContentAlignment = HorizontalAlignment.Stretch;
        AutomationProperties.SetName(this, Tr("Krzywa"));
        Windows.Foundation.Point from = default;
        var active = false;
        face.PointerPressed += (_, e) => { if (!face.CapturePointer(e.Pointer)) return; (from, active, held) = (e.GetCurrentPoint(face).Position, true, null); now = Moved(now, from, from, face.ActualWidth, High, ref held); Draw(); e.Handled = true; };
        face.PointerMoved += (_, e) => { if (!active) return; now = Moved(now, from, e.GetCurrentPoint(face).Position, face.ActualWidth, High, ref held); Draw(); live(now); };
        void Up(object s, PointerRoutedEventArgs e) { if (!active) return; active = false; face.ReleasePointerCapture(e.Pointer); if (now != points) commit(now); }
        face.PointerReleased += Up;
        face.PointerCaptureLost += Up;
        face.SizeChanged += (_, _) => { face.Clip = new() { Rect = new(0, 0, face.ActualWidth, High) }; Draw(); };
    }

    /// Press on empty space adds a point. Dragging a middle point out of the box removes it.
    internal static Many<Dot> Moved(Many<Dot> points, Windows.Foundation.Point from, Windows.Foundation.Point to, double w, double h, ref int? held)
    {
        var p = Full(points).ToList();
        double x = Math.Clamp(to.X / w, 0, 1), y = Math.Clamp(1 - to.Y / h, 0, 1);
        if (held == null)
        {
            double sx = from.X / w, sy = 1 - from.Y / h;
            double Far(Dot d) => Math.Sqrt((d.X - sx) * (d.X - sx) + (d.Y - sy) * (d.Y - sy));
            var near = Enumerable.Range(0, p.Count).MinBy(k => Far(p[k]));
            if (Far(p[near]) < 0.09) held = near;
            else if (p.Count < 16)
            {
                var at = p.FindIndex(d => d.X > sx);
                if (at < 0) at = p.Count;
                p.Insert(at, new(Math.Clamp(sx, 0, 1), Math.Clamp(sy, 0, 1)));
                held = at;
            }
        }
        if (held is not { } i || i < 0 || i >= p.Count) return [.. p];
        if (i > 0 && i < p.Count - 1 && (to.Y < -25 || to.Y > h + 25)) { p.RemoveAt(i); held = -1; return [.. p]; }
        double low = i > 0 ? p[i - 1].X + 0.01 : 0, top = i + 1 < p.Count ? p[i + 1].X - 0.01 : 1;
        p[i] = new(Math.Min(top, Math.Max(low, x)), y);
        return [.. p];
    }

    void Draw()
    {
        var w = face.ActualWidth;
        face.Children.Clear();
        if (w < 8) return;
        foreach (var v in new[] { 0.25, 0.5, 0.75 })
        {
            face.Children.Add(new Line { X1 = w * v, X2 = w * v, Y2 = High, Stroke = Look.Grey(0.13), StrokeThickness = 1 });
            face.Children.Add(new Line { X2 = w, Y1 = High * v, Y2 = High * v, Stroke = Look.Grey(0.13), StrokeThickness = 1 });
        }
        var full = Full(now);
        var c = new Curve(full);
        face.Children.Add(new Polyline { Points = [.. Enumerable.Range(0, 81).Select(i => new Windows.Foundation.Point(i / 80.0 * w, (1 - c.At(i / 80.0)) * High))], Stroke = new SolidColorBrush(colour), StrokeThickness = 1.5 });
        foreach (var d in full)
        {
            var e = new Ellipse { Width = 8, Height = 8, Fill = new SolidColorBrush(Microsoft.UI.Colors.White) };
            Canvas.SetLeft(e, d.X * w - 4);
            Canvas.SetTop(e, (1 - d.Y) * High - 4);
            face.Children.Add(e);
        }
    }
}
