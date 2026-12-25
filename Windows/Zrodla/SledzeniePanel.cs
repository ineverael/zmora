using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Zmora.Rdzen;

namespace Zmora;

/// Pointing at an object, following it, and what goes with it. As SledzenieOkno.swift.
public sealed partial class Okno
{
    sealed class Chase(Guid clip)
    {
        public readonly Guid Clip = clip;
        public readonly CancellationTokenSource Stop = new();
        public double Part;
        public string Stage = "Śledzę obiekt";
    }
    Chase? chase;
    Guid? pointing;                                                             // the clip in which an object is being outlined
    (Windows.Foundation.Point From, Windows.Foundation.Point To)? outlined;     // pixels of the preview

    void ShowTrack(Clip c)
    {
        var id = c.Id;
        Add(Look.Rule(), Look.Heading("Śledzenie obiektu"));
        if (ShowChase(id)) return;
        var free = chase == null;
        List<UIElement> keys = [Look.Key("Śledź osobę", () => FollowPerson(id), "Bierze największą osobę widoczną pod głowicą", free),
            pointing == id ? Look.Key("Anuluj", () => Point(null)) : Look.Key("Zaznacz obiekt", () => Point(id), "Obrysuj obiekt na podglądzie", free)];
        if (c.Trail != null) keys.Add(Look.Key("Usuń ślad", () => Alter(id, x => x.Untracked)));
        Add(Look.Row([.. keys]));
        if (pointing == id) { Add(Look.Small("Obrysuj obiekt na podglądzie, ciasno wokół niego.")); return; }
        if (c.Trail is not { } t) { Add(Look.Small("Ustaw głowicę tam, gdzie obiekt dobrze widać. Kadr, środek pędu albo maska pójdą potem za nim.")); return; }
        Add(Look.Switch("Kadr jedzie za obiektem", c.FrameFollows, on => Alter(id, x => x with { FrameFollows = on })));
        var s = montage.SlotOf(id);
        if (c.FrameFollows && !Loose(c, s, FramingNow(c, s))) Add(Warned("Obraz nie ma zapasu. Powiększ kadr albo wybierz format 9:16."));
        var spot = Look.Switch("Środek pędu idzie za obiektem", c.SpotFollows, on => Alter(id, x => x.Tie(Zyroskop.Take(x, montage.Beyond(x), false), Moment(c), null, on)));
        spot.IsEnabled = c.SpotFollows || c.Rush > 0 || c.RushEnd > 0;
        Add(spot, Look.Small("Maskę przypniesz w zakładce Kolor, przy masce."));
        if (t.LostIn(c) is { } gone) Add(Look.Small($"Obiekt widać do {Clock(gone)} ujęcia. Dalej wszystko stoi w ostatnim miejscu."));
    }

    /// The same trail for a place with its own colour.
    void ShowMaskTrack(Clip c, Mask m, int i)
    {
        if (!m.Oval && m.Follow != true || ShowChase(c.Id)) return;
        var id = c.Id;
        if (c.Trail != null) Add(Look.Switch("Maska idzie za obiektem", m.Follow == true, on => Paint(x => x.Change(id, k => k.Tie(Zyroskop.Take(k, montage.Beyond(k), false), Moment(c), i, on)))));
        else Add(Look.Row(Look.Key("Śledź to miejsce", () =>
        {
            if (Sight(c) == null) { Note("Ustaw głowicę na tym ujęciu."); return; }
            Start(c, Recorded(c, new(m.X - m.Width / 2, m.Y - m.Height / 2, m.Width, m.Height)), i);
        }, "Maska pójdzie za tym, co teraz obejmuje", chase == null)));
    }

    /// True while this clip is being looked through.
    bool ShowChase(Guid id)
    {
        if (chase is not { } now || now.Clip != id) return false;
        string Line() => now.Stage + (now.Part > 0 ? $"  •  {now.Part * 100:0}%" : "…");
        var line = Look.Small(Line());
        Add(line, Look.Row(Look.Key("Przerwij", now.Stop.Cancel)));
        var clock = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(200) };
        clock.Tick += (_, _) => line.Text = Line();
        line.Loaded += (_, _) => clock.Start();
        line.Unloaded += (_, _) => clock.Stop();
        return true;
    }

    void Point(Guid? id)
    {
        if (id != null)
        {
            player?.Pause();
            if (montage.ClipOf(id.Value) is not { } c || Sight(c) == null) { Note("Ustaw głowicę na tym ujęciu. Obraz nie może być obrócony ani odbity."); return; }
        }
        (pointing, outlined, handsDrawn) = (id, null, null);
        ShowInspector();
        DrawHands();
    }

    /// A box of the finished picture in the recording, which has not been steadied yet.
    Box Recorded(Clip c, Box b)
    {
        var (x, y, k) = Follow.Recorded(c.Media, Zyroskop.Take(c, montage.Beyond(c), false), b.X + b.Width / 2, b.Y + b.Height / 2, Moment(c));
        return new(x - b.Width * k / 2, y - b.Height * k / 2, b.Width * k, b.Height * k);
    }

    void FollowPerson(Guid id)
    {
        player?.Pause();
        if (montage.ClipOf(id) is not { } c || Reach(id) is not { } r || Position < r.From - 0.001 || Position > r.To) { Note("Ustaw głowicę na tym ujęciu."); return; }
        Start(c, null, null);
    }

    /// box: what to follow, nothing for the largest person. mask: the one that is to go with it.
    async void Start(Clip c, Box? box, int? mask)
    {
        if (chase != null) return;
        var t = Moment(c);
        var now = chase = new(c.Id) { Stage = box == null ? "Szukam osoby" : "Śledzę obiekt" };
        (pointing, outlined, handsDrawn) = (null, null, null);
        ShowInspector();
        DrawHands();
        try
        {
            var trail = await Task.Run(() =>
            {
                var what = box ?? Tracker.Person(c.Media, t) ?? throw new Failure("Nie widać osoby. Zaznacz obiekt ręcznie.");
                now.Stage = "Śledzę obiekt";
                return Tracker.Follow(c.Media, c.Start - 0.5, c.End + 0.5, t, what, v => now.Part = v, now.Stop.Token);
            });
            chase = null;
            // A trim or a cut leaves it good, as long as it was measured that far.
            if (gone || montage.ClipOf(c.Id) is not { } same || same.Media.Path != c.Media.Path || same.Start < c.Start - 0.5 || same.End > c.End + 0.5) { if (!gone) Note("Ujęcie się zmieniło, śledzenie odrzucono."); return; }
            Clip Set(Clip x) => x.Tracked(trail, Zyroskop.Take(x, montage.Beyond(x), false), trail.From, mask);
            if (mask == null) Alter(c.Id, Set); else Paint(m => m.Change(c.Id, Set));
            Note(mask == null ? "Ślad gotowy. Wybierz, co ma iść za obiektem." : "Maska idzie za obiektem.");
        }
        catch (OperationCanceledException) { if (!gone) Note("Przerwano śledzenie."); }
        catch (Exception e) when (e is Failure or SharpGen.Runtime.SharpGenException or IOException or UnauthorizedAccessException) { if (!gone) Tell(e is Failure ? e.Message : "Śledzenie się nie udało. Wskaż obiekt jeszcze raz.", Microsoft.UI.Xaml.Controls.InfoBarSeverity.Informational); }
        finally
        {
            chase = null;
            if (!gone) { ShowInspector(); DrawHands(); }
        }
    }
    bool gone;      // the window is closed

    // MARK: on the preview

    /// The clip in which the mouse draws now, and where its picture lies.
    (Clip Clip, Box At)? Pointed => pointing is { } id && player is { Playing: false } && tab == Tab.Clip && title == null && Target is { } c && c.Id == id && Sight(c) is { } at ? (c, at) : null;

    static Box Between(Windows.Foundation.Point a, Windows.Foundation.Point b) => new(Math.Min(a.X, b.X), Math.Min(a.Y, b.Y), Math.Abs(a.X - b.X), Math.Abs(a.Y - b.Y));

    /// True when the preview belongs to pointing at an object. The place of a known one is only drawn under the handles.
    bool DrawTrail()
    {
        if (Pointed is not { } now)
        {
            DrawTraced();
            return false;
        }
        Traced.Children.Clear();
        traced = null;
        object key = (now, outlined, Stage.ActualWidth, Stage.ActualHeight);
        if (key.Equals(handsDrawn)) return true;
        handsDrawn = key;
        Hands.IsHitTestVisible = true;
        Hands.Children.Clear();
        Hands.Clip = new() { Rect = new(0, 0, Stage.ActualWidth, Stage.ActualHeight) };
        Hands.Children.Add(new Rectangle { Width = Stage.ActualWidth, Height = Stage.ActualHeight, Fill = new SolidColorBrush(Windows.UI.Color.FromArgb(90, 0, 0, 0)) });
        if (outlined is { } o) Hands.Children.Add(Framed(Between(o.From, o.To), false));
        return true;
    }
    object? traced;
    void DrawTraced()
    {
        Box? box = player is { Playing: false } && tab == Tab.Clip && title == null && Target is { Trail: not null } c && Sight(c) is { } r && Way(c)?.Outline(Moment(c)) is { } b
            ? new(r.X + b.X * r.Width, r.Y + b.Y * r.Height, b.Width * r.Width, b.Height * r.Height) : null;
        if (Equals(box, traced)) return;
        traced = box;
        Traced.Children.Clear();
        Traced.Clip = new() { Rect = new(0, 0, Stage.ActualWidth, Stage.ActualHeight) };
        if (box is { } at) Traced.Children.Add(Framed(at, true));
    }
    static Rectangle Framed(Box b, bool dashed)
    {
        var r = new Rectangle { Width = b.Width, Height = b.Height, Stroke = Look.Brush("Copper"), StrokeThickness = 1.5 };
        if (dashed) r.StrokeDashArray = [4, 3];
        Canvas.SetLeft(r, b.X);
        Canvas.SetTop(r, b.Y);
        return r;
    }

    bool PointPressed(PointerRoutedEventArgs e)
    {
        if (Pointed == null) return false;
        var p = e.GetCurrentPoint(Hands);
        if (p.Properties.IsLeftButtonPressed && Hands.CapturePointer(e.Pointer)) outlined = (p.Position, p.Position);
        e.Handled = true;
        return true;
    }
    bool PointDragged(PointerRoutedEventArgs e)
    {
        if (outlined is not { } o || Pointed == null) return false;
        outlined = (o.From, e.GetCurrentPoint(Hands).Position);
        DrawHands();
        return true;
    }
    bool PointReleased(PointerRoutedEventArgs e)
    {
        if (outlined is not { } o) return false;
        // Letting the mouse go calls this once more.
        outlined = null;
        Hands.ReleasePointerCapture(e.Pointer);
        Take(Between(o.From, o.To));
        return true;
    }
    /// b: pixels of the preview.
    void Take(Box b)
    {
        if (Pointed is not { } now) return;
        var r = now.At;
        double x0 = Math.Clamp((b.X - r.X) / r.Width, 0, 1), y0 = Math.Clamp((b.Y - r.Y) / r.Height, 0, 1), x1 = Math.Clamp((b.Right - r.X) / r.Width, 0, 1), y1 = Math.Clamp((b.Bottom - r.Y) / r.Height, 0, 1);
        if (x1 - x0 < 0.015 || y1 - y0 < 0.015) { Note("Zaznacz większy prostokąt wokół obiektu."); DrawHands(); return; }
        Start(now.Clip, Recorded(now.Clip, new(x0, y0, x1 - x0, y1 - y0)), null);
    }
}
