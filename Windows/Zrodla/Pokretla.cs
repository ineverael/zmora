using Microsoft.UI.Input;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Automation.Provider;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.System;
using Windows.UI;

namespace Zmora;

/// Parts of the panels, with the look of Wyglad.swift.
static class Look
{
    public static Brush Brush(string name) => (Brush)Application.Current.Resources[name];
    public static Style Style(string name) => (Style)Application.Current.Resources[name];
    public static Brush Grey(double white) { var v = (byte)Math.Round(white * 255); return new SolidColorBrush(Color.FromArgb(255, v, v, v)); }

    public static TextBlock Heading(string text) => new() { Text = text.ToUpper(System.Globalization.CultureInfo.GetCultureInfo("pl")), Style = Style("Heading") };
    public static TextBlock Small(string text) => new() { Text = text, Style = Style("Small"), TextWrapping = TextWrapping.Wrap };
    public static Border Rule() => new() { Height = 1, Background = Brush("Line"), Margin = new(0, 2, 0, 2) };
    public static StackPanel Row(params UIElement?[] parts)
    {
        var p = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        foreach (var x in parts) if (x != null) p.Children.Add(x);
        return p;
    }
    public static Button Key(string text, Action act, string? hint = null, bool enabled = true)
    {
        var b = new Button { Content = text, Style = Style("Key"), IsEnabled = enabled };
        if (hint != null) ToolTipService.SetToolTip(b, hint);
        b.Click += (_, _) => act();
        return b;
    }
    public static ToggleButton Switch(string text, bool on, Action<bool> act, string? hint = null)
    {
        var b = new ToggleButton { Content = text, Style = Style("Switch"), IsChecked = on };
        if (hint != null) ToolTipService.SetToolTip(b, hint);
        b.Click += (_, _) => act(b.IsChecked == true);
        return b;
    }
    /// Knobs in rows, as many as fit.
    public static Grid Knobs(int columns, params UIElement[] all)
    {
        var g = new Grid { RowSpacing = 8 };
        for (var i = 0; i < columns; i++) g.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star), MaxWidth = 84 });
        for (var i = 0; i < all.Length; i++)
        {
            if (i % columns == 0) g.RowDefinitions.Add(new() { Height = GridLength.Auto });
            Grid.SetColumn((FrameworkElement)all[i], i % columns);
            Grid.SetRow((FrameworkElement)all[i], i / columns);
            g.Children.Add(all[i]);
        }
        return g;
    }
    public static bool Down(VirtualKey k) => InputKeyboardSource.GetKeyStateForCurrentThread(k).HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down);
}

/// A row of buttons of which one is chosen.
sealed partial class Segments : Grid
{
    readonly Button[] all;
    public Segments(string[] names, int chosen, Action<int> choose, bool small = true, bool[]? enabled = null, string? hint = null)
    {
        ColumnSpacing = 4;
        all = new Button[names.Length];
        for (var i = 0; i < names.Length; i++)
        {
            var k = i;
            ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) });
            var b = all[i] = new Button { Content = names[i], HorizontalAlignment = HorizontalAlignment.Stretch, Padding = new(2, small ? 2 : 4, 2, small ? 3 : 5), IsEnabled = enabled?[i] ?? true };
            if (small) (b.MinHeight, b.FontSize) = (22, 11.5);
            if (enabled?[i] == false && hint != null) ToolTipService.SetToolTip(b, hint);
            b.Click += (_, _) => { Mark(k, small); choose(k); };
            SetColumn(b, i);
            Children.Add(b);
        }
        Mark(chosen, small);
    }
    public void Mark(int chosen, bool small = true)
    {
        for (var i = 0; i < all.Length; i++)
        {
            var on = i == chosen;
            if (on) (all[i].Background, all[i].Foreground) = (Look.Brush(small ? "SteelFace" : "CopperFace"), Look.Brush("Dark"));
            else { all[i].ClearValue(Control.BackgroundProperty); all[i].ClearValue(Control.ForegroundProperty); }
            AutomationProperties.SetItemStatus(all[i], on ? Tr("wybrane") : "");
        }
    }
}

/// A knob that edits once, when released. A double click restores the default, a click on the number lets you type it.
sealed partial class Dial : UserControl
{
    const double Turn = 2.36;
    static Dial? lastOver;
    public required string Title { get; init; }
    public required double Value { get; init; }
    public required double Low { get; init; }
    public required double High { get; init; }
    public double Standard { get; init; }
    /// What a typed number is divided by: 100 for percents.
    public double Times { get; init; } = 1;
    public bool Log { get; init; }
    public Func<double, string> Format { get; init; } = v => v.ToString("+0.00;-0.00;0.00");
    public Action<double>? Live { get; init; }
    public required Action<double> Commit { get; init; }

    readonly Ellipse[] dots = new Ellipse[25];
    readonly Ellipse body = new() { Width = 32, Height = 32, StrokeThickness = 1.5 };
    readonly RotateTransform turn = new() { CenterX = 24, CenterY = 24 };
    readonly Canvas face = new() { Width = 48, Height = 48, Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent) };
    readonly TextBlock number = new() { FontSize = 11.5, HorizontalAlignment = HorizontalAlignment.Center };
    readonly Border place = new() { Height = 18, Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent) };
    readonly DispatcherTimer late = new() { Interval = TimeSpan.FromMilliseconds(400) };
    double? draft;
    double at;                          // where the knob stands, 0...1
    Windows.Foundation.Point? last;
    DateTime since = DateTime.MaxValue; // the pointer has rested here since then

    public Dial() => Loaded += (_, _) => { if (Content == null) Build(); };

    double Part(double v)
    {
        v = Math.Clamp(v, Low, High);
        return Log ? Math.Log(v / Low) / Math.Log(High / Low) : (v - Low) / (High - Low);
    }
    double Whole(double p) => Log ? Low * Math.Pow(High / Low, p) : Low + p * (High - Low);

    void Build()
    {
        for (var i = 0; i < 25; i++)
        {
            var a = (i / 24.0 * 2 - 1) * Turn;
            dots[i] = new() { Width = 2.4, Height = 2.4 };
            Canvas.SetLeft(dots[i], 24 + 21.5 * Math.Sin(a) - 1.2);
            Canvas.SetTop(dots[i], 24 - 21.5 * Math.Cos(a) - 1.2);
            face.Children.Add(dots[i]);
        }
        body.Fill = new LinearGradientBrush { StartPoint = new(0, 0), EndPoint = new(0, 1), GradientStops = { new() { Color = Color.FromArgb(255, 61, 61, 61) }, new() { Color = Color.FromArgb(255, 31, 31, 31), Offset = 1 } } };
        Canvas.SetLeft(body, 8);
        Canvas.SetTop(body, 8);
        face.Children.Add(body);
        face.Children.Add(new Line { X1 = 24, Y1 = 18, X2 = 24, Y2 = 10, Stroke = Look.Grey(0.93), StrokeThickness = 2.5, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round, RenderTransform = turn });
        ToolTipService.SetToolTip(face, Tr("Przeciągnij w górę lub w dół. Shift spowalnia. Dwuklik przywraca ustawienie domyślne. Zatrzymaj kursor na pokrętle, aby kręcić kółkiem myszy."));
        ToolTipService.SetToolTip(place, Tr("Kliknij, aby wpisać wartość"));
        var name = new TextBlock { Text = Title, FontSize = 11.5, HorizontalAlignment = HorizontalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis };
        place.Child = number;
        Content = new StackPanel { Spacing = 1, HorizontalAlignment = HorizontalAlignment.Stretch, Children = { face, name, place } };
        IsEnabledChanged += (_, _) => Opacity = IsEnabled ? 1 : 0.4;
        Opacity = IsEnabled ? 1 : 0.4;

        face.PointerPressed += (_, e) =>
        {
            if (!e.GetCurrentPoint(face).Properties.IsLeftButtonPressed || !face.CapturePointer(e.Pointer)) return;
            Finish();
            (last, at) = (e.GetCurrentPoint(this).Position, Part(Value));
            e.Handled = true;
        };
        face.PointerMoved += (_, e) =>
        {
            if (last is not { } was) { if (lastOver != this) Rest(); return; }
            var p = e.GetCurrentPoint(this).Position;
            if (draft == null && Math.Abs(p.X - was.X) + Math.Abs(p.Y - was.Y) < 1) return;
            // Shift moves four times slower.
            Go((p.X - was.X - (p.Y - was.Y)) / (Look.Down(VirtualKey.Shift) ? 720 : 180));
            last = p;
        };
        void Up(object s, PointerRoutedEventArgs e) { if (last == null) return; last = null; face.ReleasePointerCapture(e.Pointer); Finish(); }
        face.PointerReleased += Up;
        face.PointerCaptureLost += Up;
        face.PointerEntered += (_, _) => Rest();
        face.PointerExited += (_, _) => { since = DateTime.MaxValue; if (lastOver == this) lastOver = null; Draw(); };
        face.DoubleTapped += (_, _) => { draft = null; if (Value != Standard) Commit(Standard); };
        face.PointerWheelChanged += (_, e) =>
        {
            // A wheel that only scrolls the panel over the knob does not turn it.
            if (DateTime.Now - since < TimeSpan.FromMilliseconds(400)) { Rest(); return; }
            if (draft == null) at = Part(Value);
            Go(e.GetCurrentPoint(face).Properties.MouseWheelDelta / 120.0 * (Look.Down(VirtualKey.Shift) ? 0.005 : 0.02));
            late.Stop();
            late.Start();
            e.Handled = true;
        };
        IsTabStop = UseSystemFocusVisuals = true;
        KeyDown += (_, e) =>
        {
            if (e.OriginalSource as Dial != this || e.Key is not (VirtualKey.Left or VirtualKey.Down or VirtualKey.Right or VirtualKey.Up)) return;
            if (draft == null) at = Part(Value);
            Go(e.Key is VirtualKey.Left or VirtualKey.Down ? -0.02 : 0.02);
            late.Stop();
            late.Start();
            e.Handled = true;
        };
        // The whole turn is one edit, so one undo.
        late.Tick += (_, _) => Finish();
        Unloaded += (_, _) => Finish();
        place.Tapped += (_, _) => Type();
        Draw();
    }

    void Rest() { since = DateTime.Now; lastOver = this; Draw(); }

    void Go(double by)
    {
        at = Math.Clamp(at + by, 0, 1);
        draft = Whole(at);
        Draw();
        Live?.Invoke(draft.Value);
    }

    void Finish()
    {
        late.Stop();
        if (draft is not { } v) return;
        draft = null;
        if (v != Value) Commit(v);
    }

    void Draw()
    {
        double now = draft ?? Value, p = Part(now), zero = Part(Standard);
        for (var i = 0; i < 25; i++)
        {
            var f = i / 24.0;
            dots[i].Fill = (p >= zero ? f >= zero - 0.001 && f <= p + 0.001 : f <= zero + 0.001 && f >= p - 0.001) ? Look.Brush("Copper") : Look.Grey(0.3);
        }
        turn.Angle = (p * 2 - 1) * Turn * 180 / Math.PI;
        body.Stroke = lastOver == this && IsEnabled ? Look.Brush("Copper") : new SolidColorBrush(Microsoft.UI.Colors.Black);
        number.Text = Format(now);
        number.Foreground = Look.Brush(Math.Abs(now - Standard) < 1e-9 ? "Faint" : "Gold");
    }

    void Type()
    {
        if (!IsEnabled || place.Child is TextBox) return;
        var box = new TextBox { Text = Math.Round(Value * Times, 2).ToString("0.##"), FontSize = 11.5, Padding = new(2, 0, 2, 0), MinHeight = 18, Height = 18, MinWidth = 0, TextAlignment = TextAlignment.Center, BorderThickness = new(0) };
        AutomationProperties.SetName(box, Title);
        var open = true;
        var was = box.Text;
        void Close(bool keep)
        {
            if (!open) return;
            open = false;
            place.Child = number;
            if (keep && box.Text != was && Number(box.Text) is { } v && Math.Clamp(v / Times, Low, High) is var w && w != Value) Commit(w);
        }
        box.KeyDown += (_, e) =>
        {
            if (e.Key is VirtualKey.Enter or VirtualKey.Escape) { e.Handled = true; Close(e.Key == VirtualKey.Enter); }
        };
        box.LostFocus += (_, _) => Close(true);
        place.Child = box;
        box.Loaded += (_, _) => { box.Focus(FocusState.Programmatic); box.SelectAll(); };
    }

    /// Accepts "1,5", "150%", "0.5 s".
    static double? Number(string s)
    {
        s = string.Concat(s.Replace(',', '.').Replace('−', '-').Where(c => char.IsAsciiDigit(c) || c is '.' or '-' or '+'));
        return double.TryParse(s, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out var v) && double.IsFinite(v) ? v : null;
    }

    protected override AutomationPeer OnCreateAutomationPeer() => new Peer(this);
    sealed partial class Peer(Dial dial) : FrameworkElementAutomationPeer(dial), IRangeValueProvider
    {
        protected override AutomationControlType GetAutomationControlTypeCore() => AutomationControlType.Slider;
        protected override string GetNameCore() => dial.Title;
        protected override object GetPatternCore(PatternInterface p) => p == PatternInterface.RangeValue ? this : base.GetPatternCore(p);
        public bool IsReadOnly => !dial.IsEnabled;
        public double LargeChange => (dial.High - dial.Low) / 10;
        public double SmallChange => (dial.High - dial.Low) / 100;
        public double Maximum => dial.High;
        public double Minimum => dial.Low;
        public double Value => dial.draft ?? dial.Value;
        public void SetValue(double v) { if (dial.IsEnabled) dial.Commit(Math.Clamp(v, dial.Low, dial.High)); }
    }
}

/// A border between two panels. Drag to resize, double click for the standard size.
public sealed partial class Kant : Grid
{
    readonly Border line = new() { Background = Look.Brush("Line") };
    bool upright = true;
    public bool Upright
    {
        get => upright;
        set
        {
            upright = value;
            (Width, Height, line.Width, line.Height) = value ? (7.0, double.NaN, 1.0, double.NaN) : (double.NaN, 7.0, double.NaN, 1.0);
            ProtectedCursor = InputSystemCursor.Create(value ? InputSystemCursorShape.SizeWestEast : InputSystemCursorShape.SizeNorthSouth);
        }
    }
    /// Pixels since the last move, or nothing for the standard size.
    public event Action<double?>? Moved;
    Windows.Foundation.Point? from;

    public Kant()
    {
        Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent);
        Children.Add(line);
        Upright = true;
        ToolTipService.SetToolTip(this, Tr("Przeciągnij, aby zmienić rozmiar. Dwuklik przywraca domyślny."));
        // Measured against the window, because the border itself moves.
        PointerPressed += (_, e) => { if (CapturePointer(e.Pointer)) from = e.GetCurrentPoint(null).Position; };
        PointerMoved += (_, e) =>
        {
            if (from is not { } was) return;
            from = e.GetCurrentPoint(null).Position;
            Moved?.Invoke(upright ? from.Value.X - was.X : from.Value.Y - was.Y);
        };
        PointerReleased += (_, e) => { from = null; ReleasePointerCapture(e.Pointer); };
        PointerCaptureLost += (_, _) => from = null;
        PointerEntered += (_, _) => line.Background = Look.Brush("Copper");
        PointerExited += (_, _) => line.Background = Look.Brush("Line");
        DoubleTapped += (_, _) => Moved?.Invoke(null);
    }
}

/// How loud the montage is now: left and right, from −48 to +6 dB. The red lamp means it was too loud for a film.
public sealed partial class Miernik : Grid
{
    const double Bottom = -48, Top = 6;
    readonly Canvas bars = new();
    readonly Rectangle[] covers = new Rectangle[2];
    readonly Ellipse lamp = new() { Width = 7, Height = 7, Margin = new(0, 8, 0, 5) };
    readonly double[] shown = [-60, -60];
    bool was;

    public Miernik()
    {
        Width = 44;
        Background = Look.Brush("Panel");
        RowDefinitions.Add(new() { Height = GridLength.Auto });
        RowDefinitions.Add(new() { Height = new(1, GridUnitType.Star) });
        RowDefinitions.Add(new() { Height = GridLength.Auto });
        SetRow(bars, 1);
        var unit = new TextBlock { Text = "dB", FontSize = 10, Foreground = Look.Brush("Faint"), HorizontalAlignment = HorizontalAlignment.Center, Margin = new(0, 4, 0, 6) };
        SetRow(unit, 2);
        Children.Add(lamp);
        Children.Add(bars);
        Children.Add(unit);
        lamp.Fill = Look.Grey(0.2);
        lamp.Tapped += (_, _) => lamp.Fill = Look.Grey(0.2);
        bars.SizeChanged += (_, _) => Lay();
        AutomationProperties.SetName(this, Tr("Miernik głośności"));
        ToolTipService.SetToolTip(this, Tr("Szczyt głośności lewego i prawego kanału podczas odtwarzania. Czerwona lampka: przesterowanie."));
    }

    double Y(double db) => bars.ActualHeight * (1 - Math.Clamp((db - Bottom) / (Top - Bottom), 0, 1));

    void Lay()
    {
        bars.Children.Clear();
        for (var i = 0; i < 2; i++)
        {
            foreach (var (a, b, c) in new[] { (Bottom, -12.0, "SoundDark"), (-12.0, -3.0, "Sound"), (-3.0, Top, "Coral") }) Put(new Rectangle { Width = 6, Height = Y(a) - Y(b), Fill = Look.Brush(c) }, i * 8 + 2, Y(b));
            Put(covers[i] = new() { Width = 6, Height = Y(shown[i]), Fill = new SolidColorBrush(Microsoft.UI.Colors.Black) }, i * 8 + 2, 0);
        }
        foreach (var db in new[] { 6.0, 0, -6, -12, -24, -36, -48 })
            Put(new TextBlock { Text = db > 0 ? "+6" : db.ToString("0"), FontSize = 9, Foreground = Look.Brush(db == 0 ? "Ink" : "Faint") }, 21, Math.Clamp(Y(db) - 6, 0, Math.Max(0, bars.ActualHeight - 12)));
        void Put(UIElement e, double x, double y) { Canvas.SetLeft(e, x); Canvas.SetTop(e, y); bars.Children.Add(e); }
    }

    public void Show(bool playing, (float Left, float Right) peak)
    {
        if (playing && !was) lamp.Fill = Look.Grey(0.2);
        was = playing;
        for (var i = 0; i < 2; i++)
        {
            double v = !playing ? 0 : i == 0 ? peak.Left : peak.Right, db = v > 0.001 ? 20 * Math.Log10(v) : -60;
            if (db > 0.05) lamp.Fill = Look.Brush("Coral");
            db = Math.Max(db, Math.Max(-60, shown[i] - 1.1));
            if (db == shown[i] || covers[i] == null) continue;
            shown[i] = db;
            covers[i].Height = Y(db);
        }
    }
}
