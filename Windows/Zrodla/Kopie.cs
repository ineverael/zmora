using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Zmora.Rdzen;

namespace Zmora;

/// The working copy written after every change, and the dated ones in the Project menu.
public sealed partial class Okno
{
    readonly Backups copies = new(Path.Combine(Store, "Kopie"));
    static string Last => Path.Combine(Store, "Ostatni.lumora");
    Montage? kept;                  // what the working copy holds
    long keptAt;
    Mutex? alone;                   // the first window owns the working copy

    /// At the start: the montage as it was left, also after a crash.
    internal async Task Recover()
    {
        if (player == null || alone == null || !File.Exists(Last)) return;
        if (await Open(Last, true)) return;
        try { copies.Take(Last); Tell(Tr("Nie odczytano ostatniego montażu. Jego kopia jest w Projekt → Przywróć kopię roboczą."), InfoBarSeverity.Warning); }
        catch (Exception x) when (x is IOException or UnauthorizedAccessException) { }
    }

    void KeepNow()
    {
        if (player == null || kept == null || ReferenceEquals(montage, kept)) return;
        (kept, keptAt) = (montage, Environment.TickCount64);
        Guard(() =>
        {
            Directory.CreateDirectory(Store);
            if (alone != null) Projekt.SaveDraft(montage, file, Last);
            copies.Store(montage, file);
        });
    }

    /// Before the whole montage is replaced.
    void KeepCopy() => Guard(() => copies.Store(montage, file, true));

    void Guard(Action write)
    {
        try { write(); }
        catch (Exception x) when (x is Failure or IOException or UnauthorizedAccessException) { Tell(Tr("Nie zapisano kopii roboczej. ") + x.Message, InfoBarSeverity.Error); }
    }

    static bool Clean(System.Text.Json.Nodes.JsonObject draft, string? home)
    {
        try { return home != null && File.Exists(home) && Projekt.Alike(draft, Projekt.Read(home)); }
        catch (Exception x) when (x is Failure or IOException or UnauthorizedAccessException) { return false; }
    }

    void ProjectOpening(object? sender, object e)
    {
        PackItem.IsEnabled = !packing && montage.Library.Count + montage.Music.Count + montage.Clips.Count > 0;
        CopiesItem.Items.Clear();
        foreach (var (path, date) in copies.List().Take(20))
        {
            var item = new MenuFlyoutItem { Text = $"{copies.Name(path) ?? Tr("Nowy montaż")}  •  {date:d MMM yyyy, HH:mm:ss}" };
            item.Click += async (_, _) =>
            {
                // A copy is not the file. The next save asks where to go.
                if (!await Open(path, true)) return;
                (file, saved) = (null, Montage.Empty);
            };
            CopiesItem.Items.Add(item);
        }
        CopiesItem.IsEnabled = CopiesItem.Items.Count > 0;
    }
}
