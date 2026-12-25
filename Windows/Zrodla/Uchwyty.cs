using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.UI;
using Zmora.Rdzen;

namespace Zmora;

/// Handles on the preview: the middle moves a picture, the corners scale it, the knob over it turns it. A plain clip larger than its frame is moved inside the frame.
public sealed partial class Okno
{
    enum Hand { None, Move, Scale, Turn, Frame }
    readonly Polygon outline = new() { Stroke = Look.Brush("Copper"), StrokeThickness = 1.5 };
    readonly Line stalk = new() { Stroke = Look.Brush("Copper"), StrokeThickness = 1 };
    readonly Ellipse turner = new() { Width = 13, Height = 13, Fill = Look.Brush("Head"), Stroke = new SolidColorBrush(Microsoft.UI.Colors.Black), StrokeThickness = 1 };
    readonly Rectangle[] corners = [.. Enumerable.Range(0, 4).Select(_ => new Rectangle { Width = 11, Height = 11, RadiusX = 2, RadiusY = 2, Fill = Look.Brush("Copper"), Stroke = new SolidColorBrush(Microsoft.UI.Colors.Black), StrokeThickness = 1 })];
    readonly TextBlock handText = new() { FontSize = 12 };
    Border? handNote;
    Hand hand;
    Windows.Foundation.Point handFrom;
    Placing handWas = new(), handNow = new();
    Framing frameWas = new(), frameNow = new();
    object? handsDrawn;

    /// Handles are for a picture that lies over others or that was already placed.
    bool Shaping(Clip c, Slot s) => handles && (montage.Layers.Any(l => l.Clip.Id == c.Id && !l.Sound && l.Pane == null) || !c.Covers(s));

    /// The clip that can be moved by hand now, with its slot.
    (Clip Clip, Slot Slot)? Movable
    {
        get
        {
            if (player == null || Source != null || skimming || player.Playing || tab != Tab.Clip || title != null || grab != null || Splitting || Target is not { } c || Reach(c.Id) is not { } r || Position < r.From - 0.001 || Position >= r.To) return null;
            return montage.Index(c.Id) >= 0 && montage.Hidden ? null : (c, montage.SlotOf(c.Id));
        }
    }

    /// From pixels of the film to those of the window.
    (double K, double X, double Y) OnStage(Slot s)
    {
        var k = Screen.Width / montage.Size(false).Width;
        return (k, (Stage.ActualWidth - Screen.Width) / 2 + s.Rect.X * k, (Stage.ActualHeight - Screen.Height) / 2 + s.Rect.Y * k);
    }

    static Box Laid(Clip c, Slot s, Framing f) => f.Place(c.Media.Width, c.Media.Height, s.Rect.Width, s.Rect.Height);
    /// A picture larger than its frame, so it can be moved in it.
    static bool Loose(Clip c, Slot s, Framing f) => Laid(c, s, f) is var b && (b.Width > s.Rect.Width * 1.001 || b.Height > s.Rect.Height * 1.001);

    Windows.Foundation.Point Spot(Placing p, Slot s, double u, double v)
    {
        var (k, x, y) = OnStage(s);
        var q = p.Point(u, v, s.Rect.Width, s.Rect.Height);
        return new(x + q.X * k, y + q.Y * k);
    }
    /// Handles of a large picture stay within reach at the edges of the preview.
    Windows.Foundation.Point Held(Windows.Foundation.Point p) => new(Math.Clamp(p.X, 9, Math.Max(9, Stage.ActualWidth - 9)), Math.Clamp(p.Y, 9, Math.Max(9, Stage.ActualHeight - 9)));
    Windows.Foundation.Point Knob(Placing p, Slot s)
    {
        Windows.Foundation.Point top = Spot(p, s, 0.5, 0), mid = Spot(p, s, 0.5, 0.5);
        var far = Math.Max(1, Math.Sqrt(Math.Pow(top.X - mid.X, 2) + Math.Pow(top.Y - mid.Y, 2)));
        return Held(new(top.X + (top.X - mid.X) / far * 24, top.Y + (top.Y - mid.Y) / far * 24));
    }
    static (double, double)[] Ends => [(0, 0), (1, 0), (1, 1), (0, 1)];

    /// The moment of a clip's recording under the needle.
    double Moment(Clip c) => Math.Clamp(c.Source(Position - (montage.Index(c.Id) is >= 0 and var i ? montage.Start(i) : montage.Origin(montage.Layers.First(l => l.Clip.Id == c.Id)))), c.Start, c.End);
    Follow? Way(Clip c) => Follow.Of(c, Zyroskop.Take(c, montage.Beyond(c), false));
    /// Where the whole picture of a clip lies in the window now. Nothing when it is not on the screen, or turned: a straight frame would lie in a wrong place.
    Box? Sight(Clip c)
    {
        if (player == null || Source != null || skimming || grab != null || Splitting || Reach(c.Id) is not { } r || Position < r.From - 0.001 || Position >= r.To) return null;
        var s = montage.SlotOf(c.Id);
        var v = c.Place(s);
        if (v.Turn != 0 || v.Mirror) return null;
        var (k, x, y) = OnStage(s);
        var b = Laid(c, s, c.Aimed(c.Frame(s.Key, Math.Clamp((Position - r.From) / c.Length, 0, 1)), Way(c), Moment(c), s.Rect.Width, s.Rect.Height));
        double midX = s.Rect.Width / 2, midY = s.Rect.Height / 2;
        return new(x + (midX + (b.X - midX) * v.Scale + v.X * s.Rect.Width) * k, y + (midY + (b.Y - midY) * v.Scale + v.Y * s.Rect.Height) * k, b.Width * v.Scale * k, b.Height * v.Scale * k);
    }

    void DrawHands()
    {
        if (DrawTrail() || DrawMask()) return;
        var on = Movable;
        var shaped = on is { } o && Shaping(o.Clip, o.Slot);
        var p = on is not { } x ? new() : hand is Hand.Move or Hand.Scale or Hand.Turn ? handNow : x.Clip.Place(x.Slot);
        var key = (on?.Clip.Id, on?.Slot, shaped, p, hand, Stage.ActualWidth, Stage.ActualHeight, Screen.Width, on is { } z && !z.Clip.FrameFollows && Loose(z.Clip, z.Slot, FramingNow(z.Clip, z.Slot)));
        if (key.Equals(handsDrawn)) return;
        handsDrawn = key;
        Hands.IsHitTestVisible = on != null && (shaped || key.Item9);
        Hands.Children.Clear();
        if (on is not { } now || !shaped) return;
        Hands.Clip = new() { Rect = new(0, 0, Stage.ActualWidth, Stage.ActualHeight) };
        var s = now.Slot;
        outline.Points = [.. Ends.Select(e => Spot(p, s, e.Item1, e.Item2))];
        var knob = Knob(p, s);
        var top = Held(Spot(p, s, 0.5, 0));
        (stalk.X1, stalk.Y1, stalk.X2, stalk.Y2) = (top.X, top.Y, knob.X, knob.Y);
        Hands.Children.Add(outline);
        Hands.Children.Add(stalk);
        void Put(FrameworkElement e, Windows.Foundation.Point at, double size) { Canvas.SetLeft(e, at.X - size / 2); Canvas.SetTop(e, at.Y - size / 2); Hands.Children.Add(e); }
        for (var i = 0; i < 4; i++) Put(corners[i], Held(outline.Points[i]), 11);
        Put(turner, knob, 13);
        if (hand is Hand.None or Hand.Frame) return;
        handText.Text = $"{Math.Round(p.Scale * 100)}%   {Math.Round(p.Turn)}°";
        handNote ??= new() { Background = new SolidColorBrush(Color.FromArgb(190, 0, 0, 0)), CornerRadius = new(10), Padding = new(8, 3, 8, 3), Child = handText };
        var mid = Held(Spot(p, s, 0.5, 0.5));
        Put(handNote, new(mid.X - 30, mid.Y - 10), 0);
    }

    void HandPressed(object sender, PointerRoutedEventArgs e)
    {
        if (PointPressed(e) || MaskPressed(e)) return;
        var at = e.GetCurrentPoint(Hands);
        if (!at.Properties.IsLeftButtonPressed || Movable is not { } now) return;
        var (c, s) = now;
        var p = at.Position;
        var v = c.Place(s);
        bool Near(Windows.Foundation.Point q, double by) => Math.Abs(p.X - q.X) <= by && Math.Abs(p.Y - q.Y) <= by;
        var found = Hand.None;
        if (Shaping(c, s))
        {
            var (k, _, _) = OnStage(s);
            var mid = Spot(v, s, 0.5, 0.5);
            double a = -v.Turn * Math.PI / 180, dx = p.X - mid.X, dy = p.Y - mid.Y, x = dx * Math.Cos(a) - dy * Math.Sin(a), y = dx * Math.Sin(a) + dy * Math.Cos(a);
            if (Near(Knob(v, s), 12)) found = Hand.Turn;
            else if (Ends.Any(q => Near(Held(Spot(v, s, q.Item1, q.Item2)), 12))) found = Hand.Scale;
            else if (Math.Abs(x) <= s.Rect.Width * k * v.Scale / 2 && Math.Abs(y) <= s.Rect.Height * k * v.Scale / 2) found = Hand.Move;
        }
        else if (!c.FrameFollows && Loose(c, s, FramingNow(c, s))) found = Hand.Frame;
        PlayButton.Focus(FocusState.Programmatic);
        if (found == Hand.None || !Hands.CapturePointer(e.Pointer)) return;
        (hand, handFrom, handWas, handNow) = (found, p, v, v);
        frameWas = frameNow = FramingNow(c, s);
        e.Handled = true;
    }

    void HandMoved(object sender, PointerRoutedEventArgs e)
    {
        if (PointDragged(e) || MaskDragged(e)) return;
        if (hand == Hand.None || Movable is not { } now) return;
        var (c, s) = now;
        var p = e.GetCurrentPoint(Hands).Position;
        var (k, _, _) = OnStage(s);
        double w = s.Rect.Width * k, h = s.Rect.Height * k;
        if (hand == Hand.Frame)
        {
            var b = Laid(c, s, frameWas);
            double spareX = b.Width * k - w, spareY = b.Height * k - h;
            frameNow = frameWas with
            {
                X = spareX > 1 ? Math.Clamp(frameWas.X - (p.X - handFrom.X) / spareX, 0, 1) : frameWas.X,
                Y = spareY > 1 ? Math.Clamp(frameWas.Y - (p.Y - handFrom.Y) / spareY, 0, 1) : frameWas.Y
            };
            Live(c.Id, x => Framed(x, s, frameNow));
            return;
        }
        var mid = Spot(handWas, s, 0.5, 0.5);
        double Far(Windows.Foundation.Point q) => Math.Sqrt(Math.Pow(q.X - mid.X, 2) + Math.Pow(q.Y - mid.Y, 2));
        double Angle(Windows.Foundation.Point q) => Math.Atan2(q.Y - mid.Y, q.X - mid.X) * 180 / Math.PI;
        // The middle and the edges of the frame catch a moving picture.
        double Caught(double t)
        {
            var edge = Math.Abs(1 - handWas.Scale) / 2;
            foreach (var x in handWas.Turn == 0 ? new[] { 0, -edge, edge } : [0.0]) if (Math.Abs(t - x) < 0.012) return x;
            return Math.Clamp(t, -1.5, 1.5);
        }
        handNow = hand switch
        {
            Hand.Move => handWas with { X = Caught(handWas.X + (p.X - handFrom.X) / w), Y = Caught(handWas.Y + (p.Y - handFrom.Y) / h) },
            Hand.Turn => handWas with { Turn = Placing.Settled(handWas.Turn + Angle(p) - Angle(handFrom)) },
            _ => handWas with { Scale = Math.Clamp(handWas.Scale * Far(p) / Math.Max(6, Far(handFrom)), Placing.Small, Placing.Large) is var z && Math.Abs(z - 1) < 0.015 ? 1 : z }
        };
        Live(c.Id, x => x.With(s, handNow));
        DrawHands();
    }

    void HandReleased(object sender, PointerRoutedEventArgs e)
    {
        if (PointReleased(e) || MaskReleased(e)) return;
        if (hand == Hand.None) return;
        var what = hand;
        hand = Hand.None;
        Hands.ReleasePointerCapture(e.Pointer);
        if (Movable is not { } now) return;
        var (c, s) = now;
        if (what == Hand.Frame) { if (frameNow != frameWas) Alter(c.Id, x => Framed(x, s, frameNow)); }
        else if (handNow != handWas) Alter(c.Id, x => x.With(s, handNow));
        DrawHands();
    }
}
