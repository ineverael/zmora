using System.Runtime.InteropServices;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media.Imaging;
using Microsoft.Windows.Storage.Pickers;
using Windows.ApplicationModel.DataTransfer;
using Windows.Storage;
using Windows.System;
using Zmora.Rdzen;

namespace Zmora;

/// The window: the montage with its history, the project file, the preview and the export.
public sealed partial class Okno : Window
{
    [ComImport, Guid("63aad0b8-7c24-40ff-85a8-640d944cc325"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface ISwapChainPanelNative { void SetSwapChain(nint chain); }
    [DllImport("user32.dll")] static extern uint GetDpiForWindow(nint window);

    static readonly string[] FilmFiles = [".mp4", ".mov", ".m4v", ".mkv", ".avi", ".mts", ".m2ts", ".webm", ".mxf"];
    static readonly string[] SongFiles = [".mp3", ".wav", ".m4a", ".aac", ".flac", ".ogg", ".opus", ".wma", ".aif", ".aiff"];

    readonly Odtwarzacz? player;
    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(33) };
    Montage montage = Montage.Empty;
    int chosen = -1;                // the clip under the needle
    Guid? layer, title;             // what is selected on the axis besides it, at most one of them. Bars count as a title
    double needle;                  // its place while the preview shows something else
    bool skimming;                  // the preview shows the frame under the pointer
    bool filling;                   // controls are being filled in, nobody moves them
    Stack<Montage> past = [], future = [];
    object? lastChange;             // letters typed in a row are undone together
    DateTime lastTime;
    Montage saved = Montage.Empty;
    string? file, unseen;           // the open project, and what in it only the Mac shows
    bool asking, closing;
    CancellationTokenSource? export;
    Task exportWork = Task.CompletedTask;

    /// Where the needle stands.
    double Position => skimming || Source != null || Cooking ? needle : player?.Position ?? 0;

    public Okno()
    {
        InitializeComponent();
        StartLanguage();
        var icon = Path.Combine(AppContext.BaseDirectory, "Zmora.ico");
        AppWindow.SetIcon(icon);
        Icon.Source = new BitmapImage(new(icon)) { DecodePixelWidth = 64 };
        // In the middle of the screen, as large as on a Mac, but never larger than the screen.
        var area = Microsoft.UI.Windowing.DisplayArea.GetFromWindowId(AppWindow.Id, Microsoft.UI.Windowing.DisplayAreaFallback.Nearest).WorkArea;
        var scale = GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(this)) / 96.0;
        int wide = Math.Min(area.Width, (int)(1440 * scale)), high = Math.Min(area.Height, (int)(900 * scale));
        AppWindow.MoveAndResize(new(area.X + (area.Width - wide) / 2, area.Y + (area.Height - high) / 2, wide, high));
        if (AppWindow.Presenter is Microsoft.UI.Windowing.OverlappedPresenter frame) (frame.PreferredMinimumWidth, frame.PreferredMinimumHeight) = (Math.Min(area.Width, (int)(1120 * scale)), Math.Min(area.Height, (int)(680 * scale)));
        AppWindow.TitleBar.PreferredTheme = Microsoft.UI.Windowing.TitleBarTheme.Dark;
        LibraryEdge.Moved += by => Resize(LibraryColumn, by, 242, 200, 640);
        InspectorEdge.Moved += by => Resize(InspectorColumn, -by, 306, 290, 560);
        AxisEdge.Moved += by =>
        {
            AxisRow.Height = new(by is { } d ? Math.Clamp(AxisRow.Height.Value - d, 110, Math.Max(110, Math.Min(700, AxisRow.Height.Value + Stage.ActualHeight - 160))) : 190);
            DrawAxis();
        };
        try
        {
            player = new();
            WinRT.CastExtensions.As<ISwapChainPanelNative>(Screen).SetSwapChain(player.Chain);
            player.Problem += text => DispatcherQueue.TryEnqueue(() => Tell(text, InfoBarSeverity.Error));
        }
        catch (Exception e)
        {
            Tell(Tr("Nie można uruchomić podglądu na karcie graficznej. ") + e.Message, InfoBarSeverity.Error);
            ImportButton.IsEnabled = HintButton.IsEnabled = ProjectButton.IsEnabled = false;
        }
        Translate(English);
        timer.Tick += (_, _) => Refresh();
        timer.Start();
        Closed += (_, _) =>
        {
            closing = true;
            manual?.Close();
            timer.Stop();
            KeepNow();
            // Another window owns the working copy, so this montage would not come back by itself.
            if (alone == null) KeepCopy();
            export?.Cancel();
            // Lets the broken export tidy up after itself.
            Task.WhenAny(exportWork, Task.Delay(5000)).Wait();
            StopSong();
            EndTapping();
            StopListening();
            shrinker.Dispose();
            player?.Dispose();
        };
        Zyroskop.Folder = System.IO.Path.Combine(Store, "zyroskop");
        Oko.Folder = System.IO.Path.Combine(Store, "Oceny");
        Zyroskop.Ready += GyroTold;
        Quiet.On = notes["spokojne"] != null;
        PrepareProxies();
        Closed += (_, _) => { Zyroskop.Ready -= GyroTold; gone = true; chase?.Stop.Cancel(); desk?.Stop?.Cancel(); paintModel.Fetching?.Cancel(); peopleModel.Fetching?.Cancel(); making?.Stop.Cancel(); copyStop?.Cancel(); };
        Take(Tool.Plain);
        StartAssistant();
        Show();
        kept = montage;
        Mutex mine = new(false, @"Local\Zmora.kopia");
        try { if (mine.WaitOne(0)) alone = mine; } catch (AbandonedMutexException) { alone = mine; }
    }

    /// The preview always keeps its place, whatever the panels want.
    void Resize(ColumnDefinition column, double? by, double standard, double least, double most)
    {
        var room = Root.ActualWidth - LibraryColumn.Width.Value - InspectorColumn.Width.Value - 14 - 420;
        column.Width = new(by is { } d ? Math.Clamp(column.Width.Value + Math.Min(d, Math.Max(0, room)), least, most) : standard);
    }
    void MiddleSized(object sender, SizeChangedEventArgs e)
    {
        // A smaller window takes the room from the panels first.
        var lack = LibraryColumn.Width.Value + InspectorColumn.Width.Value + 14 + 420 - e.NewSize.Width;
        if (lack <= 0) return;
        LibraryColumn.Width = new(Math.Max(200, LibraryColumn.Width.Value - lack));
        InspectorColumn.Width = new(Math.Max(290, InspectorColumn.Width.Value - Math.Max(0, LibraryColumn.Width.Value + InspectorColumn.Width.Value + 14 + 420 - e.NewSize.Width)));
    }

    void Tell(string text, InfoBarSeverity kind)
    {
        Info.Message = text;
        Info.Severity = kind;
        Info.IsOpen = true;
    }
    void Note(string text) => About.Text = text;

    internal static string Clock(double seconds) => TimeSpan.FromMilliseconds(Math.Round(Math.Max(0, seconds) * 1000)).ToString(seconds >= 3600 ? @"h\:mm\:ss\.fff" : @"mm\:ss\.fff");
    static readonly string[] ShapeNames = ["16:9", "9:16", "4:5", "1:1"];

    // MARK: import

    async void ImportFilms(object sender, RoutedEventArgs e) => await Import(await Pick([.. FilmFiles, .. Still.Files, .. SongFiles], Tr("Importuj")));
    async void ImportMusic(object sender, RoutedEventArgs e) => await Import(await Pick([.. SongFiles, .. FilmFiles], Tr("Importuj")), true);

    async Task<string[]> Pick(string[] kinds, string button)
    {
        var picker = new FileOpenPicker(AppWindow.Id) { SuggestedStartLocation = PickerLocationId.VideosLibrary, CommitButtonText = button };
        foreach (var k in kinds) picker.FileTypeFilter.Add(k);
        return [.. (await picker.PickMultipleFilesAsync()).Select(f => f.Path)];
    }

    void FilesOver(object sender, DragEventArgs e)
    {
        if (e.DataView.Contains(StandardDataFormats.StorageItems) && ImportButton.IsEnabled) e.AcceptedOperation = DataPackageOperation.Copy;
    }
    async void FilesDropped(object sender, DragEventArgs e)
    {
        if (e.DataView.Contains(StandardDataFormats.StorageItems)) await Add([.. (await e.DataView.GetStorageItemsAsync()).OfType<StorageFile>().Select(f => f.Path)]);
    }

    /// Films, music or a project given from outside.
    public async Task Add(string[] paths)
    {
        if (paths.FirstOrDefault(p => Path.GetExtension(p).Equals(".lumora", StringComparison.OrdinalIgnoreCase)) is { } project) await Open(project);
        else await Import(paths);
    }

    /// A photo goes to the axis as a film that stands still.
    static string Ready(string path) => Still.Photo(path) ? Still.Make(path, Path.Combine(Store, "Obrazy")) : path;

    /// An iPhone gives a Live Photo as two files. The user says which of them to take, and nothing means neither.
    async Task<string[]?> Living(string[] paths)
    {
        static bool Brief(string p)
        {
            try { return File.Exists(p) && Nagranie.Probe(p) is { HasPicture: true, Duration: < 6 }; }
            catch (Failure) { return false; }
        }
        var pairs = await Task.Run(() => Still.Living(paths, Brief));
        if (pairs.Count == 0) return paths;
        var answer = await Ask(new ContentDialog
        {
            Title = "Live Photos", PrimaryButtonText = Tr("Dodaj jako zdjęcia"), SecondaryButtonText = Tr("Dodaj jako filmy"), CloseButtonText = Tr("Anuluj"), DefaultButton = ContentDialogButton.Primary,
            Content = new TextBlock { TextWrapping = TextWrapping.Wrap, Text = Tr($"Zdjęcia z krótkim filmem obok: {pairs.Count}. Zdjęcie jest ostrzejsze, a film trwa około 3 sekund i ma dźwięk.") }
        });
        return answer == ContentDialogResult.None ? null : Still.Settle(paths, pairs, answer == ContentDialogResult.Secondary);
    }

    /// Gives what could be read. Files only fill the library, nothing jumps onto the axis.
    async Task<List<Media>> Import(string[] paths, bool music = false)
    {
        List<Media> found = [];
        if (player == null || paths.Length == 0 || !ImportButton.IsEnabled) return found;
        List<string> bad = [];
        ImportButton.IsEnabled = false;
        if (!music && await Living(paths) is var settled)
        {
            if (settled == null) { ImportButton.IsEnabled = true; return found; }
            paths = settled;
        }
        foreach (var path in paths)
        {
            try
            {
                var m = await Task.Run(() => Nagranie.Probe(Ready(path)));
                if (music && !m.HasAudio) throw new Failure(Tr("Ten plik nie ma dźwięku."));
                found.Add(m);
            }
            catch (Failure e) { bad.Add($"{Path.GetFileName(path)}: {e.Message}"); }
        }
        ImportButton.IsEnabled = true;
        if (bad.Count > 0) Tell(string.Join("\n", bad), InfoBarSeverity.Warning);
        if (found.Count == 0) return found;
        Edit(montage.Import(found, music));
        Note(Tr($"Dodano do biblioteki: {found.Count}"));
        return found;
    }

    // MARK: history

    void Edit(Montage m, double? at = null, bool free = false)
    {
        // Nothing to undo.
        if (m == montage) { Cut(m, at ?? Position); return; }
        // Switches of tracks are the one thing a lock does not stop.
        if (!free && m.Breaks(montage)) { Tell(Montage.Shut, InfoBarSeverity.Informational); Cut(montage, Position); return; }
        Remember(null);
        Cut(m, at ?? Position);
    }

    /// An edit that may be refused with a reason.
    void Try(Func<Montage, (Montage, double)> edit)
    {
        if (player == null || grab != null) return;
        if (Source == null) player.Pause();
        try { var (m, at) = edit(montage); Edit(m, at); }
        catch (Failure x) { Tell(x.Message, InfoBarSeverity.Informational); }
    }

    void Remember(object? change)
    {
        var again = change != null && change.Equals(lastChange) && DateTime.Now - lastTime < TimeSpan.FromSeconds(1);
        (lastChange, lastTime) = (change, DateTime.Now);
        if (again) return;
        // A hint about the previous step is out of date.
        if (Info.Severity == InfoBarSeverity.Informational) Info.IsOpen = false;
        past.Push(montage);
        future.Clear();
        UndoButton.IsEnabled = true;
        RedoButton.IsEnabled = false;
    }

    void Undo(object sender, RoutedEventArgs e) => Back(past, future);
    void Redo(object sender, RoutedEventArgs e) => Back(future, past);
    void Back(Stack<Montage> from, Stack<Montage> to)
    {
        if (grab != null || !from.TryPop(out var m)) return;
        to.Push(montage);
        lastChange = null;
        Cut(m, Position);
    }

    /// Puts another montage in the window, with the needle at a moment.
    void Cut(Montage m, double at)
    {
        // What the film is made of has not changed, so it need not be loaded again and may play on.
        var same = m with { Titles = montage.Titles, Bars = montage.Bars, Marks = montage.Marks, Library = montage.Library, Music = montage.Music, Name = montage.Name, Past = montage.Past, Suit = montage.Suit, Four = montage.Four, Taps = montage.Taps, Metro = m.Metro is { Click: true } || montage.Metro is { Click: true } ? m.Metro : montage.Metro } == montage;
        var moved = skimming || Math.Abs(at - Position) > 0.0005;
        montage = m;
        if (m.LayerOf(layer) == null) layer = null;
        if (m.Titles.All(t => t.Id != title) && m.Bars.All(b => b.Id != title)) title = null;
        if (picked.Count > 0)
        {
            picked.RemoveWhere(id => m.Index(id) < 0 && m.LayerOf(id) == null && m.Titles.All(t => t.Id != id) && m.Bars.All(b => b.Id != id));
            if (picked.Count < 2) picked = [];
        }
        needle = Math.Clamp(at, 0, Math.Max(0, m.Length));
        if (Source == null && player != null && !Cooking)
        {
            skimming = false;
            if (!same) player.Load(m, at);
            else { player.Words(m); if (moved) player.Seek(at); }
        }
        Show();
    }

    // MARK: project

    async void NewProject(object sender, RoutedEventArgs e)
    {
        if (player == null || await Settings(true) is not { } m) return;
        KeepCopy();
        Begin(m, null, null);
    }

    async void ProjectSettings(object sender, RoutedEventArgs e)
    {
        if (await Settings(false) is not { } m || m == montage) return;
        Edit(m, Position, true);
    }

    /// The dialog of a new montage or of the present one.
    async Task<Montage?> Settings(bool fresh)
    {
        var was = fresh ? Montage.Empty : montage;
        var name = new TextBox { Header = Tr("Nazwa"), Text = was.Name ?? "", PlaceholderText = Tr("Nowy montaż"), MaxLength = 120 };
        var suit = new ToggleSwitch { Header = Tr("Dopasuj do pierwszych filmów"), OnContent = Tr("Tak"), OffContent = Tr("Nie"), IsOn = true, Visibility = fresh ? Visibility.Visible : Visibility.Collapsed };
        var shape = new RadioButtons { Header = Tr("Kształt"), ItemsSource = new[] { Tr("16:9  poziomy"), Tr("9:16  pionowy, na telefon"), Tr("4:5  portret"), Tr("1:1  kwadrat") }, SelectedIndex = (int)was.Shape, MaxColumns = 2 };
        var fps = new RadioButtons { Header = Tr("Klatki"), ItemsSource = new[] { Tr("30 kl./s"), Tr("60 kl./s") }, SelectedIndex = was.Fps == 60 ? 1 : 0, MaxColumns = 2 };
        var four = new RadioButtons { Header = Tr("Jakość"), ItemsSource = new[] { "1080p", "4K" }, SelectedIndex = was.Four ? 1 : 0, MaxColumns = 2 };
        var about = Look.Small(Tr("Podgląd zawsze działa w 1080p. Jakość wybrana tutaj będzie ustawiona przy eksporcie.") + (fresh ? Tr(" Obecny montaż znajdziesz w Projekt → Przywróć kopię roboczą.") : ""));
        about.TextWrapping = TextWrapping.Wrap;
        void Lock() => shape.IsEnabled = fps.IsEnabled = four.IsEnabled = !fresh || !suit.IsOn;
        suit.Toggled += (_, _) => Lock();
        Lock();
        var answer = await Ask(new ContentDialog
        {
            Title = fresh ? Tr("Nowy montaż") : Tr("Ustawienia projektu"), PrimaryButtonText = fresh ? Tr("Utwórz") : Tr("Zmień"), CloseButtonText = Tr("Anuluj"), DefaultButton = ContentDialogButton.Primary,
            Content = new ScrollViewer { Content = new StackPanel { Spacing = 12, Children = { name, suit, shape, fps, four, about } } }
        });
        if (answer != ContentDialogResult.Primary) return null;
        var text = name.Text.Trim();
        return (fresh && suit.IsOn ? was : was.Reshaped((Shape)shape.SelectedIndex, MiddleOf) with { Suit = false, Fps = fps.SelectedIndex == 1 ? 60 : 30, Four = four.SelectedIndex == 1 }) with { Name = text == "" ? null : text };
    }

    /// One question at a time.
    async Task<ContentDialogResult> Ask(ContentDialog d)
    {
        if (asking) return ContentDialogResult.None;
        asking = true;
        player?.Pause();
        try { d.XamlRoot = Root.XamlRoot; return await d.ShowAsync(); }
        catch (COMException) { return ContentDialogResult.None; }
        finally { asking = false; }
    }

    internal async Task<bool> Confirm(string title, string about, string yes) => await Ask(new ContentDialog
    {
        Title = title, Content = new TextBlock { Text = about, TextWrapping = TextWrapping.Wrap }, PrimaryButtonText = yes, CloseButtonText = Tr("Anuluj"), DefaultButton = ContentDialogButton.Close
    }) == ContentDialogResult.Primary;

    void Begin(Montage m, string? path, string? hidden)
    {
        CloseSource();
        StopSong();
        past.Clear();
        future.Clear();
        parts.Clear();
        picked = [];
        (lastChange, layer, title) = (null, null, null);
        (saved, file, unseen) = (m, path, hidden);
        Info.IsOpen = false;
        Cut(m, 0);
    }

    async void SaveProject(object sender, RoutedEventArgs e) => await Save(file);
    async void SaveProjectAs(object sender, RoutedEventArgs e) => await Save(null);

    async Task<bool> Save(string? path)
    {
        if (player == null || grab != null) return false;
        if (path == null)
        {
            var picker = new FileSavePicker(AppWindow.Id) { SuggestedStartLocation = PickerLocationId.VideosLibrary, SuggestedFileName = FileName };
            picker.FileTypeChoices.Add(Tr("Projekt Zmory"), [".lumora"]);
            if (await picker.PickSaveFileAsync() is not { } picked) return false;
            path = picked.Path;
        }
        try
        {
            Projekt.Save(montage, path);
            // The montage is called like its file, also in the steps that can be undone.
            var (old, now) = (montage.Name, Path.GetFileNameWithoutExtension(path));
            Name(old, now);
            (saved, file) = (montage, path);
            Remember(path, montage);
            Show();
            Note(Tr($"Zapisano {Path.GetFileName(path)}"));
            return true;
        }
        catch (Exception x) when (x is Failure or IOException or UnauthorizedAccessException) { Tell(Tr("Projekt nie został zapisany. ") + x.Message, InfoBarSeverity.Error); return false; }
    }

    string FileName
    {
        get
        {
            var name = montage.Name ?? (montage.Clips.Count > 0 ? Path.GetFileNameWithoutExtension(montage.Clips[0].Media.Name) : Tr("Montaż"));
            return string.Concat(name.Select(c => Path.GetInvalidFileNameChars().Contains(c) ? '-' : c));
        }
    }

    /// Undo never brings an old name back.
    void Name(string? old, string? now)
    {
        Montage Named(Montage m) => m.Name == old ? m with { Name = now } : m;
        montage = Named(montage);
        past = new(past.Reverse().Select(Named));
        future = new(future.Reverse().Select(Named));
    }

    void NameTapped(object sender, DoubleTappedRoutedEventArgs e) => RenameProject(sender, e);
    void RenameProject(object sender, RoutedEventArgs e)
    {
        (NameBox.Text, NameBox.Visibility, NameText.Visibility) = (montage.Name ?? "", Visibility.Visible, Visibility.Collapsed);
        // The menu that asked for it gives the focus back first.
        DispatcherQueue.TryEnqueue(Microsoft.UI.Dispatching.DispatcherQueuePriority.Low, () => { NameBox.Focus(FocusState.Programmatic); NameBox.SelectAll(); });
    }
    void NameKey(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key is not (VirtualKey.Enter or VirtualKey.Escape)) return;
        if (e.Key == VirtualKey.Escape) NameBox.Text = montage.Name ?? "";
        e.Handled = true;
        PlayButton.Focus(FocusState.Programmatic);
        NameLeft(sender, e);
    }
    void NameLeft(object sender, RoutedEventArgs e)
    {
        if (NameBox.Visibility == Visibility.Collapsed) return;
        (NameBox.Visibility, NameText.Visibility) = (Visibility.Collapsed, Visibility.Visible);
        var now = NameBox.Text.Trim();
        if (now != (montage.Name ?? "")) Name(montage.Name, now == "" ? null : now);
        Refresh();
    }

    async void OpenProject(object sender, RoutedEventArgs e)
    {
        if (player == null) return;
        var picker = new FileOpenPicker(AppWindow.Id) { SuggestedStartLocation = PickerLocationId.VideosLibrary, FileTypeFilter = { ".lumora" } };
        if (await picker.PickSingleFileAsync() is { } picked) await Open(picked.Path);
    }

    /// draft: a working copy. It knows its own project file, and the films are looked for next to that one.
    async Task<bool> Open(string path, bool draft = false)
    {
        ProjectButton.IsEnabled = ImportButton.IsEnabled = false;
        try
        {
            var doc = await Task.Run(() => Projekt.Read(path));
            var home = draft ? Projekt.Home(doc) : path;
            path = home ?? path;
            foreach (var film in Projekt.Films(doc))
            {
                if (Projekt.Locate(film, path) != null) continue;
                var still = Still.Made(film);
                var name = Still.Name(film[(film.LastIndexOf('/') + 1)..]);
                var answer = await Ask(new ContentDialog
                {
                    Title = Tr("Gdzie jest ten plik?"), PrimaryButtonText = still ? Tr("Wskaż zdjęcie…") : Tr("Wskaż plik…"), CloseButtonText = Tr("Anuluj"), DefaultButton = ContentDialogButton.Primary,
                    Content = new TextBlock { TextWrapping = TextWrapping.Wrap, Text = Tr($"Projekt używa {(still ? Tr("zdjęcia") : Tr("pliku"))} {name}, a nie ma go na tym komputerze w zapisanym miejscu ani obok projektu.") }
                });
                if (answer != ContentDialogResult.Primary) return false;
                var picker = new FileOpenPicker(AppWindow.Id) { SuggestedStartLocation = PickerLocationId.VideosLibrary, CommitButtonText = Tr("Wskaż") };
                foreach (var f in (still ? Still.Files : []).Concat(FilmFiles).Concat(SongFiles)) picker.FileTypeFilter.Add(f);
                if (await picker.PickSingleFileAsync() is not { } picked) return false;
                Projekt.Relink(doc, film, await Task.Run(() => Ready(picked.Path)));
            }
            var (m, hidden) = await Task.Run(() => Projekt.Build(doc, path));
            KeepCopy();
            if (!draft) { m = m with { Name = Path.GetFileNameWithoutExtension(path) }; Remember(path, m); }
            Begin(m, home != null && Directory.Exists(Path.GetDirectoryName(home)) ? home : null, hidden.Length > 0 ? string.Join(", ", hidden) : null);
            if (draft && !await Task.Run(() => Clean(doc, home))) saved = Montage.Empty;
            if (unseen != null) Tell(Tr($"Tego z projektu nie widać jeszcze na Windows: {unseen}. Zapis tu niczego z tego nie usunie."), InfoBarSeverity.Warning);
            return true;
        }
        catch (Exception x) when (x is Failure or IOException or UnauthorizedAccessException or COMException) { Tell(Tr("Projekt nie został otwarty. ") + x.Message, InfoBarSeverity.Error); return false; }
        finally { ProjectButton.IsEnabled = ImportButton.IsEnabled = true; }
    }

    void FpsChosen(object sender, RoutedEventArgs e) => Edit(montage with { Fps = int.Parse((string)((FrameworkElement)sender).Tag), Suit = false }, free: true);
    void ShapeChosen(object sender, RoutedEventArgs e) => Edit(montage.Reshaped((Shape)int.Parse((string)((FrameworkElement)sender).Tag), MiddleOf) with { Suit = false }, free: true);

    // MARK: cutting

    void SplitClip(object sender, RoutedEventArgs e) => Cut(Rdzen.Cut.Split);
    void CutBefore(object sender, RoutedEventArgs e) => Cut(Rdzen.Cut.First);
    void CutAfter(object sender, RoutedEventArgs e) => Cut(Rdzen.Cut.Last);

    void Cut(Cut cut) => Try(m =>
    {
        var t = Position;
        // A chosen sound under the needle is cut instead of the clip.
        if (m.LayerOf(layer) is { } l && m.Visible(l) is { } v && t > v.At && t < v.At + v.Clip.Length) return (m.CutLayer(l.Id, t, cut), t);
        return (m.Do(cut, t), cut == Rdzen.Cut.First ? m.Start(m.Find(t).Index) : t);
    });

    void RemoveChosen() => Try(m =>
    {
        if (picked.Count > 1) return (m.Remove(picked), Position);
        if (title != null) return (m with { Titles = [.. m.Titles.Where(t => t.Id != title)], Bars = [.. m.Bars.Where(b => b.Id != title)] }, Position);
        if (layer is { } l) return (m.RemoveLayer(l), Position);
        if (chosen < 0) return (m, Position);
        return (m.Remove(chosen), m.Start(chosen));
    });

    void ToggleMark(object sender, RoutedEventArgs e) { if (montage.Clips.Count > 0) Edit(montage.ToggleMark(Position)); }

    void Select(Guid? layer, Guid? title)
    {
        if (this.layer == layer && this.title == title && picked.Count == 0) return;
        (this.layer, this.title, picked) = (layer, title, []);
        DrawAxis();
        ShowInspector();
    }

    /// Fills everything after a change of the montage.
    void Show()
    {
        var any = montage.Clips.Count > 0;
        chosen = any ? montage.Find(Position).Index : -1;
        PlayButton.IsEnabled = Place.IsEnabled = Tools.IsHitTestVisible = any;
        foreach (var b in Tools.Children) ((Button)b).IsEnabled = any;
        UndoButton.IsEnabled = past.Count > 0;
        RedoButton.IsEnabled = future.Count > 0;
        ExportButton.IsEnabled = any && export == null;
        FpsButton.Content = Tr($"{montage.Fps} kl./s");
        ShapeButton.Content = ShapeNames[(int)montage.Shape];
        Whole.Text = Clock(montage.Length);
        ShowLibrary();
        ShowHint();
        if (beatsOn) MeasureBeats();
        ShowRhythm();
        ShowLaid();
        DrawAxis();
        ShowInspector();
        if (!any) Note(montage.Layers.Count > 0 ? Tr("Muzyka czeka na osi. Dodaj ujęcia z biblioteki.") : montage.Library.Count > 0 ? Tr("Oś jest pusta. Wybierz fragment w bibliotece.") : "");
        else if (Source == null) Note(OnScreen());
        Fit();
        Refresh();
    }

    void ShowHint()
    {
        Hint.Visibility = montage.Clips.Count > 0 || Source != null || Cooking ? Visibility.Collapsed : Visibility.Visible;
        HintTitle.Text = montage.Library.Count > 0 ? Tr("Oś jest pusta") : Tr("Twój pierwszy montaż");
        HintButton.Visibility = montage.Library.Count > 0 ? Visibility.Collapsed : Visibility.Visible;
    }

    // MARK: preview

    void StageChanged(object sender, SizeChangedEventArgs e) => Fit();
    void ScaleChanged(SwapChainPanel sender, object args) => Fit();

    void Fit()
    {
        double w = Stage.ActualWidth, h = Stage.ActualHeight;
        var (across, down) = Source is { } s ? (s.Width, s.Height) : montage.Size(false);
        var shape = (double)across / down;
        if (w < 8 || h < 8) return;
        (Screen.Width, Screen.Height) = w / h > shape ? (h * shape, h) : (w, w / shape);
        double x = Screen.CompositionScaleX, y = Screen.CompositionScaleY;
        player?.Resize((int)Math.Round(Screen.Width * x), (int)Math.Round(Screen.Height * y), x, y);
    }

    void Refresh()
    {
        var name = (montage.Name ?? Tr("Nowy montaż")) + (montage == saved ? "" : "  •");
        if (NameText.Text != name) (NameText.Text, Title) = (name, name + " – Zmora");
        if (!ReferenceEquals(montage, kept) && Environment.TickCount64 - keptAt > 1000) KeepNow();
        if (player != null && Cooking) { FollowPreset(); return; }
        CheckProposal();
        if (player == null) return;
        CheckTapping();
        CheckListening();
        CheckFiles();
        Loudness.Show(player.Playing || song != null, song?.Peak ?? player.Peak);
        RefreshLibrary();
        var playing = player.Playing;
        var t = Position;
        Now.Text = Clock(t);
        filling = true;
        Place.Value = montage.Length > 0 ? t / montage.Length : 0;
        filling = false;
        PlaceNeedle(t);
        DrawHands();
        ShowSamples();
        Sign(PlayIcon, PlayButton, playing && Source == null, Tr("Odtwórz"));
        if (montage.Clips.Count == 0 || grab != null) return;
        var i = montage.Find(t).Index;
        if (i == chosen) return;
        chosen = i;
        DrawAxis();
        // The panel of a chosen sound or title stays.
        if (title == null && layer == null || tab is Tab.Colour or Tab.Effects or Tab.Assistant) ShowInspector();
        MarkShot();
    }

    internal static void Sign(FontIcon icon, Button button, bool playing, string name)
    {
        var glyph = playing ? "\uE769" : "\uE768";
        if (icon.Glyph == glyph) return;
        icon.Glyph = glyph;
        AutomationProperties.SetName(button, playing ? Tr("Zatrzymaj") : name);
    }

    void PlaceMoved(object sender, Microsoft.UI.Xaml.Controls.Primitives.RangeBaseValueChangedEventArgs e)
    {
        if (!filling && player != null) Go(e.NewValue * montage.Length);
    }

    /// Moves the needle by hand.
    void Go(double t)
    {
        CloseSource();
        skimming = false;
        player!.Pause();
        needle = Math.Clamp(t, 0, montage.Length);
        player.Seek(needle);
    }

    void PlayOrPause(object sender, RoutedEventArgs e) => Toggle();
    void Toggle()
    {
        if (player == null) return;
        StopSong();
        partEnd = null;
        if (player.Playing) { player.Pause(); return; }
        if (skimming) { skimming = false; player.Seek(needle); }
        if (hover != null) HoldSource();
        player.Play();
    }

    /// Letters go to the text that is being written.
    bool Typing => FocusManager.GetFocusedElement(Root.XamlRoot) is TextBox or PasswordBox or RichEditBox;

    void KeyPressed(object sender, KeyRoutedEventArgs e)
    {
        if (Cooking) { e.Handled = PresetKey(e.Key); return; }
        if (TapKey(e.Key, e.KeyStatus.WasKeyDown)) { e.Handled = true; return; }
        var focus = FocusManager.GetFocusedElement(Root.XamlRoot);
        bool ctrl = Look.Down(VirtualKey.Control), shift = Look.Down(VirtualKey.Shift), typing = Typing, any = montage.Clips.Count > 0;
        var free = !ctrl && !typing && !Look.Down(VirtualKey.Menu) && focus is not (ComboBox or ComboBoxItem);
        var source = held != null;
        switch (e.Key)
        {
            case (VirtualKey)188 when ctrl: OpenSettings(this, new()); break; // the comma
            case VirtualKey.F1: OpenManual(this, new()); break;
            case VirtualKey.N when ctrl: NewProject(this, new()); break;
            case VirtualKey.O when ctrl && ProjectButton.IsEnabled: OpenProject(this, new()); break;
            case VirtualKey.S when ctrl: _ = Save(shift ? null : file); break;
            case VirtualKey.I when ctrl && ImportButton.IsEnabled: ImportFilms(this, new()); break;
            case VirtualKey.E when ctrl && ExportButton.IsEnabled: Export(this, new()); break;
            case VirtualKey.T when ctrl && any: AddTitle(this, new()); break;
            case VirtualKey.Z when ctrl && !shift && !typing: Undo(this, new()); break;
            case VirtualKey.Z or VirtualKey.Y when ctrl && !typing: Redo(this, new()); break;
            case VirtualKey.Escape when Splitting && !typing: CloseSplit(); break;
            case VirtualKey.Escape when pointing != null && !typing: Point(null); break;
            case VirtualKey.Escape when tool == Tool.Blade && Source == null && !typing: Take(Tool.Plain); break;
            case VirtualKey.A when free && !source: Take(Tool.Plain); break;
            case VirtualKey.B when free && !source: Take(Tool.Blade); break;
            case VirtualKey.B when ctrl && any && !source: SplitClip(this, new()); break;
            case VirtualKey.Escape when Source != null && !typing: CloseSource(); break;
            case VirtualKey.Escape when typing && ReferenceEquals(focus, titleBox): PlayButton.Focus(FocusState.Programmatic); break;
            case VirtualKey.I when free && source: MarkFrom(this, new()); break;
            case VirtualKey.O when free && source: MarkTo(this, new()); break;
            case VirtualKey.E when free && source: AppendPart(this, new()); break;
            case VirtualKey.Q when free && source: OverPart(this, new()); break;
            case VirtualKey.I or VirtualKey.Q when free && any && !source: CutBefore(this, new()); break;
            case VirtualKey.O or VirtualKey.W when free && any && !source: CutAfter(this, new()); break;
            case VirtualKey.M when free && any && !source: ToggleMark(this, new()); break;
            case VirtualKey.X when ctrl && !typing && !source: CutItems(); break;
            case VirtualKey.C when ctrl && !typing && !source: CopyItems(); break;
            case VirtualKey.V when ctrl && !typing && !source: PasteItems(); break;
            case VirtualKey.D when ctrl && !typing && !source: Duplicate(); break;
            case VirtualKey.A when ctrl && !typing && !source: PickAll(); break;
            case VirtualKey.Delete or VirtualKey.Back when free && !source: RemoveChosen(); break;
            case VirtualKey.Space or VirtualKey.L when free && (e.Key == VirtualKey.Space || player?.Playing == false): Toggle(); break;
            case VirtualKey.K when free: player?.Pause(); break;
            // shortcut: J jumps back a second. Playing backwards needs a decoder that reads the film from its end.
            case VirtualKey.J when free: Step(-montage.Fps); break;
            case VirtualKey.Left or VirtualKey.Right when free && focus is not (Slider or Dial): Step((e.Key == VirtualKey.Left ? -1 : 1) * (shift ? 10 : 1)); break;
            default: return;
        }
        e.Handled = true;
    }

    void Step(int frames)
    {
        if (player == null) return;
        if (Source != null) { player.Pause(); player.Seek(player.Position + (double)frames / montage.Fps); }
        else Go(Position + (double)frames / montage.Fps);
    }
}
