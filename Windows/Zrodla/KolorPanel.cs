using System.Runtime.InteropServices.WindowsRuntime;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Microsoft.UI.Xaml.Shapes;
using Microsoft.Windows.Storage.Pickers;
using Windows.UI;
using Zmora.Rdzen;
using Style = Zmora.Rdzen.Style;

namespace Zmora;

/// The colour tab, in the order of KolorOkno.swift.
public sealed partial class Okno
{
    static readonly string Store = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Zmora");
    readonly StyleShelf styles = new(System.IO.Path.Combine(Store, Tr("Style")));
    readonly List<Lut> luts = [];
    readonly List<string> lutOrder = [];
    bool lutsRead;
    List<LutShelf.Item> Luts => LutShelf.Of(montage, luts, lutOrder);

    Guid? colourEnd;                    // the clip whose colour at its end is being set
    (Guid Clip, int Index)? maskOn;     // the tools below change this place only
    (Grade From, Grade? To)? copied;
    int family = 5, channel;
    bool waveform, openProfile, openEffects;
    const int ScopeWide = 480, ScopeHigh = 160;
    WriteableBitmap? scope;
    readonly Dictionary<string, bool?> grey = [];      // films that look like log recordings, or nothing yet

    Grade Shade(Clip c) => (colourEnd == c.Id ? c.GradeEnd : null) ?? c.Grade;
    int? MaskOf(Clip c) => maskOn is { } m && m.Clip == c.Id && m.Index < Shade(c).Masks.Count ? m.Index : null;
    /// Changes the present end of the colour: of the whole picture or of the chosen place.
    Clip Tinted(Clip c, Func<Grade, Grade> f, bool whole)
    {
        var g = Shade(c);
        return c.Graded(!whole && MaskOf(c) is { } i ? g with { Masks = g.Masks.With(i, g.Masks[i] with { Grade = f(g.Masks[i].Grade) }) } : f(g), colourEnd == c.Id);
    }
    void Recolour(Guid id, Func<Grade, Grade> f, bool whole = false) => Paint(m => m.Change(id, c => Tinted(c, f, whole)));
    void Colouring(Guid id, Func<Grade, Grade> f, bool whole = false) => Live(id, c => Tinted(c, f, whole));

    void Measured(Zakres z)
    {
        var p = z.Draw(waveform, ScopeWide, ScopeHigh);
        DispatcherQueue.TryEnqueue(() =>
        {
            scope ??= new(ScopeWide, ScopeHigh);
            using (var s = scope.PixelBuffer.AsStream()) s.Write(p);
            scope.Invalidate();
        });
    }

    void ShowColour()
    {
        sampled.Clear();
        if (Painted is not { } clip) { Add(Look.Small(Tr("Wybierz ujęcie na osi."))); return; }
        ReadLuts();
        var id = clip.Id;
        var mask = MaskOf(clip);
        var side = Shade(clip);
        var g = mask is { } i ? side.Masks[i].Grade : side;
        Dial Knob(string name, Func<Grade, double> get, Func<Grade, double, Grade> set, double low = -1, double high = 1, double standard = 0, bool percent = false) => new()
        {
            Title = name, Value = get(g), Low = low, High = high, Standard = standard, Times = percent ? 100 : 1, Format = percent ? Percent : v => v.ToString("+0.00;-0.00;0.00"),
            Live = v => Colouring(id, x => set(x, v)), Commit = v => Recolour(id, x => set(x, v))
        };

        Add(Called(clip.Media.Name));
        Add(new Segments(["Histogram", Tr("Przebieg")], waveform ? 1 : 0, k => { waveform = k == 1; if (player != null) player.Scopes = Measured; }));
        Add(new Border { Height = 96, Background = new SolidColorBrush(Microsoft.UI.Colors.Black), BorderBrush = Look.Brush("Line"), BorderThickness = new(1), CornerRadius = new(4), Child = new Image { Source = scope ??= new(ScopeWide, ScopeHigh), Stretch = Stretch.Fill } });
        var compare = new Segments([Tr("Po"), Tr("Przed"), Tr("Pół na pół")], (int)(player?.Compare ?? 0), k => { if (player != null) player.Compare = (Compare)k; });
        ToolTipService.SetToolTip(compare, Tr("Porównanie działa tylko w podglądzie. Eksport zawsze zawiera korekcję."));
        Add(compare);
        // The corrections of places stay.
        Grade Blank(Grade x) => mask == null ? new() { Masks = x.Masks } : new();
        Add(Look.Row(Look.Key(Tr("Kopiuj"), () => { copied = (clip.Grade, clip.GradeEnd); ShowInspector(); }, Tr("Kopiuje całą korekcję ujęcia razem z maskami i zmianą w czasie")),
            Look.Key(Tr("Wklej"), () => { if (copied is { } t) { maskOn = null; Paint(m => m.Change(id, c => c with { Grade = t.From, GradeEnd = t.To })); } }, enabled: copied != null),
            Look.Key(Tr("Wszędzie"), () => Paint(m => Everywhere(m, c => c with { Grade = clip.Grade, GradeEnd = clip.GradeEnd })), Tr("Ustaw tę korekcję razem z maskami we wszystkich ujęciach i przebitkach")),
            Look.Key(Tr("Zeruj"), () => Recolour(id, Blank), Tr("Zeruje cały kadr albo wybraną maskę. Maski zostają."), g != Blank(g))));

        if (mask == null) ShowProfile(clip, side);

        Add(Look.Rule(), Look.Switch(Tr("Zmiana koloru w ujęciu"), clip.GradeEnd != null, on =>
        {
            colourEnd = null;
            Paint(m => m.Change(id, c => c with { GradeEnd = on ? c.Grade : null }));
            if (on) ColourEnd(id, true);
        }, Tr("Kolor przechodzi równo od ustawień z początku do ustawień z końca ujęcia")));
        if (clip.GradeEnd != null)
        {
            Add(new Segments([Tr("Początek"), Tr("Koniec")], colourEnd == id ? 1 : 0, k => ColourEnd(id, k == 1)));
            Add(Look.Small(colourEnd == id ? Tr("Narzędzia ustawiają koniec ujęcia.") : Tr("Narzędzia ustawiają początek ujęcia.")));
        }

        if (mask == null) ShowStyles(clip);
        ShowVersions(clip);
        ShowMasks(clip, side);

        Add(Look.Rule(), Look.Knobs(3,
            Knob(Tr("Ekspozycja"), x => x.Exposure, (x, v) => x with { Exposure = v }, -4, 4), Knob(Tr("Kontrast"), x => x.Contrast, (x, v) => x with { Contrast = v }),
            Knob(Tr("Światła"), x => x.Highlights, (x, v) => x with { Highlights = v }), Knob(Tr("Cienie"), x => x.Shadows, (x, v) => x with { Shadows = v }),
            Knob(Tr("Temperatura"), x => x.Temperature, (x, v) => x with { Temperature = v }), Knob(Tr("Odcień"), x => x.Tint, (x, v) => x with { Tint = v }),
            Knob(Tr("Nasycenie"), x => x.Saturation, (x, v) => x with { Saturation = v })));

        Kolo Wheel(string name, Func<Grade, Wheel> get, Func<Grade, Wheel, Grade> set) => new(name, get(g), w => Colouring(id, x => set(x, w)), w => Recolour(id, x => set(x, w)));
        var wheels = new Grid { ColumnDefinitions = { new() { Width = new(1, GridUnitType.Star) }, new() { Width = new(1, GridUnitType.Star) }, new() { Width = new(1, GridUnitType.Star) } }, MaxWidth = 312, HorizontalAlignment = HorizontalAlignment.Stretch };
        foreach (var w in new[] { Wheel(Tr("Cienie"), x => x.Lift, (x, v) => x with { Lift = v }), Wheel(Tr("Średnie"), x => x.Gamma, (x, v) => x with { Gamma = v }), Wheel(Tr("Światła"), x => x.Gain, (x, v) => x with { Gain = v }) })
        {
            Grid.SetColumn(w, wheels.Children.Count);
            wheels.Children.Add(w);
        }
        Add(Look.Rule(), Look.Heading(Tr("Koła barw")), wheels);

        ShowFamilies(id, g);

        var line = (Func<Grade, Many<Dot>>[])[x => x.Master, x => x.Red, x => x.Green, x => x.Blue];
        Grade Curved(Grade x, Many<Dot> p) => channel switch { 0 => x with { Master = p }, 1 => x with { Red = p }, 2 => x with { Green = p }, _ => x with { Blue = p } };
        var names = new Segments(["RGB", "R", "G", "B"], channel, k => { channel = k; ShowInspector(); }) { Width = 190 };
        Add(Look.Rule(), Look.Heading(Tr("Krzywe")), Look.Row(names, Look.Key(Tr("Zeruj"), () => Recolour(id, x => Curved(x, [])), enabled: line[channel](g).Count > 0)));
        Color[] tones = [Microsoft.UI.Colors.White, Color.FromArgb(255, 255, 84, 74), Color.FromArgb(255, 70, 210, 90), Color.FromArgb(255, 90, 150, 255)];
        Add(new KrzywaBarw(line[channel](g), tones[channel], p => Colouring(id, x => Curved(x, p)), p => Recolour(id, x => Curved(x, p))));
        Add(Look.Small(Tr("Kliknij, aby dodać punkt. Wyciągnij go poza ramkę, aby usunąć.")));

        if (mask == null)
        {
            ShowLut(id, side);
            var light = Knob(Tr("Jasny środek"), x => x.VignetteSize, (x, v) => x with { VignetteSize = v }, 0, 1, 0.5, true);
            var coarse = Knob(Tr("Wielk. ziarna"), x => x.GrainSize, (x, v) => x with { GrainSize = v }, 0, 1, 0.3, true);
            (light.IsEnabled, coarse.IsEnabled) = (g.Vignette != 0, g.Grain != 0);
            Add(Look.Rule(), Look.Heading(Tr("Ostrość, winieta i ziarno")));
            Add(Look.Knobs(3, Knob(Tr("Wyostrzenie"), x => x.Sharp, (x, v) => x with { Sharp = v }, 0, 1, 0, true), Knob(Tr("Winieta"), x => x.Vignette, (x, v) => x with { Vignette = v }, percent: true), light,
                Knob(Tr("Ziarno"), x => x.Grain, (x, v) => x with { Grain = v }, 0, 1, 0, true), coarse));
        }
        Add(Look.Rule(), Look.Heading(Tr("Filtry")), Look.Small(Tr($"Filtry liczy {player?.Karta.Name}.")));
    }

    static Montage Everywhere(Montage m, Func<Clip, Clip> f) => m with { Clips = [.. m.Clips.Select(f)], Layers = [.. m.Layers.Select(l => l.Sound ? l : l with { Clip = f(l.Clip) })] };

    /// Goes to the moment where the chosen look is the only one in the picture.
    void ColourEnd(Guid id, bool end)
    {
        colourEnd = end ? id : null;
        if (Reach(id) is { } r) Go(end ? r.From + Math.Max(0, r.To - r.From - 1.0 / montage.Fps) : r.From);
        ShowInspector();
    }

    // MARK: families of colours

    void ShowFamilies(Guid id, Grade g)
    {
        var i = family;
        var one = g.Bands.Count == 0 ? default : g.Bands[i];
        Add(Look.Rule(), Sides(Look.Heading(Tr("Wybrane barwy")), Look.Key(Tr("Zeruj"), () => Recolour(id, x => x with { Bands = Bands.Set(x.Bands, i, _ => default) }), enabled: one != default)));
        var row = new Grid { MaxWidth = 288 };
        for (var k = 0; k < 8; k++)
        {
            var n = k;
            var changed = g.Bands.Count > 0 && g.Bands[k] != default;
            var h = Bands.Centres[k] / 60;
            byte Part(double shift) => (byte)(0.85 * (1 - 0.72 * (1 - Math.Clamp(Math.Abs((h + shift) % 6 - 3) - 1, 0, 1))) * 255);
            var b = new Button
            {
                Style = Look.Style("Lamp"), Padding = new(4, 2, 4, 2),
                Content = new StackPanel
                {
                    Spacing = 4, Children =
                    {
                        new Ellipse { Width = 20, Height = 20, Fill = new SolidColorBrush(Color.FromArgb(255, Part(0), Part(4), Part(2))), Stroke = k == i ? Look.Brush("Ink") : new SolidColorBrush(Microsoft.UI.Colors.Black), StrokeThickness = k == i ? 2 : 1 },
                        new Ellipse { Width = 4, Height = 4, Fill = changed ? Look.Brush("Copper") : null }
                    }
                }
            };
            AutomationProperties.SetName(b, Tr(Bands.Names[k]) + (changed ? Tr(", zmieniony") : ""));
            if (k == i) AutomationProperties.SetItemStatus(b, Tr("wybrane"));
            ToolTipService.SetToolTip(b, Tr(Bands.Names[k]));
            b.Click += (_, _) => { family = n; ShowInspector(); };
            row.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) });
            Grid.SetColumn(b, k);
            row.Children.Add(b);
        }
        Dial Knob(string name, double value, Func<Band, double, Band> set) => new()
        {
            Title = name, Value = value, Low = -1, High = 1,
            Live = v => Colouring(id, x => x with { Bands = Bands.Set(x.Bands, i, b => set(b, v)) }), Commit = v => Recolour(id, x => x with { Bands = Bands.Set(x.Bands, i, b => set(b, v)) })
        };
        Add(row, Look.Small(Tr(Bands.Names[i])), Look.Knobs(3, Knob(Tr("Odcień"), one.Hue, (b, v) => b with { Hue = v }), Knob(Tr("Nasycenie"), one.Saturation, (b, v) => b with { Saturation = v }), Knob(Tr("Jasność"), one.Light, (b, v) => b with { Light = v })));
    }

    // MARK: what the numbers of the recording mean

    /// Nothing while it is still being measured.
    bool? LooksGrey(Media m)
    {
        if (!m.Ten || m.Transfer != Transfer.Sdr || m.Missing) return false;
        if (m.Log) return true;
        if (grey.TryGetValue(m.Path, out var known)) return known;
        grey[m.Path] = null;
        List<byte[]> all = [];
        var left = 3;
        foreach (var part in new[] { 0.15, 0.5, 0.85 })
            shrinker.Ask(m, m.Duration * part, 90, p => DispatcherQueue.TryEnqueue(() =>
            {
                if (p != null) all.Add(p.Bgra);
                if (--left > 0) return;
                grey[m.Path] = all.Count > 0 && Flat.Log(all);
                if (grey[m.Path] == true && tab == Tab.Colour) ShowInspector();
            }));
        return null;
    }

    static readonly string[] ProfileNames = ["", "Apple Log", "Apple Log 2", "D-Log (DJI)"];

    void ShowProfile(Clip clip, Grade side)
    {
        var id = clip.Id;
        bool log = LooksGrey(clip.Media) == true, on = side.Log, open = log || on || openProfile;
        var title = new Button { Style = Look.Style("Lamp"), IsEnabled = !(log || on), Content = Look.Row([.. log || on ? new UIElement[0] : [new FontIcon { Glyph = open ? "\uE70D" : "\uE76C", FontSize = 9, Foreground = Look.Brush("Faint") }], Look.Heading(Tr("Profil nagrania"))]) };
        AutomationProperties.SetName(title, Tr("Profil nagrania"));
        title.Click += (_, _) => { openProfile = !openProfile; ShowInspector(); };
        title.HorizontalAlignment = HorizontalAlignment.Left;
        if (!open) { Add(Look.Rule(), title); return; }
        void Set(Profile p, LutShelf.Item? table = null)
        {
            if (table is { Lut: null }) { Tell(Tr($"Brakuje pliku LUT {table.Name}."), InfoBarSeverity.Error); return; }
            Recolour(id, x => x with { Profile = p, InputLut = table?.Lut, InputLutPath = table?.Path }, true);
        }
        var now = side.Profile != Profile.None ? ProfileNames[(int)side.Profile] : side.InputLutPath is { } path ? Tr("Tabela ") + LutShelf.Title(path) : Tr("brak");
        List<(string, Action)> all = [(Tr("Brak"), () => Set(Profile.None))];
        for (var k = 1; k < ProfileNames.Length; k++) { var p = (Profile)k; all.Add((ProfileNames[k] + (p == side.Profile ? "  ✓" : ""), () => Set(p))); }
        all.Add(("", () => { }));
        foreach (var i in Luts) all.Add((Tr($"Tabela {i.Label}  {i.Name}{(i.Path == side.InputLutPath ? "  ✓" : "")}"), () => Set(Profile.None, i)));
        all.Add((Tr("Tabela od producenta…"), () => OpenLut(id, true)));
        Add(Look.Rule(), Sides(title, Menu(now, [.. all])));
        var how = Tr("iPhone: sprawdź w aplikacji, którą nagrywasz, czy był Apple Log czy Apple Log 2. Dron z D-Log M: tabela od DJI dla tego modelu. D-Log bez M ma własny profil.");
        Add(side.InputLutPath != null ? Look.Small(Tr("Tabela daje zwykły obraz. Ekspozycja nie odzyska świateł, które tabela obcięła.")) : side.Profile != Profile.None ? Look.Small(Tr("Ekspozycja i temperatura działają teraz na świetle, jak w aparacie."))
            : log ? Warned(Tr("Wygląda na LOG, czyli szare nagranie do obróbki. ") + how) : Look.Small((clip.Media.Ten ? "" : Tr("To film 8-bitowy, więc raczej nie LOG. ")) + how));
        void Alike(Func<Clip, bool> which)
        {
            var n = 0;
            Clip Same(Clip c)
            {
                if (!which(c) || c.Grade.Profile == side.Profile && c.Grade.InputLutPath == side.InputLutPath) return c;
                n++;
                Grade Read(Grade g) => g with { Profile = side.Profile, InputLut = side.InputLut, InputLutPath = side.InputLutPath };
                return c with { Grade = Read(c.Grade), GradeEnd = c.GradeEnd is { } e ? Read(e) : null };
            }
            Paint(m => Everywhere(m, Same));
            Note(n == 0 ? Tr("Te ujęcia mają już ten profil.") : Tr($"Profil ustawiony, ujęć: {n}"));
        }
        if (!on) return;
        var ids = ChosenIds;
        var alike = Look.Row(Look.Key(Tr("Cały ten film"), () => Alike(c => c.Media.Path == clip.Media.Path), Tr("Ten sam profil we wszystkich ujęciach z tego filmu. Korekcja zostaje.")));
        if (ids.Count > 1) alike.Children.Add(Look.Key(Tr("Zaznaczone"), () => Alike(c => ids.Contains(c.Id) || montage.Layers.Any(l => l.Clip.Id == c.Id && ids.Contains(l.Id))), Tr("Ten sam profil w zaznaczonych ujęciach. Korekcja zostaje.")));
        Add(alike);
    }

    // MARK: tables

    /// Tables kept from earlier, read once.
    async void ReadLuts()
    {
        if (lutsRead) return;
        lutsRead = true;
        var folder = System.IO.Path.Combine(Store, "LUT");
        var all = await Task.Run(() =>
        {
            List<Lut> found = [];
            if (Directory.Exists(folder))
                foreach (var f in Directory.GetFiles(folder, "*.cube").Order())
                    try { found.Add(Lut.Load(f)); } catch (Exception e) when (e is Failure or IOException or UnauthorizedAccessException) { }
            return found;
        });
        if (all.Count == 0) return;
        luts.AddRange(all.Where(l => luts.All(x => x.Path != l.Path)));
        if (tab == Tab.Colour) ShowInspector();
    }

    async void OpenLut(Guid id, bool maker = false)
    {
        var picker = new FileOpenPicker(AppWindow.Id) { FileTypeFilter = { ".cube" }, CommitButtonText = Tr("Wczytaj") };
        if (await picker.PickSingleFileAsync() is not { } picked) return;
        try
        {
            var lut = await Task.Run(() => LutShelf.Keep(picked.Path, System.IO.Path.Combine(Store, "LUT")));
            if (luts.All(l => l.Path != lut.Path)) luts.Add(lut);
            var path = Projekt.Stored(lut.Path);
            Recolour(id, g => maker ? g with { Profile = Profile.None, InputLut = lut, InputLutPath = path } : g with { Lut = lut, LutPath = path, LutAmount = 1 }, true);
        }
        catch (Exception x) when (x is Failure or IOException or UnauthorizedAccessException) { Tell(x.Message, InfoBarSeverity.Error); }
    }

    void ShowLut(Guid id, Grade g)
    {
        var known = Luts;
        var now = known.FirstOrDefault(i => i.Path == g.LutPath);
        List<(string, Action)> all = [(Tr("Brak"), () => Recolour(id, x => x with { Lut = null, LutPath = null, LutAmount = 1 }))];
        foreach (var i in known) all.Add(($"{i.Label}  {i.Name}{(i == now ? "  ✓" : "")}", () =>
        {
            if (i.Lut == null) Tell(Tr($"Brakuje pliku LUT {i.Name}."), InfoBarSeverity.Error);
            else Recolour(id, x => x with { Lut = i.Lut, LutPath = i.Path, LutAmount = x.LutPath == null ? 1 : x.LutAmount });
        }));
        var menu = Menu(now == null ? Tr("brak") : $"{now.Label}  {(now.Name.Length > 14 ? now.Name[..13] + "…" : now.Name)}", [.. all]);
        ToolTipService.SetToolTip(menu, Tr("Wczytane tabele kolorów. Asystent zna je po oznaczeniach L1, L2…, bez nazw."));
        Add(Look.Rule(), Look.Row(Look.Heading("LUT"), menu, Look.Key(Tr("Wczytaj .cube…"), () => OpenLut(id))));
        if (now is { Lut: null }) Add(Warned(Tr($"Brakuje pliku LUT {now.Name}, więc nie działa.")));
        if (g.LutPath != null) Add(Look.Knobs(3, new Dial { Title = Tr("Siła LUT"), Value = g.LutAmount, Low = 0, High = 1, Standard = 1, Times = 100, Format = Percent, Live = v => Colouring(id, x => x with { LutAmount = v }), Commit = v => Recolour(id, x => x with { LutAmount = v }) }));
    }

    // MARK: styles and versions

    /// A name asked from the user, or nothing. second: another way to say yes.
    async Task<(string Name, bool Second)?> AskName(string title, string name, string about, string? second = null)
    {
        var box = new TextBox { Text = name, MaxLength = 60, SelectionStart = 0, SelectionLength = name.Length };
        AutomationProperties.SetName(box, Tr("Nazwa"));
        var d = new ContentDialog { Title = title, PrimaryButtonText = Tr("Zapisz"), CloseButtonText = Tr("Anuluj"), DefaultButton = ContentDialogButton.Primary, Content = new StackPanel { Spacing = 10, Children = { box, Look.Small(about) } } };
        if (second != null) d.SecondaryButtonText = second;
        var answer = await Ask(d);
        return answer == ContentDialogResult.None ? null : (box.Text, answer == ContentDialogResult.Secondary);
    }

    void Shelf(Action act)
    {
        try { act(); }
        catch (Exception x) when (x is Failure or IOException or UnauthorizedAccessException) { Tell(x.Message, InfoBarSeverity.Error); }
        ShowInspector();
    }

    void ShowStyles(Clip clip)
    {
        var id = clip.Id;
        var worn = clip.Worn;
        void Wear(Func<Worn, Worn> f) => Paint(m => m.Change(id, c => c with { Worn = c.Worn is { } w ? f(w) : null }));
        void Trying(Func<Worn, Worn> f) => Live(id, c => c with { Worn = c.Worn is { } w ? f(w) : null });
        Style[] all = [.. Style.Built, .. styles.Own];
        // The style on the clip may have been changed here or deleted from the list.
        var name = worn == null ? Tr("bez stylu") : Tr(worn.Style.Name) + (all.FirstOrDefault(s => s.Id == worn.Style.Id) == worn.Style ? "" : Tr(", zmieniony"));
        Add(Look.Rule(), Sides(Look.Heading(Tr("Style")), Look.Small(name)));
        Button Tile(Style? s)
        {
            var own = s != null && styles.Own.Any(o => o.Id == s.Id);
            var b = Sample(s?.Id ?? "", s == null ? Tr("Bez stylu") : (own ? styles.Label(s) + "  " : "") + Tr(s.Name), worn?.Style.Id == s?.Id, () => Paint(m => m.Change(id, c => c with { Worn = s == null ? null : new(s) { Strength = c.Worn?.Strength ?? 1 } })));
            if (!own) return b;
            var rename = new MenuFlyoutItem { Text = Tr("Zmień nazwę…") };
            rename.Click += async (_, _) => { if (await AskName(Tr("Zmień nazwę stylu"), s!.Name, "") is { } n) Shelf(() => styles.Save(s with { Name = n.Name.Trim() is { Length: > 0 } t ? t : throw new Failure(Tr("Wpisz nazwę stylu.")) })); };
            var delete = new MenuFlyoutItem { Text = Tr("Usuń z listy…") };
            delete.Click += async (_, _) =>
            {
                if (await Ask(new() { Title = Tr("Usunąć styl z listy?"), Content = Tr("Filmy z tym stylem zostaną bez zmian."), PrimaryButtonText = Tr("Usuń"), CloseButtonText = Tr("Anuluj") }) == ContentDialogResult.Primary) Shelf(() => styles.Delete(s!.Id));
            };
            b.ContextFlyout = new MenuFlyout { Items = { rename, delete } };
            return b;
        }
        Add(Samples([Tile(null), .. all.Select(Tile)]));
        if (styles.Broken.Count > 0) Add(Warned(Tr($"Nie udało się wczytać stylów: {styles.Broken.Count}. Pliki zostały na dysku.")));
        if (worn != null)
        {
            Dial Knob(string title, double value, Func<Worn, double, Worn> set, double standard) => new() { Title = title, Value = value, Low = 0, High = 1, Standard = standard, Times = 100, Format = Percent, Live = v => Trying(w => set(w, v)), Commit = v => Wear(w => set(w, v)) };
            Add(Look.Knobs(3, Knob(Tr("Siła"), worn.Strength, (w, v) => w with { Strength = v }, 1)));
            var more = new Button { Style = Look.Style("Lamp"), HorizontalAlignment = HorizontalAlignment.Left, Content = Look.Row(new FontIcon { Glyph = openEffects ? "\uE70D" : "\uE76C", FontSize = 9 }, Look.Small(Tr("Efekty") + (worn.Style.Effects.Empty ? "" : "  •"))) };
            AutomationProperties.SetName(more, Tr("Efekty stylu"));
            more.Click += (_, _) => { openEffects = !openEffects; ShowInspector(); };
            Add(more);
            if (openEffects) Add(Look.Knobs(3, [.. Effects.All.Select(x => Knob(Tr(x.Title), x.Get(worn.Style.Effects), (w, v) => w with { Style = w.Style with { Effects = x.Set(w.Style.Effects, v) } }, 0))]));
        }
        var none = worn == null && clip.Grade.Looking == new Grade();
        Add(Look.Row(Look.Key(Tr("Na cały film"), () => Paint(m => Everywhere(m, c => c with { Worn = worn })), Tr("Ten sam styl i siła we wszystkich ujęciach i przebitkach. Korekcja każdego ujęcia zostaje.")),
            Look.Key(Tr("Zapisz jako styl…"), async () =>
            {
                var free = clip.Unmovable == null;
                if (await AskName(Tr("Nazwa stylu"), Tr($"Mój styl {styles.Own.Count + 1}"), free ? Tr("Przeniesienie zostawia w ujęciu samo wyrównanie, a wygląd daje jako styl. Obraz się nie zmieni.") : Tr("Do stylu nie wchodzą ekspozycja, temperatura, odcień ani maski."), free ? Tr("Zapisz i przenieś wygląd") : null) is not { } n) return;
                Shelf(() =>
                {
                    if (montage.ClipOf(id) is not { } c) return;
                    if (!n.Second) { styles.Save(c.Styled(n.Name)); return; }
                    var moved = c.Moved(n.Name);
                    styles.Save(moved.Worn!.Style);
                    Paint(m => m.Change(id, _ => moved));
                });
            }, Tr("Zapisuje wygląd bez ekspozycji i temperatury, do użycia w innych filmach"), !none)));
        if (none) Add(Look.Small(Tr("Własny styl zapiszesz, gdy ustawisz wygląd, na przykład kontrast albo koła barw.")));
    }

    void ShowVersions(Clip clip)
    {
        var id = clip.Id;
        var fresh = clip.Looks.Count + 1;
        while (clip.Looks.Any(l => l.Name == Tr($"Wersja {fresh}"))) fresh++;
        Add(Look.Rule(), Sides(Look.Heading(Tr("Wersje koloru")), Look.Key(Tr("Zapisz wersję…"), async () =>
        {
            if (await AskName(Tr("Nazwa wersji"), Tr($"Wersja {fresh}"), Tr("Ta sama nazwa zastąpi starą wersję.")) is { } n) Paint(m => m.Change(id, c => c.KeepLook(n.Name)));
        })));
        if (clip.Looks.Count == 0) Add(Look.Small(Tr("Zapisz obecny kolor pod nazwą, a potem przełączaj się między wersjami jednym kliknięciem.")));
        for (var k = 0; k < clip.Looks.Count; k++)
        {
            var i = k;
            var name = clip.Looks[i].Name;
            var on = clip.Version == i;
            var b = Look.Key(name, () => { maskOn = null; Paint(m => m.Change(id, c => c.Wear(i))); });
            (b.HorizontalAlignment, b.HorizontalContentAlignment) = (HorizontalAlignment.Stretch, HorizontalAlignment.Left);
            if (on) { (b.Background, b.Foreground) = (Look.Brush("CopperFace"), Look.Brush("Dark")); AutomationProperties.SetItemStatus(b, Tr("wybrane")); }
            var bin = Named(Look.Key("", () => Paint(m => m.Change(id, c => c with { Looks = c.Looks.Without(i) })), Tr("Usuń tę wersję")), Tr("Usuń wersję ") + name);
            bin.Content = new FontIcon { Glyph = "\uE74D", FontSize = 11 };
            var row = new Grid { ColumnSpacing = 4, ColumnDefinitions = { new() { Width = new(1, GridUnitType.Star) }, new() { Width = GridLength.Auto } }, Children = { b, bin } };
            Grid.SetColumn(bin, 1);
            Add(row);
        }
    }
}
