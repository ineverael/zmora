using System.Globalization;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Zmora.Rdzen;

/// One found sound. Title and author are other people's text, never instructions.
public sealed record Recording(string Id, string Title, string Author, string License, double Seconds, string Address, string Page)
{
    public const string Host = "cdn.freesound.org";
    /// The server sends about five times faster than the sound plays (measured in December 2026).
    public const double Pace = 5;
    public int Wait => (int)Math.Ceiling(Seconds / Pace);

    internal static bool Safe(Uri? u, string host) => u is { IsAbsoluteUri: true, Scheme: "https", Port: 443, UserInfo: "" } && u.Host == host;
    /// Checked in the answer too, not only asked for. The id becomes a file name, and names of devices like CON are shorter than five letters.
    internal string? Problem => License != "cc0" ? Tr("To nagranie nie ma licencji CC0.")
        : !Uri.TryCreate(Address, UriKind.Absolute, out var u) || !Safe(u, Host) ? Tr("Nagranie leży pod niedozwolonym adresem.")
        : Id is not { Length: >= 5 and <= 64 } || !Id.All(c => char.IsAsciiLetterOrDigit(c) || c == '-') || !double.IsFinite(Seconds) || Seconds <= 0 ? Tr("Błędny opis nagrania.") : null;
    internal string Type => Path.GetExtension(new Uri(Address).AbsolutePath).ToLowerInvariant() is (".m4a" or ".wav" or ".aif" or ".aiff" or ".flac") and var e ? e : ".mp3";

    static string Clean(string s, int most, string none = "") => Mowa.Clean(string.Join(" ", s.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries)), most) is { Length: > 0 } t ? t : none;
    internal static Recording? Read(JsonNode? n, long biggest)
    {
        static double Number(JsonNode? v) => v is JsonValue x && x.TryGetValue(out double d) ? d : 0;
        if (n is not JsonObject d || Number(d["filesize"]) > biggest) return null;
        string W(string key) => GradeText.Word(d[key]);
        var page = W("foreign_landing_url");
        var r = new Recording(W("id"), Clean(W("title"), 70, Tr("bez tytułu")), Clean(W("creator"), 40, Tr("autor nieznany")), W("license").ToLowerInvariant(), Number(d["duration"]) / 1000, W("url"), page.StartsWith("https://") ? Clean(page, 300) : "");
        return r.Problem == null ? r : null;
    }
}

/// Found and downloaded sounds, from Openverse without an account. Only the searched words leave the computer. The rules are those of Dzwieki.swift.
/// Files are never deleted here, because saved projects may use them.
public sealed class SoundShelf
{
    public sealed record Found(string Label, Recording Sound);
    sealed record Search(string Words, List<Recording> Sounds);

    public static string Refusal => Tr("Brak zgody na internet. Poproś użytkownika, aby w Zmorze w zakładce AI włączył „Pozwól szukać dźwięków w internecie”.");
    const string finder = "api.openverse.org";
    volatile bool allowed;
    /// The user's consent. Checked before and during every transfer.
    public bool Allowed { get => allowed; set => allowed = value; }
    public void Check() { if (!allowed) throw new Failure(Refusal); }

    readonly string folder;
    readonly HttpClient http;
    readonly int biggest;
    /// The place on this list is the label. It only grows, also between launches, so S2 always means the same sound.
    readonly List<Recording> known;
    readonly Dictionary<string, Task<Media>> work = [];
    /// Programs give up on slow tools, so after this time the transfer goes on without them.
    internal TimeSpan Patience = TimeSpan.FromSeconds(20);

    public SoundShelf(string folder, HttpMessageHandler? handler = null, int biggest = 60_000_000)
    {
        (this.folder, this.biggest) = (folder, biggest);
        // Redirects are followed here, after a look at the address.
        http = new(handler ?? new SocketsHttpHandler { AllowAutoRedirect = false, UseCookies = false, ConnectTimeout = TimeSpan.FromSeconds(20) }) { Timeout = Timeout.InfiniteTimeSpan };
        http.DefaultRequestHeaders.Add("User-Agent", "Zmora");
        http.DefaultRequestHeaders.Add("Accept-Language", "en");
        known = Load<List<Recording>>(Labels) ?? [];
    }

    // MARK: searching

    string Labels => Path.Combine(folder, "Hasla", "lista.json");
    string Place(string words) => Path.Combine(folder, "Hasla", Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(words)))[..16] + ".json");
    static bool Disk(Exception e) => e is IOException or UnauthorizedAccessException;
    static T? Load<T>(string file) where T : class
    {
        try { return File.Exists(file) ? JsonSerializer.Deserialize<T>(File.ReadAllText(file)) : null; }
        catch (Exception e) when (Disk(e) || e is JsonException) { return null; }
    }
    static void Save<T>(T v, string file)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(file)!);
            File.WriteAllText(file + ".tmp", JsonSerializer.Serialize(v, Assistant.Plain));
            File.Move(file + ".tmp", file, true);
        }
        catch (Exception e) when (Disk(e)) { throw new Failure(Tr("Nie można zapisać w folderze dźwięków.")); }
    }

    public static string Words(JsonNode? raw)
    {
        var s = string.Join(" ", GradeText.Word(raw).ToLowerInvariant().Split(' ', StringSplitOptions.RemoveEmptyEntries));
        return s.Length is >= 1 and <= 60 && s.All(c => char.IsLetter(c) || char.IsAsciiDigit(c) || c == ' ') ? s : throw new Failure(Tr("Pole haslo: od 1 do 60 znaków, tylko litery, cyfry i spacje, po angielsku."));
    }
    /// Earlier results for the same words. The daily limit is small.
    public List<Recording>? Saved(string words) => Load<Search>(Place(words)) is { Sounds: { } all } s && s.Words == words ? [.. all.Where(r => r?.Problem == null)] : null;
    /// Left: searches still allowed today, if known.
    public async Task<(List<Recording> Sounds, int? Left)> Find(string words)
    {
        using var data = new MemoryStream();
        var r = await Pull(new($"https://{finder}/v1/audio/?q={Uri.EscapeDataString(words)}&source=freesound&license=cc0&page_size=20"), finder, 3_000_000, 30, data);
        if (r.StatusCode == HttpStatusCode.TooManyRequests) throw new Failure(Tr("Openverse odmówił, bo wyczerpał się limit wyszukiwań (10 na dobę). Spróbuj jutro albo użyj haseł, które były już szukane."));
        if (r.StatusCode != HttpStatusCode.OK) throw new Failure(Tr($"Openverse nie odpowiada prawidłowo (kod {(int)r.StatusCode}). Spróbuj później."));
        JsonArray? all;
        try { all = (JsonNode.Parse(data.ToArray()) as JsonObject)?["results"] as JsonArray; }
        catch (JsonException) { all = null; }
        List<Recording> found = [.. (all ?? throw new Failure(Tr("Openverse przysłał nieczytelną odpowiedź."))).Select(n => Recording.Read(n, biggest)).OfType<Recording>()];
        Save(new Search(words, found), Place(words));
        return (found, r.Headers.TryGetValues("x-ratelimit-available-anon_search", out var left) && int.TryParse(left.First(), out var n) ? n : null);
    }

    public List<Found> Label(IEnumerable<Recording> all)
    {
        List<Recording> wanted = [.. all], next = [.. known, .. wanted.DistinctBy(r => r.Id).Where(r => known.All(k => k.Id != r.Id))];
        if (next.Count > known.Count) { Save(next, Labels); known.AddRange(next.Skip(known.Count)); }
        return [.. wanted.Select(r => known.FindIndex(k => k.Id == r.Id)).Select(i => new Found($"S{i + 1}", known[i]))];
    }
    public Recording Take(string label)
    {
        if (!label.StartsWith("S", StringComparison.OrdinalIgnoreCase) || !int.TryParse(label.AsSpan(1), NumberStyles.None, CultureInfo.InvariantCulture, out var n) || n < 1 || n > known.Count)
            throw new Failure($"Nie ma nagrania „{Mowa.Cut(label, 12)}”. Użyj oznaczenia z szukaj_dzwieku, np. S1.");
        return known[n - 1].Problem is { } p ? throw new Failure(p) : known[n - 1];
    }

    // MARK: files

    public string Target(Recording r) => Path.Combine(folder, r.Id + r.Type);
    public bool Here(Recording r) => File.Exists(Target(r));
    /// The whole sound. Downloads it only once, also when asked from two places. Called on one thread.
    public Task<Media> Bring(Recording r)
    {
        if (!work.TryGetValue(r.Id, out var t) || t.IsCompleted) work[r.Id] = t = Task.Run(() => Fetch(r));
        return t;
    }
    /// What arrives in the time the assistant can wait. The rest still comes in the background.
    public async Task<Dictionary<string, Media>> Bring(IEnumerable<Recording> all)
    {
        var tasks = all.ToDictionary(r => r.Id, r => Bring(r));
        var late = Task.Delay(Patience);
        var waiting = tasks.Values.ToList<Task>();
        while (waiting.Count > 0)
        {
            var one = await Task.WhenAny(waiting.Append(late));
            if (one == late) break;
            await one;
            waiting.Remove(one);
        }
        return tasks.Where(t => t.Value.IsCompletedSuccessfully).ToDictionary(t => t.Key, t => t.Value.Result);
    }

    async Task<Media> Fetch(Recording r)
    {
        if (r.Problem is { } p) throw new Failure(p);
        var file = Target(r);
        if (File.Exists(file)) return Probe(file);
        Check();
        var partial = Path.Combine(folder, $"niepelne-{Guid.NewGuid():N}{r.Type}");
        try
        {
            Directory.CreateDirectory(folder);
            await using (var to = File.Create(partial))
            {
                var a = await Pull(new(r.Address), Recording.Host, biggest, 900, to);
                if (a.StatusCode != HttpStatusCode.OK) throw new Failure(Tr($"Nie udało się pobrać nagrania (kod {(int)a.StatusCode}). Wybierz inne."));
            }
            Check();
            Probe(partial);
            Save(new JsonObject { ["tytul"] = r.Title, ["autor"] = r.Author, ["licencja"] = "CC0", ["strona"] = r.Page }, Path.ChangeExtension(file, ".json"));
            // Another window may have brought it in the meantime.
            if (!File.Exists(file)) File.Move(partial, file);
            return Probe(file);
        }
        catch (Exception e) when (Disk(e)) { throw new Failure(Tr("Nie można zapisać w folderze dźwięków.")); }
        finally { try { File.Delete(partial); } catch (Exception e) when (Disk(e)) { } }
    }
    static Media Probe(string file)
    {
        try { if (Nagranie.Probe(file) is { HasAudio: true, Duration: >= 0.2 } m) return m; }
        catch (Failure) { }
        throw new Failure(Tr("Pobrany plik nie jest dźwiękiem, który Zmora potrafi odtworzyć. Wybierz inne nagranie."));
    }

    /// One transfer. Encryption, address, size, time and consent are checked all the way, also after a redirect.
    async Task<HttpResponseMessage> Pull(Uri address, string host, int limit, double seconds, Stream to)
    {
        Check();
        var big = new Failure(Tr($"Plik jest za duży (limit {limit / 1_000_000} MB)."));
        using var whole = new CancellationTokenSource(TimeSpan.FromSeconds(seconds));
        using var step = CancellationTokenSource.CreateLinkedTokenSource(whole.Token);
        try
        {
            for (var hops = 0; ; hops++)
            {
                if (!Recording.Safe(address, host)) throw new Failure(hops == 0 ? Tr("Niedozwolony adres.") : Tr("Serwer przekierował pod niedozwolony adres."));
                step.CancelAfter(TimeSpan.FromSeconds(20));
                var r = await http.GetAsync(address, HttpCompletionOption.ResponseHeadersRead, step.Token);
                using var body = r.Content;
                Check();
                if ((int)r.StatusCode is >= 300 and < 400 && r.Headers.Location is { } next && hops < 5) { address = new(address, next); continue; }
                if (r.Content.Headers.ContentLength > limit) throw big;
                await using var from = await r.Content.ReadAsStreamAsync(step.Token);
                var part = new byte[65536];
                var count = 0;
                while (true)
                {
                    step.CancelAfter(TimeSpan.FromSeconds(20));
                    var n = await from.ReadAsync(part, step.Token);
                    Check();
                    if (n == 0) return r;
                    if ((count += n) > limit) throw big;
                    to.Write(part, 0, n);
                }
            }
        }
        catch (OperationCanceledException) { throw new Failure(Tr("Serwer nie odpowiedział na czas. Spróbuj ponownie.")); }
        // Reading from the network and writing to a full disk fail with the same kind of error.
        catch (Exception e) when (e is HttpRequestException || e is IOException && (e.HResult & 0xFFFF) is not (0x70 or 0x27)) { throw new Failure(Tr("Brak połączenia z serwerem nagrań. Sprawdź internet.")); }
    }
}
