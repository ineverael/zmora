namespace Zmora.Rdzen;

/// Makes a song as long as the film. Bars are taken out or played again only where the music before and after sounds alike,
/// and always on a beat. Its beginning and ending stay as recorded. The rules are those of DlugoscMuzyki.swift.
public static class Refit
{
    /// Pieces: seconds of the recording, in the order they play. Rough: how different the joints are, 0 the same, 1 like two random places.
    public sealed record Plan(IReadOnlyList<(double From, double To)> Pieces, double Rough) { public double Length => Pieces.Sum(p => p.To - p.From); }

    const int Keep = 8;                     // beats at the start and at the end that always stay
    internal const double Blend = 0.03;     // two pieces meet in this time, just before the beat

    /// from and to: the part of the recording to work with. length: how long it should play.
    public static Plan Find(Beats.Curves c, Beats.Found f, double from, double to, double length)
    {
        if (Math.Abs(to - from - length) < 0.05) return new([(from, to)], 0);
        if (f.Reason != null) throw new Failure(Tr($"W tym utworze nie słychać równego rytmu, więc nie da się go równo skrócić ani wydłużyć: {Tr(f.Reason)}."));
        var b = f.Hits.Where(h => h >= from - 0.01 && h <= to - 0.05).ToList();
        var n = b.Count;
        if (n < Keep * 2 + 8) throw new Failure(Tr("Ten utwór jest za krótki, żeby go dopasować."));
        double head = b[0] - from, tail = to - b[^1], mean = (b[^1] - b[0]) / (n - 1), least = head + tail + Keep * 2 * mean;
        if (length < least) throw new Failure(Tr($"Film jest za krótki na ten utwór. Potrzeba co najmniej {Math.Ceiling(least)} s."));

        // Every beat described by its sound in two halves: eight bands, how much begins, and the bass.
        int Mark(double t) => Math.Clamp((int)Math.Round(((t - Beats.Lead) * Beats.Hz + Beats.Pad - Beats.Window / 2.0) / Beats.Hop), 0, c.Level.Count);
        const int deep = Beats.Coarse + 2, all = deep * 2;
        var x = new float[n][];
        for (var i = 0; i < n; i++)
        {
            x[i] = new float[all];
            int p = Mark(b[i]), q = Mark(i + 1 < n ? b[i + 1] : b[i] + mean), m = Math.Max(p, (p + q) / 2);
            foreach (var (h, s, e) in new[] { (0, p, m), (1, m, Math.Max(p, q)) })
            {
                if (e <= s) continue;
                float Mean(List<float> v) => v.GetRange(s, e - s).Average();
                for (var w = 0; w < Beats.Coarse; w++) x[i][h * deep + w] = Math.Max(-60, Mean(c.Bands[w]));
                x[i][h * deep + Beats.Coarse] = Mean(c.Onset) * 4;
                x[i][h * deep + Beats.Coarse + 1] = Mean(c.Low) * 4;
            }
        }
        for (var d = 0; d < all; d++)
        {
            var a = x.Average(r => r[d]);
            var s = Math.Max(d % deep < Beats.Coarse ? 1.5f : 0.05f, MathF.Sqrt(x.Average(r => (r[d] - a) * (r[d] - a))));
            foreach (var r in x) r[d] = (r[d] - a) / s;
        }
        float Far(int i, int j) { float s = 0; for (var d = 0; d < all; d++) { var v = x[i][d] - x[j][d]; s += v * v; } return MathF.Sqrt(s / all); }
        // What is typical between two random beats gives the scale.
        ulong seed = 7;
        int Dice() { seed = unchecked(seed * 6364136223846793005 + 1442695040888963407); return (int)((seed >> 33) % (ulong)n); }
        var usual = Math.Max(0.05f, Enumerable.Range(0, 400).Select(_ => Far(Dice(), Dice())).Average());

        // Playing goes up to beat i, then from beat j. The bars before the cut and after it must fit each other.
        var hops = new List<(int To, float Cost)>[n];
        for (var i = 0; i < n; i++)
        {
            List<(int To, float Cost)> fit = [];
            for (var j = Keep; i >= Keep && i < n - 3 && j < n - Keep; j++)
            {
                if (Math.Abs(j - i) < 4) continue;
                float s = 0, w = 0;
                for (var k = -4; k < 4; k++)
                {
                    if (i + k < 0 || j + k < 0 || i + k >= n || j + k >= n) continue;
                    var g = k is -1 or 0 ? 2 : 1;
                    s += Far(i + k, j + k) * g;
                    w += g;
                }
                // The same place in a bar of four, otherwise the listener stumbles.
                fit.Add((j, s / w / usual + ((j - i) % 4 == 0 ? 0 : 1.2f)));
            }
            // Some that break the bar too, for a length that whole bars cannot give.
            hops[i] = [.. fit.Where(h => (h.To - i) % 4 == 0).OrderBy(h => h.Cost).Take(12), .. fit.Where(h => (h.To - i) % 4 != 0).OrderBy(h => h.Cost).Take(5)];
        }

        // The cheapest way from the first to the last beat in a given number of steps. After a hop four beats play straight.
        int wish = Math.Max(1, (int)Math.Round((length - head - tail) / mean)), most = wish + 2;
        if (most > 6000 || (long)most * n > 6_000_000) throw new Failure(Tr("Ten film jest za długi, żeby dopasować do niego jeden utwór."));
        const float price = 0.35f;
        var cost = new float[(most + 1) * n];
        Array.Fill(cost, float.PositiveInfinity);
        var back = new int[cost.Length];
        cost[0] = 0;
        for (var t = 0; t < most; t++)
            for (var i = 0; i < n; i++)
            {
                var v = cost[t * n + i];
                if (v == float.PositiveInfinity) continue;
                if (i + 1 < n && v < cost[(t + 1) * n + i + 1]) (cost[(t + 1) * n + i + 1], back[(t + 1) * n + i + 1]) = (v, i);
                if (t + 4 > most) continue;
                foreach (var h in hops[i])
                {
                    if (h.To + 4 >= n) continue;
                    var k = (t + 4) * n + h.To + 4;
                    if (v + h.Cost + price < cost[k]) (cost[k], back[k]) = (v + h.Cost + price, -2 - (i * n + h.To));
                }
            }
        (Plan Plan, double Worth)? best = null;
        for (var t = Math.Max(1, wish - 2); t <= most; t++)
        {
            var end = cost[t * n + n - 1];
            if (end == float.PositiveInfinity) continue;
            List<(int Out, int In)> joins = [];
            for (int k = t, i = n - 1; k > 0;)
            {
                var v = back[k * n + i];
                if (v >= 0) { k--; i = v; }
                else { v = -2 - v; joins.Add((v / n, v % n)); i = v / n; k -= 4; }
            }
            List<(double, double)> pieces = [];
            var at = from;
            foreach (var j in Enumerable.Reverse(joins)) { pieces.Add((at, b[j.Out])); at = b[j.In]; }
            pieces.Add((at, to));
            var plan = new Plan(pieces, joins.Count == 0 ? 0 : end / joins.Count - price);
            // Half a beat is not heard at the end. Beyond that the right length matters most.
            var off = Math.Abs(plan.Length - length) / mean;
            var worth = end + Math.Max(0, off - 0.5) + 0.2 * off;
            if (best == null || worth < best.Value.Worth) best = (plan, worth);
        }
        return best?.Plan ?? throw new Failure(Tr("Nie znaleziono w tym utworze miejsc, które do siebie pasują."));
    }

    /// What a fitting starts from: the chosen beginning of the song, its real end, and how long it should play.
    public sealed record Wanted(Media Media, double From, double To, double Length)
    {
        /// Reads the song when it was not read before, so not on the window's thread.
        public Plan Find()
        {
            var c = Beats.Of(Media);
            return Refit.Find(c, Beats.Find(c, From, To), From, To, Length);
        }
    }
}

public sealed partial record Montage
{
    /// All parts of one song that were made from it by an earlier fitting, in order.
    internal List<Layer> Tune(Guid id)
    {
        if (LayerOf(id) is not { Sound: true, Anchor: null } l) return [];
        var all = Layers.Where(x => x.Sound && x.Anchor == null && x.Clip.Media.Path == l.Clip.Media.Path).OrderBy(x => x.At).ToList();
        bool Meets(int i) => Math.Abs(all[i].At + all[i].Clip.Length - all[i + 1].At - Refit.Blend) < 0.02;
        int a = all.FindIndex(x => x.Id == id), b = a;
        while (a > 0 && Meets(a - 1)) a--;
        while (b + 1 < all.Count && Meets(b)) b++;
        return all[a..(b + 1)];
    }

    public Refit.Wanted Refitting(Guid id, double? to = null)
    {
        if (Tune(id) is not [var first, ..]) throw new Failure(Tr("Wskaż muzykę na osi."));
        if (first.Locked) throw new Failure(Shut);
        if (!first.Clip.Constant) throw new Failure(Tr("Muzyka ma zmienną prędkość. Najpierw ustaw stałą."));
        var length = (Math.Min(to ?? Length, Length) - first.At) * first.Clip.Speed;
        if (length < 4) throw new Failure(Tr("Muzyka zaczyna się za blisko końca filmu."));
        return new(first.Clip.Media, first.Clip.Start, Math.Max(first.Clip.Media.Duration, first.Clip.End), length);
    }

    /// Puts the pieces on the axis. Volume and other settings stay. first: the layer that begins the song.
    public Montage Fit(Guid id, Refit.Plan plan, out Guid first)
    {
        var old = Tune(id);
        if (old.Count == 0) throw new Failure(Tr("Wskaż muzykę na osi."));
        if (old.Any(l => l.Locked)) throw new Failure(Shut);
        var (head, last) = (old[0], old[^1]);
        first = head.Id;
        double v = head.Clip.Speed, at = head.At;
        List<Layer> fresh = [];
        for (var k = 0; k < plan.Pieces.Count; k++)
        {
            var (from, to) = plan.Pieces[k];
            var start = k == 0 ? from : Math.Max(0, from - Refit.Blend * v);
            var lead = (from - start) / v;
            var c = head.Clip with { Start = start, End = to, FadeIn = k == 0 ? head.Clip.FadeIn : lead, FadeOut = k == plan.Pieces.Count - 1 ? last.Clip.FadeOut : Math.Min(Refit.Blend, (to - from) / v / 2) };
            fresh.Add(k == 0 ? head with { Clip = c } : head with { Id = Guid.NewGuid(), At = at - lead, Clip = c with { Id = Guid.NewGuid() } });
            at += (to - from) / v;
        }
        // A song that ends a moment after the film would break off, so it goes quiet with it.
        if (at > Length + 0.02) fresh[^1] = fresh[^1] with { Clip = fresh[^1].Clip.Part(0, Math.Max(0.1, Length - fresh[^1].At)) with { FadeOut = Math.Max(last.Clip.FadeOut, Math.Min(0.8, at - Length + 0.2)) } };
        var place = Layers.TakeWhile(l => !old.Contains(l)).Count();
        var rest = Layers.Except(old).ToList();
        return this with { Layers = [.. rest.Take(place), .. fresh, .. rest.Skip(place)] };
    }
}
