using System.Text.Json;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.Windows.Storage.Pickers;
using Zmora.Rdzen;

namespace Zmora;

/// The export dialog and the export itself, as EksportOkno.swift.
public sealed partial class Okno
{
    static string[] Presets => [Tr("Film 1080p"), "Instagram", "4K", Tr("Własne")];
    static string[] PresetHints =>
    [
        Tr("Do oglądania na komputerze i telefonie oraz do YouTube w 1080p."), Tr("Rolki i relacje w 9:16, posty w 4:5. Plik MP4 z H.264, który przyjmie każdy telefon."),
        Tr("Do YouTube w 4K i na telewizor."), Tr("Ustaw wielkość, kodek i jakość samodzielnie.")
    ];

    /// The last settings, but the size that the montage was set for.
    Delivery LastDelivery()
    {
        Delivery d;
        try { d = notes["eksport"] is { } kept ? JsonSerializer.Deserialize<Delivery>(kept)! : Delivery.Of(Preset.Film); }
        catch (JsonException) { d = Delivery.Of(Preset.Film); }
        if (!Enum.IsDefined(d.Preset) || !Enum.IsDefined(d.Quality)) d = Delivery.Of(Preset.Film);
        return d.Preset == Preset.Film && montage.Four ? Delivery.Of(Preset.Four, d.Even) : d.Preset == Preset.Four && !montage.Four ? Delivery.Of(Preset.Film, d.Even) : d;
    }

    static string Size(double bytes) => bytes >= 1e9 ? $"{bytes / 1e9:0.0} GB" : bytes >= 1e6 ? $"{bytes / 1e6:0} MB" : $"{Math.Ceiling(bytes / 1e3):0} kB";

    IEnumerable<string> Warnings(Delivery d)
    {
        var films = montage.Clips.Concat(montage.Layers.Where(l => !l.Sound).Select(l => l.Clip)).ToList();
        double widest = films.Select(c => Math.Min(c.Media.Width, c.Media.Height)).DefaultIfEmpty(0).Max(), fastest = films.Select(c => c.Media.Fps).DefaultIfEmpty(0).Max();
        var bright = films.Any(c => c.Media.Transfer != Transfer.Sdr || c.Grade.Profile != Profile.None);
        if (unseen != null) yield return Tr("W pliku nie będzie: ") + unseen;
        if (montage.Layers.Any(l => l.Sound && l.Guide)) yield return Tr("Dźwięk oznaczony „Tylko do montażu” nie trafi do pliku.");
        if (d.Preset == Preset.Instagram && montage.Shape == Shape.Wide) yield return Tr("Projekt jest poziomy. Na rolkę zmień format pod podglądem na 9:16, na post na 4:5.");
        if (d.Large && widest is > 0 and <= 1200) yield return Tr("Użyte filmy mają najwyżej 1080p. 4K nie doda szczegółów, a plik będzie większy.");
        if (montage.Fps == 60 && fastest is > 0 and < 45 && !films.Any(c => c.Smooth)) yield return Tr("Projekt ma 60 kl./s, a użyte filmy około 30. Klatki będą się powtarzać, a plik będzie większy.");
        if (d.Bright) yield return bright ? Tr("Podgląd w Zmorze pokazuje zwykły obraz. Plik HDR obejrzyj na telefonie albo ekranie HDR. Światła będą tam jaśniejsze.") : Tr("Użyte filmy nie są HDR, więc obraz nie będzie jaśniejszy niż zwykle.");
        if (player!.Karta.Vendor is not (0x10DE or 0x1002)) yield return Tr("Na tym komputerze film koduje sam procesor, więc zapis potrwa dłużej.");
    }

    async void Export(object sender, RoutedEventArgs e)
    {
        CloseSource();
        player!.Pause();
        var d = LastDelivery();
        using var closed = new CancellationTokenSource();
        Checkup? found = null;
        string? unchecked_ = null;
        double done = 0;
        double? go = null;
        ContentDialog? dialog = null;
        var all = new StackPanel { Spacing = 14, Margin = new(0, 0, 16, 0) };
        // Only this part changes while the film is being checked.
        var review = new StackPanel { Spacing = 6 };
        var loud = Look.Small("");

        static CheckBox Box(string text, bool on, Action<bool> set, string? hint = null, bool enabled = true)
        {
            var b = new CheckBox { Content = text, IsChecked = on, IsEnabled = enabled };
            if (hint != null) ToolTipService.SetToolTip(b, hint);
            b.Click += (_, _) => set(b.IsChecked == true);
            return b;
        }
        static StackPanel Named(string name, FrameworkElement what)
        {
            what.Width = 360;
            return Look.Row(new TextBlock { Text = name, Width = 80, VerticalAlignment = VerticalAlignment.Center }, what);
        }
        static Border Plate(UIElement inside) => new() { Child = inside, Padding = new(12), CornerRadius = new(6), Background = Look.Brush("Tile") };
        void Set(Delivery next) { d = next; notes["eksport"] = JsonSerializer.Serialize(d); Draw(); }
        void Cut(double from, double to) { if (new Fragment(from, to) is { Valid: true } f) Edit(montage with { Chosen = f }, free: true); Draw(); }

        void Review()
        {
            loud.Text = found?.Sound.Lufs is not { } now ? "" : d.Even ? Tr($"Teraz {Loud.Text(now)}, w pliku około {Loud.Text(found.Sound.After!.Value)}.") : Tr($"Teraz {Loud.Text(now)}. Instagram i YouTube grają około {Loud.Text(Loud.Target)}.");
            loud.Visibility = loud.Text == "" ? Visibility.Collapsed : Visibility.Visible;
            review.Children.Clear();
            List<Flaw> flaws = [.. Checkup.Quick(montage, d.Large && montage.Clips.Max(c => Math.Min(c.Media.Width, c.Media.Height)) > 1200), .. found?.Flaws(montage, d.Even) ?? []];
            var title = new TextBlock { Text = unchecked_ != null ? Tr("Nie udało się sprawdzić filmu") : found == null ? Tr($"Sprawdzam film  {done:P0}") : flaws.Count == 0 ? Tr("Nie widać błędów") : Tr($"Warto sprawdzić: {flaws.Count}"), FontWeight = Microsoft.UI.Text.FontWeights.SemiBold };
            if (found != null || unchecked_ != null) title.Foreground = Look.Brush(flaws.Count == 0 && unchecked_ == null ? "Copper" : "Warn");
            review.Children.Add(title);
            if (unchecked_ != null) review.Children.Add(Warned(unchecked_));
            foreach (var f in flaws)
            {
                var g = new Grid { ColumnSpacing = 8, ColumnDefinitions = { new() { Width = new(1, GridUnitType.Star) }, new() { Width = GridLength.Auto } } };
                g.Children.Add(Look.Small(f.Text));
                if (f.At is { } t)
                {
                    var show = Look.Key(Tr("Pokaż"), () => { go = t; dialog!.Hide(); }, Tr("Zamyka okno i staje w tym miejscu na osi"));
                    Grid.SetColumn(show, 1);
                    g.Children.Add(show);
                }
                review.Children.Add(g);
            }
            review.Children.Add(Look.Small(Tr("Obraz sprawdzam przy cięciach i co chwilę między nimi. Możesz eksportować od razu.")));
        }

        void Draw()
        {
            // An element may lie in one place at a time.
            if (loud.Parent is Panel p) p.Children.Clear();
            if (review.Parent is Border b) b.Child = null;
            all.Children.Clear();
            void Put(params UIElement[] x) { foreach (var i in x) all.Children.Add(i); }
            Put(new Segments(Presets, (int)d.Preset, k => Set((Preset)k == Preset.Own ? d with { Preset = Preset.Own } : Delivery.Of((Preset)k, d.Even)), false), Look.Small(PresetHints[(int)d.Preset]));
            if (d.Preset == Preset.Own)
                Put(Named(Tr("Wielkość"), new Segments(["1080p", "4K"], d.Large ? 1 : 0, k => Set(d with { Large = k == 1 }))), Named(Tr("Kodek"), new Segments(["H.264", "HEVC"], d.Hevc ? 1 : 0, k => Set(d with { Hevc = k == 1 }))),
                    Named(Tr("Jakość"), new Segments([Tr("Zwykła"), Tr("Wysoka"), Tr("Najwyższa")], (int)d.Quality, k => Set(d with { Quality = (Quality)k }))),
                    Named(Tr("Barwy"), Box(Tr("10 bitów, łagodniejsze przejścia na niebie"), d.Ten, v => Set(d with { Deep = v }), null, d.Hevc && !d.Bright)), Named("HDR", Box(Tr("Jasne światła na ekranach HDR (HLG)"), d.Bright, v => Set(d with { Hdr = v }), null, d.Hevc)));
            var part = montage.Part;
            var length = part is { } r ? r.To - r.From : montage.Length;
            Put(Plate(new StackPanel { Spacing = 4, Children = { new TextBlock { Text = d.Text(montage), TextWrapping = TextWrapping.Wrap }, Look.Small(Tr($"Około {Size(d.Bytes(montage.Shape, length, montage.Fps))}  •  dźwięk AAC 48 kHz")) } }));

            // The whole film or only a part of it. The part is kept with the project.
            var piece = new StackPanel { Spacing = 8, Children = { new Segments([Tr("Cały film"), Tr("Tylko fragment")], montage.Chosen == null ? 0 : 1, k =>
            {
                if (k == 1) Cut(Math.Min(Position, Math.Max(0, montage.Length - 0.5)), montage.Length); else { Edit(montage with { Chosen = null }, free: true); Draw(); }
            }) } };
            if (montage.Chosen is { } c)
            {
                double end = montage.Length, high = Math.Max(0.2, end);
                piece.Children.Add(Look.Knobs(3, new Dial { Title = Tr("Od sekundy"), Value = Math.Min(c.From, end), Low = 0, High = high, Format = v => Clock(v)[..^2], Commit = v => Cut(Math.Min(v, c.To - 0.1), c.To) },
                    new Dial { Title = Tr("Do sekundy"), Value = Math.Min(c.To, end), Low = 0, High = high, Standard = end, Format = v => Clock(v)[..^2], Commit = v => Cut(c.From, Math.Max(v, c.From + 0.1)) }));
                piece.Children.Add(Look.Row(Look.Key(Tr("Od głowicy"), () => Cut(Position, Math.Max(c.To, Position + 0.1)), enabled: Position <= end - 0.1), Look.Key(Tr("Do głowicy"), () => Cut(Math.Min(c.From, Position - 0.1), Position), enabled: Position >= 0.1),
                    chosen >= 0 && chosen < montage.Clips.Count ? Look.Key(Tr("Wybrane ujęcie"), () => Cut(montage.Start(chosen), montage.Start(chosen) + montage.Clips[chosen].Length)) : null));
                piece.Children.Add(Look.Small(part == null ? Tr("Fragment obejmuje cały film.") : Tr($"Fragment trwa {Clock(length)[..^2]}.")));
            }
            Put(Plate(piece));
            foreach (var w in Warnings(d)) Put(Warned(w));
            if (Dense.Jerky(montage) is { Count: > 0 } jerky)
                Put(Warned(Tr($"W zwolnieniach ({jerky.Count}) brakuje klatek i ruch będzie skokowy.")), Look.Row(Look.Key(Tr("Dorób klatki"), () =>
                {
                    Edit(jerky.Aggregate(montage, (m, c) => m.Change(c.Id, x => x with { Smooth = true })));
                    Draw();
                }, Tr("Włącza płynne zwolnienie w tych ujęciach. Klatki powstaną przed zapisem."))));
            Put(new StackPanel { Children = { Box(Tr("Równa głośność, jak na Instagramie i YouTube"), d.Even, v => Set(d with { Even = v }), Tr("Ustawia głośność całego filmu na około −14 LUFS. Montaż i oryginały zostają bez zmian.")), loud } }, Plate(review));
            Review();
        }

        Draw();
        dialog = new ContentDialog { Title = Tr("Eksport filmu"), PrimaryButtonText = Tr("Eksportuj…"), CloseButtonText = Tr("Anuluj"), DefaultButton = ContentDialogButton.Primary, Content = new ScrollViewer { Content = all } };

        var film = montage;
        // Writing needs the whole computer, so the check gives way.
        _ = Task.Run(() =>
        {
            void Tell(Action act) => DispatcherQueue.TryEnqueue(() => { if (!closed.IsCancellationRequested) { act(); Review(); } });
            var told = 0.0;
            try
            {
                var stop = closed.Token;
                Zyroskop.Prepare(film, stop);
                var x = Checkup.Run(film, stop, v => { if (v - told > 0.01) { told = v; Tell(() => done = v); } });
                Tell(() => found = x);
            }
            catch (OperationCanceledException) { }
            catch (Exception x) { Tell(() => unchecked_ = x.Message); }
        });
        var answer = await Ask(dialog);
        closed.Cancel();
        if (go is { } at) Go(at);
        if (answer == ContentDialogResult.Primary) await Write(d);
    }

    async Task Write(Delivery delivery)
    {
        var picker = new FileSavePicker(AppWindow.Id) { SuggestedStartLocation = PickerLocationId.VideosLibrary, SuggestedFileName = (montage.Name == null ? FileName + " – Zmora" : FileName) + (montage.Shape == Shape.Wide ? "" : " " + Slot.Shapes[(int)montage.Shape].Replace(':', 'x')) };
        picker.FileTypeChoices.Add(Tr("Film MP4"), [".mp4"]);
        picker.FileTypeChoices.Add(Tr("Film MOV"), [".mov"]);
        if (await picker.PickSaveFileAsync() is not { } target) return;

        var cut = montage;
        using var stop = export = new();
        Info.IsOpen = false;
        Exporting.Visibility = Visibility.Visible;
        ExportButton.IsEnabled = false;
        var whole = DateTime.Now;
        var begun = DateTime.Now;
        var stage = Tr("Eksport");
        try
        {
            var progress = new Progress<double>(v =>
            {
                ExportBar.Value = v;
                var left = v > 0.02 ? (DateTime.Now - begun) * ((1 - v) / v) : TimeSpan.Zero;
                ExportText.Text = $"{stage} {v:P0}" + (left > TimeSpan.Zero ? Tr($", zostało {left:mm\\:ss}") : "");
            });
            var work = Task.Run(() => Eksport.Run(cut, target.Path, delivery, ((IProgress<double>)progress).Report, stop.Token,
                x => DispatcherQueue.TryEnqueue(() => (stage, begun) = (x == "Zapisuję film" ? Tr("Eksport") : Tr(x), DateTime.Now))));
            exportWork = work;
            var encoder = await work;
            Tell(Tr($"Zapisano {Path.GetFileName(target.Path)} w {DateTime.Now - whole:mm\\:ss} (koder: {encoder})."), InfoBarSeverity.Success);
        }
        catch (OperationCanceledException) { Tell(Tr("Eksport przerwany. Nic nie zostało zapisane."), InfoBarSeverity.Informational); }
        catch (Exception x) { Tell(Tr("Eksport się nie udał. ") + x.Message, InfoBarSeverity.Error); }
        export = null;
        Exporting.Visibility = Visibility.Collapsed;
        ExportButton.IsEnabled = montage.Clips.Count > 0;
    }

    void StopExport(object sender, RoutedEventArgs e) => export?.Cancel();
}
