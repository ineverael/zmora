using System.IO.Pipes;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Zmora.Rdzen;

/// A private pipe of this user. No network port, so web pages and other accounts cannot reach it. One request is one line.
public static class Wire
{
    /// The same in every version, so an assistant's settings never change. Tests use their own.
    public const string Name = "lumora-mcp";
    static readonly UTF8Encoding utf8 = new(false);
    internal static StreamReader Reader(Stream s) => new(s, utf8);
    internal static StreamWriter Writer(Stream s) => new(s, utf8) { AutoFlush = true, NewLine = "\n" };
    internal static string Line(JsonObject o) => o.ToJsonString(Assistant.Plain);
    internal static JsonObject? Parse(string? line)
    {
        try { return line == null ? null : JsonNode.Parse(line) as JsonObject; }
        catch (JsonException) { return null; }
    }

    /// Nothing when nobody answers.
    internal static async Task<JsonObject?> Ask(string pipe, JsonObject question, double seconds)
    {
        using var stop = new CancellationTokenSource(TimeSpan.FromSeconds(seconds));
        try
        {
            using var c = new NamedPipeClientStream(".", pipe, PipeDirection.InOut, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
            await c.ConnectAsync(500, stop.Token);
            await Writer(c).WriteLineAsync(Line(question).AsMemory(), stop.Token);
            return Parse(await Reader(c).ReadLineAsync(stop.Token)) ?? [];
        }
        catch (Exception e) when (e is IOException or TimeoutException or OperationCanceledException or UnauthorizedAccessException) { return null; }
    }
}

/// Runs inside the open Zmora.
public sealed class Server : IDisposable
{
    readonly CancellationTokenSource stop = new();
    readonly HashSet<NamedPipeServerStream> open = [];
    readonly string name;
    readonly Func<string, JsonObject, Task<JsonObject>> answer;
    const int Most = 8;

    public Server(Func<string, JsonObject, Task<JsonObject>> answer, string name = Wire.Name)
    {
        (this.answer, this.name) = (answer, name);
        try { _ = Listen(Open(PipeOptions.FirstPipeInstance)); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { throw new Failure(Tr("Inna otwarta Zmora używa już połączenia z asystentem.")); }
    }
    NamedPipeServerStream Open(PipeOptions more = 0)
    {
        lock (open)
        {
            stop.Token.ThrowIfCancellationRequested();
            var p = new NamedPipeServerStream(name, PipeDirection.InOut, Most, PipeTransmissionMode.Byte, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly | more);
            open.Add(p);
            return p;
        }
    }
    void Close(NamedPipeServerStream p) { lock (open) open.Remove(p); p.Dispose(); }

    async Task Listen(NamedPipeServerStream pipe)
    {
        while (true)
        {
            try { await pipe.WaitForConnectionAsync(stop.Token).ConfigureAwait(false); }
            catch (Exception e) when (e is IOException or OperationCanceledException or ObjectDisposedException) { Close(pipe); }
            if (stop.IsCancellationRequested) return;
            if (pipe.IsConnected) _ = Serve(pipe);
            // All places may be taken for a while.
            while (true)
                try { pipe = Open(); break; }
                catch (OperationCanceledException) { return; }
                catch (Exception e) when (e is IOException or UnauthorizedAccessException)
                {
                    try { await Task.Delay(200, stop.Token).ConfigureAwait(false); }
                    catch (OperationCanceledException) { return; }
                }
        }
    }
    async Task Serve(NamedPipeServerStream pipe)
    {
        try
        {
            var (from, to) = (Wire.Reader(pipe), Wire.Writer(pipe));
            while (await from.ReadLineAsync(stop.Token).ConfigureAwait(false) is { } line)
                await to.WriteLineAsync(Wire.Line(await Answer(Wire.Parse(line)).ConfigureAwait(false)).AsMemory(), stop.Token).ConfigureAwait(false);
        }
        catch (Exception e) when (e is IOException or OperationCanceledException or ObjectDisposedException or InvalidOperationException) { }
        finally { Close(pipe); }
    }
    async Task<JsonObject> Answer(JsonObject? q)
    {
        if (GradeText.Word(q?["narzedzie"]) is not { Length: > 0 } tool) return Assistant.Failed("Błędne zapytanie.");
        if (tool == Bridge.Listing) return new() { ["tools"] = Assistant.Tools.DeepClone() };
        return await answer(tool, q!["pola"]?.DeepClone() as JsonObject ?? []).ConfigureAwait(false);
    }
    /// The name is free again at once, for another Zmora or for the next question.
    public void Dispose()
    {
        lock (open)
        {
            stop.Cancel();
            foreach (var p in open) p.Dispose();
            open.Clear();
        }
    }
}

/// The small program an assistant starts: Zmora.exe --mcp. Speaks MCP on standard input and output and passes tool calls to the open Zmora.
public static class Bridge
{
    static readonly string[] versions = ["2025-06-18", "2025-03-26", "2024-11-05"];
    /// A question only the bridge asks. The open Zmora may be of another version, so it says what it can do.
    internal const string Listing = "lista_narzedzi";

    static JsonObject Out(JsonNode? id, string key, JsonNode v) => new() { ["jsonrpc"] = "2.0", ["id"] = id?.DeepClone(), [key] = v };
    static JsonObject Error(JsonNode? id, int code, string text) => Out(id, "error", new JsonObject { ["code"] = code, ["message"] = text });

    /// Nothing for a message that needs no answer.
    internal static async Task<JsonObject?> Answer(string line, string version, JsonArray tools, Func<string, JsonObject, Task<JsonObject>> call)
    {
        JsonNode? raw;
        try { raw = JsonNode.Parse(line); }
        catch (JsonException) { return Error(null, -32700, "Parse error"); }
        var m = raw as JsonObject;
        if (GradeText.Word(m?["method"]) is not { Length: > 0 } method) return m?["result"] != null ? null : Error(m?["id"], -32600, "Invalid Request");
        if (m!["id"] is not { } id) return null;
        var p = m["params"] as JsonObject ?? [];
        switch (method)
        {
            case "initialize":
                var asked = GradeText.Word(p["protocolVersion"]);
                return Out(id, "result", new JsonObject
                {
                    ["protocolVersion"] = versions.Contains(asked) ? asked : versions[0], ["capabilities"] = new JsonObject { ["tools"] = new JsonObject { ["listChanged"] = true } },
                    ["serverInfo"] = new JsonObject { ["name"] = "lumora", ["version"] = version }, ["instructions"] = Assistant.Guidance
                });
            case "ping": return Out(id, "result", new JsonObject());
            case "tools/list": return Out(id, "result", new JsonObject { ["tools"] = tools.DeepClone() });
            case "tools/call":
                var name = GradeText.Word(p["name"]);
                if (tools.All(t => GradeText.Word(t!["name"]) != name)) return Error(id, -32602, "Unknown tool");
                return Out(id, "result", await call(name, p["arguments"]?.DeepClone() as JsonObject ?? []));
            default: return Error(id, -32601, "Method not found");
        }
    }

    static async Task<JsonObject> Forward(string pipe, string name, JsonObject fields)
    {
        var r = await Wire.Ask(pipe, new() { ["narzedzie"] = name, ["pola"] = fields }, 180);
        return r == null ? Assistant.Failed("Zmora nie jest połączona. Poproś użytkownika, aby otworzył Zmorę i w zakładce AI włączył „Połączenie z asystentem”.") : r.Count == 0 ? Assistant.Failed("Zmora przerwała połączenie. Spróbuj ponownie.") : r;
    }

    public static async Task Run(Stream input, Stream output, string version, string pipe = Wire.Name)
    {
        var (from, to) = (Wire.Reader(input), Wire.Writer(output));
        var tools = Assistant.Tools;
        string? told = null;
        while (await from.ReadLineAsync() is { } line)
        {
            if (line == "") continue;
            var method = GradeText.Word(Wire.Parse(line)?["method"]);
            var news = false;
            if (method is "tools/list" or "tools/call")
            {
                var there = await Wire.Ask(pipe, new() { ["narzedzie"] = Listing }, 3);
                if (there?["tools"] is JsonArray { Count: > 0 } fresh) tools = fresh;
                if (method == "tools/list") told = tools.ToJsonString();
                else news = told != null && told != tools.ToJsonString();
            }
            if (await Answer(line, version, tools, (n, f) => Forward(pipe, n, f)) is { } r) await to.WriteLineAsync(Wire.Line(r));
            if (!news) continue;
            told = tools.ToJsonString();
            await to.WriteLineAsync(Wire.Line(new() { ["jsonrpc"] = "2.0", ["method"] = "notifications/tools/list_changed" }));
        }
    }
}
