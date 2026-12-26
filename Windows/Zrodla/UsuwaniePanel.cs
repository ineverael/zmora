using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Shapes;
using Zmora.Rdzen;

namespace Zmora;

/// Taking an object out of a clip, from drawing around it to the finished film without it. As UsuwanieOkno.swift.
public sealed partial class Okno
{
    /// Work on one object at a time.
    sealed class Desk(Guid clip)
    {
        public readonly Guid Clip = clip;
        public Guid? Again;                         // an object that was lost and is pointed at once more
        public bool Aiming = true, Round = true, Moving = true;
        public double At;
        public Box? Shown;                          // as drawn, parts of the finished picture
        public Erase? Draft;
        public CancellationTokenSource? Stop;       // while something is being worked out
        public volatile float Part;
        public string Stage = "";
        public DateTime Began;
    }
    Desk? desk;
    bool modelLine;
    static readonly string models = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Zmora", "Modele");
    static readonly PaintModel paintModel = new(models);
    static readonly AiModel peopleModel = AiModel.People(models);

    static string Remaining(double part, DateTime from)
    {
        var past = (DateTime.UtcNow - from).TotalSeconds;
        if (part <= 0.06 || past <= 3) return "";
        var s = past * (1 - part) / part;
        return s < 60 ? Tr($"  •  jeszcze około {Math.Max(5, (int)Math.Ceiling(s / 5) * 5)} s") : Tr($"  •  jeszcze około {(int)Math.Ceiling(s / 60)} min");
    }
    /// A bar with a line of words that stay true, and a way to break it off.
    void AddWork(string name, Func<double> part, Func<string> words, Action stop)
    {
        var bar = new ProgressBar { Maximum = 1, Value = part() };
        AutomationProperties.SetName(bar, name);
        var line = Look.Small(words());
        Add(bar, line, Look.Row(Look.Key(Tr("Przerwij"), stop)));
        var clock = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(200) };
        clock.Tick += (_, _) => (bar.Value, line.Text) = (part(), words());
        line.Loaded += (_, _) => clock.Start();
        line.Unloaded += (_, _) => clock.Stop();
    }

    void ShowErase(Clip c)
    {
        var id = c.Id;
        var mine = desk?.Clip == id ? desk : null;
        Add(Look.Rule(), Look.Heading(Tr("Usuń obiekt")));
        if (mine is { Stop: { } stop }) AddWork(Tr("Postęp usuwania obiektu"), () => mine.Part, () => $"{mine.Stage}  •  {mine.Part * 100:0}%" + Remaining(mine.Part, mine.Began), stop.Cancel);
        else if (mine is { Aiming: true })
        {
            var t = Look.Small(Tr("Obrysuj obiekt na podglądzie razem z jego cieniem."));
            t.Foreground = Look.Brush("Copper");
            Add(t, Look.Row(Look.Key(Tr("Anuluj"), () => Point(null))));
        }
        else if (mine is { Draft: not null })
        {
            Add(new Segments([Tr("Owal"), Tr("Prostokąt")], mine.Round ? 0 : 1, k => { mine.Round = k == 0; traced = null; ShowInspector(); DrawHands(); }));
            Add(new Segments([Tr("Rusza się"), Tr("Stałe miejsce")], mine.Moving ? 0 : 1, k => { mine.Moving = k == 0; ShowInspector(); }));
            Add(Look.Small(mine.Moving ? Tr("Rusza się obiekt albo kamera. Zmora pójdzie za nim przez całe ujęcie.") : Tr("Na przykład plamka na obiektywie, zawsze w tym samym miejscu kadru.")));
            Add(Look.Row(AiPanel.Copper(Tr("Pokaż próbę"), () => TryErase(null))));
            Add(Look.Row(Look.Key(Tr("Obrysuj od nowa"), () => PointErase(c, null)), Look.Key(Tr("Anuluj"), ClearDesk)));
            Add(Look.Small(Tr("Cień i odbicie zostaną w obrazie, jeśli nie są w zaznaczeniu.")));
        }
        else
        {
            Add(Look.Row(Look.Key(Tr("Zaznacz obiekt"), () => PointErase(c, null), Tr("Obrysuj na podglądzie rzecz, która ma zniknąć"), c.Erased.Count < Erase.Most && desk?.Stop == null)));
            if (c.Erased.Count == 0) Add(Look.Small(Tr("Zatrzymaj film tam, gdzie obiekt dobrze widać. Liczy to Twój komputer, film nigdzie nie trafia.")));
        }
        if (c.Erased.Count > 0 && mine?.Draft == null) ShowErased(c);
        if (paintModel.Ready) return;
        if (modelLine || paintModel.Fetching != null || c.Erased.Any(e => e.Way == Filling.Drawn)) Add(ModelLine(paintModel, Tr("AI może dorysować to, czego nie było widać.")));
        else Add(Look.Row(Look.Key(Tr("Dorysowywanie przez AI…"), () => { modelLine = true; ShowInspector(); }, Tr("Dla miejsc, których tła nigdy nie było widać. Wymaga pobrania modelu."))));
    }

    void ShowErased(Clip c)
    {
        var id = c.Id;
        Add(new Segments([Tr("Przed"), Tr("Po")], Erased.Hidden ? 0 : 1, k => { Erased.Hidden = k == 0; if (Source == null) { player!.Pause(); player.Load(montage, Position); } }));
        if (making is { Need: Erased } m)
            AddWork(Tr("Postęp usuwania obiektu"), () => m.Part, () => $"{Tr(Erased.Name)}  •  {m.Part * 100:0}%" + Remaining(m.Part, m.Began), () => { givenUp.Add(m.Need.Target); (makeProblem, eraseFailed) = (Tr("Przerwano."), true); m.Stop.Cancel(); });
        else if (makeProblem != null && eraseFailed) Add(Warned(makeProblem), Look.Row(Look.Key(Tr("Spróbuj ponownie"), () => { AskAgain(); ShowInspector(); })));
        void Set(Guid which, Func<Erase, Erase> f) { AskAgain(); Alter(id, x => x with { Erased = [.. x.Erased.Select(e => e.Id == which ? f(e) : e)] }); }
        foreach (var (e, n) in c.Erased.Select((e, n) => (e, n)))
        {
            var box = new StackPanel { Spacing = 8 };
            var way = new DropDownButton { Content = Tr(Erase.Titles[(int)e.Way]), FontSize = 12, Flyout = Menu([.. Enum.GetValues<Filling>().Where(w => w != Filling.Drawn || paintModel.Ready || w == e.Way).Select(w => (Tr(Erase.Titles[(int)w]) + (w == e.Way ? "  ✓" : ""), (Action)(() => Set(e.Id, x => x with { Way = w, FromX = 0, FromY = 0 }))))]) };
            AutomationProperties.SetName(way, Tr($"Sposób usunięcia: {Tr(Erase.Titles[(int)e.Way])}"));
            box.Children.Add(AiPanel.Ends(new TextBlock { Text = Tr($"Obiekt {n + 1}"), FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center }, way));
            Dial Part(string title, double value, double standard, Func<Erase, double, Erase> f) => new() { Title = title, Value = value, Low = 0, High = 1, Standard = standard, Times = 100, Format = v => $"{v * 100:0}%", Commit = v => Set(e.Id, x => f(x, v)) };
            box.Children.Add(Look.Knobs(3, Part(Tr("Brzeg"), e.Soft, 0.15, (x, v) => x with { Soft = v }), Part(Tr("Zapas"), e.Grow, 0.1, (x, v) => x with { Grow = v })));
            if (e.Way == Filling.Drawn) box.Children.Add(Look.Small(Tr("To tło jest wymyślone przez AI.")));
            if (e.LostAt(c) is { } lost)
            {
                box.Children.Add(Warned(Tr($"Obiekt widać do {Clock(c.Moment(Math.Max(c.Start, lost)))} ujęcia. Dalej zostaje w obrazie.")));
                box.Children.Add(Look.Row(Look.Key(Tr("Wskaż ponownie"), () => PointErase(c, e.Id), Tr("Ustaw głowicę zaraz po tej chwili i obrysuj obiekt jeszcze raz"), desk?.Stop == null)));
            }
            box.Children.Add(Look.Row(Look.Key(Tr("Przywróć obiekt"), () => { AskAgain(); Alter(id, x => x with { Erased = [.. x.Erased.Where(k => k.Id != e.Id)] }); })));
            Add(Tray(box));
        }
    }
    bool eraseFailed;       // the last problem was with an object, not with slow motion
    void AskAgain() { givenUp.Clear(); makeProblem = null; sought = false; }

    void ClearDesk()
    {
        desk?.Stop?.Cancel();
        desk = null;
        (pointing, outlined, handsDrawn, traced) = (null, null, null, null);
        ShowInspector();
        DrawHands();
    }
    void PointErase(Clip c, Guid? again)
    {
        var (round, moving) = desk is { } d ? (d.Round, d.Moving) : (true, true);
        desk = new(c.Id) { Again = again, Round = round, Moving = moving };
        Point(c.Id);
        // Pointing says by itself why it is not possible here.
        if (pointing == null) { desk = null; ShowInspector(); }
    }
    /// The user has drawn around something. b: parts of the finished picture.
    void Drew(Clip c, Box b)
    {
        if (desk is not { } d) return;
        (pointing, outlined, handsDrawn, traced) = (null, null, null, null);
        d.Aiming = false;
        d.At = Math.Min(c.End - 0.02, Math.Max(c.Start, Moment(c)));
        var r = Recorded(c, b);
        if (d.Again is { } id) { PointAgain(c, d, id, r); return; }
        d.Shown = b;
        d.Draft = new(Math.Clamp(r.X + r.Width / 2, 0, 1), Math.Clamp(r.Y + r.Height / 2, 0, 1), Math.Clamp(r.Width, Erase.Smallest, 1), Math.Clamp(r.Height, Erase.Smallest, 1));
        ShowInspector();
        DrawHands();
    }

    /// Runs aside. True when it went through and the clip is still the same.
    async Task<bool> Work(Clip c, Desk d, string stage, Action<CancellationToken> work)
    {
        (d.Stop, d.Stage, d.Part, d.Began) = (new(), stage, 0, DateTime.UtcNow);
        // Two such works at once would only slow each other down.
        making?.Stop.Cancel();
        ShowInspector();
        try
        {
            await Task.Run(() => work(d.Stop.Token));
            if (gone || desk != d) return false;
            if (montage.ClipOf(c.Id) is { } now && now.Media.Path == c.Media.Path && now.Start == c.Start && now.End == c.End && now.Erased == c.Erased) return true;
            Note(Tr("Ujęcie się zmieniło, próbę odrzucono."));
        }
        catch (OperationCanceledException) { if (!gone) Note(Tr("Przerwano.")); }
        catch (Exception e) when (e is Failure or SharpGen.Runtime.SharpGenException or IOException or UnauthorizedAccessException) { if (!gone) Tell(e is Failure ? e.Message : Tr("Próba się nie udała. Spróbuj ponownie."), InfoBarSeverity.Informational); }
        finally
        {
            d.Stop = null;
            sought = false;
            if (!gone) { ShowInspector(); DrawHands(); }
        }
        return false;
    }
    async void PointAgain(Clip c, Desk d, Guid id, Box b)
    {
        if (c.Erased.FirstOrDefault(e => e.Id == id) is not { } old || d.At <= old.Known.To - 0.06) { desk = null; Tell(Tr("Ustaw głowicę po chwili, w której obiekt się zgubił, i wskaż go tam."), InfoBarSeverity.Informational); ShowInspector(); DrawHands(); return; }
        var made = old;
        var ok = await Work(c, d, Tr("Śledzę obiekt"), stop => made = old.Rejoin(Tracker.Follow(c.Media, Math.Max(0, old.Known.To - 0.06), Math.Min(c.Media.Duration, c.End + Erased.Spare), d.At, Erase.Wide(b), v => d.Part = (float)v, stop), b));
        if (desk == d) desk = null;
        if (gone) return;
        if (ok) { AskAgain(); Alter(c.Id, x => x with { Erased = [.. x.Erased.Select(e => e.Id == id ? made : e)] }); }
        ShowInspector();
    }

    /// way: nothing means that Zmora chooses.
    async void TryErase(Filling? way)
    {
        while (desk is { Draft: { } draft, Stop: null } d && montage.ClipOf(d.Clip) is { } c)
        {
            player?.Pause();
            var e = draft with { Round = d.Round, Way = way ?? Filling.Past, FromX = 0, FromY = 0 };
            Erased.Trial? trial = null;
            var follow = d.Moving && e.Trail == null;
            var ok = await Work(c, d, follow ? Tr("Śledzę obiekt") : Tr("Robię próbę"), stop =>
            {
                if (follow)
                {
                    e = e with { Trail = Tracker.Follow(c.Media, Math.Max(0, c.Start - Erased.Spare), Math.Min(c.Media.Duration, c.End + Erased.Spare), d.At, Erase.Wide(new(e.X - e.Width / 2, e.Y - e.Height / 2, e.Width, e.Height)), v => d.Part = (float)(0.4 * v), stop) };
                    d.Draft = e;        // it is not followed again for another way
                    d.Stage = Tr("Robię próbę");
                }
                var from = follow ? 0.4 : 0;
                trial = Erased.Try(c.Media, c.Start, c.End, c.Erased.Add(d.Moving ? e : e with { Trail = null }), c.Erased.Count, d.At, way == null, v => d.Part = (float)(from + (1 - from) * v), stop);
            });
            if (trial is not { } t) return;
            if (!ok) { Erased.Drop(t.File); return; }
            var (yes, next) = await ShowTrial(c, t, way != null);
            Erased.Drop(t.File);
            if (gone || desk != d) return;
            if (yes)
            {
                desk = null;
                Erased.Hidden = false;
                AskAgain();
                if (montage.ClipOf(c.Id) is { } now && now.Erased.Count < Erase.Most) Alter(c.Id, x => x with { Erased = x.Erased.Add(t.Erase) });
                Note(Tr("Usuwam obiekt. Podgląd zmieni się po przeliczeniu."));
                ShowInspector();
                DrawHands();
                return;
            }
            if (next == null) return;
            way = next;
        }
    }
    async Task<(bool Yes, Filling? Next)> ShowTrial(Clip c, Erased.Trial t, bool chosen)
    {
        Filling? next = null;
        var words = new StackPanel { Spacing = 6 };
        TextBlock Line(string text, string colour) => new() { Text = text, Foreground = Look.Brush(colour), TextWrapping = TextWrapping.Wrap, FontSize = 13 };
        words.Children.Add(new TextBlock { Text = Tr(Erase.Titles[(int)t.Erase.Way]), FontWeight = Microsoft.UI.Text.FontWeights.SemiBold });
        words.Children.Add(Line(chosen ? t.Verdict.Short : t.Verdict.Text, t.Verdict.Good ? "Ink" : "Warn"));
        if (t.Erase.Way == Filling.Drawn) words.Children.Add(Line(Tr("To tło jest wymyślone przez AI."), "Copper"));
        if (t.Lost is { } lost) words.Children.Add(Line(Tr($"Obiekt widać tylko do {Clock(c.Moment(Math.Max(c.Start, lost)))} ujęcia. Potem wskażesz go ponownie."), "Warn"));
        words.Children.Add(Look.Small(Tr("To szybka próba w mniejszym obrazie. Obejrzyj ją w ruchu.")));
        Montage Film(Media m) => Montage.Empty with { Shape = montage.Shape, Fps = montage.Fps, Clips = [c with { Media = m, Start = t.From, End = t.To, Speed = 1, SpeedEnd = 1, Knots = [], Spots = c.Spots.Clear(), Tricks = [], Smooth = false, Steady = 0, Gyro = null, Erased = [], Join = null, FadeIn = 0, FadeOut = 0, Muted = true }] };
        using var view = new CompareView(() => Task.FromResult((Film(c.Media), Film(c.Media with { Path = t.File, Start = 0, Duration = t.To }))), Tr("Po"));
        ContentDialog? dialog = null;
        var others = Look.Row([Look.Small(Tr("Inny sposób:")), .. new[] { Filling.Past, Filling.Patch, Filling.Drawn }.Where(w => w != t.Erase.Way).Select(w => Look.Key(w == Filling.Past ? Tr("Tło") : w == Filling.Patch ? Tr("Łatka") : Tr("Dorysuj"), () => { next = w; dialog!.Hide(); }, w == Filling.Drawn && !paintModel.Ready ? Tr("Wymaga pobrania modelu, w zakładce Ujęcie.") : null, w != Filling.Drawn || paintModel.Ready))]);
        dialog = new() { PrimaryButtonText = Tr("Usuń obiekt"), CloseButtonText = Tr("Wróć"), DefaultButton = ContentDialogButton.Close, Content = new StackPanel { Width = 708, Spacing = 10, Children = { view, Tray(words), others } } };
        dialog.Resources["ContentDialogMaxWidth"] = 780.0;
        // Without the model the panel below has to say where to get it.
        if (!t.Verdict.Good && !paintModel.Ready) modelLine = true;
        var yes = await Ask(dialog) == ContentDialogResult.Primary;
        if (!gone) ShowInspector();
        return (yes, next);
    }

    // MARK: the models

    /// Says what is fetched and from where, and then how far it is. It keeps itself up to date, also in a dialog.
    UIElement ModelLine(AiModel model, string about)
    {
        var box = new StackPanel { Spacing = 6 };
        CancellationTokenSource? shown = null;
        var bar = new ProgressBar { Maximum = 1 };
        AutomationProperties.SetName(bar, Tr("Postęp pobierania modelu"));
        var line = Look.Small("");
        void Draw()
        {
            shown = model.Fetching;
            box.Children.Clear();
            box.Children.Add(new TextBlock { Text = about, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, FontSize = 12, TextWrapping = TextWrapping.Wrap });
            box.Children.Add(Look.Small(Tr($"Potrzebny jest model {model.Title}, {Size(model.Bytes)}, licencja {model.License}, z {model.Host}. Potem działa na tym komputerze bez internetu.")));
            if (shown is { } stop)
            {
                box.Children.Add(bar);
                box.Children.Add(AiPanel.Ends(line = Look.Small(""), Look.Key(Tr("Przerwij"), stop.Cancel)));
            }
            else box.Children.Add(Look.Row(Look.Key(Tr("Pobierz model"), () => FetchModel(model)), AiPanel.Site(Tr("Strona modelu"), new(model.Page))));
        }
        Draw();
        var clock = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(200) };
        clock.Tick += (_, _) => { if (shown != model.Fetching) Draw(); (bar.Value, line.Text) = (model.Part, $"{model.Part * 100:0}%"); };
        box.Loaded += (_, _) => clock.Start();
        box.Unloaded += (_, _) => clock.Stop();
        return Tray(box);
    }
    async void FetchModel(AiModel model)
    {
        if (model.Fetching != null) return;
        var stop = model.Fetching = new();
        model.Part = 0;
        try
        {
            await Task.Run(() => model.Get(v => model.Part = (float)v, stop.Token));
            AskAgain();
            if (!gone)
            {
                Note(Tr("Model AI jest gotowy."));
                // The person that was missing in the preview appears.
                if (model == peopleModel && player is { Playing: false } && Source == null) player.Load(montage, Position);
            }
        }
        catch (OperationCanceledException) { if (!gone) Note(Tr("Przerwano pobieranie modelu.")); }
        catch (Exception e) when (e is Failure or IOException or UnauthorizedAccessException) { if (!gone) Tell(e is Failure ? e.Message : Tr("Nie udało się zapisać modelu na dysku."), InfoBarSeverity.Warning); }
        model.Fetching = null;
        if (!gone) ShowInspector();
    }
    static string PeopleAbout => Tr("Do znalezienia osoby potrzebny jest model AI.");
    /// Asks for the model at the first use. True when it is there.
    async Task<bool> People()
    {
        if (peopleModel.Ready) return true;
        ContentDialog dialog = new() { Title = Tr("Znajdowanie osób"), CloseButtonText = Tr("Zamknij"), Content = ModelLine(peopleModel, PeopleAbout) };
        var clock = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(200) };
        clock.Tick += (_, _) => { if (peopleModel.Ready) dialog.Hide(); };
        clock.Start();
        await Ask(dialog);
        clock.Stop();
        return !gone && peopleModel.Ready;
    }
}
