using System.Runtime.InteropServices;
using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.ApplicationModel.DataTransfer;
using Windows.UI;
using Zmora.Rdzen;

namespace Zmora;

/// What the assistant gets from the window, and what the window does with a proposal. The rules are those of AsystentOkno.swift.
public sealed partial class Okno : IAssistantHost
{
    [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] static extern nint SetWindowLong(nint window, int index, nint value);

    internal readonly Notes notes = new(System.IO.Path.Combine(Store, "ustawienia.json"));
    internal Habits Rules { get; } = new(System.IO.Path.Combine(Store, "zasady.json"));
    Assistant? assistant;
    Chat? talk;
    Server? server;
    internal bool Linked { get; private set; }
    bool lent;
    internal string LinkProblem { get; private set; } = "";
    /// Library films the assistant may look through. Forgotten when Zmora closes.
    internal readonly HashSet<string> Shared = [];
    internal readonly List<(DateTime At, string Text)> Doings = [];
    internal int ScopeKind;             // the whole axis, the clip under the needle, from–to
    internal double ScopeFrom, ScopeTo;

    internal Proposal? Offered { get; private set; }
    /// The parts the user wants, and the proposal made of them alone.
    internal IReadOnlySet<Part> Wanted { get; private set; } = new HashSet<Part>();
    internal Proposal? Picked { get; private set; }
    internal string Unfit { get; private set; } = "";
    (Guid, Proposal.State)? decision;
    IReadOnlyList<Part> skipped = [];
    List<Planned> plans = [];

    AiPanel? aiHere, aiOut;
    Window? aiWindow;
    internal bool AiOut => aiWindow != null;

    internal Montage Film => montage;
    internal Assistant Helper => assistant ??= new(this);
    internal Chat Talk
    {
        get
        {
            if (talk != null) return talk;
            talk = new(Helper, new Vault(), notes, Store, Environment.ProcessPath!) { Door = Lend };
            return talk;
        }
    }

    void StartAssistant()
    {
        Rules.Changed += ShowAssistant;
        sounds.Allowed = notes["dzwieki"] != null;
        Closed += (_, _) =>
        {
            aiWindow?.Close();
            talk?.Stop();
            Errand.StopAll();
            server?.Dispose();
            assistant?.Dispose();
        };
        if (notes["polaczenie"] != null) Link(true);
    }

    // MARK: the tools' side

    internal (double, double)? ScopeRange => ScopeKind switch
    {
        1 when chosen >= 0 && chosen < montage.Clips.Count => (montage.Start(chosen), montage.Start(chosen) + montage.Clips[chosen].Length),
        2 => (Math.Min(ScopeFrom, montage.Length), Math.Clamp(ScopeTo, Math.Min(ScopeFrom, montage.Length), montage.Length)),
        _ => null
    };
    Reach IAssistantHost.Reach()
    {
        var r = new Reach(montage, ScopeRange, Shared);
        if (montage.Clips.Count == 0 && r.Films.Count + r.Tunes.Count == 0) throw new Failure(Tr("Oś montażu jest pusta. Użytkownik musi ułożyć ujęcia albo zaznaczyć filmy w zakładce AI w części „Filmy do przejrzenia” albo „Muzyka do przejrzenia”."));
        if (grab != null || !ProjectButton.IsEnabled) throw new Failure(Tr("Zmora właśnie przygotowuje montaż. Spróbuj za kilka sekund."));
        return r;
    }
    /// The user's switch. It stays as they left it, also after Zmora is opened again.
    public bool FramesAllowed { get => notes["klatki"] != null; internal set { notes["klatki"] = value ? "tak" : null; ShowAssistant(); } }
    (Guid Id, Proposal.State State)? IAssistantHost.Decision => decision;
    IReadOnlyList<Part> IAssistantHost.Skipped => skipped;
    IReadOnlyList<LutShelf.Item> IAssistantHost.Luts { get { ReadLuts(); return Luts; } }
    StyleShelf IAssistantHost.Styles => styles;
    Habits IAssistantHost.Habits => Rules;
    internal readonly SoundShelf sounds = new(System.IO.Path.Combine(Store, "Dzwieki"));
    SoundShelf IAssistantHost.Sounds => sounds;
    /// Off until the user allows it.
    internal bool SoundsAllowed { get => sounds.Allowed; set { sounds.Allowed = value; notes["dzwieki"] = value ? "tak" : null; ShowAssistant(); } }
    internal (string Words, IReadOnlyList<SoundShelf.Found> List) Answers { get; private set; } = ("", []);
    void IAssistantHost.Found(IReadOnlyList<SoundShelf.Found> list, string words) { Answers = (words, list); ShowAssistant(); }
    /// The sound that is coming or playing, and why the last one did not play.
    internal string? Heeded { get; private set; }
    internal bool Fetching { get; private set; }
    internal string Unheard { get; private set; } = "";
    internal async void Listen(SoundShelf.Found f)
    {
        var same = Heeded == f.Label;
        StopSong();
        (Heeded, Fetching, Unheard) = (same ? null : f.Label, !same, "");
        ShowAssistant();
        if (same) return;
        try
        {
            var m = await sounds.Bring(f.Sound);
            if (Heeded != f.Label || gone) return;
            CloseSource();
            PlaySong(m);
            Heeded = song == null ? null : f.Label;
        }
        catch (Failure e)
        {
            if (Heeded != f.Label) return;
            (Heeded, Unheard) = (null, e.Message == SoundShelf.Refusal ? Tr("Najpierw włącz „Pozwól szukać dźwięków w internecie”.") : e.Message);
        }
        Fetching = false;
        ShowAssistant();
    }

    void IAssistantHost.Receive(Proposal p)
    {
        if (montage != p.Base) throw new Failure(Tr("Montaż się zmienił. Odczytaj go ponownie."));
        (Offered, decision) = (p, (p.Id, Proposal.State.Czeka));
        Pick(p.Parts.ToHashSet());
    }
    void IAssistantHost.Log(string text) => Did(text);
    void Did(string text)
    {
        Doings.Insert(0, (DateTime.Now, text));
        if (Doings.Count > 30) Doings.RemoveAt(30);
        ShowAssistant();
    }

    /// Tools are called from outside on other threads, but the montage lives here.
    Task<JsonObject> FromOutside(string tool, JsonObject fields)
    {
        var done = new TaskCompletionSource<JsonObject>();
        if (!DispatcherQueue.TryEnqueue(async () => done.TrySetResult(await Helper.Call(tool, fields)))) done.TrySetResult(Assistant.Failed(Tr("Zmora się zamyka.")));
        return done.Task;
    }
    internal void Link(bool want)
    {
        notes["polaczenie"] = want ? "tak" : null;
        LinkProblem = "";
        if (want)
            try { server ??= new(FromOutside); Linked = true; }
            catch (Failure e) { LinkProblem = e.Message; }
        else { Linked = false; if (!lent) Unserve(); }
        ShowAssistant();
    }
    /// The chat on a subscription needs the tools only while it answers. The user's own switch stays as it was.
    void Lend(bool yes)
    {
        lent = yes;
        if (yes) server ??= new(FromOutside);
        else if (!Linked) Unserve();
    }
    void Unserve() { server?.Dispose(); server = null; }

    internal static string[] Clients => [Tr("Konfiguracja JSON dla Claude"), Tr("Polecenie dla Claude Code"), Tr("Wpis dla Codex")];
    internal void CopyLink(int k)
    {
        var me = Environment.ProcessPath!;
        Copy(k switch
        {
            0 => new JsonObject { ["mcpServers"] = new JsonObject { ["lumora"] = new JsonObject { ["command"] = me, ["args"] = new JsonArray("--mcp") } } }.ToJsonString(new() { WriteIndented = true, Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping }),
            1 => $"claude mcp add --scope user lumora -- \"{me}\" --mcp",
            _ => $"[mcp_servers.lumora]\ncommand = '{me}'\nargs = [\"--mcp\"]"
        });
        Did(Tr("Skopiowano: ") + Clients[k]);
    }
    internal static void Copy(string text)
    {
        var d = new DataPackage();
        d.SetText(text);
        Clipboard.SetContent(d);
    }

    // MARK: the proposal

    internal void Pick(IReadOnlySet<Part> some)
    {
        (Wanted, Unfit, Picked) = (some, "", null);
        if (Offered is { } p)
            try { Picked = p.Taking(some); }
            catch (Failure e) { Unfit = e.Message; }
        plans = Picked is { } q ? Planned.Between(q.Base, q.Result) : [];
        DrawAxis();
        ShowAssistant();
    }
    /// Told by the clock of the window, so no kind of change can be forgotten.
    void CheckProposal()
    {
        if (Offered is not { } p || montage == p.Base) return;
        Settle(p, Proposal.State.Niewazna);
        Did(Tr("Propozycja straciła ważność, bo montaż się zmienił."));
    }
    void Settle(Proposal p, Proposal.State s)
    {
        (Offered, decision) = (null, (p.Id, s));
        Pick(new HashSet<Part>());
    }
    internal void Decide(Guid id, bool yes)
    {
        if (Offered is not { } whole || whole.Id != id) return;
        if (!yes)
        {
            Settle(whole, Proposal.State.Odrzucona);
            Did(Tr("Odrzucono: ") + whole.Title);
            Talk.Mention(Tr($"Użytkownik odrzucił propozycję „{whole.Title}”."));
            return;
        }
        if (grab != null || montage != whole.Base || Picked is not { } p) return;
        if (p.Result.Breaks(p.Base)) { Tell(Montage.Shut, InfoBarSeverity.Informational); return; }
        skipped = [.. whole.Parts.Where(k => !Wanted.Contains(k))];
        var left = skipped.Count == 0 ? "" : Tr(" Bez: ") + string.Join("; ", skipped.Select(k => Tr(Change.Title(k)).ToLowerInvariant())) + ".";
        Settle(whole, Proposal.State.Przyjeta);
        CloseSource();
        player?.Pause();
        Edit(Montage.Remembering(p), Math.Min(Position, p.Result.Length));
        foreach (var s in p.Keeps)
            try { styles.Save(s); }
            catch (Exception e) when (e is Failure or IOException or UnauthorizedAccessException) { Tell(e.Message, InfoBarSeverity.Warning); }
        Did(Tr("Zastosowano: ") + p.Title + (left == "" ? "" : "." + left));
        Talk.Mention(Tr($"Użytkownik zastosował propozycję „{p.Title}”.{left}"));
    }
    internal async Task CompareProposal()
    {
        if (Picked is not { } p) return;
        var words = new StackPanel { Spacing = 6, Children = { Called(p.Title), Look.Small(p.Reason) } };
        foreach (var l in p.Shown) words.Children.Add(new TextBlock { Text = l, FontSize = 12, TextWrapping = TextWrapping.Wrap });
        var answer = await SideBySide(() => Task.FromResult((p.Base, p.Result)), Tr("Po"), words, Tr("Zastosuj"), Tr("Odrzuć"), Tr("Wróć"));
        if (answer != ContentDialogResult.None) Decide(p.Id, answer == ContentDialogResult.Primary);
    }

    internal void KeptHabit(string? text)
    {
        Did(text == null ? Tr("Zasada nie została zapamiętana.") : Tr("Zapamiętano: ") + text);
        Talk.Mention(text == null ? Tr("Użytkownik nie chce zapamiętać tej zasady.") : Tr($"Użytkownik zapamiętał zasadę „{text}”."));
    }

    // MARK: history

    internal async Task ComparePast(Past e)
    {
        var words = new StackPanel { Spacing = 6, Children = { Called(e.Title) } };
        foreach (var l in e.Lines) words.Children.Add(new TextBlock { Text = l, FontSize = 12, TextWrapping = TextWrapping.Wrap });
        if (e.Tinted.Count == 0) words.Children.Add(Look.Small(Tr("Ta zmiana nie dotyczyła koloru.")));
        var now = montage;
        var where = file;
        var answer = await SideBySide(async () => (await Task.Run(() => Montage.Before(e, where, now)), now), Tr("Teraz"), words, e.Tinted.Count == 0 ? "" : Tr("Przywróć kolor sprzed tej zmiany"), "", Tr("Zamknij"));
        if (answer == ContentDialogResult.Primary) await Uncolour(e);
    }
    internal async Task Uncolour(Past e)
    {
        var (now, where) = (montage, file);
        try
        {
            // Opens the films of that time, which may take a while.
            var was = await Task.Run(() => Montage.Before(e, where, now));
            if (montage != now) return;
            var next = now.Uncolour(e, was, out var n);
            if (n > 0) Edit(next);
            Note(n == 0 ? Tr("Kolor tych ujęć jest już taki jak przed zmianą.") : Tr($"Przywrócono kolor, ujęć: {n}. Cięcia i reszta zostały."));
        }
        catch (Failure x) { Tell(x.Message, InfoBarSeverity.Warning); }
    }

    /// Two montages one after the other in one small player.
    async Task<ContentDialogResult> SideBySide(Func<Task<(Montage Before, Montage After)>> load, string later, UIElement words, string yes, string no, string close)
    {
        if (asking || player == null) return ContentDialogResult.None;
        using var view = new CompareView(load, later);
        var d = new ContentDialog
        {
            PrimaryButtonText = yes, SecondaryButtonText = no, CloseButtonText = close, DefaultButton = ContentDialogButton.Close,
            Content = new StackPanel { Width = 708, Spacing = 10, Children = { view, new Border { Background = Look.Brush("Panel"), BorderBrush = Look.Brush("Line"), BorderThickness = new(1), CornerRadius = new(6), Child = new ScrollViewer { MaxHeight = 120, Padding = new(10, 8, 10, 8), Content = words } } } }
        };
        d.Resources["ContentDialogMaxWidth"] = 780.0;
        return await Ask(d);
    }

    // MARK: the panel

    /// Shows what is new in the panel, wherever it is, and the button that leads to it.
    internal void ShowAssistant()
    {
        if (tab == Tab.Assistant) aiHere?.Refresh();
        aiOut?.Refresh();
        if (rhythm?.IsOpen == true) FillRhythm();
        var hidden = tab != Tab.Assistant || AiOut;
        ProposalButton.Visibility = hidden && (Offered != null || Rules.Offer != null) ? Visibility.Visible : Visibility.Collapsed;
        ProposalButton.Content = Offered != null ? Tr("Nowa propozycja asystenta") : Tr("Asystent pyta o zasadę");
    }
    void ProposalPressed(object sender, RoutedEventArgs e)
    {
        if (aiWindow != null) aiWindow.Activate(); else { tab = Tab.Assistant; ShowInspector(); }
    }
    void ShowAssistantTab()
    {
        if (AiOut)
        {
            Inspector.Children.Clear();
            Add(Look.Small(Tr("Panel AI jest w osobnym oknie.")), Look.Row(Look.Key(Tr("Pokaż okno"), () => aiWindow?.Activate()), Look.Key(Tr("Przywróć tutaj"), () => aiWindow?.Close())));
            return;
        }
        // The same panel stays, or a letter typed while the montage changes would be lost.
        if (Inspector.Children is not [AiPanel]) { Inspector.Children.Clear(); Add(aiHere ??= new(this, false)); }
        ShowAssistant();
    }
    internal void DetachAssistant()
    {
        if (aiWindow != null) { aiWindow.Activate(); return; }
        aiWindow = new Window { Title = "Zmora • AI", Content = new Grid { Background = Look.Brush("Ground"), RequestedTheme = ElementTheme.Dark, Children = { new ScrollViewer { Padding = new(16), Content = aiOut = new(this, true) } } } };
        aiWindow.AppWindow.SetIcon(System.IO.Path.Combine(AppContext.BaseDirectory, "Zmora.ico"));
        aiWindow.AppWindow.TitleBar.PreferredTheme = Microsoft.UI.Windowing.TitleBarTheme.Dark;
        var me = WinRT.Interop.WindowNative.GetWindowHandle(this);
        // Above Zmora, but not above other programs.
        SetWindowLong(WinRT.Interop.WindowNative.GetWindowHandle(aiWindow), -8, me);
        var k = GetDpiForWindow(me) / 96.0;
        var (at, size) = (AppWindow.Position, AppWindow.Size);
        aiWindow.AppWindow.MoveAndResize(new(at.X + size.Width - (int)(440 * k), at.Y + (int)(90 * k), (int)(410 * k), (int)(720 * k)));
        if (aiWindow.AppWindow.Presenter is Microsoft.UI.Windowing.OverlappedPresenter p) (p.PreferredMinimumWidth, p.PreferredMinimumHeight, p.IsMinimizable, p.IsMaximizable) = ((int)(330 * k), (int)(380 * k), false, false);
        aiHere = null;
        aiWindow.Closed += (_, _) => { (aiWindow, aiOut) = (null, null); if (!closing) ShowInspector(); };
        aiWindow.Activate();
        ShowInspector();
    }

    // MARK: marks on the axis

    static Color Tone(Planned.What k) => k switch { Planned.What.Added => Color.FromArgb(255, 92, 204, 120), Planned.What.Removed => Color.FromArgb(255, 242, 92, 82), _ => Color.FromArgb(255, 245, 201, 77) };
    static SolidColorBrush Tone(Planned.What k, double part) { var c = Tone(k); return new(Color.FromArgb((byte)(255 * part), c.R, c.G, c.B)); }

    /// New things that overlap get separate rows.
    List<List<Planned>> Ghosts(Planned.Place row)
    {
        List<List<Planned>> all = [];
        foreach (var m in plans.Where(p => p.On == null && p.Row == row).OrderBy(p => p.From))
            if (all.Find(r => r[^1].To <= m.From + 0.001) is { } free) free.Add(m); else all.Add([m]);
        return all;
    }
    /// What a proposal would add, change and remove. Nothing of it is in the montage yet.
    void DrawPlans()
    {
        Plans.Children.Clear();
        Legend.Children.Clear();
        if (plans.Count == 0) return;
        void Put(FrameworkElement e, double x, double y, Planned p)
        {
            Canvas.SetLeft(e, x);
            Canvas.SetTop(e, y);
            AutomationProperties.SetName(e, Tr("Propozycja: ") + Line(p.Text));
            Plans.Children.Add(e);
        }
        foreach (var p in plans.Where(p => p.On != null))
        {
            double x = p.From * unit, w = Math.Max(3, (p.To - p.From) * unit - 1), y = RulerHigh, h = Belt;
            if (blocks.TryGetValue(p.On!.Value, out var b)) (y, h) = (Canvas.GetTop(b.Frame), b.Frame.Height);
            var part = new Canvas { Width = w, Height = h, Clip = new() { Rect = new(0, 0, w, h) } };
            part.Children.Add(new Rectangle { Width = w, Height = h, Fill = Tone(p.Kind, p.Kind == Planned.What.Removed ? 0.35 : 0.1) });
            if (p.Kind == Planned.What.Removed)
                for (var k = -h; k < w; k += Math.Max(9, w / 200)) part.Children.Add(new Line { X1 = k, Y1 = h, X2 = k + h, Y2 = 0, Stroke = Tone(p.Kind, 0.9), StrokeThickness = 1.5 });
            else
            {
                var stripe = new Rectangle { Width = w, Height = 4, Fill = Tone(p.Kind, 1) };
                Canvas.SetTop(stripe, h - 4);
                part.Children.Add(stripe);
            }
            Put(part, x, y, p);
        }
        void Ghost(Planned p, double y, double h)
        {
            var w = Math.Max(4, (p.To - p.From) * unit - 2);
            var g = new Grid { Width = w, Height = h, Children = { new Rectangle { RadiusX = 4, RadiusY = 4, Fill = Tone(p.Kind, 0.16), Stroke = Tone(p.Kind, 1), StrokeThickness = 1.5, StrokeDashArray = [4, 2] } } };
            if (w >= 70) g.Children.Add(new TextBlock { Text = "+ " + Line(p.Text), FontSize = 11, Foreground = Tone(p.Kind, 1), Margin = new(6, 0, 6, 0), VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis });
            Put(g, p.From * unit, y, p);
        }
        foreach (var p in plans.Where(p => p.On == null && p.Row == Planned.Place.Clips)) Ghost(p, mainY, tall);
        foreach (var (r, k) in Ghosts(Planned.Place.Over).Select((r, k) => (r, k))) foreach (var p in r) Ghost(p, RowY(false, Count(over) + k), Low);
        foreach (var (r, k) in Ghosts(Planned.Place.Sound).Select((r, k) => (r, k))) foreach (var p in r) Ghost(p, RowY(true, Count(under) + k), Low);
        Legend.Children.Add(Look.Small(Tr("Propozycja:")));
        foreach (var (k, word) in new[] { (Planned.What.Added, Tr("nowe")), (Planned.What.Changed, Tr("zmienione")), (Planned.What.Removed, Tr("do usunięcia")) })
            if (plans.Any(p => p.Kind == k)) { Legend.Children.Add(new Rectangle { Width = 9, Height = 9, RadiusX = 2, RadiusY = 2, Fill = Tone(k, 1), VerticalAlignment = VerticalAlignment.Center }); Legend.Children.Add(Look.Small(word)); }
        ToolTipService.SetToolTip(Legend, Tr("Kolory pokazują, co zmieni propozycja AI. Na razie nic nie jest zmienione."));
    }
}
