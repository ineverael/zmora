using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.UI;
using Zmora.Rdzen;

namespace Zmora;

/// The parts of the clip tab that shape the picture and the time, in the order of the Mac.
public sealed partial class Okno
{
    Guid? frameEnd;             // the clip whose framing at its end is being set
    bool handles = true;
    bool gyroMore;
    bool gyroAsked;             // the panel waits for news from the gyroscope

    /// The clip that the panels change: a chosen overlay or sound, else the one under the needle.
    Clip? Target => montage.LayerOf(layer)?.Clip ?? (chosen >= 0 && chosen < montage.Clips.Count ? montage.Clips[chosen] : null);

    void Alter(Guid clip, Func<Clip, Clip> change) => Try(m => (m.Change(clip, change), Position));
    /// Seen at once, kept when the knob is let go.
    void Live(Guid clip, Func<Clip, Clip> change) { if (Source == null) player?.Words(montage.Change(clip, change)); }

    static TextBlock Warned(string text) { var t = Look.Small(text); t.Foreground = Look.Brush("Warn"); return t; }

    // MARK: transition

    void ShowJoin(int i)
    {
        var id = montage.Clips[i].Id;
        var j = montage.Clips[i].Join;
        void Set(Func<Join?, Join?> f) => Alter(id, c => c with { Join = f(c.Join) });
        Add(Look.Rule(), Look.Heading(Tr("Wejście po poprzednim ujęciu")));
        var g = new Grid { ColumnSpacing = 4, RowSpacing = 4, ColumnDefinitions = { new() { Width = new(1, GridUnitType.Star) }, new() { Width = new(1, GridUnitType.Star) } } };
        string[] names = [Tr("Cięcie"), .. Join.Titles.Select(t => Tr(t))];
        for (var k = 0; k < names.Length; k++)
        {
            var kind = k - 1;
            if (k % 2 == 0) g.RowDefinitions.Add(new() { Height = GridLength.Auto });
            var b = Look.Key(names[k], () => Set(was => kind < 0 ? null : (was ?? new((Pass)kind)) with { Kind = (Pass)kind }));
            b.HorizontalAlignment = HorizontalAlignment.Stretch;
            if ((j == null ? -1 : (int)j.Kind) == kind) { (b.Background, b.Foreground) = (Look.Brush("SteelFace"), Look.Brush("Dark")); AutomationProperties.SetItemStatus(b, Tr("wybrane")); }
            Grid.SetColumn(b, k % 2);
            Grid.SetRow(b, k / 2);
            g.Children.Add(b);
        }
        Add(g);
        if (j == null) return;
        Add(Look.Knobs(3, new Dial { Title = Tr("Długość"), Value = j.Length, Low = Join.Least, High = Join.Most, Standard = 0.5, Log = true, Format = Seconds, Commit = v => Set(x => x! with { Length = v }) }));
        if (montage.Joint(i) is { } real && real.Length < j.Length - 0.001) Add(Warned(Tr($"Skrócone do {real.Length:0.0} s, bo jedno z ujęć jest krótsze.")));
        if (montage.Clips.Count > 2) Add(Look.Row(Look.Key(Tr("Takie przejście wszędzie"), () => Try(m => (m with { Clips = [.. m.Clips.Select((c, k) => k == 0 ? c : c with { Join = j })] }, Position)))));
        Add(Look.Small(Tr("Długość filmu się nie zmienia. Gdy nagranie nie ma zapasu poza cięciem, na chwilę staje skrajna klatka.")));
    }

    // MARK: place on a divided screen

    /// Small drawing of a layout. A click chooses a pane.
    FrameworkElement PanePicture(Panes layout, int? on, double tall, Action<int>? pick)
    {
        var (w, h) = montage.Size(false);
        double k = tall / Math.Max(w, h), wide = w * k, high = h * k;
        var c = new Canvas { Width = wide, Height = high, Background = new SolidColorBrush(Microsoft.UI.Colors.Black) };
        for (var i = 0; i < Pane.Count(layout); i++)
        {
            var n = i;
            var r = new Pane(layout, i).Full(w, h);
            var face = new Border
            {
                Width = Math.Max(4, r.Width * k - 2), Height = Math.Max(4, r.Height * k - 2), CornerRadius = new(2), Background = i == on ? Look.Brush("Copper") : new SolidColorBrush(Color.FromArgb(36, 255, 255, 255)),
                Child = new TextBlock { Text = $"{i + 1}", FontSize = 9, FontWeight = Microsoft.UI.Text.FontWeights.Bold, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Foreground = Look.Brush(i == on ? "Dark" : "Faint") }
            };
            FrameworkElement part = face;
            if (pick != null)
            {
                var b = new Button { Style = Look.Style("Lamp"), Content = face };
                AutomationProperties.SetName(b, Tr($"Pole {i + 1}, {Tr(Pane.Title(layout))}"));
                if (i == on) AutomationProperties.SetItemStatus(b, Tr("wybrane"));
                b.Click += (_, _) => pick(n);
                part = b;
            }
            Canvas.SetLeft(part, r.X * k + 1);
            Canvas.SetTop(part, r.Y * k + 1);
            c.Children.Add(part);
        }
        var all = new Border { BorderBrush = Look.Brush(on == null ? "Line" : "Copper"), BorderThickness = new(1), CornerRadius = new(3), Child = c, HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center };
        ToolTipService.SetToolTip(all, Tr(Pane.Title(layout)));
        return all;
    }

    void ShowPane(Layer l)
    {
        Add(Look.Rule(), Look.Heading(Tr("Miejsce")));
        Add(Look.Row([.. Enum.GetValues<Panes>().Select(k => PanePicture(k, l.Pane?.Layout == k ? l.Pane.Index : null, 54, i => Try(m => (m.SetPane(l.Id, new(k, i)), Position))))]));
        Add(Look.Row(Look.Key(Tr("Cały kadr"), () => Try(m => (m.SetPane(l.Id, null), Position)), enabled: l.Pane != null)));
        if (l.Pane is not { } p) return;
        Add(Look.Knobs(3, new Dial { Title = Tr("Linia"), Value = p.Gap, Low = 0, High = 20, Format = v => $"{Math.Round(v)} px", Commit = v => Try(m => (m.Line(l.Id, v, p.White), Position)) }));
        Add(new Segments([Tr("Czarna"), Tr("Biała")], p.White ? 1 : 0, k => Try(m => (m.Line(l.Id, p.Gap, k == 1), Position)), true, [p.Gap > 0, p.Gap > 0]), Look.Small(Tr("Linia jest wspólna dla całego podziału.")));
    }

    // MARK: framing

    Framing FramingNow(Clip c, Slot s) => (frameEnd == c.Id ? c.Ends.GetValueOrDefault(s.Key) : null) ?? c.Frame(s);
    /// Filling or showing whole is common to both ends of the movement.
    Clip Framed(Clip c, Slot s, Framing f)
    {
        if (frameEnd == c.Id && c.Ends.ContainsKey(s.Key)) return c.WithEnd(s, f) is var n && c.Frame(s) is var a && a.Fit != f.Fit ? n.With(s, a with { Fit = f.Fit }) : n;
        return c.Ends.GetValueOrDefault(s.Key) is { } e ? c.With(s, f).WithEnd(s, e with { Fit = f.Fit }) : c.With(s, f);
    }

    void ShowFraming(Clip c)
    {
        var id = c.Id;
        var s = montage.SlotOf(id);
        var (w, h) = (s.Rect.Width, s.Rect.Height);
        var f = FramingNow(c, s);
        void Set(Func<Framing, Framing> change) => Alter(id, x => Framed(x, s, change(FramingNow(x, s))));
        Dial Knob(string name, double value, double low, double high, double standard, Func<Framing, double, Framing> set, bool zoom = false) => new()
        {
            Title = name, Value = value, Low = low, High = high, Standard = standard, Log = zoom, Times = zoom ? 1 : 100, Format = zoom ? Times : Percent,
            Live = v => Live(id, x => Framed(x, s, set(FramingNow(x, s), v))), Commit = v => Set(x => set(x, v))
        };
        Add(Look.Rule(), Look.Heading(s.Pane == null ? Tr("Kadr ") + ShapeNames[(int)montage.Shape] : Tr("Kadr pola ") + s.Pane.Mark));
        Add(new Segments([Tr("Wypełnij"), Tr("Cały obraz")], f.Fills(w, h) ? 0 : 1, k => Set(x => x with { Fit = k == 0 ? Rdzen.Fit.Fill : Rdzen.Fit.Whole })));
        var still = !c.FrameFollows;
        Dial across = Knob(Tr("Poziomo"), f.X, 0, 1, 0.5, (x, v) => x with { X = v }), down = Knob(Tr("Pionowo"), f.Y, 0, 1, 0.5, (x, v) => x with { Y = v });
        across.IsEnabled = down.IsEnabled = still;
        Add(Look.Knobs(3, Knob(Tr("Powiększenie"), f.Zoom, 1, 4, 1, (x, v) => x with { Zoom = v }, true), across, down));
        Add(Look.Row(Look.Key(Tr("Na osobę"), () => FrameOn([c]), Tr("Ustawia kadr na osobę. Liczy to Twój komputer, bez internetu.")),
            Look.Key(Tr("Wszystkie ujęcia"), () => FrameOn(montage.Clips.Concat(montage.Layers.Where(l => !l.Sound).Select(l => l.Clip))), Tr("Ustawia tak kadr we wszystkich ujęciach i przebitkach")), Look.Key(Tr("Zeruj"), () => Set(_ => s.Standard), enabled: f != s.Standard)));
        var moves = c.Ends.ContainsKey(s.Key);
        var travel = Look.Switch(Tr("Ruch kadru w ujęciu"), moves, on =>
        {
            frameEnd = null;
            Alter(id, x => x.WithEnd(s, on ? x.Frame(s) : null));
            if (on) FrameEnd(id, true);
        }, Tr("Kadr przechodzi równo od ustawień z początku do ustawień z końca ujęcia"));
        travel.IsEnabled = still;
        Add(travel);
        if (moves)
        {
            Add(new Segments([Tr("Początek"), Tr("Koniec")], frameEnd == id ? 1 : 0, k => FrameEnd(id, k == 1)));
            Add(Look.Small(frameEnd == id ? Tr("Ustawiasz kadr na końcu ujęcia.") : Tr("Ustawiasz kadr na początku ujęcia.")));
        }
        // Photos have more movements to choose from, above.
        else if (!c.Media.Still)
        {
            void Slow(bool near)
            {
                frameEnd = null;
                Alter(id, x =>
                {
                    var a = x.Frame(s);
                    var large = a with { Zoom = Math.Min(4, a.Zoom * 1.15) };
                    return near ? x.With(s, a).WithEnd(s, large) : x.With(s, large).WithEnd(s, a);
                });
            }
            Add(Look.Row(Look.Key(Tr("Powolny najazd"), () => Slow(true), enabled: still), Look.Key(Tr("Powolny odjazd"), () => Slow(false), enabled: still)));
        }
        Add(Look.Small(still ? Tr("Obraz większy od kadru przeciągniesz też na podglądzie.") : Tr("Kadr jedzie za obiektem, więc położenie ustawia ślad.")));
    }

    /// Stands where the edited framing is the only one in the picture.
    void FrameEnd(Guid id, bool end)
    {
        frameEnd = end ? id : null;
        if (Reach(id) is { } r) Go(end ? r.From + Math.Max(0, r.To - r.From - 1.0 / montage.Fps) : r.From);
        ShowInspector();
    }

    /// When a clip is on the screen.
    (double From, double To)? Reach(Guid id)
    {
        if (montage.Index(id) is >= 0 and var i) return (montage.Start(i), montage.Start(i + 1));
        return montage.Layers.FirstOrDefault(l => l.Clip.Id == id) is { Sound: false, Off: false } l && montage.Visible(l) is { } v ? (v.At, v.At + v.Clip.Length) : null;
    }

    // MARK: place, size and turn

    static string Times(double v) => $"{v:0.00}×";

    void ShowPlacing(Clip c, Layer? l)
    {
        var id = c.Id;
        var s = montage.SlotOf(id);
        var p = c.Place(s);
        void Set(Func<Placing, Placing> f) => Alter(id, x => x.With(s, f(x.Place(s))));
        Dial Knob(string name, double value, double low, double high, double standard, Func<Placing, double, Placing> set, bool log = false, bool angle = false) => new()
        {
            Title = name, Value = value, Low = low, High = high, Standard = standard, Log = log, Times = angle ? 1 : 100, Format = angle ? v => $"{Math.Round(v)}°" : Percent,
            Live = v => Live(id, x => x.With(s, set(x.Place(s), v))), Commit = v => Set(x => set(x, v))
        };
        Add(Look.Rule(), new Grid
        {
            Children = { Look.Heading(Tr("Transformacja")), new Border { HorizontalAlignment = HorizontalAlignment.Right, Child = Look.Switch(Tr("Uchwyty"), handles, on => handles = on, Tr("Uchwyty na podglądzie: środek przesuwa, rogi zmieniają wielkość, kółko nad obrazem obraca")) } }
        });
        Add(Look.Knobs(3,
            Knob(Tr("Wielkość"), p.Scale, Placing.Small, Placing.Large, 1, (x, v) => x with { Scale = v }, true), Knob(Tr("Obrót"), p.Turn, -180, 180, 0, (x, v) => x with { Turn = v }, angle: true),
            Knob(Tr("W prawo"), p.X, -1, 1, 0, (x, v) => x with { X = v }), Knob(Tr("W dół"), p.Y, -1, 1, 0, (x, v) => x with { Y = v }), Knob(Tr("Krycie"), p.Opacity, 0, 1, 1, (x, v) => x with { Opacity = v })));
        Add(Look.Switch(Tr("Odbicie lustrzane"), p.Mirror, on => Set(x => x with { Mirror = on })));
        Button Corner(string sign, string name, bool right, bool down) => Named(Look.Key(sign, () => Set(x => Placing.Corner(right, down, s.Rect.Width, s.Rect.Height) with { Mirror = x.Mirror, Opacity = x.Opacity }), name), name);
        Add(Look.Row(Corner("↖", Tr("Mały obraz w lewym górnym rogu"), false, false), Corner("↗", Tr("Mały obraz w prawym górnym rogu"), true, false), Corner("↙", Tr("Mały obraz w lewym dolnym rogu"), false, true), Corner("↘", Tr("Mały obraz w prawym dolnym rogu"), true, true),
            Look.Key(Tr("Zeruj"), () => Set(_ => new()), enabled: p != new Placing())));
        if (l != null)
        {
            var row = montage.Rows(false);
            Add(Look.Row(Look.Key(Tr("Wyżej"), () => Shift(l.Id, true), Tr("Zasłania to, co leży niżej"), row[l.Id] < Count(row) - 1), Look.Key(Tr("Niżej"), () => Shift(l.Id, false), enabled: row[l.Id] > 0), Look.Key(Tr("Na główną ścieżkę"), () => Lower(l.Id))));
        }
        else Add(Look.Row(Look.Key(Tr("Na ścieżkę wyżej"), () => Raise(id), Tr("Ujęcie położy się nad innymi, a oś pod nim się zsunie. Możesz je też przeciągnąć w górę."), montage.Clips.Count > 1)));
        Add(Look.Small(Tr("Wokół zmniejszonego obrazu widać to, co leży niżej na osi.")));
    }

    // MARK: contents

    void ShowSlip(Clip c)
    {
        var (low, high) = montage.Slack(c.Id);
        Add(Look.Rule(), Look.Heading(Tr("Zawartość ujęcia")));
        Add(Look.Knobs(3, new Dial
        {
            Title = Tr("Od sekundy"), Value = c.Start, Low = c.Start + low, High = Math.Max(c.Start + low + 0.05, c.Start + high), Standard = c.Start, IsEnabled = high - low >= 0.05,
            Format = v => TimeSpan.FromSeconds(Math.Max(0, v)).ToString(@"mm\:ss\.f"), Commit = v => Try(m => (m.Slide(c.Id, v - c.Start), Position))
        }));
        Add(Look.Small(Tr("Ujęcie zostaje w tym samym miejscu, zmienia się pokazywany kawałek nagrania. Na osi: przeciągnij ujęcie, trzymając Alt.")));
    }

    // MARK: steadying

    void GyroTold() => DispatcherQueue.TryEnqueue(() => { sought = false; if (gyroAsked && tab == Tab.Clip) ShowInspector(); });

    void ShowSteady(Clip c)
    {
        var id = c.Id;
        double[] levels = [0, 0.3, 0.6, 1];
        var state = Zyroskop.State(c.Media);
        var known = state == GyroState.Ready;
        gyroAsked = state == null;
        Add(Look.Rule(), Look.Heading(Tr("Stabilizacja")));
        // Until it is known whether there is a gyroscope, nobody can say which of the two ways to take.
        var can = state != null || c.Steady > 0;
        Add(new Segments([Tr("Brak"), Tr("Lekko"), Tr("Średnio"), Tr("Mocno")], Array.IndexOf(levels, levels.MinBy(x => Math.Abs(x - c.Steady))), k => Alter(id, x => x with { Steady = levels[k], Gyro = known && x.Steady == 0 && k > 0 ? x.Gyro ?? new() : x.Gyro }), true, [true, can, can, can]));
        if (state == null) Add(Look.Small(Tr("Szukam danych z żyroskopu…")));
        if (c.Steady <= 0) return;
        if (known)
        {
            var more = Look.Key(gyroMore ? Tr("Mniej") : Tr("Więcej…"), () => { gyroMore = !gyroMore; ShowInspector(); });
            more.Visibility = c.Gyro != null ? Visibility.Visible : Visibility.Collapsed;
            Add(Look.Row(Look.Switch(Tr("Z żyroskopu kamery"), c.Gyro != null, on => Alter(id, x => x with { Gyro = on ? new() : null }), Tr("Kamera zapisała w pliku, jak się obracała. To dokładniejsze niż szukanie drgań w obrazie.")), more));
        }
        else if (state != null)
        {
            // A film found again somewhere else may have lost its data.
            if (c.Gyro != null) Add(Look.Row(Look.Key(Tr("Licz drgania z obrazu"), () => Alter(id, x => x with { Gyro = null }))));
            Add(Look.Small(state switch
            {
                GyroState.Held => Tr("Kamera sama ustabilizowała to nagranie, więc danych z żyroskopu nie da się użyć."),
                GyroState.Broken => Tr("Danych z żyroskopu w tym pliku nie da się odczytać."),
                _ => Tr("Ten plik nie ma danych z żyroskopu.")
            } + (c.Gyro == null ? Tr(" Drgania są liczone z obrazu.") : "")));
        }
        if (Zyroskop.Zoom(c, montage.Beyond(c)) is { } zoom) Add(zoom == 0 ? Warned(Zyroskop.Trouble(c, montage.Beyond(c)) ?? Tr("Kamera nie zapisała ruchu dla tego fragmentu, więc obraz zostaje bez zmian.")) : Look.Small(Tr($"Obraz przybliżony o {Math.Max(0, Math.Round((zoom - 1) * 100))}%, żeby nie było widać brzegów.")));
        else if (c.Gyro == null || known)
        {
            gyroAsked = true;
            var line = Look.Small(c.Gyro == null ? Tr("Mierzę drgania kamery…") : Tr("Liczę drogę kamery…"));
            Add(line);
            if (c.Gyro is null or { Repair: > 0 })
            {
                var path = c.Media.Path;
                var stage = c.Gyro == null ? Tr("Mierzę drgania kamery") : Tr("Sprawdzam żyroskop na obrazie");
                Add(Look.Row(Look.Key(Tr("Przerwij"), () => { Zyroskop.StopMending(path); Alter(id, x => x.Gyro == null ? x with { Steady = 0 } : x with { Gyro = x.Gyro with { Repair = 0 } }); })));
                var clock = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(250) };
                clock.Tick += (_, _) => { if (Zyroskop.Mending(path) is { } part) line.Text = $"{stage} • {part * 100:0}%"; };
                line.Loaded += (_, _) => clock.Start();
                line.Unloaded += (_, _) => clock.Stop();
            }
        }
        if (known && gyroMore && c.Gyro != null) Add(GyroPanel(id, c.Gyro));
    }

    StackPanel GyroPanel(Guid id, Gyro g)
    {
        void Set(Func<Gyro, Gyro> f) => Alter(id, x => x with { Gyro = f(x.Gyro ?? new()) });
        Dial Knob(string name, string hint, double value, double low, double standard, Func<Gyro, double, Gyro> set)
        {
            var d = new Dial { Title = name, Value = value, Low = low, High = 1, Standard = standard, Times = 100, Format = Percent, Commit = v => Set(x => set(x, Math.Round(v, 2))) };
            ToolTipService.SetToolTip(d, hint);
            return d;
        }
        var knobs = Look.Knobs(2,
            Knob(Tr("Największe przybliżenie"), Tr("Ile obrazu wolno uciąć na brzegach. Więcej daje spokojniejszy obraz przy ostrych manewrach."), g.Most - 1, 0.05, 0.3, (x, v) => x with { Most = 1 + v }),
            Knob(Tr("Prostuj obiektyw"), Tr("Usuwa wygięcie szerokiego obiektywu. Linie proste robią się proste, a brzegi się rozciągają."), g.Straight, 0, 0, (x, v) => x with { Straight = v }),
            Knob(Tr("Trzymaj poziom"), Tr("Prostuje horyzont. Przy przechyłach drona ucina więcej obrazu."), g.Level, 0, 0, (x, v) => x with { Level = v }),
            Knob(Tr("Popraw żyroskop"), Tr("Dla dronów, których żyroskop źle stabilizuje, na przykład DJI O4 Pro z 2026 roku. Zmora sprawdza ruch na obrazie, więc trwa to dłużej."), g.Repair, 0, 0, (x, v) => x with { Repair = v }));
        foreach (var c in knobs.ColumnDefinitions) c.MaxWidth = 140;
        StackPanel all = new()
        {
            Spacing = 10,
            Children =
            {
                knobs,
                Look.Switch(Tr("Usuwaj falowanie obrazu"), g.Rows, on => Set(x => x with { Rows = on }), Tr("Kamera czyta obraz rząd po rzędzie, więc drgania go wyginają. To je prostuje.")),
                Look.Small(Tr("Obraz dalej drży? Zacznij od „Popraw żyroskop” na 100%.")),
                Look.Row(Look.Key(Tr("Przywróć ustawienia"), () => Set(x => new()), enabled: g != new Gyro()))
            }
        };
        ShowCalm(all);
        return all;
    }

    // MARK: speed

    void SetPace(Guid id, Pace p) => Try(m =>
    {
        var old = m.ClipOf(id)!;
        var next = m.Speed(id, p);
        if (m.Index(id) is not (>= 0 and var i)) return (next, Position);
        // The needle stays on the same picture.
        var now = next.Clips[i];
        return (next, next.Start(i) + Math.Clamp(now.Moment(old.Source(Position - m.Start(i))), 0, Math.Max(0, now.Length - 0.5 / m.Fps)));
    });

    void ShowPace(Clip c, Layer? l)
    {
        var id = c.Id;
        void Set(double a, double b) => SetPace(id, new((0, a), (1, b)));
        Add(Look.Rule(), Look.Heading(Tr("Prędkość")));
        Add(Look.Row([.. new[] { 0.25, 0.5, 1, 2, 4 }.Select(k => Look.Key($"{k:0.##}×", () => Set(k, k)))]));
        if (!c.Curved)
        {
            Dial Knob(string name, double value, Action<double> set) => new() { Title = name, Value = value, Low = Pace.Slowest, High = Pace.Fastest, Standard = 1, Log = true, Format = Times, Commit = set };
            Add(c.Constant ? Look.Knobs(3, Knob(Tr("Stała"), c.Speed, v => Set(v, v))) : Look.Knobs(3, Knob(Tr("Na początku"), c.Speed, v => Set(v, c.SpeedEnd)), Knob(Tr("Na końcu"), c.SpeedEnd, v => Set(c.Speed, v))));
            Add(Look.Switch(Tr("Zmiana prędkości w ujęciu"), !c.Constant, on => Set(c.Speed, on ? c.Speed < 8 ? Math.Min(8, c.Speed * 2) : 4 : c.Speed)));
        }
        if (l?.Pane == null)
        {
            var now = new Pace(c);
            var ready = new DropDownButton { Content = Tr("Gotowe krzywe"), FontSize = 12, Flyout = Menu([.. Pace.Ready.Select(r => (Tr(r.Title) + (now.Like(r.Pace) ? "  ✓" : ""), (Action)(() => SetPace(id, r.Pace))))]) };
            Add(Look.Row(ready, Look.Key(Tr("Zeruj"), () => Set(1, 1), enabled: !c.Plain)));
            Add(new Krzywa(now, p => SetPace(id, p)), Look.Small(Tr("Krzywa prędkości. Przeciągnij punkt. Dwuklik dodaje albo usuwa punkt. Od lewej do prawej biegnie nagranie.")));
        }
        if (l is not { Sound: true }) ShowSmooth(c);
        Add(Look.Small(Tr("Wysokość dźwięku pozostaje bez zmian.")));
    }

    // MARK: blur

    void ShowBlur(Clip c)
    {
        var id = c.Id;
        Dial Knob(string name, double value, Func<Clip, double, Clip> set, double standard = 0, bool live = true) => new()
        {
            Title = name, Value = value, Low = 0, High = 1, Standard = standard, Times = 100, Format = Percent, Live = live ? v => Live(id, x => set(x, v)) : null, Commit = v => Alter(id, x => set(x, v))
        };
        Add(Look.Rule(), Look.Heading(Tr("Rozmycie")));
        // The number of frames of the film changes, so a streak is made again after the move.
        var streak = Knob(Tr("Smuga"), c.Blend, (x, v) => x with { Blend = v }, live: false);
        Add(c.Rush == c.RushEnd ? Look.Knobs(3, streak, Knob(Tr("Pęd"), c.Rush, (x, v) => x with { Rush = v, RushEnd = v }))
            : Look.Knobs(3, streak, Knob(Tr("Pęd na początku"), c.Rush, (x, v) => x with { Rush = v }), Knob(Tr("Pęd na końcu"), c.RushEnd, (x, v) => x with { RushEnd = v })));
        // Speed at which two different frames of the film meet in one finished frame.
        if (c.Blend > 0 && c.Samples(montage.Fps) < 2)
        {
            var need = 2.0 * montage.Fps / (c.Media.Fps * c.Blend);
            Add(Look.Small(need > 8 ? Tr("Smuga jest za słaba dla tego nagrania. Zwiększ ją i przyspiesz ujęcie.") : Tr($"Smuga działa od około {Math.Ceiling(need * 2) / 2:0.#}×.")));
        }
        Add(Look.Switch(Tr("Zmiana pędu w ujęciu"), c.Rush != c.RushEnd, on => Alter(id, x => x with { RushEnd = !on ? x.Rush : x.Rush < 0.7 ? x.Rush + 0.3 : x.Rush - 0.3 })));
        if (c.Rush > 0 || c.RushEnd > 0) Add(Look.Knobs(3, Knob(Tr("Środek poziomo"), c.RushX, (x, v) => x with { RushX = v }, 0.5), Knob(Tr("Środek pionowo"), c.RushY, (x, v) => x with { RushY = v }, 0.5)));
        Clip Calm(Clip x) => x with { Blend = 0, Rush = 0, RushEnd = 0, RushX = 0.5, RushY = 0.5 };
        Add(Look.Row(Look.Key(Tr("Ustaw środek na osobie"), () => Aim([c], (_, x, at) => x with { RushX = Math.Clamp(at.X, 0, 1), RushY = Math.Clamp(at.Y, 0, 1) }, (_, _) => Tr("Ustawiono środek pędu")), Tr("Środek pędu zostaje ostry. Miejsce znajduje Twój komputer, bez internetu.")), Look.Key(Tr("Zeruj"), () => Alter(id, Calm), enabled: c != Calm(c))), Look.Small(Tr("Smuga łączy klatki przy przyspieszeniu. Pęd rozmywa brzegi kadru, środek zostaje ostry.")));
    }

    // MARK: cinema bars

    void ShowBars(Bars b)
    {
        void Set(Func<Bars, Bars> f) => Try(m => (m.Bars.FirstOrDefault(x => x.Id == b.Id) is { } now ? m.Change(f(now)) : m, Position));
        Dial Knob(string name, double value, double low, double high, double standard, Func<Bars, double, Bars> set, bool part = false) => new()
        {
            Title = name, Value = value, Low = low, High = high, Standard = standard, Times = part ? 100 : 1, Format = part ? v => $"{v * 100:0.0}%" : Seconds,
            Live = v => { if (Source == null) player?.Words(montage.Change(set(b, v))); }, Commit = v => Set(x => set(x, v))
        };
        var number = montage.Bars.Select(x => (x.Id, montage.VeilOf(x)?.From)).Where(x => x.From != null).OrderBy(x => x.From).ToList().FindIndex(x => x.Id == b.Id) + 1;
        Add(Look.Heading(Tr($"Pasy kinowe B{number}")));
        if (montage.VeilOf(b) is { } v) Add(Plate((Tr("Od"), v.From), (Tr("Pełne od"), v.Shut.From)), Plate((Tr("Pełne do"), v.Shut.To), (Tr("Do"), v.To)));
        else Add(Look.Small(Tr("Pasy są poza przyciętym ujęciem.")));
        Add(Look.Row(Look.Key(Tr("Usuń pasy"), RemoveChosen, "Delete")), Look.Rule(), Look.Heading(Tr("Wygląd pasów")));
        Add(new Segments([Tr("Kinowe"), Tr("Własna")], b.Height == null ? 0 : 1, k => Set(x => x with { Height = k == 1 ? x.Share(montage.Shape) : null })));
        List<UIElement> knobs = [Knob(Tr("Wsuwanie"), b.In, 0, Bars.Slide, 0.7, (x, v) => x with { In = v }), Knob(Tr("Wysuwanie"), b.Out, 0, Bars.Slide, 0.7, (x, v) => x with { Out = v })];
        if (b.Height is { } h) knobs.Insert(0, Knob(Tr("Wysokość"), h, Bars.Low, Bars.High, Bars.Cinema(montage.Shape), (x, v) => x with { Height = v }, true));
        Add(Look.Knobs(3, [.. knobs]), Look.Small(Tr("Pas zakrywa obraz. Gdy ucina głowę, popraw kadr ujęcia.")));
    }
}

/// Speed as a line over the recorded fragment. Points are dragged, a double click adds or removes one.
sealed partial class Krzywa : Canvas
{
    const double High = 112;
    static readonly double Range = Math.Log(Pace.Fastest / Pace.Slowest);
    readonly Pace pace;
    readonly Action<Pace> commit;
    Pace? draft;
    int held = -1;
    Windows.Foundation.Point from;

    double W => Math.Max(20, ActualWidth - 12);
    static double H => High - 12;
    static double Up(double v) => 6 + H * (1 - Math.Log(v / Pace.Slowest) / Range);
    static double Speed(double y)
    {
        var v = Pace.Slowest * Math.Exp(Range * (1 - Math.Clamp(y - 6, 0, H) / H));
        return Math.Abs(v - 1) < 0.06 ? 1 : Math.Clamp(Math.Round(v * 20) / 20, Pace.Slowest, Pace.Fastest);
    }
    double Far(Knot k, Windows.Foundation.Point p) => Math.Sqrt(Math.Pow(6 + k.At * W - p.X, 2) + Math.Pow(Up(k.Speed) - p.Y, 2));
    int Near(Pace p, Windows.Foundation.Point q) => Enumerable.Range(0, p.Points.Length).MinBy(i => Far(p.Points[i], q)) is var i && Far(p.Points[i], q) < 14 ? i : -1;

    public Krzywa(Pace pace, Action<Pace> commit)
    {
        (this.pace, this.commit, Height, Background) = (pace, commit, High, Look.Brush("Panel"));
        AutomationProperties.SetName(this, Tr($"Krzywa prędkości, punktów: {pace.Points.Length}"));
        SizeChanged += (_, _) => Draw();
        PointerPressed += (_, e) =>
        {
            from = e.GetCurrentPoint(this).Position;
            held = Near(pace, from);
            if (held >= 0 && !CapturePointer(e.Pointer)) held = -1;
            Draw();
        };
        PointerMoved += (_, e) =>
        {
            var p = e.GetCurrentPoint(this).Position;
            if (held < 0 || draft == null && Math.Abs(p.X - from.X) + Math.Abs(p.Y - from.Y) <= 2) return;
            var all = pace.Points;
            var at = held == 0 || held == all.Length - 1 ? all[held].At : Math.Min(all[held + 1].At - 0.02, Math.Max(all[held - 1].At + 0.02, (p.X - 6) / W));
            draft = new(all.SetItem(held, new(at, Speed(p.Y))));
            Draw();
        };
        PointerReleased += (_, e) => { ReleasePointerCapture(e.Pointer); Done(); };
        PointerCaptureLost += (_, _) => Done();
        DoubleTapped += (_, e) => Toggle(e.GetPosition(this));
    }

    void Done()
    {
        var made = draft;
        (draft, held) = (null, -1);
        if (made is { Valid: true }) commit(made); else Draw();
    }

    /// Takes away the point under the mouse, or puts a new one there.
    void Toggle(Windows.Foundation.Point q)
    {
        var all = pace.Points;
        if (Near(pace, q) is >= 0 and var i)
        {
            if (i > 0 && i < all.Length - 1) commit(new(all.RemoveAt(i)));
            return;
        }
        var at = Math.Clamp((q.X - 6) / W, 0.02, 0.98);
        if (all.Length >= Knot.Most + 2 || all.Any(k => Math.Abs(k.At - at) < 0.02)) return;
        commit(new(all.Insert(all.IndexOf(all.First(k => k.At > at)), new(at, Speed(q.Y)))));
    }

    void Draw()
    {
        Children.Clear();
        void Put(UIElement e, double x, double y) { SetLeft(e, x); SetTop(e, y); Children.Add(e); }
        foreach (var v in new[] { 0.5, 1, 2, 4 })
        {
            Put(new Rectangle { Width = W, Height = 1, Fill = new SolidColorBrush(Color.FromArgb((byte)(v == 1 ? 70 : 26), 255, 255, 255)) }, 6, Up(v));
            Put(new TextBlock { Text = $"{v:0.##}×", FontSize = 9, Foreground = Look.Brush("Faint") }, 8, Up(v) - 13);
        }
        var p = (draft ?? pace).Points;
        var line = new Polyline { Stroke = Look.Brush("Copper"), StrokeThickness = 2 };
        foreach (var k in p) line.Points.Add(new(6 + k.At * W, Up(k.Speed)));
        Children.Add(line);
        for (var i = 0; i < p.Length; i++) Put(new Ellipse { Width = 11, Height = 11, Fill = Look.Brush(i == held ? "Head" : "Copper"), Stroke = new SolidColorBrush(Microsoft.UI.Colors.Black), StrokeThickness = 1 }, 0.5 + p[i].At * W, Up(p[i].Speed) - 5.5);
        if (held >= 0) Put(new Border { Background = new SolidColorBrush(Color.FromArgb(180, 0, 0, 0)), Padding = new(3, 1, 3, 1), Child = new TextBlock { Text = $"{p[held].Speed:0.00}×", FontSize = 11 } }, Math.Clamp(6 + p[held].At * W - 18, 2, Math.Max(2, W - 30)), Math.Max(0, Up(p[held].Speed) - 26));
    }
}
