using System.Net;
using System.Text;
using System.Text.Json.Nodes;
using Zmora.Rdzen;

namespace Zmora.Testy;

/// Sounds from the internet, against a pretended server. Nothing here leaves the computer. The cases are those of DzwiekiTest.swift.
static class DzwiekiTest
{
    static readonly string dir = Directory.CreateTempSubdirectory("zmora-dzwieki-").FullName;
    const string cdn = "https://cdn.freesound.org/previews/1/";

    sealed class Net(Func<Uri, HttpResponseMessage> answer) : HttpMessageHandler
    {
        public readonly List<HttpRequestMessage> Seen = [];
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage r, CancellationToken stop) { lock (Seen) Seen.Add(r); return Task.FromResult(answer(r.RequestUri!)); }
    }
    /// Comes in pieces and does not say how long it is. During: called after the first piece.
    sealed class Drops(byte[] data, Action? during, int wait = 0) : MemoryStream(data)
    {
        bool begun;
        public override bool CanSeek => false;
        public override async ValueTask<int> ReadAsync(Memory<byte> b, CancellationToken stop = default)
        {
            if (begun) { during?.Invoke(); during = null; if (wait > 0) await Task.Delay(wait, stop); }
            begun = true;
            return Read(b.Span[..Math.Min(b.Length, 50_000)]);
        }
    }
    static HttpResponseMessage Send(byte[] data, Action? during = null, int wait = 0) => new(HttpStatusCode.OK) { Content = new StreamContent(new Drops(data, during, wait)) };
    static HttpResponseMessage Turn(string to) => new(HttpStatusCode.Found) { Headers = { Location = new(to) } };

    static byte[] Wave(string name, double seconds) => File.ReadAllBytes(AsystentTest.Make(Path.Combine(dir, name), FormattableString.Invariant($"-f lavfi -i \"sine=1500:r=44100:d={seconds}\"")));
    static JsonObject Sound(string id, string title, double seconds, string license = "cc0", string? url = null) => new()
    {
        ["id"] = id, ["title"] = title, ["duration"] = (int)(seconds * 1000), ["license"] = license, ["creator"] = "jan\u202E\nkowal", ["url"] = url ?? cdn + id + ".wav", ["foreign_landing_url"] = "https://freesound.org/s/" + id, ["filesize"] = 1000
    };

    public static void Run()
    {
        try { Whole().GetAwaiter().GetResult(); }
        finally { Directory.Delete(dir, true); }
    }
    static async Task Whole()
    {
        var film = Nagranie.Probe(AsystentTest.Make(Path.Combine(dir, "film.mp4"), "-f lavfi -i color=gray:s=160x90:r=30:d=12 -f lavfi -i anullsrc=r=44100:d=12 -c:v libx264 -pix_fmt yuv420p -c:a aac"));
        var song = Nagranie.Probe(AsystentTest.Make(Path.Combine(dir, "muzyka.wav"), "-f lavfi -i \"sine=220:r=44100:d=12\""));
        byte[] wind = Wave("wiatr.wav", 12), brief = Wave("krotki.wav", 1.5);
        JsonObject[] forest = [Sound("aaaa1", "wind in\nthe trees", 12), Sound("aaaa2", "short wind", 1.5), Sound("bbbb1", "not free", 12, "by"), Sound("bbbb2", "elsewhere", 12, url: "https://example.com/x.wav"), Sound("bbbb3", "plain http", 12, url: "http://cdn.freesound.org/x.wav"),
            Sound("../bb", "path", 12), Sound("aaaa3", "redirected", 12), Sound("aaaa4", "huge", 12), Sound("aaaa5", "web page", 12), Sound("aaaa6", "missing", 12), Sound("aaaa7", "liar", 12), Sound("aaaa8", "moved", 12), Sound("aaaa9", "withdrawn", 12)];
        Action? during = null;
        var slow = 0;
        var net = new Net(u =>
        {
            if (u.Host == "api.openverse.org")
            {
                var q = Uri.UnescapeDataString(u.Query[3..u.Query.IndexOf('&')]);
                if (q == "too many") return new(HttpStatusCode.TooManyRequests);
                if (q == "broken") return Send(Encoding.UTF8.GetBytes("<html>"));
                JsonObject[] all = q == "rain" ? [Sound("rrrr1", "rain", 20), forest[0]] : q == "nothing" ? [] : forest;
                var r = Send(Encoding.UTF8.GetBytes(new JsonObject { ["results"] = new JsonArray([.. all.Select(x => x.DeepClone())]) }.ToJsonString()));
                r.Headers.TryAddWithoutValidation("x-ratelimit-available-anon_search", "4");
                return r;
            }
            return u.Segments[^1] switch
            {
                "aaaa2.wav" or "aaaa7.wav" => Send(brief), "aaaa3.wav" => Turn("https://example.com/evil.wav"), "aaaa4.wav" => Send(new byte[3_000_000]), "aaaa5.wav" => Send(Encoding.UTF8.GetBytes("<html>nie ma</html>")),
                "aaaa6.wav" => new(HttpStatusCode.NotFound), "aaaa8.wav" => Turn(cdn + "aaaa1.wav"), _ => Send(wind, during, slow)
            };
        });
        var folder = Path.Combine(dir, "Dzwieki");
        SoundShelf New() => new(folder, net, 2_000_000);
        var p = new Montage([new(film, new()) { End = 2 }, new(film, new()) { Start = 2, End = 8 }, new(film, new()) { Start = 8, End = 11 }]) with { Library = [film], Music = [song] };
        p = p.AddMusic(song, 0, out var music).Change(music, l => l with { Clip = l.Clip with { Volume = 0 } });
        var h = new AsystentTest.Host { Montage = p, Sounds = New() };
        using var ai = new Assistant(h);

        async Task<JsonObject> Call(string tool, JsonObject d) { d["wersja"] = ((IAssistantHost)h).Reach().Revision; return await ai.Call(tool, d); }
        static string Text(JsonObject r) => (string)r["content"]![0]!["text"]!;
        static JsonObject Said(JsonObject r) { Check.That(r["isError"] == null, "odmowa: " + Text(r)); return (JsonObject)JsonNode.Parse(Text(r))!; }
        Task<JsonObject> Search(string words) => Call("szukaj_dzwieku", new() { ["haslo"] = words });
        static string[] Labels(JsonObject r) => [.. r["nagrania"]!.AsArray().Select(x => (string)x!["nagranie"]!)];
        Task<JsonObject> Offer(params string[] changes) { h.Last = null; return Call("zaproponuj_zmiany", new() { ["tytul"] = "Wiatr", ["uzasadnienie"] = "x", ["zmiany"] = new JsonArray([.. changes.Select(c => JsonNode.Parse(c))]) }); }
        static string Add(string sound, string element = "\"element\":\"2\"", string more = "") => $"{{\"typ\":\"dodaj_dzwiek\",\"nagranie\":\"{sound}\",{element}{(more == "" ? "" : "," + more)}}}";
        async Task<Montage> Take(params string[] changes) { Said(await Offer(changes)); return h.Last!.Result; }
        void Refused(string what, JsonObject r, string word) => Check.That(r["isError"] != null && h.Last == null && h.Montage == p && Text(r).Contains(word), $"nie odmówiono: {what}: {Text(r)}");

        // Without consent nothing leaves the computer.
        Refused("brak zgody", await Search("wind in trees"), "Brak zgody na internet");
        Refused("brak zgody na dodanie", await Offer(Add("S1")), "Brak zgody na internet");
        Check.That(net.Seen.Count == 0 && !Directory.Exists(folder), "ruch bez zgody");
        h.Sounds.Allowed = true;
        foreach (var wrong in new[] { "", "   ", "wind; rm", "wind/../x", "https://x", new string('a', 61), "wind\nrain" }) Refused("hasło " + wrong, await Search(wrong), "haslo");
        Check.That(net.Seen.Count == 0, "wysłano błędne hasło");

        // Only the words go out, only free sounds from the known place come back.
        var r = Said(await Search(" Wind  in trees "));
        var first = r["nagrania"]![0]!;
        Check.That(Labels(r).SequenceEqual(Enumerable.Range(1, 9).Select(k => $"S{k}")) && (string)first["tytul"]! == "wind in the trees" && (string)first["autor"]! == "jan kowal" && (double)first["dlugosc_s"]! == 12 && (int)first["pobieranie_ok_s"]! == 3, "wyniki " + r.ToJsonString());
        Check.That(!new[] { "http", "aaaa1", "not free", "elsewhere", "plain" }.Any(r.ToJsonString().Contains) && (int)r["pozostalo_wyszukiwan_dzis"]! == 4 && h.Said.Contains("Wysłano hasło do Openverse: „wind in trees”"), "adres albo obca licencja w wyniku");
        var q = net.Seen.Single();
        Check.That(q.RequestUri!.AbsoluteUri == "https://api.openverse.org/v1/audio/?q=wind%20in%20trees&source=freesound&license=cc0&page_size=20" && q.Headers.Select(x => x.Key).Order().SequenceEqual(["Accept-Language", "User-Agent"]) && q.Headers.UserAgent.ToString() == "Zmora", "zapytanie " + q);
        // The same words come from the disk. Labels keep their meaning, also after a restart.
        r = Said(await Call("szukaj_dzwieku", new() { ["haslo"] = "wind in trees", ["min_sekund"] = 5 }));
        Check.That(net.Seen.Count == 1 && (bool)r["z_pamieci"]! && !Labels(r).Contains("S2"), "powtórzone hasło");
        h.Sounds = New();
        h.Sounds.Allowed = true;
        Check.That(Labels(Said(await Search("rain"))).SequenceEqual(["S10", "S1"]) && h.Sounds.Take("s2").Title == "short wind", "oznaczenia po ponownym otwarciu");
        Refused("limit", await Search("too many"), "10 na dobę");
        Refused("nieczytelna odpowiedź", await Search("broken"), "nieczytelną");
        Check.That(h.Sounds.Saved("too many") == null && Labels(Said(await Search("nothing"))).Length == 0, "puste wyniki");
        Console.WriteLine("OK • dźwięki: zgoda, hasło, tylko CC0, pamięć haseł, stałe oznaczenia, limit");

        // Wrong requests download nothing.
        var before = net.Seen.Count;
        Refused("za krótkie", await Offer(Add("S2")), "ma 2.0 s, a potrzeba 6.0 s");
        Refused("za krótkie od miejsca", await Offer(Add("S1", more: "\"poczatek_nagrania\":8")), "od 8.0 s nagrania");
        Refused("nieznane", await Offer(Add("S77")), "Nie ma nagrania");
        Refused("zła nazwa", await Offer(Add("/etc")), "Nie ma nagrania");
        Refused("nieznane pole", await Offer(Add("S1", more: "\"adres\":\"x\"")), "ma pola");
        Refused("poza ujęciem", await Offer(Add("S1", more: "\"od\":1,\"do\":7")), "musi leżeć");
        Refused("odwrotnie", await Offer(Add("S1", more: "\"od\":3,\"do\":1")), "musi leżeć");
        Refused("dźwięk do dźwięku", await Offer(Add("S1", "\"element\":\"D1\"")), "głównej ścieżki");
        Refused("nie po kolei", await Offer(Add("S1", "\"elementy\":[\"1\",\"3\"]")), "jedno po drugim");
        Refused("dwa sposoby", await Offer(Add("S1", "\"element\":\"1\",\"elementy\":[\"1\"]")), "element albo elementy");
        Refused("z cięciem", await Offer("{\"typ\":\"usun_fragment\",\"element\":\"2\",\"od\":1,\"do\":2}", Add("S1")), "niejednoznaczne");
        Refused("z prędkością", await Offer(Add("S1"), "{\"typ\":\"predkosc\",\"element\":\"2\",\"odcinki\":[{\"od\":0,\"do\":6,\"start\":2,\"koniec\":2}]}"), "niejednoznaczne");
        Refused("za głośno", await Offer(Add("S1", more: "\"glosnosc\":3")), "glosnosc");
        Refused("długie zanikanie", await Offer(Add("S1", more: "\"zanikanie\":7")), "zanikanie");
        Check.That(net.Seen.Count == before, "pobrano mimo odmowy");
        // Bad files never stay.
        Refused("obce przekierowanie", await Offer(Add("S3")), "niedozwolony adres");
        Check.That(net.Seen.All(x => x.RequestUri!.Host != "example.com"), "połączenie z obcym adresem");
        Refused("za duży", await Offer(Add("S4")), "za duży");
        Refused("strona zamiast dźwięku", await Offer(Add("S5")), "nie jest dźwiękiem");
        Refused("brak pliku", await Offer(Add("S6")), "404");
        Refused("krótsze niż w opisie", await Offer(Add("S7")), "ma 1.5 s, a potrzeba 6.0 s");
        during = () => h.Sounds.Allowed = false;
        Refused("zgoda wycofana", await Offer(Add("S9")), "Brak zgody na internet");
        h.Sounds.Allowed = true;
        during = () => h.Montage = p.Change(music, l => l with { Duck = 0.3 });
        var late = await Offer(Add("S1"));
        Check.That(late["isError"] != null && h.Last == null && Text(late).Contains("się zmienił"), "zmiana montażu w trakcie pobierania " + Text(late));
        (h.Montage, during) = (p, null);
        // A slow transfer goes on in the background. Asking again does not start another one.
        var asked = net.Seen.Count;
        (h.Sounds.Patience, slow) = (TimeSpan.FromSeconds(0.2), 60);
        for (var k = 0; k < 2; k++) Check.That(Said(await Offer(Add("S10")))["w_toku"]!.ToJsonString() == "[\"S10\"]" && h.Last == null, "wolne pobieranie");
        h.Sounds.Patience = TimeSpan.FromSeconds(30);
        Said(await Offer(Add("S10")));
        Check.That(h.Last != null && net.Seen.Count == asked + 1, "propozycja po pobraniu");
        slow = 0;
        var kept = Directory.EnumerateFiles(folder).Select(f => Path.GetFileName(f)!).Order(StringComparer.Ordinal);
        Check.That(kept.SequenceEqual(["aaaa1.json", "aaaa1.wav", "aaaa7.json", "aaaa7.wav", "rrrr1.json", "rrrr1.wav"]), "pliki " + string.Join(" ", kept));
        Check.That(File.ReadAllText(Path.Combine(folder, "aaaa1.json")) == "{\"tytul\":\"wind in the trees\",\"autor\":\"jan kowal\",\"licencja\":\"CC0\",\"strona\":\"https://freesound.org/s/aaaa1\"}", "opis pliku");
        Console.WriteLine("OK • dźwięki: odmowy, obcy adres, za duży plik, nie dźwięk, wycofana zgoda, zmiana w trakcie");

        // Wind under the second clip. The file is already here, so nothing is downloaded again.
        asked = net.Seen.Count;
        var e = await Take(Add("S1", more: "\"od\":1,\"do\":5,\"poczatek_nagrania\":3,\"glosnosc\":0.4,\"narastanie\":1,\"zanikanie\":1.5"));
        Check.That(net.Seen.Count == asked && h.Last!.Lines.SequenceEqual(["Ujęcie 2 • dźwięk „wind in the trees” (jan kowal, CC0), 00:01–00:05, od 00:03 nagrania, 40%"]), "opis " + h.Last!.Lines[0]);
        static bool Same(double a, double b, double by = 0.002) => Math.Abs(a - b) <= by;
        var l = e.Layers[^1];
        Check.That(l.Sound && l.Anchor == p.Clips[1].Id && l.At == 1 && Same(l.Clip.Start, 3) && Same(l.Clip.End, 7) && Same(l.Limit, 12) && l.Clip.FadeIn == 1 && l.Clip.FadeOut == 1.5 && e.IsAmbient(l), "warstwa " + l);
        double Level(Montage m, double from, double seconds) { var b = new float[(int)(seconds * Sciezka.Rate) * 2]; using var s = new Miks(m, from); s.Read(b); return Math.Sqrt(b.Average(v => (double)v * v)); }
        // ffmpeg makes the tone with a height of one eighth.
        var full = 0.125 / Math.Sqrt(2);
        Check.That(Level(e, 0, 2.9) < 0.001 && Level(e, 7.1, 3.5) < 0.001 && Same(Level(e, 4.2, 1) / full, 0.4, 0.03) && Same(Level(e, 3.45, 0.1) / full, 0.2, 0.04), $"słyszalny wiatr {Level(e, 0, 2.9)} {Level(e, 7.1, 3.5)} {Level(e, 4.2, 1) / full} {Level(e, 3.45, 0.1) / full}");
        // Defaults: the whole clip, quietly, with fades that shorten under a short clip.
        var two = await Take(Add("S8"), Add("S1", "\"element\":\"3\"", "\"od\":0,\"do\":1.5"));
        Clip a = two.Layers[1].Clip, b = two.Layers[2].Clip;
        Check.That(two.Layers[1].At == 0 && Same(a.Length, 6) && a.Volume == 0.3 && a.FadeIn == 1 && a.FadeOut == 1 && Same(b.FadeIn, 0.5) && Same(b.FadeOut, 0.5), "wartości domyślne");
        // One recording under three clips, with the speed of the picture, and with its own ramp.
        h.Montage = p.Speed(p.Clips[1].Id, new((0, 2), (1, 2)));
        two = await Take(Add("S1", "\"elementy\":[\"1\",\"2\",\"3\"]", "\"tempo\":\"obraz\",\"od\":1"));
        var run = two.Layers.Skip(1).Select(x => x.Clip).ToList();
        Check.That(run.Select(c => (c.Start, c.End, c.Speed)).SequenceEqual([(0, 1, 1), (1, 7, 2), (7, 10, 1)]) && run.Select(c => c.FadeIn > 0).SequenceEqual([true, false, false]) && h.Last!.Lines[0].StartsWith("Ujęcia 1–3") && h.Last.Lines[0].EndsWith("prędkość jak obraz"), "pod trzema ujęciami " + h.Last!.Lines[0]);
        h.Montage = p;
        two = await Take(Add("S1", "\"elementy\":[\"1\",\"2\"]", "\"start\":1,\"koniec\":1.4"));
        Check.That(Same(two.Layers[1].Clip.SpeedEnd, 1.1) && Same(two.Layers[2].Clip.Speed, 1.1) && Same(two.Layers[2].Clip.SpeedEnd, 1.4) && Same(two.Layers[1].Clip.End, two.Layers[2].Clip.Start), "własna prędkość");
        Console.WriteLine("OK • dźwięk pod ujęciem: czas, głośność, zanikanie, kilka ujęć, prędkość");

        // The sound never runs into the next clip, and a swap works in one proposal.
        var o = await Take(Add("S1"));
        void Inside(Montage x, string what, int count, double heard)
        {
            var all = x.Layers.Where(y => y.Clip.Media.Path != song.Path).ToList();
            Check.That(all.Count == count && Same(all.Sum(y => y.Clip.Length), heard) && all.All(y => x.Clips.FirstOrDefault(c => c.Id == y.Anchor) is { } c && y.At >= 0 && y.At + y.Clip.Length <= c.Length + 0.001), $"{what}: {all.Count}, {all.Sum(y => y.Clip.Length)}");
        }
        Inside(o.Do(Cut.Split, 5), "podział", 2, 6);
        Inside(o.Speed(o.Clips[1].Id, new((0, 2), (1, 2))), "przyspieszenie", 1, 3);
        Inside(o.Remove(1), "usunięcie ujęcia", 0, 0);
        h.Montage = o;
        Inside(await Take("{\"typ\":\"usun_fragment\",\"element\":\"2\",\"od\":0,\"do\":1}", "{\"typ\":\"usun_fragment\",\"element\":\"2\",\"od\":2,\"do\":3}"), "cięcia asystenta", 2, 4);
        Inside(await Take("{\"typ\":\"usun_dzwiek\",\"element\":\"D2\"}", Add("S10")), "zamiana dźwięku", 1, 6);
        var file = Path.Combine(dir, "wiatr.lumora");
        Projekt.Save(o, file);
        var (back, missing) = Projekt.Build(Projekt.Read(file), file);
        Check.That(missing.Length == 0 && back.Layers[1].Anchor == back.Clips[1].Id && Same(back.Layers[1].Clip.Length, 6) && back.IsAmbient(back.Layers[1]), "zapis i otwarcie");
        Console.WriteLine("OK • dźwięk pod ujęciem: cięcia, prędkość, zamiana, zapis i otwarcie");
    }
}
