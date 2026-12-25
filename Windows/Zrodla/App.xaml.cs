using Microsoft.UI.Xaml;

namespace Zmora;

public partial class App : Application
{
    Okno? window;
    public App() => InitializeComponent();
    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        window = new();
        window.Activate();
        // Films dropped on the icon or opened with Zmora.
        var films = Environment.GetCommandLineArgs().Skip(1).Where(File.Exists).ToArray();
        if (films.Length > 0) _ = window.Add(films);
    }
}
