using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.System;
using Windows.UI;
using Zmora.Rdzen;

namespace Zmora;

/// Presets: a whole film put together from the library. It plays in the preview, and the axis stays as it was until the film is taken.
public sealed partial class Okno
{
    static readonly Color[] tones = [Color.FromArgb(255, 217, 138, 92), Color.FromArgb(255, 96, 150, 170), Color.FromArgb(255, 214, 178, 94), Color.FromArgb(255, 140, 199, 140), Color.FromArgb(255, 191, 153, 230), Color.FromArgb(255, 230, 140, 153)];
    static readonly (string Name, string About)[] kinds =
    [
        ("fpv", "Szybki lot: przyspieszenia i smuga"), ("zjazd", "Długie ujęcia z kasku albo zza pleców"), ("drop", "Spokojny wstęp, potem mocne wejście"), ("sport", "Zwolnienia w najlepszych chwilach"),
        ("rolka", "Szybkie cięcia na telefon"), ("kino", "Powoli i z czarnymi pasami"), ("podroz", "Po kolei, jak w dniu wyjazdu"), ("zwiastun", "Plansze z napisami i ciemność"), ("rodzinny", "Ludzie, spokój i głosy z filmu"),
        ("spokojny", "Długie, wolne ujęcia"), ("przedpo", "Dwa filmy albo zdjęcia obok siebie"), ("retro", "Jak ze starej taśmy"), ("noc", "Ciemno i z poświatą"), ("zima", "Chłodne barwy i śnieg"), ("stopklatka", "Film staje w pół ruchu"),
        ("pokaz", "Zdjęcia w powolnym ruchu"), ("szybki", "Zdjęcia w szybkim tempie"), ("wspomnienia", "Zdjęcia po kolei, miękkie przejścia"), ("album", "Po kilka zdjęć na ekranie")
    ];

    Order wish = new() { Preset = "" };
    Cook.Dish? dish;
    CancellationTokenSource cooking = new(), tasting = new();
    bool wasPlaying;
    string cookNote = "";
    Canvas? tape;
    Rectangle? tapeHead;
    Button? takeDish, dishPlay;
    FontIcon? dishIcon;
    TextBlock? dishText;
    readonly Dictionary<string, IReadOnlyList<Take>> takes = [];    // what was seen in the recordings, by their paths
    (int Done, int All)? rating;                                    // recordings are being looked through
    bool taking;                                                    // the film goes to the axis as soon as it is ready
    int visit;

    bool Cooking => PresetFoot.Visibility == Visibility.Visible;
    readonly PresetShelf ownPresets = new(System.IO.Path.Combine(Store, "Presety"));
    IEnumerable<Formula> Recipes => Formula.Built.Concat(ownPresets.Own);
    Formula Chosen_ => Recipes.First(p => p.Id == wish.Preset);
    /// The words of the user are never translated.
    static string Titled(Formula p) => p.Own ? p.Name : Tr(p.Name);
    static string Told(Formula p) => p.Own ? Tr($"Twój preset, ujęć: {p.Shots.Count}") : Tr(kinds.First(k => k.Name == p.Id).About);
    /// The look of a preset for its card. One of the user shows its first look, under a key of its own.
    static Rdzen.Style? Face(Formula p) => p.Own && p.Look == null ? p.Shots.FirstOrDefault(s => s.Worn != null) is { Worn.Style: { } own } ? own with { Id = p.Id } : null : Vibe.Find(p.Look)?.Worn?.Style;

    void OpenPresets(object sender, RoutedEventArgs e)
    {
        if (player == null || grab != null || Cooking) return;
        var usable = montage.Library.Where(m => !m.Missing).ToList();
        if (usable.Count == 0) { Tell(Tr("Najpierw dodaj filmy albo zdjęcia do biblioteki."), InfoBarSeverity.Informational); return; }
        var at = Position;
        CloseSource();
        StopSong();
        if (Splitting) CloseSplit();
        player.Pause();
        needle = at;
        skimming = false;
        if (Origin is { } before) wish = before;
        if (wish.Preset == "") wish = wish with { Preset = usable.Count(m => m.Still) > usable.Count(m => !m.Still) ? "pokaz" : "podroz" };
        if (montage.Music.All(m => m.Path != wish.Song || m.Missing)) wish = wish with { Song = null };
        Swap(true);
        ShowCards();
        ShowOptions();
        BuildFoot();
        TasteLooks();
        Rate();
    }

    /// Looks through the recordings one after another. Till then every place is worth the same, so there is something to watch at once.
    async void Rate()
    {
        var now = ++visit;
        var all = montage.Library.Where(m => !m.Missing).ToList();
        List<Media> failed = [];
        for (var i = 0; i < all.Count; i++)
        {
            var m = all[i];
            var work = Task.Run(() => Oko.Survey(m));
            // What is remembered from before comes in a moment, and then the first film is the right one.
            if (rating == null && await Task.WhenAny(work, Task.Delay(400)) != work && now == visit) { rating = (i, all.Count); Recook(); }
            try { takes[m.Path] = await work; }
            catch (Exception e) when (e is Failure or IOException or UnauthorizedAccessException or SharpGen.Runtime.SharpGenException) { failed.Add(m); }
            // Closed in the meantime. The rest is looked through the next time.
            if (now != visit) return;
            if (rating != null) rating = (i + 1, all.Count);
        }
        rating = null;
        Recook();
        if (failed.Count > 0) Tell(Tr("Nie udało się ocenić: ") + string.Join(", ", failed.Select(m => m.Name)), InfoBarSeverity.Warning);
    }

    /// What the preset mode covers is really gone, so the keyboard cannot reach it either.
    void Swap(bool on)
    {
        foreach (var x in new UIElement[] { TopBar, LibraryPanel, LibraryEdge, InspectorPanel, InspectorEdge, AxisEdge, AxisPanel, StatusBar, Transport, Hands, Traced }) x.Visibility = on ? Visibility.Collapsed : Visibility.Visible;
        foreach (var x in new UIElement[] { PresetCards, PresetOptions, PresetFoot }) x.Visibility = on ? Visibility.Visible : Visibility.Collapsed;
        Root.AllowDrop = !on;
        Info.IsOpen = false;
        ShowHint();
    }

    void ClosePresets()
    {
        visit++;
        (rating, taking) = (null, false);
        cooking.Cancel();
        tasting.Cancel();
        dish = null;
        Swap(false);
        foreach (var p in new Panel[] { CardList, Options, PresetFoot }) p.Children.Clear();
        player!.Load(montage, needle);
        Show();
    }

    /// Films from presets on the axis, by their first clip. While it is there, the way back to the settings is open.
    readonly Dictionary<Guid, Order> laid = [];
    Order? Origin => montage.Clips.Count > 0 && laid.GetValueOrDefault(montage.Clips[0].Id) is { } o && Recipes.Any(p => p.Id == o.Preset) ? o : null;

    void Lay(Cook.Dish d, Order o)
    {
        laid[d.Montage.Clips[0].Id] = o;
        Edit(d.Montage with { Library = montage.Library, Music = montage.Music, Name = montage.Name }, 0);
    }
    void ShowLaid()
    {
        OthersButton.Visibility = Origin == null ? Visibility.Collapsed : Visibility.Visible;
        StarButton.Visibility = montage.Clips.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
        AxisBarSized(this, null);
    }

    /// In a narrow window the words nobody clicks make room for the buttons.
    void AxisBarSized(object sender, SizeChangedEventArgs? e)
    {
        var narrow = AxisBar.ActualWidth is > 0 and var w && w < (Origin == null ? 1315 : 1475);
        PresetButton.Content = Origin is { } o ? (narrow ? "" : Tr("Preset: ")) + Titled(Recipes.First(p => p.Id == o.Preset)) : Tr("Presety…");
        (Zoom.Width, AxisKeys.Spacing) = narrow ? (50, 6) : (110, 10);
        AxisHeading.Visibility = narrow ? Visibility.Collapsed : Visibility.Visible;
        Skimmer.Content = narrow ? null : Tr("Podgląd pod kursorem");
    }

    /// The montage on the axis becomes a preset of the user.
    async void SavePreset(object sender, RoutedEventArgs e)
    {
        if (player == null || grab != null || montage.Clips.Count == 0) return;
        var keep = Keep.All;
        var name = new TextBox { Header = Tr("Nazwa"), MaxLength = 30 };
        var parts = new Grid { ColumnSpacing = 8, RowSpacing = 8, ColumnDefinitions = { new() { Width = new(1, GridUnitType.Star) }, new() { Width = new(1, GridUnitType.Star) } } };
        var d = new ContentDialog { Title = Tr("Zapisz jako preset"), PrimaryButtonText = Tr("Zapisz"), CloseButtonText = Tr("Anuluj"), DefaultButton = ContentDialogButton.Primary, IsPrimaryButtonEnabled = false };
        void Check() => d.IsPrimaryButtonEnabled = keep != 0 && !string.IsNullOrWhiteSpace(name.Text);
        foreach (var ((what, title), i) in new[] { (Keep.Cuts, "Cięcia"), (Keep.Colour, "Kolor"), (Keep.Joins, "Przejścia"), (Keep.Pace, "Prędkość i smuga"), (Keep.Tricks, "Efekty"), (Keep.Words, "Napisy i pasy") }.Select((x, i) => (x, i)))
        {
            var one = Look.Switch(Tr(title), true, on => { keep = on ? keep | what : keep & ~what; Check(); });
            one.HorizontalAlignment = HorizontalAlignment.Stretch;
            if (i % 2 == 0) parts.RowDefinitions.Add(new() { Height = GridLength.Auto });
            Grid.SetColumn(one, i % 2);
            Grid.SetRow(one, i / 2);
            parts.Children.Add(one);
        }
        name.TextChanged += (_, _) => Check();
        d.Content = new StackPanel { Width = 360, Spacing = 12, Children = { name, parts, Look.Small(Tr("Zapisuje sam sposób montażu. Filmy, zdjęcia i muzyka nie trafiają do presetu.")) } };
        if (await Ask(d) != ContentDialogResult.Primary) return;
        try
        {
            ownPresets.Save(montage.Preset(name.Text.Trim(), keep, montage.Pulse(beats)));
            Note(Tr("Zapisano preset. Znajdziesz go na początku listy presetów."));
        }
        catch (Exception x) when (x is Failure or IOException or UnauthorizedAccessException) { Tell(Tr("Nie udało się zapisać presetu. ") + x.Message, InfoBarSeverity.Error); }
    }

    async void DeletePreset(Formula p)
    {
        if (!await Confirm(Tr($"Usunąć preset „{p.Name}”?"), Tr("Filmy już ułożone z niego zostaną bez zmian."), Tr("Usuń preset")) || !Cooking) return;
        try { ownPresets.Delete(p); }
        catch (Exception x) when (x is IOException or UnauthorizedAccessException) { Tell(x.Message, InfoBarSeverity.Error); return; }
        if (wish.Preset == p.Id) Ordered(wish with { Preset = "podroz", Seed = 0, Drop = null, Begin = null });
        ShowCards();
        ShowOptions();
    }

    /// Straight on the axis: the same film from other places of the recordings.
    async void OthersPressed(object sender, RoutedEventArgs e)
    {
        if (player == null || grab != null || Origin is not { } o) return;
        var was = montage;
        o = o with { Seed = o.Seed + 1 };
        OthersButton.IsEnabled = false;
        Note(Tr("Układam film…"));
        try
        {
            var song = was.Music.FirstOrDefault(m => m.Path == o.Song && !m.Missing);
            if (song != null) await Measure(song);
            // A film added since then is looked through now. One that cannot be read counts as not seen.
            foreach (var m in was.Library.Where(m => !m.Missing))
                try { takes[m.Path] = await Task.Run(() => Oko.Survey(m)); }
                catch (Exception x) when (x is Failure or IOException or UnauthorizedAccessException or SharpGen.Runtime.SharpGenException) { }
            var cook = Chef(was, o, song);
            var made = await Task.Run(() => cook.Serve(System.IO.Path.Combine(Store, "Obrazy")));
            // Somebody has worked on in the meantime.
            if (closing || Cooking || grab != null || montage.Clips != was.Clips) return;
            if (made.Montage.Breaks(montage)) throw new Failure(Montage.Shut);
            CloseSource();
            Lay(made, wish = o);
        }
        catch (Exception x) when (x is Failure or IOException or UnauthorizedAccessException) { Tell(x.Message, InfoBarSeverity.Informational); }
        finally { OthersButton.IsEnabled = true; }
    }
    Cook Chef(Montage m, Order o, Media? song) => new(m, Recipes.First(p => p.Id == o.Preset), o)
    {
        Parts = new Dictionary<string, (double, double)>(parts), Found = song == null ? null : beats.GetValueOrDefault(song.Path), Takes = new Dictionary<string, IReadOnlyList<Take>>(takes)
    };

    /// The film on the axis should come from the best places, so it waits for them.
    void TakeDish()
    {
        if (rating != null) { taking = !taking; ShowTaking(); return; }
        if (dish is not { } d) return;
        ClosePresets();
        if (d.Montage.Breaks(montage)) { Tell(Montage.Shut, InfoBarSeverity.Informational); return; }
        // The library may have grown since, and the project keeps its own settings.
        Lay(d, wish);
        if (d.Short) Tell(Tr($"Materiału wystarczyło na {d.Montage.Length:0} s."), InfoBarSeverity.Informational);
        PlayButton.Focus(FocusState.Programmatic);
    }

    void ShowTaking() => takeDish!.Content = Tr(taking ? "Przerwij" : "Ułóż film");

    bool PresetKey(VirtualKey k)
    {
        if (k == VirtualKey.Escape && !Typing) { ClosePresets(); return true; }
        if (k != VirtualKey.Space || Typing || FocusManager.GetFocusedElement(Root.XamlRoot) is ComboBox or ComboBoxItem) return false;
        PlayDish();
        return true;
    }

    // MARK: cooking

    void Ordered(Order o)
    {
        wish = o;
        Recook();
    }

    /// Every change puts the film together anew. The work before is dropped.
    async void Recook()
    {
        cooking.Cancel();
        cooking = new();
        var stop = cooking.Token;
        var song = montage.Music.FirstOrDefault(m => m.Path == wish.Song);
        var found = song == null ? null : beats.GetValueOrDefault(song.Path);
        Serve(null, Tr(song != null && found == null ? "Szukam rytmu…" : "Układam film…"));
        // The end of the measuring calls this again.
        if (song != null && found == null) { _ = Measure(song); return; }
        var cook = Chef(montage, wish, song);
        try
        {
            await Task.Delay(120, stop);
            var made = await Task.Run(() => cook.Serve(System.IO.Path.Combine(Store, "Obrazy"), stop), stop);
            if (stop.IsCancellationRequested) return;
            var text = Tr($"{made.Montage.Clips.Count} ujęć • {made.Montage.Length:0.0} s");
            if (made.Short) text += "   " + Tr($"Materiału wystarczyło na {made.Montage.Length:0} s.");
            if (found?.Reason != null) text += "   " + Tr("Ta muzyka nie ma równego rytmu, więc cięcia idą według czasu.");
            Serve(made, text);
            if (cue && made.Drop is { } drop) player!.Seek(Math.Max(0, drop - 2));
            cue = false;
            if (taking && rating == null) TakeDish();
        }
        catch (OperationCanceledException) { }
        catch (Exception e) when (e is Failure or IOException or UnauthorizedAccessException) 
        {
            if (stop.IsCancellationRequested) return;
            Serve(null, e.Message);
            if (rating == null) { taking = false; ShowTaking(); }
        }
    }

    void Serve(Cook.Dish? made, string text)
    {
        dish = made;
        cookNote = text;
        wasPlaying = made != null;
        player!.Load(made?.Montage ?? montage with { Clips = [], Layers = [], Titles = [], Bars = [] }, 0);
        if (made != null) player.Play();
        if (takeDish != null) takeDish.IsEnabled = dishPlay!.IsEnabled = made != null;
        DrawTape();
    }

    void PlayDish()
    {
        if (dish == null) return;
        wasPlaying = !player!.Playing;
        if (player.Playing) player.Pause(); else player.Play();
    }

    /// In place of the usual work of the window, while the presets are open.
    void FollowPreset()
    {
        var t = player!.Position;
        // The film goes round and round until somebody stops it.
        if (dish != null && wasPlaying && !player.Playing) { if (t >= dish.Montage.Length - 0.1) player.Play(); else wasPlaying = false; }
        Loudness.Show(player.Playing, player.Peak);
        Sign(dishIcon!, dishPlay!, player.Playing, Tr("Odtwórz"));
        var text = dish == null ? cookNote : $"{Clock(t)}   {cookNote}";
        if (rating is { } r) text += "   •   " + Tr($"Szukam najlepszych miejsc: {r.Done} z {r.All}") + (taking ? "   " + Tr("Potem film trafi na oś.") : "");
        if (dishText!.Text != text) dishText.Text = text;
        tapeHead!.Visibility = dish == null ? Visibility.Collapsed : Visibility.Visible;
        if (dish != null) Canvas.SetLeft(tapeHead, t / dish.Montage.Length * tape!.ActualWidth);
    }

    // MARK: cards

    void ShowCards()
    {
        CardList.Children.Clear();
        var stills = montage.Library.Count(m => m.Still) > montage.Library.Count(m => !m.Still);
        void Group(string title, IEnumerable<Formula> all)
        {
            CardList.Children.Add(Look.Small(Tr(title)));
            var grid = new Grid { ColumnSpacing = 8, RowSpacing = 10, ColumnDefinitions = { new() { Width = new(1, GridUnitType.Star) }, new() { Width = new(1, GridUnitType.Star) } } };
            foreach (var p in all)
            {
                var id = p.Id;
                var b = Sample(("preset", id), (p.Own ? "★ " : "") + Titled(p), wish.Preset == id, () => { if (wish.Preset == id) return; Ordered(wish with { Preset = id, Seed = 0, Drop = null, Begin = null }); ShowCards(); ShowOptions(); });
                ToolTipService.SetToolTip(b, Told(p));
                if (p.Own) b.ContextFlyout = Menu((Tr("Usuń preset…"), () => DeletePreset(p)));
                ((Grid)((StackPanel)b.Content).Children[0]).Height = 66;
                var n = grid.Children.Count;
                if (n % 2 == 0) grid.RowDefinitions.Add(new() { Height = GridLength.Auto });
                Grid.SetColumn(b, n % 2);
                Grid.SetRow(b, n / 2);
                grid.Children.Add(b);
                if (wish.Preset == id) b.Loaded += (_, _) => b.StartBringIntoView(new() { AnimationDesired = false });
            }
            CardList.Children.Add(grid);
        }
        if (ownPresets.Own.Count > 0) Group("Twoje", ownPresets.Own.AsEnumerable().Reverse());
        foreach (var photos in new[] { stills, !stills }) Group(photos ? "Ze zdjęć" : "Z filmów", Formula.Built.Where(p => p.Stills == photos));
    }

    /// Every card shows the user's own film in the look of its preset.
    void TasteLooks()
    {
        tasting.Cancel();
        tasting = new();
        var stop = tasting.Token;
        var usable = montage.Library.Where(m => !m.Missing).ToList();
        void Ask(bool photos)
        {
            var m = usable.FirstOrDefault(m => m.Still == photos) ?? usable[0];
            var (a, b) = PartOf(m);
            var all = Recipes.Where(p => p.Stills == photos).ToList();
            var looks = all.Select(Face).DistinctBy(s => s?.Id).Select(s => Probka.Styled(new Clip(m, new()), s)).ToList();
            shrinker.Try(m, (a + b) / 2, looks, 160, stop, (key, small) => DispatcherQueue.TryEnqueue(() =>
            {
                if (stop.IsCancellationRequested) return;
                var picture = Bitmap(small.Width, small.Height, small.Bgra);
                foreach (var p in all.Where(p => (Face(p)?.Id ?? "") == (string)key))
                {
                    samples[("preset", p.Id)] = picture;
                    if (sampled.TryGetValue(("preset", p.Id), out var to)) to.Source = picture;
                }
            }));
        }
        Ask(false);
        Ask(true);
    }

    // MARK: options

    void ShowOptions()
    {
        Options.Children.Clear();
        void Put(string title, params UIElement[] parts)
        {
            Options.Children.Add(Look.Heading(Tr(title)));
            foreach (var x in parts) Options.Children.Add(x);
        }
        ComboBox Pick(string title, IEnumerable<string> names, int at, Action<int> act)
        {
            var c = new ComboBox { ItemsSource = names.ToList(), SelectedIndex = at, HorizontalAlignment = HorizontalAlignment.Stretch };
            AutomationProperties.SetName(c, Tr(title));
            c.SelectionChanged += (_, _) => { if (c.SelectedIndex >= 0 && c.SelectedIndex != at) act(at = c.SelectedIndex); };
            return c;
        }
        var preset = Chosen_;
        Options.Children.Add(new TextBlock { Text = Titled(preset), FontSize = 16, TextWrapping = TextWrapping.Wrap, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold });
        Options.Children.Add(Look.Small(Told(preset)));
        if (preset.Own) Options.Children.Add(Look.Row(Look.Key(Tr("Usuń preset…"), () => DeletePreset(preset))));
        var songs = montage.Music.Where(m => !m.Missing).ToList();
        var song = songs.FirstOrDefault(m => m.Path == wish.Song);

        // Only lengths that the song has.
        var lengths = new double[] { 15, 30, 60 }.Where(s => song == null || s < song.Duration - 0.5).ToList();
        if (song != null) lengths.Add(0);
        double Fit(double s) => song != null && s >= song.Duration - 0.5 ? 0 : song == null && s == 0 ? 30 : s;
        wish = wish with { Seconds = Fit(wish.Seconds) };
        string Lasts() => TimeSpan.FromSeconds(Math.Round(wish.Seconds > 0 ? wish.Seconds : song!.Duration)).ToString(@"m\:ss");
        var typed = new TextBox { Text = Lasts(), Width = 76, MaxLength = 7 };
        Segments? ready = null;
        void Last(double s)
        {
            if (s != wish.Seconds) Ordered(wish with { Seconds = s, Drop = null, Begin = null });
            ready!.Mark(lengths.IndexOf(s));
            typed.Text = Lasts();
        }
        ready = new([.. lengths.Select(s => s == 0 ? Tr("Cały utwór") : Tr($"{s:0} s"))], lengths.IndexOf(wish.Seconds), k => Last(lengths[k]));
        // Nothing is built anew here, because a click elsewhere in the panel ends the typing too.
        void Read() { if (Cooking && typed.IsLoaded && typed.Text != Lasts()) Last(Order.Length(typed.Text) is { } s ? Fit(s) : wish.Seconds); }
        AutomationProperties.SetName(typed, Tr("Długość filmu"));
        ToolTipService.SetToolTip(typed, Tr("Wpisz sekundy albo minuty i sekundy, np. 90 lub 1:30. Od 5 sekund do 10 minut."));
        typed.LostFocus += (_, _) => Read();
        typed.KeyDown += (_, e) =>
        {
            if (e.Key is not (Windows.System.VirtualKey.Enter or Windows.System.VirtualKey.Escape)) return;
            e.Handled = true;
            if (e.Key == Windows.System.VirtualKey.Escape) typed.Text = Lasts(); else Read();
        };
        Put("Długość", ready, Look.Row(typed, Look.Small(Tr("własna, np. 1:30"))));

        void Sing(string? path)
        {
            wish = wish with { Song = path, Drop = null, Begin = null };
            ShowOptions();
            Recook();
        }
        Put("Muzyka", Pick("Muzyka", [Tr("Bez muzyki"), .. songs.Select(m => m.Name)], song == null ? 0 : songs.IndexOf(song) + 1, k => Sing(k == 0 ? null : songs[k - 1].Path)),
            Look.Key(Tr("Dodaj muzykę…"), async () => { if ((await Import(await this.Pick([.. SongFiles, .. FilmFiles], Tr("Importuj")), true)).FirstOrDefault() is { } m && Cooking) Sing(m.Path); }));

        if (!preset.Pairs) Put("Tempo", new Segments([Tr("Spokojniej"), Tr("Zwykłe"), Tr("Szybciej")], wish.Tempo, k => Ordered(wish with { Tempo = k })));

        var own = Vibe.Find(preset.Look) is { } v ? Tr("Z presetu: ") + Tr(v.Name) : preset.Shots.Any(s => s.Worn != null) ? Tr("Z presetu") : Tr("Z presetu: bez zmian");
        Put("Wygląd", Pick("Wygląd", [own, .. Vibe.All.Select(v => Tr(v.Name))], wish.Look == null ? 0 : Vibe.All.ToList().FindIndex(v => v.Id == wish.Look) + 1, k => Ordered(wish with { Look = k == 0 ? null : Vibe.All[k - 1].Id })));

        if (!preset.Pairs && montage.Library.Any(m => m.Still && !m.Missing) && montage.Library.Any(m => !m.Still && !m.Missing))
            Put("Zdjęcia", new Segments([Tr("Mniej"), Tr("Zwykle"), Tr("Więcej")], wish.Photos, k => Ordered(wish with { Photos = k })));

        // Without it the frame stays in the middle.
        if (!peopleModel.Ready) Put("Osoby w kadrze", ModelLine(peopleModel, PeopleAbout));

        if (preset.Words != Caption.None)
        {
            var box = new TextBox { Text = wish.Words.Replace("\n", "\r"), AcceptsReturn = true, TextWrapping = TextWrapping.Wrap, MinHeight = 76, MaxHeight = 140, PlaceholderText = Tr(preset.Words == Caption.Trailer ? "Każda linia to osobna plansza" : "Tekst na ekranie") };
            AutomationProperties.SetName(box, Tr("Napis"));
            // While writing the film waits for a pause.
            var late = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(600) };
            late.Tick += (_, _) => { late.Stop(); if (Cooking && box.IsLoaded) Ordered(wish with { Words = box.Text }); };
            box.TextChanged += (_, _) => { if (box.Text == wish.Words) return; late.Stop(); late.Start(); };
            Put("Napis", box);
        }
    }

    // MARK: the tape of cuts

    void BuildFoot()
    {
        PresetFoot.Children.Clear();
        PresetFoot.RowDefinitions.Clear();
        PresetFoot.RowDefinitions.Add(new() { Height = GridLength.Auto });
        PresetFoot.RowDefinitions.Add(new() { Height = GridLength.Auto });
        dishIcon = new() { Glyph = "\uE768", FontSize = 14 };
        dishPlay = new() { Content = dishIcon, Width = 38 };
        AutomationProperties.SetName(dishPlay, Tr("Odtwórz"));
        ToolTipService.SetToolTip(dishPlay, Tr("Spacja"));
        dishPlay.Click += (_, _) => PlayDish();
        dishText = new() { Style = Look.Style("Small"), VerticalAlignment = VerticalAlignment.Center, Margin = new(6, 0, 0, 0) };
        takeDish = new() { Content = Tr("Ułóż film"), Style = Look.Style("CopperKey"), IsEnabled = false };
        ToolTipService.SetToolTip(takeDish, Tr("Film trafi na oś zamiast tego, co na niej jest. Ctrl+Z przywróci poprzedni montaż."));
        takeDish.Click += (_, _) => TakeDish();
        var other = Look.Key(Tr("Inne ujęcia"), () => Ordered(wish with { Seed = wish.Seed + 1 }), Tr("Te same cięcia, ale inne miejsca z nagrań"));
        var close = Look.Key(Tr("Zamknij"), ClosePresets, Tr("Wraca do montażu bez zmian (Esc)"));
        var right = Look.Row(other, close, takeDish);
        right.HorizontalAlignment = HorizontalAlignment.Right;
        PresetFoot.Children.Add(new Grid { Children = { Look.Row(dishPlay, dishText), right } });

        tape = new() { Height = 54, Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent) };
        tapeHead = new() { Width = 2, Height = 54, Fill = Look.Brush("Head"), IsHitTestVisible = false };
        tape.SizeChanged += (_, _) => DrawTape();
        void To(PointerRoutedEventArgs e) { if (dish is { } d) player!.Seek(Math.Clamp(e.GetCurrentPoint(tape).Position.X / tape.ActualWidth, 0, 1) * d.Montage.Length); }
        tape.PointerPressed += (_, e) => { tape.CapturePointer(e.Pointer); To(e); };
        tape.PointerMoved += (_, e) => { if (tape.PointerCaptures?.Count > 0) To(e); };
        tape.PointerReleased += (_, e) => tape.ReleasePointerCapture(e.Pointer);
        Grid.SetRow(tape, 1);
        PresetFoot.Children.Add(tape);
    }

    /// Shots in the colour of their recording, under the beats of the music.
    void DrawTape()
    {
        if (tape == null) return;
        tape.Children.Clear();
        if (dish is not { } d) { tape.Children.Add(tapeHead); return; }
        var k = tape.ActualWidth / d.Montage.Length;
        var files = d.Montage.Clips.Select(c => c.Media.Path).Distinct().ToList();
        double at = 0;
        foreach (var c in d.Montage.Clips)
        {
            var bar = new Rectangle { Width = Math.Max(1, c.Length * k - 1.5), Height = 36, RadiusX = 3, RadiusY = 3, Fill = new SolidColorBrush(tones[files.IndexOf(c.Media.Path) % tones.Length]) };
            ToolTipService.SetToolTip(bar, FormattableString.Invariant($"{c.Media.Name} • {c.Length:0.0} s"));
            Canvas.SetLeft(bar, at * k);
            Canvas.SetTop(bar, 18);
            tape.Children.Add(bar);
            at += c.Length;
        }
        foreach (var b in d.Beats)
        {
            var tick = new Rectangle { Width = 1, Height = b.Strong ? 12 : 6, Fill = Look.Brush(b.Strong ? "Ink" : "Faint"), IsHitTestVisible = false };
            Canvas.SetLeft(tick, b.T * k);
            Canvas.SetTop(tick, b.Strong ? 2 : 8);
            tape.Children.Add(tick);
        }
        tape.Children.Add(tapeHead);
        if (d.Drop is { } drop) tape.Children.Add(Flag(d, drop, k));
    }

    bool cue;       // the film starts shortly before the entry that has just been moved
    bool nudged;    // moved with the arrows, so the new flag takes over the keyboard

    /// Where the music comes in. It can be dragged, or moved with the arrows, and a double click finds it again.
    Thumb Flag(Cook.Dish d, double drop, double k)
    {
        const double wide = 18;
        var flag = new Thumb { Width = wide, Height = 54, IsTabStop = true, UseSystemFocusVisuals = true, Template = (ControlTemplate)Microsoft.UI.Xaml.Markup.XamlReader.Load(
            """
            <ControlTemplate TargetType="Thumb" xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation">
                <Grid Background="Transparent">
                    <Rectangle Width="2" Fill="White" HorizontalAlignment="Center"/>
                    <Polygon Points="0,0 14,0 14,8 7,15 0,8" Fill="White" HorizontalAlignment="Center" VerticalAlignment="Top"/>
                </Grid>
            </ControlTemplate>
            """) };
        AutomationProperties.SetName(flag, Tr("Wejście muzyki"));
        ToolTipService.SetToolTip(flag, Tr("Tu wchodzi mocna część. Przeciągnij, żeby ją przesunąć. Dwuklik szuka jej od nowa."));
        var at = drop;
        void Put(double t) { at = Math.Clamp(t, 1, Math.Max(1, d.Montage.Length - 1)); Canvas.SetLeft(flag, at * k - wide / 2); }
        // Moments of the song file, so the beginning of the song stays where it is.
        void Set()
        {
            if (Math.Abs(at - drop) < 0.01) return;
            cue = true;
            Ordered(wish.Song == null ? wish with { Drop = at } : wish with { Begin = d.From, Drop = d.From + at });
        }
        Put(drop);
        flag.DragDelta += (_, e) => Put(at + e.HorizontalChange / k);
        flag.DragCompleted += (_, _) => Set();
        flag.DoubleTapped += (_, _) => { if (wish.Drop != null) { cue = true; Ordered(wish with { Drop = null, Begin = null }); } };
        flag.KeyDown += (_, e) =>
        {
            if (e.Key is not (VirtualKey.Left or VirtualKey.Right)) return;
            e.Handled = true;
            var right = e.Key == VirtualKey.Right;
            Put(d.Beats.Select(b => b.T).Where(t => right ? t > at + 0.05 : t < at - 0.05).Order().ToList() is { Count: > 0 } next ? right ? next[0] : next[^1] : at + (right ? 0.5 : -0.5));
            nudged = true;
            Set();
        };
        flag.Loaded += (_, _) => { if (nudged) flag.Focus(FocusState.Keyboard); nudged = false; };
        return flag;
    }
}
