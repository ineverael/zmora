using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.Windows.Storage.Pickers;
using Zmora.Rdzen;

namespace Zmora;

/// Smaller copies for the preview, a project packed with its films, and what takes room on the disk. As ProxyOkno.swift and SprzatanieOkno.swift.
public sealed partial class Okno
{
    readonly Storage storage = new(Store);

    static CheckBox Tick(string text, bool on, Action<bool> set, bool enabled = true)
    {
        var b = new CheckBox { Content = new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap }, IsChecked = on, IsEnabled = enabled };
        AutomationProperties.SetName(b, text);
        b.Click += (_, _) => set(b.IsChecked == true);
        return b;
    }
    static Border Tray(UIElement inside) => new() { Child = inside, Padding = new(12), CornerRadius = new(6), Background = Look.Brush("Tile") };
    static ContentDialog Wide(string title, UIElement inside, double width)
    {
        var d = new ContentDialog { Title = title, Content = new ScrollViewer { Content = inside, MaxHeight = 560 } };
        d.Resources["ContentDialogMaxWidth"] = width;
        ((FrameworkElement)inside).Width = width - 80;
        return d;
    }

    // MARK: proxies

    /// One film at a time, only after "Rozpocznij". Nothing starts by itself after a restart.
    sealed class Copying(Proxy need)
    {
        public readonly Proxy Need = need;
        public bool Working, Done;
        public string? Failed;
        public volatile float Part;
        public bool Waiting => !Working && !Done && Failed == null;
    }
    readonly List<Copying> copying = [];
    CancellationTokenSource? copyStop;
    volatile bool copyRest;
    bool Copies => copying.Any(j => j.Working || j.Waiting);

    void PrepareProxies()
    {
        Proxy.On = notes["proxy"] != null;
        Erased.Painter = paintModel.Painter;
        Osoby.Model = peopleModel.Path;
        // Without that disk everything works as before, on this one.
        if (notes["folderProxy"] is { } f && Directory.Exists(System.IO.Path.GetPathRoot(f))) Podklad.Folder = f;
        ShowProxyChoice();
    }
    void ShowProxyChoice()
    {
        ProxyChoice.Children.Clear();
        ProxyChoice.Children.Add(new Segments([Tr("Oryginał"), Tr("Proxy")], Proxy.On ? 1 : 0, k =>
        {
            (Proxy.On, notes["proxy"]) = (k == 1, k == 1 ? "1" : null);
            if (player == null || montage.Clips.Count == 0) return;
            player.Pause();
            ripe = true;
            Note(OnScreen());
        }));
    }

    /// What is on the screen now.
    string OnScreen() => Tr($"{ShapeNames[(int)montage.Shape]}  •  1080p  •  {montage.Fps} kl./s  •  ") + (Proxy.On && Podklad.Seen(montage).Select(c => c.Media).DistinctBy(m => m.Path).ToList() is { Count: > 0 } used
        ? used.Count(m => Proxy.Best(m) != null) switch { 0 => Tr("Oryginały"), var n when n == used.Count => Tr("Proxy"), var n => Tr($"Proxy {n} z {used.Count}, reszta oryginały") } : Tr("Oryginały"));

    string? CopyLine => (copying.Find(j => j.Working) ?? copying.Find(j => j.Waiting)) is not { } now ? null
        : Tr("Proxy ") + (copyRest ? Tr("wstrzymane") : $"{now.Part * 100:0}%") + (copying.Count(j => j.Waiting && j != now) is > 0 and var n ? Tr($"  •  w kolejce {n}") : "");
    void CheckCopies()
    {
        var text = CopyLine ?? "";
        if ((ProxyLine.Content as string) != text) (ProxyLine.Content, ProxyLine.Visibility) = (text, text == "" ? Visibility.Collapsed : Visibility.Visible);
    }

    async void NextCopy()
    {
        if (copyStop != null || copyRest || copying.Find(j => j.Waiting) is not { } job) return;
        var stop = copyStop = new();
        job.Working = true;
        try
        {
            await Task.Run(() => job.Need.Make(stop.Token, v => job.Part = (float)v, () => { while (copyRest) { stop.Token.ThrowIfCancellationRequested(); Thread.Sleep(100); } }));
            job.Done = true;
            // It takes the place of the original only when nothing is playing.
            if (Proxy.On && montage.Clips.Count > 0) ripe = true;
        }
        catch (OperationCanceledException) { copying.Remove(job); }
        catch (Exception e) { job.Failed = e.Message; }
        job.Working = false;
        copyStop = null;
        if (!gone) NextCopy();
    }
    void StopCopies()
    {
        copying.RemoveAll(j => j.Waiting);
        copyRest = false;
        copyStop?.Cancel();
    }

    async void OpenProxies(object sender, RoutedEventArgs e)
    {
        if (player == null) return;
        CloseSource();
        player.Pause();
        var films = montage.Library.Where(m => m is { HasPicture: true, Missing: false, Still: false }).ToList();
        HashSet<string> chosen = [];
        var high = Proxy.Heights[0];
        var all = new StackPanel { Spacing = 12 };
        List<(Media Film, TextBlock Line)> lines = [];
        var progress = Look.Small("");
        progress.Foreground = Look.Brush("Copper");
        ContentDialog? dialog = null;
        bool busy = false, idle = false;      // for what it was drawn

        string Status(Media m) => copying.Find(j => j.Need.Media.Path == m.Path) switch
        {
            { Failed: { } text } => text,
            { Working: true } j => $"{j.Part * 100:0}%",
            { Done: false } => Tr("w kolejce"),
            _ => Proxy.Best(m) is { } f ? Tr($"ma proxy {System.IO.Path.GetFileNameWithoutExtension(f).Split('-')[^1]}p") : Tr("oryginał")
        };
        void Tell() { foreach (var (m, line) in lines) line.Text = Status(m); progress.Text = CopyLine ?? ""; }
        void Draw()
        {
            (busy, idle) = (Copies, making == null);
            (progress.Parent as Panel)?.Children.Clear();
            all.Children.Clear();
            lines.Clear();
            all.Children.Add(Look.Small(Tr("Mniejsze kopie całych filmów. Eksport i dźwięk zawsze korzystają z oryginałów.")));
            void Choose(IEnumerable<string> which) { chosen = [.. which]; Draw(); }
            var size = new Segments([.. Proxy.Heights.Select(h => $"{h}p")], Array.IndexOf(Proxy.Heights, high), k => { high = Proxy.Heights[k]; Draw(); }, enabled: [.. Proxy.Heights.Select(_ => !busy)]) { Width = 130, VerticalAlignment = VerticalAlignment.Center };
            all.Children.Add(AiPanel.Ends(Look.Row(Look.Key(Tr("Użyte na osi"), () => Choose(Podklad.Seen(montage).Select(c => c.Media.Path).Intersect(films.Select(m => m.Path))), enabled: !busy), Look.Key(Tr("Wszystkie"), () => Choose(films.Select(m => m.Path)), enabled: !busy), Look.Key(Tr("Żadne"), () => Choose([]), enabled: !busy)),
                new TextBlock { Text = Tr("Wysokość"), VerticalAlignment = VerticalAlignment.Center }, size));
            var list = new StackPanel();
            foreach (var m in films)
            {
                var line = Look.Small(Status(m));
                (line.VerticalAlignment, line.MaxWidth) = (VerticalAlignment.Center, 300);
                lines.Add((m, line));
                list.Children.Add(AiPanel.Ends(Tick(m.Name, chosen.Contains(m.Path), on => { if (on) chosen.Add(m.Path); else chosen.Remove(m.Path); Draw(); }, !busy), line));
            }
            all.Children.Add(Tray(films.Count == 0 ? Look.Small(Tr("W bibliotece nie ma filmów.")) : new ScrollViewer { Content = list, MaxHeight = 230 }));
            var need = films.Where(m => chosen.Contains(m.Path)).Sum(m => new Proxy(m, high).Bytes);
            var where = Look.Small(Podklad.Folder);
            var room = "?";
            try { room = Size(Podklad.Free()); } catch (Exception x) when (x is IOException or UnauthorizedAccessException) { }
            all.Children.Add(where);
            all.Children.Add(AiPanel.Ends(Look.Row(Look.Key(Tr("Zmień folder…"), Move, enabled: !busy && idle)), Look.Small(Tr($"Około {Size(need)}  •  wolne {room}"))));
            if (busy)
            {
                progress.VerticalAlignment = VerticalAlignment.Center;
                all.Children.Add(Look.Row(Look.Key(copyRest ? Tr("Wznów") : Tr("Wstrzymaj"), () => { copyRest = !copyRest; NextCopy(); Draw(); }), Look.Key(Tr("Anuluj tworzenie"), () => { StopCopies(); Draw(); }), progress));
            }
            if (dialog != null) dialog.IsPrimaryButtonEnabled = !busy && chosen.Count > 0;
            Tell();
        }
        async void Move()
        {
            if (await new FolderPicker(AppWindow.Id) { CommitButtonText = Tr("Wybierz") }.PickSingleFolderAsync() is not { } picked || Copies || making != null) return;
            var folder = System.IO.Path.GetFileName(picked.Path.TrimEnd('\\')) == "Zmora Proxy" ? picked.Path : System.IO.Path.Combine(picked.Path, "Zmora Proxy");
            (Podklad.Folder, notes["folderProxy"], sought) = (folder, folder, false);
            if (montage.Clips.Count > 0) ripe = true;
            Draw();
        }

        dialog = Wide(Tr("Proxy do płynnego podglądu"), all, 760);
        (dialog.PrimaryButtonText, dialog.CloseButtonText, dialog.DefaultButton) = (Tr("Rozpocznij"), Tr("Zamknij"), ContentDialogButton.Primary);
        dialog.PrimaryButtonClick += (_, a) =>
        {
            a.Cancel = true;
            copying.RemoveAll(j => !j.Waiting && !j.Working);
            copying.AddRange(films.Where(m => chosen.Contains(m.Path) && copying.All(j => j.Need.Media.Path != m.Path)).Select(m => new Copying(new(m, high))));
            NextCopy();
            Draw();
        };
        Draw();
        var clock = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(200) };
        clock.Tick += (_, _) => { if (busy != Copies || idle != (making == null)) Draw(); else Tell(); };
        clock.Start();
        await Ask(dialog);
        clock.Stop();
    }

    // MARK: packing

    bool packing;

    async void PackProject(object sender, RoutedEventArgs e)
    {
        if (player == null || packing || montage.Library.Count + montage.Music.Count + montage.Clips.Count == 0) return;
        CloseSource();
        var m = montage;
        var home = file;
        string target;
        try
        {
            var name = new TextBox { Header = Tr("Nazwa folderu"), Text = FileName, MaxLength = 100 };
            var bytes = await Task.Run(() => Projekt.PackSize(m, home));
            var about = Look.Small(Tr($"Powstanie folder z projektem i kopiami wszystkich filmów, muzyki i LUT, razem około {Size(bytes)}. Cały folder przenieś na drugi komputer, z Windows albo z macOS."));
            var dialog = new ContentDialog { Title = Tr("Spakuj z filmami"), PrimaryButtonText = Tr("Wybierz miejsce…"), CloseButtonText = Tr("Anuluj"), DefaultButton = ContentDialogButton.Primary, Content = new StackPanel { Spacing = 12, Children = { about, name } } };
            bool Good() => name.Text.Trim() is { Length: > 0 } t && !t.EndsWith('.') && t.IndexOfAny(System.IO.Path.GetInvalidFileNameChars()) < 0;
            name.TextChanged += (_, _) => dialog.IsPrimaryButtonEnabled = Good();
            if (await Ask(dialog) != ContentDialogResult.Primary || !Good()) return;
            if (await new FolderPicker(AppWindow.Id) { CommitButtonText = Tr("Spakuj tutaj") }.PickSingleFolderAsync() is not { } picked || packing) return;
            target = System.IO.Path.Combine(picked.Path, name.Text.Trim());
            packing = true;
            await Task.Run(() => Projekt.Pack(m, home, target, (n, all) => DispatcherQueue.TryEnqueue(() => { if (packing) Note(Tr($"Kopiuję plik {n} z {all}")); })));
            packing = false;
            if (gone) return;
            var there = System.IO.Path.Combine(target, System.IO.Path.GetFileName(target) + ".lumora");
            Remember(there, await Task.Run(() => Projekt.Build(Projekt.Read(there), there).Montage));
            Note(Tr($"Spakowano projekt do folderu {System.IO.Path.GetFileName(target)}"));
        }
        catch (Exception x) when (x is Failure or IOException or UnauthorizedAccessException)
        {
            packing = false;
            if (gone) return;
            Tell(x.Message, InfoBarSeverity.Error);
            Note(Tr("Nie spakowano projektu."));
        }
    }

    /// Without this list only tidying knows less.
    void Remember(string path, Montage m)
    {
        try { storage.Remember(path, m); }
        catch (Exception x) when (x is IOException or UnauthorizedAccessException) { }
    }

    // MARK: room on the disk

    async void OpenStorage(object sender, RoutedEventArgs e)
    {
        if (player == null) return;
        CloseSource();
        player.Pause();
        using var closed = new CancellationTokenSource();
        Storage.State? state = null;
        List<string> found = [];
        HashSet<string> marked = [];
        bool media = true, loose = false, asking = false, working = false;
        string? result = null;
        var all = new StackPanel { Spacing = 12 };
        var dialog = Wide(Tr("Projekty i miejsce na dysku"), all, 680);
        (dialog.PrimaryButtonText, dialog.CloseButtonText, dialog.DefaultButton) = (Tr("Przenieś do Kosza…"), Tr("Zamknij"), ContentDialogButton.Close);

        List<Storage.Piece> Pieces() => state?.Pieces(marked, media, loose) ?? [];
        static string Sum(IEnumerable<Storage.Piece> p) => Size(p.Sum(x => x.Bytes));

        UIElement Line(Storage.Item i)
        {
            var own = i.Own.Sum(Storage.Size);
            var made = state!.Media.Where(p => state.Users.TryGetValue(p.Path, out var u) && u.Contains(i.Id)).Sum(p => p.Bytes);
            var number = i.Copies.Count == 0 ? "" : Tr($"kopie robocze: {i.Copies.Count}");
            var about = i.Kind switch
            {
                Storage.Kind.Open => Tr("otwarty teraz"),
                Storage.Kind.Away => Tr("na odłączonym dysku"),
                Storage.Kind.Copies => number,
                _ => string.Join("  •  ", new[] { System.IO.Path.GetFileName(System.IO.Path.GetDirectoryName(i.File)), number }.Where(t => !string.IsNullOrEmpty(t)))
            } + (i.Date is { } d ? $"  •  {d:d MMM yyyy, HH:mm}" : "");
            var name = i.Name == "" ? Tr("Nowy montaż") : i.Name;
            var text = new StackPanel { Children = { new TextBlock { Text = name, TextTrimming = TextTrimming.CharacterEllipsis }, Look.Small(about) } };
            var box = new CheckBox { Content = text, IsChecked = marked.Contains(i.Id), IsEnabled = !i.Fixed && !working };
            AutomationProperties.SetName(box, name + ", " + about);
            if (i.File != null) ToolTipService.SetToolTip(box, i.File);
            box.Click += (_, _) => { if (box.IsChecked == true) marked.Add(i.Id); else marked.Remove(i.Id); asking = false; Draw(); };
            var right = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Children = { new TextBlock { Text = Size(own + made), HorizontalAlignment = HorizontalAlignment.Right } } };
            if (made > 0) right.Children.Add(Look.Small(Tr("w tym pliki pomocnicze")));
            return AiPanel.Ends(box, right);
        }
        void Draw()
        {
            all.Children.Clear();
            void Put(params UIElement[] x) { foreach (var i in x) all.Children.Add(i); }
            Put(Look.Small(Tr("Zaznacz projekty do usunięcia. Twoich filmów, zdjęć i muzyki Zmora nie rusza. Wszystko trafia do Kosza.")));
            if (state == null)
            {
                dialog.IsPrimaryButtonEnabled = false;
                Put(Look.Row(new ProgressRing { IsActive = true, Width = 18, Height = 18 }, new TextBlock { Text = Tr("Szukam projektów na dyskach…"), VerticalAlignment = VerticalAlignment.Center }));
                return;
            }
            var list = new StackPanel { Spacing = 4 };
            foreach (var i in state.Items) list.Children.Add(Line(i));
            Put(Tray(new ScrollViewer { Content = list, MaxHeight = 230 }));
            if (state.Unreadable.Count > 0) Put(Warned(Tr($"Nie da się odczytać: {string.Join(", ", state.Unreadable.Take(3))}. Dopóki te pliki są na dysku, Zmora usuwa tylko projekty.")));
            else
            {
                var spare = state.Pieces([], false, true);
                Put(new StackPanel { Children =
                {
                    Tick(Tr("Usuń też pliki pomocnicze, których nie używa inny projekt"), media, on => { (media, asking) = (on, false); Draw(); }, !working),
                    Tick(Tr($"Usuń pliki, których nie używa żaden projekt  •  {Sum(spare)}"), loose, on => { (loose, asking) = (on, false); Draw(); }, spare.Count > 0 && !working)
                } });
            }
            var going = Pieces();
            var sums = new StackPanel { Spacing = 4 };
            if (going.Count == 0) sums.Children.Add(Look.Small(Tr("Nic nie jest wybrane.")));
            foreach (var g in going.GroupBy(p => p.What).OrderBy(g => g.Key))
            {
                var row = AiPanel.Ends(new TextBlock { Text = $"{Tr(Storage.Names[(int)g.Key])}: {g.Count()}" }, new TextBlock { Text = Sum(g) });
                ToolTipService.SetToolTip(row, string.Join("\n", g.Take(25).Select(p => System.IO.Path.GetFileName(p.Path))) + (g.Count() > 25 ? "\n…" : ""));
                sums.Children.Add(row);
            }
            Put(Tray(sums));
            foreach (var (model, words) in new (AiModel, string)[] { (paintModel, Tr($"Model AI do dorysowania: {Size(paintModel.Bytes)}")), (peopleModel, Tr($"Model AI do znajdowania osób: {Size(peopleModel.Bytes)}")) })
                if (model.Ready) Put(Tray(AiPanel.Ends(new TextBlock { Text = words, VerticalAlignment = VerticalAlignment.Center }, Look.Key(Tr("Przenieś model do Kosza"), () =>
                {
                    try { model.Remove(f => Storage.Bin(f, WinRT.Interop.WindowNative.GetWindowHandle(this))); }
                    catch (Failure x) { result = x.Message; }
                    Draw();
                    ShowInspector();
                }, enabled: !working))));
            if (asking && going.Count > 0) Put(Warned(Tr($"Przenieść do Kosza? Plików: {going.Count}, razem {Sum(going)}. Odzyskasz je, dopóki nie opróżnisz Kosza.")));
            if (result != null) { var t = Look.Small(result); t.Foreground = Look.Brush("Copper"); Put(t); }
            dialog.IsPrimaryButtonEnabled = going.Count > 0 && !working;
            dialog.PrimaryButtonText = asking && going.Count > 0 ? Tr("Tak, przenieś") : Tr("Przenieś do Kosza…");
        }
        async Task Load(bool search)
        {
            var (now, home) = (montage, file);
            if (search) found = await Task.Run(() => { try { return Storage.Search(closed.Token); } catch (OperationCanceledException) { return []; } });
            if (closed.IsCancellationRequested) return;
            var s = await Task.Run(() => storage.Look(now, home, found));
            state = s;
            marked.IntersectWith(s.Items.Select(i => i.Id));
            Draw();
        }
        async void Remove()
        {
            var going = Pieces();
            var (now, home, window) = (montage, file, WinRT.Interop.WindowNative.GetWindowHandle(this));
            working = true;
            Draw();
            var r = await Task.Run(() => storage.Remove(going, marked, media, loose, now, home, found, f => Storage.Bin(f, window)));
            result = Tr($"Przeniesiono do Kosza: {r.Done}, {Size(r.Bytes)}. Miejsce wróci po opróżnieniu Kosza.") + (r.Failed.Count == 0 ? "" : Tr("\nPominięto: ") + string.Join("; ", r.Failed.Take(3)));
            (marked, loose, asking, working) = ([], false, false, false);
            await Load(false);
        }
        dialog.PrimaryButtonClick += (_, a) =>
        {
            a.Cancel = true;
            if (asking) Remove(); else { asking = true; result = null; Draw(); }
        };
        dialog.Closing += (_, a) => a.Cancel = working;
        Draw();
        _ = Load(true);
        await Ask(dialog);
        closed.Cancel();
    }
}
