using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Zmora.Rdzen;

namespace Zmora;

/// A small player of two montages: before and after. It has its own card device, so the main preview keeps its place.
sealed partial class CompareView : UserControl, IDisposable
{
    readonly SwapChainPanel screen = new();
    readonly Grid stage = new() { Height = 398, Background = new SolidColorBrush(Microsoft.UI.Colors.Black) };
    readonly TextBlock now = new() { Style = Look.Style("Number"), Foreground = Look.Brush("Copper") }, whole = new() { Style = Look.Style("Number") };
    readonly Slider place = new() { Maximum = 1, StepFrequency = 0.0005, IsThumbToolTipEnabled = false };
    readonly Button play;
    readonly FontIcon icon = new() { Glyph = "\uE768", FontSize = 13 };
    readonly ContentPresenter sides = new() { Width = 160, IsHitTestVisible = false };
    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(50) };
    readonly string later;
    Odtwarzacz? player;
    (Montage Before, Montage After) films = (Montage.Empty, Montage.Empty);
    bool after = true, filling, gone;
    Montage Film => after ? films.After : films.Before;

    public CompareView(Func<Task<(Montage, Montage)>> load, string later)
    {
        this.later = later;
        play = new Button { Content = icon, IsEnabled = false };
        AutomationProperties.SetName(play, Tr("Odtwórz"));
        AutomationProperties.SetName(place, Tr("Miejsce w filmie"));
        play.Click += (_, _) => { if (player!.Playing) player.Pause(); else { if (player.Position >= Film.Length - 0.1) player.Seek(0); player.Play(); } };
        place.IsEnabled = false;
        place.ValueChanged += (_, e) => { if (!filling && player != null) { player.Pause(); player.Seek(e.NewValue * Film.Length); } };
        stage.Children.Add(screen);
        stage.SizeChanged += (_, _) => Fit();
        screen.CompositionScaleChanged += (_, _) => Fit();
        var row = new Grid { ColumnSpacing = 10 };
        foreach (var (e, k) in new (FrameworkElement, int)[] { (play, 0), (now, 1), (place, 2), (whole, 3), (sides, 4) })
        {
            row.ColumnDefinitions.Add(new() { Width = k == 2 ? new(1, GridUnitType.Star) : GridLength.Auto });
            Grid.SetColumn(e, k);
            row.Children.Add(e);
        }
        Content = new StackPanel { Spacing = 8, Children = { stage, row } };
        timer.Tick += (_, _) => Tick();
        Loaded += async (_, _) => { if (player == null) await Begin(load); };
    }
    async Task Begin(Func<Task<(Montage, Montage)>> load)
    {
        var wait = new ProgressRing { IsActive = true, Width = 28, Height = 28 };
        stage.Children.Add(wait);
        try
        {
            films = await load();
            if (gone) return;
            player = new();
            WinRT.CastExtensions.As<Okno.ISwapChainPanelNative>(screen).SetSwapChain(player.Chain);
            var both = films.Before.Clips.Count > 0 && films.After.Clips.Count > 0;
            after = films.After.Clips.Count > 0;
            Sides(both);
            Show(both ? films.After.FirstChange(films.Before) : 0);
            play.IsEnabled = place.IsEnabled = true;
            timer.Start();
        }
        catch (Exception e)
        {
            var text = Look.Small(e is Failure ? e.Message : Tr("Nie można pokazać porównania."));
            (text.HorizontalAlignment, text.VerticalAlignment, text.Margin) = (HorizontalAlignment.Center, VerticalAlignment.Center, new(20));
            stage.Children.Add(text);
        }
        finally { stage.Children.Remove(wait); }
    }
    void Sides(bool both)
    {
        sides.IsHitTestVisible = both;
        sides.Content = new Segments([Tr("Przed"), later], after ? 1 : 0, k => { after = k == 1; Show(player!.Position); }, enabled: [both || !after, both || after]);
    }
    void Show(double t)
    {
        player!.Load(Film, Math.Clamp(t, 0, Math.Max(0, Film.Length - 0.04)));
        whole.Text = Okno.Clock(Film.Length);
        Fit();
    }
    void Fit()
    {
        double w = stage.ActualWidth, h = stage.ActualHeight;
        if (player == null || w < 8 || h < 8) return;
        var (across, down) = Film.Size(false);
        var shape = (double)across / down;
        (screen.Width, screen.Height) = w / h > shape ? (h * shape, h) : (w, w / shape);
        double x = screen.CompositionScaleX, y = screen.CompositionScaleY;
        player.Resize((int)Math.Round(screen.Width * x), (int)Math.Round(screen.Height * y), x, y);
    }
    void Tick()
    {
        if (player == null) return;
        now.Text = Okno.Clock(player.Position);
        filling = true;
        place.Value = Film.Length > 0 ? player.Position / Film.Length : 0;
        filling = false;
        Okno.Sign(icon, play, player.Playing, Tr("Odtwórz"));
    }
    public void Dispose()
    {
        gone = true;
        timer.Stop();
        if (player == null) return;
        WinRT.CastExtensions.As<Okno.ISwapChainPanelNative>(screen).SetSwapChain(0);
        player.Dispose();
        player = null;
    }
}
