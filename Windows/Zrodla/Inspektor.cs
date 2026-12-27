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
        Tabs.Child = new Segments([Tr("Ujęcie"), Tr("Efekty"), Tr("Kolor"), "AI"], (int)tab, k => { tab = (Tab)k; ShowInspector(); }, false);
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
        else Add(Look.Small(Tr("Wybierz ujęcie na osi.")));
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
        if (l != null) Add(Look.Small(!l.Sound ? l.Pane is { } pane ? Tr($"Pole {pane.Mark} podziału ekranu") : Tr("Przebitka") : montage.IsMusic(l) ? Tr("Muzyka") : Tr("Dźwięk ujęcia")));
        else if (media.Still) Add(Look.Small(Tr($"{media.Width} × {media.Height}  •  zdjęcie")));
        else Add(Look.Small(Tr($"{media.Width} × {media.Height}  •  {media.Fps:0.##} kl./s  •  {media.Codec.ToUpperInvariant()}{(media.Transfer == Transfer.Sdr ? "" : Tr("  •  HDR, pokazany jako SDR"))}")));
        Add(media.Still ? Plate((Tr("Czas"), c.Length)) : Plate((Tr("Od"), c.Start), (Tr("Do"), c.End), (Tr("Czas"), c.Length)));
        var mute = Look.Key(c.Muted ? Tr("Włącz dźwięk") : Tr("Wycisz"), () => Sounding(x => x with { Muted = !x.Muted }), enabled: media.HasAudio);
        var remove = Look.Key(Tr("Usuń z osi"), RemoveChosen, "Delete");
        if (l == null)
        {
            var i = chosen;
            void Step(int by) => Try(m => { var next = m.Swap(i, i + by); return (next, next.Start(i + by)); });
            Add(Look.Row(Named(Look.Key("←", () => Step(-1), Tr("Przesuń ujęcie w lewo"), i > 0), Tr("Przesuń ujęcie w lewo")), Named(Look.Key("→", () => Step(1), Tr("Przesuń ujęcie w prawo"), i < montage.Clips.Count - 1), Tr("Przesuń ujęcie w prawo")),
                media.Still ? null : Look.Key(Tr("Odłącz dźwięk"), () => Try(m => { var next = m.DetachSound(i, out var id); (layer, title) = (id, null); return (next, Position); }), Tr("Dźwięk ujęcia trafia na osobną ścieżkę"), media.HasAudio && !c.Muted)));
        }
        Add(Look.Row(media.Still ? null : mute, remove));
        if (l is { Sound: false, Pane: null }) Add(Look.Row(Look.Key(Tr("Pasy na tę przebitkę"), () => Try(m => { var next = m.AddBars(m.LayerOf(l.Id)!, out var id); (layer, title) = (null, id); return (next, Position); }), Tr("Czarne pasy zamkną się dokładnie na jej początku i zaczną chować na jej końcu"))));
        if (l == null && chosen > 0) ShowJoin(chosen);
        if (l is { Sound: false }) ShowPane(l);
        if (l is not { Sound: true })
        {
            if (media.Still) ShowStill(c);
            ShowFraming(c);
            ShowPlacing(c, l);
            if (media.Still) return;
            ShowSlip(c);
            ShowSteady(c);
            ShowTrack(c);
            ShowErase(c);
        }
        ShowSound(c, l);
        ShowPace(c, l);
        if (l is not { Sound: true }) ShowBlur(c);
    }

    void ShowStill(Clip c)
    {
        void Last(double v) => Try(m => (m.ShowStill(c.Id, v), Position));
        Add(Look.Rule(), Look.Heading(Tr("Zdjęcie na osi")));
        Add(Look.Knobs(3, new Dial { Title = Tr("Czas"), Value = Math.Clamp(c.Length, 0.5, 60), Low = 0.5, High = 60, Standard = Still.Length, Log = true, Format = Seconds, Commit = Last }));
        Add(Look.Row([.. Still.Lengths.Select(k => Look.Key($"{k} s", () => Last(k)))]));
        var s = montage.SlotOf(c.Id);
        var (now, power) = c.Movement(s);
        var fit = c.Frame(s).Fills(s.Rect.Width, s.Rect.Height) ? Rdzen.Fit.Fill : Rdzen.Fit.Whole;
        Clip Go(Clip x, Drift? d, double p) => x.Moved(d, p, MiddleOf(x.Media), s, fit);
        void Set(Drift? d, double p) { frameEnd = null; Alter(c.Id, x => Go(x, d, p)); }
        Segments Moves(params (string Name, Drift? Drift)[] all) => new([.. all.Select(x => x.Name)], Array.FindIndex(all, x => x.Drift == now), k => Set(all[k].Drift, power));
        Add(Look.Heading(Tr("Ruch zdjęcia")), Moves((Tr("Bez ruchu"), null), (Tr("Bliżej"), Drift.Closer), (Tr("Dalej"), Drift.Away)), Moves((Tr("W lewo"), Drift.Left), (Tr("W prawo"), Drift.Right), (Tr("W górę"), Drift.Up), (Tr("W dół"), Drift.Down)));
        if (now != null) Add(Look.Knobs(3, new Dial { Title = Tr("Siła ruchu"), Value = Math.Min(0.6, power), Low = 0.02, High = 0.6, Standard = Drifting.Usual, Times = 100, Format = Percent, Live = v => Live(c.Id, x => Go(x, now, v)), Commit = v => Set(now, v) }));
        if (montage.Clips.Count(x => x.Media.Still) > 1) Add(Look.Row(Look.Key(Tr("Różny ruch na wszystkich zdjęciach"), () => { frameEnd = null; Try(m => (m.DriftAll(MiddleOf), Position)); })));
    }

    void ShowSound(Clip c, Layer? l)
    {
        Add(Look.Rule(), Look.Heading(Tr("Dźwięk")));
        if (!c.Media.HasAudio) { Add(Look.Small(Tr("To ujęcie nie ma dźwięku."))); return; }
        var most = Math.Max(0.1, Math.Min(10, c.Length));
        Add(Look.Knobs(3,
            new Dial { Title = Tr("Głośność"), Value = c.Volume, Low = 0, High = 2, Standard = 1, Times = 100, Format = Percent, Commit = v => Sounding(x => x with { Volume = v }) },
            new Dial { Title = Tr("Narastanie"), Value = Math.Min(c.FadeIn, most), Low = 0, High = most, Format = Seconds, Commit = v => Sounding(x => x with { FadeIn = v }) },
            new Dial { Title = Tr("Zanikanie"), Value = Math.Min(c.FadeOut, most), Low = 0, High = most, Format = Seconds, Commit = v => Sounding(x => x with { FadeOut = v }) },
            Hinted(new Dial { Title = Tr("Usuń wiatr"), Value = c.Wind, Low = 0, High = 1, Times = 100, Format = Percent, Commit = v => Sounding(x => x with { Wind = Math.Round(v, 1) }) }, Tr("Ścisza szum wiatru w mikrofonie. Mowa zostaje."))));
        if (l is not { Sound: true }) return;
        var music = montage.IsMusic(l);
        if (music)
        {
            Add(Look.Knobs(3, Hinted(new Dial { Title = Tr("Ścisz pod mową"), Value = l.Duck, Low = 0, High = 1, Times = 100, Format = Percent, Commit = v => Try(m => (m.Change(l.Id, x => x with { Duck = v }), Position)) }, Tr("Muzyka cichnie, gdy ktoś mówi w ujęciu, i wraca po ostatnim słowie."))));
            if (Task.WhenAll(montage.Speakers.Select(s => Glos.Ask(s.Clip.Media))) is { IsCompleted: false } listening)
            {
                var now = Look.Small(Tr("Szukam mowy…"));
                Add(now);
                listening.ContinueWith(_ => DispatcherQueue.TryEnqueue(() => now.Visibility = Visibility.Collapsed));
            }
        }
        if (music) Add(Look.Row(Look.Key(Tr("Dopasuj do długości filmu"), () => FitSong(l.Id), Tr("Wycina albo powtarza takty w środku utworu, w miejscach, które do siebie pasują. Początek i koniec zostają."), montage.Clips.Count > 0)));
        Add(Look.Switch(Tr("Tylko do montażu"), l.Guide, on => Try(m => (m.Change(l.Id, x => x with { Guide = on }), Position)), Tr("Słychać go w podglądzie, ale nie trafi do gotowego filmu")));
        if (music && l.Guide)
        {
            var hint = Look.Small(montage.SongStart is { } s ? Tr($"Tego dźwięku nie będzie w pliku. W Instagramie ustaw początek utworu na {Minutes(s)}.") : Tr("Tego dźwięku nie będzie w pliku. Utwór nie zaczyna się razem z filmem, więc przesuń go na początek osi, jeśli chcesz dodać go w Instagramie."));
            hint.Foreground = Look.Brush("Copper");
            Add(hint);
        }
        if (!music || l.Limit < 0.3) return;
        Add(Look.Rule(), Look.Heading(Tr("Fragment utworu")));
        Add(Look.Knobs(3, new Dial { Title = Tr("Zacznij od"), Value = c.Start, Low = 0, High = l.Limit - 0.1, Format = v => TimeSpan.FromSeconds(v).ToString(@"m\:ss\.f"), Commit = v => Try(m => (m.Slip(l.Id, v), Position)) }));
        Add(Look.Small(Tr("Muzyka zostaje w tym samym miejscu na osi, zmienia się tylko odtwarzany fragment.")));
    }

    static Dial Hinted(Dial d, string hint) { ToolTipService.SetToolTip(d, hint); return d; }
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
        AutomationProperties.SetName(titleBox, Tr("Treść napisu"));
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
        Add(Look.Heading(Tr($"Napis N{number}")), titleBox);
        if (montage.Shown(t) is { } s) Add(Look.Small(Tr($"Od {Clock(s.From)} do {Clock(s.To)}")));
        Add(Look.Row(Look.Key(Tr("Usuń napis"), RemoveChosen, "Delete")));
        Add(Look.Rule(), Look.Heading(Tr("Wygląd napisu")));
        Add(new Segments([Tr("Góra"), Tr("Środek"), Tr("Dół")], t.Spot == null ? (int)t.Place : -1, k => Set(x => x with { Place = (TitlePlace)k, Spot = null })));
        Add(new Segments([Tr("Zwykły"), Tr("Na tle"), Tr("Duży")], (int)t.Look, k => Set(x => x with { Look = (TitleLook)k })));
        Add(Look.Knobs(3,
            new Dial { Title = Tr("Wielkość"), Value = t.Size, Low = 0.5, High = 2, Standard = 1, Times = 100, Format = Percent, Live = v => Live(x => x with { Size = v }), Commit = v => Set(x => x with { Size = v }) },
            new Dial { Title = Tr("Czas"), Value = Math.Clamp(t.Length, 0.2, 20), Low = 0.2, High = 20, Standard = 3, Log = true, Format = Seconds, Commit = v => Set(x => x with { Length = v }) }));
        Add(Look.Switch(Tr("Złoty kolor"), t.Gold, on => Set(x => x with { Gold = on })));
        Add(Look.Switch(Tr("Łagodne pojawianie i znikanie"), t.Soft, on => Set(x => x with { Soft = on })));
        Add(Look.Switch(Tr("Za osobą"), t.Behind, on => Set(x => x with { Behind = on }), Tr("Człowiek w kadrze zasłania napis. Najlepiej wygląda duży napis na środku.")));
        if (t.Behind && !peopleModel.Ready) Add(ModelLine(peopleModel, PeopleAbout));
        if (montage.Titles.Count > 1) Add(Look.Row(Look.Key(Tr("Taki wygląd we wszystkich napisach"), () =>
        {
            if (montage.Titles.FirstOrDefault(x => x.Id == id) is { } now) Edit(montage with { Titles = [.. montage.Titles.Select(x => x with { Look = now.Look, Place = now.Place, Spot = now.Spot, Size = now.Size, Gold = now.Gold, Soft = now.Soft, Behind = now.Behind })] });
        })));
        Add(Look.Small(Tr("Napis idzie razem z obrazem, gdy przycinasz i przesuwasz ujęcia.")));
    }
}
