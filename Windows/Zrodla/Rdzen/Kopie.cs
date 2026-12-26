using System.Globalization;
using System.Text.Json.Nodes;

namespace Zmora.Rdzen;

/// Dated copies of the montage. Old ones are removed only from this folder and only by exact name pattern.
public sealed class Backups(string folder)
{
    public int Keep { get; init; } = 40;
    public double Spacing { get; init; } = 120;
    const string Stamp = "yyyyMMdd-HHmmss-fff";
    readonly Dictionary<string, string?> names = [];

    /// The newest first.
    public List<(string Path, DateTime Date)> List() => !Directory.Exists(folder) ? [] :
        [.. Directory.EnumerateFiles(folder, "*.lumora").Select(f => (f, DateTime.TryParseExact(Path.GetFileNameWithoutExtension(f), Stamp, CultureInfo.InvariantCulture, DateTimeStyles.None, out var d) ? d : default)).Where(x => x.Item2 != default).OrderByDescending(x => x.Item2)];

    /// home: the project file the montage belongs to. False when there was nothing to keep.
    public bool Store(Montage m, string? home, bool force = false, DateTime? now = null)
    {
        if (m.Clips.Count == 0 && m.Library.Count == 0 && m.Music.Count == 0) return false;
        var time = now ?? DateTime.Now;
        var last = List().FirstOrDefault();
        if (last.Path != null)
        {
            if (!force && time >= last.Date && (time - last.Date).TotalSeconds < Spacing) return false;
            try { if (Projekt.Alike(Projekt.Read(last.Path), Projekt.Draft(m, home, last.Path))) return false; }
            catch (Failure) { }
        }
        Directory.CreateDirectory(folder);
        Projekt.SaveDraft(m, home, Path.Combine(folder, time.ToString(Stamp, CultureInfo.InvariantCulture) + ".lumora"));
        Tidy();
        return true;
    }

    /// A file that could not be opened is kept as it is.
    public void Take(string file)
    {
        Directory.CreateDirectory(folder);
        File.Copy(file, Path.Combine(folder, DateTime.Now.ToString(Stamp, CultureInfo.InvariantCulture) + ".lumora"), true);
        Tidy();
    }

    void Tidy()
    {
        foreach (var (old, _) in List().Skip(Keep))
            try { File.Delete(old); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }

    /// The name of the montage in a copy. Copies never change, so each is read once.
    public string? Name(string copy)
    {
        if (names.TryGetValue(copy, out var name)) return name;
        try { name = (string?)Projekt.Read(copy)["name"]; } catch (Exception e) when (e is Failure or IOException or UnauthorizedAccessException or InvalidOperationException) { }
        return names[copy] = name;
    }
}
