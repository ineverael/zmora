using System.Text.Json.Nodes;

namespace Zmora.Rdzen;

/// Parts of a montage that a preset of the user takes over.
[Flags] public enum Keep { Cuts = 1, Colour = 2, Joins = 4, Pace = 8, Tricks = 16, Words = 32, All = 63 }

public static class Teaching
{
    /// What a finished montage can teach. Never the films, their names or places.
    public static Formula Preset(this Montage m, string name, Keep keep, IReadOnlyList<Mark> beats)
    {
        const int most = 200;
        bool Has(Keep k) => (keep & k) != 0;
        int? On(double t) => Enumerable.Range(0, beats.Count).Where(i => Math.Abs(beats[i].T - t) < 0.07).OrderBy(i => Math.Abs(beats[i].T - t)).Select(i => (int?)i).FirstOrDefault();
        var key = new Slot(m.Shape, null);
        double at = 0;
        List<Shot> shots = [];
        foreach (var c in m.Clips.Take(most))
        {
            var s = !Has(Keep.Cuts) ? new Shot(0, 3) : new(On(at) is { } a && On(at + c.Length) is { } b && b > a ? b - a : 0, Math.Max(0.2, c.Length));
            at += c.Length;
            if (Has(Keep.Pace))
            {
                s = s with { Speed = c.Speed, SpeedEnd = c.SpeedEnd, Knots = [.. c.Inner.Select(k => new Knot((k.At - c.Start) / c.Span, k.Speed))], Blend = c.Blend, Rush = c.Rush, RushEnd = c.RushEnd };
                if (c.Ends.GetValueOrDefault(key.Key) is { } end) s = s with { Zoom = c.Frame(key).Zoom, ZoomEnd = end.Zoom };
            }
            if (Has(Keep.Joins)) s = s with { Join = c.Join };
            if (Has(Keep.Colour)) s = s with { Worn = Looking(c, name) };
            if (Has(Keep.Tricks)) s = s with
            {
                // An effect whose moments were all cut off is not seen, so it is not learnt either.
                Tricks = [.. c.Tricks.Select(t => (Was: t, Now: t with { Hits = [.. t.Hits.Where(h => h >= c.Start - 0.001 && h < c.End).Select(h => Math.Max(0, h - c.Start))] })).Where(t => t.Was.Hits.Count == 0 || t.Now.Hits.Count > 0).Select(t => t.Now)]
            };
            shots.Add(s);
        }
        return new("u-" + Guid.NewGuid(), name, [.. shots])
        {
            Own = true, Bars = Has(Keep.Words) && m.Bars.Count > 0, Stills = m.Clips.Count(c => c.Media.Still) * 2 > m.Clips.Count,
            Captions = Has(Keep.Words) ? [.. m.Titles.Take(20).Where(t => m.Shown(t) != null).Select(t => new Said(t with { Rest = null }, m.Shown(t)!.Value.From))] : [],
            Voice = m.Clips is [{ Muted: false } first, ..] && m.Layers.Any(l => l.Sound) ? Math.Min(1, first.Volume) : 0
        };
    }

    /// The evening out of light, the masks and the tables belong to that one recording, so only the look goes on.
    static Worn? Looking(Clip c, string name)
    {
        var w = c.Worn ?? (c.Grade.Looking == new Grade() ? null : new Worn(c.Styled(name)));
        if (w == null) return null;
        w = w with { Style = w.Style with { Grade = w.Style.Grade with { Lut = null, LutPath = null, LutAmount = 1, InputLut = null, InputLutPath = null, Masks = [] } } };
        return w.Style.Grade == new Grade() && w.Style.Effects.Empty && !w.Style.Grey ? null : w;
    }
}

/// Presets saved by the user, one file for each, written as on the iPhone. A damaged file is left alone.
public sealed class PresetShelf
{
    readonly string folder;
    public List<Formula> Own { get; } = [];     // the oldest first

    public PresetShelf(string folder)
    {
        this.folder = folder;
        if (!Directory.Exists(folder)) return;
        foreach (var f in new DirectoryInfo(folder).GetFiles("*.json").OrderBy(f => f.CreationTimeUtc).ThenBy(f => f.Name))
            try
            {
                // The name of the file is the way back to it, so it has to agree.
                if (f.Length < 5_000_000 && JsonNode.Parse(File.ReadAllText(f.FullName)) is JsonObject o && Projekt.ReadPreset(o) is var p && p.Id + ".json" == f.Name && p.Id.StartsWith("u-")) Own.Add(p);
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException || Projekt.Broken(e)) { }
    }
    string FileOf(string id) => Path.Combine(folder, id + ".json");
    public void Save(Formula p)
    {
        Directory.CreateDirectory(folder);
        File.WriteAllText(FileOf(p.Id) + ".tmp", Projekt.Write(p).ToJsonString());
        File.Move(FileOf(p.Id) + ".tmp", FileOf(p.Id), true);
        Own.Add(p);
    }
    public void Delete(Formula p)
    {
        File.Delete(FileOf(p.Id));
        Own.Remove(p);
    }
}

public static partial class Projekt
{
    static readonly string[] Tastes = ["best", "fast", "calm", "people"], Wordings = ["none", "opening", "big", "trailer"];

    internal static JsonObject Write(Formula p)
    {
        static JsonArray Row<T>(IEnumerable<T> all, Func<T, JsonNode> f) => new([.. all.Select(f)]);
        static JsonNode One(Shot s)
        {
            var o = new JsonObject
            {
                ["beats"] = s.Beats, ["secs"] = s.Secs, ["speed"] = s.Speed, ["speedEnd"] = s.SpeedEnd, ["knots"] = Row(s.Knots, k => new JsonObject { ["at"] = k.At, ["speed"] = k.Speed }), ["blend"] = s.Blend, ["rush"] = s.Rush, ["rushEnd"] = s.RushEnd,
                ["zoom"] = s.Zoom, ["zoomEnd"] = s.ZoomEnd, ["tricks"] = Row(s.Tricks, Write)
            };
            Put(o, "join", Write(s.Join));
            Put(o, "worn", Write(s.Worn));
            if (s.Hold) o["hold"] = true;
            if (s.Wall > 1) o["wall"] = s.Wall;
            return o;
        }
        var all = new JsonObject
        {
            ["id"] = p.Id, ["name"] = p.Name, ["shots"] = Row(p.Shots, One), ["lead"] = Row(p.Lead, One), ["taste"] = Tastes[(int)p.Taste], ["inOrder"] = p.InOrder, ["bars"] = p.Bars, ["pairs"] = p.Pairs, ["voice"] = p.Voice,
            ["words"] = Wordings[(int)p.Words], ["captions"] = Row(p.Captions, c => new JsonObject { ["title"] = Write(c.Title), ["at"] = c.At }), ["own"] = p.Own
        };
        Put(all, "look", p.Look);
        if (p.Stills) all["stills"] = true;
        return all;
    }

    internal static Formula ReadPreset(JsonObject o)
    {
        double In(JsonNode? n, double usual, double low, double high) => (Number(n) ?? usual) is var v && v >= low && v <= high ? v : throw new FormatException();
        Shot One(JsonObject s)
        {
            double Part(string key) => In(s[key], 0, 0, 1);
            var made = new Shot(In(s["beats"], 0, 0, 10000), In(s["secs"], 1, 0.05, 36000))
            {
                Speed = In(s["speed"], 1, 0.05, 20), SpeedEnd = In(s["speedEnd"], 1, 0.05, 20), Knots = [.. Items(s, "knots").Select(k => new Knot(In(k["at"], -1, 0.0001, 0.9999), In(k["speed"], -1, 0.05, 20)))],
                Blend = Part("blend"), Rush = Part("rush"), RushEnd = Part("rushEnd"), Zoom = In(s["zoom"], 1, 1, 4), ZoomEnd = In(s["zoomEnd"], 1, 1, 4), Join = ReadJoin(s["join"]), Worn = ReadWorn(s["worn"], "."),
                Tricks = [.. Items(s, "tricks").Select(ReadTrick)], Hold = Yes(s["hold"]), Wall = (int)In(s["wall"], 1, 1, 3)
            };
            var fine = made.Knots.Count <= Knot.Most && made.Knots.Zip(made.Knots.Skip(1)).All(k => k.First.At < k.Second.At) && made.Join is not { Valid: false } && made.Join is not { Kind: < 0 } && made.Worn?.Valid != false
                && made.Tricks.All(t => t.Kind >= 0 && t.Valid) && made.Tricks.Count <= Trick.Most && made.Tricks.Select(t => t.Kind).Distinct().Count() == made.Tricks.Count;
            return Sound(made, fine);
        }
        int taste = Array.IndexOf(Tastes, Text(o["taste"]) ?? Tastes[0]), words = Array.IndexOf(Wordings, Text(o["words"]) ?? Wordings[0]);
        var p = new Formula(Text(o["id"])!, Text(o["name"])!, [.. Items(o, "shots").Select(One)])
        {
            Lead = [.. Items(o, "lead").Select(One)], Taste = (Taste)taste, InOrder = Yes(o["inOrder"]), Bars = Yes(o["bars"]), Pairs = Yes(o["pairs"]), Voice = In(o["voice"], 0, 0, 1), Words = (Caption)words,
            Look = Text(o["look"]), Stills = Yes(o["stills"]), Own = true, Captions = [.. Items(o, "captions").Select(c => new Said(ReadTitle((JsonObject)c["title"]!) with { Rest = null }, In(c["at"], -1, 0, 36000)))]
        };
        return Sound(p, taste >= 0 && words >= 0 && p.Shots.Count > 0 && !string.IsNullOrWhiteSpace(p.Name));
    }
}
