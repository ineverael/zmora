using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.Windows.Storage.Pickers;
using Zmora.Rdzen;

namespace Zmora;

/// The panel on the right: the chosen clip, sound or title, and the colour of the clip under the needle.
public sealed partial class Okno
{
    enum Tab { Clip, Effects, Colour, Assistant }
    Tab tab;
    TextBox? titleBox;
    (Guid?, Guid?) inspected;

    void ShowInspector()
    {
        // A title or a sound that has just been chosen shows its own panel.
        if ((layer, title) is var now && now != inspected) { inspected = now; if ((title != null || montage.LayerOf(layer) is { Sound: true }) && tab is not (Tab.Colour or Tab.Assistant)) tab = Tab.Clip; }
        if (player != null)
        {
            // Other panels always show the finished picture.
            if (tab != Tab.Colour && player.Compare != Compare.After) player.Compare = Compare.After;
            if (tab == Tab.Colour != (player.Scopes != null)) player.Scopes = tab == Tab.Colour ? Measured : null;
        }
        Tabs.Child = new Segments(["Ujęcie", "Efekty", "Kolor", "AI"], (int)tab, k => { tab = (Tab)k; ShowInspector(); }, false);
        if (tab == Tab.Assistant) { ShowAssistantTab(); return; }
        ShowAssistant();
        Inspector.Children.Clear();
        titleBox = null;
        gyroAsked = false;
        if (tab == Tab.Colour) ShowColour();
        else if (tab == Tab.Effects) ShowEffects();
        else if (montage.Titles.FirstOrDefault(t => t.Id == title) is { } t) ShowTitle(t);
        else if (montage.Bars.FirstOrDefault(b => b.Id == title) is { } b) ShowBars(b);
        else if (montage.LayerOf(layer) is { } l) ShowPiece(l.Clip, l);
        else if (chosen >= 0 && chosen < montage.Clips.Count) ShowPiece(montage.Clips[chosen], null);
        else Add(Look.Small("Wybierz ujęcie na osi."));
    }

    void Add(params UIElement[] all) { foreach (var x in all) Inspector.Children.Add(x); }
    static TextBlock Called(string name) => new() { Text = name, FontSize = 13, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, TextTrimming = TextTrimming.CharacterEllipsis };
    static string Percent(double v) => $"{Math.Round(v * 100)}%";
    static string Seconds(double v) => $"{v:0.0} s";

    /// Start, end and length on a dark plate.
    static Border Plate(params (string Name, double Time)[] all)
    {
        var g = new Grid();
        for (var i = 0; i < all.Length; i++)
        {
            g.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) });
            var p = new StackPanel { Children = { new TextBlock { Text = all[i].Name, FontSize = 11, Foreground = Look.Brush("Faint") }, new TextBlock { Text = Clock(all[i].Time), Style = Look.Style("Number"), FontSize = 12 } } };
            Grid.SetColumn(p, i);
            g.Children.Add(p);
        }
        return new() { Background = Look.Brush("Panel"), BorderBrush = Look.Brush("Line"), BorderThickness = new(1), CornerRadius = new(6), Padding = new(10, 7, 10, 7), Child = g };
    }

    // MARK: clip or sound

    void ShowPiece(Clip c, Layer? l)
    {
        var media = c.Media;
        Add(Called(media.Name));
        if (l != null) Add(Look.Small(!l.Sound ? l.Pane is { } pane ? $"Pole {pane.Mark} podziału ekranu" : "Przebitka" : montage.IsMusic(l) ? "Muzyka" : "Dźwięk ujęcia"));
        else Add(Look.Small($"{media.Width} × {media.Height}  •  {media.Fps:0.##} kl./s  •  {media.Codec.ToUpperInvariant()}{(media.Transfer == Transfer.Sdr ? "" : "  •  HDR, pokazany jako SDR")}"));
        Add(Plate(("Od", c.Start), ("Do", c.End), ("Czas", c.Length)));
        var mute = Look.Key(c.Muted ? "Włącz dźwięk" : "Wycisz", () => Sounding(x => x with { Muted = !x.Muted }), enabled: media.HasAudio);
        var remove = Look.Key("Usuń z osi", RemoveChosen, "Delete");
        if (l == null)
        {
            var i = chosen;
            void Step(int by) => Try(m => { var next = m.Swap(i, i + by); return (next, next.Start(i + by)); });
            Add(Look.Row(Named(Look.Key("←", () => Step(-1), "Przesuń ujęcie w lewo", i > 0), "Przesuń ujęcie w lewo"), Named(Look.Key("→", () => Step(1), "Przesuń ujęcie w prawo", i < montage.Clips.Count - 1), "Przesuń ujęcie w prawo"),
                Look.Key("Odłącz dźwięk", () => Try(m => { var next = m.DetachSound(i, out var id); (layer, title) = (id, null); return (next, Position); }), "Dźwięk ujęcia trafia na osobną ścieżkę", media.HasAudio && !c.Muted)));
        }
        Add(Look.Row(mute, remove));
        if (l is { Sound: false, Pane: null }) Add(Look.Row(Look.Key("Pasy na tę przebitkę", () => Try(m => { var next = m.AddBars(m.LayerOf(l.Id)!, out var id); (layer, title) = (null, id); return (next, Position); }), "Czarne pasy zamkną się dokładnie na jej początku i zaczną chować na jej końcu")));
        if (l == null && chosen > 0) ShowJoin(chosen);
        if (l is { Sound: false }) ShowPane(l);
        if (l is not { Sound: true })
        {
            ShowFraming(c);
            ShowPlacing(c, l);
            ShowSlip(c);
            ShowSteady(c);
            ShowTrack(c);
        }
        ShowSound(c, l);
        ShowPace(c, l);
        if (l is not { Sound: true }) ShowBlur(c);
    }

    void ShowSound(Clip c, Layer? l)
    {
        Add(Look.Rule(), Look.Heading("Dźwięk"));
        if (!c.Media.HasAudio) { Add(Look.Small("To ujęcie nie ma dźwięku.")); return; }
        var most = Math.Max(0.1, Math.Min(10, c.Length));
        Add(Look.Knobs(3,
            new Dial { Title = "Głośność", Value = c.Volume, Low = 0, High = 2, Standard = 1, Times = 100, Format = Percent, Commit = v => Sounding(x => x with { Volume = v }) },
            new Dial { Title = "Narastanie", Value = Math.Min(c.FadeIn, most), Low = 0, High = most, Format = Seconds, Commit = v => Sounding(x => x with { FadeIn = v }) },
            new Dial { Title = "Zanikanie", Value = Math.Min(c.FadeOut, most), Low = 0, High = most, Format = Seconds, Commit = v => Sounding(x => x with { FadeOut = v }) }));
        if (l is not { Sound: true }) return;
        var music = montage.IsMusic(l);
        if (music) Add(Look.Row(Look.Key("Dopasuj do długości filmu", () => FitSong(l.Id), "Wycina albo powtarza takty w środku utworu, w miejscach, które do siebie pasują. Początek i koniec zostają.", montage.Clips.Count > 0)));
        Add(Look.Switch("Tylko do montażu", l.Guide, on => Try(m => (m.Change(l.Id, x => x with { Guide = on }), Position)), "Słychać go w podglądzie, ale nie trafi do gotowego filmu"));
        if (music && l.Guide)
        {
            var hint = Look.Small(montage.SongStart is { } s ? $"Tego dźwięku nie będzie w pliku. W Instagramie ustaw początek utworu na {Minutes(s)}." : "Tego dźwięku nie będzie w pliku. Utwór nie zaczyna się razem z filmem, więc przesuń go na początek osi, jeśli chcesz dodać go w Instagramie.");
            hint.Foreground = Look.Brush("Copper");
            Add(hint);
        }
        if (!music || l.Limit < 0.3) return;
        Add(Look.Rule(), Look.Heading("Fragment utworu"));
        Add(Look.Knobs(3, new Dial { Title = "Zacznij od", Value = c.Start, Low = 0, High = l.Limit - 0.1, Format = v => TimeSpan.FromSeconds(v).ToString(@"m\:ss\.f"), Commit = v => Try(m => (m.Slip(l.Id, v), Position)) }));
        Add(Look.Small("Muzyka zostaje w tym samym miejscu na osi, zmienia się tylko odtwarzany fragment."));
    }

    static Button Named(Button b, string name) { AutomationProperties.SetName(b, name); return b; }

    void Sounding(Func<Clip, Clip> change) { if (Target is { } c) Alter(c.Id, change); }

    // MARK: title

    void ShowTitle(Title t)
    {
        var id = t.Id;
        var number = montage.Titles.Select(x => (x.Id, At: montage.Shown(x)?.From)).Where(x => x.At != null).OrderBy(x => x.At).ToList().FindIndex(x => x.Id == id) + 1;
        void Set(Func<Title, Title> change) { if (montage.Titles.FirstOrDefault(x => x.Id == id) is { } now) Edit(montage.Change(change(now))); }
        void Live(Func<Title, Title> change) { if (montage.Titles.FirstOrDefault(x => x.Id == id) is { } now && Source == null) player?.Words(montage.Change(change(now))); }
        titleBox = new TextBox { Text = t.Text.Replace("\n", "\r"), AcceptsReturn = true, TextWrapping = TextWrapping.Wrap, MaxLength = Rdzen.Title.Most, MinHeight = 64, FontSize = 13 };
        AutomationProperties.SetName(titleBox, "Treść napisu");
        titleBox.TextChanged += (s, _) =>
        {
            var text = ((TextBox)s).Text.Replace("\r\n", "\n").Replace('\r', '\n');
            // An empty title cannot be kept in a project, so the last letters stay until something else is written.
            if (montage.Titles.FirstOrDefault(x => x.Id == id) is not { } now || now.Text == text || string.IsNullOrWhiteSpace(text)) return;
            Remember(("text", id));
            montage = montage.Change(now with { Text = text });
            if (Source == null) player?.Words(montage);
            DrawAxis();
        };
        Add(Look.Heading($"Napis N{number}"), titleBox);
        if (montage.Shown(t) is { } s) Add(Look.Small($"Od {Clock(s.From)} do {Clock(s.To)}"));
        Add(Look.Row(Look.Key("Usuń napis", RemoveChosen, "Delete")));
        Add(Look.Rule(), Look.Heading("Wygląd napisu"));
        Add(new Segments(["Góra", "Środek", "Dół"], (int)t.Place, k => Set(x => x with { Place = (TitlePlace)k })));
        Add(new Segments(["Zwykły", "Na tle", "Duży"], (int)t.Look, k => Set(x => x with { Look = (TitleLook)k })));
        Add(Look.Knobs(3,
            new Dial { Title = "Wielkość", Value = t.Size, Low = 0.5, High = 2, Standard = 1, Times = 100, Format = Percent, Live = v => Live(x => x with { Size = v }), Commit = v => Set(x => x with { Size = v }) },
            new Dial { Title = "Czas", Value = Math.Clamp(t.Length, 0.2, 20), Low = 0.2, High = 20, Standard = 3, Log = true, Format = Seconds, Commit = v => Set(x => x with { Length = v }) }));
        Add(Look.Switch("Złoty kolor", t.Gold, on => Set(x => x with { Gold = on })));
        Add(Look.Switch("Łagodne pojawianie i znikanie", t.Soft, on => Set(x => x with { Soft = on })));
        Add(Look.Switch("Za osobą", t.Behind, on => Set(x => x with { Behind = on }), "Człowiek w kadrze zasłania napis. Najlepiej wygląda duży napis na środku."));
        if (montage.Titles.Count > 1) Add(Look.Row(Look.Key("Taki wygląd we wszystkich napisach", () =>
        {
            if (montage.Titles.FirstOrDefault(x => x.Id == id) is { } now) Edit(montage with { Titles = [.. montage.Titles.Select(x => x with { Look = now.Look, Place = now.Place, Size = now.Size, Gold = now.Gold, Soft = now.Soft, Behind = now.Behind })] });
        })));
        Add(Look.Small("Napis idzie razem z obrazem, gdy przycinasz i przesuwasz ujęcia."));
    }
}
