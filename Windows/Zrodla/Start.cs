using System.Runtime.InteropServices;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;

namespace Zmora;

/// Starts the window, or the small MCP program when an assistant launches it.
static class Start
{
    public static string Version => typeof(Start).Assembly.GetName().Version?.ToString(3) ?? "0";

    [STAThread]
    static void Main(string[] args)
    {
        if (args.Contains("--mcp")) { Rdzen.Bridge.Run(Console.OpenStandardInput(), Console.OpenStandardOutput(), Version).GetAwaiter().GetResult(); return; }
        WinRT.ComWrappersSupport.InitializeComWrappers();
        Application.Start(p =>
        {
            SynchronizationContext.SetSynchronizationContext(new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread()));
            _ = new App();
        });
    }
}
