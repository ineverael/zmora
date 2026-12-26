using System.Diagnostics;
using System.IO.Pipelines;
using System.Text.Json.Nodes;
using Zmora.Rdzen;

namespace Zmora.Testy;

/// The assistant's tools on real films, without a window and without any AI.
static class AsystentTest
{
    static readonly string dir = Directory.CreateTempSubdirectory("zmora-ai-").FullName;

    internal sealed class Host : IAssistantHost
    {
        public Montage Montage = Montage.Empty;
        public readonly (double, double)? Range = null;
        public HashSet<string> Shared = [];
        public Proposal? Last;
        public List<string> Said = [];
        public Reach Reach() => new(Montage, Range, Shared);
        public bool FramesAllowed { get; set; }
        public (Guid Id, Proposal.State State)? Decision => Last is { } p ? (p.Id, Proposal.State.Czeka) : null;
        public IReadOnlyList<Part> Skipped => [];
        public void Receive(Proposal p) => Last = p;
        public void Log(string text) => Said.Add(text);
        public IReadOnlyList<LutShelf.Item> Luts => [];
        public StyleShelf Styles { get; } = new(Path.Combine(dir, "style"));
        public Habits Habits { get; } = new(Path.Combine(dir, "zasady.json"));
        public SoundShelf Sounds { get; set; } = new(Path.Combine(dir, "Dzwieki"));
        public void Found(IReadOnlyList<SoundShelf.Found> list, string words) { }
    }

    internal static string Make(string name, string args)
    {
        var path = Path.Combine(dir, name);
        using var p = Process.Start(new ProcessStartInfo("ffmpeg", $"-hide_banner -v error -y {args} \"{path}\"") { UseShellExecute = false })!;
        p.WaitForExit();
        Check.That(p.ExitCode == 0, "ffmpeg nie zrobił pliku " + name);
        return path;
    }
    static JsonObject Json(string s) => (JsonObject)JsonNode.Parse(s)!;

    public static void Run()
    {
        try { Tools().GetAwaiter().GetResult(); Wires().GetAwaiter().GetResult(); Talks().GetAwaiter().GetResult(); Programs().GetAwaiter().GetResult(); }
        finally { Directory.Delete(dir, true); }
    }

    static async Task Tools()
    {
        const string sound = "-f lavfi -i \"sine=440:r=44100:d=6\" -shortest";
        var warm = Nagranie.Probe(Make("cieply.mp4", $"-f lavfi -i color=0xC08050:s=640x360:r=30:d=6 {sound} -c:v libx264 -pix_fmt yuv420p -colorspace bt709 -c:a aac"));
        var cold = Nagranie.Probe(Make("zimny.mp4", $"-f lavfi -i testsrc2=s=640x360:r=30:d=6 {sound} -c:v libx264 -pix_fmt yuv420p -colorspace bt709 -c:a aac"));
        var song = Nagranie.Probe(Make("piosenka.m4a", "-f lavfi -i \"aevalsrc=0.5*sin(2000*PI*t)*lt(mod(t\\,1)\\,0.1):s=44100:d=20\" -c:a aac"));
        var h = new Host { Montage = (new Montage([new(warm, new()), new(cold, new())]) with { Library = [warm, cold], Music = [song] }).AddOverlay(cold, 0, 2, 7, out _), Shared = [warm.Path, cold.Path, song.Path] };
        h.Montage = h.Montage.AddMusic(song, 0, out _);
        using var a = new Assistant(h);

        async Task<JsonObject> Raw(string name, string fields = "{}") => await a.Call(name, Json(fields));
        async Task<JsonObject> Ok(string name, string fields = "{}")
        {
            var r = await Raw(name, fields);
            var text = (string)r["content"]![0]!["text"]!;
            Check.That(r["isError"] == null, $"{name} {fields}: {text}");
            return Json(text);
        }
        async Task No(string name, string fields, string word)
        {
            var r = await Raw(name, fields);
            var text = (string)r["content"]![0]!["text"]!;
            Check.That(r["isError"] != null && text.Contains(word), $"{name} {fields} miało być odrzucone ({word}): {text}");
        }

        // Every tool has a schema that is complete, and none is left without code.
        Check.That(Assistant.Tools.Count == 16 && Assistant.Tools.All(t => t!["inputSchema"]!["type"] != null), "lista narzędzi");
        var read = await Ok("odczytaj_montaz");
        var v = (string)read["wersja"]!;
        var labels = read["elementy"]!.AsArray().Select(e => (string)e!["element"]!).ToList();
        Check.That(labels.SequenceEqual(["1", "2", "P1", "D1"]) && !read.ToJsonString().Contains("cieply") && !read.ToJsonString().Contains(dir.Replace("\\", "\\\\")), "odczyt montażu: " + string.Join(" ", labels));
        string With(string more) => $"{{\"wersja\":\"{v}\",{more}}}";

        await No("odczytaj_montaz", "{\"cos\":1}", "Nieznane pole");
        await No("usun_wszystko", "{}", "Nieznane narzędzie");
        await No("zmierz_obraz", "{\"wersja\":\"stara\"}", "odczytaj_montaz");

        // Measurements: the warm clip is warm, a trial changes the numbers and not the montage.
        var seen = await Ok("zmierz_obraz", With("\"elementy\":[\"1\"],\"siatka\":true"));
        var first = seen["pomiary"]![0]!;
        Check.That((double)first["cieplo_r_minus_b"]! > 0.3 && first["strefy"]!.AsArray().Count == 12, "ciepłe ujęcie: " + first.ToJsonString());
        var before = h.Montage;
        var tried = await Ok("zmierz_obraz", With("\"elementy\":[\"1\"],\"korekcja\":{\"temperatura\":-0.8}"));
        Check.That((double)tried["pomiary"]![0]!["cieplo_r_minus_b"]! < (double)first["cieplo_r_minus_b"]! - 0.05 && h.Montage == before, "próba koloru");
        var against = await Ok("zmierz_obraz", With("\"elementy\":[\"1\"],\"odniesienie\":\"2\""));
        Check.That(against["pomiary"]![0]!["roznica_do_odniesienia"] != null, "różnica do odniesienia");
        Check.That((await Ok("zmierz_obraz", With("\"elementy\":[\"2\"],\"przebieg\":true")))["przebieg"]!.AsArray().Count > 10, "przebieg ruchu");
        await No("zmierz_obraz", With("\"elementy\":[\"D1\"]"), "obrazem");
        await No("zmierz_obraz", With("\"korekcja\":{\"jasnosc\":1}"), "");

        var peaks = await Ok("zmierz_dzwiek", With("\"utwory\":[\"M1\"]"));
        Check.That(peaks["pomiary"]!.AsArray().Count == 1, "dźwięk: " + peaks.ToJsonString());
        // The song beats once a second. Its times are those of the axis, also after a move.
        List<double> Beats_(JsonObject o) => [.. o["uderzenia_s"]!.AsArray().Select(x => (double)x!)];
        var whole = await Ok("zmierz_rytm", With("\"utwor\":\"M1\""));
        var beat = Beats_(whole);
        Check.That(beat.Count >= 18 && beat.Zip(beat.Skip(1)).All(p => Math.Abs(p.Second - p.First - (beat[1] - beat[0])) < 0.05) && whole["tempo"] != null, "rytm utworu: " + whole.ToJsonString());
        var some = Beats_(await Ok("zmierz_rytm", With("\"utwor\":\"M1\",\"od\":6,\"do\":16")));
        Check.That(some.Count >= 6 && some.All(t => t >= 5.99 && t < 16), "rytm części utworu");
        Check.That(Beats_(await Ok("zmierz_rytm", With("\"element\":\"D1\""))).All(t => t < h.Montage.Length), "rytm muzyki na osi");
        await No("zmierz_rytm", With("\"utwor\":\"M7\""), "M7");
        await No("zmierz_rytm", With("\"utwor\":\"M1\",\"element\":\"D1\""), "nie oba");
        await No("zmierz_rytm", With("\"element\":\"D1\",\"od\":1"), "utwor");
        await No("zmierz_rytm", With("\"utwor\":\"M1\",\"od\":3,\"do\":4"), "2 s");
        Check.That((await Ok("zmierz_rytm", With("\"element\":\"2\"")))["rytm"] is { } none && (string)none! == "nie wykryto" && (bool)read["rytm"]!["wystukany"]! == false, "brak rytmu");
        h.Montage = before.Tap(new Tap(1, true, null)).Tap(new Tap(2.5, false, null)) with { Metro = new(60, 0.2) };
        var tact = (await Ok("odczytaj_montaz"))["rytm"]!;
        Check.That((bool)tact["wystukany"]! && (double)tact["metronom_bpm"]! == 60 && tact["uderzenia_s"]!.AsArray().Count == 2 + h.Montage.Metro!.Beats(h.Montage.Length).Count, "rytm w odczycie: " + tact.ToJsonString());
        h.Montage = before;
        Check.That((await Ok("odczytaj_biblioteke"))["filmy"]!.AsArray().Count == 2, "biblioteka");
        JsonObject films;
        do films = await Ok("zmierz_filmy", With("\"filmy\":[]")); while (films["w_toku"]!.AsArray().Count > 0);
        Check.That(films["filmy"]!.AsArray().All(f => f!["fragmenty"]!.AsArray().Count > 0), "pomiar filmów: " + films.ToJsonString());

        // Pictures only with consent.
        await No("pokaz_klatki", With("\"element\":\"1\""), "zgody");
        await No("pokaz_klatki_filmu", With("\"film\":\"F1\",\"czasy\":[1]"), "zgody");
        h.FramesAllowed = true;
        foreach (var (tool, fields) in new[] { ("pokaz_klatki", "\"element\":\"2\",\"czasy\":[0.5,4]"), ("pokaz_klatki", "\"element\":\"2\",\"zlozona\":true,\"liczba\":2"), ("pokaz_klatki_filmu", "\"film\":\"F1\",\"czasy\":[1,3]") })
        {
            var all = (await Raw(tool, With(fields)))["content"]!.AsArray();
            Check.That(all.Count == 4 && Convert.FromBase64String((string)all[1]!["data"]!) is [0xFF, 0xD8, ..], $"{tool} {fields}: {all[0]}");
        }
        await No("pokaz_klatki", With("\"element\":\"2\",\"czasy\":[2]"), "zasłania");
        Check.That((await Ok("odczytaj_style"))["style"]!.AsArray().Count == Style.Built.Count(), "style");
        await No("odczytaj_luty", "{}", "LUT");

        // Every kind of change is read and worked out at least once.
        string Plan(string changes) => With($"\"tytul\":\"Próba\",\"uzasadnienie\":\"bo tak\",\"zmiany\":[{changes}]");
        string[] good =
        [
            "{'typ':'kolor','element':'1','korekcja':{'ekspozycja':0.3},'korekcja_koniec':{'ekspozycja':0.6}}", "{'typ':'dzwiek','element':'1','glosnosc':0.5,'narastanie':0.5}", "{'typ':'usun_fragment','element':'1','od':1,'do':2}", "{'typ':'usun_ujecie','element':'P1'}",
            "{'typ':'predkosc','element':'1','odcinki':[{'od':1,'do':3,'start':1,'koniec':2,'smuga':0.5}]}", "{'typ':'predkosc','element':'D1','start':1,'koniec':2}", "{'typ':'kadr','element':'1','kadr':{'powiekszenie':1.2},'kadr_koniec':{'powiekszenie':1.4,'srodek_x':0.6}}",
            "{'typ':'format','format':'9:16'}", "{'typ':'klatki_filmu','kl_na_s':60}", "{'typ':'dodaj','film':'F2','od':1,'do':3}", "{'typ':'dodaj_muzyke','utwor':'M1','od':2,'do':8,'start_na_osi':1,'zastap':'D1'}", "{'typ':'rozmycie','element':'2','smuga':0.5}",
            "{'typ':'podzial','element':'1','uklad':'2_rzedy','linia':4,'kolor_linii':'bialy','pola':[{'film':'F1','od':0},{'film':'F2','od':0,'kadr':{'powiekszenie':1.5}}]}", "{'typ':'napis','element':'1','tekst':'Dzień dobry','od':1,'do':3,'miejsce':'gora','kolor_napisu':'zloty'}",
            "{'typ':'przejscie','element':'2','rodzaj':'przenikanie','dlugosc':0.4}", "{'typ':'znacznik','element':'1','od':2,'nazwa':'tu'}", "{'typ':'styl','caly_film':true,'styl':'" + Style.Built.First().Id + "','sila':0.7}", "{'typ':'zapisz_wersje','element':'1','nazwa':'przed'}",
            "{'typ':'plynnie','element':'1'}", "{'typ':'wiatr','element':'1','sila':0.5}", "{'typ':'fragment_eksportu','od':1,'do':3}", "{'typ':'sciszanie','element':'D1','sila':0.7}", "{'typ':'tylko_do_montazu','element':'D1'}", "{'typ':'zamien','element':'1','z':'2'}", "{'typ':'metronom','tempo_bpm':100,'pierwszy_s':0.5,'takt':3}", "{'typ':'podmien','element':'1','film':'F2','od':0}", "{'typ':'pasy','element':'1','od':1,'do':4,'wysokosc':'kinowe'}", "{'typ':'transformacja','element':'P1','rog':'prawy_dolny','skala':0.35}",
            "{'typ':'sciezka','element':'P1','na_sciezke':2}", "{'typ':'wlacz_sciezke','element':'P1','wlacz':false}", "{'typ':'zablokuj_sciezke','element':'P1'}", "{'typ':'krzywa','element':'1','krzywa':'bohater'}", "{'typ':'przesun_zawartosc','element':'P1','o_s':1}",
            "{'typ':'efekt','elementy':['1','2'],'nazwa_efektu':'snieg','sila':0.5,'strona':-0.5,'za_osoba':true}"
        ];
        foreach (var g in good)
        {
            h.Last = null;
            var done = await Ok("zaproponuj_zmiany", Plan(g.Replace('\'', '"')));
            var p = h.Last ?? throw new Exception("brak propozycji: " + g);
            Check.That(p.Result != h.Montage && p.Lines.Count > 0 && h.Montage == before && (string)done["propozycja"]! == p.Id.ToString(), "propozycja: " + g);
            Slowa.Speak(true);
            var foreign = p.Lines.Select(Line).Where(l => l.Split('“', '”').Where((_, k) => k % 2 == 0).Any(x => x.Any("ąćęłńóśźżŁŚŻ„".Contains))).ToList();
            Slowa.Speak(false);
            Check.That(foreign.Count == 0, "wiersze po angielsku: " + string.Join(" | ", foreign));
            // The user sees whole lines, not cut ones.
            Check.That(!p.Shown.Any(s => p.Lines.Any(l => l.Length > s.Length && l.StartsWith(s))), "ucięte wiersze: " + string.Join(" | ", p.Shown));
            // Whatever is proposed can be shown on the axis, kept in the history and written to a file.
            var marks = Planned.Between(p.Base, p.Result);
            Check.That(marks.All(x => x.From >= 0 && x.To >= x.From && x.Text != ""), "różnice: " + g);
            var after = Montage.Remembering(p);
            var file = Path.Combine(dir, "p.lumora");
            var back = Projekt.Build(Projekt.Write(after, file), file).Montage;
            Check.That(back.Past.Count == 1 && back.Past[0].Title == "Próba" && Montage.Before(back.Past[0], file, back).Clips.Count == h.Montage.Clips.Count, "historia w pliku: " + g);
        }
        foreach (var (bad, word) in new[]
                 {
                     ("{'typ':'wybuch'}", "Dozwolone typy"), ("{'typ':'usun_dzwiek','element':'D1'}", "otoczenia"), ("{'typ':'kolor','element':'9','korekcja':{'ekspozycja':1}}", "9"), ("{'typ':'kolor','element':'1','korekcja':{'ekspozycja':99}}", "ekspozycja"), ("{'typ':'usun_fragment','element':'1','od':5,'do':50}", ""),
                     ("{'typ':'dodaj','film':'F7','od':0,'do':1}", "F7"), ("{'typ':'efekt','element':'1','nazwa_efektu':'blysk','chwile_s':[1,1.1]}", "0,34"), ("{'typ':'efekt','element':'1','nazwa_efektu':'blysk','za_osoba':true}", "za_osoba"), ("{'typ':'napis','element':'1','od':1,'do':3}", "tekst"), ("{'typ':'dzwiek','element':'1','glosnosc':0.5,'plik':'x'}", "ma pola"),
                     ("{'typ':'metronom','tempo_bpm':5}", "tempo_bpm"), ("{'typ':'dopasuj_muzyke','element':'1'}", "nie muzyka"), ("{'typ':'sciszanie','element':'1','sila':0.5}", "nie muzyka"), ("{'typ':'wiatr','element':'1','sila':-1}", "sila"), ("{'typ':'fragment_eksportu','od':3,'do':3}", "0,1 s"), ("{'typ':'dopasuj_muzyke','element':'D9'}", "D9"),
                     ("{'typ':'kolor','element':'1','korekcja_koniec':{'lut':'L1'}}", "LUT")
                 }) await No("zaproponuj_zmiany", Plan(bad.Replace('\'', '"')), word);
        // A song cut to the length of the film.
        var long_ = Nagranie.Probe(Make("dluga.m4a", "-f lavfi -i \"aevalsrc=0.6*sin(440*PI*t)*exp(-9*mod(t\\,0.5))+0.3*sin(160*PI*t)*exp(-6*mod(t\\,2)):s=44100:d=60\" -c:a aac"));
        h.Montage = new Montage([.. Enumerable.Range(0, 5).Select(_ => new Clip(warm, new()))]).AddMusic(long_, 0, out _);
        v = (string)(await Ok("odczytaj_montaz"))["wersja"]!;
        await Ok("zaproponuj_zmiany", Plan("{\"typ\":\"dopasuj_muzyke\",\"element\":\"D1\"}"));
        var tail = h.Last!.Result.Layers[^1];
        Check.That(h.Last.Result.Layers.Count > 1 && Math.Abs(tail.At + tail.Clip.Length - 30) < 1.5 && Math.Abs(tail.Clip.End - 60) < 1 && h.Last.Lines.Single().StartsWith("Muzyka D1 • dopasowana"), "dopasowana muzyka: " + string.Join(" ", h.Last.Result.Layers.Select(l => $"{l.At:0.00}+{l.Clip.Length:0.00}")));
        h.Montage = before;
        v = (string)read["wersja"]!;
        Check.That((string)(await Ok("stan_propozycji"))["stan"]! == "czeka", "stan propozycji");

        // The colour can be taken back after later cuts.
        await Ok("zaproponuj_zmiany", Plan("{\"typ\":\"kolor\",\"element\":\"1\",\"korekcja\":{\"ekspozycja\":1}}"));
        var red = Montage.Remembering(h.Last!);
        var cut = red.Do(Cut.Split, 2).Do(Cut.Split, 4);
        var plain = cut.Uncolour(red.Past[0], Montage.Before(red.Past[0], null, red), out var n);
        Check.That(n == 3 && plain.Clips.Take(3).All(c => c.Grade == new Grade()) && plain.Clips.Count == cut.Clips.Count, $"przywrócony kolor: {n}");
        Check.That(red.FirstChange(h.Montage) == 0 && h.Last!.Result.FirstChange(h.Last.Base) == 0, "pierwsza zmiana");
        // The version does not depend on the history, the library is not a change either.
        Check.That(new Reach(red with { Past = [] }, null, h.Shared).Revision == new Reach(red, null, h.Shared).Revision && new Reach(red, null, h.Shared).Revision != v, "wersja montażu");
        var marked = Planned.Between(h.Montage, h.Montage.Do(Cut.Last, 4));
        Check.That(marked.Any(x => x.Kind == Planned.What.Removed && Math.Abs(x.From - 4) < 0.05 && Math.Abs(x.To - 6) < 0.05), "wycięty kawałek na osi: " + string.Join(" ", marked));
        Check.That(Planned.Between(h.Montage, h.Montage).Count == 0, "różnice bez zmian");

        // Habits.
        await Ok("zaproponuj_zasade", "{\"zasada\":\"Mało przejść\",\"powod\":\"tak mówi\"}");
        await No("zaproponuj_zasade", "{\"zasada\":\"Inna zasada\"}", "czeka");
        Check.That(h.Habits.Decide(h.Habits.Offer!.Id, true) && (await Ok("odczytaj_montaz"))["zasady_uzytkownika"]!.AsArray().Count == 1 && new Habits(Path.Combine(dir, "zasady.json")).All.Count == 1, "zasady");
        await No("zaproponuj_zasade", "{\"zasada\":\"mało przejść\"}", "już na liście");
        h.Habits.Suggest("Głośna muzyka", "");
        h.Habits.Decide(h.Habits.Offer!.Id, false);
        await No("zaproponuj_zasade", "{\"zasada\":\"Głośna muzyka\"}", "nie chce");
        Console.WriteLine($"OK • asystent: {Assistant.Tools.Count} narzędzi, {good.Length} rodzajów zmian, historia, zasady");
    }

    /// The bridge as an assistant sees it: MCP lines in, MCP lines out, the open Zmora behind a pipe.
    static async Task Wires()
    {
        var name = "zmora-test-" + Guid.NewGuid().ToString("N");
        Pipe into = new(), outof = new();
        var bridge = Bridge.Run(into.Reader.AsStream(), outof.Writer.AsStream(), "9.9", name);
        using var from = new StreamReader(outof.Reader.AsStream());
        var to = new StreamWriter(into.Writer.AsStream()) { AutoFlush = true, NewLine = "\n" };
        async Task<JsonObject> Ask(string line) { await to.WriteLineAsync(line); return Json((await from.ReadLineAsync().WaitAsync(TimeSpan.FromSeconds(10)))!); }

        var hello = await Ask("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2025-03-26\"}}");
        Check.That((string)hello["result"]!["protocolVersion"]! == "2025-03-26" && (string)hello["result"]!["serverInfo"]!["name"]! == "lumora", "powitanie mostu");
        await to.WriteLineAsync("{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}");
        Check.That((int)(await Ask("to nie json"))["error"]!["code"]! == -32700 && (int)(await Ask("{\"id\":2,\"method\":\"cos\"}"))["error"]!["code"]! == -32601, "błędy mostu");
        var alone = await Ask("{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"odczytaj_montaz\"}}");
        Check.That((bool)alone["result"]!["isError"]! && ((string)alone["result"]!["content"]![0]!["text"]!).Contains("nie jest połączona"), "most bez Zmory");

        using (var server = new Server((tool, fields) => Task.FromResult(new JsonObject { ["content"] = new JsonArray(new JsonObject { ["type"] = "text", ["text"] = $"{tool} zażółć {fields.Count}" }) }), name))
        {
            try { using var second = new Server((_, _) => Task.FromResult(new JsonObject()), name); Check.That(false, "dwie Zmory na jednym połączeniu"); }
            catch (Failure e) { Check.That(e.Message.StartsWith("Inna otwarta Zmora"), e.Message); }
            Check.That((await Ask("{\"id\":4,\"method\":\"tools/list\"}"))["result"]!["tools"]!.AsArray().Count == Assistant.Tools.Count, "lista przez most");
            for (var k = 0; k < 20; k++)
            {
                var r = await Ask("{\"id\":\"x\",\"method\":\"tools/call\",\"params\":{\"name\":\"zmierz_obraz\",\"arguments\":{\"wersja\":\"1\"}}}");
                Check.That((string)r["id"]! == "x" && (string)r["result"]!["content"]![0]!["text"]! == "zmierz_obraz zażółć 1", "wywołanie przez most: " + r.ToJsonString());
            }
            Check.That((int)(await Ask("{\"id\":5,\"method\":\"tools/call\",\"params\":{\"name\":\"rm\"}}"))["error"]!["code"]! == -32602, "nieznane narzędzie w moście");
        }
        for (var k = 0; k < 50; k++) { using var again = new Server((_, _) => Task.FromResult(new JsonObject()), name); if (k % 5 == 0) await Ask("{\"id\":6,\"method\":\"tools/list\"}"); }
        into.Writer.Complete();
        await bridge.WaitAsync(TimeSpan.FromSeconds(10));
        Console.WriteLine("OK • most do asystenta");
    }

    /// Answers prepared in advance, and what was asked.
    sealed class Net : HttpMessageHandler
    {
        public readonly Queue<(int Code, string Body)> Next = [];
        public readonly List<(HttpRequestMessage Request, JsonObject Body)> Asked = [];
        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage r, CancellationToken stop)
        {
            Asked.Add((r, Json(await r.Content!.ReadAsStringAsync(stop))));
            var (code, body) = Next.Dequeue();
            return new((System.Net.HttpStatusCode)code) { Content = body == "cisza" ? new StreamContent(new Silent()) : new StringContent(body) };
        }
    }
    /// A server that says nothing until it is hung up on.
    sealed class Silent : MemoryStream
    {
        readonly TaskCompletionSource<int> end = new();
        public override bool CanRead => true;
        public override ValueTask<int> ReadAsync(Memory<byte> b, CancellationToken stop = default) => new(end.Task);
        public override Task<int> ReadAsync(byte[] b, int o, int n, CancellationToken stop) => end.Task;
        public override Task CopyToAsync(Stream s, int n, CancellationToken stop) => end.Task;
        protected override void Dispose(bool all) { end.TrySetException(new ObjectDisposedException("x")); base.Dispose(all); }
    }
    sealed class Box : Dictionary<string, string>, IKeyBox
    {
        public string? Read(string name) => this.GetValueOrDefault(name);
        public void Write(string name, string? key) { if (key == null) Remove(name); else this[name] = key; }
    }
    static string Stream(params string[] events) => string.Join("", events.Select(e => $"event: x\ndata: {e.Replace('\'', '"')}\n\n"));

    /// The chat on a key, with both makers, without the internet.
    static async Task Talks()
    {
        const string claudeKey = "sk-ant-0123456789012345678901234567890", openKey = "sk-proj-0123456789012345678901234567890";
        var h = new Host();
        using var a = new Assistant(h);
        var (net, box, notes) = (new Net(), new Box(), new Notes(Path.Combine(dir, "u.json")));
        var c = new Chat(a, box, notes, dir, "x", new Rdzen.Wires(net) { Pause = 0 });
        async Task Say(string q) { c.Draft = q; await c.Send(); }
        string Last() => c.Lines[^1].Text;

        c.Choose(Talker.Claude);
        Check.That(!c.Ready && Refused(() => c.SetKey("abc")) && Refused(() => c.SetKey(openKey)), "zły klucz");
        c.SetKey($" {claudeKey}\n");
        Check.That(c.Ready && !File.ReadAllText(Path.Combine(dir, "u.json")).Contains("sk-"), "klucz w ustawieniach");
        // A tool, then the answer. The first try is refused for a moment.
        net.Next.Enqueue((529, "{\"error\":{\"message\":\"zajęty\"}}"));
        net.Next.Enqueue((200, Stream("{'type':'message_start','message':{'usage':{'input_tokens':10}}}", "{'type':'content_block_start','index':0,'content_block':{'type':'thinking','thinking':'','signature':''}}", "{'type':'content_block_delta','index':0,'delta':{'type':'signature_delta','signature':'podpis'}}",
            "{'type':'content_block_start','index':1,'content_block':{'type':'text','text':''}}", "{'type':'content_block_delta','index':1,'delta':{'type':'text_delta','text':'Czy'}}", "{'type':'content_block_delta','index':1,'delta':{'type':'text_delta','text':'tam'}}",
            "{'type':'content_block_start','index':2,'content_block':{'type':'tool_use','id':'t1','name':'odczytaj_montaz','input':{}}}", "{'type':'message_delta','delta':{'stop_reason':'tool_use'},'usage':{'output_tokens':5}}", "{'type':'message_stop'}")));
        net.Next.Enqueue((200, Stream("{'type':'message_start','message':{'usage':{'input_tokens':20}}}", "{'type':'content_block_start','index':0,'content_block':{'type':'text','text':'Pusto.'}}", "{'type':'message_delta','delta':{'stop_reason':'end_turn'}}", "{'type':'message_stop'}")));
        await Say("Co widzisz?");
        Check.That(c.Lines.Select(l => l.Text).SequenceEqual(["Co widzisz?", "Czytam", "Czytam montaż", "Pusto."]) && c.Tokens == 35 && !c.Busy, "rozmowa: " + string.Join(" | ", c.Lines.Select(l => l.Text)));
        var sent = net.Asked[^1];
        Check.That(sent.Request.Headers.GetValues("x-api-key").Single() == claudeKey && sent.Body["messages"]!.AsArray() is { Count: 3 } m && (string)m[1]!["content"]![0]!["signature"]! == "podpis" && (string)m[2]!["content"]![0]!["tool_use_id"]! == "t1" && sent.Body["tools"]!.AsArray().Count == Assistant.Tools.Count, "drugie pytanie: " + sent.Body["messages"]);
        // Mistakes leave a whole conversation behind and the question in the field.
        net.Next.Enqueue((401, "{\"error\":{\"message\":\"zły klucz " + claudeKey + "\"}}"));
        await Say("Jeszcze raz");
        Check.That(c.Lines[^1].Who == Chat.Who.Trouble && Last().Contains("nie przyjmuje") && c.Draft == "Jeszcze raz", Last());
        net.Next.Enqueue((400, "{\"error\":{\"message\":\"źle " + claudeKey + "\"}}"));
        await Say("Jeszcze raz");
        Check.That(!Last().Contains("sk-ant"), "klucz w komunikacie: " + Last());
        net.Next.Enqueue((200, Stream("{'type':'content_block_start','index':0,'content_block':{'type':'text','text':'uryw'}}")));
        await Say("Znowu");
        Check.That(Last().Contains("urwało się"), Last());
        net.Next.Enqueue((200, "cisza"));
        c.Draft = "Stój";
        var waiting = c.Send();
        await Task.Delay(300);
        Check.That(c.Busy, "czekanie na odpowiedź");
        c.Stop();
        await waiting.WaitAsync(TimeSpan.FromSeconds(5));
        Check.That(Last() == "Zatrzymano." && !c.Busy, Last());
        c.Mention("Użytkownik zastosował propozycję.");
        net.Next.Enqueue((200, Stream("{'type':'content_block_start','index':0,'content_block':{'type':'text','text':'Ok'}}", "{'type':'message_delta','delta':{'stop_reason':'end_turn'}}", "{'type':'message_stop'}")));
        await Say("I co?");
        Check.That(net.Asked[^1].Body["messages"]!.AsArray() is { Count: 5 } all && ((string)all[4]!["content"]!).StartsWith("[Wiadomość od Zmory: Użytkownik"), "wiadomość od Zmory: " + net.Asked[^1].Body["messages"]);

        c.Choose(Talker.OpenAI);
        Check.That(c.Lines.Count == 0 && !c.Ready, "zmiana rozmówcy");
        c.SetKey(openKey);
        net.Next.Enqueue((200, Stream("{'type':'response.output_item.done','item':{'type':'function_call','call_id':'f1','name':'zmierz_obraz','arguments':'{zepsute'}}", "{'type':'response.completed','response':{'status':'completed','usage':{'total_tokens':7}}}")));
        net.Next.Enqueue((200, Stream("{'type':'response.output_text.delta','delta':'Gotowe'}", "{'type':'response.output_item.done','item':{'type':'message','content':[]}}", "{'type':'response.completed','response':{'status':'completed','usage':{'total_tokens':8}}}")));
        await Say("Zmierz");
        var input = net.Asked[^1].Body["input"]!.AsArray();
        Check.That(Last() == "Gotowe" && c.Tokens == 15 && input.Count == 3 && ((string)input[2]!["output"]![0]!["text"]!).Contains("nieprawidłowy JSON"), "OpenAI: " + input);
        Check.That(new Chat(a, box, new Notes(Path.Combine(dir, "u.json")), dir, "x").Talker == Talker.OpenAI, "zapamiętany rozmówca");
        c.ForgetKey();
        Check.That(!c.Ready && box.Count == 1, "usunięty klucz");

        // The real store of Windows, under a name of its own.
        var vault = new Vault();
        var name = "test-" + Guid.NewGuid().ToString("N");
        vault.Write(name, claudeKey);
        Check.That(vault.Read(name) == claudeKey, "magazyn kluczy Windows");
        vault.Write(name, null);
        Check.That(vault.Read(name) == null, "usunięty klucz z Windows");
        Console.WriteLine("OK • czat na kluczu: Claude i OpenAI, narzędzia, błędy, zatrzymanie, klucze w Windows");
    }
    static bool Refused(Action a) { try { a(); return false; } catch (Failure) { return true; } }

    /// The test itself, started as if it were claude.exe or codex.exe.
    public static void Pretend(string[] args)
    {
        Console.InputEncoding = System.Text.Encoding.UTF8;
        if (args is ["auth", "status"]) { Console.WriteLine("{\"loggedIn\":true,\"authMethod\":\"claude.ai\",\"subscriptionType\":\"max\"}"); return; }
        if (args is ["login", "status"]) { Console.Error.WriteLine("Logged in using ChatGPT"); return; }
        if (args is ["features", "list"]) { Console.WriteLine("shell_tool  stable  true\napps  stable  true"); return; }
        if (args is ["app-server"]) { Console.WriteLine("{\"id\":2,\"result\":{\"data\":[{\"id\":\"m1\",\"displayName\":\"Model\",\"isDefault\":true},{\"id\":\"m2\",\"hidden\":true}]}}"); Thread.Sleep(60000); return; }
        var q = Console.In.ReadToEnd();
        void Out(string s) => Console.WriteLine(s.Replace('\'', '"'));
        if (q.Contains("śpij")) { Thread.Sleep(60000); return; }
        if (args[0] == "exec")
        {
            Out("{'type':'thread.started','thread_id':'w1'}");
            Out("{'type':'item.started','item':{'type':'mcp_tool_call','tool':'zmierz_obraz'}}");
            Out("{'type':'item.completed','item':{'type':'agent_message','text':'" + q.Trim() + " " + string.Join("+", args.Where(x => x is "shell_tool" or "apps" or "resume")) + "'}}");
            Out("{'type':'turn.completed','usage':{'input_tokens':3,'output_tokens':4}}");
            return;
        }
        var session = args[^1];
        if (args[^2] == "--resume" && q.Contains("zgubiona")) { Out("{'type':'result','is_error':true,'errors':['No conversation found']}"); return; }
        Out($"{{'type':'system','subtype':'init','session_id':'{session}','model':'claude-proba','apiKeySource':'{(q.Contains("płatny") ? "env" : "none")}','mcp_servers':[{{'name':'lumora','status':'connected'}}]}}");
        Out("{'type':'stream_event','event':{'type':'content_block_start','content_block':{'type':'text','text':''}}}");
        // What must never reach the program.
        var leak = Environment.GetEnvironmentVariables().Keys.Cast<string>().Any(k => k.StartsWith("ANTHROPIC_"));
        Out($"{{'type':'stream_event','event':{{'type':'content_block_delta','delta':{{'type':'text_delta','text':'{q.Trim()} {args[^2]} {leak} {args[Array.IndexOf(args, "--tools") + 1].Length}'}}}}}}");
        Out("{'type':'rate_limit_event','rate_limit_info':{'unifiedWindows':{'five_hour':{'utilization':0.42}}}}");
        Out("{'type':'result','subtype':'success','usage':{'input_tokens':5,'output_tokens':6}}");
    }

    /// The chat on a subscription, with a program that only pretends.
    static async Task Programs()
    {
        Environment.SetEnvironmentVariable("ZMORA_UDAWANY", "1");
        Environment.SetEnvironmentVariable("ANTHROPIC_API_KEY", "sk-ant-nie-dla-programu");
        try
        {
            var h = new Host();
            using var a = new Assistant(h);
            var places = new Dictionary<Plan, string[]> { [Plan.Claude] = [Environment.ProcessPath!], [Plan.Codex] = [Environment.ProcessPath!] };
            var file = Path.Combine(dir, "p.json");
            var c = new Chat(a, new Box(), new Notes(file), dir, @"C:\Program Files\Zmora\Zmora.exe") { Places = places };
            var door = 0;
            c.Door = open => door += open ? 1 : -1;
            async Task<string> Say(string q) { c.Draft = q; await c.Send().WaitAsync(TimeSpan.FromSeconds(30)); return c.Lines[^1].Text; }
            Check.That(await c.Check(Plan.Claude) == new Standing(Standing.What.Ready, "Max") && c.Ready, "stan konta Claude: " + c.State(Plan.Claude));
            var first = await Say("Zażółć gęślą");
            Check.That(first == "Zażółć gęślą --session-id False 0" && c.Tokens == 11 && c.LimitText == "Limit: 42%" && c.Actual == "claude-proba" && door == 0, "Claude: " + first);
            Check.That(await Say("dalej") == "dalej --resume False 0", "dalsza rozmowa: " + c.Lines[^1].Text);
            // Zmora opened again goes on with the same conversation.
            var later = new Chat(a, new Box(), new Notes(file), dir, "x") { Places = places };
            Check.That(later.Session == c.Session && later.Session != null, "rozmowa po ponownym otwarciu");
            var lost = await Say("zgubiona");
            Check.That(lost.EndsWith("--session-id False 0") && c.Lines.Any(l => l.Text.StartsWith("Poprzedniej rozmowy nie ma")), "zgubiona rozmowa: " + lost);
            Check.That((await Say("płatny")).Contains("kluczem API") && !c.Ready, "płatny klucz: " + c.Lines[^1].Text);
            c.Draft = "śpij";
            c.Patience = 1;
            var asleep = c.Send();
            for (var k = 0; k < 40 && !c.Quiet; k++) await Task.Delay(200);
            Check.That(c.Quiet, "długa cisza");
            c.Stop();
            await asleep.WaitAsync(TimeSpan.FromSeconds(10));
            Check.That(c.Lines[^1].Text == "Zatrzymano." && door == 0, "zatrzymany program: " + c.Lines[^1].Text);

            c.Choose(Talker.CodexPlan);
            await c.Check(Plan.Codex);
            Check.That(c.Ready && c.CodexModels.SequenceEqual([("m1", "Model, domyślny")]), "modele Codexa");
            Check.That(await Say("hej") == "hej shell_tool+apps" && c.Lines.Any(l => l.Text == "Mierzę obraz") && c.Tokens == 7, "Codex: " + c.Lines[^1].Text);
            Check.That(await Say("hej") == "hej resume+shell_tool+apps", "Codex dalej: " + c.Lines[^1].Text);
        }
        finally { Environment.SetEnvironmentVariable("ZMORA_UDAWANY", null); Environment.SetEnvironmentVariable("ANTHROPIC_API_KEY", null); Errand.StopAll(); }
        Check.That(Plans.Hide("adres https://x.y/z a@b.pl sk-abc") == "adres … … …" && Plan.Codex.Read("", "Not logged in").Is == Standing.What.Out && Plan.Claude.Read("", "błąd").Is == Standing.What.Broken, "słowa programów");
        Console.WriteLine("OK • czat na abonamencie: rozmowa, wznowienie, limit, cisza, zatrzymanie, Codex");
    }
}
