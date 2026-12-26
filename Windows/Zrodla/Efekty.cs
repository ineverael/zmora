using System.Runtime.InteropServices.WindowsRuntime;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Zmora.Rdzen;
using Style = Zmora.Rdzen.Style;

namespace Zmora;

/// Effects of a clip, with small pictures of what each does to it, as in EfektyOkno.swift.
public sealed partial class Okno
{
    readonly Dictionary<object, WriteableBitmap> samples = [];      // by effect, or by the name of a style
    readonly Dictionary<object, Image> sampled = [];                // where they are seen
    object? sampleKey, sampleNext;
    DateTime sampleSince;
    CancellationTokenSource sampling = new(), playing = new();
    (Trik Kind, WriteableBitmap?[] All)? sampleFilm;

    /// The clip whose colour and effects are changed: a chosen overlay, else the clip under the needle.
    Clip? Painted => montage.LayerOf(layer) is { Sound: false } l ? l.Clip : chosen >= 0 && chosen < montage.Clips.Count ? montage.Clips[chosen] : null;

    /// An edit of colour or effects. The film plays on.
    void Paint(Func<Montage, Montage> change)
    {
        if (grab != null || player == null) return;
        Montage next;
        try { next = change(montage); }
        catch (Failure x) { Tell(x.Message, InfoBarSeverity.Informational); return; }
        (maskNow, maskHeld) = (null, null);
        static double[] Echoes(Montage m) => [.. m.Clips.Concat(m.Layers.Select(l => l.Clip)).Select(c => c.Echo)];
        if (next.Breaks(montage)) { Tell(Montage.Shut, InfoBarSeverity.Informational); next = montage; }
        // Earlier pictures for the echo have to be read anew.
        else if (!Echoes(next).SequenceEqual(Echoes(montage))) { Edit(next); return; }
        else if (next != montage) { Remember(null); montage = next; }
        if (Source == null) player.Words(montage);
        ShowInspector();
    }

    // MARK: small pictures

    static WriteableBitmap Bitmap(int w, int h, byte[] bgra)
    {
        var b = new WriteableBitmap(w, h);
        using (var s = b.PixelBuffer.AsStream()) s.Write(bgra);
        return b;
    }

    /// Called all the time. Pictures are made when the needle and the colour have stood still for a while.
    void ShowSamples()
    {
        if (sampleFilm is { } f && sampled.TryGetValue(f.Kind, out var seen) && f.All[(int)(DateTime.Now.TimeOfDay.TotalSeconds / Probka.Pace) % Probka.Frames] is { } picture) seen.Source = picture;
        if (tab is not (Tab.Effects or Tab.Colour) || player == null || player.Playing || Source != null || Painted is not { } c || c.Media.Missing || Reach(c.Id) is not { } r) return;
        var source = Math.Clamp(c.Source(Math.Clamp(Position - r.From, 0, Math.Max(0, c.Length - 0.05))), 0, c.Media.Duration);
        object key = tab == Tab.Effects ? (c.Media.Path, Math.Round(source * 2), c.Grade, c.Worn) : (c.Media.Path, Math.Round(source * 2), c.Grade, string.Join("|", styles.Own.Select(s => s.Id)));
        if (key.Equals(sampleKey)) return;
        if (!key.Equals(sampleNext)) { (sampleNext, sampleSince) = (key, DateTime.Now); return; }
        if (DateTime.Now - sampleSince < TimeSpan.FromMilliseconds(350)) return;
        sampleKey = key;
        sampling.Cancel();
        sampling = new();
        var stop = sampling.Token;
        Probka[] all = tab == Tab.Effects ? [.. Enum.GetValues<Trik>().Select(k => Probka.Still(c, k))] : [Probka.Styled(c, null), .. Style.Built.Concat(styles.Own).Select(s => Probka.Styled(c, s))];
        sampleAt = source;
        shrinker.Try(c.Media, source, all, 104, stop, (k, p) => DispatcherQueue.TryEnqueue(() =>
        {
            if (stop.IsCancellationRequested) return;
            samples[k] = Bitmap(p.Width, p.Height, p.Bgra);
            if (sampled.TryGetValue(k, out var to)) to.Source = samples[k];
        }));
    }
    double sampleAt;

    /// Under the pointer the effect moves. Its frames are made then, and only for this one.
    void PlaySample(Trik? kind)
    {
        playing.Cancel();
        playing = new();
        if (sampleFilm is { } old && sampled.TryGetValue(old.Kind, out var seen)) seen.Source = samples.GetValueOrDefault(old.Kind);
        sampleFilm = null;
        if (kind is not { } k || !Probka.Moves(k) || Painted is not { } c || !samples.ContainsKey(k)) return;
        var stop = playing.Token;
        var film = new WriteableBitmap?[Probka.Frames];
        shrinker.Try(c.Media, sampleAt, [.. Probka.Moving(c, k)], 104, stop, (key, p) => DispatcherQueue.TryEnqueue(() =>
        {
            if (stop.IsCancellationRequested) return;
            var n = (((Trik, int))key).Item2;
            film[n] = Bitmap(p.Width, p.Height, p.Bgra);
            if (n == Probka.Frames - 1) sampleFilm = (k, film);
        }));
    }

    /// A small picture with its name below.
    Button Sample(object key, string title, bool on, Action act)
    {
        var picture = new Image { Stretch = Stretch.UniformToFill, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Source = samples.GetValueOrDefault(key) };
        sampled[key] = picture;
        var frame = new Grid { Height = 52, CornerRadius = new(5), Background = new SolidColorBrush(Microsoft.UI.Colors.Black), Children = { picture, new Border { CornerRadius = new(5), BorderThickness = new(on ? 2 : 1), BorderBrush = Look.Brush(on ? "Copper" : "Line") } } };
        var name = new TextBlock { Text = title, FontSize = 11, HorizontalAlignment = HorizontalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis, Foreground = Look.Brush(on ? "Ink" : "Faint") };
        var b = new Button { Style = Look.Style("Sample"), Content = new StackPanel { Spacing = 3, Children = { frame, name } } };
        AutomationProperties.SetName(b, title);
        if (on) AutomationProperties.SetItemStatus(b, Tr("wybrane"));
        ToolTipService.SetToolTip(b, title);
        b.Click += (_, _) => act();
        return b;
    }
    Grid Samples(IEnumerable<Button> all)
    {
        var columns = Math.Max(3, (int)((InspectorColumn.Width.Value - 16) / 84));
        var g = new Grid { ColumnSpacing = 6, RowSpacing = 8 };
        for (var i = 0; i < columns; i++) g.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) });
        foreach (var b in all)
        {
            var i = g.Children.Count;
            if (i % columns == 0) g.RowDefinitions.Add(new() { Height = GridLength.Auto });
            Grid.SetColumn(b, i % columns);
            Grid.SetRow(b, i / columns);
            g.Children.Add(b);
        }
        return g;
    }

    static Grid Sides(UIElement left, UIElement? right)
    {
        var g = new Grid { Children = { left } };
        if (right == null) return g;
        ((FrameworkElement)right).HorizontalAlignment = HorizontalAlignment.Right;
        g.Children.Add(right);
        return g;
    }
    static DropDownButton Menu(string text, params (string Text, Action Act)[] all)
    {
        var m = new MenuFlyout();
        foreach (var (t, act) in all)
        {
            if (t == "") { m.Items.Add(new MenuFlyoutSeparator()); continue; }
            var i = new MenuFlyoutItem { Text = t };
            i.Click += (_, _) => act();
            m.Items.Add(i);
        }
        return new() { Content = text, Flyout = m, Padding = new(7, 2, 5, 3), MinHeight = 22 };
    }

    // MARK: the tab

    void ShowEffects()
    {
        sampled.Clear();
        if (Painted is not { } c) { Add(Look.Small(Tr("Wybierz ujęcie na osi."))); return; }
        var id = c.Id;
        var more = c.Tricks.Count == 0 ? null : Menu("⋯", (Tr("Te same efekty wszędzie"), () =>
        {
            // Moments belong to one recording, so other clips get the effect without them.
            Many<Trick> plain = [.. c.Tricks.Select(t => t with { Hits = [] })];
            Paint(m => m with { Clips = [.. m.Clips.Select(x => x.Id == id ? x : x with { Tricks = plain })], Layers = [.. m.Layers.Select(l => l.Sound || l.Clip.Id == id ? l : l with { Clip = l.Clip with { Tricks = plain } })] });
        }), (Tr("Usuń wszystkie efekty"), () => Paint(m => m.Change(id, x => x with { Tricks = [] }))));
        if (more != null) AutomationProperties.SetName(more, Tr("Więcej"));
        Add(Sides(Look.Heading(Tr("Efekty ujęcia")), more), new TextBlock { Text = c.Media.Name, Style = Look.Style("Small"), TextTrimming = TextTrimming.CharacterEllipsis });
        if (c.Tricks.Count == 0) Add(Look.Small(Tr("Kliknij efekt, aby go dodać. Możesz też napisać do AI, np. „dodaj śnieg za osobą”.")));
        foreach (var t in c.Tricks) Add(TrickCard(c, t));
        foreach (var (name, kinds) in Trick.Groups)
        {
            Add(Look.Rule(), Look.Heading(Tr(name)), Samples(kinds.Select(k =>
            {
                var on = c.Find(k) != null;
                var b = Sample(k, Tr(Trick.Titles[(int)k]), on, () => Paint(m => m.Change(id, x => on ? x.Without(k) : x.With(Trick.Fresh(k)))));
                b.IsEnabled = on || c.Tricks.Count < Trick.Most;
                b.Opacity = b.IsEnabled ? 1 : 0.45;
                b.PointerEntered += (_, _) => PlaySample(k);
                b.PointerExited += (_, _) => PlaySample(null);
                return b;
            })));
        }
        if (c.Tricks.Count >= Trick.Most) Add(Warned(Tr($"Jedno ujęcie ma najwyżej {Trick.Most} efektów.")));
    }

    Border TrickCard(Clip c, Trick t)
    {
        var (id, k) = (c.Id, t.Kind);
        void Set(Func<Trick, Trick> f) => Paint(m => m.Change(id, x => x.Find(k) is { } now ? x.With(f(now)) : x));
        void Moving(Func<Trick, Trick> f) => Live(id, x => x.Find(k) is { } now ? x.With(f(now)) : x);
        var close = new Button { Style = Look.Style("Lamp"), Padding = new(5), Content = new FontIcon { Glyph = "\uE711", FontSize = 10 } };
        AutomationProperties.SetName(close, Tr("Usuń efekt ") + Tr(t.Title));
        ToolTipService.SetToolTip(close, Tr("Usuń efekt"));
        close.Click += (_, _) => Paint(m => m.Change(id, x => x.Without(k)));
        var all = new StackPanel { Spacing = 8, Children = { Sides(new TextBlock { Text = Tr(t.Title), FontSize = 13 }, close) } };
        List<UIElement> knobs = [new Dial { Title = Tr("Siła"), Value = t.Power, Low = 0.05, High = 1, Standard = Trick.Usual(k), Times = 100, Format = Percent, Live = v => Moving(x => x with { Power = v }), Commit = v => Set(x => x with { Power = v }) }];
        if (Trick.Sided(k)) knobs.Add(new Dial { Title = k == Trik.Rays ? Tr("Skąd światło") : Tr("Wiatr"), Value = t.Side, Low = -1, High = 1, Times = 100, Format = v => Math.Abs(v) < 0.005 ? "0" : Percent(Math.Abs(v)) + (v < 0 ? " ←" : " →"), Live = v => Moving(x => x with { Side = v }), Commit = v => Set(x => x with { Side = v }) });
        all.Children.Add(Look.Knobs(3, [.. knobs]));
        if (Trick.Airy(k))
        {
            all.Children.Add(Look.Switch(Tr("Za osobą"), t.Behind, on => Set(x => x with { Behind = on }), Tr("Człowiek w kadrze zasłania efekt. Kilka płatków zostaje przed nim.")));
        }
        if ((t.Behind || Trick.Personal(k)) && !peopleModel.Ready) all.Children.Add(ModelLine(peopleModel, PeopleAbout));
        if (Trick.Timed(k))
        {
            all.Children.Add(Look.Small(t.Hits.Count > 0 ? Tr($"W wybranych chwilach: {c.Hits(t).Count}") : Trick.Short(k) ? Tr("Raz, na początku ujęcia") : Tr("Przez całe ujęcie")));
            all.Children.Add(Look.Row(Look.Key(Tr("Dodaj tutaj"), () =>
            {
                if (Reach(id) is { } r && Position - r.From is var at && at >= 0 && Position < r.To) Paint(m => m.Change(id, x => x.Find(k) is { } now ? x.With(now with { Hits = x.Pinned(x.Hits(now).Append(at)) }) : x));
                else Tell(Tr("Ustaw głowicę na tym ujęciu."), InfoBarSeverity.Informational);
            }, Tr("Efekt zdarzy się tam, gdzie stoi głowica"), t.Hits.Count < Trick.MostHits), Look.Key(Tr("W rytm"), () =>
            {
                var hits = Reach(id) is { } r ? BeatsIn(r.From, r.To) : [];
                if (hits.Count > 0) { Set(x => x with { Hits = c.Pinned(hits) }); return; }
                ShowBeats(true);
                Note(Tr("Nie ma jeszcze uderzeń w tym ujęciu. Zmora mierzy rytm muzyki, spróbuj za chwilę. Możesz też wystukać rytm."));
            }, Tr("Efekt zdarzy się na uderzeniach muzyki, najwyżej trzy razy na sekundę")), Look.Key(Tr("Wyczyść"), () => Set(x => x with { Hits = [] }), enabled: t.Hits.Count > 0)));
        }
        if (k == Trik.Strobe) all.Children.Add(Look.Small(Tr("Najwyżej trzy błyski na sekundę. Szybsze mogą wywołać atak u osób z padaczką światłoczułą.")));
        return new() { Background = Look.Brush("Panel"), BorderBrush = Look.Brush("Line"), BorderThickness = new(1), CornerRadius = new(6), Padding = new(10, 7, 10, 9), Child = all };
    }
}
