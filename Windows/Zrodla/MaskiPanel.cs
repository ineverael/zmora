using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Zmora.Rdzen;
using Shape = Microsoft.UI.Xaml.Shapes.Shape;
using Point = Windows.Foundation.Point;

namespace Zmora;

/// Places in the picture with a colour of their own: the panel, and the outline on the preview. As MaskiOkno.swift.
public sealed partial class Okno
{
    Mask? maskNow;                              // under the mouse, not yet in history
    (int Spot, double X, double Y)? maskHeld;   // the handle that is dragged, and how far from its middle it was caught

    void SetMask(Guid id, int i, Func<Mask, Mask> f) => Recolour(id, g => i < g.Masks.Count ? g with { Masks = g.Masks.With(i, f(g.Masks[i])) } : g, true);
    void TryMask(Guid id, int i, Mask m)
    {
        maskNow = m;
        Colouring(id, g => i < g.Masks.Count ? g with { Masks = g.Masks.With(i, m) } : g, true);
        DrawHands();
    }

    void ShowMasks(Clip clip, Grade side)
    {
        var id = clip.Id;
        var n = side.Masks;
        var on = MaskOf(clip);
        void New(bool oval)
        {
            maskOn = (id, n.Count);
            Recolour(id, g => g with { Masks = g.Masks.Add(Mask.Fresh(oval)) }, true);
        }
        Add(Look.Rule(), Sides(Look.Heading(Tr("Gdzie")), Look.Row(Look.Key(Tr("+ Gradient"), () => New(false), Tr("Przejście przez kadr, np. samo niebo"), n.Count < Mask.Most), Look.Key(Tr("+ Owal"), () => New(true), Tr("Miejsce w kadrze, np. twarz"), n.Count < Mask.Most))));
        Button Place(string text, int? k, string name)
        {
            var b = Named(Look.Key(text, () => { maskOn = k is { } i ? (id, i) : null; ShowInspector(); DrawHands(); }, name), name);
            if (on == k) { (b.Background, b.Foreground) = (Look.Brush("SteelFace"), Look.Brush("Dark")); AutomationProperties.SetItemStatus(b, Tr("wybrane")); }
            return b;
        }
        Add(Look.Row([Place(Tr("Cały kadr"), null, Tr("Cały kadr")), .. n.Select((m, k) => Place($"{(m.Oval ? "⬭" : "◨")} {k + 1}", k, Tr($"Maska {k + 1}, {Tr(m.Title)}")))]));
        if (on is not { } i) return;
        var mask = n[i];
        var fresh = Mask.Fresh(mask.Oval);
        Dial Knob(string title, Func<Mask, double> get, Func<Mask, double, Mask> set, double low = 0, double high = 1, bool degrees = false) => new()
        {
            Title = title, Value = get(mask), Low = low, High = high, Standard = get(fresh), Times = degrees ? 1 : 100, Format = degrees ? v => $"{Math.Round(v)}°" : Percent,
            Live = v => TryMask(id, i, set(mask, v)), Commit = v => SetMask(id, i, x => set(x, v))
        };
        List<UIElement> knobs = [Knob(Tr("Poziomo"), m => m.X, (m, v) => m with { X = v }), Knob(Tr("Pionowo"), m => m.Y, (m, v) => m with { Y = v }), Knob(Tr("Miękkość"), m => m.Soft, (m, v) => m with { Soft = v }), Knob(Tr("Kąt"), m => m.Angle, (m, v) => m with { Angle = v }, -180, 180, true)];
        if (mask.Oval) knobs.AddRange([Knob(Tr("Szerokość"), m => m.Width, (m, v) => m with { Width = v }, 0.05, 2), Knob(Tr("Wysokość"), m => m.Height, (m, v) => m with { Height = v }, 0.05, 2)]);
        Add(Look.Knobs(3, [.. knobs]));
        Add(Look.Row(Look.Switch(Tr("Odwróć"), mask.Invert, v => SetMask(id, i, x => x with { Invert = v })), Look.Key(Tr("Usuń"), () => { maskOn = null; Recolour(id, g => g with { Masks = g.Masks.Without(i) }, true); }, Tr($"Usuń maskę {i + 1} razem z jej korekcją"))));
        ShowMaskTrack(clip, mask, i);
        Add(Look.Small((clip.GradeEnd == null ? "" : Tr("Maska może mieć inne miejsce na początku i na końcu ujęcia. ")) + Tr("Ustaw maskę kółkami na podglądzie. Pokrętła poniżej zmieniają tylko to miejsce.")));
    }

    // MARK: outline on the preview

    /// The mask that can be moved now, as it is seen, and where the whole picture of its clip lies in the window.
    (Clip Clip, int Index, Mask Mask, Box At)? MaskSeen
    {
        get
        {
            if (player is not { Playing: false } || tab != Tab.Colour || Painted is not { } c || MaskOf(c) is not { } i || Sight(c) is not { } at) return null;
            var m = maskNow ?? Shade(c).Masks[i];
            return (c, i, m.Follow == true && Way(c) is { } way ? way.On(m, Moment(c)) : m, at);
        }
    }

    /// The first handle is the middle. A gradient has one more, on the side it changes. An oval has its two radii.
    internal static Point[] MaskSpots(Mask m, Box r)
    {
        double x = r.X + m.X * r.Width, y = r.Y + m.Y * r.Height, a = m.Angle * Math.PI / 180, s = Math.Sin(a), c = Math.Cos(a);
        if (!m.Oval) { var k = Math.Max(0.06, m.Firm / 2) * r.Height * (m.Invert ? -1 : 1); return [new(x, y), new(x + s * k, y - c * k)]; }
        double w = m.Width * r.Width / 2, h = m.Height * r.Height / 2;
        return [new(x, y), new(x + c * w, y + s * w), new(x - s * h, y + c * h)];
    }
    internal static Mask MaskMoved(Mask m, int spot, double x, double y, Box r)
    {
        if (spot == 0) return m with { X = Math.Clamp((x - r.X) / r.Width, 0, 1), Y = Math.Clamp((y - r.Y) / r.Height, 0, 1) };
        double vx = x - r.X - m.X * r.Width, vy = y - r.Y - m.Y * r.Height, far = Math.Sqrt(vx * vx + vy * vy), a = m.Angle * Math.PI / 180;
        if (far <= 2) return m;
        // Right angles are easy to hit.
        static double Turn(double raw)
        {
            double d = raw * 180 / Math.PI, square = Math.Round(d / 90) * 90;
            if (Math.Abs(d - square) < 3) d = square;
            return d > 180 ? d - 360 : d < -180 ? d + 360 : d;
        }
        if (!m.Oval) { if (m.Invert) (vx, vy) = (-vx, -vy); return m with { Angle = Turn(Math.Atan2(vx, -vy)), Soft = Math.Clamp(far * 2 / r.Height, 0, 1) }; }
        if (spot == 1) return m with { Angle = Turn(Math.Atan2(vy, vx)), Width = Math.Clamp(far * 2 / r.Width, 0.05, 2) };
        return m with { Height = Math.Clamp(Math.Abs(vy * Math.Cos(a) - vx * Math.Sin(a)) * 2 / r.Height, 0.05, 2) };
    }

    /// True when the preview belongs to a mask.
    bool DrawMask()
    {
        if (MaskSeen is not { } now) return false;
        var (m, r) = (now.Mask, now.At);
        object key = (now.Clip.Id, now.Index, m, r, Stage.ActualWidth, Stage.ActualHeight);
        if (key.Equals(handsDrawn)) return true;
        handsDrawn = key;
        Hands.IsHitTestVisible = true;
        Hands.Children.Clear();
        Hands.Clip = new() { Rect = new(0, 0, Stage.ActualWidth, Stage.ActualHeight) };
        Brush black = new SolidColorBrush(Windows.UI.Color.FromArgb(150, 0, 0, 0)), white = new SolidColorBrush(Windows.UI.Color.FromArgb(230, 255, 255, 255));
        // Every line twice, so it is seen on any picture.
        void Twice(Func<Shape> make, bool dashed)
        {
            foreach (var (brush, thick) in new[] { (black, 3.0), (white, 1.0) })
            {
                var s = make();
                (s.Stroke, s.StrokeThickness) = (brush, thick);
                if (dashed && thick == 1) s.StrokeDashArray = [5, 4];
                Hands.Children.Add(s);
            }
        }
        var spots = MaskSpots(m, r);
        double a = m.Angle * Math.PI / 180, sin = Math.Sin(a), cos = Math.Cos(a), far = r.Width + r.Height;
        if (!m.Oval)
            foreach (var k in new[] { -0.5, 0, 0.5 })
            {
                double d = k * m.Firm * r.Height, x = spots[0].X + sin * d, y = spots[0].Y - cos * d;
                Twice(() => new Line { X1 = x - cos * far, Y1 = y - sin * far, X2 = x + cos * far, Y2 = y + sin * far }, k != 0);
            }
        else
            foreach (var k in new[] { 1, 1 - m.Firm }.Where(k => k > 0.02))
                Twice(() =>
                {
                    double w = m.Width * r.Width * k, h = m.Height * r.Height * k;
                    var e = new Ellipse { Width = w, Height = h, RenderTransform = new RotateTransform { Angle = m.Angle, CenterX = w / 2, CenterY = h / 2 } };
                    Canvas.SetLeft(e, spots[0].X - w / 2);
                    Canvas.SetTop(e, spots[0].Y - h / 2);
                    return e;
                }, k < 1);
        foreach (var p in spots.Skip(1)) Hands.Children.Add(new Line { X1 = spots[0].X, Y1 = spots[0].Y, X2 = p.X, Y2 = p.Y, Stroke = white, StrokeThickness = 1, Opacity = 0.55 });
        for (var i = 0; i < spots.Length; i++)
        {
            var e = new Ellipse { Width = 12, Height = 12, Fill = i == 0 ? Look.Brush("Copper") : new SolidColorBrush(Microsoft.UI.Colors.White), Stroke = new SolidColorBrush(Microsoft.UI.Colors.Black), StrokeThickness = 1 };
            Canvas.SetLeft(e, spots[i].X - 6);
            Canvas.SetTop(e, spots[i].Y - 6);
            Hands.Children.Add(e);
        }
        return true;
    }

    bool MaskPressed(PointerRoutedEventArgs e)
    {
        if (MaskSeen is not { } now) return false;
        var p = e.GetCurrentPoint(Hands).Position;
        var spots = MaskSpots(now.Mask, now.At);
        double Far(Point q) => Math.Sqrt((q.X - p.X) * (q.X - p.X) + (q.Y - p.Y) * (q.Y - p.Y));
        var near = Enumerable.Range(0, spots.Length).MinBy(i => Far(spots[i]));
        if (Far(spots[near]) < 16 && Hands.CapturePointer(e.Pointer)) maskHeld = (near, spots[near].X - p.X, spots[near].Y - p.Y);
        return true;
    }
    bool MaskDragged(PointerRoutedEventArgs e)
    {
        if (maskHeld is not { } h || MaskSeen is not { } now) return false;
        var p = e.GetCurrentPoint(Hands).Position;
        var m = MaskMoved(now.Mask, h.Spot, p.X + h.X, p.Y + h.Y, now.At);
        TryMask(now.Clip.Id, now.Index, m.Follow == true && Way(now.Clip) is { } way ? way.Back(m, Moment(now.Clip)) : m);
        return true;
    }
    bool MaskReleased(PointerRoutedEventArgs e)
    {
        if (maskHeld == null) return false;
        maskHeld = null;
        Hands.ReleasePointerCapture(e.Pointer);
        if (MaskSeen is { } now && maskNow is { } m) SetMask(now.Clip.Id, now.Index, x => m with { Grade = x.Grade });
        maskNow = null;
        return true;
    }
}
