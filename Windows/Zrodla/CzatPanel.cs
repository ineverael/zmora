using System.Diagnostics;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.Windows.Storage.Pickers;
using Windows.System;
using Windows.UI;
using Zmora.Rdzen;
using static Zmora.AiPanel;

namespace Zmora;

/// The chat, in the order of CzatOkno.swift.
sealed partial class ChatPanel : StackPanel
{
    static readonly FontFamily mono = new("JetBrains Mono, Cascadia Mono, Consolas");
    static readonly SolidColorBrush edge = new(Color.FromArgb(255, 107, 99, 133)), black = new(Microsoft.UI.Colors.Black);
    enum Way { None, Claude, Codex, Key }

    readonly Okno w;
    readonly Chat c;
    readonly bool tall;
    readonly Grid head = new();
    readonly StackPanel body = new() { Spacing = 8 };
    Way way;
    bool looked;
    object? drawn;

    // Parts of the conversation that stay while it goes on.
    readonly StackPanel lines = new() { Spacing = 9, Padding = new(10) };
    readonly ScrollViewer scroll;
    readonly TextBlock intro = Look.Small(""), foot = Look.Small(""), limit = Look.Small("");
    readonly StackPanel busy, quiet;
    readonly TextBox field;
    readonly Button send;
    readonly ContentPresenter pace = new() { Width = 170 };
    readonly List<TextBlock> texts = [];
    readonly TextBox about = Named(new TextBox { AcceptsReturn = true, TextWrapping = TextWrapping.Wrap, MaxLength = Chat.AboutMost, Height = 76, FontFamily = mono, FontSize = 12, Background = black }, Tr("O moich filmach"));
    readonly StackPanel talk;

    public ChatPanel(Okno w, bool tall)
    {
        (this.w, c, this.tall) = (w, w.Talk, tall);
        Spacing = 8;
        scroll = new() { Height = tall ? 380 : 240, Background = black, CornerRadius = new(9), Content = lines };
        busy = Look.Row(new ProgressRing { IsActive = true, Width = 14, Height = 14, MinWidth = 0, MinHeight = 0 }, Look.Small(""));
        quiet = new() { Spacing = 6, Children = { Warn(Tr("Od 3 minut nie ma odpowiedzi. Czekać dalej?")), Look.Row(Look.Key(Tr("Czekaj"), c.GoOn)) } };
        field = Named(new TextBox
        {
            AcceptsReturn = true, TextWrapping = TextWrapping.Wrap, Height = tall ? 84 : 64, FontFamily = mono, FontSize = 13, PlaceholderText = Tr("Napisz, co zmienić w filmie…"), Background = black, BorderBrush = edge, CornerRadius = new(9), IsSpellCheckEnabled = false, Text = c.Draft
        }, Tr("Wiadomość do AI"));
        ToolTipService.SetToolTip(field, null);
        field.TextChanged += (_, _) => { c.Draft = field.Text.Replace('\r', '\n'); Sendable(); };
        field.PreviewKeyDown += (_, e) =>
        {
            if (e.Key != VirtualKey.Enter || Look.Down(VirtualKey.Shift)) return;
            e.Handled = true;
            if (!c.Busy) _ = c.Send();
        };
        send = Copper(Tr("Wyślij"), () => { if (c.Busy) c.Stop(); else _ = c.Send(); });
        talk = Talk();
        Fill(this, head, body);
        Loaded += async (_, _) =>
        {
            c.Changed += Draw;
            Draw();
            // The chosen program first, so the chat is ready as soon as it can be.
            foreach (var p in Plans.All.OrderBy(p => p != c.Talker.Plan())) { await c.Check(p); looked = true; Draw(); }
        };
        Unloaded += (_, _) => c.Changed -= Draw;
        Draw();
    }

    void Draw()
    {
        // A step that waits for a place in the chat is left as it is.
        var key = (way, c.Ready, looked, c.Talker, c.Model, c.Actual, Rdzen.Plans.All.Aggregate("", (s, p) => s + c.State(p)), c.CodexModels, c.HasKey(Talker.Claude), c.HasKey(Talker.OpenAI));
        if (!key.Equals(drawn))
        {
            var before = drawn is ValueTuple<Way, bool, bool, Talker, string, string, string, ValueTuple<List<(string, string)>, bool, bool>> d && d.Item1 == way && way is Way.Claude or Way.Codex;
            drawn = key;
            DrawHead();
            // The steps of joining keep an eye on themselves.
            if (!before || body.Children is not [JoinPanel]) DrawBody();
        }
        if (way == Way.None && c.Ready) DrawTalk();
    }

    void DrawHead()
    {
        head.Children.Clear();
        List<UIElement> right = [];
        if (way != Way.None) right.Add(Look.Key(c.Ready ? Tr("Zamknij") : Tr("Wstecz"), () => Go(Way.None)));
        else if (c.Ready)
        {
            var fresh = Named(new Button { Style = Look.Style("Key"), Content = new FontIcon { Glyph = "\uE70F", FontSize = 12 } }, Tr("Nowa rozmowa"));
            fresh.Click += (_, _) => { c.Fresh(); field.Focus(FocusState.Programmatic); };
            right.AddRange([Menu(), fresh]);
        }
        head.Children.Add(Ends(Look.Heading(Tr("Czat")), [.. right]));
    }
    void Go(Way to) { way = to; Draw(); }

    DropDownButton Menu()
    {
        var name = c.Models(c.Talker).FirstOrDefault(m => m.Id == c.Model).Title?.Split(',')[0] ?? c.Model;
        var menu = new MenuFlyout();
        foreach (var t in Enum.GetValues<Talker>())
        {
            if (menu.Items.Count > 0) menu.Items.Add(new MenuFlyoutSeparator());
            menu.Items.Add(new MenuFlyoutItem { Text = t.Plan() == null ? Tr($"{t.Maker()} • klucz API") : t.Title(), IsEnabled = false });
            if (!c.Joined(t)) { Item(Tr("Połącz…"), () => _ = Pick(t, null)); continue; }
            foreach (var m in c.Models(t))
            {
                var x = new RadioMenuFlyoutItem { Text = m.Title, IsChecked = t == c.Talker && m.Id == c.Model, GroupName = "model" };
                x.Click += (_, _) => _ = Pick(t, m.Id);
                menu.Items.Add(x);
            }
        }
        menu.Items.Add(new MenuFlyoutSeparator());
        if (c.Talker.Plan() is { } p) Item(Tr("Połączenie…"), () => Go(p == Plan.Claude ? Way.Claude : Way.Codex));
        else Item(Tr($"Usuń klucz {c.Talker.Maker()}…"), async () =>
        {
            var yes = await w.Confirm(Tr($"Usunąć klucz {c.Talker.Maker()}?"), Tr($"Zmora usunie go z magazynu poświadczeń Windows. Na koncie {c.Talker.Maker()} klucz zostanie."), Tr("Usuń"));
            if (yes) c.ForgetKey();
        });
        void Item(string text, Action act) { var x = new MenuFlyoutItem { Text = text }; x.Click += (_, _) => act(); menu.Items.Add(x); }
        var b = new DropDownButton { Content = c.Talker.Plan() is { } q ? $"{q.Account()} {name}" : $"{c.Talker.Title()} {name}", FontSize = 12, Flyout = menu };
        ToolTipService.SetToolTip(b, (c.Actual == "" ? "" : Tr($"Odpowiada {c.Actual}. ")) + Tr("Zmiana modelu zaczyna nową rozmowę"));
        return b;
    }
    /// Something not joined yet opens its own steps.
    async Task Pick(Talker t, string? model)
    {
        c.Choose(t, model);
        if (t.Plan() is not { } p) { if (!c.HasKey(t)) Go(Way.Key); return; }
        if (!(await c.Check(p)).Ready && c.Talker == t) Go(p == Plan.Claude ? Way.Claude : Way.Codex);
    }

    void DrawBody()
    {
        body.Children.Clear();
        if (way is Way.Claude or Way.Codex) Fill(body, new JoinPanel(w, c, way == Way.Claude ? Plan.Claude : Plan.Codex, () => Go(Way.None)));
        else if (way == Way.Key) DrawKey();
        else if (c.Ready) DrawTalkParts();
        else if (!looked) Fill(body, new ProgressRing { IsActive = true, Width = 18, Height = 18, HorizontalAlignment = HorizontalAlignment.Left });
        else
        {
            Button Wide(Button b) { (b.HorizontalAlignment, b.MaxWidth) = (HorizontalAlignment.Stretch, 280); return b; }
            Fill(body, Wide(Copper(Tr("Mam abonament Claude"), () => { c.Choose(Talker.ClaudePlan); Go(Way.Claude); })), Wide(Look.Key(Tr("Mam abonament ChatGPT"), () => { c.Choose(Talker.CodexPlan); Go(Way.Codex); })),
                Wide(Look.Key(Tr("Mam klucz API"), () => { c.Choose(Talker.Claude); Go(Way.Key); })), Look.Small(Tr("Nie masz abonamentu? Zmora działa też bez AI.")));
        }
    }

    void DrawKey()
    {
        var key = Named(new PasswordBox { PlaceholderText = Tr("Klucz API"), FontFamily = mono, FontSize = 12 }, Tr("Klucz API"));
        var trouble = Warn("");
        trouble.Visibility = Visibility.Collapsed;
        void Save()
        {
            var raw = key.Password;
            key.Password = "";
            try { c.SetKey(raw); Go(Way.None); }
            catch (Failure e) { (trouble.Text, trouble.Visibility) = (e.Message, Visibility.Visible); }
        }
        key.KeyDown += (_, e) => { if (e.Key == VirtualKey.Enter) { e.Handled = true; Save(); } };
        var maker = c.Talker.Maker();
        Fill(body, new Segments([Talker.Claude.Title(), Talker.OpenAI.Title()], c.Talker == Talker.OpenAI ? 1 : 0, k => c.Choose(k == 1 ? Talker.OpenAI : Talker.Claude)),
            Look.Small(Tr($"Czat działa na Twoim kluczu API. Za pytania płacisz {maker} osobno, abonament go nie obejmuje. Klucz zostaje w magazynie poświadczeń Windows.")),
            key, Look.Row(Look.Key(Tr("Zapisz"), Save)), trouble, Site(Tr($"Gdzie zrobić klucz {maker}"), c.Talker.Console()));
    }

    // MARK: the conversation

    /// Made once: a control can stand in one place only.
    StackPanel Talk()
    {
        ToolTipService.SetToolTip(pace, Tr("„Dokładnie” myśli dłużej i szybciej zużywa limit"));
        var count = Look.Small("");
        void Count() => count.Text = Tr($"Na przykład: ciemny styl, filmy na telefon, dużo widoków. AI dostanie to w nowej rozmowie. {about.Text.Length} z {Chat.AboutMost} znaków.");
        about.TextChanged += (_, _) => Count();
        about.LostFocus += (_, _) => c.About = about.Text.Replace('\r', '\n');
        about.Text = c.About.Replace('\n', '\r');
        Count();
        (foot.VerticalAlignment, pace.HorizontalAlignment) = (VerticalAlignment.Center, HorizontalAlignment.Left);
        var more = new Expander { Header = new TextBlock { Text = Tr("O moich filmach"), FontSize = 12 }, HorizontalAlignment = HorizontalAlignment.Stretch, HorizontalContentAlignment = HorizontalAlignment.Stretch, Content = new StackPanel { Spacing = 6, Children = { about, count } } };
        return new() { Spacing = 8, Children = { intro, scroll, quiet, field, Ends(foot, send), pace, limit, more } };
    }
    void DrawTalkParts()
    {
        if (c.Talker.Plan() is { } p)
        {
            intro.Text = Tr($"Zużywa limit Twojego abonamentu, tak jak rozmowa w aplikacji {p.Account()}. Do {p.Maker()} trafiają treść rozmowy, pomiary, układ osi i napisy, a klatki tylko po włączeniu zgody.");
            pace.Content = new Segments([Tr("Szybko"), Tr("Dokładnie")], c.Careful ? 1 : 0, k => c.Careful = k == 1);
        }
        pace.Visibility = c.Talker.Plan() != null ? Visibility.Visible : Visibility.Collapsed;
        body.Children.Add(talk);
        if (tall) DispatcherQueue.TryEnqueue(() => field.Focus(FocusState.Programmatic));
    }
    void Sendable()
    {
        send.Content = c.Busy ? Tr("Zatrzymaj") : Tr("Wyślij");
        send.IsEnabled = c.Busy || c.Draft.Trim() != "";
    }
    void DrawTalk()
    {
        if (texts.Count > c.Lines.Count) { lines.Children.Clear(); texts.Clear(); }
        var news = texts.Count != c.Lines.Count;
        lines.Children.Remove(busy);
        for (var i = 0; i < c.Lines.Count; i++)
        {
            var l = c.Lines[i];
            var text = l.Who == Chat.Who.Work ? "· " + l.Text : l.Text.Trim('\n');
            if (i < texts.Count) { if (texts[i].Text != text) { texts[i].Text = text; news = true; } continue; }
            // Everything is plain text, also what the model writes.
            var t = new TextBlock { Text = text, FontSize = 12, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true };
            if (l.Who is Chat.Who.User or Chat.Who.Ai) t.FontFamily = mono; else t.Foreground = Look.Brush(l.Who == Chat.Who.Work ? "Faint" : "Warn");
            if (l.Who == Chat.Who.Ai) t.LineHeight = 18;
            texts.Add(t);
            lines.Children.Add(l.Who == Chat.Who.User ? new Border { Child = t, Background = new SolidColorBrush(Color.FromArgb(90, 107, 99, 133)), CornerRadius = new(8), Padding = new(9, 6, 9, 6), HorizontalAlignment = HorizontalAlignment.Right } : t);
        }
        if (c.Busy) { ((TextBlock)busy.Children[1]).Text = c.Doing + "…"; lines.Children.Add(busy); }
        var any = c.Lines.Count > 0;
        scroll.Visibility = any ? Visibility.Visible : Visibility.Collapsed;
        intro.Visibility = !any && c.Talker.Plan() != null ? Visibility.Visible : Visibility.Collapsed;
        quiet.Visibility = c.Quiet ? Visibility.Visible : Visibility.Collapsed;
        foot.Text = c.Tokens > 0 ? Tr($"{c.Tokens:N0} tokenów w tej rozmowie") : Tr("Enter wysyła, Shift+Enter nowa linia");
        limit.Text = c.LimitText;
        limit.Visibility = c.LimitText == "" || c.Talker.Plan() == null ? Visibility.Collapsed : Visibility.Visible;
        pace.IsHitTestVisible = !c.Busy;
        if (field.Text.Replace('\r', '\n') != c.Draft) { field.Text = c.Draft; field.SelectionStart = field.Text.Length; }
        Sendable();
        if (!news) return;
        scroll.UpdateLayout();
        scroll.ChangeView(null, scroll.ScrollableHeight, null, true);
    }
}

/// Step by step to the user's own subscription, for somebody who has never used a terminal.
sealed partial class JoinPanel : StackPanel
{
    readonly Okno w;
    readonly Chat c;
    readonly Plan plan;
    readonly Joining j;
    readonly Action close;
    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(3) };
    bool tried, looking;
    object? drawn;

    public JoinPanel(Okno w, Chat c, Plan plan, Action close)
    {
        (this.w, this.c, this.plan, this.close, j) = (w, c, plan, close, new(plan, c));
        Spacing = 10;
        j.Changed += Draw;
        timer.Tick += (_, _) => { if (j.State?.Ready != true) _ = Look_(); };
        Loaded += (_, _) => { c.Changed += Draw; timer.Start(); _ = Look_(); };
        Unloaded += (_, _) => { c.Changed -= Draw; timer.Stop(); j.Cancel(); if (tried && c.Busy) c.Stop(); };
        Draw();
    }
    async Task Look_()
    {
        if (looking) return;
        looking = true;
        try { await j.Refresh(); } finally { looking = false; }
    }

    void Draw()
    {
        var trouble = tried && c.Lines.LastOrDefault() is { Who: Chat.Who.Trouble } l ? l.Text : "";
        var key = (j.State, j.Now, j.Signing, j.Problem, j.Details, c.Busy, trouble);
        if (key.Equals(drawn)) return;
        drawn = key;
        Children.Clear();
        var box = new StackPanel { Spacing = 10 };
        if (j.State == null) Fill(box, new ProgressRing { IsActive = true, Width = 18, Height = 18, HorizontalAlignment = HorizontalAlignment.Left });
        else
        {
            string[] names = [plan == Plan.Claude ? Tr("Zainstaluj program Claude") : Tr("Znajdź program Codex"), Tr("Zaloguj się"), Tr("Sprawdź połączenie")];
            for (var i = 0; i < 3; i++)
            {
                var now = (int)j.Now;
                var row = Look.Row(new FontIcon { Glyph = i < now ? "\uE73E" : i == now ? "\uE915" : "\uEA3A", FontSize = 13, Foreground = Look.Brush(i <= now ? "Copper" : "Faint") }, new TextBlock { Text = names[i], FontSize = 13, Foreground = Look.Brush(i > now ? "Faint" : "Ink") });
                Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(row, names[i] + (i < now ? Tr(", gotowe") : i == now ? Tr(", teraz") : Tr(", później")));
                Fill(box, row);
                if (i != now) continue;
                var step = new StackPanel { Spacing = 7, Margin = new(22, 0, 0, 0) };
                Step(step, i, trouble);
                Fill(box, step);
            }
            if (j.Now == Joining.Step.Done) Fill(box, Look.Small(Tr($"Działa, abonament {plan.Account()} {j.State.Kind}").Trim() + "."), Look.Row(Copper(Tr("Zacznij rozmowę"), () => { if (tried) c.Fresh(); close(); })));
        }
        if (j.Problem != "") Fill(box, Warn(j.Problem));
        if (j.Details != "") Fill(box, new Expander { Header = new TextBlock { Text = Tr("Szczegóły"), FontSize = 12 }, HorizontalAlignment = HorizontalAlignment.Stretch, Content = new TextBlock { Text = j.Details, FontSize = 12, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true } });
        Fill(box, Look.Rule(), Look.Row(Look.Key(Tr("Wskaż program…"), () => _ = Choose()), Look.Key(Tr("Sprawdź ponownie"), () => _ = Look_(), enabled: !j.Signing)));
        if (j.State?.Ready == true) Fill(box, Look.Row(Look.Key(Tr("Wyloguj…"), async () =>
        {
            if (await w.Confirm(Tr($"Wylogować konto {plan.Account()}?"), Tr($"Wylogujesz też {(plan == Plan.Claude ? "Claude Code" : "Codex")} poza Zmorą, na przykład w terminalu."), Tr("Wyloguj"))) await j.Logout();
        }, enabled: !c.Busy)));
        Fill(this, Plate(box));
    }

    void Step(StackPanel box, int i, string trouble)
    {
        if (i == 0 && plan == Plan.Claude)
            Fill(box, Look.Small(Tr("Claude Code to program firmy Anthropic, z jej strony claude.ai. Zmora go nie instaluje, tylko z niego korzysta.")), new TextBlock { Text = Plans.Install, FontFamily = new("Consolas"), FontSize = 12, IsTextSelectionEnabled = true, TextWrapping = TextWrapping.Wrap },
                Look.Row(Copper(Tr("Kopiuj i otwórz PowerShell"), () =>
                {
                    Okno.Copy(Plans.Install);
                    Process.Start(new ProcessStartInfo("powershell.exe") { UseShellExecute = true, WorkingDirectory = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile) })?.Dispose();
                })),
                Look.Small(Tr("Wklej w oknie PowerShell przez Ctrl+V i naciśnij Enter.")), Site(Tr("Instrukcja Anthropic"), plan.Help()));
        else if (i == 0) Fill(box, Look.Small(Tr("Codex to program firmy OpenAI. Zainstaluj go według jej instrukcji, a Zmora sama go znajdzie.")), Site(Tr("Instrukcja Codex"), plan.Help()));
        else if (i == 1 && j.Signing)
        {
            Fill(box, Look.Small(Tr("Dokończ logowanie w przeglądarce.")));
            if (plan == Plan.Claude)
            {
                var code = Named(new PasswordBox { PlaceholderText = Tr("Kod") }, Tr("Kod"));
                Fill(box, Look.Small(Tr("Jeśli strona pokaże kod, wklej go tutaj:")), code, Look.Row(Look.Key(Tr("Dalej"), () => { j.Give(code.Password); code.Password = ""; })));
            }
            Fill(box, Look.Row(Look.Key(Tr("Anuluj"), j.Cancel)));
        }
        else if (i == 1) Fill(box, Look.Row(Copper(Tr($"Zaloguj się kontem {plan.Account()}"), () => _ = j.Login())), Look.Small(Tr("Otworzy się przeglądarka. Zmora nie widzi hasła.")));
        else
        {
            if (c.Busy) Fill(box, Look.Small(Tr("Czekam na odpowiedź…")), Look.Row(Look.Key(Tr("Anuluj"), c.Stop)));
            else Fill(box, Look.Row(Copper(Tr("Sprawdź"), () => { tried = true; _ = c.Trial(); }), Look.Key(Tr("Pomiń"), close)), Look.Small(Tr("Zmora zada jedno krótkie pytanie. Zużyje to odrobinę limitu.")));
            if (trouble != "") Fill(box, Warn(trouble));
        }
    }
    async Task Choose()
    {
        var picker = new FileOpenPicker(w.AppWindow.Id) { CommitButtonText = Tr("Wybierz"), FileTypeFilter = { ".exe" } };
        if (await picker.PickSingleFileAsync() is not { } f) return;
        c.Place(plan, f.Path);
        await Look_();
    }
}
