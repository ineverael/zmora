using System.IO.Enumeration;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Zmora.Rdzen;

/// What Zmora keeps on the disk and which montage needs it. Only files Zmora made itself are ever offered, and they go to the Recycle Bin.
/// The rules are those of Sprzatanie.swift.
public sealed partial class Storage(string app)
{
    public sealed record Known(string Path, string Name, List<string> Uses);
    public enum Kind { Saved, Copies, Open, Away }
    public sealed record Item(string Id, string Name, Kind Kind)
    {
        public string? File { get; init; }
        public DateTime? Date { get; set; }
        public List<string> Copies { get; } = [];
        public HashSet<string> Uses { get; init; } = Paths();
        public IEnumerable<string> Own => File == null ? Copies : Copies.Prepend(File);
        public bool Fixed => Kind is Kind.Open or Kind.Away;
    }
    public enum What { Project, Still, Sound, Proxy, Smooth, Calm, Erased, Prepared, Broken }
    public static readonly string[] Names = ["Projekty i kopie robocze", "Zdjęcia przygotowane na oś", "Pobrane dźwięki", "Proxy", "Dorobione klatki zwolnień", "Płynny podgląd stabilizacji", "Filmy bez usuniętych obiektów", "Stabilizacja", "Niedokończone pliki"];
    public sealed record Piece(string Path, What What, long Bytes);

    public sealed class State
    {
        public List<Item> Items { get; } = [];
        /// Everything Zmora made apart from projects.
        public List<Piece> Media { get; } = [];
        /// File: numbers of items that need it.
        public Dictionary<string, HashSet<string>> Users { get; } = new(StringComparer.OrdinalIgnoreCase);
        /// A project that cannot be read might need anything, so then nothing but projects may go.
        public List<string> Unreadable { get; } = [];

        public List<Piece> Pieces(ICollection<string> chosen, bool media, bool loose)
        {
            var going = Items.Where(i => chosen.Contains(i.Id) && !i.Fixed).ToList();
            var gone = going.Select(i => i.Id).ToHashSet();
            var own = going.SelectMany(i => i.Own).Select(f => new Piece(f, What.Project, Size(f)));
            return [.. own, .. Unreadable.Count > 0 ? [] : Media.Where(p => Users.TryGetValue(p.Path, out var u) && u.Count > 0 ? media && u.IsSubsetOf(gone) : loose)];
        }
        internal void Need(string file, IEnumerable<string> items) { if (!Users.TryGetValue(file, out var u)) Users[file] = u = []; u.UnionWith(items); }
    }

    [GeneratedRegex(@"^(proxy|plynne|spokojne|usuniete)-[0-9a-f]{24}(?=-.*\.mov$)")] private static partial Regex Helper();
    [GeneratedRegex(@"^[0-9A-F]{24}(?=(-obraz)?\.json$)")] private static partial Regex Measured();
    [GeneratedRegex(@"^niepelne-[0-9a-f-]{32,36}\.(mov|mp3|m4a|wav|aiff?|flac)$")] private static partial Regex Partial();
    [GeneratedRegex(@"^[0-9A-Za-z-]{5,64}\.(mp3|m4a|wav|aiff?|flac|json)$")] private static partial Regex Fetched();

    string List => Path.Combine(app, "Projekty.json");
    static HashSet<string> Paths() => new(StringComparer.OrdinalIgnoreCase);
    public static long Size(string file) { try { return new FileInfo(file) is { Exists: true } f ? f.Length : 0; } catch (Exception e) when (Denied(e)) { return 0; } }
    static bool Denied(Exception e) => e is IOException or UnauthorizedAccessException or NotSupportedException;

    /// Every file a project names, read loosely, so projects of other versions count too. Nothing when it cannot be read.
    /// What lies only on a Mac is left out: nothing here could have been made from it.
    static (string? Name, HashSet<string> Uses)? Read(string file)
    {
        try
        {
            if (JsonNode.Parse(File.ReadAllText(file)) is not JsonObject doc || doc["clips"] == null) return null;
            return ((doc["name"] as JsonValue)?.GetValue<string>(), Needs(doc, Projekt.Home(doc) ?? file));
        }
        catch (Exception e) when (Denied(e) || Projekt.Broken(e)) { return null; }
    }
    static HashSet<string> Needs(JsonObject doc, string file)
    {
        var all = Paths();
        foreach (var s in Projekt.Named(doc)) if ((Projekt.Locate(s, file) ?? Projekt.FromStored(s)) is { } path) all.Add(Path.GetFullPath(path));
        return all;
    }

    /// Remembered on every save and opening, so a project on an unplugged disk still protects its files.
    public void Remember(string file, Montage m)
    {
        file = Path.GetFullPath(file);
        Keep([.. Recall().Where(k => !k.Path.Equals(file, StringComparison.OrdinalIgnoreCase)), new(file, Path.GetFileNameWithoutExtension(file), [.. Needs(Projekt.Draft(m, file, file), file).Order()])]);
    }
    public List<Known> Recall()
    {
        try { return File.Exists(List) ? [.. (JsonSerializer.Deserialize<List<Known?>>(File.ReadAllText(List)) ?? []).OfType<Known>().Where(k => k is { Path: not null, Name: not null, Uses: not null })] : []; }
        catch (Exception e) when (Denied(e) || e is JsonException) { return []; }
    }
    void Keep(List<Known> all)
    {
        Directory.CreateDirectory(app);
        File.WriteAllText(List + ".tmp", JsonSerializer.Serialize(all));
        File.Move(List + ".tmp", List, true);
    }

    static bool Away(string path) => Path.GetPathRoot(path) is { Length: > 0 } root && !Directory.Exists(root);
    static List<string> Content(string folder) { try { return Directory.Exists(folder) ? [.. Directory.EnumerateFiles(folder)] : []; } catch (Exception e) when (Denied(e)) { return []; } }

    /// current, home: the montage on the screen and its file. found: project files met on the disks.
    public State Look(Montage current, string? home, IEnumerable<string> found, DateTime? now = null)
    {
        var s = new State();
        var last = Path.Combine(app, "Ostatni.lumora");
        var open = new Item("otwarty", current.Name ?? "", Kind.Open) { Uses = Needs(Projekt.Draft(current, home, last), home ?? last) };
        if (Read(last) is { } left) open.Uses.UnionWith(left.Uses);
        s.Items.Add(open);

        List<Item> saved = [];
        var seen = Paths();
        var kept = Recall();
        var inside = Path.GetFullPath(app) + Path.DirectorySeparatorChar;
        foreach (var f in found.Concat(kept.Select(k => k.Path)).Select(Path.GetFullPath))
        {
            if (f.StartsWith(inside, StringComparison.OrdinalIgnoreCase) || f.Contains(@"\$Recycle.Bin\", StringComparison.OrdinalIgnoreCase) || !seen.Add(f)) continue;
            if (File.Exists(f))
            {
                if (Read(f) is not { } r) { s.Unreadable.Add(Path.GetFileName(f)); continue; }
                saved.Add(new(f, Path.GetFileNameWithoutExtension(f), Kind.Saved) { File = f, Date = File.GetLastWriteTime(f), Uses = r.Uses });
            }
            else if (Away(f) && kept.Find(k => k.Path.Equals(f, StringComparison.OrdinalIgnoreCase)) is { } k) saved.Add(new(f, k.Name, Kind.Away) { Uses = new(k.Uses, StringComparer.OrdinalIgnoreCase) });
        }

        // Working copies belong to the saved project of the same name, when there is exactly one.
        Dictionary<string, Item> loose = [];
        foreach (var (path, date) in new Backups(Path.Combine(app, "Kopie")).List())
        {
            if (Read(path) is not { } r) { s.Unreadable.Add(Tr($"kopia {date:d MMM yyyy, HH:mm}")); continue; }
            var name = r.Name ?? "";
            var same = saved.Where(i => i.Kind == Kind.Saved && i.Name == name).ToList();
            var to = name != "" && same.Count == 1 ? same[0] : loose.TryGetValue(name, out var known) ? known : loose[name] = new("kopie|" + name, name, Kind.Copies) { Date = date };
            to.Copies.Add(path);
            to.Uses.UnionWith(r.Uses);
        }
        s.Items.AddRange(saved.Concat(loose.Values).OrderByDescending(i => i.Date ?? DateTime.MinValue));

        // A made file is known by its recording. With a recording out of reach nobody can tell whose it is.
        Dictionary<string, HashSet<string>> owners = [];
        foreach (var i in s.Items)
            foreach (var p in i.Uses)
            {
                s.Need(p, [i.Id]);
                // Frames of slow motion may have been made from the film without its objects.
                var clean = Rdzen.Erased.Start(p);
                foreach (var mark in Podklad.Files(clean).SelectMany(Dense.Marks).Append(clean).Concat(Dense.Marks(p)).Append(Proxy.Start(p)).Append(Quiet.Start(p)).Append(Zyroskop.Mark(p)))
                    if (owners.TryGetValue(mark, out var o)) o.Add(i.Id); else owners[mark] = [i.Id];
            }
        var whole = s.Items.All(i => i.Uses.All(File.Exists));
        var old = (now ?? DateTime.Now).AddDays(-1);
        void Take(string folder, Func<string, (What, string?)?> of)
        {
            foreach (var f in Content(folder))
            {
                var name = Path.GetFileName(f);
                // A file still being written is young.
                if (Partial().IsMatch(name)) { if (File.GetLastWriteTime(f) < old) s.Media.Add(new(f, What.Broken, Size(f))); continue; }
                if (of(name) is not var (what, mark)) continue;
                var mine = mark == null ? null : owners.GetValueOrDefault(mark);
                if (mark != null && mine == null && !whole) continue;
                s.Media.Add(new(f, what, Size(f)));
                if (mine != null) s.Need(f, mine);
            }
        }
        Take(Path.Combine(app, "Obrazy"), n => Still.Made(n) ? (What.Still, null) : null);
        Take(Path.Combine(app, "zyroskop"), n => Measured().Match(n) is { Success: true } m ? (What.Prepared, m.Value) : null);
        Take(Path.Combine(app, "Dzwieki"), n => Fetched().IsMatch(n) ? (What.Sound, null) : null);
        // A description goes together with its sound.
        foreach (var f in s.Media.Where(p => p.What == What.Sound && !p.Path.EndsWith(".json")).ToList())
            if (s.Users.TryGetValue(f.Path, out var u)) s.Need(Path.ChangeExtension(f.Path, ".json"), u);
        foreach (var folder in new[] { Podklad.Folder, Podklad.Usual }.Select(Path.GetFullPath).Distinct(StringComparer.OrdinalIgnoreCase))
            Take(folder, n => Helper().Match(n) is { Success: true } m ? (m.Groups[1].Value switch { "proxy" => What.Proxy, "plynne" => What.Smooth, "usuniete" => What.Erased, _ => What.Calm }, m.Value) : null);
        return s;
    }

    /// Looks once more right before, because a montage may have changed since the list was drawn.
    public (int Done, long Bytes, List<string> Failed) Remove(List<Piece> wanted, ICollection<string> chosen, bool media, bool loose, Montage current, string? home, IEnumerable<string> found, Action<string> trash)
    {
        var fresh = Look(current, home, found).Pieces(chosen, media, loose).Select(p => p.Path).ToHashSet(StringComparer.OrdinalIgnoreCase);
        var (done, bytes) = (0, 0L);
        List<string> failed = [];
        foreach (var p in wanted)
        {
            var name = Path.GetFileName(p.Path);
            if (!fresh.Contains(p.Path)) { failed.Add(name + Tr(": używa go teraz inny projekt")); continue; }
            try { trash(p.Path); done++; bytes += p.Bytes; }
            catch (Exception e) when (Denied(e) || e is Failure) { failed.Add($"{name}: {e.Message}"); }
        }
        var gone = wanted.Select(p => p.Path).Where(f => !File.Exists(f)).ToHashSet(StringComparer.OrdinalIgnoreCase);
        // A project that stays on the list only protects too much.
        if (done > 0) try { Keep([.. Recall().Where(k => !gone.Contains(k.Path))]); } catch (Exception e) when (Denied(e)) { }
        return (done, bytes, failed);
    }

    // MARK: Windows

    /// Project files on every disk of this computer. Windows, programs and hidden settings are left out.
    public static List<string> Search(CancellationToken stop = default)
    {
        List<string> all = [];
        string[] skip = [Environment.GetFolderPath(Environment.SpecialFolder.Windows), Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData)];
        foreach (var d in DriveInfo.GetDrives().Where(d => d is { DriveType: DriveType.Fixed or DriveType.Removable, IsReady: true }))
        {
            var options = new EnumerationOptions { RecurseSubdirectories = true, IgnoreInaccessible = true, AttributesToSkip = FileAttributes.None };
            var files = new FileSystemEnumerable<string>(d.RootDirectory.FullName, (ref FileSystemEntry e) => e.ToFullPath(), options)
            {
                ShouldIncludePredicate = (ref FileSystemEntry e) => !e.IsDirectory && e.FileName.EndsWith(".lumora", StringComparison.OrdinalIgnoreCase),
                ShouldRecursePredicate = (ref FileSystemEntry e) => !e.FileName.Equals("AppData", StringComparison.OrdinalIgnoreCase) && !e.FileName.StartsWith("$") && !skip.Contains(e.ToFullPath(), StringComparer.OrdinalIgnoreCase)
                    // Folders of OneDrive carry the same sign as links, but lead nowhere else.
                    && ((e.Attributes & FileAttributes.ReparsePoint) == 0 || e.ToFileSystemInfo().LinkTarget == null)
            };
            try { foreach (var f in files) { stop.ThrowIfCancellationRequested(); all.Add(f); } }
            catch (Exception e) when (Denied(e)) { }
        }
        return all;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct Operation
    {
        public nint Window;
        public uint Function;
        public string From;
        public string? To;
        public ushort Flags;
        public int Aborted;
        public nint Names;
        public string? Title;
    }
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SHFileOperation(ref Operation o);

    /// To the Recycle Bin. When a file does not fit there, Windows asks by itself.
    public static void Bin(string file, nint window = 0)
    {
        // Delete; keep it possible to undo, no questions, no progress, but a warning before anything is lost for good.
        var o = new Operation { Window = window, Function = 3, From = file + "\0", Flags = 0x40 | 0x10 | 0x4 | 0x400 | 0x4000 };
        if (SHFileOperation(ref o) != 0 || o.Aborted != 0 || File.Exists(file)) throw new Failure(Tr("nie udało się przenieść do Kosza"));
    }
}
