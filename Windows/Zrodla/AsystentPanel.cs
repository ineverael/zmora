using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Zmora.Rdzen;

namespace Zmora;

/// The AI tab, in the order of AsystentOkno.swift. Each part is made anew only when something in it has changed.
sealed partial class AiPanel : StackPanel
{
    readonly Okno w;
    readonly List<(StackPanel Box, Func<object?> Key, Action<StackPanel> Fill)> parts = [];
    readonly List<object?> shown = [];
    bool allPast;

    public AiPanel(Okno w, bool tall)
    {
        this.w = w;
        Spacing = 10;
        Part(() => (w.Offered?.Id, w.Picked, w.Unfit, string.Join(",", w.Wanted)), Offer);
        Part(() => w.Rules.Offer, HabitOffer);
        var out_ = Named(new Button { Style = Look.Style("Key"), Content = new FontIcon { Glyph = "\uE8A7", FontSize = 12 } }, "Otwórz panel AI w osobnym oknie");
        out_.Click += (_, _) => w.DetachAssistant();
        Children.Add(tall ? Look.Heading("Asystent AI") : Ends(Look.Heading("Asystent AI"), out_));
        Children.Add(new ChatPanel(w, tall));
        Children.Add(Look.Rule());
        Part(() => string.Join("\n", w.Rules.All), HabitList);
        Children.Add(Look.Rule());
        Part(() => w.FramesAllowed, p => Fill(p, Look.Heading("Zgody"), Look.Switch("Pozwól wysyłać klatki", w.FramesAllowed, on => w.FramesAllowed = on,
            "Klatki trafiają do AI, z którym rozmawiasz. Dotyczy zakresu osi i zaznaczonych filmów, także dodanych później. Zmora pamięta ten wybór, dopóki go nie wyłączysz.")));
        Children.Add(Look.Rule());
        Part(() => (w.Linked, w.LinkProblem), Outside);
        Children.Add(Look.Rule());
        Part(() => (w.Film.Library, w.Film.Music, w.Shared.Count), Films);
        Children.Add(Look.Rule());
        Part(() => (w.ScopeKind, w.ScopeRange, w.Film.Clips.Count > 0), Scope);
        Part(() => (w.Film.Past, allPast), History);
        Part(() => w.Doings.FirstOrDefault(), Doings);
        Refresh();
    }
    void Part(Func<object?> key, Action<StackPanel> fill)
    {
        var box = new StackPanel { Spacing = 8, Visibility = Visibility.Collapsed };
        parts.Add((box, key, fill));
        shown.Add(this);
        Children.Add(box);
    }
    public void Refresh()
    {
        for (var i = 0; i < parts.Count; i++)
        {
            var key = parts[i].Key();
            if (Equals(key, shown[i])) continue;
            shown[i] = key;
            parts[i].Box.Children.Clear();
            parts[i].Fill(parts[i].Box);
            parts[i].Box.Visibility = parts[i].Box.Children.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        }
    }

    internal static void Fill(Panel p, params UIElement[] all) { foreach (var x in all) p.Children.Add(x); }
    internal static T Named<T>(T e, string name) where T : FrameworkElement { AutomationProperties.SetName(e, name); ToolTipService.SetToolTip(e, name); return e; }
    internal static TextBlock Warn(string text) { var t = Look.Small(text); t.Foreground = Look.Brush("Warn"); return t; }
    internal static Button Copper(string text, Action act, bool enabled = true) { var b = Look.Key(text, act, enabled: enabled); b.Style = Look.Style("CopperKey"); return b; }
    internal static HyperlinkButton Site(string text, Uri to) => new() { Content = text, NavigateUri = to, FontSize = 12, Padding = new(0, 2, 0, 2) };
    /// The first at the left, the rest at the right.
    internal static Grid Ends(FrameworkElement left, params UIElement[] right)
    {
        var g = new Grid { ColumnDefinitions = { new() { Width = new(1, GridUnitType.Star) }, new() { Width = GridLength.Auto } }, Children = { left } };
        var r = Look.Row(right);
        Grid.SetColumn(r, 1);
        g.Children.Add(r);
        return g;
    }
    internal static Border Plate(UIElement inside) => new() { Background = Look.Brush("Panel"), BorderBrush = Look.Brush("Line"), BorderThickness = new(1), CornerRadius = new(6), Padding = new(10, 9, 10, 10), Child = inside };
    static CheckBox Check(string text, bool on, Action<bool> act, bool enabled = true)
    {
        var c = new CheckBox { Content = new TextBlock { Text = text, FontSize = 12, TextWrapping = TextWrapping.Wrap }, IsChecked = on, IsEnabled = enabled, MinHeight = 0, MinWidth = 0, Padding = new(6, 3, 0, 3) };
        c.Click += (_, _) => act(c.IsChecked == true);
        return c;
    }

    void Offer(StackPanel box)
    {
        if (w.Offered is not { } whole) return;
        var p = w.Picked ?? whole;
        var card = new StackPanel { Spacing = 7 };
        // Written by the assistant, so it is shown as plain text only.
        Fill(card, new TextBlock { Text = p.Title, FontSize = 13, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap });
        if (p.Reason != "") Fill(card, Look.Small(p.Reason));
        foreach (var l in p.Shown.Take(12)) Fill(card, new TextBlock { Text = l, FontSize = 12, TextWrapping = TextWrapping.Wrap });
        if (p.Shown.Count > 12) Fill(card, Warn($"oraz {p.Shown.Count - 12} innych. Pełna lista w podglądzie."));
        Fill(card, new TextBlock { Text = Math.Abs(p.Base.Length - p.Result.Length) < 0.001 ? "Długość bez zmian" : $"Długość {Okno.Clock(p.Base.Length)} → {Okno.Clock(p.Result.Length)}", FontSize = 12, Foreground = Look.Brush("Copper") });
        if (whole.Parts.Count > 1)
        {
            Fill(card, new TextBlock { Text = "Co przyjąć", FontSize = 12, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold });
            foreach (var k in whole.Parts) Fill(card, Check(Change.Title(k), w.Wanted.Contains(k), on => w.Pick((on ? w.Wanted.Append(k) : w.Wanted.Where(x => x != k)).ToHashSet())));
        }
        if (w.Unfit != "") Fill(card, Warn(w.Wanted.Count == 0 ? w.Unfit : "Tych części nie da się przyjąć osobno. " + w.Unfit));
        Fill(card, Look.Key("Obejrzyj przed i po…", () => _ = w.CompareProposal(), enabled: w.Picked != null),
            Look.Row(Look.Key("Odrzuć", () => w.Decide(whole.Id, false)), Copper(w.Picked != null && w.Wanted.Count < whole.Parts.Count ? "Zastosuj część" : "Zastosuj", () => w.Decide(whole.Id, true), w.Picked != null)));
        Fill(box, Look.Heading("Propozycja"), Plate(card), Look.Rule());
    }

    void HabitOffer(StackPanel box)
    {
        if (w.Rules.Offer is not { } o) return;
        var text = Named(new TextBox { Text = o.Text, TextWrapping = TextWrapping.Wrap, MaxLength = Habits.Length, FontSize = 12 }, "Treść zasady");
        var card = new StackPanel { Spacing = 8, Children = { new TextBlock { Text = "Zapamiętać na przyszłość?", FontSize = 13, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold }, text } };
        if (o.Why != "") Fill(card, Look.Small(o.Why));
        Fill(card, Look.Row(Look.Key("Nie", () => { w.Rules.Decide(o.Id, false); w.KeptHabit(null); }), Copper("Zapamiętaj", () => { var t = text.Text; if (w.Rules.Decide(o.Id, true, t)) w.KeptHabit(t.Trim()); })));
        Fill(box, Plate(card), Look.Rule());
    }

    void HabitList(StackPanel box)
    {
        Fill(box, Look.Heading("Zapamiętany styl"));
        foreach (var h in w.Rules.All)
        {
            var on = Named(new CheckBox { IsChecked = h.On, MinWidth = 0, MinHeight = 0, Padding = new(0) }, "Stosuj: " + h.Text);
            on.Click += (_, _) => w.Rules.Use(h.Id, on.IsChecked == true);
            var text = Named(new TextBox { Text = h.Text, TextWrapping = TextWrapping.Wrap, MaxLength = Habits.Length, FontSize = 12, MinHeight = 0, Padding = new(6, 3, 6, 3), Opacity = h.On ? 1 : 0.5 }, "Zasada");
            text.LostFocus += (_, _) => w.Rules.Edit(h.Id, text.Text);
            text.KeyDown += (_, e) => { if (e.Key == Windows.System.VirtualKey.Enter) { e.Handled = true; w.Rules.Edit(h.Id, text.Text); } };
            var bin = Named(new Button { Style = Look.Style("Lamp"), Padding = new(5), Content = new FontIcon { Glyph = "\uE74D", FontSize = 11 } }, "Usuń zasadę");
            bin.Click += (_, _) => w.Rules.Remove(h.Id);
            var row = new Grid { ColumnSpacing = 6, ColumnDefinitions = { new() { Width = GridLength.Auto }, new() { Width = new(1, GridUnitType.Star) }, new() { Width = GridLength.Auto } }, Children = { on, text, bin } };
            Grid.SetColumn(text, 1);
            Grid.SetColumn(bin, 2);
            Fill(box, row);
        }
        if (w.Rules.All.Count < Habits.Most)
        {
            var next = Named(new TextBox { PlaceholderText = "np. mało przejść, ciemny kolor", MaxLength = Habits.Length, FontSize = 12, MinHeight = 0, Padding = new(6, 3, 6, 3) }, "Nowa zasada");
            void Add() { if (w.Rules.Add(next.Text)) next.Text = ""; }
            next.KeyDown += (_, e) => { if (e.Key == Windows.System.VirtualKey.Enter) { e.Handled = true; Add(); } };
            var add = Look.Key("Dodaj", Add);
            var row = new Grid { ColumnSpacing = 6, ColumnDefinitions = { new() { Width = new(1, GridUnitType.Star) }, new() { Width = GridLength.Auto } }, Children = { next, add } };
            Grid.SetColumn(add, 1);
            Fill(box, row);
        }
        Fill(box, Look.Small("AI stosuje te zasady w każdym filmie. Może zaproponować nową, ale zapisuje się dopiero po Twojej zgodzie. Lista leży na tym komputerze, a włączone zasady dostaje AI, z którym rozmawiasz."));
    }

    void Outside(StackPanel box)
    {
        Fill(box, Look.Heading("Claude lub Codex z zewnątrz"), Look.Switch("Połączenie z asystentem", w.Linked, w.Link));
        if (w.LinkProblem != "") Fill(box, Warn(w.LinkProblem));
        if (!w.Linked) { Fill(box, Look.Small("Po włączeniu Claude lub Codex może mierzyć obraz i dźwięk oraz proponować zmiany. Decyzja zawsze należy do Ciebie.")); return; }
        var menu = new MenuFlyout();
        for (var i = 0; i < Okno.Clients.Length; i++)
        {
            var k = i;
            var x = new MenuFlyoutItem { Text = Okno.Clients[i] };
            x.Click += (_, _) => w.CopyLink(k);
            menu.Items.Add(x);
        }
        Fill(box, new DropDownButton { Content = "Kopiuj ustawienia połączenia", FontSize = 12, Flyout = menu });
    }

    void Films(StackPanel box)
    {
        void Share(IEnumerable<string> paths, bool yes) { if (yes) w.Shared.UnionWith(paths); else w.Shared.ExceptWith(paths); shown[parts.FindIndex(p => p.Box == box)] = this; w.ShowAssistant(); }
        UIElement One(Media m) => Check($"{m.Name}   {Okno.Clock(m.Duration)}", w.Shared.Contains(m.Path), on => Share([m.Path], on), !m.Missing);
        var all = w.Film.Library;
        Fill(box, Look.Heading("Filmy do przejrzenia"), Look.Row(Look.Key("Wszystkie", () => Share(all.Select(m => m.Path), true), enabled: all.Any(m => !w.Shared.Contains(m.Path))), Look.Key("Żadne", () => Share(all.Select(m => m.Path), false), enabled: all.Any(m => w.Shared.Contains(m.Path)))));
        if (all.Count == 0) Fill(box, Look.Small("Najpierw dodaj filmy do biblioteki."));
        else
        {
            var list = new StackPanel { Spacing = 2 };
            foreach (var m in all) Fill(list, One(m));
            Fill(box, new ScrollViewer { MaxHeight = 150, Content = list });
        }
        if (w.Film.Music.Count == 0) return;
        Fill(box, Look.Heading("Muzyka do przejrzenia"));
        foreach (var m in w.Film.Music) Fill(box, One(m));
    }

    void Scope(StackPanel box)
    {
        Fill(box, Look.Heading("Zakres dla AI"), new Segments(["Cała oś", "Ujęcie", "Od–do"], w.ScopeKind, w.SetScope));
        if (w.ScopeRange is { } r) Fill(box, Look.Small($"Od {Okno.Clock(r.Item1)} do {Okno.Clock(r.Item2)}"));
        if (w.ScopeKind == 2) Fill(box, Look.Row(Look.Key("Od igły", () => w.ScopeHere(true)), Look.Key("Do igły", () => w.ScopeHere(false))));
    }

    void History(StackPanel box)
    {
        var all = w.Film.Past.Reverse().ToList();
        if (all.Count == 0) return;
        Fill(box, Look.Rule(), Look.Heading("Historia zmian AI"));
        foreach (var e in all.Take(allPast ? Past.Most : 5))
        {
            var at = e.Date.ToLocalTime();
            var when = Look.Small(at.Date == DateTime.Today ? at.ToString("HH:mm") : at.ToString("d MMM", System.Globalization.CultureInfo.GetCultureInfo("pl")));
            var keys = Look.Row(Look.Key("Przed i teraz…", () => _ = w.ComparePast(e), "Porównuje montaż sprzed tej zmiany z obecnym"));
            if (e.Tinted.Count > 0) Fill(keys, Look.Key("Przywróć kolor", () => _ = w.Uncolour(e), "Przywraca kolor sprzed tej zmiany. Późniejsze cięcia zostają."));
            var card = new Border { Background = Look.Brush("Tile"), CornerRadius = new(6), Padding = new(7), Child = new StackPanel { Spacing = 5, Children = { Ends(new TextBlock { Text = e.Title, FontSize = 13, TextWrapping = TextWrapping.Wrap }, when), keys } } };
            ToolTipService.SetToolTip(card, string.Join("\n", e.Lines));
            Fill(box, card);
        }
        if (all.Count > 5) Fill(box, Look.Key(allPast ? "Pokaż mniej" : $"Pokaż wszystkie ({all.Count})", () => { allPast = !allPast; Refresh(); }));
    }

    void Doings(StackPanel box)
    {
        if (w.Doings.Count == 0) return;
        Fill(box, Look.Rule(), Look.Heading("Ostatnie działania"));
        foreach (var (at, text) in w.Doings.Take(8)) Fill(box, Look.Small($"{at:HH:mm}  {text}"));
    }
}
public sealed partial class Okno
{
    internal void SetScope(int kind)
    {
        ScopeKind = kind;
        if (kind == 2 && ScopeTo <= ScopeFrom) (ScopeFrom, ScopeTo) = (0, montage.Length);
        ShowAssistant();
    }
    internal void ScopeHere(bool from)
    {
        if (from) (ScopeFrom, ScopeTo) = (Position, ScopeTo > Position ? ScopeTo : montage.Length);
        else (ScopeFrom, ScopeTo) = (ScopeFrom < Position ? ScopeFrom : 0, Position);
        ShowAssistant();
    }
}
