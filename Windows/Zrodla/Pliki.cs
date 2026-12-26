using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Shapes;
using Zmora.Rdzen;

namespace Zmora;

/// Files made in the background: missing frames of slow motion and steadied clips for the preview. As PlynnieOkno.swift and SpokojneOkno.swift.
public sealed partial class Okno
{
    sealed class Making(Need need, int left)
    {
        public readonly Need Need = need;
        public readonly int Left = left;
        public readonly CancellationTokenSource Stop = new();
        public volatile float Part;
        public volatile bool Rest;
        public readonly DateTime Began = DateTime.UtcNow;
    }
    Making? making;
    string? makeProblem;
    readonly HashSet<string> givenUp = [];      // files that failed or were broken off, until the user asks again
    Montage? madeFor;                           // the montage whose needs are known, and since when it has not changed
    long madeSince;
    bool sought, ripe;                          // its needs have been looked up; something new waits to be shown
    List<Guid> rendering = [];                  // clips that wait for a steadied file
    (Rectangle Fill, double Width)? calmLine;

    List<Need> Lacking()
    {
        var calm = Quiet.All(montage).Where(n => n.Find() == null && !givenUp.Contains(n.Target)).OrderBy(n => n.Clip.Id != montage.Clips.ElementAtOrDefault(chosen)?.Id).ToList();
        rendering = [.. calm.Select(n => n.Clip.Id)];
        return [.. Podklad.Missing(montage).Where(n => !givenUp.Contains(n.Target)), .. calm];
    }

    /// Called many times a second. The preview works on ordinary files until better ones are ready.
    void CheckFiles()
    {
        CheckCopies();
        var now = Environment.TickCount64;
        if (!ReferenceEquals(montage, madeFor))
        {
            (madeFor, madeSince, sought) = (montage, now, false);
            if (making is { } old && Podklad.Missing(montage).Concat(Quiet.All(montage)).All(n => n.Target != old.Need.Target)) old.Stop.Cancel();
        }
        var busy = export != null || grab != null || player!.Playing;
        if (making is { } m)
        {
            m.Rest = m.Need is Quiet && busy || m.Need is Erased && player!.Playing;
            // The export makes missing frames by itself.
            if (export != null && m.Need is not Quiet) m.Stop.Cancel();
            if (calmLine is { } line && m.Need is Quiet) line.Fill.Width = Math.Max(2, line.Width * m.Part);
        }
        else if (!sought && export == null && desk?.Stop == null && now - madeSince > 900)
        {
            sought = true;
            if (Lacking() is [var first, ..] all) Make(first, all.Count);
            DrawSeams();
        }
        if (ripe && !busy && Source == null) { ripe = false; player!.Load(montage, Position); }
        var text = making is { Need: Quiet } c
            ? c.Rest && player!.Playing ? Tr("Renderowanie czeka, aż zatrzymasz film") : Tr($"Renderuję podgląd  •  {c.Part * 100:0}%") + (c.Left > 1 ? Tr($"  •  w kolejce {c.Left - 1}") : "")
            : Quiet.On && calmProblem != null ? Tr("Nie udało się przygotować płynnego podglądu") : "";
        if (Files.Text != text) (Files.Text, Files.Foreground) = (text, Look.Brush(making == null ? "Warn" : "Copper"));
    }
    string? calmProblem;

    async void Make(Need need, int left)
    {
        var mine = making = new(need, left);
        var stop = mine.Stop.Token;
        if (need is Quiet) calmProblem = null; else makeProblem = null;
        ShowMaking();
        try
        {
            await Task.Run(() => need.Make(stop, v => mine.Part = (float)v, () => { while (mine.Rest) { stop.ThrowIfCancellationRequested(); Thread.Sleep(100); } }));
            ripe = true;
            if (need is Quiet) { var keep = Quiet.All(montage).Select(n => n.Target).ToList(); await Task.Run(() => Quiet.Tidy(need.Media, keep)); }
        }
        catch (OperationCanceledException) { }
        catch (Exception e)
        {
            givenUp.Add(need.Target);
            if (need is not Quiet) (makeProblem, eraseFailed) = (e.Message, need is Erased);
            else { calmProblem = e.Message; ToolTipService.SetToolTip(Files, e.Message); }
        }
        making = null;
        sought = false;
        if (gone) return;
        ShowMaking();
        DrawSeams();
    }
    void ShowMaking() { if (tab == Tab.Clip && Target is { } c && (c.Smooth || c.Erased.Count > 0) && pointing == null) ShowInspector(); }

    /// Thin lines over clips whose steadied files are not ready yet.
    void DrawCalm(Action<UIElement, double, double> put)
    {
        calmLine = null;
        if (!Quiet.On) return;
        foreach (var id in rendering)
        {
            if (!blocks.TryGetValue(id, out var b)) continue;
            double x = Canvas.GetLeft(b.Frame), y = Canvas.GetTop(b.Frame), w = b.Frame.Width;
            Rectangle Line(string colour, double wide, double visible) => new() { Width = wide, Height = 4, Fill = Look.Brush(colour), Opacity = visible, IsHitTestVisible = false };
            put(Line("Dark", w, 1), x, y);
            put(Line("Copper", w, 0.35), x, y);
            if (making?.Need is not Quiet q || q.Clip.Id != id) continue;
            var fill = Line("Copper", Math.Max(2, w * making.Part), 1);
            AutomationProperties.SetName(fill, Tr("To ujęcie renderuje się do płynnego podglądu"));
            put(fill, x, y);
            calmLine = (fill, w);
        }
    }

    void ShowSmooth(Clip c)
    {
        var id = c.Id;
        Add(Look.Switch(Tr("Płynne zwolnienie"), c.Smooth, on => { givenUp.Clear(); makeProblem = null; Alter(id, x => x with { Smooth = on }); }, Tr("Zmora dorabia klatki, których brakuje w zwolnieniu. Liczy je Twój komputer, bez internetu.")));
        var few = Dense.Count(c, montage.Fps) > 1;
        if (!c.Smooth) { if (few && c.Slowest < 0.99) Add(Look.Small(Tr("W tym zwolnieniu klatki się powtarzają. Płynne zwolnienie dorobi brakujące."))); return; }
        if (!few) { Add(Look.Small(Tr("Przy tej prędkości nagranie ma dość klatek, więc nic nie trzeba dorabiać."))); return; }
        if (making is { Need: Dense } m)
        {
            var bar = new ProgressBar { Maximum = 1, Value = m.Part };
            AutomationProperties.SetName(bar, Tr("Postęp dorabiania klatek"));
            string Line() => Tr($"Dorabiam klatki  •  {m.Part * 100:0}%") + (m.Left > 1 ? Tr($"  •  w kolejce {m.Left - 1}") : "");
            var line = Look.Small(Line());
            Add(bar, line, Look.Row(Look.Key(Tr("Przerwij"), () => { givenUp.Add(m.Need.Target); (makeProblem, eraseFailed) = (Tr("Przerwano dorabianie klatek."), false); m.Stop.Cancel(); })));
            var clock = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(200) };
            clock.Tick += (_, _) => (bar.Value, line.Text) = (m.Part, Line());
            line.Loaded += (_, _) => clock.Start();
            line.Unloaded += (_, _) => clock.Stop();
        }
        else if (makeProblem != null && !eraseFailed) Add(Warned(makeProblem), Look.Row(Look.Key(Tr("Spróbuj ponownie"), () => { givenUp.Clear(); makeProblem = null; sought = false; ShowInspector(); })));
        else Add(Look.Small(Tr("Szprychy, śmigła i gałęzie tuż przy kamerze mogą falować. Obejrzyj wynik.")));
    }

    void ShowCalm(StackPanel to)
    {
        to.Children.Add(Look.Switch(Tr("Renderuj do płynnego podglądu"), Quiet.On, on =>
        {
            (Quiet.On, notes["spokojne"], calmProblem) = (on, on ? "1" : null, null);
            if (!on) { if (making?.Need is Quiet) making.Stop.Cancel(); rendering = []; ripe = true; DrawSeams(); }
            givenUp.Clear();
            sought = false;
        }));
        to.Children.Add(Look.Small(Tr("Włącz, gdy podgląd mimo wszystko się zacina. Nad ujęciem pojawi się kreska, a na dole okna procent. Dotyczy wszystkich ujęć z żyroskopem.")));
    }

    // MARK: pointing the frame at people

    bool seeking;

    /// Looks for a person in clips, one after another, and changes them all in one step.
    async void Aim(IEnumerable<Clip> clips, Func<Montage, Clip, (double X, double Y), Clip> set, Func<int, int, string> told)
    {
        if (seeking || player == null || !await People() || seeking) return;
        player.Pause();
        seeking = true;
        var before = montage;
        var (next, seen, found) = (before, 0, 0);
        try
        {
            foreach (var c in clips.Where(c => c.Media is { HasPicture: true, Missing: false }).ToList())
            {
                Note(Tr($"Szukam osób: {++seen}"));
                if (await Task.Run(() => Tracker.Middle(c)) is not { } at) continue;
                found++;
                next = next.Change(c.Id, x => set(before, x, at));
            }
            if (gone) return;
            if (montage != before) { Note(Tr("Montaż się zmienił, więc nic nie ustawiono.")); return; }
            if (next != before) Try(_ => (next, Position));
            Note(found == 0 ? Tr("Nie znaleziono osoby.") : told(found, seen));
        }
        catch (Exception e) when (e is Failure or SharpGen.Runtime.SharpGenException) { if (!gone) Tell(e is Failure ? e.Message : Tr("Nie udało się poszukać osoby."), InfoBarSeverity.Warning); }
        finally { seeking = false; }
    }
    void FrameOn(IEnumerable<Clip> clips) => Aim(clips, (m, c, at) => m.SlotOf(c.Id) is var s ? c.With(s, c.Frame(s).Centred(at.X, at.Y, c.Media.Width, c.Media.Height, s.Rect.Width, s.Rect.Height)) : c, (found, seen) => Tr($"Ustawiono kadr, ujęć: {found} z {seen}"));
}
