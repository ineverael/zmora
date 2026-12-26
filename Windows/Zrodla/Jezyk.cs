using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.Web.WebView2.Core;
using Windows.System.UserProfile;
using Zmora.Rdzen;

namespace Zmora;

/// The language of the window, the settings and the manual.
public sealed partial class Okno
{
    /// Puts the texts of Okno.xaml in the language of now, from their Polish originals.
    readonly List<Action> labels = [];
    Window? manual;
    WebView2? pages;

    void StartLanguage()
    {
        Label(Root);
        Translate(Chosen(notes["jezyk"], GlobalizationPreferences.Languages));
    }
    void Translate(bool english)
    {
        Speak(english);
        foreach (var l in labels) l();
        Version.Text = Tr("Zmora 2.0 na Windows") + (player == null ? "" : "  •  " + player.Karta.Name);
    }

    void Label(object? x)
    {
        void Keep(string? text, Action<string> put) { if (Known(text)) labels.Add(() => put(Tr(text!))); }
        if (x is DependencyObject o)
        {
            Keep(ToolTipService.GetToolTip(o) as string, t => ToolTipService.SetToolTip(o, t));
            Keep(AutomationProperties.GetName(o), t => AutomationProperties.SetName(o, t));
        }
        switch (x)
        {
            case TextBlock t: Keep(t.Text, s => t.Text = s); break;
            case Panel p: foreach (var c in p.Children) Label(c); break;
            case Border b: Label(b.Child); break;
            case ScrollViewer v: Label(v.Content); break;
            case ContentControl c:
                Keep(c.Content as string, s => c.Content = s);
                Label(c.Content as UIElement);
                if (c is Button { Flyout: MenuFlyout f }) foreach (var i in f.Items) Label(i);
                break;
            case MenuFlyoutItem i: Keep(i.Text, s => i.Text = s); break;
            case MenuFlyoutSubItem i: Keep(i.Text, s => i.Text = s); break;
        }
    }

    async void OpenSettings(object sender, RoutedEventArgs e)
    {
        var d = new ContentDialog();
        Fill();
        await Ask(d);

        void Fill()
        {
            (d.Title, d.CloseButtonText) = (Tr("Ustawienia"), Tr("Zamknij"));
            // Both names stay in their own language, so the right one can be found from either.
            d.Content = new StackPanel { Width = 360, Spacing = 10, Children = { Look.Heading(Tr("Język programu")), new Segments(["Polski", "English"], English ? 1 : 0, Choose, false),
                Look.Small(Tr("Zmiana działa od razu. Okna Windows, na przykład wybór pliku, zostają w języku systemu.")) } };
        }
        void Choose(int k)
        {
            notes["jezyk"] = k == 1 ? "en" : "pl";
            if (English == (k == 1)) return;
            Translate(k == 1);
            // These keep their panels, so they are made again.
            aiHere = null;
            if (tab == Tab.Assistant) Inspector.Children.Clear();
            if (aiOut?.Parent is ScrollViewer v) v.Content = aiOut = new(this, true);
            Info.IsOpen = false;
            (drawn, railDrawn) = (null, null);
            Take(tool);
            ShowProxyChoice();
            Show();
            if (Source != null) ShowSource();
            if (Splitting) ShowSplit();
            ShowAssistant();
            if (manual != null) ShowManual();
            Fill();
        }
    }

    // MARK: the manual

    static string Manual => new[] { English ? "instrukcja-en.html" : "instrukcja.html", "instrukcja.html" }.Select(n => System.IO.Path.Combine(AppContext.BaseDirectory, "Opis", n)).First(File.Exists);
    void ShowManual() => (manual!.Title, pages!.Source) = (Tr("Instrukcja obsługi Zmory"), new(Manual));

    /// The page from the Opis folder, kept inside the program. Nothing in it comes from the internet.
    async void OpenManual(object sender, RoutedEventArgs e)
    {
        if (manual != null) { manual.Activate(); return; }
        var view = pages = new();
        var w = manual = new Window { Title = Tr("Instrukcja obsługi Zmory"), Content = view };
        w.AppWindow.SetIcon(System.IO.Path.Combine(AppContext.BaseDirectory, "Zmora.ico"));
        w.AppWindow.TitleBar.PreferredTheme = Microsoft.UI.Windowing.TitleBarTheme.Dark;
        w.Closed += (_, _) => { (manual, pages) = (null, null); view.Close(); };
        var k = GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(this)) / 96.0;
        var area = Microsoft.UI.Windowing.DisplayArea.GetFromWindowId(AppWindow.Id, Microsoft.UI.Windowing.DisplayAreaFallback.Nearest).WorkArea;
        int wide = Math.Min(area.Width, (int)(1080 * k)), high = Math.Min(area.Height, (int)(820 * k));
        w.AppWindow.MoveAndResize(new(area.X + (area.Width - wide) / 2, area.Y + (area.Height - high) / 2, wide, high));
        w.Activate();
        try
        {
            await view.EnsureCoreWebView2Async(await CoreWebView2Environment.CreateWithOptionsAsync(null, System.IO.Path.Combine(System.IO.Path.GetTempPath(), "Zmora-instrukcja"), new()));
            var core = view.CoreWebView2;
            (core.Settings.AreDevToolsEnabled, core.Settings.AreDefaultContextMenusEnabled) = (false, false);
            // Only this page. Anything else stays closed.
            core.NavigationStarting += (_, a) => a.Cancel = !a.Uri.StartsWith("file:", StringComparison.OrdinalIgnoreCase);
            core.NewWindowRequested += (_, a) => a.Handled = true;
            if (manual == w) ShowManual();
        }
        catch (Exception x) when (x is System.Runtime.InteropServices.COMException or IOException or UnauthorizedAccessException)
        {
            // Some computers with Windows 10 have no WebView2. Their browser shows the same page.
            if (manual == w) w.Close();
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(Manual) { UseShellExecute = true });
        }
    }
}
