using Vortice.Direct3D11;
using Vortice.DXGI;
using Float4 = Zmora.Rdzen.Karta.Float4;

namespace Zmora.Rdzen;

/// Pictures of effects. Only from the moment and the size of the picture, so preview and export agree.
/// The formulas are those of SztuczkiObraz and Efekty.swift. Core Image counts from the bottom, so every y here does too until it meets a pixel.
public sealed partial class Pokaz
{
    static Float4 F(double x = 0, double y = 0, double z = 0, double w = 0) => new((float)x, (float)y, (float)z, (float)w);

    /// Two sheets on which one clip is finished step by step. seen: its visible picture in the frame.
    sealed class Work(Pokaz show, Sheet a, Sheet b, Box seen)
    {
        public Sheet Now = a, Spare = b;
        public readonly Box Seen = seen;
        public readonly double Short = Math.Min(seen.Width, seen.Height);
        public readonly Float4 Place = F(seen.X, seen.Y, seen.Width, seen.Height);
        public void Swap() => (Now, Spare) = (Spare, Now);
        public void Step(string shader, Float4 one, Float4[]? extra = null, params ID3D11ShaderResourceView?[] more)
        {
            show.karta.Through(shader, one, Place, extra ?? [], Spare.Target, show.width, show.height, [Now.View, .. more]);
            Swap();
        }
        /// Something made of this picture aside, and then put back over it.
        public void Aside(string shader, Float4 one, Float4[]? extra, Action<Work> make, Action<ID3D11ShaderResourceView> use) => show.On(x => show.On(y =>
        {
            show.karta.Through(shader, one, Place, extra ?? [], x.Target, show.width, show.height, Now.View);
            var w = new Work(show, x, y, Seen);
            make(w);
            use(w.Now.View);
        }));
        public void Soft(double radius)
        {
            Step("Soft", F(radius, 0));
            Step("Soft", F(0, radius));
        }
        /// Enlarged, turned and moved around the middle of the picture.
        public void Moved(double scale = 1, double turn = 0, double x = 0, double y = 0) => Step("Moved", F(scale, Math.Cos(turn), Math.Sin(turn)), [F(x, y)]);
    }

    // The order does not depend on how the user clicked: the scene first, then the camera, then the finish.
    static readonly Trik[] order = [Trik.Soft, Trik.Solo, Trik.Rays, Trik.Fog, Trik.Rain, Trik.Snow, Trik.Lightning, Trik.Mirror, Trik.Kaleidoscope, Trik.Shake, Trik.Punch, Trik.Push, Trik.Comic, Trik.Pixels, Trik.Glitch, Trik.Negative, Trik.Film, Trik.Flash, Trik.Strobe];

    /// Even steps between random numbers, without jumps.
    static double Wander(double t, int seed)
    {
        var i = (long)Math.Floor(t);
        double x = t - i, u = x * x * (3 - 2 * x), a = Dice(i, seed) * 2 - 1, b = Dice(i + 1, seed) * 2 - 1;
        return a + (b - a) * u;
    }
    /// How bright a lightning is: a few uneven flashes, then dark.
    static double Bolt(double x) => x is < 0 or >= 0.9 ? 0 : Math.Max(Math.Max(0, 1 - x / 0.10), Math.Max(x > 0.16 ? Math.Max(0, 0.75 * (1 - (x - 0.16) / 0.10)) : 0, x > 0.34 ? Math.Max(0, 0.95 * Math.Exp(-(x - 0.34) * 7)) : 0));

    /// who: where the person is, nothing when it is not known yet.
    void Tricks(Work w, IReadOnlyList<TrickNow> all, double t, ID3D11ShaderResourceView? who)
    {
        if (w.Seen.Width <= 2 || w.Seen.Height <= 2) return;
        foreach (var k in order) foreach (var x in all) if (x.Kind == k) One(w, x, t, who);
    }

    void One(Work w, TrickNow x, double t, ID3D11ShaderResourceView? who)
    {
        double p = x.Power, since = x.Since ?? 0, low = w.Short;
        switch (x.Kind)
        {
            // The person is taken out before the blur, or a bright edge would stay around them.
            case Trik.Soft: if (who != null) w.Aside("Copy", default, null, b => { b.Step("Hole", default, null, who); b.Soft(low * (0.004 + 0.03 * p)); }, back => w.Step("Backed", default, null, back, who)); break;
            case Trik.Solo: if (who != null) w.Step("Solo", F(Math.Min(1, 0.3 + p)), null, who); break;
            // Far away goes behind the person. Only a little of the near layer passes in front.
            case Trik.Snow or Trik.Rain or Trik.Fog:
                if (x.Behind && who != null) w.Aside("Copy", default, null, f => { if (x.Kind != Trik.Fog) Air(f, x, t, true, 0.35); }, front => { Air(w, x, t); w.Step("Person", default, null, front, who); });
                else Air(w, x, t);
                break;
            case Trik.Lightning:
            {
                // Strikes come unevenly, every 3 to 6 seconds.
                var n = (long)Math.Floor(t / 4.5);
                var k = Bolt(x.Since ?? t - (n * 4.5 + 1.4 * Dice(n, 910)));
                if (k > 0.005) w.Step("Sky", F(k * p * 0.75));
                break;
            }
            case Trik.Rays:
            {
                // Light goes out from bright places, away from a point over the picture.
                double cx = w.Seen.X + w.Seen.Width * (0.5 + 0.45 * x.Side), cy = w.Seen.Y - w.Seen.Height * 0.05, k = 1.7 * p * (0.94 + 0.06 * Wander(t * 0.8, 921));
                w.Aside("Bright", default, null, l => { l.Step("Zoomed", F(cx, cy, 0.18)); l.Step("Zoomed", F(cx, cy, 0.34)); }, light => w.Step("Screen", F(k, k * 0.93, k * 0.78), null, light));
                break;
            }
            case Trik.Shake:
            {
                var k = p * (x.Since == null ? 0.55 : Math.Exp(-since * 6) * 1.6);
                double s = t * (x.Since == null ? 7 : 15), far = low * 0.022 * k;
                if (k > 0.002) w.Moved(1 + 0.05 * Math.Min(1, k * 1.2), 0.012 * k * Wander(s, 933), far * Wander(s, 931), far * Wander(s, 932));
                break;
            }
            case Trik.Push:
            {
                // Every second moment goes back out.
                double u = Math.Min(1, since / 0.28), e = 1 - Math.Pow(1 - u, 3), z = 1 + (0.15 + 0.55 * p) * (x.Count % 2 == 0 ? e : 1 - e), blur = u < 1 ? 0.22 * p * Math.Sin(Math.PI * u) * low / 1080 : 0;
                if (z != 1) w.Moved(z);
                if (blur > 0.003) w.Step("Zoomed", F(w.Seen.X + w.Seen.Width / 2, w.Seen.Y + w.Seen.Height / 2, blur));
                break;
            }
            case Trik.Punch: if (Math.Exp(-since * 9) * (0.04 + 0.12 * p) is >= 0.0005 and var hard) w.Moved(1 + hard); break;
            case Trik.Film: Film(w, p, t); break;
            case Trik.Comic: w.Aside("Copy", default, null, b => b.Soft(2.2 * low / 1080), flat => w.Step("Comic", F(Math.Max(0.5, low / 1080), Math.Min(1, p * 1.6)), null, flat)); break;
            case Trik.Pixels: w.Step("Pixels", F(Math.Max(2, Math.Round(low * (0.006 + 0.05 * p))))); break;
            case Trik.Kaleidoscope: w.Moved(1.05); w.Step("Kaleidoscope", F(4 + Math.Round(p * 8, MidpointRounding.AwayFromZero), t * 0.15 % (2 * Math.PI))); break;
            // Low strength mirrors sides, high also top and bottom.
            case Trik.Mirror: w.Step("Mirror", F(p > 0.6 ? 1 : 0)); break;
            case Trik.Negative: if (x.Since == null || since <= 0.12 + 0.2 * p) w.Step("Negative", F(x.Since == null ? p : 1)); break;
            // Three times a second at most. Faster flashing can cause a seizure.
            case Trik.Strobe: if (t * 3 % 1 >= 0.5) w.Step("Toned", F(0, 0, 0, 0.9 * p)); break;
            case Trik.Glitch:
            {
                var k = p;
                if (x.Since != null) { if (since >= 0.35) break; }
                else
                {
                    // Short bursts with quiet between them.
                    var n = (long)Math.Floor(t * 2.5);
                    if (Dice(n, 941) >= 0.25 + 0.35 * p) break;
                    k *= 0.6 + 0.4 * Dice(n, 942);
                }
                Glitch(w, (int)Math.Floor(t * 15 + 0.001), k);
                break;
            }
            case Trik.Flash: if (Math.Exp(-since * 7) * (0.3 + 0.7 * p) is >= 0.004 and var f) w.Step("Toned", F(f, f, f, f)); break;
        }
    }

    // MARK: weather

    ID3D11ShaderResourceView?[] tiles = new ID3D11ShaderResourceView?[6];

    /// near: only the nearest layer, as strong as told.
    void Air(Work w, TrickNow x, double t, bool near = false, double much = 1)
    {
        double p = x.Power, side = x.Side, low = w.Short, unit = low / 1080;
        void Tile(int tile, double sx, double sy, double mx, double my, double lean, double r, double g, double b, double k) =>
            w.Step("Air", F(mx, my, 1 / sx, 1 / sy), [F(Math.Cos(lean), Math.Sin(lean)), F(r, g, b, k)], tiles[tile] ??= Drawn(tile));
        void Layer(int tile, double scale, double fall, double blow, double sway, double k)
        {
            // Leaning rain goes the way it leans.
            var rain = x.Kind == Trik.Rain;
            double size = 1024 * scale * unit, mx = rain ? 0 : blow * t * low + sway * low * Math.Sin(t * 0.9 + scale * 7), my = -(rain ? Math.Sqrt(fall * fall + blow * blow) : fall) * t * low;
            Tile(tile, size, size, mx % size, my % size, rain ? Math.Atan2(blow, fall) : 0, rain ? 0.86 : 1, rain ? 0.91 : 1, 1, k);
        }
        switch (x.Kind)
        {
            // From far away to near.
            case Trik.Snow:
                if (!near) Layer(0, 0.75, 0.10, 0.07 * side, 0.006, Math.Min(1, 0.35 + 0.6 * p));
                // Dense snow has a second far layer.
                if (!near && p > 0.5) Layer(0, 1.1, 0.13, 0.10 * side, 0.009, (p - 0.5) * 1.6);
                if (!near) Layer(1, 1, 0.17, 0.13 * side, 0.012, Math.Min(1, 0.2 + 0.9 * p));
                Layer(2, 1.5, 0.30, 0.24 * side, 0.02, Math.Min(1, p * 1.1) * 0.85 * much);
                break;
            case Trik.Rain:
                if (!near) Layer(3, 0.8, 1.9, 0.55 * side, 0, Math.Min(1, 0.3 + 0.6 * p));
                Layer(4, 1.2, 2.9, 0.85 * side, 0, Math.Min(1, 0.15 + 0.75 * p) * much);
                break;
            default:
                double a = 0.45 * p, wind = side == 0 ? 0.03 : 0.16 * side;
                void Bank(double scale, double speed, double k, double seed)
                {
                    double high = low * scale, wide = high * 1.6;
                    Tile(5, wide, high, (speed * t * low + seed * low) % wide, seed * low * 0.37, 0, 0.86, 0.89, 0.93, k);
                }
                // Core Image multiplies this colour by its own visibility once more, so the haze takes light away.
                w.Step("Toned", F(0.80 * a * a, 0.83 * a * a, 0.87 * a * a, a));
                Bank(1.5, wind, Math.Min(1, 0.85 * p), 0.2);
                Bank(2.4, wind * 1.7, 0.4 * p, 1.3);
                break;
        }
    }

    /// Tiles drawn once. What crosses an edge comes back on the other side.
    ID3D11ShaderResourceView Drawn(int tile) => tile switch
    {
        0 => Grey(Flakes(11, 620, 2.5, 6), 1024), 1 => Grey(Flakes(23, 240, 5, 11), 1024), 2 => Grey(Flakes(37, 46, 11, 26), 1024),
        3 => Grey(Streaks(41, 520, 50, 120, 2.2), 1024), 4 => Grey(Streaks(59, 170, 130, 260, 3.4), 1024), _ => Grey(Clouds(71), 256)
    };

    static double[] Flakes(int seed, int count, double least, double most)
    {
        const int n = 1024;
        var v = new double[n * n];
        for (var k = 0; k < count; k++)
        {
            double x = n * Dice(seed, k * 4), y = n * Dice(seed, k * 4 + 1), r = least + (most - least) * Math.Pow(Dice(seed, k * 4 + 2), 2), a = 0.55 + 0.45 * Dice(seed, k * 4 + 3);
            Over(v, n, x - r, y - r, x + r, y + r, (px, py) =>
            {
                var d = Math.Sqrt((px - x) * (px - x) + (py - y) * (py - y)) / r;
                return d >= 1 ? 0 : a * (d < 0.45 ? 1 - 0.25 * d / 0.45 : 0.75 * (1 - d) / 0.55);
            });
        }
        return v;
    }
    static double[] Streaks(int seed, int count, double least, double most, double wide)
    {
        const int n = 1024;
        var v = new double[n * n];
        for (var k = 0; k < count; k++)
        {
            double x = n * Dice(seed, k * 4), y = n * Dice(seed, k * 4 + 1), l = least + (most - least) * Dice(seed, k * 4 + 2), a = 0.25 + 0.5 * Dice(seed, k * 4 + 3), half = wide * (0.7 + 0.6 * Dice(seed + 1, k)) / 2;
            foreach (var (from, to, part) in new[] { (0.0, 0.5, 0.4), (0.35, 0.85, 0.7), (0.7, 1.0, 1.0) })
            {
                double low = y + l * (1 - to), high = y + l * (1 - from);
                Over(v, n, x - half - 1, low - half - 1, x + half + 1, high + half + 1, (px, py) =>
                {
                    double dy = Math.Max(0, Math.Max(low - py, py - high)), d = Math.Sqrt((px - x) * (px - x) + dy * dy);
                    return a * part * 0.85 * Math.Clamp(half - d + 0.5, 0, 1);
                });
            }
        }
        return v;
    }
    static void Over(double[] v, int n, double x0, double y0, double x1, double y1, Func<double, double, double> cover)
    {
        for (var y = (int)Math.Floor(y0); y <= y1; y++)
            for (var x = (int)Math.Floor(x0); x <= x1; x++)
            {
                var i = (y % n + n) % n * n + (x % n + n) % n;
                v[i] += (1 - v[i]) * cover(x + 0.5, y + 0.5);
            }
    }
    /// Soft clouds that join at the edges.
    static double[] Clouds(int seed)
    {
        const int n = 256;
        var v = new double[n * n];
        static double S(double t) => t * t * t * (t * (t * 6 - 15) + 10);
        foreach (var (cells, part) in new[] { (3, 0.5), (6, 0.27), (12, 0.15), (24, 0.08) })
            for (var y = 0; y < n; y++)
                for (var x = 0; x < n; x++)
                {
                    double fx = (double)x / n * cells, fy = (double)y / n * cells;
                    int ix = (int)fx, iy = (int)fy;
                    double D(int a, int b) => Dice(seed + cells, a % cells * 97 + b % cells);
                    double u = S(fx - ix), w = S(fy - iy), top = D(ix, iy) + (D(ix + 1, iy) - D(ix, iy)) * u, low = D(ix, iy + 1) + (D(ix + 1, iy + 1) - D(ix, iy + 1)) * u;
                    v[y * n + x] += part * (top + (low - top) * w);
                }
        return [.. v.Select(a => Math.Clamp((a - 0.28) / 0.44, 0, 1))];
    }
    ID3D11ShaderResourceView Grey(double[] v, int n)
    {
        var p = v.Select(a => (byte)Math.Round(a * 255)).ToArray();
        using var texture = karta.Device.CreateTexture2D(new Texture2DDescription(Format.R8_UNorm, (uint)n, (uint)n, 1, 0, BindFlags.ShaderResource | BindFlags.RenderTarget, miscFlags: ResourceOptionFlags.GenerateMips));
        karta.Context.UpdateSubresource(p, texture, 0, (uint)n);
        var view = karta.Device.CreateShaderResourceView(texture);
        karta.Context.GenerateMips(view);
        return view;
    }

    // MARK: camera and film faults

    /// Colours come apart and strips of the picture jump aside.
    void Glitch(Work w, int n, double k)
    {
        var far = w.Seen.Width * 0.018 * k;
        w.Step("Split", F(far * (0.4 + Dice(n, 951)), far * (0.4 + Dice(n, 952))));
        karta.Stamp(w.Now.View, new(0, 0, width, height), null, w.Spare.Target, width, height, true);
        double bottom = height - w.Seen.Bottom;
        for (var j = 0; j < 3 + (int)(k * 6); j++)
        {
            double h = w.Seen.Height * (0.015 + 0.10 * Dice(n, 960 + j)), y = Math.Round(bottom + (w.Seen.Height - h) * Dice(n, 980 + j)), x = w.Seen.Width * 0.14 * k * (Dice(n, 1000 + j) * 2 - 1);
            h = Math.Round(h);
            karta.Part("Band", new(w.Seen.X, height - y - h, w.Seen.Width, h), F(x), w.Place, w.Spare.Target, width, height, w.Now.View);
        }
        w.Swap();
    }

    void Film(Work w, double p, double t)
    {
        var n = (long)Math.Floor(t * 18 + 0.001);
        // The film shakes in its gate 18 times a second.
        w.Moved(1.02, 0, w.Short * 0.003 * p * (Dice(n, 1101) - 0.5) * 2, w.Short * 0.005 * p * (Dice(n, 1102) - 0.5) * 2);
        w.Step("Warm", F(0.45 + 0.55 * p, 1 + 0.10 * p * (Dice(n, 1103) - 0.5)));
        Faults(w, new() { Dust = Math.Min(1, 0.35 + 0.6 * p), Leak = 0.35 * p }, t);
        Polish(w, new() { Vignette = 0.35 + 0.35 * p, VignetteSize = 0.45, Grain = 0.25 + 0.45 * p, GrainSize = 0.8 }, t);
    }

    /// Movement of light and film faults of a style.
    void Faults(Work w, Effects e, double t)
    {
        if (e.Empty || w.Seen.Width <= 1 || w.Seen.Height <= 1) return;
        double low = w.Short;
        if (e.Glow > 0 || e.Halation > 0)
        {
            void Halo(bool on, double from, double to, double radius, Float4 tint, Action<ID3D11ShaderResourceView?> use)
            {
                if (on) w.Aside("Lights", F(from, to), [tint], l => l.Soft(low * radius), use); else use(null);
            }
            Halo(e.Glow > 0, 0.55, 0.95, 0.025, default, wide => Halo(e.Halation > 0, 0.78, 0.97, 0.008, F(1, 0.35, 0.1, 1), red => w.Step("Lit", F(0.75 * e.Glow, 0.9 * e.Halation), null, wide, red)));
        }
        if (e.Fringe > 0) w.Step("Fringe", F(0.004 * e.Fringe));
        if (e.Leak > 0)
        {
            var spots = new Float4[6];
            for (var n = 0; n < 3; n++)
            {
                // Each spot has its own rhythm of 3 to 6 seconds and rises and falls evenly.
                double period = 3 + 3 * Dice(n, 1), at = t / period + Dice(n, 2);
                var turn = (long)Math.Floor(at);
                var x = at - turn;
                if (Dice(turn, 10 + n) >= (n == 0 ? 0.9 : 0.5)) continue;
                double power = Math.Pow(Math.Sin(Math.PI * x), 2) * e.Leak * (0.55 + 0.45 * Dice(turn, 20 + n)), along = 0.15 + 0.7 * Dice(turn, 40 + n) + 0.12 * (x - 0.5), edge = Dice(turn, 30 + n) < 0.5 ? -0.04 : 1.04;
                var sides = w.Seen.Height > w.Seen.Width || Dice(turn, 50 + n) < 0.6;
                double u = sides ? edge : along, v = sides ? along : edge;
                spots[n] = F(w.Seen.X + w.Seen.Width * u, w.Seen.Y + w.Seen.Height * (1 - v), low * (0.32 + 0.1 * Dice(turn, 70 + n)), power * 0.85);
                spots[3 + n] = F(0.32 + 0.2 * Dice(turn, 60 + n));
            }
            if (spots.Any(s => s.W > 0)) w.Step("Leak", default, spots);
        }
        if (e.Tape > 0)
        {
            // Colour runs sideways and the whole picture leans and floats by at most 0.3% of its width.
            double wave = 0.0015 * w.Seen.Width * e.Tape, move = wave * (0.6 * Math.Sin(t * 2.1) + 0.4 * Math.Sin(t * 5.3)), lean = wave * Math.Sin(t * 1.3) / w.Seen.Height * 2;
            w.Step("Tape", F(move, lean, Math.Max(0.5, low * 0.012), Math.Min(1, e.Tape * 1.4)), [F(low / 270, 1 - 0.2 * e.Tape)]);
        }
        if (e.Dust > 0)
        {
            // A new set 12 times a second. A scratch stays in its place for a while.
            var n = (long)Math.Floor(t * 12 + 0.0001);
            var count = (int)Math.Round(e.Dust * 5 * Dice(n, 100) + 0.4 * e.Dust, MidpointRounding.AwayFromZero);
            var specks = new Float4[2 * count];
            for (var k = 0; k < count; k++)
            {
                var turn = 2 * Math.PI * Dice(n, 800 + k);
                specks[2 * k] = F(w.Seen.X + w.Seen.Width * Dice(n, 200 + k), w.Seen.Bottom - w.Seen.Height * Dice(n, 300 + k), low * (0.0012 + 0.0028 * Math.Pow(Dice(n, 400 + k), 3)), 1 + 1.5 * Dice(n, 700 + k));
                specks[2 * k + 1] = F(Dice(n, 500 + k) < 0.6 ? 0.95 * karta.White : 0.04, 0.35 + 0.5 * e.Dust * Dice(n, 600 + k), Math.Cos(turn), Math.Sin(turn));
            }
            var slow = (long)Math.Floor(t * 1.5);
            var scratch = Dice(slow, 900) < 0.16 * e.Dust + 0.04;
            if (count > 0 || scratch) w.Step("Dust", F(count, w.Seen.X + w.Seen.Width * (0.08 + 0.84 * Dice(slow, 901)) + low * 0.002 * Math.Sin(t * 9), low * 0.0011, scratch ? 0.18 + 0.25 * e.Dust * Dice(n, 902) : 0), specks);
        }
    }

    // a: numbers of a step, b: the visible picture in pixels, extra: more numbers.
    internal const string TrickSource = """

        Texture2D<float4> third : register(t2);
        static const float3 grey = float3(0.2126, 0.7152, 0.0722);
        #define PICTURE float4 c = done.SampleLevel(soft, p.uv, 0); if (Out(p.at.xy)) return c;
        // From the bottom left corner of the picture, and back to a pixel.
        float2 Up(float2 at) { return float2(at.x - b.x, b.y + b.w - at.y); }
        float2 Down(float2 q) { return float2(b.x + q.x, b.y + b.w - q.y); }
        float4 Look(float2 at) { return done.SampleLevel(soft, Held(at), 0); }
        float Smooth(float x) { x = saturate(x); return x * x * (3 - 2 * x); }
        // Light in parts of white.
        float3 Screened(float3 c, float3 light) { return c + light * max(0, level.x - c); }

        // Two cubes with a way between them, everywhere or in a mask. extra: the whole picture, the mask, its angle and kind.
        float4 Colour(P p) : SV_Target {
            float4 c = done.SampleLevel(soft, p.uv, 0);
            if (c.a <= 0) return c;
            float3 v = saturate(c.rgb / c.a), at = v * (63.0 / 64) + 0.5 / 64, u = a.x > 0 ? cube.SampleLevel(soft, at, 0).rgb : v;
            if (a.w > 0) u = lerp(u, a.y > 0 ? next.SampleLevel(soft, at, 0).rgb : v, a.w);
            if (a.z > 0) {
                float2 d = p.at.xy - extra[0].xy - extra[1].xy * extra[0].zw, way = extra[2].xy;
                float2 q = float2(d.x * way.x + d.y * way.y, d.y * way.x - d.x * way.y);
                float k = extra[2].w % 2 > 0.5 ? Smooth((1 - length(q * 2 / (extra[1].zw * extra[0].zw))) / extra[2].z) : Smooth(0.5 - q.y / (extra[2].z * extra[0].w));
                u = lerp(v, u, extra[2].w > 1.5 ? 1 - k : k);
            }
            return float4(u * c.a, c.a);
        }

        // A person is kept from the second picture, the rest from the first.
        float Who(Texture2D<float4> mask, float2 at) { return mask.SampleLevel(soft, (at - b.xy) / b.zw, 0).r; }
        float4 Person(P p) : SV_Target { PICTURE return lerp(c, other.SampleLevel(soft, p.uv, 0), Who(third, p.at.xy)); }
        float4 Hole(P p) : SV_Target { PICTURE return c * (1 - Who(other, p.at.xy)); }
        float4 Backed(P p) : SV_Target { PICTURE float4 back = other.SampleLevel(soft, p.uv, 0); return float4(lerp(back.rgb / max(back.a, 0.0001), c.rgb, Who(third, p.at.xy)), c.a); }
        float4 Solo(P p) : SV_Target { PICTURE return float4(lerp(lerp(c.rgb, dot(c.rgb, grey).xxx, a.x), c.rgb, Who(other, p.at.xy)), c.a); }
        // A part of a picture made much smaller.
        float4 Small(P p) : SV_Target {
            float4 sum = 0;
            for (int y = 0; y < 4; y++) for (int x = 0; x < 4; x++) sum += done.SampleLevel(soft, a.xy + (p.uv + (float2(x, y) - 1.5) / 4 * more.zw) * a.zw, 0);
            return float4(sum.rgb / 16, 1);
        }
        float4 Copy(P p) : SV_Target { return done.SampleLevel(soft, p.uv, 0); }
        float4 Air(P p) : SV_Target {
            float2 q = Up(p.at.xy);
            q = float2(q.x * extra[0].x + q.y * extra[0].y, q.y * extra[0].x - q.x * extra[0].y) - a.xy;
            float v = dots.Sample(tiled, q * a.zw) * extra[1].w;
            PICTURE
            return float4(extra[1].rgb * level.x * v + c.rgb * (1 - v), c.a);
        }
        // A colour already multiplied by its own visibility.
        float4 Toned(P p) : SV_Target { PICTURE return float4(c.rgb * (1 - a.w) + a.rgb * level.x, c.a); }
        float4 Sky(P p) : SV_Target { PICTURE return float4(Screened(c.rgb, a.x * lerp(float3(0.35, 0.38, 0.45), float3(0.88, 0.93, 1), Up(p.at.xy).y / b.w)), c.a); }
        float4 Bright(P p) : SV_Target { PICTURE return float4(saturate(3 * dot(c.rgb, grey) / level.x - 1.5).xxx, 1); }
        float4 Screen(P p) : SV_Target { PICTURE return float4(Screened(c.rgb, a.rgb * other.SampleLevel(soft, p.uv, 0).rgb), c.a); }
        float4 Zoomed(P p) : SV_Target {
            PICTURE
            float4 sum = 0;
            for (int i = 0; i < 32; i++) sum += Look(a.xy + (p.at.xy - a.xy) * (1 - a.z * i / 32));
            return sum / 32;
        }
        float4 Moved(P p) : SV_Target {
            PICTURE
            float2 q = Up(p.at.xy) - b.zw / 2 - extra[0].xy;
            return Look(Down(float2(q.x * a.y + q.y * a.z, q.y * a.y - q.x * a.z) / a.x + b.zw / 2));
        }
        float4 Soft(P p) : SV_Target {
            PICTURE
            float4 sum = 0; float all = 0;
            for (int i = -16; i <= 16; i++) {
                float w = exp(-i * i * 9.0 / 512);
                sum += w * Look(p.at.xy + a.xy * i * 3 / 16);
                all += w;
            }
            return sum / all;
        }
        // Flat colours and dark edges. a.x: one pixel of a picture 1080 high.
        float4 Comic(P p) : SV_Target {
            PICTURE
            float3 x = 0, y = 0;
            for (int i = -1; i <= 1; i++) {
                float w = (i == 0 ? 2 : 1) / 4.0;
                x += w * (Look(p.at.xy + float2(1, i) * a.x).rgb - Look(p.at.xy + float2(-1, i) * a.x).rgb);
                y += w * (Look(p.at.xy + float2(i, 1) * a.x).rgb - Look(p.at.xy + float2(i, -1) * a.x).rgb);
            }
            float3 flat = round(saturate(other.SampleLevel(soft, p.uv, 0).rgb) * 6) / 6;
            flat = max(0, lerp(dot(flat, grey).xxx, flat, 1.35)) * saturate(1.25 - 1.2 * 3.5 * dot(sqrt(x * x + y * y), 1));
            return float4(lerp(c.rgb, saturate(flat), a.y), c.a);
        }
        float4 Pixels(P p) : SV_Target {
            PICTURE
            float2 cell = floor(Up(p.at.xy) / a.x);
            float4 sum = 0;
            for (int i = 0; i < 16; i++) sum += Look(Down((cell + (float2(i % 4, i / 4) + 0.5) / 4) * a.x));
            return sum / 16;
        }
        float4 Kaleidoscope(P p) : SV_Target {
            PICTURE
            float2 q = Up(p.at.xy) - b.zw / 2;
            float part = 6.2831853 / a.x, t = atan2(q.y, q.x) - a.y;
            t -= part * floor(t / part);
            if (t > part / 2) t = part - t;
            return Look(Down(float2(cos(t + a.y), sin(t + a.y)) * length(q) + b.zw / 2));
        }
        float4 Mirror(P p) : SV_Target {
            PICTURE
            float2 q = p.at.xy - b.xy;
            if (q.x > b.z / 2) q.x = b.z - q.x;
            if (a.x > 0 && q.y > b.w / 2) q.y = b.w - q.y;
            return Look(b.xy + q);
        }
        float4 Negative(P p) : SV_Target { PICTURE return float4(lerp(c.rgb, max(0, level.x - c.rgb), a.x), c.a); }
        float4 Split(P p) : SV_Target { PICTURE return float4(Look(p.at.xy - float2(a.x, 0)).r, c.g, Look(p.at.xy + float2(a.y, 0)).b, c.a); }
        float4 Band(P p) : SV_Target { return Look(p.at.xy - float2(a.x, 0)); }
        float4 Warm(P p) : SV_Target {
            PICTURE
            float3 w = float3(dot(c.rgb, float3(0.62, 0.36, 0.08)) + 0.035 * level.x, dot(c.rgb, float3(0.24, 0.66, 0.07)) + 0.025 * level.x, dot(c.rgb, float3(0.20, 0.30, 0.38)) + 0.02 * level.x);
            return float4(lerp(c.rgb, w, a.x) * a.y, c.a);
        }
        // Which light goes out around it. White never grows brighter than white.
        float4 Lights(P p) : SV_Target {
            PICTURE
            float y = dot(c.rgb, grey) / level.x;
            return float4(saturate((extra[0].a > 0 ? extra[0].rgb * min(1, y) : c.rgb / level.x) * Smooth((y - a.x) / (a.y - a.x))), 1);
        }
        float4 Lit(P p) : SV_Target { PICTURE return float4(Screened(c.rgb, other.SampleLevel(soft, p.uv, 0).rgb * a.x + third.SampleLevel(soft, p.uv, 0).rgb * a.y), c.a); }
        float4 Fringe(P p) : SV_Target {
            PICTURE
            float2 m = b.xy + b.zw / 2, d = p.at.xy - m;
            return float4(Look(m + d / (1 + a.x)).r, c.g, Look(m + d / (1 - a.x)).b, c.a);
        }
        float4 Leak(P p) : SV_Target {
            PICTURE
            float3 light = 0;
            for (int i = 0; i < 3; i++) if (extra[i].w > 0) light += float3(1, extra[3 + i].x, 0.09) * extra[i].w * Smooth(1 - length(p.at.xy - extra[i].xy) / extra[i].z);
            return float4(Screened(c.rgb, light), c.a);
        }
        float4 Tape(P p) : SV_Target {
            PICTURE
            float y = Up(p.at.xy).y;
            float2 at = p.at.xy - float2(a.x + a.y * (y - b.w / 2), 0);
            float3 plain = Look(at).rgb, run = 0;
            for (int i = -8; i <= 8; i++) run += Look(at + float2(a.z * i / 8, 0)).rgb;
            // Colour from the blurred picture, brightness from the clear one.
            const float3 k = float3(0.30, 0.59, 0.11);
            float l = dot(plain, k);
            run = run / 17 + l - dot(run / 17, k);
            float low = min(run.r, min(run.g, run.b)), high = max(run.r, max(run.g, run.b));
            if (low < 0) run = l + (run - l) * l / (l - low);
            if (high > 1) run = l + (run - l) * (1 - l) / (high - l);
            float stripe = Smooth(abs(frac(y / extra[0].x / 2) * 2 - 1) * 1.4 - 0.2);
            return float4(lerp(plain, run, a.w) * lerp(extra[0].y, 1, stripe), c.a);
        }
        float4 Dust(P p) : SV_Target {
            PICTURE
            for (int i = 0; i < (int)a.x; i++) {
                float4 s = extra[2 * i], k = extra[2 * i + 1];
                float2 d = (p.at.xy - s.xy) * float2(1, -1);
                d = float2((d.x * k.z + d.y * k.w) / s.w, d.y * k.z - d.x * k.w);
                c.rgb = lerp(c.rgb, k.xxx, k.y * saturate((s.z * 1.3 - length(d)) / (s.z * 0.8)));
            }
            c.rgb = lerp(c.rgb, float3(0.9, 0.9, 0.85) * level.x, a.w * saturate(min(p.at.x + 0.5, a.y + a.z) - max(p.at.x - 0.5, a.y)));
            return c;
        }
        """;
}
