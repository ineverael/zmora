using System.Runtime.InteropServices.WindowsRuntime;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Microsoft.UI.Xaml.Shapes;
using Windows.ApplicationModel.DataTransfer;
using Zmora.Rdzen;

namespace Zmora;

/// The library, the list of clips, and the monitor of one film, which borrows the preview from the montage.
public sealed partial class Okno
{
    readonly Miniatury shrinker = new();
    readonly Dictionary<(string, double, int), WriteableBitmap?> frames = [];
    readonly Dictionary<string, (double From, double To)> parts = [];       // what was marked in each film
    readonly Dictionary<string, (Canvas Over, Rectangle Part, Rectangle Head)> tiles = [];
    Media? held, hover;             // the film kept in the monitor, and the one under the pointer
    Media? carried;                 // dragged from the library
    double heldAt, hoverAt;
    double? partEnd;                // the marked part is playing
    string? clicked;                // after a click the frame stays until the pointer leaves the film
    int look;                       // big pictures, small pictures, list
    object? drawn;                  // for what the library was drawn
    IReadOnlyList<Clip>? listed;
    Glosnik? song;
    Media? playedSong;
    DispatcherTimer? wait;
    string? awaited;

    Media? Source => hover ?? held;
    (double From, double To) PartOf(Media m) => parts.TryGetValue(m.Path, out var p) ? p : Still.Range(m);

    /// A picture of a film. It comes when it is ready.
    void Frame(Image to, Media m, double time, int high)
    {
        if (m.Missing || !m.HasPicture) return;
        // A photo looks the same all the time.
        if (m.Still) time = Still.Middle;
        var key = (m.Path, Math.Round(time, 1), high);
        to.Tag = key;
        if (frames.TryGetValue(key, out var known)) { if (known != null) { to.Source = known; return; } }
        else if (frames.Count > 1500) frames.Clear();
        frames[key] = null;
        shrinker.Ask(m, Math.Clamp(time, 0, m.Duration), high, made => DispatcherQueue.TryEnqueue(() =>
        {
            if (made == null) { frames.Remove(key); return; }
            var b = new WriteableBitmap(made.Width, made.Height);
            using (var s = b.PixelBuffer.AsStream()) s.Write(made.Bgra);
            b.Invalidate();
            frames[key] = b;
            if (key.Equals(to.Tag)) to.Source = b;
        }));
    }

    // MARK: list of files

    void LibrarySized(object sender, SizeChangedEventArgs e) { if (e.NewSize.Width != e.PreviousSize.Width) ShowLibrary(); }
    void LookChosen(object sender, RoutedEventArgs e) { look = int.Parse((string)((FrameworkElement)sender).Tag); ShowLibrary(); }

    void ShowLibrary()
    {
        ShowShots();
        var wide = Math.Max(120, LibraryScroll.ActualWidth - 8);
        var now = (montage.Library, montage.Music, look, wide, playedSong);
        if (now.Equals(drawn)) return;
        drawn = now;
        MeetPhotos();
        LibraryCount.Text = montage.Library.Count > 0 ? montage.Library.Count.ToString() : "";
        Films.Children.Clear();
        tiles.Clear();
        if (montage.Library.Count == 0)
        {
            var b = new Button { Content = Tr("Importuj filmy…"), HorizontalAlignment = HorizontalAlignment.Stretch, Padding = new(10, 18, 10, 18) };
            b.Click += ImportFilms;
            Films.Children.Add(b);
        }
        var columns = look == 2 ? 1 : Math.Max(1, (int)((wide + 8) / ((look == 0 ? 176 : 92) + 8)));
        for (var i = 0; i < montage.Library.Count; i += columns)
        {
            var row = new Grid { ColumnSpacing = 8 };
            for (var k = 0; k < columns; k++)
            {
                row.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) });
                if (i + k >= montage.Library.Count) continue;
                var tile = Tile(montage.Library[i + k], (wide - (columns - 1) * 8) / columns);
                Grid.SetColumn(tile, k);
                row.Children.Add(tile);
            }
            Films.Children.Add(row);
        }
        Songs.Children.Clear();
        foreach (var m in montage.Music) Songs.Children.Add(SongRow(m));
        MarkTiles();
    }

    static MenuFlyout Menu(params (string Text, Action Act)[] items)
    {
        var f = new MenuFlyout();
        foreach (var (text, act) in items)
        {
            var i = new MenuFlyoutItem { Text = text };
            i.Click += (_, _) => act();
            f.Items.Add(i);
        }
        return f;
    }

    Border Tile(Media m, double wide)
    {
        var list = look == 2;
        double w = list ? 64 : wide - 8, h = w * 9 / 16;
        var image = new Image { Stretch = Stretch.UniformToFill, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        Frame(image, m, Math.Min(1, m.Duration / 2), 180);
        var part = new Rectangle { Height = 3, Fill = Look.Brush("Copper") };
        var head = new Rectangle { Width = 1.5, Height = h, Fill = Look.Brush("Head"), Visibility = Visibility.Collapsed };
        Canvas.SetTop(part, h - 3);
        var over = new Canvas { Children = { part, head } };
        tiles[m.Path] = (over, part, head);
        var picture = new Border { Width = w, Height = h, CornerRadius = new(4), Background = new SolidColorBrush(Microsoft.UI.Colors.Black), Child = new Grid { Children = { image, over } } };
        if (m.Missing) ((Grid)picture.Child).Children.Add(new FontIcon { Glyph = "\uE7BA", Foreground = Look.Brush("Warn"), FontSize = 14 });
        var name = new TextBlock { Text = m.Name, FontSize = look == 0 ? 12 : 11, TextTrimming = TextTrimming.CharacterEllipsis };
        var length = new TextBlock { Text = m.Missing ? Tr("brak pliku") : m.Still ? Tr("zdjęcie") : TimeSpan.FromSeconds(m.Duration).ToString(@"m\:ss"), FontSize = 11, Foreground = Look.Brush("Faint") };
        var words = new StackPanel { Children = { name, length }, VerticalAlignment = VerticalAlignment.Center };
        var tile = new Border
        {
            Tag = m.Path, Padding = new(4), CornerRadius = new(6), CanDrag = !m.Missing,
            Child = new StackPanel { Spacing = list ? 8 : 4, Orientation = list ? Orientation.Horizontal : Orientation.Vertical, Children = { picture, words } }
        };
        AutomationProperties.SetName(tile, m.Name);
        ToolTipService.SetToolTip(tile, m.Missing ? m.Path : $"{m.Name}\n{m.Width} × {m.Height}" + (m.Still ? "" : Tr($"  •  {m.Fps:0.##} kl./s  •  {m.Codec.ToUpperInvariant()}")));
        tile.ContextFlyout = Menu((Tr("Usuń z biblioteki"), () => Forget(m)));
        if (m.Missing) return tile;
        double Place(double x) => m.Still ? Still.Middle : Math.Clamp(x / w, 0, 1) * m.Duration;
        double At(PointerRoutedEventArgs e) => Place(e.GetCurrentPoint(picture).Position.X);
        tile.PointerEntered += (_, e) => HoverSource(m, At(e));
        tile.PointerMoved += (_, e) => HoverSource(m, At(e));
        tile.PointerExited += (_, _) => LeaveSource();
        tile.Tapped += (_, e) => { OpenSource(m, Place(e.GetPosition(picture).X)); clicked = m.Path; };
        tile.DragStarting += (_, e) =>
        {
            LeaveSource();
            carried = m;
            e.Data.SetText(m.Path);
            e.Data.RequestedOperation = DataPackageOperation.Copy;
        };
        tile.DropCompleted += (_, _) => carried = null;
        return tile;
    }

    Border SongRow(Media m)
    {
        var play = new Button { Style = Look.Style("Key"), Content = new FontIcon { Glyph = playedSong == m ? "\uE71A" : "\uE768", FontSize = 11 }, IsEnabled = !m.Missing };
        AutomationProperties.SetName(play, (playedSong == m ? Tr("Zatrzymaj ") : Tr("Odtwórz ")) + m.Name);
        play.Click += (_, _) => { if (playedSong == m) StopSong(); else PlaySong(m); };
        var wave = new Canvas { Height = 16 };
        wave.SizeChanged += (_, _) => Wave(wave, new(m, new()), wave.ActualWidth, 16);
        var length = new TextBlock { Text = m.Missing ? Tr("brak pliku") : TimeSpan.FromSeconds(m.Duration).ToString(@"m\:ss"), FontSize = 11, Foreground = Look.Brush("Faint"), HorizontalAlignment = HorizontalAlignment.Right };
        var name = new TextBlock { Text = m.Name, FontSize = 11.5, TextTrimming = TextTrimming.CharacterEllipsis, Margin = new(0, 0, 40, 0) };
        var words = new StackPanel { Children = { new Grid { Children = { name, length } }, wave } };
        Grid.SetColumn(words, 1);
        var row = new Border
        {
            Background = Look.Brush("Tile"), CornerRadius = new(4), Padding = new(5), CanDrag = !m.Missing,
            Child = new Grid { ColumnSpacing = 7, ColumnDefinitions = { new() { Width = GridLength.Auto }, new() { Width = new(1, GridUnitType.Star) } }, Children = { play, words } }
        };
        AutomationProperties.SetName(row, m.Name);
        ToolTipService.SetToolTip(row, m.Name + Tr("\nPrzeciągnij na oś albo kliknij prawym przyciskiem."));
        row.ContextFlyout = m.Missing ? Menu((Tr("Usuń z biblioteki"), () => Forget(m))) : Menu((Tr("Dodaj na oś przy głowicy"), () => PutMusic(m, Position)), (Tr("Usuń z biblioteki"), () => Forget(m)));
        row.DragStarting += (_, e) => { carried = m; e.Data.SetText(m.Path); e.Data.RequestedOperation = DataPackageOperation.Copy; };
        row.DropCompleted += (_, _) => carried = null;
        return row;
    }

    void Forget(Media m)
    {
        if (Source?.Path == m.Path) CloseSource();
        if (playedSong == m) StopSong();
        Try(x => (x.Forget(m), Position));
    }

    void PutMusic(Media m, double t) => Try(x =>
    {
        var next = x.AddMusic(m, t, out var id);
        (layer, title) = (id, null);
        return (next, Position);
    });

    void PlaySong(Media m)
    {
        StopSong();
        player?.Pause();
        // A broken song is silent; a missing sound card tells why.
        try { song = new(new([new(m, new())]), 0); playedSong = m; }
        catch (Exception e) when (e is Failure or System.Runtime.InteropServices.COMException) { Tell(Tr("Nie można odtworzyć dźwięku. ") + e.Message, InfoBarSeverity.Error); }
        ShowLibrary();
    }

    void StopSong()
    {
        if (song == null) return;
        song.Dispose();
        (song, playedSong) = (null, null);
        ShowLibrary();
        if (Heeded != null) { Heeded = null; ShowAssistant(); }
    }

    // MARK: clips on the axis

    void ShowShots()
    {
        if (ReferenceEquals(listed, montage.Clips)) return;
        listed = montage.Clips;
        Shots.Items.Clear();
        for (var i = 0; i < montage.Clips.Count; i++)
        {
            var c = montage.Clips[i];
            var g = new Grid { ColumnSpacing = 8, ColumnDefinitions = { new() { Width = GridLength.Auto }, new() { Width = new(1, GridUnitType.Star) }, new() { Width = GridLength.Auto }, new() { Width = GridLength.Auto } } };
            void Put(FrameworkElement e, int k) { Grid.SetColumn(e, k); e.VerticalAlignment = VerticalAlignment.Center; g.Children.Add(e); }
            Put(new TextBlock { Text = $"{i + 1}", FontSize = 11.5, MinWidth = 16, Foreground = Look.Brush("Copper") }, 0);
            Put(new TextBlock { Text = c.Media.Name, FontSize = 11.5, TextTrimming = TextTrimming.CharacterEllipsis }, 1);
            if (c.Muted) Put(new FontIcon { Glyph = "\uE74F", FontSize = 11, Foreground = Look.Brush("Faint") }, 2);
            Put(new TextBlock { Text = TimeSpan.FromSeconds(Math.Round(c.Length, 1)).ToString(@"m\:ss\.f"), FontSize = 11, Foreground = Look.Brush("Faint") }, 3);
            var item = new ListViewItem { Content = g };
            AutomationProperties.SetName(item, $"{i + 1}. {c.Media.Name}");
            Shots.Items.Add(item);
        }
        MarkShot();
    }

    void MarkShot()
    {
        if (Shots.SelectedIndex == chosen || chosen >= Shots.Items.Count) return;
        Shots.SelectedIndex = chosen;
        if (chosen >= 0) Shots.ScrollIntoView(Shots.Items[chosen]);
    }

    void ShotClicked(object sender, ItemClickEventArgs e)
    {
        var i = Shots.Items.IndexOf(Shots.Items.FirstOrDefault(x => x == e.ClickedItem || (x as ListViewItem)?.Content == e.ClickedItem));
        if (i < 0) return;
        Select(null, null);
        Go(montage.Start(i));
    }

    // MARK: one film in the preview

    void HoverSource(Media m, double t)
    {
        if (player == null || player.Playing || Pinned.IsChecked == true || asking || clicked == m.Path || grab != null) return;
        hoverAt = t;
        if (hover?.Path == m.Path) { wait?.Stop(); player.Seek(t); return; }
        // Passing over a film on the way elsewhere opens nothing.
        if (wait?.IsEnabled == true && awaited == m.Path) return;
        Later(80, m.Path, () => Lend(m, hoverAt, true));
    }

    void LeaveSource()
    {
        clicked = null;
        wait?.Stop();
        if (hover == null) return;
        Later(120, null, () =>
        {
            hover = null;
            if (held != null) Lend(held, heldAt, false); else Return();
        });
    }

    void Later(int ms, string? path, Action act)
    {
        wait?.Stop();
        (wait, awaited) = (new() { Interval = TimeSpan.FromMilliseconds(ms) }, path);
        var mine = wait;
        wait.Tick += (_, _) => { mine.Stop(); if (wait == mine) act(); };
        wait.Start();
    }

    void OpenSource(Media m, double t)
    {
        wait?.Stop();
        if (held != null && held.Path != m.Path) Pinned.IsChecked = false;
        StopSong();
        Lend(m, t, false);
    }

    /// Clicking play on a film under the pointer keeps it.
    void HoldSource() { if (hover != null) Lend(hover, player!.Position, false); }

    /// Shows a film in the preview in place of the montage.
    void Lend(Media m, double t, bool passing)
    {
        if (player == null || passing && player.Playing) return;
        if (Source == null && !skimming) needle = player.Position;
        skimming = false;
        var loaded = Source?.Path == m.Path;
        if (passing) hover = m; else (held, hover, heldAt) = (m, null, t);
        if (loaded) player.Seek(t);
        else player.Load(new([new(m, new())]), t);
        ShowSource();
    }

    void SourceClosed(object sender, RoutedEventArgs e) => CloseSource();
    void CloseSource()
    {
        wait?.Stop();
        if (Source == null) return;
        (held, hover, partEnd) = (null, null, null);
        Pinned.IsChecked = false;
        Return();
    }

    void Return()
    {
        player!.Load(montage, needle);
        ShowSource();
        if (tab == Tab.Colour) ShowInspector();
    }

    void ShowSource()
    {
        // Under a film that only passes by the controls stay as they are, so the picture does not jump.
        Monitor.Visibility = held != null ? Visibility.Visible : Visibility.Collapsed;
        Transport.Visibility = held != null ? Visibility.Collapsed : Visibility.Visible;
        Passing.Visibility = hover != null ? Visibility.Visible : Visibility.Collapsed;
        PassingText.Text = hover?.Name ?? "";
        ShowHint();
        MarkTiles();
        if (held is { } m)
        {
            SourceName.Text = m.Name;
            SourceWhole.Text = Clock(m.Duration);
            SourceRun.Visibility = SourceMarks.Visibility = m.Still ? Visibility.Collapsed : Visibility.Visible;
            StillRow.Visibility = m.Still ? Visibility.Visible : Visibility.Collapsed;
            ShowPart();
            Note(m.Still ? Tr("E   Dodaj na oś     Q   Jako przebitkę") : Tr("I   Początek     O   Koniec     E   Dodaj     Q   Jako przebitkę     Spacja   Odtwarzaj"));
        }
        else if (montage.Clips.Count > 0) Note(OnScreen());
        Fit();
        Refresh();
    }

    void ShowPart()
    {
        if (held is not { } m) return;
        var (a, b) = PartOf(m);
        if (m.Still) StillTime.Child = new Segments([.. Still.Lengths.Select(k => $"{k} s")], Array.IndexOf(Still.Lengths, Math.Round(b - a, 3)), k => { parts[m.Path] = (Still.Middle, Math.Min(m.Duration, Still.Middle + Still.Lengths[k])); ShowPart(); });
        FromButton.Content = Tr("I   Od  ") + Clock(a);
        ToButton.Content = Tr("O   Do  ") + Clock(b);
        PartLength.Text = Clock(b - a);
        Canvas.SetLeft(Part, a / m.Duration * PartBar.ActualWidth);
        Part.Width = Math.Max(2, (b - a) / m.Duration * PartBar.ActualWidth);
        MarkTiles();
    }
    void PartSized(object sender, SizeChangedEventArgs e) => ShowPart();

    /// What is chosen and marked in the library.
    void MarkTiles()
    {
        foreach (var row in Films.Children.OfType<Grid>())
            foreach (var t in row.Children.OfType<Border>())
            {
                var path = (string)t.Tag;
                t.Background = Look.Brush(held?.Path == path ? "TileChosen" : "Tile");
                var (over, part, head) = tiles[path];
                var m = montage.Library.First(x => x.Path == path);
                var wide = ((FrameworkElement)((StackPanel)t.Child).Children[0]).Width;
                var (a, b) = PartOf(m);
                part.Visibility = parts.ContainsKey(path) && !m.Still ? Visibility.Visible : Visibility.Collapsed;
                Canvas.SetLeft(part, a / m.Duration * wide);
                part.Width = Math.Max(2, (b - a) / m.Duration * wide);
                head.Visibility = Source?.Path == path && !m.Still ? Visibility.Visible : Visibility.Collapsed;
            }
    }

    void RefreshLibrary()
    {
        if (song != null && playedSong != null && song.Time > playedSong.Duration + 0.1) StopSong();
        if (Source is not { } m || player == null) return;
        var t = player.Position;
        if (tiles.TryGetValue(m.Path, out var tile)) Canvas.SetLeft(tile.Head, t / m.Duration * ((FrameworkElement)tile.Over.Parent).ActualWidth);
        if (held == null || hover != null) return;
        heldAt = t;
        if (partEnd is { } end && t >= end - 0.5 / Math.Max(24, m.Fps)) { partEnd = null; player.Pause(); player.Seek(end); }
        SourceNow.Text = Clock(t);
        filling = true;
        SourcePlace.Value = t / m.Duration;
        filling = false;
        Sign(SourceIcon, SourcePlay, player.Playing, Tr("Odtwórz film"));
    }

    void SourceMoved(object sender, RangeBaseValueChangedEventArgs e)
    {
        if (filling || held == null || player == null) return;
        partEnd = null;
        player.Pause();
        player.Seek(e.NewValue * held.Duration);
    }

    void MarkFrom(object sender, RoutedEventArgs e) => Mark((p, t) => (t, p.To > t + 0.05 ? p.To : held!.Duration));
    void MarkTo(object sender, RoutedEventArgs e) => Mark((p, t) => (p.From < t - 0.05 ? p.From : 0, t));
    void MarkAll(object sender, RoutedEventArgs e) { if (held != null) { parts.Remove(held.Path); ShowPart(); } }
    void Mark(Func<(double From, double To), double, (double From, double To)> set)
    {
        if (held is not { Still: false } m || player == null) return;
        var p = set(PartOf(m), Math.Clamp(player.Position, 0, m.Duration));
        if (p.To - p.From < 0.05) return;
        parts[m.Path] = p;
        ShowPart();
    }

    void PlayPart(object sender, RoutedEventArgs e)
    {
        if (held == null || player == null) return;
        var (a, b) = PartOf(held);
        player.Pause();
        player.Seek(a);
        partEnd = b;
        player.Play();
    }

    void AppendPart(object sender, RoutedEventArgs e)
    {
        if (held is not { } m) return;
        var (a, b) = PartOf(m);
        Try(x => (Placed(x, m, a, b, x.Clips.Count), needle));
        Note(Tr($"Dodano do osi: {m.Name}, {Clock(b - a)}"));
    }

    /// A photo put on the axis by hand moves a little too, each one differently.
    Montage Placed(Montage x, Media m, double a, double b, int at) => x.Insert(m, a, b, at).DriftOne(Math.Clamp(at, 0, x.Clips.Count), x.Clips.Count(c => c.Media.Still), MiddleOf);

    /// Where the person is in a photo. Till that is known, a little above the middle.
    (double, double) MiddleOf(Media m) => takes.GetValueOrDefault(m.Path) is [{ Middle: { } at }, ..] ? at : (0.5, 0.45);
    async void MeetPhotos()
    {
        foreach (var m in montage.Library.Where(m => m.Still && !m.Missing && !takes.ContainsKey(m.Path)).ToList())
            try { takes[m.Path] = await Oko.Survey(m); }
            catch (Exception e) when (e is Failure or IOException or UnauthorizedAccessException or SharpGen.Runtime.SharpGenException) { }
    }

    /// Over the montage, from where the needle was left.
    void OverPart(object sender, RoutedEventArgs e) { if (held is { } m) PutOver(m, needle); }
}
