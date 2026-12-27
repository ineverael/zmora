using Microsoft.UI.Input;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.ApplicationModel.DataTransfer;
using Windows.UI;
using Zmora.Rdzen;

namespace Zmora;

/// Only a panel of one's own may change the cursor.
public sealed partial class AxisGrid : Grid
{
    InputSystemCursorShape shape = InputSystemCursorShape.Arrow;
    public void Point(InputSystemCursorShape s)
    {
        if (s == shape) return;
        shape = s;
        ProtectedCursor = InputSystemCursor.Create(s);
    }
}

/// The axis, with rows as on the Mac: ruler, bars, titles, overlays, clips, sounds.
public sealed partial class Okno
{
    enum Kind { Needle, Mark, Title, Bars, Layer, Clip }
    enum Side { Whole, Start, End, Slip, Roll }
    enum Tool { Plain, Blade, Slip, Roll }

    /// What the mouse holds. The montage changes at once, but it is an edit only when the button is released.
    sealed class Grab
    {
        public required Kind Kind;
        public required Side Side;
        public Guid Id;
        public double X, Y, Unit;
        public bool Moved, Resume;
        public int Roll;                    // the cut that moves is before this clip
        // Rows as they were when it was taken, because they move while it is carried.
        public double MainY;
        public int Over, Under;
        public required Montage Before;
    }

    sealed class Block
    {
        public readonly Border Frame = new() { CornerRadius = new(4), BorderThickness = new(1) };
        public readonly Canvas Strip = new(), Wave = new() { VerticalAlignment = VerticalAlignment.Bottom, Margin = new(1, 0, 1, 1) };
        public readonly TextBlock Number = new() { FontSize = 10, FontWeight = Microsoft.UI.Text.FontWeights.Bold, VerticalAlignment = VerticalAlignment.Center };
        public readonly TextBlock Name = new() { FontSize = 11, TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center };
        public readonly StackPanel Words = new() { Orientation = Orientation.Horizontal, Spacing = 5, Padding = new(5, 0, 5, 0) };
        public Clip? Clip;
        public bool Sound;
        public object? Drawn;       // for what the pictures and the wave were made
        public Block()
        {
            Words.Children.Add(Number);
            Words.Children.Add(Name);
            Frame.Child = new Grid { Children = { Strip, Wave, Words } };
        }
    }

    const double RulerHigh = 20, Low = 30, LineHigh = 22, Belt = 16;
    static readonly Brush WordsOver = new SolidColorBrush(Color.FromArgb(150, 0, 0, 0));

    Grab? grab;
    readonly Dictionary<Guid, Block> blocks = [];
    List<List<(Title Title, double From, double To)>> captions = [];
    Dictionary<Guid, int> over = [], under = [];
    double unit = 1, mainY, tall, wordsY = RulerHigh, zoom = 1, least = 0.25;
    Tool tool;
    DispatcherTimer? late;

    static int Count(Dictionary<Guid, int> rows) => rows.Count > 0 ? rows.Values.Max() + 1 : 0;
    double RowY(bool sound, int row) => sound ? mainY + tall + 4 + row * (Low + 3) : mainY - (row + 1) * (Low + 3);
    /// Music alone sets the scale while there are no clips yet.
    double Scale => montage.Clips.Count > 0 ? montage.Length : montage.Layers.Select(l => l.At + l.Clip.Length).DefaultIfEmpty(0).Max();
    double Beyond(Layer l) => montage.Clips.Count == 0 ? 0 : Math.Max(0, montage.Origin(l) + l.Clip.Length - montage.Length);

    void AxisSized(object sender, SizeChangedEventArgs e) => DrawAxis();
    void RailSized(object sender, SizeChangedEventArgs e) => RailFrame.Clip = new() { Rect = new(0, 0, e.NewSize.Width, e.NewSize.Height) };
    void AxisScrolled(object? sender, ScrollViewerViewChangedEventArgs e) => RailAt.Y = -AxisScroll.VerticalOffset;
    void Zoomed(object sender, Microsoft.UI.Xaml.Controls.Primitives.RangeBaseValueChangedEventArgs e)
    {
        if (filling || AxisScroll == null || montage.Clips.Count == 0) return;
        zoom = Skala.At(e.NewValue, least);
        // The needle stays where it was on the screen.
        var place = Position * unit - AxisScroll.HorizontalOffset;
        DrawAxis();
        Axis.UpdateLayout();
        if (place >= 0 && place <= AxisScroll.ActualWidth) AxisScroll.ChangeView(Math.Max(0, Position * unit - place), null, null, true);
    }

    void WholeFilm(object sender, RoutedEventArgs e) { zoom = 1; DrawAxis(); }

    void Take(Tool t)
    {
        tool = t;
        Razor.Visibility = Visibility.Collapsed;
        foreach (var (b, i) in ToolKeys.Children.Cast<Button>().Select((b, i) => (b, i)))
        {
            if (i == (int)t) (b.Background, b.Foreground) = (Look.Brush("SteelFace"), Look.Brush("Dark"));
            else { b.ClearValue(Control.BackgroundProperty); b.ClearValue(Control.ForegroundProperty); }
            AutomationProperties.SetItemStatus(b, i == (int)t ? Tr("wybrane") : "");
        }
    }
    void ToolTaken(object sender, RoutedEventArgs e) => Take((Tool)ToolKeys.Children.IndexOf((UIElement)sender));

    void DrawAxis()
    {
        double wide = AxisScroll.ActualWidth, high = AxisScroll.ActualHeight, length = Math.Max(Math.Max(Scale, 0.001), plans.Select(p => p.To).DefaultIfEmpty(0).Max());
        if (wide < 60 || high < 40) return;
        var tail = montage.Layers.Any(l => Beyond(l) > 0.05) ? 90.0 : 0;
        tall = 62 + Math.Min(68, Math.Max(0, AxisRow.Height.Value - 190) * 0.5);
        // One clip can shrink to about a square.
        least = Skala.Least(montage.Clips.Count, tall, wide);
        zoom = Math.Max(zoom, least);
        var was = filling;
        filling = true;
        Zoom.Value = Skala.Place(zoom, least);
        filling = was;
        unit = grab?.Unit ?? (wide - tail - 2) * zoom / length;
        (over, under) = (montage.Rows(false), montage.Rows(true));
        captions = [];
        foreach (var t in montage.Titles.Select(t => (Title: t, At: montage.Shown(t))).Where(x => x.At != null).OrderBy(x => x.At!.Value.From))
        {
            var (from, to) = t.At!.Value;
            var row = captions.Find(r => r[^1].To <= from + 0.001);
            if (row == null) captions.Add(row = []);
            row.Add((t.Title, from, to));
        }
        wordsY = RulerHigh + (montage.Bars.Any(b => montage.VeilOf(b) != null) ? Belt + 3 : 0);
        // What a proposal would add gets rows of its own.
        var (ghosts, heard) = (Ghosts(Planned.Place.Over).Count, Ghosts(Planned.Place.Sound).Count);
        mainY = wordsY + captions.Count * (LineHigh + 3) + (Count(over) + ghosts) * (Low + 3);
        Axis.Width = Math.Max(wide, length * unit + tail);
        Axis.Height = Math.Max(high, RowY(true, Count(under) + heard) + 2);
        DrawRuler(length);
        DrawBlocks();
        DrawPlans();
        DrawRail();
        Needle.Height = Axis.Height;
        Needle.Visibility = montage.Clips.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        PlaceNeedle(Position);
        // Pictures and waves are made when the axis stands still.
        late?.Stop();
        late = new() { Interval = TimeSpan.FromMilliseconds(120) };
        var mine = late;
        late.Tick += (_, _) => { if (grab != null) return; mine.Stop(); DrawStrips(); };
        late.Start();
    }

    void DrawRuler(double length)
    {
        Ruler.Children.Clear();
        if (Scale <= 0) return;
        double[] steps = [0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 1800, 3600];
        var step = steps.FirstOrDefault(s => s * unit >= 70, 7200);
        for (var k = 0; k * step <= length; k++)
        {
            var t = k * step;
            Put(new Rectangle { Width = 1, Height = 6, Fill = Look.Brush("Line") }, t * unit, RulerHigh - 6);
            Put(new TextBlock { Text = TimeSpan.FromSeconds(t).ToString(step < 1 ? @"m\:ss\.f" : t >= 3600 ? @"h\:mm\:ss" : @"m\:ss"), FontSize = 10, Foreground = Look.Brush("Faint") }, t * unit + 3, 2);
        }
        foreach (var m in montage.Marks)
        {
            if (montage.Moment(m.Pin) is not { } t) continue;
            Put(new Rectangle { Width = 1, Height = mainY + tall - RulerHigh, Fill = Look.Brush("Warn"), Opacity = 0.55 }, t * unit, RulerHigh);
            Put(new Polygon { Points = { new(0, 0), new(12, 0), new(12, 8), new(6, 14), new(0, 8) }, Fill = Look.Brush("Warn") }, t * unit - 6, 3);
        }
        void Put(UIElement e, double x, double y) { Canvas.SetLeft(e, x); Canvas.SetTop(e, y); Ruler.Children.Add(e); }
    }

    void DrawBlocks()
    {
        HashSet<Guid> seen = [];
        bool carried(Guid id) => grab is { Side: Side.Whole, Moved: true } g && g.Id == id;
        Block Lay(Guid id, double x, double y, double w, double h, string number, string name, bool on, string ground, string ink)
        {
            seen.Add(id);
            if (!blocks.TryGetValue(id, out var b))
            {
                blocks[id] = b = new();
                Pieces.Children.Add(b.Frame);
            }
            Canvas.SetLeft(b.Frame, x);
            Canvas.SetTop(b.Frame, y);
            (b.Frame.Width, b.Frame.Height) = (Math.Max(3, w - 1), h);
            b.Frame.Background = Look.Brush(ground);
            b.Frame.BorderBrush = Look.Brush(on ? "Copper" : "Line");
            b.Frame.BorderThickness = new(on ? 2 : 1);
            b.Frame.Opacity = 1;
            (b.Number.Text, b.Name.Text) = (number, name);
            (b.Number.Foreground, b.Name.Foreground) = (Look.Brush(ink), Look.Brush("Ink"));
            b.Number.Visibility = w >= 26 ? Visibility.Visible : Visibility.Collapsed;
            b.Name.Visibility = w >= 60 ? Visibility.Visible : Visibility.Collapsed;
            b.Name.MaxWidth = Math.Max(1, w - 40);
            // Whatever does not fit in a narrow piece is cut off.
            b.Frame.Clip = new() { Rect = new(0, 0, b.Frame.Width, h) };
            return b;
        }
        var numbers = captions.SelectMany(r => r).OrderBy(t => t.From).Select((t, i) => (t.Title.Id, i)).ToDictionary(x => x.Id, x => $"N{x.i + 1}");
        for (var r = 0; r < captions.Count; r++)
            foreach (var (t, from, to) in captions[r])
            {
                var on = t.Id == title;
                var b = Lay(t.Id, from * unit, wordsY + r * (LineHigh + 3), (to - from) * unit, LineHigh, numbers[t.Id], t.Line, on || picked.Contains(t.Id), on ? "Copper" : "Words", on ? "Dark" : "Gold");
                if (on) b.Name.Foreground = Look.Brush("Dark");
                b.Words.VerticalAlignment = VerticalAlignment.Center;
            }
        foreach (var sound in new[] { false, true })
        {
            var k = 0;
            foreach (var l in montage.Layers.Where(l => l.Sound == sound).OrderBy(montage.Origin))
            {
                k++;
                double from = Math.Max(0, montage.Origin(l)), to = Math.Min(montage.Origin(l) + l.Clip.Length, Scale), y = RowY(sound, (sound ? under : over)[l.Id]);
                var b = Lay(l.Id, from * unit, y, Math.Max(0, to - from) * unit, Low, $"{(sound ? "D" : "P")}{k}" + (l.Pane is { } pane ? "  " + pane.Mark : ""), l.Clip.Media.Name + Fast(l.Clip), l.Id == layer || picked.Contains(l.Id), sound ? "SoundGround" : "OverGround", sound ? "Sound" : "Copper");
                b.Sound = sound;
                b.Clip = from > montage.Origin(l) || to < montage.Origin(l) + l.Clip.Length ? l.Clip.Part(Math.Min(from - montage.Origin(l), l.Clip.Length), Math.Clamp(to - montage.Origin(l), 0, l.Clip.Length)) : l.Clip;
                b.Words.VerticalAlignment = VerticalAlignment.Top;
                if (!sound)
                {
                    b.Words.HorizontalAlignment = HorizontalAlignment.Left;
                    b.Words.Background = WordsOver;
                    b.Words.CornerRadius = new(3);
                }
                b.Frame.Opacity = carried(l.Id) ? 0.3 : l.Off || sound && l.Clip.Muted ? 0.45 : 1;
                if (Beyond(l) <= 0.05) continue;
                // Music longer than the film.
                var rest = new TextBlock { Text = "+" + TimeSpan.FromSeconds(Beyond(l)).ToString(@"mm\:ss"), FontSize = 11, Foreground = Look.Brush("Sound") };
                Canvas.SetLeft(rest, montage.Length * unit + 8);
                Canvas.SetTop(rest, y + 7);
                Ruler.Children.Add(rest);
            }
        }
        var start = 0.0;
        for (var i = 0; i < montage.Clips.Count; i++)
        {
            var c = montage.Clips[i];
            var b = Lay(c.Id, start * unit, mainY, c.Length * unit, tall, $"{i + 1}", c.Media.Name + Fast(c), i == chosen && layer == null && title == null || picked.Contains(c.Id), "Piece", "Copper");
            b.Clip = c;
            b.Words.VerticalAlignment = VerticalAlignment.Top;
            b.Words.HorizontalAlignment = HorizontalAlignment.Left;
            b.Words.Background = WordsOver;
            b.Words.CornerRadius = new(3);
            b.Frame.Opacity = carried(c.Id) ? 0.3 : montage.Hidden ? 0.5 : 1;
            start += c.Length;
        }
        foreach (var (id, b) in blocks.Where(x => !seen.Contains(x.Key)).ToList())
        {
            Pieces.Children.Remove(b.Frame);
            blocks.Remove(id);
        }
        DrawSeams();
    }

    static string Fast(Clip c) => c.Curved ? $"  ∿ {c.Inner.Select(k => k.Speed).Append(c.Speed).Append(c.SpeedEnd).Min():0.##}–{c.Fastest:0.##}×" : !c.Constant ? $"  {c.Speed:0.##}→{c.SpeedEnd:0.##}×" : c.Speed == 1 ? "" : $"  {c.Speed:0.##}×";

    /// Bars with slopes where they move in and out, and transitions over the cuts.
    void DrawSeams()
    {
        Seams.Children.Clear();
        DrawBeats();
        void Put(UIElement e, double x, double y) { Canvas.SetLeft(e, x); Canvas.SetTop(e, y); Seams.Children.Add(e); }
        DrawCalm(Put);
        foreach (var (b, n) in montage.Bars.Where(b => montage.VeilOf(b) != null).OrderBy(b => montage.VeilOf(b)!.Value.From).Select((b, i) => (b, i + 1)))
        {
            var v = montage.VeilOf(b)!.Value;
            double w = Math.Max(3, (v.To - v.From) * unit - 1), a = Math.Min(w, v.In * unit), c = Math.Max(a, w - v.Out * unit);
            var on = b.Id == title || picked.Contains(b.Id);
            Put(new Polygon { Points = { new(0, Belt), new(a, 0), new(c, 0), new(w, Belt) }, Fill = Look.Brush(on ? "Copper" : "KeyLine"), Stroke = Look.Brush(on ? "Copper" : "Faint"), StrokeThickness = 1 }, v.From * unit, RulerHigh);
            if (c - a >= 62) Put(new TextBlock { Text = Tr($"B{n}  Pasy"), FontSize = 10, FontWeight = Microsoft.UI.Text.FontWeights.Bold, Foreground = Look.Brush(on ? "Dark" : "Ink") }, v.From * unit + a + 4, RulerHigh + 1);
        }
        for (var i = 1; i < montage.Clips.Count; i++)
        {
            if (montage.Joint(i) is not { } j) continue;
            var w = Math.Max(14, j.Length * unit);
            double x = montage.Start(i) * unit - w / 2, y = mainY + tall - 21;
            var tone = new SolidColorBrush(j.Kind == Pass.Black ? Color.FromArgb(140, 0, 0, 0) : j.Kind == Pass.White ? Color.FromArgb(140, 255, 255, 255) : Color.FromArgb(140, 217, 138, 92));
            var light = new SolidColorBrush(Color.FromArgb(160, 255, 255, 255));
            Put(new Rectangle { Width = w, Height = 20, RadiusX = 3, RadiusY = 3, Fill = tone, Stroke = light, StrokeThickness = 1 }, x, y);
            Put(new Line { X1 = 1, Y1 = 1, X2 = w - 1, Y2 = 19, Stroke = light, StrokeThickness = 1 }, x, y);
            Put(new Line { X1 = 1, Y1 = 19, X2 = w - 1, Y2 = 1, Stroke = light, StrokeThickness = 1 }, x, y);
        }
    }

    void DrawStrips()
    {
        foreach (var b in blocks.Values)
        {
            if (b.Clip is not { } c) continue;
            double w = b.Frame.Width - 2, h = b.Frame.Height - 2;
            var key = (c.Media.Path, c.Start, c.End, (c.Speed, c.SpeedEnd, c.Knots), c.Volume, c.FadeIn, c.FadeOut, c.Muted, w, h);
            if (key.Equals(b.Drawn)) continue;
            b.Drawn = key;
            var film = h > 40;
            b.Strip.Children.Clear();
            b.Strip.Opacity = film ? 1 : 0.6;
            if (!b.Sound && c.Media.HasPicture)
            {
                double room = film ? h - 18 : h, each = Math.Max(24, room * c.Media.Width / c.Media.Height), grid = Math.Max(0.1, each / unit / 2);
                for (var x = 0.0; x < w; x += each)
                {
                    var image = new Image { Width = each, Height = room, Stretch = Stretch.UniformToFill };
                    Canvas.SetLeft(image, x);
                    b.Strip.Children.Add(image);
                    // Moments on a grid of their own, so trimming asks for few new pictures.
                    Frame(image, c.Media, Math.Clamp(Math.Round(c.Source((x + each / 2) / unit) / grid) * grid, c.Start, c.End), 120);
                }
            }
            if (film || b.Sound) Wave(b.Wave, c, w, film ? 16 : h - 4);
        }
    }

    /// Loudness of a clip, with its volume and fades.
    void Wave(Canvas to, Clip clip, double wide, double high)
    {
        to.Children.Clear();
        (to.Width, to.Height) = (Math.Max(0, wide), high);
        var token = to.Tag = new object();
        if (wide < 2) return;
        var peaks = Fale.Take(clip.Media, () => DispatcherQueue.TryEnqueue(() => { if (to.Tag == token) Wave(to, clip, wide, high); }));
        if (peaks == null || peaks.Length == 0) return;
        var step = Math.Max(2, wide / 3000);
        var line = new PointCollection { new(0, high) };
        for (var x = 0.0; x < wide; x += step)
        {
            double t = clip.Length * x / wide, g = clip.Volume;
            int a = (int)(clip.Source(t) * Fale.Rate), b = (int)(clip.Source(Math.Min(clip.Length, t + clip.Length * step / wide)) * Fale.Rate);
            if (a >= peaks.Length) break;
            if (clip.FadeIn > 0) g *= Math.Min(1, t / clip.FadeIn);
            if (clip.FadeOut > 0) g *= Math.Min(1, (clip.Length - t) / clip.FadeOut);
            var top = 0f;
            for (var i = a; i <= Math.Min(Math.Min(b, a + 400), peaks.Length - 1); i++) top = Math.Max(top, peaks[i]);
            line.Add(new(x, high - Math.Max(0.5, Math.Min(1, top * g) * high * 0.95)));
        }
        line.Add(new(line[^1].X, high));
        to.Children.Add(new Polygon { Points = line, Fill = Look.Brush("Sound"), Opacity = clip.Muted ? 0.2 : 0.9 });
    }

    // MARK: switches of tracks

    object? railDrawn;
    void DrawRail()
    {
        string Row(bool sound, Dictionary<Guid, int> rows) => string.Join(",", montage.Layers.Where(l => l.Sound == sound).Select(l => $"{rows[l.Id]}{l.Locked}{l.Off}"));
        var now = (mainY, tall, montage.Locked, montage.Hidden, montage.Silent, montage.Clips.Count > 0, Row(false, over), Row(true, under));
        if (now.Equals(railDrawn)) return;
        railDrawn = now;
        Rail.Children.Clear();
        void Lamp(double x, double y, string glyph, bool on, string name, Func<Montage, Montage> change)
        {
            var b = new Button { Style = Look.Style("Lamp"), Width = 24, Height = 26, Foreground = Look.Brush(on ? "Copper" : "Faint"), Content = new FontIcon { Glyph = glyph, FontSize = 12, Foreground = Look.Brush(on ? "Copper" : "Faint") } };
            AutomationProperties.SetName(b, name);
            ToolTipService.SetToolTip(b, name);
            // The rail is not drawn again after every edit, so the montage of this moment is asked for.
            b.Click += (_, _) => Edit(change(montage), free: true);
            Canvas.SetLeft(b, x);
            Canvas.SetTop(b, y);
            Rail.Children.Add(b);
        }
        foreach (var sound in new[] { false, true })
        {
            var rows = sound ? under : over;
            for (var r = 0; r < Count(rows); r++)
            {
                var mine = montage.Layers.Where(l => l.Sound == sound && rows[l.Id] == r).ToList();
                bool shut = mine.Any(l => l.Locked), off = mine.Any(l => l.Off);
                var (row, y) = (r, RowY(sound, r) + 2);
                Lamp(2, y, shut ? "\uE72E" : "\uE785", shut, shut ? Tr("Odblokuj ścieżkę") : Tr("Zablokuj ścieżkę, żeby nic się na niej nie zmieniło"), m => m.ChangeRow(sound, row, l => l with { Locked = !shut }));
                if (sound) Lamp(26, y, off ? "\uE74F" : "\uE767", off, off ? Tr("Włącz ścieżkę dźwięku") : Tr("Wyłącz ścieżkę dźwięku w podglądzie i w gotowym filmie"), m => m.ChangeRow(true, row, l => l with { Off = !off }));
                else Lamp(26, y, off ? "\uED1A" : "\uE7B3", off, off ? Tr("Pokaż ścieżkę") : Tr("Ukryj ścieżkę w podglądzie i w gotowym filmie"), m => m.ChangeRow(false, row, l => l with { Off = !off }));
            }
        }
        if (montage.Clips.Count == 0) return;
        var main = montage;
        var top = mainY + (tall - 56) / 2;
        Lamp(2, top, main.Locked ? "\uE72E" : "\uE785", main.Locked, main.Locked ? Tr("Odblokuj główną ścieżkę") : Tr("Zablokuj główną ścieżkę, żeby nic się na niej nie zmieniło"), m => m with { Locked = !m.Locked });
        Lamp(26, top, main.Hidden ? "\uED1A" : "\uE7B3", main.Hidden, main.Hidden ? Tr("Pokaż obraz głównej ścieżki") : Tr("Ukryj obraz głównej ścieżki w podglądzie i w gotowym filmie"), m => m with { Hidden = !m.Hidden });
        Lamp(14, top + 30, main.Silent ? "\uE74F" : "\uE767", main.Silent, main.Silent ? Tr("Włącz dźwięk głównej ścieżki") : Tr("Wycisz dźwięk głównej ścieżki"), m => m with { Silent = !m.Silent });
    }

    void PlaceNeedle(double t)
    {
        var x = Math.Min(t * unit, Math.Max(0, Axis.Width - 2));
        if (double.IsNaN(x)) return;
        Canvas.SetLeft(Needle, x);
        // While the film plays, the axis turns its page.
        if (player?.Playing == true && Source == null && grab == null && (x > AxisScroll.HorizontalOffset + AxisScroll.ActualWidth - 10 || x < AxisScroll.HorizontalOffset)) AxisScroll.ChangeView(Math.Max(0, x - 40), null, null, true);
    }

    // MARK: mouse

    /// What lies under the pointer.
    (Kind Kind, Guid Id, Side Side) Under(double x, double y)
    {
        var t = x / unit;
        Side Edge(double from, double to)
        {
            // A narrow piece keeps its middle for moving.
            var grip = Math.Min(8, (to - from) * unit / 4);
            return (t - from) * unit < grip ? Side.Start : (to - t) * unit < grip ? Side.End : Side.Whole;
        }
        if (y < RulerHigh)
        {
            foreach (var m in montage.Marks) if (montage.Moment(m.Pin) is { } at && Math.Abs(at * unit - x) < 8) return (Kind.Mark, m.Id, Side.Whole);
            return default;
        }
        if (y < wordsY)
        {
            foreach (var b in montage.Bars) if (montage.VeilOf(b) is { } v && t >= v.From && t < v.To) return (Kind.Bars, b.Id, Edge(v.From, v.To));
            return default;
        }
        for (var r = 0; r < captions.Count; r++)
            if (y - wordsY - r * (LineHigh + 3) is >= 0 and <= LineHigh)
                foreach (var (n, from, to) in captions[r]) if (t >= from && t < to) return (Kind.Title, n.Id, Edge(from, to));
        foreach (var l in montage.Layers.Reverse())
        {
            if (y - RowY(l.Sound, (l.Sound ? under : over)[l.Id]) is not (>= 0 and <= Low)) continue;
            double from = Math.Max(0, montage.Origin(l)), to = Math.Min(montage.Origin(l) + l.Clip.Length, Scale);
            if (t >= from && t < to) return (Kind.Layer, l.Id, Edge(from, to));
        }
        if (y >= mainY && y <= mainY + tall && t >= 0 && t < montage.Length)
        {
            var i = montage.Find(t).Index;
            return (Kind.Clip, montage.Clips[i].Id, Edge(montage.Start(i), montage.Start(i + 1)));
        }
        return default;
    }

    void AxisPressed(object sender, PointerRoutedEventArgs e)
    {
        var p = e.GetCurrentPoint(Axis);
        if (!p.Properties.IsLeftButtonPressed || player == null || grab != null || Scale <= 0 || !Axis.CapturePointer(e.Pointer)) return;
        // Takes the focus from a text box, so that the keys work on the axis again.
        PlayButton.Focus(FocusState.Programmatic);
        Press(p.Position);
    }

    void Press(Windows.Foundation.Point p)
    {
        var (kind, id, side) = Under(p.X, p.Y);
        CloseSource();
        StopSong();
        if (tool == Tool.Blade && kind is Kind.Clip or Kind.Layer)
        {
            var at = Snap(p.X / unit);
            Razor.Visibility = Visibility.Collapsed;
            Try(m => (m.Slice(id, at), Position));
            return;
        }
        // The blade cuts films and sound. A title or bars are only chosen by it.
        if (tool == Tool.Blade && kind is Kind.Title or Kind.Bars) { Select(null, id); return; }
        if (kind is Kind.Clip or Kind.Layer && (Look.Down(Windows.System.VirtualKey.Control) || Look.Down(Windows.System.VirtualKey.Shift))) { player!.Pause(); PickMore(id, Look.Down(Windows.System.VirtualKey.Shift)); return; }
        var roll = 0;
        if (kind is Kind.Clip or Kind.Layer)
        {
            var alt = Look.Down(Windows.System.VirtualKey.Menu);
            if (side == Side.Whole) { if (alt || tool == Tool.Slip) side = Side.Slip; }
            else if (kind == Kind.Clip && (alt || tool == Tool.Roll) && montage.Index(id) + (side == Side.End ? 1 : 0) is var k && k > 0 && k < montage.Clips.Count) (side, roll) = (Side.Roll, k);
        }
        var g = new Grab { Kind = kind, Side = side, Id = id, X = p.X, Y = p.Y, Unit = unit, Roll = roll, MainY = mainY, Over = Count(over), Under = Count(under), Resume = kind == Kind.Needle && player!.Playing, Before = montage };
        if (kind is Kind.Title or Kind.Bars) Select(null, id); else if (kind == Kind.Layer) Select(id, null); else if (kind == Kind.Clip) Select(null, null);
        Go(kind == Kind.Mark ? montage.Moment(montage.Marks.First(m => m.Id == id).Pin) ?? 0 : p.X / unit);
        Refresh();
        grab = g;
    }

    void AxisMoved(object sender, PointerRoutedEventArgs e) => MoveTo(e.GetCurrentPoint(Axis).Position);

    void MoveTo(Windows.Foundation.Point p)
    {
        if (player == null) return;
        if (grab is not { } g)
        {
            var (kind, _, side) = Under(p.X, p.Y);
            var cuts = tool == Tool.Blade && kind is Kind.Clip or Kind.Layer && Source == null;
            var at = cuts ? Snap(p.X / unit) : p.X / unit;
            Razor.Visibility = cuts ? Visibility.Visible : Visibility.Collapsed;
            if (cuts) { Razor.Height = Axis.Height - RulerHigh; Canvas.SetTop(Razor, RulerHigh); Canvas.SetLeft(Razor, at * unit - 0.75); }
            Axis.Point(cuts ? InputSystemCursorShape.Cross : side != Side.Whole ? InputSystemCursorShape.SizeWestEast : tool == Tool.Slip && kind is Kind.Clip or Kind.Layer ? InputSystemCursorShape.SizeAll : InputSystemCursorShape.Arrow);
            if (Skimmer.IsChecked != true || player.Playing || held != null || hover != null || asking || montage.Clips.Count == 0) return;
            if (!skimming) (needle, skimming) = (player.Position, true);
            player.Seek(Math.Min(at, montage.Length));
            return;
        }
        if (g.Kind == Kind.Needle) { Go(p.X / g.Unit); return; }
        if (g.Kind == Kind.Mark || !g.Moved && Math.Abs(p.X - g.X) < 3 && (g.Side != Side.Whole || g.Kind is Kind.Title or Kind.Bars || Math.Abs(p.Y - g.Y) < 6)) return;
        g.Moved = true;
        var by = (p.X - g.X) / g.Unit;
        try
        {
            switch (g.Kind)
            {
                case Kind.Title: Draft(Drag(g.Before, g.Before.Shown(g.Before.Titles.First(t => t.Id == g.Id))!.Value, by), true); break;
                case Kind.Bars: Draft(DragBars(g, by), true); break;
                case Kind.Layer or Kind.Clip when g.Side == Side.Whole: Carry(g, p); break;
                case Kind.Layer or Kind.Clip when g.Side == Side.Slip:
                    var held = g.Kind == Kind.Clip ? g.Before.Clips[g.Before.Index(g.Id)] : g.Before.LayerOf(g.Id)!.Clip;
                    Draft(g.Before.Slide(held.Id, -by * held.Span / held.Length), false);
                    player.Load(montage, needle);
                    break;
                case Kind.Layer:
                    Draft(DragLayer(g, by), false);
                    if (montage.LayerOf(g.Id) is { Sound: false } seen && montage.Visible(seen) is { } v) player.Load(montage, g.Side == Side.Start ? v.At : v.At + v.Clip.Length - 0.5 / montage.Fps);
                    break;
                case Kind.Clip when g.Side == Side.Roll:
                    var cut = g.Before.Start(g.Roll);
                    Draft(g.Before.Roll(g.Roll, Snap(cut + by, cut) - cut), false);
                    player.Load(montage, montage.Start(g.Roll));
                    break;
                case Kind.Clip:
                    var i = g.Before.Index(g.Id);
                    var c = g.Before.Clips[i];
                    var end = g.Before.Start(i + 1);
                    var m = g.Side == Side.Start ? g.Before.Trim(i, true, c.Source(OnFrame(by))) : g.Before.Trim(i, false, c.Source(c.Length + Snap(end + by, end) - end));
                    if (m.Clips[i] == montage.Clips[i]) break;
                    montage = m;
                    DrawAxis();
                    // The picture shows what the edge has just reached.
                    player.Load(m, g.Side == Side.Start ? m.Start(i) : m.Start(i + 1) - 0.5 / m.Fps);
                    break;
            }
        }
        catch (Failure x)
        {
            Tell(x.Message, InfoBarSeverity.Informational);
            (grab, montage) = (null, g.Before);
            HideLanding();
            DrawAxis();
            player.Load(montage, needle);
        }

        Montage Drag(Montage was, (double From, double To) at, double by) => g.Side switch
        {
            Side.Start => was.TrimTitle(g.Id, true, Snap(at.From + by, at.From, at.To)),
            Side.End => was.TrimTitle(g.Id, false, Snap(at.To + by, at.From, at.To)),
            _ => was.MoveTitle(g.Id, SnapBoth(at.From + by, at.To - at.From, at.From, at.To))
        };
        void Draft(Montage m, bool words)
        {
            montage = m;
            if (words) player.Words(m);
            DrawAxis();
        }
    }

    Montage DragBars(Grab g, double by)
    {
        var v = g.Before.VeilOf(g.Before.Bars.First(b => b.Id == g.Id))!.Value;
        double[] own = [v.From, v.To];
        // The moment of full closing is as important as the edge, so it holds to cuts too.
        double Hold(double t, double inner) => Pull(t, own) ?? Pull(t + inner, own) - inner ?? Math.Max(0, OnFrame(t));
        return g.Side switch
        {
            Side.Start => g.Before.TrimBars(g.Id, true, Hold(v.From + by, v.In)),
            Side.End => g.Before.TrimBars(g.Id, false, Hold(v.To + by, -v.Out)),
            _ => g.Before.MoveBars(g.Id, Hold(v.From + by, v.In))
        };
    }

    /// A piece in the hand: between rows, onto the main track or away from it. Its old place fades and the new one is marked. Gives what comes of it when it is put down here.
    Montage? Carry(Grab g, Windows.Foundation.Point p)
    {
        HideLanding();
        var was = g.Before;
        var l = was.LayerOf(g.Id);
        if (l?.Locked ?? was.Locked) throw new Failure(Montage.Shut);
        montage = was;
        if (Splitting && l?.Sound != true && MarkPane(PaneUnder(p)) >= 0) { DrawAxis(); return null; }
        double t = p.X / g.Unit, by = (p.X - g.X) / g.Unit;
        var sound = l?.Sound == true;
        (int Row, bool Between)? row = null;
        var main = false;
        if (Math.Abs(p.Y - g.Y) > 8)
        {
            main = !sound && p.Y >= g.MainY;
            if (!main)
            {
                int rows = sound ? g.Under : g.Over;
                double step = Low + 3, u = Math.Max(0, (sound ? p.Y - g.MainY - tall - 4 : g.MainY - p.Y) / step), edge = Math.Round(u);
                row = Math.Abs(u - edge) * step < 6 && edge < rows ? ((int)edge, true) : (Math.Min(rows, (int)u), false);
            }
        }
        if (l == null)
        {
            var i = was.Index(g.Id);
            if (row is not { } r)
            {
                ShowLanding(t, i);
                DrawAxis();
                return was.Heart(t, i) is { } other ? was.Swap(i, other) : was.Move(i, was.Landing(i, t));
            }
            double a = was.Start(i), length = was.Clips[i].Length, at = SnapBoth(a + by, length, a, a + length);
            var m = was.Lift(i, at, out var id, r.Row);
            if (r.Between) m = m.Place(id, r.Row, true);
            DrawAxis();
            ShowRow(m, id, r.Row, r.Between, false);
            return m;
        }
        if (main)
        {
            var at = was.Landing(-1, t);
            ShowLanding(t, -1, false);
            DrawAxis();
            return was.Lower(g.Id, at);
        }
        var next = DragLayer(g, by);
        if (row is not { } to) { montage = next; DrawAxis(); return next; }
        next = next.Place(g.Id, to.Row, to.Between);
        DrawAxis();
        ShowRow(next, g.Id, to.Row, to.Between, sound);
        return next;
    }

    /// The new place of a layer: a row, or a line where a new row opens.
    void ShowRow(Montage m, Guid id, int row, bool between, bool sound)
    {
        var l = m.LayerOf(id)!;
        var y = between ? sound ? mainY + tall + 2 + row * (Low + 3) - 2 : mainY - 3 - row * (Low + 3) : RowY(sound, row);
        (DropOn.Width, DropOn.Height, DropOn.Visibility) = (Math.Max(4, l.Clip.Length * unit - 1), between ? 4 : Low, Visibility.Visible);
        Canvas.SetLeft(DropOn, Math.Max(0, m.Origin(l) * unit));
        Canvas.SetTop(DropOn, Math.Max(0, y));
    }

    Montage DragLayer(Grab g, double by)
    {
        var l = g.Before.LayerOf(g.Id)!;
        double from = g.Before.Origin(l), to = from + l.Clip.Length;
        if (g.Side == Side.Whole) return g.Before.MoveLayer(g.Id, SnapBoth(from + by, l.Clip.Length, from, to));
        if (g.Side == Side.Start) return g.Before.TrimLayer(g.Id, true, Snap(Math.Max(0, from) + by, from, to) - from);
        // The edge is where it is seen, also when the music lasts longer than the film.
        return g.Before.TrimLayer(g.Id, false, Snap(Math.Min(to, g.Before.Length) + by, from, to) - to);
    }

    double OnFrame(double t) => Math.Round(t * montage.Fps) / montage.Fps;

    /// The nearest edge, marker or the needle within 7 pixels, else the nearest frame. own: edges of the piece itself, which pull nothing.
    double Snap(double t, params double[] own) => Pull(t, own) ?? Math.Max(0, OnFrame(t));
    double SnapBoth(double from, double length, params double[] own)
    {
        if (Pull(from, own) is { } a) return a;
        return Pull(from + length, own) is { } b ? Math.Max(0, b - length) : Math.Max(0, OnFrame(from));
    }
    double? Pull(double t, double[] own)
    {
        var m = grab?.Before ?? montage;
        IEnumerable<double> all = [0, needle, .. Enumerable.Range(1, m.Clips.Count).Select(m.Start), .. m.Marks.Select(k => m.Moment(k.Pin)).OfType<double>(),
            .. beatsOn ? m.Held(beats) : [], .. m.Layers.SelectMany(l => new[] { m.Origin(l), m.Origin(l) + l.Clip.Length }), .. m.Titles.Select(m.Shown).OfType<(double From, double To)>().SelectMany(s => new[] { s.From, s.To })];
        var near = all.Where(x => own.All(o => Math.Abs(o - x) > 0.0005)).Select(x => (At: x, Far: Math.Abs(x - t))).Where(x => x.Far * unit <= 7).ToList();
        return near.Count > 0 ? near.MinBy(x => x.Far).At : null;
    }

    /// Where a clip would land: in the place of another, or between two.
    void ShowLanding(double t, int moved, bool over = true)
    {
        var m = grab?.Before ?? montage;
        HideLanding();
        if (over && m.Heart(t, moved) is { } heart)
        {
            (DropOn.Width, DropOn.Height, DropOn.Visibility) = (Math.Max(4, m.Clips[heart].Length * unit - 1), tall, Visibility.Visible);
            Canvas.SetLeft(DropOn, m.Start(heart) * unit);
            Canvas.SetTop(DropOn, mainY);
            return;
        }
        var to = m.Landing(moved, t);
        if (to == moved) return;
        (Drop.Height, Drop.Visibility) = (tall + 8, Visibility.Visible);
        Canvas.SetLeft(Drop, Math.Max(0, m.Start(moved >= 0 && to > moved ? to + 1 : to) * unit - 3));
        Canvas.SetTop(Drop, mainY - 4);
    }
    void HideLanding() => Drop.Visibility = DropOn.Visibility = Visibility.Collapsed;

    void AxisReleased(object sender, PointerRoutedEventArgs e)
    {
        LetGo(e.GetCurrentPoint(Axis).Position);
        Axis.ReleasePointerCapture(e.Pointer);
    }

    void LetGo(Windows.Foundation.Point p)
    {
        if (grab is not { } g) return;
        var m = montage;
        if (g.Moved && g.Side == Side.Whole && g.Kind is Kind.Clip or Kind.Layer)
        {
            var pane = Splitting ? PaneUnder(p) : -1;
            try { m = Carry(g, p) ?? g.Before; }
            catch (Failure x) { Tell(x.Message, InfoBarSeverity.Informational); m = g.Before; }
            if (pane >= 0) Offer(g.Id, pane);
        }
        (grab, montage) = (null, g.Before);
        HideLanding();
        MarkPane(-1);
        if (!g.Moved) { if (g.Resume) player!.Play(); DrawAxis(); return; }
        if (m == montage) { DrawAxis(); player!.Load(montage, needle); return; }
        var own = g.Kind == Kind.Layer ? montage.LayerOf(g.Id)!.Clip.Id : g.Id;
        if (g.Kind == Kind.Clip && m.Layers.FirstOrDefault(l => l.Clip.Id == own) is { } up) { (layer, title) = (up.Id, null); Edit(m, m.Origin(up)); }
        else if (g.Kind == Kind.Layer && m.Index(own) is >= 0 and var down) { (layer, title) = (null, null); Edit(m, m.Start(down)); }
        else if (g.Kind == Kind.Clip && g.Side == Side.Slip) Edit(m, needle);
        else if (g.Kind == Kind.Clip) Edit(m, m.Index(own) is var now && g.Side == Side.Roll ? m.Start(g.Roll) : g.Side == Side.End ? m.Start(now + 1) - 0.5 / m.Fps : m.Start(now));
        else Edit(m, needle);
    }

    void AxisLeft(object sender, PointerRoutedEventArgs e)
    {
        Razor.Visibility = Visibility.Collapsed;
        if (!skimming || grab != null) return;
        skimming = false;
        player!.Seek(needle);
    }

    void AxisMenu(object sender, RightTappedRoutedEventArgs e)
    {
        var p = e.GetPosition(Axis);
        var (kind, id, _) = Under(p.X, p.Y);
        // What was chosen together stays together when the menu is opened on a part of it.
        void Keep() { if (picked.Contains(id)) return; Select(null, null); Choose(id); }
        MenuFlyout? menu = kind switch
        {
            Kind.Title or Kind.Bars => Menu((Tr("Usuń z osi"), () => { Select(null, id); RemoveChosen(); })),
            Kind.Layer when montage.LayerOf(id)!.Sound => Menu((Tr("Ścieżka wyżej"), () => Shift(id, true)), (Tr("Ścieżka niżej"), () => Shift(id, false)), (Tr("Kopiuj"), () => { Keep(); CopyItems(); }), (Tr("Powiel"), () => { Keep(); Duplicate(); }), (Tr("Usuń z osi"), () => { Select(id, null); RemoveChosen(); })),
            Kind.Layer => Menu((Tr("Ścieżka wyżej"), () => Shift(id, true)), (Tr("Ścieżka niżej"), () => Shift(id, false)), (Tr("Na główną ścieżkę"), () => Lower(id)), (Tr("Kopiuj"), () => { Keep(); CopyItems(); }), (Tr("Powiel"), () => { Keep(); Duplicate(); }), (Tr("Usuń z osi"), () => { Select(id, null); RemoveChosen(); })),
            Kind.Clip => Menu((Tr("Na ścieżkę wyżej"), () => Raise(id)), (Tr("Kopiuj"), () => { Keep(); CopyItems(); }), (Tr("Powiel"), () => { Keep(); Duplicate(); }), (Tr("Usuń z osi"), () => Try(m => (m.Remove(m.Index(id)), m.Start(m.Index(id)))))),
            Kind.Mark => Menu((Tr("Usuń znacznik"), () => Edit(montage with { Marks = [.. montage.Marks.Where(k => k.Id != id)] }))),
            _ => null
        };
        menu?.ShowAt(Axis, p);
        e.Handled = menu != null;
    }

    // MARK: files from the library

    void AxisDragOver(object sender, DragEventArgs e)
    {
        if (carried is not { } m) return;
        e.AcceptedOperation = DataPackageOperation.Copy;
        e.Handled = true;
        var (t, y) = (e.GetPosition(Axis).X / unit, e.GetPosition(Axis).Y);
        if (m.HasPicture && (y >= mainY || montage.Clips.Count == 0)) { ShowLanding(t, -1); return; }
        HideLanding();
        if (m.HasPicture)
        {
            var (a, b) = PartOf(m);
            (DropOn.Width, DropOn.Height, DropOn.Visibility) = (Math.Max(4, (b - a) * unit), Low, Visibility.Visible);
            Canvas.SetLeft(DropOn, t * unit);
            Canvas.SetTop(DropOn, Math.Max(0, RowY(false, Count(over))));
            return;
        }
        (DropOn.Width, DropOn.Height, DropOn.Visibility) = (Math.Max(4, Math.Min(m.Duration, Math.Max(1, Scale - t)) * unit), Low, Visibility.Visible);
        Canvas.SetLeft(DropOn, t * unit);
        Canvas.SetTop(DropOn, RowY(true, Count(under)));
    }
    void AxisDragLeft(object sender, DragEventArgs e) => HideLanding();
    void AxisDropped(object sender, DragEventArgs e)
    {
        HideLanding();
        if (carried is not { } m) return;
        e.Handled = true;
        carried = null;
        var p = e.GetPosition(Axis);
        if (m.HasPicture && montage.Clips.Count > 0 && p.Y < mainY) PutOver(m, p.X / unit);
        else Put(m, montage.Clips.Count > 0 ? p.X / unit : 0);
    }

    /// A file from the library lands on the axis.
    void Put(Media m, double t)
    {
        CloseSource();
        if (!m.HasPicture) { PutMusic(m, t); return; }
        var (a, b) = PartOf(m);
        Select(null, null);
        Try(x =>
        {
            if (x.Heart(t) is { } i)
            {
                var next = x.Replace(i, m, a, b, out var enough);
                if (!enough) DispatcherQueue.TryEnqueue(() => Tell(Tr("Nowy film jest krótszy, więc ujęcie się skróciło."), InfoBarSeverity.Informational));
                return (next, next.Start(i));
            }
            var at = x.Landing(-1, t);
            return (Placed(x, m, a, b, at), x.Start(at));
        });
    }

    void PutOver(Media m, double t)
    {
        CloseSource();
        var (a, b) = PartOf(m);
        Try(x =>
        {
            var next = x.AddOverlay(m, a, b, t, out var id);
            (layer, title) = (id, null);
            return (next, Math.Min(t, x.Length - 0.05));
        });
    }

    // MARK: rows

    void Shift(Guid id, bool up) { Select(id, null); Try(m => (m.Step(id, up), Position)); }
    void Raise(Guid clip) => Try(m =>
    {
        var i = m.Index(clip);
        var at = m.Start(i);
        var next = m.Lift(i, at, out var id, Count(m.Rows(false)));
        (layer, title) = (id, null);
        return (next, Math.Min(at, next.Length - 0.05));
    });
    void Lower(Guid id) => Try(m =>
    {
        var l = m.LayerOf(id)!;
        var next = m.Lower(id, m.Landing(-1, m.Origin(l)));
        (layer, title) = (null, null);
        return (next, next.Start(next.Index(l.Clip.Id)));
    });

    // MARK: menu "Dodaj"

    void AddOpening(object sender, object e) => AddTitleItem.IsEnabled = AddSrtItem.IsEnabled = AddBarsItem.IsEnabled = SplitItem.IsEnabled = montage.Clips.Count > 0;

    void AddTitle(object sender, RoutedEventArgs e)
    {
        CloseSource();
        Try(m =>
        {
            var next = m.AddTitle(Tr("Nowy napis"), Position, 3, out var id);
            (layer, title, tab) = (null, id, Tab.Clip);
            // Not in the fading part, so that the title can be seen at once.
            var from = next.Shown(next.Titles[^1])!.Value.From;
            return (next, Math.Min(from + 0.3, next.Length));
        });
        titleBox?.Focus(FocusState.Programmatic);
        titleBox?.SelectAll();
    }

    void AddBars(object sender, RoutedEventArgs e)
    {
        CloseSource();
        Try(m =>
        {
            var next = m.AddBars(Position, out var id);
            (layer, title, tab) = (null, id, Tab.Clip);
            return (next, Position);
        });
    }

    async void AddSubtitles(object sender, RoutedEventArgs e)
    {
        var picker = new Microsoft.Windows.Storage.Pickers.FileOpenPicker(AppWindow.Id) { FileTypeFilter = { ".srt" } };
        if (await picker.PickSingleFileAsync() is not { } picked) return;
        Try(m =>
        {
            List<(double, double, string)> all;
            try { all = Srt.Open(picked.Path); }
            catch (Exception x) when (x is IOException or UnauthorizedAccessException) { throw new Failure(Tr("Nie można odczytać napisów. ") + x.Message); }
            var (next, lost) = m.AddSubtitles(all);
            if (next == m) throw new Failure(Tr("Wszystkie napisy z pliku zaczynają się po końcu montażu."));
            Tell(Tr($"Dodano napisy: {all.Count - lost}.") + (lost > 0 ? Tr($" Pominięto {lost}, bo wypadają poza montażem albo jest ich za dużo.") : ""), lost > 0 ? InfoBarSeverity.Warning : InfoBarSeverity.Success);
            return (next, Position);
        });
    }

    async void AddMusic(object sender, RoutedEventArgs e)
    {
        var t = Position;
        var found = await Import(await Pick([.. SongFiles, .. FilmFiles], Tr("Dodaj")), true);
        if (found.Count > 0) PutMusic(found[0], t);
    }
}
