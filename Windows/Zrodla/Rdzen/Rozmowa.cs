using System.Net;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Zmora.Rdzen;

/// Who answers in the chat: a program on the user's subscription, or the maker's server on the user's own key.
public enum Talker { ClaudePlan, CodexPlan, Claude, OpenAI }
public static class Talkers
{
    static readonly string[] ids = ["claude-abonament", "codex-abonament", "claude", "openai"];
    public static string Id(this Talker t) => ids[(int)t];
    internal static Talker? Find(string? id) => Array.IndexOf(ids, id) is >= 0 and var i ? (Talker)i : null;
    public static Plan? Plan(this Talker t) => t switch { Talker.ClaudePlan => Rdzen.Plan.Claude, Talker.CodexPlan => Rdzen.Plan.Codex, _ => null };
    public static string Title(this Talker t) => t switch { Talker.ClaudePlan => Tr("Claude • abonament"), Talker.CodexPlan => Tr("ChatGPT • abonament (Codex)"), Talker.Claude => "Claude", _ => "OpenAI" };
    public static string Maker(this Talker t) => t is Talker.Claude or Talker.ClaudePlan ? "Anthropic" : "OpenAI";
    public static (string Id, string Title)[] Models(this Talker t) => t switch
    {
        // Short names always point at the current model.
        Talker.ClaudePlan => [("sonnet", Tr("Sonnet, szybki, oszczędza limit")), ("opus", Tr("Opus, do trudnych zadań, szybciej zużywa limit")), ("haiku", Tr("Haiku, najszybszy, do prostych pytań"))],
        Talker.CodexPlan => [("", Tr("Domyślny"))],
        Talker.Claude => [("claude-opus-5-6", Tr("Opus 5.6, najlepszy")), ("claude-sonnet-5-6", Tr("Sonnet 5.6, tańszy")), ("claude-haiku-5-5", Tr("Haiku 5.5, najtańszy"))],
        _ => [("gpt-6.3-astra", Tr("GPT-6.3 Astra, najlepszy")), ("gpt-6.2-sol", Tr("GPT-6.2 Sol, tańszy")), ("gpt-6-luna", Tr("GPT-6 Luna, najtańszy"))]
    };
    /// Where the user makes a key.
    public static Uri Console(this Talker t) => new(t == Talker.Claude ? "https://platform.claude.com/settings/keys" : "https://platform.openai.com/api-keys");
}

/// One answer of the maker's server, already put together from pieces.
public sealed class Reply
{
    /// Args: nothing when the model sent something that is not JSON.
    public sealed record Call(string Id, string Name, JsonObject? Args);
    public enum Ends { Done, Tools, Again, Long, Refused, Full }
    /// Goes back unchanged with the next question.
    public List<JsonObject> Kept = [];
    public List<Call> Calls = [];
    public Ends End;
    public int Tokens;
}

/// Both makers over plain HTTPS. Two makers and one thin layer, as in Rozmowa.swift, so no library of either.
public sealed class Wires(HttpMessageHandler? handler = null)
{
    // The key must not follow to another address.
    readonly HttpClient http = new(handler ?? new SocketsHttpHandler { AllowAutoRedirect = false, UseCookies = false, ConnectTimeout = TimeSpan.FromSeconds(30) }) { Timeout = Timeout.InfiniteTimeSpan };
    /// Before another try, in seconds.
    internal double Pause = 1.5;
    static readonly TimeSpan patience = TimeSpan.FromSeconds(300);
    static string W(JsonNode? n) => GradeText.Word(n);
    static int Sum(JsonNode? u, params string[] keys) => keys.Sum(k => (u as JsonObject)?[k] is { } n && n.GetValueKind() == JsonValueKind.Number ? (int)n.GetValue<double>() : 0);

    internal static HttpRequestMessage Request(Talker t, string model, string key, IEnumerable<JsonObject> history, string rules)
    {
        var claude = t == Talker.Claude;
        var past = new JsonArray([.. history.Select(h => h.DeepClone())]);
        var tools = new JsonArray([.. Assistant.Tools.Select(x => (JsonNode)(claude
            ? new JsonObject { ["name"] = x!["name"]!.DeepClone(), ["description"] = x["description"]!.DeepClone(), ["input_schema"] = x["inputSchema"]!.DeepClone(), ["eager_input_streaming"] = true }
            : new JsonObject { ["type"] = "function", ["name"] = x!["name"]!.DeepClone(), ["description"] = x["description"]!.DeepClone(), ["parameters"] = x["inputSchema"]!.DeepClone(), ["strict"] = false }))]);
        var body = new JsonObject { ["model"] = model, ["stream"] = true, ["tools"] = tools };
        var r = new HttpRequestMessage(HttpMethod.Post, claude ? "https://api.anthropic.com/v1/messages" : "https://api.openai.com/v1/responses");
        if (claude)
        {
            r.Headers.Add("x-api-key", key);
            r.Headers.Add("anthropic-version", "2026-10-21");
            (body["max_tokens"], body["system"], body["messages"]) = (64000, rules, past);
            (body["thinking"], body["output_config"], body["cache_control"]) = (new JsonObject { ["type"] = "adaptive" }, new JsonObject { ["effort"] = "medium" }, new JsonObject { ["type"] = "ephemeral" });
            // A question declined by mistake goes to another model of the same maker.
            if (!model.Contains("haiku")) { r.Headers.Add("anthropic-beta", "server-side-fallback-2026-07-01"); body["fallbacks"] = "default"; }
        }
        else
        {
            r.Headers.Authorization = new("Bearer", key);
            (body["instructions"], body["input"], body["store"], body["reasoning"], body["max_output_tokens"]) = (rules, past, false, new JsonObject { ["effort"] = "medium" }, 64000);
        }
        r.Content = new StringContent(body.ToJsonString(Assistant.Plain), Encoding.UTF8, "application/json");
        return r;
    }
    /// Results of tools in the maker's own shape.
    internal static IEnumerable<JsonObject> Results(Talker t, IEnumerable<(Reply.Call Call, JsonObject Result)> all)
    {
        var claude = t == Talker.Claude;
        JsonArray Parts(JsonObject r) => new([.. ((JsonArray)r["content"]!).Select(p => (JsonNode)(W(p!["data"]) is { Length: > 0 } d
            ? claude ? new JsonObject { ["type"] = "image", ["source"] = new JsonObject { ["type"] = "base64", ["media_type"] = W(p["mimeType"]), ["data"] = d } } : new JsonObject { ["type"] = "input_image", ["image_url"] = $"data:{W(p["mimeType"])};base64,{d}" }
            : new JsonObject { ["type"] = claude ? "text" : "input_text", ["text"] = W(p["text"]) }))]);
        if (!claude) return all.Select(x => new JsonObject { ["type"] = "function_call_output", ["call_id"] = x.Call.Id, ["output"] = Parts(x.Result) });
        return [new JsonObject { ["role"] = "user", ["content"] = new JsonArray([.. all.Select(x =>
        {
            var o = new JsonObject { ["type"] = "tool_result", ["tool_use_id"] = x.Call.Id, ["content"] = Parts(x.Result) };
            if (x.Result["isError"] != null) o["is_error"] = true;
            return (JsonNode)o;
        })]) }];
    }
    static string Trouble(int code, Talker t, string said)
    {
        var more = said == "" ? "" : Tr(" Odpowiedź serwera: ") + Mowa.Clean(said, 240);
        return code switch
        {
            401 => Tr($"{t.Maker()} nie przyjmuje tego klucza. Sprawdź go albo wklej nowy."),
            402 => Tr($"Na koncie {t.Maker()} brakuje środków.") + more,
            403 => Tr("Ten klucz nie ma dostępu do modelu.") + more,
            404 => Tr("Ten model nie jest dostępny dla Twojego konta. Wybierz inny."),
            413 => Tr("Rozmowa jest za długa. Zacznij nową."),
            429 => Tr($"{t.Maker()} odmawia: za dużo pytań albo wyczerpany limit konta.") + more,
            >= 500 => Tr($"Serwer {t.Maker()} ma teraz kłopot. Spróbuj za chwilę."),
            _ => Tr($"{t.Maker()} odrzuca pytanie ({code}).") + more
        };
    }
    public async Task<Reply> Ask(Talker t, string model, string key, IReadOnlyList<JsonObject> history, string rules, Action<string> text, CancellationToken stop)
    {
        for (var turn = 0; ; turn++)
        {
            using var r = Request(t, model, key, history, rules);
            using var a = await http.SendAsync(r, HttpCompletionOption.ResponseHeadersRead, stop).WaitAsync(patience, stop);
            using var body = new StreamReader(await a.Content.ReadAsStreamAsync(stop));
            if (a.StatusCode == HttpStatusCode.OK) return t == Talker.Claude ? await Claude(body, text, stop) : await OpenAI(body, text, stop);
            var b = new char[20000];
            var n = await body.ReadBlockAsync(b, stop).AsTask().WaitAsync(patience, stop);
            var said = W((Wire.Parse(new(b, 0, n))?["error"] as JsonObject)?["message"]).Replace(key, "…");
            var code = (int)a.StatusCode;
            var wait = a.Headers.RetryAfter is { } h ? (h.Delta ?? h.Date - DateTimeOffset.Now)?.TotalSeconds ?? 0 : Pause * (turn + 1);
            if (code is not (408 or 429 or 500 or 502 or 503 or 504 or 529) || turn >= 2 || wait > 30) throw new Failure(Trouble(code, t, said));
            await Task.Delay(TimeSpan.FromSeconds(Math.Max(0, wait)), stop);
        }
    }
    static async IAsyncEnumerable<JsonObject> Events(StreamReader body)
    {
        // Cancelling ends the whole answer, so each piece only needs its own patience.
        while (await body.ReadLineAsync().WaitAsync(patience) is { } l) if (l.StartsWith("data:") && Wire.Parse(l[5..]) is { } e) yield return e;
    }
    static Failure Torn() => new(Tr("Połączenie urwało się w połowie odpowiedzi. Wyślij pytanie ponownie."));
    static JsonObject? Fields(string raw) => Wire.Parse(raw == "" ? "{}" : raw);

    static async Task<Reply> Claude(StreamReader body, Action<string> text, CancellationToken stop)
    {
        using var end = stop.Register(body.Dispose);
        SortedDictionary<int, JsonObject> blocks = [];
        Dictionary<int, string> inputs = [];
        var (why, ended, o) = ("", false, new Reply());
        await foreach (var e in Guarded(Events(body), stop))
        {
            var i = Sum(e, "index");
            var d = e["delta"] as JsonObject ?? [];
            void Add(string k) { if (blocks.TryGetValue(i, out var b)) b[k] = W(b[k]) + W(d[k]); }
            switch (W(e["type"]))
            {
                case "message_start": o.Tokens += Sum((e["message"] as JsonObject)?["usage"], "input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"); break;
                case "content_block_start" when e["content_block"] is JsonObject b:
                    blocks[i] = (JsonObject)b.DeepClone();
                    if (W(b["type"]) == "tool_use") inputs[i] = "";
                    if (W(b["type"]) == "text" && W(b["text"]) is { Length: > 0 } first) text(first);
                    break;
                case "content_block_delta":
                    switch (W(d["type"]))
                    {
                        case "text_delta": Add("text"); text(W(d["text"])); break;
                        case "input_json_delta": inputs[i] = inputs.GetValueOrDefault(i, "") + W(d["partial_json"]); break;
                        case "thinking_delta": Add("thinking"); break;
                        case "signature_delta": Add("signature"); break;
                    }
                    break;
                case "message_delta":
                    if (W(d["stop_reason"]) is { Length: > 0 } reason) why = reason;
                    o.Tokens += Sum(e["usage"], "output_tokens");
                    break;
                case "message_stop": ended = true; break;
                case "error": throw new Failure(Tr("Serwer Anthropic przerwał odpowiedź. ") + Mowa.Clean(W((e["error"] as JsonObject)?["message"]), 200));
            }
        }
        if (!ended || why == "") throw Torn();
        var kept = new JsonArray();
        foreach (var (i, b) in blocks)
        {
            if (W(b["type"]) == "tool_use")
            {
                var args = Fields(inputs.GetValueOrDefault(i, ""));
                b["input"] = args?.DeepClone() ?? new JsonObject();
                o.Calls.Add(new(W(b["id"]), W(b["name"]), args));
            }
            // The server refuses empty texts.
            if (W(b["type"]) != "text" || W(b["text"]) != "") kept.Add(b);
        }
        if (kept.Count > 0) o.Kept.Add(new() { ["role"] = "assistant", ["content"] = kept });
        o.End = why switch { "tool_use" => Reply.Ends.Tools, "pause_turn" => Reply.Ends.Again, "max_tokens" => Reply.Ends.Long, "refusal" => Reply.Ends.Refused, "model_context_window_exceeded" => Reply.Ends.Full, _ => Reply.Ends.Done };
        return o;
    }
    static async Task<Reply> OpenAI(StreamReader body, Action<string> text, CancellationToken stop)
    {
        using var end = stop.Register(body.Dispose);
        var o = new Reply();
        JsonObject? last = null;
        var refused = false;
        await foreach (var e in Guarded(Events(body), stop))
            switch (W(e["type"]))
            {
                case "response.output_text.delta": text(W(e["delta"])); break;
                case "response.refusal.delta": refused = true; text(W(e["delta"])); break;
                case "response.output_item.done": if (e["item"] is JsonObject i) o.Kept.Add((JsonObject)i.DeepClone()); break;
                case "response.completed" or "response.incomplete": last = e["response"] as JsonObject; break;
                case "response.failed" or "error":
                    var why = W(((e["response"] as JsonObject)?["error"] as JsonObject)?["message"]);
                    throw new Failure(Tr("Serwer OpenAI przerwał odpowiedź. ") + Mowa.Clean(why == "" ? W(e["message"]) : why, 200));
            }
        if (last == null) throw Torn();
        if (o.Kept.Count == 0) o.Kept = [.. (last["output"] as JsonArray ?? []).OfType<JsonObject>().Select(x => (JsonObject)x.DeepClone())];
        o.Tokens = Sum(last["usage"], "total_tokens");
        foreach (var i in o.Kept.Where(i => W(i["type"]) == "function_call")) o.Calls.Add(new(W(i["call_id"]), W(i["name"]), Fields(W(i["arguments"]))));
        o.End = W(last["status"]) == "incomplete" ? W((last["incomplete_details"] as JsonObject)?["reason"]) == "content_filter" ? Reply.Ends.Refused : Reply.Ends.Long : refused ? Reply.Ends.Refused : o.Calls.Count > 0 ? Reply.Ends.Tools : Reply.Ends.Done;
        return o;
    }
    /// A stream closed by the user ends as cancelled, not as a broken line.
    static async IAsyncEnumerable<JsonObject> Guarded(IAsyncEnumerable<JsonObject> all, [System.Runtime.CompilerServices.EnumeratorCancellation] CancellationToken stop)
    {
        await using var e = all.GetAsyncEnumerator(CancellationToken.None);
        while (true)
        {
            try { if (!await e.MoveNextAsync()) yield break; }
            catch (Exception x) when (x is IOException or ObjectDisposedException or TimeoutException or InvalidOperationException or NullReferenceException) { stop.ThrowIfCancellationRequested(); throw Torn(); }
            stop.ThrowIfCancellationRequested();
            yield return e.Current;
        }
    }
}

/// A conversation in the program. It has the same tools and the same limits as Claude or Codex connected from outside. Lives on the window's thread.
public sealed class Chat
{
    public enum Who { User, Ai, Work, Trouble }
    public sealed class Line(Who who, string text) { public Who Who => who; public string Text { get; internal set; } = text; }

    public const string Guidance = Assistant.Guidance + " Rozmawiasz w oknie czatu w samej Zmorze. Pisz krótko i zwykłym tekstem, bez tabel i nagłówków. Nie obiecuj zmian, których nie da się zrobić narzędziami. " +
        "Gdy prośba jest jasna, od razu przygotuj propozycję. Użytkownik ogląda ją przed i po w tym samym oknie i sam ją stosuje.";
    /// Rounds of tools for one question.
    const int Most = 40;
    public const int AboutMost = 1000;

    readonly Assistant assistant;
    readonly IKeyBox keys;
    readonly Wires wires;
    readonly Notes store;
    readonly string folder, papers, launcher;
    readonly List<Line> lines = [];
    readonly List<JsonObject> history = [];
    readonly Dictionary<Plan, Standing> standing = [];
    List<string> news = [];
    CancellationTokenSource? work;
    HashSet<string>? features;
    string rules = Guidance;
    /// The session above already exists in the program's history.
    bool asked;
    DateTime heard;
    /// Raised by anything that a window shows.
    public event Action? Changed;
    /// Opens Zmora's tools for the time of a question.
    public Action<bool>? Door;
    internal IReadOnlyDictionary<Plan, string[]>? Places { get; init; }
    internal double Patience = 180;

    public IReadOnlyList<Line> Lines => lines;
    public bool Busy => work != null;
    public string Doing { get; private set; } = "";
    public int Tokens { get; private set; }
    public string Draft = "";
    public Talker Talker { get; private set; }
    public string Model { get; private set; }
    public string LimitText { get; private set; } = "";
    /// The model that really answers.
    public string Actual { get; private set; } = "";
    /// Nothing has been heard for a long time.
    public bool Quiet { get; private set; }
    public string? Session { get; private set; }
    public List<(string Id, string Title)> CodexModels { get; private set; } = [];
    public Standing? State(Plan p) => standing.GetValueOrDefault(p);
    public bool Careful { get => store["dokladnie-" + Talker.Id()] != null; set { store["dokladnie-" + Talker.Id()] = value ? "tak" : null; Tell(); } }
    public string About { get => store["o-filmach"] ?? ""; set => store["o-filmach"] = value.Length > AboutMost ? value[..AboutMost] : value; }

    /// folder: where the conversation's papers lie. launcher: the program that is started with --mcp.
    public Chat(Assistant assistant, IKeyBox keys, Notes store, string folder, string launcher, Wires? wires = null)
    {
        (this.assistant, this.keys, this.store, this.launcher, this.wires) = (assistant, keys, store, launcher, wires ?? new());
        (this.folder, papers) = (Path.Combine(folder, Tr("Czat")), Path.Combine(folder, "Polaczenie"));
        Talker = Talkers.Find(store["rozmowca"]) ?? (keys.Read(Talker.Claude.Id()) != null ? Talker.Claude : Talker.ClaudePlan);
        Model = Known(Talker, store["model-" + Talker.Id()]);
        if (Talker.Plan() == null || store["rozmowa-" + Talker.Id()] is not { } id) return;
        (Session, asked, news) = (id, true, ["Zmora była zamknięta. Montaż mógł się zmienić, więc odczytaj go ponownie."]);
    }
    static string Known(Talker t, string? m) => t == Talker.CodexPlan ? m ?? "" : t.Models().Any(x => x.Id == m) ? m! : t.Models()[0].Id;
    /// Puts words into the field, unless something is being written there. The user reads them and sends them.
    public void Suggest(string text) { if (Draft.Trim() == "") { Draft = text; Tell(); } }
    void Tell() => Changed?.Invoke();
    void Add(Who who, string text) => lines.Add(new(who, text));

    public bool HasKey(Talker t) => t.Plan() == null && keys.Read(t.Id()) != null;
    public bool Joined(Talker t) => t.Plan() is { } p ? State(p)?.Ready == true : HasKey(t);
    /// Whether anything can be asked right now.
    public bool Ready => Joined(Talker);
    public string? Program(Plan p) => p.Find(store["program-" + p.Program()], Places?.GetValueOrDefault(p));
    public void Place(Plan p, string path) => store["program-" + p.Program()] = path;
    public IEnumerable<(string Id, string Title)> Models(Talker t) => t == Talker.CodexPlan ? t.Models().Concat(CodexModels) : t.Models();
    public async Task<Standing> Check(Plan p)
    {
        var s = await p.Check(Program(p));
        if (State(p) != s) { standing[p] = s; Tell(); }
        if (p == Plan.Codex && Talker.Plan() == p && s.Ready && CodexModels.Count == 0 && Program(p) is { } path) { CodexModels = await Voice.Models(path); Tell(); }
        return s;
    }
    public void GoOn() { (Quiet, heard) = (false, DateTime.UtcNow); Tell(); }
    public void SetKey(string raw) { keys.Write(Talker.Id(), Vault.Clean(raw, Talker == Talker.Claude)); Tell(); }
    public void ForgetKey() { Stop(); keys.Write(Talker.Id(), null); Tell(); }
    /// Another model cannot go on with thoughts of the previous one, so it starts afresh.
    public void Choose(Talker t, string? m = null)
    {
        var next = m ?? Known(t, store["model-" + t.Id()]);
        if (t == Talker && next == Model) return;
        Fresh();
        (Talker, Model, Actual, LimitText, Session, asked) = (t, next, "", "", null, false);
        store["rozmowca"] = t.Id();
        store["model-" + t.Id()] = next;
        Tell();
    }
    public void Fresh()
    {
        Stop();
        lines.Clear(); history.Clear(); news = [];
        (Tokens, Session, asked) = (0, null, false);
        store["rozmowa-" + Talker.Id()] = null;
        Tell();
    }
    /// What the user did meanwhile, told with the next question.
    public void Mention(string t) { if (history.Count > 0 || asked) news.Add(t); }
    public void Stop() => work?.Cancel();
    internal static string Rules(string about) => Guidance + (Hint is { } h ? "\n" + h : "") + (about.Trim() is { Length: > 0 } a ? "\nUżytkownik napisał o swoich filmach: " + a : "");
    static string Told(List<string> news, string q) => news.Count == 0 ? q : $"[Wiadomość od Zmory: {string.Join(" ", news)}]\n{q}";

    /// A short question, to see that everything works.
    public Task Trial() { if (Busy) return Task.CompletedTask; Draft = Tr("Odpowiedz jednym krótkim zdaniem, że połączenie ze Zmorą działa. Nie używaj narzędzi."); return Send(); }
    public async Task Send()
    {
        var q = Draft.Trim();
        if (q == "" || Busy) return;
        var key = Talker.Plan() == null ? keys.Read(Talker.Id()) : "";
        if (key == null) { Tell(); return; }
        if (history.Count == 0 && !asked) rules = Rules(About);
        using var mine = work = new();
        (Draft, Doing) = ("", Tr("Myślę"));
        Add(Who.User, q);
        var (start, told) = (history.Count, news);
        news = [];
        history.Add(new() { ["role"] = "user", ["content"] = Told(told, q) });
        Tell();
        try
        {
            if (Talker.Plan() is { } p) await Visit(p, q, told, mine.Token); else await Talk(key, mine.Token);
        }
        catch (Exception e)
        {
            // An unanswered question goes away whole, so the next one starts from a complete conversation.
            if (history.Count > start) history.RemoveRange(start, history.Count - start);
            if (lines.Count > 0)
            {
                news.InsertRange(0, told);
                Add(Who.Trouble, mine.IsCancellationRequested ? Tr("Zatrzymano.") : e is Failure ? e.Message : e is HttpRequestException or TimeoutException or IOException ? Tr($"Brak połączenia z {Talker.Maker()}. Sprawdź internet.") : Tr("Coś poszło nie tak. Spróbuj ponownie."));
                if (Draft == "") Draft = q;
            }
        }
        finally { (work, Doing, Quiet) = (null, "", false); }
        Tell();
    }

    /// One question through the program of the maker, which uses Zmora's tools by itself.
    async Task Visit(Plan p, string q, List<string> told, CancellationToken stop)
    {
        history.Clear();
        if (Program(p) is not { } path) { standing[p] = new(Standing.What.Missing); throw new Failure(Tr($"Nie znaleziono programu {p.Program()}. Połącz konto ponownie.")); }
        Directory.CreateDirectory(folder);
        Directory.CreateDirectory(papers);
        string words = Path.Combine(papers, $"zasady-{p.Program()}.txt"), links = Path.Combine(papers, "narzedzia.json");
        if (!asked || !File.Exists(words)) File.WriteAllText(words, rules);
        File.WriteAllText(links, new JsonObject { ["mcpServers"] = new JsonObject { ["lumora"] = new JsonObject { ["type"] = "stdio", ["command"] = launcher, ["args"] = new JsonArray("--mcp") } } }.ToJsonString());
        if (p == Plan.Codex) features ??= Voice.Names((await Errand.Quick(path, ["features", "list"], 20)).Out);
        Door?.Invoke(true);
        try
        {
            for (var turn = 0; ; turn++)
            {
                var first = !asked;
                if (first) Session = p == Plan.Claude ? Guid.NewGuid().ToString() : null;
                var trouble = await Listen(new(p, path, Model, Careful, Session, first, Told(turn == 0 ? told : [], q), words, links, launcher, features ?? []), stop);
                if (trouble is not { } t) return;
                if (t.Kind == Voice.Trouble.Out) standing[p] = new(Standing.What.Out);
                if (t.Kind != Voice.Trouble.Gone || first || turn > 0) throw new Failure(t.Text);
                (Session, asked) = (null, false);
                store["rozmowa-" + Talker.Id()] = null;
                File.WriteAllText(words, rules = Rules(About));
                Add(Who.Work, Tr("Poprzedniej rozmowy nie ma już w historii programu. Zaczynam nową"));
            }
        }
        finally { Door?.Invoke(false); }
    }
    async Task<(Voice.Trouble Kind, string Text)?> Listen(Voice.Order o, CancellationToken stop)
    {
        stop.ThrowIfCancellationRequested();
        var e = new Errand(o.Program, o.Arguments(), folder, o.Question);
        using var end = stop.Register(e.Stop);
        heard = DateTime.UtcNow;
        Line? now = null;
        string? bad = null;
        bool done = false, money = false, cut = false;
        await using var all = e.Lines().GetAsyncEnumerator(CancellationToken.None);
        while (true)
        {
            var next = all.MoveNextAsync().AsTask();
            while (await Task.WhenAny(next, Task.Delay(1000)) != next)
                if (!Quiet && (DateTime.UtcNow - heard).TotalSeconds > Patience) { Quiet = true; Tell(); }
            if (!await next) break;
            (heard, Quiet) = (DateTime.UtcNow, false);
            foreach (var x in Voice.Read(o.Plan, all.Current))
            {
                if (money || cut || stop.IsCancellationRequested) break;
                switch (x)
                {
                    case Voice.Begin b:
                        if (b.Session != "") { (Session, asked) = (b.Session, true); store["rozmowa-" + Talker.Id()] = b.Session; }
                        if (b.Model != "") Actual = b.Model;
                        break;
                    case Voice.Paid: money = true; e.Stop(); break;
                    case Voice.NoTools: cut = true; e.Stop(); break;
                    case Voice.Says s:
                        if (s.Fresh) now = null;
                        if (s.Text == "") break;
                        if (now == null) lines.Add(now = new(Who.Ai, s.Text)); else now.Text += s.Text;
                        break;
                    case Voice.Works w: now = null; Working(w.Tool); break;
                    case Voice.Limit l: LimitText = l.Text; break;
                    case Voice.Spent s: Tokens += s.Tokens; break;
                    case Voice.Done: (done, Doing) = (true, Tr("Kończę")); break;
                    case Voice.Failed f: bad = f.Text; break;
                }
            }
            Tell();
        }
        var code = await e.Code();
        stop.ThrowIfCancellationRequested();
        if (money) { standing[o.Plan] = new(Standing.What.Paid); throw new Failure(Tr($"Program jest zalogowany kluczem API, a nie abonamentem. Zaloguj się ponownie i wybierz konto {o.Plan.Account()}.")); }
        if (cut) throw new Failure(Tr($"Program {o.Plan.Account()} nie połączył się z narzędziami Zmory. Otwórz Zmorę ponownie i spróbuj jeszcze raz."));
        if (bad != null) return Voice.Explain(o.Plan, bad == "" ? e.Said : bad, LimitText);
        return done ? null : Voice.Explain(o.Plan, e.Said == "" ? Tr($"Kod {code}.") : e.Said, LimitText);
    }
    void Working(string tool)
    {
        Doing = Title(tool);
        if (lines.LastOrDefault() is not { Who: Who.Work } l || l.Text != Doing) Add(Who.Work, Doing);
    }

    async Task Talk(string key, CancellationToken stop)
    {
        for (var k = 0; k < Most; k++)
        {
            Line? now = null;
            var r = await wires.Ask(Talker, Model, key, history, rules, t =>
            {
                if (now == null) lines.Add(now = new(Who.Ai, t)); else now.Text += t;
                Tell();
            }, stop);
            stop.ThrowIfCancellationRequested();
            Tokens += r.Tokens;
            switch (r.End)
            {
                case Reply.Ends.Refused: throw new Failure(Tr("Model odmówił odpowiedzi na to pytanie. Zapytaj inaczej."));
                case Reply.Ends.Long: throw new Failure(Tr("Odpowiedź była za długa i się urwała. Poproś o mniejszy krok."));
                case Reply.Ends.Full: throw new Failure(Tr("Rozmowa jest za długa. Zacznij nową."));
                case Reply.Ends.Done: history.AddRange(r.Kept); return;
                case Reply.Ends.Again: history.AddRange(r.Kept); continue;
            }
            if (r.Calls.Count == 0) throw new Failure(Tr("Model wysłał niepełne polecenie. Spróbuj ponownie."));
            history.AddRange(r.Kept);
            List<(Reply.Call, JsonObject)> done = [];
            foreach (var c in r.Calls)
            {
                stop.ThrowIfCancellationRequested();
                Working(c.Name);
                Tell();
                done.Add((c, c.Args == null ? Assistant.Failed("Pola narzędzia to nieprawidłowy JSON. Wyślij je ponownie.") : await assistant.Call(c.Name, c.Args)));
            }
            stop.ThrowIfCancellationRequested();
            history.AddRange(Wires.Results(Talker, done));
            Doing = Tr("Myślę");
            Tell();
        }
        throw new Failure(Tr("To zadanie ma za dużo kroków. Podziel je na mniejsze."));
    }
    static string Title(string tool) => tool switch
    {
        "odczytaj_montaz" => Tr("Czytam montaż"), "zmierz_obraz" => Tr("Mierzę obraz"), "sledz_obiekt" => Tr("Śledzę obiekt"), "sprawdz_usuniecie" => Tr("Próbuję usunąć obiekt"), "odczytaj_biblioteke" => Tr("Czytam bibliotekę"), "zmierz_filmy" => Tr("Oglądam filmy"), "pokaz_klatki_filmu" => Tr("Patrzę na klatki filmu"), "zmierz_dzwiek" => Tr("Mierzę dźwięk"), "zmierz_rytm" => Tr("Szukam rytmu"), "szukaj_dzwieku" => Tr("Szukam dźwięku"),
        "pokaz_klatki" => Tr("Patrzę na klatki"), "zaproponuj_zmiany" => Tr("Przygotowuję propozycję"), "odczytaj_luty" => Tr("Czytam listę LUT"), "odczytaj_style" => Tr("Czytam style"), "stan_propozycji" => Tr("Sprawdzam propozycję"), "zaproponuj_zasade" => Tr("Proponuję zasadę na przyszłość"), _ => Tr("Pracuję")
    };
}

/// Joins the user's subscription step by step. Finished steps are noticed by themselves.
public sealed class Joining(Plan plan, Chat chat)
{
    public enum Step { Program, Account, Test, Done }
    Errand? run;
    bool cancelled;
    public event Action? Changed;
    public Plan Plan => plan;
    public Standing? State { get; private set; }
    public bool Signing { get; private set; }
    public string Problem { get; private set; } = "";
    public string Details { get; private set; } = "";
    public Step Now => State?.Is switch { null or Standing.What.Missing => Step.Program, Standing.What.Ready => chat.Lines.Any(l => l.Who == Chat.Who.Ai) ? Step.Done : Step.Test, _ => Step.Account };

    public Task Refresh() => Signing ? Task.CompletedTask : Look();
    async Task Look()
    {
        var was = (State, Problem, Details);
        State = await chat.Check(plan);
        (Problem, Details) = State.Is switch
        {
            Standing.What.Paid => (Tr($"Zalogowano kluczem API, nie abonamentem, więc użycie jest płatne. Zaloguj się ponownie i wybierz konto {plan.Account()}."), ""),
            Standing.What.Broken => (Tr("Nie udało się sprawdzić konta. Spróbuj ponownie albo wskaż inny program."), State.Kind),
            Standing.What.Ready => ("", ""),
            _ => (Problem, Details)
        };
        if (was != (State, Problem, Details)) Changed?.Invoke();
    }
    public async Task Login()
    {
        if (Signing || chat.Program(plan) is not { } path) return;
        (Problem, Details, cancelled) = ("", "", false);
        try { run = new(path, plan == Plan.Claude ? ["auth", "login", "--claudeai"] : ["login"], Path.GetTempPath(), "", true); }
        catch (Failure f) { Problem = f.Message; Changed?.Invoke(); return; }
        Signing = true;
        Changed?.Invoke();
        var (e, late) = (run, false);
        using (new Timer(_ => { late = true; e.Stop(); }, null, 300_000, Timeout.Infinite))
        {
            var said = await Task.Run(async () => { var t = ""; await foreach (var l in e.Lines()) t += l + "\n"; return t; });
            var code = await e.Code();
            if (late) Problem = Tr("Logowanie trwało za długo. Spróbuj ponownie.");
            else if (code != 0 && !cancelled) (Problem, Details) = (Tr("Logowanie się nie udało. Spróbuj ponownie."), Plans.Hide(said + e.Said));
        }
        run = null;
        // Signing in ends when it is known which account it was.
        await Look();
        Signing = false;
        Changed?.Invoke();
    }
    /// The code goes straight to the program and is not kept anywhere.
    public void Give(string code) { if (code.Trim() is { Length: > 0 } c) run?.Send(c + "\n"); }
    public void Cancel() { cancelled = true; run?.Stop(); }
    public async Task Logout()
    {
        if (chat.Program(plan) is not { } path) return;
        chat.Fresh();
        await Errand.Quick(path, plan == Plan.Claude ? ["auth", "logout"] : ["logout"], 30);
        await Refresh();
    }
}
