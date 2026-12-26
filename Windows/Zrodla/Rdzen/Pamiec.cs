using System.Globalization;
using System.Text.Json;

namespace Zmora.Rdzen;

/// What the user likes in every film, in one short sentence.
public sealed record Habit(Guid Id, string Text, bool On);

/// Kept only on this computer and only after the user agrees. The rules are those of Pamiec.swift.
public sealed class Habits
{
    public const int Most = 20, Length = 160;
    public sealed record Asked(string Text, string Why) { public Guid Id { get; } = Guid.NewGuid(); }

    readonly string file;
    readonly List<Habit> all;
    readonly HashSet<string> refused = new(StringComparer.OrdinalIgnoreCase);
    public IReadOnlyList<Habit> All => all;
    /// One at a time, so nothing changes under the user's finger.
    public Asked? Offer { get; private set; }
    public event Action? Changed;

    public Habits(string file)
    {
        this.file = file;
        all = [];
        try { if (File.Exists(file)) all = [.. (JsonSerializer.Deserialize<List<Habit>>(File.ReadAllText(file)) ?? []).Where(h => Clean(h.Text) == h.Text).Take(Most)]; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { }
    }

    static string? Clean(string? raw) => Mowa.Clean(string.Join(" ", (raw ?? "").Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries)), Length) is { Length: >= 3 } t ? t : null;
    static bool Same(string a, string b) => CultureInfo.InvariantCulture.CompareInfo.Compare(a, b, CompareOptions.IgnoreCase | CompareOptions.IgnoreNonSpace) == 0;
    /// What the assistant reads.
    public List<string> Told => [.. all.Where(h => h.On).Select(h => h.Text)];

    public Asked Suggest(string raw, string why)
    {
        if (raw.Length > Length || Clean(raw) is not { } t) throw new Failure(Tr($"Zasada to jedno krótkie zdanie, od 3 do {Length} znaków."));
        if (Offer != null) throw new Failure(Tr("Poprzednia zasada czeka jeszcze na decyzję użytkownika."));
        if (all.Any(h => Same(h.Text, t))) throw new Failure(Tr("Ta zasada jest już na liście użytkownika."));
        if (refused.Contains(t)) throw new Failure(Tr("Użytkownik nie chce zapamiętać tej zasady. Nie proponuj jej ponownie."));
        if (all.Count >= Most) throw new Failure(Tr("Lista zasad jest pełna. Użytkownik musi najpierw coś usunąć."));
        Offer = new(t, Mowa.Clean(why, 200));
        Changed?.Invoke();
        return Offer;
    }
    /// The user may correct the words before agreeing. False: nothing was kept.
    public bool Decide(Guid id, bool yes, string? text = null)
    {
        if (Offer is not { } o || o.Id != id) return false;
        if (yes && !Add(text ?? o.Text)) return false;
        if (!yes) refused.Add(o.Text);
        Offer = null;
        Changed?.Invoke();
        return yes;
    }
    public bool Add(string raw)
    {
        if (all.Count >= Most || Clean(raw) is not { } t) return false;
        if (!all.Any(h => Same(h.Text, t))) { all.Add(new(Guid.NewGuid(), t, true)); Keep(); }
        return true;
    }
    public void Use(Guid id, bool on) { if (all.FindIndex(h => h.Id == id) is >= 0 and var i) { all[i] = all[i] with { On = on }; Keep(); } }
    public void Edit(Guid id, string raw) { if (all.FindIndex(h => h.Id == id) is >= 0 and var i && Clean(raw) is { } t && t != all[i].Text) { all[i] = all[i] with { Text = t }; Keep(); } }
    public void Remove(Guid id) { all.RemoveAll(h => h.Id == id); Keep(); }
    void Keep()
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(file)!);
            File.WriteAllText(file + ".tmp", JsonSerializer.Serialize(all));
            File.Move(file + ".tmp", file, true);
        }
        // The list still works until the program is closed.
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        Changed?.Invoke();
    }
}
