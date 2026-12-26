using System.Text;
using System.Text.RegularExpressions;
using Zmora.Rdzen;

namespace Zmora.Testy;

/// Every text of the program has its English, with the same values. The cases are those of JezykTest.swift.
static class JezykTest
{
    static readonly Regex polish = new("[ąćęłńóśźżĄĆĘŁŃÓŚŹŻ„]"), hole = new(@"\{\d*\}");

    /// Texts in quotation marks of one source file, with {} in place of values, and whether Tr( stands before each. Texts inside values are given too.
    static List<(bool Said, string Text)> Literals(string s)
    {
        List<(bool, string)> all = [];
        int One(int i, bool values)
        {
            var from = i;
            while (s[i] is '$' or '@') i++;
            var (said, plain, t) = (s[..from].EndsWith("Tr("), s[from..i].Contains('@'), new StringBuilder());
            if (s.AsSpan(i).StartsWith("\"\"\"")) return s.IndexOf("\"\"\"", i + 3, StringComparison.Ordinal) + 3;
            for (i++; s[i] != '"'; i++)
            {
                if (s[i] == '\\' && !plain) t.Append(s[++i] == 'n' ? '\n' : s[i]);
                else if (values && s[i] is '{' or '}' && s[i + 1] == s[i]) t.Append(s[i++]);
                else if (values && s[i] == '{') { i = Code(i + 1, true); t.Append("{}"); }
                else t.Append(s[i]);
            }
            all.Add((said, t.ToString()));
            return i + 1;
        }
        // Gives the place of the bracket that closes a value.
        int Code(int i, bool value)
        {
            for (var depth = 0; i < s.Length; i++)
            {
                if (s[i] == '/' && s[i + 1] == '/' && !value) { i = s.IndexOf('\n', i); if (i < 0) return s.Length; }
                else if (s[i] == '\'' && Regex.Match(s.Substring(i, Math.Min(8, s.Length - i)), @"^'(\\[^']+|\\'|[^'\\])'") is { Success: true } c) i += c.Length - 1;
                else if (s[i] == '"' || s[i] is '$' or '@' && Regex.IsMatch(s.Substring(i, 3), "^[$@]+\"")) i = One(i, s[i] == '$' || s[i + 1] == '$') - 1;
                else if (s[i] is '{' or '(' or '[') depth++;
                else if (s[i] is '}' or ')' or ']' && depth-- == 0 && value) return i;
            }
            return i;
        }
        Code(0, false);
        return all;
    }

    public static void Run()
    {
        var root = AppContext.BaseDirectory;
        while (!Directory.Exists(Path.Combine(root, "Zrodla", "Rdzen"))) root = Path.GetDirectoryName(root)!;
        root = Path.Combine(root, "Zrodla");
        int said = 0;
        List<string> missing = [];
        foreach (var f in Directory.GetFiles(root, "*.cs").Concat(Directory.GetFiles(Path.Combine(root, "Rdzen"), "*.cs")))
            foreach (var (tr, text) in Literals(File.ReadAllText(f)))
            {
                if (tr) said++;
                // In the window nothing Polish may stand outside Tr, but names that the core gives.
                if ((tr || Path.GetDirectoryName(f) == root && polish.IsMatch(text) && text != "„{}”") && !Slowa.Known(text)) missing.Add(Path.GetFileName(f) + ": " + text);
            }
        Check.That(said > 1000 && missing.Count == 0, $"teksty bez angielskiego ({said}): " + string.Join(" | ", missing));
        var bare = Regex.Matches(File.ReadAllText(Path.Combine(root, "Okno.xaml")), "=\"([^\"]*)\"").Select(m => m.Groups[1].Value).Where(t => polish.IsMatch(t) && !Slowa.Known(t));
        Check.That(!bare.Any(), "opis okna: " + string.Join(" | ", bare));
        var wrong = Slowa.Words.Where(p => p.Value == "" || polish.IsMatch(p.Value) || hole.Count(p.Key) != hole.Count(p.Value)).Select(p => p.Key);
        Check.That(!wrong.Any(), "złe tłumaczenia: " + string.Join(" | ", wrong));

        string[] names = [.. Bands.Names, .. Effects.All.Select(x => x.Title), .. Storage.Names, .. Trick.Titles, .. Trick.Groups.Select(g => g.Title), .. Join.Titles, .. Pace.Ready.Select(p => p.Title), .. Style.Built.Select(s => s.Name), .. Enum.GetValues<Part>().Select(Change.Title),
            .. Enum.GetValues<Panes>().Where(p => p != default).Select(Pane.Title), "Tworzę proxy", "Dorabiam klatki", "Renderuję podgląd", "Zapisuję film"];
        Check.That(names.All(Slowa.Known), "nazwy: " + string.Join(", ", names.Where(n => !Slowa.Known(n))));

        try
        {
            Slowa.Speak(true);
            Check.That(Tr("Moja Zosia") == "Moja Zosia" && Tr("  •  Anuluj ") == "  •  Cancel ", "brzegi i własne nazwy");
            Check.That(Tr($"Znacznik {3}") == "Marker 3" && Tr($"Czegoś takiego nie ma {"{}"} {1.5:0.00}") == "Czegoś takiego nie ma {} " + $"{1.5:0.00}", "wartości");
            Check.That(Line("Ujęcie 3 • prędkość 1× → 0,5×, długość 0:04 → 0:08") == "Clip 3 • speed 1× → 0.5×, length 0:04 → 0:08", Line("Ujęcie 3 • prędkość 1× → 0,5×, długość 0:04 → 0:08"));
            Check.That(Line("Napis N1 • usunięcie „Nad morze od rana”") == "Title N1 • removed “Nad morze od rana”", "słowa użytkownika zostają");
            Check.That(Remark("Podaj element albo przebitka, nie oba pola.").StartsWith("the assistant") && Remark("The clip is too short.") == "The clip is too short.", "uwagi dla asystenta");
            Check.That(Chat.Rules("").Contains("in English"), "asystent po angielsku");
        }
        finally { Slowa.Speak(false); }
        Check.That(Tr($"Znacznik {3}") == "Znacznik 3" && !Chat.Rules("").Contains("in English"), "po polsku bez zmian");
        Check.That(!Chosen(null, ["pl-PL"]) && !Chosen(null, ["en-GB", "pl"]) && Chosen(null, ["de-DE"]) && Chosen("en", ["pl"]) && !Chosen("pl", ["en"]), "wybór języka");
        Console.WriteLine($"Język: {said} tekstów, {Slowa.Words.Count} w słowniku.");
    }
    static string Line(string l) => Slowa.Line(l);
}
