global using static Zmora.Rdzen.Slowa;
using System.Globalization;
using System.Runtime.CompilerServices;
using System.Text;
using System.Text.RegularExpressions;

namespace Zmora.Rdzen;

/// The language of the program. Polish texts live in the code, English ones in Angielski.cs.
public static partial class Slowa
{
    /// Read from many threads, changed only by the user in the settings.
    public static bool English { get; private set; }
    /// The choice of the user, or the language of the system when nothing was chosen.
    public static bool Chosen(string? saved, IEnumerable<string> system) => saved is "en" or "pl" ? saved == "en" : !system.Any(l => l.StartsWith("pl", StringComparison.OrdinalIgnoreCase));
    public static void Speak(bool english)
    {
        English = english;
        // Decimal signs and dates follow the words. Threads without a culture of their own take this one.
        CultureInfo.DefaultThreadCurrentCulture = CultureInfo.GetCultureInfo(english ? "en-GB" : "pl-PL");
    }

    /// Also for names kept in data: a kind of file, a style, a colour. Unknown ones, like the user's own, stay as they are.
    public static string Tr(string text) => English && Find(text) is { } e ? e : text;
    /// A text with values inside. The Polish pattern, with {} in place of values, is the key of the translation.
    public static string Tr(Pattern text) => text.Fill(English ? Find(text.ToString()) : null);

    [InterpolatedStringHandler]
    public readonly struct Pattern(int literal, int holes)
    {
        readonly StringBuilder pattern = new(literal + 2 * holes);
        readonly List<string> values = new(holes);
        public void AppendLiteral(string s) => pattern.Append(s);
        public void AppendFormatted<T>(T x, string? format = null) { pattern.Append("{}"); values.Add(x is IFormattable f ? f.ToString(format, null) : x?.ToString() ?? ""); }
        public override string ToString() => pattern.ToString();
        /// {2} in a translation is the second value, for another order of words.
        internal string Fill(string? english)
        {
            var (next, all) = (0, values);
            return Hole().Replace(english ?? ToString(), m => { var n = m.Length > 2 ? int.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture) - 1 : next; next++; return n < all.Count ? all[n] : ""; });
        }
    }

    /// Whether a Polish text has its English.
    public static bool Known(string? text) => text != null && Words.ContainsKey(text.Trim(Edge));

    /// Spaces and dots at the edges belong to the layout, not to the words.
    static string? Find(string text)
    {
        var core = text.AsSpan().Trim(Edge);
        if (core.IsEmpty || !Words.TryGetValue(core.ToString(), out var e)) return null;
        var at = text.AsSpan().IndexOf(core);
        return string.Concat(text.AsSpan(0, at), e, text.AsSpan(at + core.Length));
    }
    static readonly char[] Edge = [' ', '\n', '\r', '\t', '•'];
    internal static Dictionary<string, string> Read(string all)
    {
        Dictionary<string, string> d = [];
        foreach (var l in all.Split('\n')) if (l.TrimEnd('\r').Split(" = ", 2) is [var k, var v]) d.TryAdd(k, v);
        return d;
    }
    internal static readonly Dictionary<string, string> Words = Read(Angielski.Words);

    // MARK: proposals

    /// Whole words only, the longest first.
    static readonly Lazy<(Regex, string)[]> pieces = new(() => [.. Read(Angielski.Phrases).OrderByDescending(p => p.Key.Length).Select(p => (new Regex(@"(?<!\p{L})" + Regex.Escape(p.Key) + @"(?!\p{L})"), p.Value.Replace("$", "$$")))]);
    /// Lines of a proposal are put together from many small words. What stands in „” belongs to the user and stays.
    public static string Line(string l)
    {
        if (!English) return l;
        var s = new StringBuilder();
        var from = 0;
        foreach (Match m in Quoted().Matches(l)) { s.Append(Turn(l[from..m.Index])).Append('“').Append(m.Groups[1].Value).Append('”'); from = m.Index + m.Length; }
        return s.Append(Turn(l[from..])).ToString();
        static string Turn(string t) => t == "" ? t : pieces.Value.Aggregate(DecimalComma().Replace(t, "."), (x, p) => p.Item1.Replace(x, p.Item2));
    }
    /// Remarks meant for the assistant are written in Polish only. The user gets the meaning.
    public static string Remark(string t) => English && ForAssistant().IsMatch(t) ? "the assistant asked for something that is not possible. It has been told why and can try again." : t;
    /// For the assistant, which reads the tools of Zmora in Polish.
    public static string? Hint => English ? "The user works in English. Write everything meant for the user in English: answers, proposal titles and reasons, rules. Names of buttons and tabs in the program are in English too: Apply, Clip, Color, AI. Field names and values of the tools stay as they are." : null;

    [GeneratedRegex(@"\{(\d*)\}")] private static partial Regex Hole();
    [GeneratedRegex("„([^”]*)”")] private static partial Regex Quoted();
    [GeneratedRegex("(?<=[0-9]),(?=[0-9])")] private static partial Regex DecimalComma();
    [GeneratedRegex(@"[ąćęłńóśźżĄĆĘŁŃÓŚŹŻ„]|\b(Pole|Pola|Podaj|nie|Element|Strefa|najwyżej)\b")] private static partial Regex ForAssistant();
}
