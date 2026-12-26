using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace Zmora.Rdzen;

/// The chat on the user's own subscription. Zmora starts the official program of the maker, already installed and signed in on this computer.
/// It never reads, copies or stores sign-in files, tokens or passwords. The rules are those of Abonament.swift.
public enum Plan { Claude, Codex }

/// Kind: the name of the subscription when Ready, what the program said when Broken.
public sealed record Standing(Standing.What Is, string Kind = "")
{
    public enum What { Missing, Out, Paid, Ready, Broken }
    public bool Ready => Is == What.Ready;
}

public static class Plans
{
    public static readonly Plan[] All = [Plan.Claude, Plan.Codex];
    public static string Program(this Plan p) => p == Plan.Claude ? "claude" : "codex";
    public static string Maker(this Plan p) => p == Plan.Claude ? "Anthropic" : "OpenAI";
    public static string Account(this Plan p) => p == Plan.Claude ? "Claude" : "ChatGPT";
    public static Uri Help(this Plan p) => new(p == Plan.Claude ? "https://code.claude.com/docs/en/setup" : "https://developers.openai.com/codex/cli");
    public const string Install = "irm https://claude.ai/install.ps1 | iex";

    /// The program itself, not the .cmd that npm puts in the PATH: a .cmd would read our words as commands of its own.
    public static string? Find(this Plan p, string? own = null, IEnumerable<string>? places = null)
    {
        string Under(Environment.SpecialFolder f, string rest) => Path.Combine(Environment.GetFolderPath(f), rest);
        var exe = p.Program() + ".exe";
        IEnumerable<string> usual =
        [
            Under(Environment.SpecialFolder.UserProfile, @".local\bin\" + exe),
            .. (Environment.GetEnvironmentVariable("PATH") ?? "").Split(';', StringSplitOptions.RemoveEmptyEntries).Select(d => Path.Combine(d.Trim('"', ' '), exe)),
            Under(Environment.SpecialFolder.LocalApplicationData, @"Microsoft\WinGet\Links\" + exe),
            Under(Environment.SpecialFolder.ApplicationData, @"npm\node_modules\" + (p == Plan.Claude ? @"@anthropic-ai\claude-code\bin\claude.exe" : @"@openai\codex\node_modules\@openai\codex-win32-x64\vendor\x86_64-pc-windows-msvc\bin\codex.exe"))
        ];
        return (own == null ? [] : new[] { own }).Concat(places ?? usual).FirstOrDefault(f => Path.IsPathFullyQualified(f) && Runs(f));
    }
    /// npm may leave a text file under the name of a program that it did not download.
    static bool Runs(string f)
    {
        try
        {
            if (!f.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) || !File.Exists(f)) return false;
            // A shortcut of winget or of the Store.
            if (File.GetAttributes(f).HasFlag(FileAttributes.ReparsePoint)) return true;
            using var s = File.OpenRead(f);
            return s.ReadByte() == 'M' && s.ReadByte() == 'Z';
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
    }

    public static async Task<Standing> Check(this Plan p, string? path)
    {
        if (path == null) return new(Standing.What.Missing);
        var r = await Errand.Quick(path, p == Plan.Claude ? ["auth", "status"] : ["login", "status"], 20);
        return p.Read(r.Out, r.Err);
    }
    internal static Standing Read(this Plan p, string said, string err)
    {
        Standing Broken() => new(Standing.What.Broken, Hide(err == "" ? said : err));
        if (p == Plan.Claude)
        {
            if (Wire.Parse(said) is not { } d || d["loggedIn"]?.GetValueKind() is not (JsonValueKind.True or JsonValueKind.False)) return Broken();
            if (!(bool)d["loggedIn"]!) return new(Standing.What.Out);
            if (GradeText.Word(d["authMethod"]) != "claude.ai" || GradeText.Word(d["apiProvider"]) is not ("" or "firstParty")) return new(Standing.What.Paid);
            return new(Standing.What.Ready, CultureInfo.InvariantCulture.TextInfo.ToTitleCase(GradeText.Word(d["subscriptionType"])));
        }
        var t = (said + err).ToLowerInvariant();
        return t.Contains("not logged in") ? new(Standing.What.Out) : t.Contains("api key") ? new(Standing.What.Paid) : t.Contains("chatgpt") ? new(Standing.What.Ready) : Broken();
    }
    /// What a program says may be shown to the user, but without addresses and secrets.
    public static string Hide(string t)
    {
        t = Regex.Replace(t, @"\x1B\[[0-9;?]*[A-Za-z]", "");
        foreach (var p in new[] { @"https?://\S+", "sk-[A-Za-z0-9_-]+", @"[A-Za-z0-9_\-.]{40,}", @"\S+@\S+" }) t = Regex.Replace(t, p, "…");
        t = t.Trim();
        return t.Length > 600 ? t[^600..] : t;
    }
    /// Otherwise the program would quietly use a paid key instead of the subscription.
    internal static void Clean(IDictionary<string, string?> e)
    {
        string[] bad = ["ANTHROPIC_", "CLAUDE_CODE_", "OPENAI_", "CODEX_", "AWS_BEARER"];
        foreach (var k in e.Keys.ToList())
            if (!k.Equals("CODEX_HOME", StringComparison.OrdinalIgnoreCase) && (k.Equals("CLAUDECODE", StringComparison.OrdinalIgnoreCase) || bad.Any(b => k.StartsWith(b, StringComparison.OrdinalIgnoreCase)))) e.Remove(k);
        foreach (var (k, v) in new[] { ("MCP_TOOL_TIMEOUT", "600000"), ("MAX_MCP_OUTPUT_TOKENS", "100000"), ("ENABLE_TOOL_SEARCH", "false"), ("CLAUDE_CODE_DISABLE_AUTO_MEMORY", "1"), ("CLAUDE_CODE_DISABLE_CLAUDE_MDS", "1"), ("DISABLE_AUTOUPDATER", "1") }) e[k] = v;
    }
}

/// One run of a program. Its error output is always emptied, so it never stands still.
public sealed class Errand
{
    static readonly HashSet<Errand> all = [];
    static readonly UTF8Encoding utf8 = new(false);
    readonly Process process;
    readonly StringBuilder tail = new();
    readonly Task errors, over;
    public string Said { get { lock (tail) return tail.ToString(); } }

    /// keep leaves the input open for later, for example for a sign-in code.
    public Errand(string path, IEnumerable<string> args, string folder, string input = "", bool keep = false)
    {
        var s = new ProcessStartInfo(path)
        {
            WorkingDirectory = folder, UseShellExecute = false, CreateNoWindow = true, RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true,
            StandardInputEncoding = utf8, StandardOutputEncoding = utf8, StandardErrorEncoding = utf8
        };
        foreach (var a in args) s.ArgumentList.Add(a);
        Plans.Clean(s.Environment);
        try { process = Process.Start(s)!; }
        catch (Win32Exception e) { throw new Failure(Tr($"Nie można uruchomić programu {Path.GetFileName(path)}. {e.Message}")); }
        lock (all) all.Add(this);
        errors = Task.Run(async () =>
        {
            var b = new char[4096];
            while (await process.StandardError.ReadAsync(b) is > 0 and var n)
                lock (tail) { tail.Append(b, 0, n); if (tail.Length > 8000) tail.Remove(0, tail.Length - 8000); }
        });
        over = process.WaitForExitAsync().ContinueWith(_ => { lock (all) all.Remove(this); return Task.Delay(1000); }).Unwrap();
        _ = Task.Run(() => { Send(input); if (!keep) try { process.StandardInput.Close(); } catch (IOException) { } });
    }
    public void Send(string t)
    {
        try { process.StandardInput.Write(t); process.StandardInput.Flush(); }
        // The program has already ended.
        catch (Exception e) when (e is IOException or ObjectDisposedException) { }
    }
    /// A child that outlives the program cannot keep us waiting.
    public async IAsyncEnumerable<string> Lines()
    {
        while (true)
        {
            var next = process.StandardOutput.ReadLineAsync();
            if (await Task.WhenAny(next, over) != next && await Task.WhenAny(next, Task.Delay(500)) != next) yield break;
            if (await next is not { } l) yield break;
            if (l != "") yield return l;
        }
    }
    public async Task<int> Code()
    {
        await process.WaitForExitAsync();
        await Task.WhenAny(errors, Task.Delay(500));
        return process.ExitCode;
    }
    /// Together with everything it started.
    public void Stop()
    {
        try { process.Kill(true); }
        catch (Exception e) when (e is InvalidOperationException or Win32Exception or AggregateException) { }
    }
    /// Zmora is closing.
    public static void StopAll() { Errand[] a; lock (all) a = [.. all]; foreach (var e in a) e.Stop(); }

    public static Task<(int Code, string Out, string Err)> Quick(string path, IEnumerable<string> args, double seconds, string? folder = null) => Task.Run(async () =>
    {
        Errand e;
        try { e = new(path, args, folder ?? Path.GetTempPath()); }
        catch (Failure f) { return (-1, "", f.Message); }
        using var clock = new Timer(_ => e.Stop(), null, TimeSpan.FromSeconds(seconds), Timeout.InfiniteTimeSpan);
        var said = new StringBuilder();
        await foreach (var l in e.Lines()) said.Append(l).Append('\n');
        return (await e.Code(), said.ToString(), e.Said);
    });
}

/// Words of both programs in one shape.
public static class Voice
{
    public abstract record Event;
    public sealed record Begin(string Session, string Model) : Event;
    public sealed record Paid : Event;
    public sealed record NoTools : Event;
    public sealed record Says(string Text, bool Fresh) : Event;
    public sealed record Works(string Tool) : Event;
    public sealed record Limit(string Text) : Event;
    public sealed record Spent(int Tokens) : Event;
    public sealed record Done : Event;
    public sealed record Failed(string Text) : Event;

    /// first: the session is new. rules: a file with what the assistant is told. links: for Claude a file with the address of Zmora's tools. launcher: Zmora itself, for Codex.
    public sealed record Order(Plan Plan, string Program, string Model, bool Careful, string? Session, bool First, string Question, string Rules, string Links, string Launcher, IReadOnlySet<string> Features)
    {
        /// Each part is a separate argument, no shell. The question goes through the input, so it can never become an option.
        public List<string> Arguments()
        {
            if (Plan == Plan.Claude)
                return ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--tools", "", "--strict-mcp-config", "--mcp-config", Links,
                    "--allowedTools", "mcp__lumora__*", "--permission-mode", "dontAsk", "--setting-sources", "", "--disable-slash-commands",
                    "--append-system-prompt-file", Rules, "--model", Model, "--effort", Careful ? "high" : "low", First ? "--session-id" : "--resume", Session ?? ""];
            // A JSON text is also a TOML text, except for one sign.
            static string Quoted(string s) => JsonSerializer.Serialize(s, Assistant.Plain).Replace("\x7F", "");
            List<string> a = First || Session == null ? ["exec", "--json", "-s", "read-only"] : ["exec", "resume", Session, "--json", "-c", "sandbox_mode=\"read-only\""];
            a.AddRange(["--ignore-user-config", "--ignore-rules", "--skip-git-repo-check"]);
            a.AddRange(Unneeded.Where(Features.Contains).SelectMany(f => new[] { "--disable", f }));
            // Names of settings, not options of the command line: those are not the same in every version of Codex.
            foreach (var c in new[]
                     {
                         "approval_policy=\"never\"", "web_search=\"disabled\"", $"model_reasoning_effort=\"{(Careful ? "high" : "low")}\"", "mcp_servers.lumora.command=" + Quoted(Launcher), "mcp_servers.lumora.args=[\"--mcp\"]", "mcp_servers.lumora.required=true",
                         "mcp_servers.lumora.default_tools_approval_mode=\"approve\"", "mcp_servers.lumora.tool_timeout_sec=600", "developer_instructions=" + Quoted(File.ReadAllText(Rules) + Scripts)
                     }) a.AddRange(["-c", c]);
            if (Model != "") a.AddRange(["-m", Model]);
            a.Add("-");
            return a;
        }
    }
    /// Models of ChatGPT call every tool, also Zmora's, from short scripts. That is why code_mode_host has to stay on: it runs them, without files and network.
    const string Scripts = "\n\nNarzędzia Zmory wywołujesz w exec jako tools.mcp__lumora__NAZWA({...}), np. await tools.mcp__lumora__odczytaj_montaz({}). Są tam zawsze, nawet gdy brakuje ich w opisie exec: pełną listę daje ALL_TOOLS. Klatki pokaż sobie przez image(...) na elementach content typu image. Innych narzędzi nie używaj.";
    /// Everything of Codex that montage does not need. Only names the user's version knows are passed on.
    static readonly string[] Unneeded = ["shell_tool", "unified_exec", "view_image", "image_generation", "apps", "plugins", "remote_plugin", "browser_use", "browser_use_external", "browser_use_full_cdp_access", "in_app_browser",
        "computer_use", "hooks", "goals", "multi_agent", "multi_agent_v2", "tool_suggest", "skill_mcp_dependency_install", "workspace_dependencies", "shell_snapshot", "sleep_tool"];
    internal static HashSet<string> Names(string list) => [.. list.Split('\n').Select(l => l.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).FirstOrDefault()).OfType<string>()];

    static string W(JsonNode? n) => GradeText.Word(n);
    static int Sum(JsonNode? u, params string[] keys) => keys.Sum(k => (u as JsonObject)?[k] is { } n && n.GetValueKind() == JsonValueKind.Number ? (int)n.GetValue<double>() : 0);
    static double? Real(JsonNode? n) => n?.GetValueKind() == JsonValueKind.Number ? n.GetValue<double>() : null;
    static bool Yes(JsonNode? n) => n?.GetValueKind() == JsonValueKind.True;
    static string Tool(string n) => n.Split("__")[^1];

    public static List<Event> Read(Plan p, string line) => Wire.Parse(line) is not { } d ? [] : p == Plan.Claude ? Claude(d) : Codex(d);
    static List<Event> Claude(JsonObject d)
    {
        List<Event> o = [];
        switch (W(d["type"]))
        {
            case "system" when W(d["subtype"]) == "init":
                o.Add(new Begin(W(d["session_id"]), W(d["model"])));
                if (W(d["apiKeySource"]) is not ("" or "none")) o.Add(new Paid());
                if (d["mcp_servers"] is JsonArray s && !s.Any(x => W(x?["name"]) == "lumora" && W(x?["status"]) != "failed")) o.Add(new NoTools());
                break;
            case "stream_event" when d["parent_tool_use_id"] == null && d["event"] is JsonObject e:
                if (W(e["type"]) == "content_block_start" && e["content_block"] is JsonObject b)
                {
                    if (W(b["type"]) == "text") o.Add(new Says(W(b["text"]), true));
                    if (W(b["type"]) == "tool_use") o.Add(new Works(Tool(W(b["name"]))));
                }
                if (W(e["type"]) == "content_block_delta" && e["delta"] is JsonObject x && W(x["type"]) == "text_delta") o.Add(new Says(W(x["text"]), false));
                break;
            case "rate_limit_event":
                if (d["rate_limit_info"] is JsonObject i && LimitText(i, TimeZoneInfo.Local) is { } t) o.Add(new Limit(t));
                break;
            case "result":
                if (d["usage"] is JsonObject u) o.Add(new Spent(Sum(u, "input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens", "output_tokens")));
                // An expired sign-in or a used up limit can still call itself a success.
                if (Yes(d["is_error"]) || W(d["subtype"]) is not ("" or "success")) o.Add(new Failed(string.Join(" ", new[] { W(d["result"]) }.Concat((d["errors"] as JsonArray ?? []).Select(W)).Where(z => z != ""))));
                else o.Add(new Done());
                break;
        }
        return o;
    }
    internal static string? LimitText(JsonObject i, TimeZoneInfo zone)
    {
        var w = (i["unifiedWindows"] as JsonObject ?? []).Select(p => (p.Key, V: p.Value as JsonObject ?? [])).ToList();
        var one = w.Count == 0 ? i : w.FirstOrDefault(p => p.Key == "five_hour").V ?? w.MaxBy(p => Real(p.V["utilization"]) ?? 0).V;
        if (Real(one["utilization"]) is not { } u || !double.IsFinite(u) || u < 0) return null;
        var t = Tr($"Limit: {(int)Math.Round(Math.Min(u, 1) * 100)}%");
        if (Real(one["resetsAt"]) is > 1_000_000_000 and < 100_000_000_000 and var s) t += Tr(", odnowi się o ") + TimeZoneInfo.ConvertTime(DateTimeOffset.FromUnixTimeSeconds((long)s), zone).ToString("H:mm", CultureInfo.InvariantCulture);
        return t;
    }
    static List<Event> Codex(JsonObject d)
    {
        var i = d["item"] as JsonObject ?? [];
        switch (W(d["type"]))
        {
            case "thread.started": return [new Begin(W(d["thread_id"]), "")];
            case "item.started": return W(i["type"]) == "mcp_tool_call" ? [new Works(Tool(W(i["tool"])))] : [];
            case "item.completed":
                if (W(i["type"]) == "error" && W(i["message"]).Contains("code mode is unavailable", StringComparison.OrdinalIgnoreCase)) return [new NoTools()];
                return W(i["type"]) == "agent_message" ? [new Says(W(i["text"]), true)] : [];
            case "turn.completed": return [new Spent(Sum(d["usage"], "input_tokens", "output_tokens")), new Done()];
            case "turn.failed": return [new Failed(W((d["error"] as JsonObject)?["message"]))];
            // Codex also reports a broken line this way and then goes on by itself.
            case "error": return W(d["message"]).Contains("reconnecting", StringComparison.OrdinalIgnoreCase) ? [] : [new Failed(W(d["message"]))];
            default: return [];
        }
    }

    public enum Trouble { Gone, Out, Other }
    internal static (Trouble Kind, string Text) Explain(Plan p, string raw, string limit)
    {
        bool Has(params string[] all) => all.Any(a => raw.Contains(a, StringComparison.OrdinalIgnoreCase));
        if (Has("no conversation found", "no rollout found", "thread not found", "session not found")) return (Trouble.Gone, Tr("Nie udało się zacząć rozmowy. Spróbuj ponownie."));
        if (Has("not logged in", "please run /login", "oauth token", "invalid authentication", "401 unauthorized", "refresh token", "sign in again")) return (Trouble.Out, Tr($"Logowanie wygasło. Zaloguj się ponownie na konto {p.Account()}."));
        if (Has("hit your", "limit reached", "usage limit", "rate limit", "out of extra usage")) return (Trouble.Other, Tr($"Limit abonamentu {p.Account()} jest wyczerpany. ") + (limit == "" ? Plans.Hide(raw) : limit + "."));
        if (Has("selected model", "model is not", "model_not_found", "not supported when using codex with a chatgpt")) return (Trouble.Other, Tr("Twój plan nie obejmuje tego modelu. Wybierz w menu ") + (p == Plan.Claude ? "Sonnet." : Tr("„Domyślny”.")));
        if (Has("prompt is too long", "context window")) return (Trouble.Other, Tr("Rozmowa jest za długa. Zacznij nową."));
        return (Trouble.Other, Tr($"Program {p.Account()} przerwał odpowiedź. ") + Plans.Hide(raw));
    }

    /// The models this account may use. Nothing when the program does not say.
    public static Task<List<(string Id, string Title)>> Models(string program) => Task.Run(async () =>
    {
        Errand e;
        try { e = new(program, ["app-server"], Path.GetTempPath(), "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"clientInfo\":{\"name\":\"lumora\",\"version\":\"1\"}}}\n{\"jsonrpc\":\"2.0\",\"method\":\"initialized\"}\n{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"model/list\",\"params\":{}}\n", true); }
        catch (Failure) { return []; }
        using var clock = new Timer(_ => e.Stop(), null, 15000, Timeout.Infinite);
        try
        {
            await foreach (var l in e.Lines()) if (Wire.Parse(l) is { } d && Real(d["id"]) == 2) return Listed(d);
            return [];
        }
        finally { e.Stop(); }
    });
    internal static List<(string Id, string Title)> Listed(JsonObject d) =>
        [.. ((d["result"] as JsonObject)?["data"] as JsonArray ?? []).OfType<JsonObject>().Where(x => !Yes(x["hidden"]) && W(x["id"]) != "").Select(x => (W(x["id"]), (W(x["displayName"]) is { Length: > 0 } t ? t : W(x["id"])) + (Yes(x["isDefault"]) ? Tr(", domyślny") : "")))];
}
