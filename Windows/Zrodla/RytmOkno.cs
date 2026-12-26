using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using System.Diagnostics;
using System.Runtime.InteropServices;
using NAudio.CoreAudioApi;
using NAudio.Wave;
using Windows.System;
using Zmora.Rdzen;

namespace Zmora;

/// Rhythm: beats on the axis, tapping, listening, the metronome and cuts to the beat. In the order of TaktOkno and PosluchajOkno.swift.
public sealed partial class Okno
{
    bool beatsOn;
    readonly Dictionary<string, Beats.Found> beats = [];    // of whole files, by their path
    readonly HashSet<string> measuring = [];
    Flyout? rhythm;
    StackPanel? rhythmPanel;

    // MARK: beats on the axis

    void BeatsPressed(object sender, RoutedEventArgs e) => ShowBeats(BeatsSwitch.IsChecked == true);
    void ShowBeats(bool on)
    {
        beatsOn = on;
        if (on) MeasureBeats();
        ShowRhythm();
        DrawAxis();
    }
    void MeasureBeats()
    {
        foreach (var m in montage.Layers.Where(montage.IsMusic).Select(l => l.Clip.Media).Where(m => !m.Missing).DistinctBy(m => m.Path).ToList())
        {
            if (beats.ContainsKey(m.Path) || !measuring.Add(m.Path)) continue;
            _ = Measure(m);
        }
        async Task Measure(Media m)
        {
            try
            {
                var f = await Task.Run(() => Beats.Whole(new(m, new())));
                beats[m.Path] = f;
                if (f.Reason != null) Note(Tr("Nie wykryto równego rytmu: ") + m.Name);
            }
            catch (Exception e) when (e is Failure or IOException or UnauthorizedAccessException)
            {
                // Not tried again and again.
                beats[m.Path] = new("nie zmierzono");
                Note(Tr("Nie zmierzono rytmu. ") + e.Message);
            }
            measuring.Remove(m.Path);
            if (closing) return;
            ShowRhythm();
            DrawAxis();
        }
    }

    /// The switch, the small wheel and the panel, after any change.
    void ShowRhythm()
    {
        BeatsSwitch.Visibility = montage.Taps.Count > 0 || montage.Metro != null || montage.Layers.Any(montage.IsMusic) ? Visibility.Visible : Visibility.Collapsed;
        BeatsSwitch.IsChecked = beatsOn;
        BeatsWork.IsActive = measuring.Count > 0;
        BeatsWork.Visibility = measuring.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        if (rhythm?.IsOpen == true) FillRhythm();
    }

    /// Lines of beats: tapped ones and the metronome over the clips, measured ones over their music.
    void DrawBeats()
    {
        if (!beatsOn) return;
        void Lines(IEnumerable<Mark> all, double y, double high, double weak, double thin, double thick)
        {
            GeometryGroup light = new(), strong = new();
            var last = -10.0;
            foreach (var m in all)
            {
                var x = m.T * unit;
                // Weak beats give way when there is no room.
                if (!m.Strong && x - last < 4) continue;
                last = x;
                (m.Strong ? strong : light).Children.Add(new LineGeometry { StartPoint = new(x, m.Strong ? y : y + high * weak), EndPoint = new(x, y + high) });
            }
            foreach (var (g, wide, clear) in new[] { (light, 1.0, thin), (strong, weak > 0.57 ? 1.5 : 2, thick) }) Seams.Children.Add(new Microsoft.UI.Xaml.Shapes.Path { Data = g, Stroke = Look.Brush("Head"), StrokeThickness = wide, Opacity = clear });
        }
        Lines(montage.Rhythm, RulerHigh, Math.Max(1, mainY + tall - RulerHigh), 0.6, 0.45, 0.8);
        foreach (var l in montage.Layers.Where(montage.IsMusic))
            if (beats.TryGetValue(l.Clip.Media.Path, out var f) && (montage.Visible(l) ?? (montage.Clips.Count == 0 ? (l.At, l.Clip) : null)) is var (at, c))
                Lines(Montage.Beating(c, f).Select(m => m with { T = at + m.T }), RowY(true, under[l.Id]) + 1, Low - 2, 0.55, 0.5, 0.95);
    }

    /// Moments of a clip on which an effect should fall, in its own time.
    List<double> BeatsIn(double from, double to)
    {
        var own = montage.Rhythm.Select(m => m.T).ToList();
        return Trick.Calmed((own.Count > 0 ? own : montage.Held(beats)).Where(t => t >= from && t < to).Select(t => t - from));
    }

    // MARK: tapping

    /// Nothing changes in the montage until tapping ends, and then it is one step of history.
    sealed class Tapping
    {
        public readonly List<Tap> Taps = [];
        public int Count = 3;               // seconds to the start, zero when running
        public Clip? Song;                  // tapped to without a film
        public Glosnik? Ear;
        public readonly Stopwatch Clock = new();
        public bool Film;
        public readonly Border Shade = new() { Background = new SolidColorBrush(Windows.UI.Color.FromArgb(115, 0, 0, 0)) };
        public readonly TextBlock Number = new() { FontSize = 96, FontWeight = Microsoft.UI.Text.FontWeights.Bold, Foreground = Look.Brush("Head"), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        public readonly Ellipse Light = new() { Width = 40, Height = 40, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        public readonly TextBlock Words = new() { FontSize = 13 };
        public required Grid Over;
        public int Flashes;
    }
    Tapping? tapping;

    void BeginTapping()
    {
        if (player == null || tapping != null || grab != null) return;
        rhythm?.Hide();
        CloseSource();
        StopSong();
        player.Pause();
        var film = montage.Clips.Count > 0;
        if (film && Position >= montage.Length - 0.5) Go(0);
        beatsOn = true;
        var song = film ? null : montage.Song()?.Clip ?? montage.Music.Select(m => new Clip(m, new())).FirstOrDefault();
        if (song?.Media.Missing == true) song = null;
        var over = new Grid { IsHitTestVisible = false };
        var t = tapping = new() { Film = film, Song = song, Over = over };
        AiPanel.Fill(over, t.Shade, t.Number, t.Light, new Border { Background = new SolidColorBrush(Windows.UI.Color.FromArgb(184, 0, 0, 0)), CornerRadius = new(16), Padding = new(14, 7, 14, 8), Margin = new(14), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Bottom, Child = t.Words });
        Stage.Children.Add(over);
        // Keys must come here and not to the button just pressed.
        PlayButton.Focus(FocusState.Programmatic);
        ShowTapping();
        ShowRhythm();
        _ = Start();
        async Task Start()
        {
            for (; t.Count > 0; t.Count--) { ShowTapping(); await Task.Delay(700); if (tapping != t) return; }
            ShowTapping();
            if (t.Film)
            {
                if (skimming) { skimming = false; player.Seek(needle); }
                player.Play();
            }
            else if (t.Song is { } s)
                try { t.Ear = new(new([new(s.Media, new()) { Start = s.Start }]), 0); }
                catch (Exception e) when (e is Failure or COMException) { EndTapping(); Tell(Tr("Nie można odtworzyć dźwięku. ") + e.Message, InfoBarSeverity.Error); }
            else t.Clock.Start();
        }
    }

    void ShowTapping()
    {
        if (tapping is not { } t) return;
        var waits = t.Count > 0;
        t.Shade.Visibility = t.Number.Visibility = waits ? Visibility.Visible : Visibility.Collapsed;
        t.Light.Visibility = waits ? Visibility.Collapsed : Visibility.Visible;
        t.Light.Fill = new SolidColorBrush(Windows.UI.Color.FromArgb(46, 255, 255, 255));
        (t.Light.Width, t.Light.Height) = (40, 40);
        t.Number.Text = $"{t.Count}";
        t.Words.Text = waits ? Tr("Zaraz zacznie grać. Stukaj w rytm.") : Tr($"J  uderzenie     K  mocne uderzenie     Spacja  koniec     •     {t.Taps.Count}");
    }

    /// Keys while tapping. Other ones wait until it ends.
    // shortcut: the moment is taken when the key arrives here, a few ms after it was pressed. Use the time of the input event if tapped beats come out late.
    bool TapKey(VirtualKey k, bool again)
    {
        if (tapping is not { } t) return false;
        if (k is VirtualKey.Space or VirtualKey.Escape) EndTapping();
        else if (k is VirtualKey.J or VirtualKey.K && !again) Beat(t, k == VirtualKey.K);
        return true;
    }
    void Beat(Tapping t, bool strong)
    {
        double? now = t.Count > 0 ? null : t.Film ? player!.Playing ? player.Position : null : t.Song is { } s ? s.Start + t.Ear?.Time : t.Clock.Elapsed.TotalSeconds;
        if (now is not { } at || t.Taps.Count > 0 && Math.Abs(t.Taps[^1].T - at) < 0.09) return;
        t.Taps.Add(new(Math.Max(0, at), strong, t.Song?.Media.Path));
        ShowTapping();
        t.Light.Fill = Look.Brush(strong ? "Copper" : "Head");
        if (strong) (t.Light.Width, t.Light.Height) = (58, 58);
        var mine = ++t.Flashes;
        _ = Fade();
        async Task Fade() { await Task.Delay(120); if (tapping == t && t.Flashes == mine) ShowTapping(); }
    }
    /// The film or the song has come to its end.
    void CheckTapping()
    {
        if (tapping is { Count: 0 } t && (t.Film ? !player!.Playing : t.Ear is { } ear && t.Song is { } s && s.Start + ear.Time > s.Media.Duration)) EndTapping();
    }
    void EndTapping()
    {
        if (tapping is not { } t) return;
        tapping = null;
        t.Ear?.Dispose();
        Stage.Children.Remove(t.Over);
        player?.Pause();
        if (closing) return;
        if (t.Taps.Count == 0) { Note(Tr("Nie wystukano żadnego uderzenia.")); return; }
        Edit(t.Taps.Aggregate(montage, (m, x) => m.Tap(x)));
        Note(Tr($"Wystukano uderzeń: {t.Taps.Count}. Krawędzie ujęć przyciągają się do nich."));
    }

    // MARK: listening

    enum Hearing { Idle, On, Measuring }
    Hearing hearing;
    WasapiCapture? microphone;
    readonly List<float> heard = [];
    string? heardProblem, heardNews;
    TextBlock? heardLong;
    Border? heardLevel;
    Button? heardStop;
    static readonly WaveFormat Plain = WaveFormat.CreateIeeeFloatWaveFormat((int)Beats.Hz, 1);

    void Listen()
    {
        if (hearing != Hearing.Idle || player == null) return;
        player.Pause();
        StopSong();
        (heardProblem, heardNews) = (null, null);
        heard.Clear();
        try
        {
            // Windows gives the sound of any microphone as the measuring needs it: one channel at 22050 Hz.
            microphone = new() { WaveFormat = Plain };
            microphone.DataAvailable += (_, e) => { lock (heard) heard.AddRange(MemoryMarshal.Cast<byte, float>(e.Buffer.AsSpan(0, e.BytesRecorded))); };
            microphone.StartRecording();
            hearing = Hearing.On;
        }
        catch (Exception e) when (e is COMException or UnauthorizedAccessException or InvalidOperationException)
        {
            StopListening();
            heardProblem = e is UnauthorizedAccessException || e.HResult == unchecked((int)0x80070005) ? Tr("Brak zgody na mikrofon. Włączysz ją w Ustawieniach Windows → Prywatność i zabezpieczenia → Mikrofon, dla aplikacji klasycznych.") : Tr("Nie znaleziono mikrofonu.");
        }
        FillRhythm();
    }
    /// Also when the panel closes: the microphone never stays on.
    void StopListening()
    {
        var old = microphone;
        (microphone, hearing) = (null, Hearing.Idle);
        try { old?.Dispose(); } catch (COMException) { }
    }
    /// Told by the clock of the window.
    void CheckListening()
    {
        if (hearing != Hearing.On) return;
        double length, sum = 0;
        lock (heard)
        {
            length = heard.Count / Beats.Hz;
            var n = Math.Min(heard.Count, (int)(Beats.Hz * 0.05));
            for (var i = heard.Count - n; i < heard.Count; i++) sum += heard[i] * heard[i];
            sum /= Math.Max(1, n);
        }
        if (heardLong != null) heardLong.Text = $"{(int)length} s";
        if (heardLevel?.Parent is FrameworkElement whole) heardLevel.Width = Math.Max(4, whole.ActualWidth * Math.Clamp(1 + 10 * Math.Log10(sum + 1e-9) / 50, 0, 1));
        if (heardStop is { IsEnabled: false } && length >= Heard.Least) FillRhythm();
        if (length >= Heard.Most) _ = Hear();
    }
    async Task Hear()
    {
        if (hearing != Hearing.On) return;
        StopListening();
        hearing = Hearing.Measuring;
        FillRhythm();
        float[] sound;
        lock (heard) { sound = [.. heard]; heard.Clear(); }
        Heard? h = null;
        try { h = await Task.Run(() => Heard.Read(sound)); }
        catch (Failure e) { heardProblem = e.Message; }
        // The panel was closed in the meantime.
        if (hearing != Hearing.Measuring || closing) return;
        hearing = Hearing.Idle;
        if (h != null) TakeHeard(h);
        FillRhythm();
    }
    void TakeHeard(Heard h)
    {
        var next = montage.Hear(h, montage.Clips.Count > 0 ? Position : 0, out var n);
        if (n == 0) { heardProblem = Tr("Nie słychać równego rytmu. Przysuń telefon, pogłośnij muzykę albo wystukaj rytm."); return; }
        beatsOn = true;
        Edit(next);
        heardNews = Tr($"Tempo {h.Bpm:0.0}, uderzeń na osi: {n}. ") + (h.Began == null ? Tr("Pierwsze mocne uderzenie leży pod głowicą.") : Tr("Początek utworu leży pod głowicą.")) + (h.Sure < 0.5 ? Tr(" Pomiar jest niepewny, sprawdź kreski ze słuchu.") : "");
        if (montage.Clips.Count > 0) SuggestCuts(null);
    }

    // MARK: cuts to the rhythm

    Guid? cutsOffer;
    CutPace? cutsPace;
    string? cutsProblem;

    void SuggestCuts(CutPace? want)
    {
        var pulse = montage.Pulse(beats);
        (cutsProblem, cutsPace) = (null, want ?? montage.PaceFor(pulse));
        try
        {
            var p = montage.ToRhythm(pulse, cutsPace.Value);
            cutsOffer = p.Id;
            ((IAssistantHost)this).Receive(p);
        }
        catch (Failure e)
        {
            if (cutsOffer is { } old) Decide(old, false);
            (cutsOffer, cutsProblem) = (null, e.Message);
        }
        FillRhythm();
    }

    // MARK: the panel

    void OpenRhythm(object sender, RoutedEventArgs e)
    {
        if (rhythm == null)
        {
            rhythmPanel = new() { Spacing = 10, Width = 330 };
            var face = new Microsoft.UI.Xaml.Style(typeof(FlyoutPresenter));
            foreach (var (what, value) in new (DependencyProperty, object)[] { (Control.BackgroundProperty, Look.Brush("Ground")), (Control.PaddingProperty, new Thickness(16)), (FrameworkElement.MaxWidthProperty, 400.0) }) face.Setters.Add(new Setter(what, value));
            rhythm = new() { Content = rhythmPanel, FlyoutPresenterStyle = face, Placement = FlyoutPlacementMode.Top };
            rhythm.Closed += (_, _) => { StopListening(); (heardProblem, heardNews, cutsProblem) = (null, null, null); };
        }
        FillRhythm();
        rhythm.ShowAt(RhythmButton);
    }

    void FillRhythm()
    {
        if (rhythmPanel is not { } p) return;
        p.Children.Clear();
        void Add(params UIElement[] all) => AiPanel.Fill(p, all);
        TextBlock Bright(string text) { var t = Look.Small(text); t.Foreground = Look.Brush("Copper"); return t; }
        var taps = montage.Taps;
        Add(Look.Heading(Tr("Rytm")), Look.Small(Tr("Nie masz pliku z muzyką, bo dodasz ją w Instagramie? Puść utwór na telefonie i wystukaj jego rytm. Cięcia dopasujesz do stuknięć.")),
            Look.Row(AiPanel.Copper(Tr("Stukaj rytm"), BeginTapping), Look.Key(Tr("Wyrównaj do tempa"), EvenTaps, enabled: taps.Count >= 4), Look.Key(Tr("Usuń"), () => Try(m => (m with { Taps = [] }, Position)), enabled: taps.Count > 0)),
            Look.Small(taps.Count == 0 ? Tr("J to uderzenie, K to mocne uderzenie, na przykład początek taktu.") : Tr($"Wystukane uderzenia: {taps.Count}, w tym mocne: {taps.Count(t => t.Strong)}")), Look.Rule());

        (heardLong, heardLevel, heardStop) = (null, null, null);
        switch (hearing)
        {
            case Hearing.Idle:
                var listen = new Button { Style = Look.Style("Key"), Content = Look.Row(new FontIcon { Glyph = "\uE720", FontSize = 12 }, new TextBlock { Text = Tr("Posłuchaj") }) };
                AutomationProperties.SetName(listen, Tr("Posłuchaj"));
                listen.Click += (_, _) => Listen();
                Add(heardNews != null && montage.Clips.Count > 0 ? Look.Row(listen, Look.Key(Tr("Poproś AI o dopasowanie"), AskForCuts)) : Look.Row(listen),
                    Look.Small(Tr("Ustaw głowicę tam, gdzie ma się zacząć utwór. Kliknij „Posłuchaj”, a potem puść muzykę blisko mikrofonu na 20–30 sekund. Zmora zaznaczy uderzenia i zaproponuje cięcia. Nagranie zaraz znika.")));
                break;
            case Hearing.On:
                bool enough;
                lock (heard) enough = heard.Count >= Heard.Least * Beats.Hz;
                heardStop = AiPanel.Copper(Tr("Zakończ i zmierz"), () => _ = Hear(), enough);
                heardLong = Look.Small("");
                heardLong.VerticalAlignment = VerticalAlignment.Center;
                heardLevel = new() { Background = Look.Brush("Copper"), CornerRadius = new(3), HorizontalAlignment = HorizontalAlignment.Left, Width = 4 };
                Add(Look.Row(heardStop, Look.Key(Tr("Anuluj"), () => { StopListening(); FillRhythm(); }), heardLong),
                    new Grid { Height = 6, CornerRadius = new(3), Background = new SolidColorBrush(Microsoft.UI.Colors.Black), Children = { heardLevel } },
                    Bright(enough ? Tr("Słucham… Im dłużej, tym pewniejszy pomiar.") : Tr("Słucham… Puść teraz muzykę.")));
                break;
            default: Add(Look.Row(new ProgressRing { Width = 16, Height = 16 }, Look.Small(Tr("Mierzę rytm…")))); break;
        }
        if (heardProblem != null) Add(AiPanel.Warn(heardProblem));
        if (heardNews != null) Add(Bright(heardNews));

        if (montage.Clips.Count > 0 && montage.Pulse(beats).Count > 0)
        {
            var ready = Offered is { } o && o.Id == cutsOffer ? o : null;
            var paces = new Segments([Tr("Końce"), Tr("Spokojnie"), Tr("Równo"), Tr("Szybko")], ready == null ? -1 : (int)cutsPace!, k => SuggestCuts((CutPace)k));
            ToolTipService.SetToolTip(paces, Tr("Końce: ujęcia zostają, a ich końce trafiają na uderzenia. Pozostałe skracają też długie ujęcia w środku."));
            Add(Look.Rule(), Look.Heading(Tr("Cięcia do rytmu")), paces);
            if (ready != null)
                Add(Bright(Tr($"Propozycja: ujęć {ready.Base.Clips.Count} → {ready.Result.Clips.Count}, film {Clock(ready.Base.Length)} → {Clock(ready.Result.Length)}.")),
                    Look.Row(AiPanel.Copper(Tr("Zastosuj"), () => Decide(ready.Id, true), Picked != null), Look.Key(Tr("Obejrzyj…"), () => { rhythm?.Hide(); ProposalPressed(this, new()); }), Look.Key(Tr("Odrzuć"), () => Decide(ready.Id, false))));
            else if (cutsProblem == null) Add(Look.Small(Tr("Wybierz tempo cięć, a Zmora pokaże propozycję. Nic się nie zmieni, dopóki jej nie zastosujesz.")));
            if (cutsProblem != null) Add(AiPanel.Warn(cutsProblem));
        }

        Add(Look.Rule(), Look.Switch(Tr("Metronom"), montage.Metro != null, on => Tick(on ? new(From: Math.Min(3600, Position)) : null), Tr("Równe tempo od miejsca głowicy. Klikanie słychać tylko w podglądzie.")));
        if (montage.Metro is { } m)
        {
            Add(Look.Knobs(3, new Dial { Title = Tr("Tempo"), Value = m.Bpm, Low = 40, High = 240, Standard = 120, Format = v => $"{v:0.0}", Commit = v => Tick(m with { Bpm = Math.Round(v, 1) }) },
                    new Dial { Title = Tr("Takt"), Value = m.Bar, Low = 1, High = 12, Standard = 4, Format = v => $"{Math.Round(v)}", Commit = v => Tick(m with { Bar = (int)Math.Round(v) }) }),
                Look.Row(Look.Key(Tr("Zacznij od głowicy"), () => Tick(m with { From = Math.Min(3600, Position) }), enabled: Math.Abs(m.From - Position) >= 0.001), Look.Switch(Tr("Klikanie"), m.Click, on => Tick(m with { Click = on }))));
        }
        if (montage.SongStart is { } s) Add(Look.Rule(), Bright(Tr($"W Instagramie ustaw początek utworu na {Minutes(s)}.")));
    }
    static string Minutes(double t) => TimeSpan.FromSeconds(t).ToString(@"m\:ss\.f").Replace('.', ',');

    void Tick(Metro? m)
    {
        if (m != null) beatsOn = true;
        Try(x => (x with { Metro = m }, Position));
    }
    void EvenTaps()
    {
        var next = montage.EvenTaps(out var bpm);
        if (bpm == null) { Note(Tr("Stukanie jest zbyt nierówne, żeby znaleźć tempo.")); return; }
        Edit(next);
        Note(Tr($"Wyrównano do tempa {bpm:0.0} uderzeń na minutę."));
    }
    /// Puts a request into the chat. The user reads it and sends it.
    void AskForCuts()
    {
        rhythm?.Hide();
        Talk.Suggest(Tr("Dopasuj cięcia do uderzeń zaznaczonych na osi, najważniejsze zmiany ujęć na mocnych."));
        ProposalPressed(this, new());
    }

    // MARK: a song as long as the film

    bool fitting;
    async void FitSong(Guid id)
    {
        if (fitting) return;
        var before = montage;
        fitting = true;
        try
        {
            var ask = montage.Refitting(id);
            player?.Pause();
            Note(Tr("Dopasowuję muzykę do filmu…"));
            var plan = await Task.Run(ask.Find);
            if (montage != before || closing) { Note(Tr("Muzyka została bez zmian.")); return; }
            var next = montage.Fit(id, plan, out var first);
            (layer, title) = (first, null);
            Edit(next);
            Note(plan.Pieces.Count == 1 ? Tr("Muzyka już pasuje do długości filmu.") : Tr($"Muzyka dopasowana, miejsc połączenia: {plan.Pieces.Count - 1}. Posłuchaj ich."));
        }
        catch (Exception e) when (e is Failure or IOException or UnauthorizedAccessException) { Tell(e.Message, InfoBarSeverity.Informational); Note(Tr("Muzyka została bez zmian.")); }
        finally { fitting = false; }
    }
}
