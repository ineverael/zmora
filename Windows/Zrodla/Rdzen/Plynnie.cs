namespace Zmora.Rdzen;

/// Smooth slow motion: frames that were never recorded, made from the movement between two real ones. As Plynnie.swift.
/// They are made once into a file, so playing it costs no more than an ordinary film.
sealed record Dense(Media Media, double From, double To, int Times) : Need(Media)
{
    const int Most = 8;
    // A little more than needed, so a small trim does not start the work again.
    const double Spare = 1;
    public override string Stage => "Dorabiam klatki";

    /// How many times more frames the slowest moment needs.
    public static int Count(Clip c, int fps) => c.Media is not { HasPicture: true, Still: false, Fps: > 0 } m ? 1 : (int)Math.Clamp(Math.Ceiling(fps / (c.Slowest * m.Fps) - 0.05), 1, Most);

    /// Nothing for a clip with enough real frames, or while its objects are still being taken out.
    public static Dense? Of(Montage m, Clip c)
    {
        if (!c.Smooth || c.Media.Missing || Count(c, m.Fps) is not (> 1 and var n) || Erased.Clean(m, c) is not { } film) return null;
        var (before, after) = m.Beyond(c);
        return new(film, Math.Max(0, c.Start - before), Math.Min(film.Duration, c.End + after), n);
    }

    static string Key(string path, int times) => "plynne-" + Podklad.Short($"1|{Zyroskop.Stamp(path)}|{times}");
    /// Beginnings of names of every file made from a film.
    public static IEnumerable<string> Marks(string path) => Enumerable.Range(2, Most - 1).Select(n => Key(path, n));

    /// A longer or denser file serves as well.
    public (string Path, int Times)? Best()
    {
        for (var n = Times; n <= Most; n++)
            foreach (var f in Podklad.Files(Key(Media.Path, n)))
                if (Path.GetFileNameWithoutExtension(f).Split('-') is [_, _, var a, var b] && int.TryParse(a, out var from) && int.TryParse(b, out var to) && from / 1000.0 <= From + 0.002 && to / 1000.0 >= To - 0.002) return (f, n);
        return null;
    }
    public override string? Find() => Best()?.Path;
    double First => Math.Max(0, From - Spare);
    double Last => Math.Min(Media.Duration, To + Spare);
    public override string Target => Path.Combine(Podklad.Folder, $"{Key(Media.Path, Times)}-{Math.Round(First * 1000)}-{Math.Round(Last * 1000)}.mov");
    /// Slowed clips in which frames repeat.
    public static List<Clip> Jerky(Montage m) => [.. Podklad.Seen(m).Where(c => !c.Smooth && c.Slowest < 0.99 && Count(c, m.Fps) > 1)];

    public override void Make(CancellationToken stop, Action<double>? progress = null, Action? rest = null)
    {
        if (Find() != null) return;
        double from = First, to = Last, pace = Math.Max(24, Media.Fps) * Times;
        var bits = Math.Min(Media.Width * (double)Media.Height * 0.18, 400e6 / pace);
        var bytes = (long)((to - from) * pace * bits / 8 * 1.1);
        Between? between = null;
        try
        {
            Podklad.Write(Media, Target, from, to, bytes, Tr($"Za mało miejsca na płynne zwolnienie. Potrzeba około {Math.Max(0.1, bytes / 1e9):0.0} GB i 1 GB zapasu."), Tr("Kończy się miejsce na dysku. Przerwano płynne zwolnienie."),
                p => Podklad.Wish((int)p.Texture.Description.Width, (int)p.Texture.Description.Height, p.Codes.Ten, bits, p.Codes, Media.Transfer),
                (karta, koder, p, before) =>
                {
                    between ??= new(karta, (int)p.Texture.Description.Width, (int)p.Texture.Description.Height);
                    between.Next(p);
                    for (var k = 1; before != null && k < Times; k++)
                    {
                        between.Fill(before, p, (float)k / Times, koder);
                        koder.Send(Podklad.At(before.Source + (p.Source - before.Source) * k / Times));
                    }
                    koder.Send(Podklad.At(p.Source), p);
                }, stop, progress, rest);
        }
        finally { between?.Dispose(); }
    }
}

/// Finds where every part of one frame went in the next one, and draws moments between them.
sealed class Between : IDisposable
{
    const int Wide = 480;       // movement is looked for in pictures this large
    readonly Karta karta;
    readonly List<(Sheet A, Sheet B, Sheet X, Sheet Y)> levels = [];    // halves of halves of two frames, and two sheets for the movement
    readonly Sheet forth, back;
    readonly int top;
    bool later, moved;          // which of the two frames is the newer one, and whether the movement is known

    public Between(Karta karta, int w, int h)
    {
        this.karta = karta;
        for (int x = w, y = h; Math.Min(x, y) > 24 || levels.Count == 0;)
        {
            (x, y) = (Math.Max(2, x / 2), Math.Max(2, y / 2));
            if (Math.Max(x, y) > Wide * 2 - 1) top = levels.Count + 1;
            Sheet New() => new(karta, x, y);
            levels.Add((New(), New(), New(), New()));
        }
        top = Math.Min(top, levels.Count - 1);
        (forth, back) = (new(karta, levels[top].A.Width, levels[top].A.Height), new(karta, levels[top].A.Width, levels[top].A.Height));
    }

    void Run(string shader, Karta.Float4 a, Karta.Float4 b, Sheet to, params Vortice.Direct3D11.ID3D11ShaderResourceView[] from) => karta.Through(shader, a, b, to.Target, to.Width, to.Height, from);

    /// The next frame of the film. The later frame of one pair is the earlier one of the next.
    public void Next(Picture p)
    {
        later = !later;
        Sheet Of((Sheet A, Sheet B, Sheet X, Sheet Y) l) => later ? l.B : l.A;
        Run("Join", default, default, Of(levels[0]), p.Luma, p.Chroma);
        for (var i = 1; i < levels.Count; i++) Run("Shrink", default, default, Of(levels[i]), Of(levels[i - 1]).View);
        moved = false;
    }

    void Flow(bool forwards, Sheet result)
    {
        Sheet? last = null;
        for (var i = levels.Count - 1; i >= top; i--)
        {
            var l = levels[i];
            var (from, to) = later == forwards ? (l.A, l.B) : (l.B, l.A);
            for (var r = 0; r < 3; r++)
            {
                Run("Search", new(l.A.Width, l.A.Height, 0.006f, r == 0 ? 1 : r == 1 ? 3 : 2), new(last == null ? 2 : r == 0 ? 1 : 0, 0, 0, 0), l.X, from.View, to.View, (last ?? from).View);
                var done = i == top && r == 2 ? result : l.Y;
                Run("Settle", new(l.A.Width, l.A.Height, 0, 0), default, done, l.X.View);
                last = done;
            }
        }
    }

    /// Draws the moment t of the way from one frame to the next on the sheet of the encoder.
    public void Fill(Picture a, Picture b, float t, Koder to)
    {
        if (!moved) { Flow(true, forth); Flow(false, back); moved = true; }
        var (x, y) = later ? (levels[top].A, levels[top].B) : (levels[top].B, levels[top].A);
        var d = to.Sheet.Texture.Description;
        var size = new Karta.Float4(t, forth.Width, forth.Height, 0);
        karta.Through("MadeY", size, default, to.Luma, (int)d.Width, (int)d.Height, a.Luma, b.Luma, x.View, y.View, forth.View, back.View);
        karta.Through("MadeC", size, default, to.Chroma, (int)d.Width / 2, (int)d.Height / 2, a.Chroma, b.Chroma, x.View, y.View, forth.View, back.View);
    }

    public void Dispose()
    {
        foreach (var (a, b, x, y) in levels) { a.Dispose(); b.Dispose(); x.Dispose(); y.Dispose(); }
        forth.Dispose();
        back.Dispose();
    }

    /// Joined to the shaders of Karta, whose cbuffer and samplers it uses.
    public const string Source = """

        Texture2D<float4> m0 : register(t0);
        Texture2D<float4> m1 : register(t1);
        Texture2D<float4> m2 : register(t2);
        Texture2D<float4> m3 : register(t3);
        Texture2D<float4> m4 : register(t4);
        Texture2D<float4> m5 : register(t5);
        static const float3 heavy = float3(1.4, 1.2, 1.2);
        #define Look(tex, at) tex.SampleLevel(soft, at, 0)
        float2 Back(float2 p) { return 1 - abs(1 - abs(p)); }

        // Brightness and colour together, half as large as the picture.
        float4 Join(P p) : SV_Target {
            float2 q = 0.75 * more.zw / 2;
            float y = Look(m0, p.uv + q).r + Look(m0, p.uv - q).r + Look(m0, p.uv + float2(q.x, -q.y)).r + Look(m0, p.uv + float2(-q.x, q.y)).r;
            return float4(y / 4, Look(m1, p.uv).rg, 1);
        }
        float4 Shrink(P p) : SV_Target {
            float2 q = 0.75 * more.zw / 2;
            return (Look(m0, p.uv + q) + Look(m0, p.uv - q) + Look(m0, p.uv + float2(q.x, -q.y)) + Look(m0, p.uv + float2(-q.x, q.y))) / 4;
        }
        float Cost(float2 p, float2 v) {
            float2 n = a.xy;
            float c = 0, w = 0;
            [loop] for (int y = -2; y <= 2; y++) [loop] for (int x = -2; x <= 2; x++) {
                float2 d = float2(x, y) * 1.5 / n;
                float k = 1.0 / (1.0 + 0.25 * (x * x + y * y));
                c += k * min(dot(abs(Look(m0, Back(p + d)).rgb - Look(m1, Back(p + d + v / n)).rgb), heavy), 0.6);
                w += k;
            }
            float2 t = p + v / n;
            if (any(t < 0) || any(t > 1)) c += w * 0.15;
            return c / w;
        }
        // Tries the movements of neighbours and small steps, keeps the best. Vectors are pixels of this level.
        float4 Search(P i) : SV_Target {
            float2 n = a.xy, p = i.uv, s = 0, c[11];
            float up = b.x == 1 ? 2.0 : (b.x == 2 ? 0.0 : 1.0);
            c[0] = Look(m2, p).xy * up;
            int j;
            [loop] for (j = 0; j < 8; j++) {
                float2 d = float2(j < 3 ? -1 : (j < 5 ? 0 : 1), j < 3 ? j - 1 : (j < 5 ? (j == 3 ? -1 : 1) : j - 6));
                c[j + 1] = Look(m2, p + d * a.w / n).xy * up;
                s += c[j + 1];
            }
            s /= 8;
            c[9] = s;
            c[10] = 0;
            float2 best = c[0];
            float low = 1e9;
            [loop] for (j = 0; j < 11; j++) {
                float l = length(c[j] - s), q = Cost(p, c[j]) + a.z * l / (1 + l * 0.5);
                if (q < low) { low = q; best = c[j]; }
            }
            [loop] for (float r = b.x == 2 ? 2.0 : 1.0; r > 0.1; r *= 0.5) {
                float2 from = best;
                [loop] for (j = 0; j < 4; j++) {
                    float2 v = from + r * float2(j == 0 ? 1 : (j == 1 ? -1 : 0), j == 2 ? 1 : (j == 3 ? -1 : 0));
                    float l = length(v - s), q = Cost(p, v) + a.z * l / (1 + l * 0.5);
                    if (q < low) { low = q; best = v; }
                }
            }
            return float4(best, low, 1);
        }
        // The movement nearest to all its neighbours. Single wrong ones go, edges stay.
        float4 Settle(P i) : SV_Target {
            float4 v[9];
            int j, l;
            [unroll] for (j = 0; j < 9; j++) v[j] = m0.Load(int3(clamp(int2(i.at.xy) + int2(j % 3 - 1, j / 3 - 1), int2(0, 0), int2(a.xy) - 1), 0));
            float low = 1e9;
            float4 best = v[4];
            [loop] for (j = 0; j < 9; j++) {
                float q = 0;
                [loop] for (l = 0; l < 9; l++) q += length(v[j].xy - v[l].xy);
                if (q < low) { low = q; best = v[j]; }
            }
            return best;
        }
        // Several guesses of which movement passes here at the wanted moment. The one whose two ends look alike wins.
        // Where none does, as at a cut, the nearer real frame stays.
        float4 Midway(float2 p) {
            float2 n = a.yz, q = 1.0 / n, u = 0.75 * q;
            float t = a.x, mass = 0;
            float4 sum = 0;
            [loop] for (int g = 0; g < 18; g++) {
                int j = g < 2 ? g : 2 + (g - 2) / 2, side = g < 2 ? g : (g - 2) % 2, k;
                float2 d = j < 2 ? 0 : float2(j & 1 ? 1 : -1, j & 2 ? 1 : -1) * (j < 6 ? 1.0 : 3.0) * q, v;
                if (side == 0) {
                    v = Look(m4, p + d).xy * q;
                    [loop] for (k = 0; k < 3; k++) v = Look(m4, p + d - t * v).xy * q;
                } else {
                    v = Look(m5, p + d).xy * q;
                    [loop] for (k = 0; k < 3; k++) v = Look(m5, p + d - (1 - t) * v).xy * q;
                    v = -v;
                }
                float2 pa = p - t * v, pb = p + (1 - t) * v;
                float w = dot(abs(Look(m2, pa).rgb - Look(m3, pb).rgb), heavy);
                w += 0.5 * dot(abs(Look(m2, pa + u).rgb - Look(m3, pb + u).rgb) + abs(Look(m2, pa - u).rgb - Look(m3, pb - u).rgb), heavy);
                float one = length((v + Look(m5, pb).xy * q) * n), two = length((v - Look(m4, pa).xy * q) * n);
                float much = exp(-9 * w - (min(one, 12.0) + min(two, 12.0))) * (j < 2 ? 2.0 : 0.5);
                bool ia = all(pa >= 0) && all(pa <= 1), ib = all(pb >= 0) && all(pb <= 1);
                float s = ia && ib ? t : (ia ? 0.0 : (ib ? 1.0 : t));
                sum += lerp(Look(m0, pa), Look(m1, pb), s) * much;
                mass += much;
            }
            return (sum + (t < 0.5 ? Look(m0, p) : Look(m1, p)) * 2e-4) / (mass + 2e-4);
        }
        float MadeY(P p) : SV_Target { return Midway(p.uv).r; }
        float2 MadeC(P p) : SV_Target { return Midway(p.uv).rg; }
        """;
}
