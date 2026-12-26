using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.ApplicationModel.DataTransfer;
using Windows.UI;
using Zmora.Rdzen;

namespace Zmora;

/// Dividing the screen: large panes over the preview. The axis and the library stay in reach, so pieces can be dragged from both.
public sealed partial class Okno
{
    Panes splitLayout = Panes.Rows3;
    readonly Dictionary<int, (Clip Clip, Guid? From)> picks = [];   // from: the clip or overlay it was dragged from
    Guid splitBase;
    bool splitTakes;
    readonly List<Border> panes = [];
    int marked = -1;

    bool Splitting => SplitPanel.Visibility == Visibility.Visible;

    void OpenSplit(object sender, RoutedEventArgs e)
    {
        if (montage.Clips.Count == 0 || chosen < 0) return;
        CloseSource();
        player!.Pause();
        picks.Clear();
        splitBase = montage.Clips[chosen].Id;
        if (montage.Shape == Shape.Wide) { if (Pane.Rows(splitLayout)) splitLayout = Panes.Columns2; } else if (!Pane.Rows(splitLayout)) splitLayout = Panes.Rows3;
        SplitPanel.Visibility = Visibility.Visible;
        ShowSplit();
    }

    void CloseSplit()
    {
        picks.Clear();
        panes.Clear();
        SplitPanel.Children.Clear();
        SplitPanel.Visibility = Visibility.Collapsed;
    }

    void ShowSplit()
    {
        if (!Splitting) return;
        SplitPanel.Children.Clear();
        SplitPanel.RowDefinitions.Clear();
        panes.Clear();
        marked = -1;
        foreach (var h in new[] { GridLength.Auto, new(1, GridUnitType.Star), GridLength.Auto }) SplitPanel.RowDefinitions.Add(new() { Height = h });

        var head = Look.Row(new TextBlock { Text = Tr("Podziel ekran"), FontSize = 14, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center });
        foreach (var k in Enum.GetValues<Panes>())
        {
            var b = new Button { Content = PanePicture(k, null, 34, null), Padding = new(4), Background = k == splitLayout ? Look.Brush("TileChosen") : new SolidColorBrush(Microsoft.UI.Colors.Transparent) };
            AutomationProperties.SetName(b, Tr(Pane.Title(k)));
            if (k == splitLayout) AutomationProperties.SetItemStatus(b, Tr("wybrane"));
            b.Click += (_, _) => { splitLayout = k; ShowSplit(); };
            head.Children.Add(b);
        }
        var close = Named(Look.Key("✕", CloseSplit, Tr("Zamknij bez zmian (Esc)")), Tr("Zamknij bez zmian"));
        close.HorizontalAlignment = HorizontalAlignment.Right;
        SplitPanel.Children.Add(new Grid { Children = { head, close } });

        var (w, h2) = montage.Size(false);
        var field = new Grid { Width = w, Height = h2, Background = new SolidColorBrush(Microsoft.UI.Colors.Black) };
        // The panes are laid at the size of the preview, so the words in them keep their size.
        var box = new Grid();
        box.SizeChanged += (_, e) =>
        {
            var k = Math.Min(e.NewSize.Width / w, e.NewSize.Height / h2);
            (field.Width, field.Height) = (w * k, h2 * k);
            for (var i = 0; i < panes.Count; i++)
            {
                var r = new Pane(splitLayout, i).Full(w, h2);
                panes[i].Margin = new(r.X * k + 2, r.Y * k + 2, 0, 0);
                (panes[i].Width, panes[i].Height) = (Math.Max(10, r.Width * k - 4), Math.Max(10, r.Height * k - 4));
            }
        };
        for (var i = 0; i < Pane.Count(splitLayout); i++) { var p = Field(i); panes.Add(p); field.Children.Add(p); }
        box.Children.Add(field);
        Grid.SetRow(box, 1);
        SplitPanel.Children.Add(box);

        var over = montage.Index(splitBase);
        var foot = new Grid { ColumnSpacing = 10, ColumnDefinitions = { new() { Width = new(1, GridUnitType.Star) }, new() { Width = GridLength.Auto }, new() { Width = GridLength.Auto }, new() { Width = GridLength.Auto } } };
        void Put(FrameworkElement e, int column) { e.VerticalAlignment = VerticalAlignment.Center; Grid.SetColumn(e, column); foot.Children.Add(e); }
        Put(Look.Small(over >= 0 ? Tr($"Podział położy się nad ujęciem {over + 1}. Filmy w polach będą bez dźwięku.") : Tr("Wybierz ujęcie pod podział.")), 0);
        if (chosen >= 0 && chosen != over && layer == null) Put(Look.Key(Tr($"Nad ujęciem {chosen + 1}"), () => { splitBase = montage.Clips[chosen].Id; ShowSplit(); }), 1);
        if (Taken.Count > 0) Put(Look.Switch(Tr("Zabierz z osi"), splitTakes, on => splitTakes = on, Tr("Kawałki przeciągnięte z osi znikną ze starego miejsca. Zostaną tylko w polach.")), 2);
        var go = new Button { Content = Tr("Podziel ekran"), Style = Look.Style("CopperKey"), IsEnabled = over >= 0 && Enumerable.Range(0, Pane.Count(splitLayout)).All(picks.ContainsKey) };
        go.Click += (_, _) => SplitNow();
        Put(go, 3);
        Grid.SetRow(foot, 2);
        SplitPanel.Children.Add(foot);
    }

    HashSet<Guid> Taken => [.. picks.Where(p => p.Key < Pane.Count(splitLayout) && p.Value.From is { } f && f != splitBase).Select(p => p.Value.From!.Value)];

    Border Field(int i)
    {
        var inside = new Grid();
        var full = picks.TryGetValue(i, out var pick);
        if (full)
        {
            var image = new Image { Stretch = Stretch.UniformToFill, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
            Frame(image, pick.Clip.Media, pick.Clip.Source(pick.Clip.Length * 0.3), 180);
            inside.Children.Add(image);
            inside.Children.Add(new Border
            {
                Background = new SolidColorBrush(Color.FromArgb(180, 0, 0, 0)), CornerRadius = new(8), Padding = new(6, 2, 6, 2), Margin = new(5), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Bottom,
                Child = new TextBlock { Text = $"{pick.Clip.Media.Name}  •  {Clock(pick.Clip.Length)}", FontSize = 11, TextTrimming = TextTrimming.CharacterEllipsis }
            });
        }
        else inside.Children.Add(new StackPanel
        {
            Spacing = 6, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Padding = new(6),
            Children =
            {
                new TextBlock { Text = $"{i + 1}", FontSize = 22, FontWeight = Microsoft.UI.Text.FontWeights.Bold, Foreground = Look.Brush("Copper"), HorizontalAlignment = HorizontalAlignment.Center },
                new TextBlock { Text = Tr("Przeciągnij tu kawałek z osi albo film z biblioteki"), Style = Look.Style("Small"), TextWrapping = TextWrapping.Wrap, TextAlignment = TextAlignment.Center }
            }
        });
        var choose = new DropDownButton
        {
            Content = full ? Tr("Zmień") : Tr("Wybierz film"), FontSize = 12, Margin = new(5), HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top,
            Flyout = Menu([.. montage.Library.Where(m => !m.Missing).Select(m => (m.Name, (Action)(() => Offer(m, i))))])
        };
        inside.Children.Add(choose);
        if (full)
        {
            var empty = Named(Look.Key("✕", () => { picks.Remove(i); ShowSplit(); }), Tr($"Opróżnij pole {i + 1}"));
            (empty.Margin, empty.HorizontalAlignment, empty.VerticalAlignment) = (new(5), HorizontalAlignment.Right, VerticalAlignment.Top);
            inside.Children.Add(empty);
        }
        var pane = new Border
        {
            Child = inside, CornerRadius = new(5), BorderThickness = new(1), BorderBrush = Look.Brush("Line"), Background = new SolidColorBrush(Color.FromArgb(18, 255, 255, 255)), AllowDrop = true,
            HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Top
        };
        AutomationProperties.SetName(pane, Tr($"Pole {i + 1}, {Tr(Pane.Title(splitLayout))}"));
        pane.DragOver += (_, e) =>
        {
            if (carried is not { HasPicture: true }) return;
            e.AcceptedOperation = DataPackageOperation.Copy;
            e.Handled = true;
            MarkPane(i);
        };
        pane.DragLeave += (_, _) => MarkPane(-1);
        pane.Drop += (_, e) =>
        {
            if (carried is not { HasPicture: true } m) return;
            e.Handled = true;
            carried = null;
            Offer(m, i);
        };
        return pane;
    }

    int MarkPane(int i)
    {
        if (i == marked) return i;
        marked = i;
        for (var k = 0; k < panes.Count; k++) (panes[k].BorderBrush, panes[k].BorderThickness) = (Look.Brush(k == i ? "Copper" : "Line"), new(k == i ? 3 : 1));
        return i;
    }

    /// Which pane lies under a point of the axis.
    int PaneUnder(Windows.Foundation.Point p)
    {
        for (var i = 0; i < panes.Count; i++)
        {
            var q = Axis.TransformToVisual(panes[i]).TransformPoint(p);
            if (q.X >= 0 && q.Y >= 0 && q.X < panes[i].ActualWidth && q.Y < panes[i].ActualHeight) return i;
        }
        return -1;
    }

    void Offer(Media m, int i)
    {
        var (a, b) = PartOf(m);
        picks[i] = (new(m, new()) { Start = a, End = b }, null);
        ShowSplit();
    }

    /// One piece of the axis can be in one pane only.
    void Offer(Guid id, int i)
    {
        if ((montage.LayerOf(id)?.Clip ?? montage.ClipOf(id)) is not { } c) return;
        foreach (var k in picks.Where(p => p.Value.From == id).Select(p => p.Key).ToList()) picks.Remove(k);
        picks[i] = (c, id);
        ShowSplit();
    }

    void SplitNow()
    {
        var pieces = Enumerable.Range(0, Pane.Count(splitLayout)).Select(i => picks[i].Clip).ToList();
        var gone = splitTakes ? Taken : [];
        var done = false;
        Try(m =>
        {
            foreach (var id in gone) m = m.LayerOf(id) != null ? m.RemoveLayer(id) : m.Remove(m.Index(id));
            var next = m.Split(pieces, splitLayout, m.Index(splitBase), out var first);
            (layer, title, done) = (first, null, true);
            return (next, next.Start(next.Index(splitBase)));
        });
        if (done) CloseSplit();
    }
}
