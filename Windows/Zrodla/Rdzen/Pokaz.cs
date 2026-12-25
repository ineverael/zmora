using Vortice.Direct3D11;
using Vortice.DXGI;
using Vortice.Mathematics;
using Float4 = Zmora.Rdzen.Karta.Float4;

namespace Zmora.Rdzen;

public enum Compare { After, Before, Half }

/// Decoded pictures of one clip for one moment: what is seen now and while the shutter is open, and earlier ones for the echo, the newest first.
sealed record Shots(List<Picture> Now, List<Picture> Ghosts);

/// Puts one moment of the montage together: clips, transitions, overlays, bars and titles. Preview and export use the same code.
/// The rules are those of Kompozytor, SztuczkiObraz, Rozmycie and Wykonczenie.swift.
/// final: for the finished film, which waits for everything that the preview shows a little later.
/// ready: called when a colour that was not there yet can be shown.
public sealed partial class Pokaz(Karta karta, bool final = false, Action? ready = null) : IDisposable
{
    readonly Karta karta = karta;
    readonly Farby colours = new(karta, final ? null : ready ?? (() => { }));
    /// Shows the recording without its correction and effects, or beside it.
    public Compare Compare { get; set; }
    readonly Pismo words = new(karta);
    readonly Osoby people = new(karta, final, ready);
    ID3D11ShaderResourceView? noise;
    int width, height;

    // MARK: spare pictures of the size of the frame

    sealed class Sheet(ID3D11Texture2D texture, ID3D11RenderTargetView target, ID3D11ShaderResourceView view) : IDisposable
    {
        public readonly ID3D11RenderTargetView Target = target;
        public readonly ID3D11ShaderResourceView View = view;
        public void Dispose() { View.Dispose(); Target.Dispose(); texture.Dispose(); }
    }
    readonly Stack<Sheet> sheets = [];

    Sheet Borrow(bool black = false)
    {
        if (!sheets.TryPop(out var s))
        {
            var t = karta.Device.CreateTexture2D(new Texture2DDescription(Format.R16G16B16A16_Float, (uint)width, (uint)height, 1, 1, BindFlags.RenderTarget | BindFlags.ShaderResource));
            s = new(t, karta.Device.CreateRenderTargetView(t), karta.Device.CreateShaderResourceView(t));
        }
        karta.Context.ClearRenderTargetView(s.Target, new Color4(0, 0, 0, black ? 1 : 0));
        return s;
    }

    /// Lends a sheet for one piece of work.
    void On(Action<Sheet> work, bool black = false)
    {
        var s = Borrow(black);
        try { work(s); } finally { sheets.Push(s); }
    }

    // MARK: composing

    internal void Draw(Montage m, double t, Func<Clip, Shots> shown, ID3D11RenderTargetView target, int w, int h, bool titles = true)
    {
        if ((w, h) != (width, height))
        {
            while (sheets.TryPop(out var s)) s.Dispose();
            (width, height) = (w, h);
        }
        colours.Turn();
        Whole(m, t, shown, target, titles, Compare);
        if (Compare != Compare.Half) return;
        On(s =>
        {
            Whole(m, t, shown, s.Target, titles, Compare.Before);
            karta.Stamp(s.View, new(0, 0, w / 2 - 1, h), null, target, w, h);
        });
        karta.Fill(new(w / 2 - 1, 0, 2, h), 0, 1, target, w, h);
    }

    void Whole(Montage m, double t, Func<Clip, Shots> shown, ID3D11RenderTargetView target, bool titles, Compare compare)
    {
        if (!titles || !m.Titles.Any(x => x.Behind && m.Shown(x) is { } at && Pismo.Strength(x, at, t) > 0))
        {
            Scene(m, t, shown, target, compare);
            if (titles) words.Draw(m, t, target, width, height);
            return;
        }
        On(plain => On(lettered =>
        {
            Box all = new(0, 0, width, height);
            Scene(m, t, shown, plain.Target, compare);
            // A cut brings other people.
            var clip = m.Clips.Count > 0 ? m.Clips[m.Find(t).Index].Id : default;
            var mask = people.Mask(plain.View, width, height, all, (clip, compare), t, m);
            karta.Stamp(plain.View, all, 1, lettered.Target, width, height);
            words.Draw(m, t, lettered.Target, width, height, true);
            if (mask == null) karta.Stamp(lettered.View, all, 1, target, width, height);
            else karta.Through("Person", default, F(0, 0, width, height), target, width, height, lettered.View, plain.View, mask);
            words.Draw(m, t, target, width, height, false);
        }));
    }

    void Scene(Montage m, double t, Func<Clip, Shots> shown, ID3D11RenderTargetView target, Compare compare)
    {
        var (w, h) = (width, height);
        karta.Context.ClearRenderTargetView(target, new Color4(0, 0, 0, 1));
        if (m.Clips.Count == 0) return;
        Box all = new(0, 0, w, h);
        void Put(Clip c, double start, Pane? pane, Box slot, ID3D11RenderTargetView to)
        {
            var pictures = shown(c);
            if (pictures.Now.Count > 0) One(m, c, t, start, new(m.Shape, pane), slot, pictures, to, compare);
        }
        var (main, over) = m.Stack(t);
        if (main)
        {
            var (i, _) = m.Find(t);
            double from = m.Start(i), to = from + m.Clips[i].Length;
            Join? into = m.Joint(i), away = m.Joint(i + 1);
            if (into != null && t < from + into.Length / 2) Turn(into, i, from);
            else if (away != null && t >= to - away.Length / 2) Turn(away, i + 1, to);
            else Put(m.Clips[i], from, null, all, target);

            // next: the clip that comes in at this cut.
            void Turn(Join j, int next, double cut)
            {
                var k = Math.Clamp((t - cut) / j.Length + 0.5, 0, 1);
                if (!j.Crosses)
                {
                    Put(m.Clips[i], from, null, all, target);
                    karta.Fill(all, j.Kind == Pass.White ? 1 : 0, (float)(1 - Math.Abs(2 * k - 1)), target, w, h);
                    return;
                }
                Clip a = m.Clips[next - 1], b = m.Clips[next];
                On(old => On(now =>
                {
                    Put(a, cut - a.Length, null, all, old.Target);
                    Put(b, cut, null, all, now.Target);
                    Cross(j.Kind, old.View, now.View, k, (int)Math.Round((cut - j.Length / 2) * 10, MidpointRounding.AwayFromZero), target);
                }, true), true);
            }
        }
        foreach (var l in over)
        {
            var slot = all;
            if (l.Pane is { } p)
            {
                // The film may be drawn smaller or larger than 1080. The line keeps its share.
                p = p with { Gap = p.Gap * Math.Min(w, h) / 1080 };
                slot = p.Rect(w, h);
                if (p.Gap > 0) karta.Fill(p.Full(w, h), p.White ? 1 : 0, 1, target, w, h);
            }
            Put(l.Clip, m.Origin(l), l.Pane, slot, target);
        }
        // Whole pixels are black, the one on the moving edge only partly.
        double bars = m.Cover(t, h), whole = Math.Floor(bars);
        foreach (var (y, high, k) in new (double, double, double)[] { (0, whole, 1), (whole, 1, bars - whole) })
            if (bars > 0.002 && high > 0 && k > 0.002)
            {
                karta.Fill(new(0, y, w, high), 0, (float)k, target, w, h);
                karta.Fill(new(0, h - y - high, w, high), 0, (float)k, target, w, h);
            }
    }

    /// One clip in its place, with everything that is done to it alone.
    void One(Montage m, Clip c, double t, double start, Slot slot, Box box, Shots shots, ID3D11RenderTargetView target, Compare compare)
    {
        var pictures = shots.Now;
        var part = Math.Clamp((t - start) / c.Length, 0, 1);
        var calm = Zyroskop.Take(c, m.Beyond(c), final);
        // Everything that goes with an object is where the object is in the picture shown now.
        var way = Follow.Of(c, calm);
        var when = pictures[pictures.Count / 2].Source;
        var place = c.Aimed(c.Frame(slot.Key, part), way, when, box.Width, box.Height).Place(c.Media.Width, c.Media.Height, box.Width, box.Height);
        var spot = c.Spots.GetValueOrDefault(slot.Key);
        var rush = c.Rush + (c.RushEnd - c.Rush) * part;
        var look = compare == Compare.Before ? Look.Bare(c) : Look.Of(c, part);
        var tricks = compare == Compare.After ? c.TricksNow(t - start) : [];
        var echo = tricks.Find(x => x.Kind == Trik.Echo).Power;
        tricks.RemoveAll(x => x.Kind == Trik.Echo);
        var person = tricks.Any(x => x.Behind || Rdzen.Trick.Personal(x.Kind));
        ID3D11ShaderResourceView? now = colours.Take(look.Whole, c.Id, 2), next = look.Part > 0 ? colours.Take(look.WholeNext, c.Id, 3) : null;
        void Lay(Picture p, bool clear, Placing? at, bool coloured, ID3D11RenderTargetView to)
        {
            using var net = calm == null ? null : karta.Net(calm.Net(p.Source), Glide.Columns, Glide.Lines);
            karta.Draw(p, c.Media, coloured ? now : null, coloured ? next : null, coloured ? look.Part : 0, net, place, at, clear, box, to, width, height);
        }
        var echoed = echo > 0 && shots.Ghosts.Count > 0;
        // One picture gets its colour while it is laid.
        var early = pictures.Count == 1 && !echoed && look.Masks.Count == 0 && !person;
        if (early && rush < 0.001 && look.Finish is { Vignette: 0, Grain: 0, Sharp: 0 } && look.Effects.Empty && tricks.Count == 0) { Lay(pictures[0], spot != null, spot, true, target); return; }

        // shortcut: a clip with finishing is drawn at the size of its frame and only then enlarged by its placing. Draw it at its final size when somebody misses the detail.
        // The visible picture inside the frame.
        double x0 = Math.Max(0, place.X), y0 = Math.Max(0, place.Y), x1 = Math.Min(box.Width, place.Right), y1 = Math.Min(box.Height, place.Bottom);
        On(a => On(b =>
        {
            var w = new Work(this, a, b, new(box.X + x0, box.Y + y0, x1 - x0, y1 - y0));
            if (pictures.Count == 1) Lay(pictures[0], true, null, early, w.Now.Target);
            else
            {
                // The mean of neighbouring frames in linear light.
                foreach (var p in pictures)
                    On(one =>
                    {
                        Lay(p, true, null, false, one.Target);
                        karta.Add(one.View, 1f / pictures.Count, w.Now.Target, width, height);
                    });
                w.Step("Light", F(1 / 1.961));
            }
            var who = person ? people.Mask(w.Now.View, width, height, w.Seen, (c.Id, slot), t, (m, calm)) : null;
            if (echoed)
                // Older frames lie deeper and show through the newer ones.
                On(x => On(y =>
                {
                    var old = new Work(this, x, y, w.Seen);
                    Lay(shots.Ghosts[^1], true, null, false, old.Now.Target);
                    foreach (var p in shots.Ghosts.SkipLast(1).Reverse())
                        On(one =>
                        {
                            Lay(p, true, null, false, one.Target);
                            old.Step("Mix", F(0.55), null, one.View);
                        });
                    w.Step("Mix", F(0.62 * echo), null, old.Now.View);
                }));
            if (rush >= 0.001)
            {
                double side = Math.Min(place.Width, place.Height);
                var (rx, ry) = c.SpotFollows && way != null ? way.On(c.RushX, c.RushY, when) : (c.RushX, c.RushY);
                w.Step("Rush", F(box.X + place.X + rx * place.Width, box.Y + place.Y + ry * place.Height, 0.15 * rush, side));
            }
            if (!early)
            {
                void Paint(ID3D11ShaderResourceView? one, ID3D11ShaderResourceView? two, Mask? mask)
                {
                    if (one == null && two == null) return;
                    if (mask?.Follow == true && way != null) mask = way.On(mask, when);
                    var turn = (mask?.Angle ?? 0) * Math.PI / 180;
                    w.Step("Colour", F(one == null ? 0 : 1, two == null ? 0 : 1, mask == null ? 0 : 1, look.Part), mask == null ? null :
                        [F(box.X + place.X, box.Y + place.Y, place.Width, place.Height), F(mask.X, mask.Y, mask.Width, mask.Height), F(Math.Cos(turn), Math.Sin(turn), mask.Firm, (mask.Oval ? 1 : 0) + (mask.Invert ? 2 : 0))], null, one, null, two);
                }
                ID3D11ShaderResourceView? Later(Paint p, int place) => look.Part > 0 ? colours.Take(p, c.Id, place) : null;
                Paint(colours.Take(look.Base, c.Id, 0), Later(look.BaseNext, 1), null);
                for (var i = 0; i < look.Masks.Count; i++) Paint(colours.Take(look.Masks[i].Now, c.Id, 4 + 2 * i), Later(look.Masks[i].Next, 5 + 2 * i), look.Masks[i].Mask);
                Paint(now, next, null);
            }
            Faults(w, look.Effects, t);
            Polish(w, look.Finish, t);
            Tricks(w, tricks, t, who);
            karta.Stamp(w.Now.View, box, spot, target, width, height);
        }));
    }

    void Polish(Work w, Grade g, double t)
    {
        if (g.Sharp > 0) w.Step("Sharpen", F(Math.Max(0.6, 1.4 * w.Short / 1080), 1.6 * g.Sharp));
        if (g.Vignette != 0) w.Step("Vignette", F(-(g.Vignette > 0 ? 0.85 : 0.6) * g.Vignette, 0.1 + 0.7 * g.VignetteSize));
        if (g.Grain <= 0) return;
        // Every frame has its own piece of one noise tile, the same in preview and export.
        var seed = (ulong)(long)Math.Round(t * 60, MidpointRounding.AwayFromZero) + 1;
        double Next()
        {
            seed = (seed ^ seed >> 30) * 0xbf58476d1ce4e5b9;
            seed = (seed ^ seed >> 27) * 0x94d049bb133111eb;
            seed ^= seed >> 31;
            return seed % 1024 / 1024.0;
        }
        var scale = Math.Max(0.5, (2 + 3 * g.GrainSize) * w.Short / 1080) * 1024;
        // Counted from the corner of the picture, so a pane does not change it.
        w.Step("Grain", F(1 / scale, g.Grain * 0.5, Next(), Next()), null, noise ??= Noise());
    }

    ID3D11ShaderResourceView Noise()
    {
        const int side = 1024;
        ulong seed = 0x9e3779b97f4a7c15;
        double Dice() { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return (seed >> 11) / (double)(1L << 53); }
        var p = new byte[side * side];
        for (var i = 0; i < p.Length; i++) p[i] = (byte)Math.Clamp(Math.Round(((Dice() + Dice() + Dice() + Dice() - 2) * 0.43 + 0.5) * 255), 0, 255);
        unsafe
        {
            fixed (byte* b = p)
            {
                using var texture = karta.Device.CreateTexture2D(new Texture2DDescription(Format.R8_UNorm, side, side, 1, 1, BindFlags.ShaderResource, ResourceUsage.Immutable), [new SubresourceData((nint)b, side)]);
                return karta.Device.CreateShaderResourceView(texture);
            }
        }
    }

    // MARK: transitions

    /// Numbers that follow only from two others, so preview and export draw the same.
    internal static double Dice(long a, long b)
    {
        unchecked
        {
            var s = ((ulong)a * 0x9e3779b97f4a7c15 ^ (ulong)b * 0xc2b2ae3d27d4eb4f) + 0x165667b19e3779f9;
            s = (s ^ s >> 30) * 0xbf58476d1ce4e5b9;
            s = (s ^ s >> 27) * 0x94d049bb133111eb;
            s ^= s >> 31;
            return (s >> 11) / (double)(1L << 53);
        }
    }

    /// k runs from 0 to 1, both pictures fill the frame.
    void Cross(Pass kind, ID3D11ShaderResourceView old, ID3D11ShaderResourceView now, double k, int seed, ID3D11RenderTargetView target)
    {
        double low = Math.Min(width, height), e = k < 0.5 ? 4 * k * k * k : 1 - Math.Pow(-2 * k + 2, 3) / 2, mid = Math.Sin(Math.PI * k);
        void Mix(string shader, double a, double b = 0, double c = 0, double d = 0, double streak = 0) => karta.Through(shader, new((float)a, (float)b, (float)c, (float)d), new(width, height, (float)streak, 0), target, width, height, old, now);
        switch (kind)
        {
            case Pass.Dissolve: Mix("Mix", k); break;
            case Pass.Whip: Mix("Whip", e, low * 0.09 * mid * mid / width); break;
            // How the old and the new one are enlarged, how they are turned, and how long the streaks are.
            case Pass.Zoom: Mix("Turn", 1 + 1.2 * e, 1.25 - 0.25 * e, 0, Math.Clamp((k - 0.35) / 0.3, 0, 1), 0.34 * mid * mid * low / 1080); break;
            case Pass.Spin: Mix("Turn", 1 + 0.6 * mid, 1 + 0.6 * mid, -1.4 * e, Math.Clamp((k - 0.4) / 0.2, 0, 1), 0.2 * mid * mid * low / 1080); break;
            case Pass.Glitch:
                var n = seed + (int)(k * 8);
                var pick = k < 0.35 ? old : k > 0.65 ? now : Dice(n, 1201) < 0.5 ? old : now;
                if (mid < 0.08) karta.Stamp(pick, new(0, 0, width, height), 1, target, width, height); else On(a => On(b =>
                {
                    var w = new Work(this, a, b, new(0, 0, width, height));
                    karta.Stamp(pick, new(0, 0, width, height), 1, a.Target, width, height);
                    Glitch(w, n, 0.35 + 0.65 * mid);
                    karta.Stamp(w.Now.View, new(0, 0, width, height), 1, target, width, height);
                }));
                break;
            default: Mix("Burn", k, mid, seed % 2 == 0 ? 1 : 0); break;
        }
    }

    internal const string Source = """

        float4 Mix(P p) : SV_Target { return lerp(done.SampleLevel(soft, p.uv, 0), other.SampleLevel(soft, p.uv, 0), a.x); }
        float4 Light(P p) : SV_Target { float4 c = done.SampleLevel(soft, p.uv, 0); return float4(pow(max(c.rgb, 0), a.x), c.a); }
        float4 Whip(P p) : SV_Target {
            float4 sum = 0; float all = 0;
            for (int i = -12; i <= 12; i++) {
                float w = exp(-i * i / 72.0), x = p.uv.x + a.y * i / 6 + a.x;
                sum += w * (x < 1 ? done.SampleLevel(soft, float2(x, p.uv.y), 0) : other.SampleLevel(soft, float2(x - 1, p.uv.y), 0));
                all += w;
            }
            return sum / all;
        }
        // Streaks towards the middle of a picture that is enlarged and turned around it.
        float4 Turn(P p) : SV_Target {
            float2 at = (p.uv - 0.5) * b.xy;
            float4 sum = 0;
            for (int i = 0; i < 24; i++) {
                float2 q = at * (1 - b.z * i / 24);
                float s, c;
                sincos(a.z, s, c);
                float2 o = float2(c * q.x - s * q.y, s * q.x + c * q.y) / a.x / b.xy + 0.5;
                if (a.z != 0) sincos(a.z + 1.4, s, c);
                float2 n = float2(c * q.x - s * q.y, s * q.x + c * q.y) / a.y / b.xy + 0.5;
                sum += lerp(done.SampleLevel(soft, o, 0), other.SampleLevel(soft, n, 0), a.w);
            }
            return sum / 24;
        }
        float4 Burn(P p) : SV_Target {
            float3 c = lerp(done.SampleLevel(soft, p.uv, 0), other.SampleLevel(soft, p.uv, 0), saturate((a.x - 0.4) / 0.2)).rgb;
            float x = a.x * 1.4 - 0.2;
            float2 far = (p.uv - float2(a.z > 0 ? x : 1 - x, 0.3)) * b.xy;
            float u = saturate(1 - length(far) / (max(b.x, b.y) * (0.35 + 0.75 * a.y)));
            float3 light = float3(1, 0.62, 0.22) * a.y * u * u * (3 - 2 * u);
            c = c + light * (1 - c);
            return float4(lerp(c, float3(1, 0.93, 0.8), pow(a.y, 6) * 0.92), 1);
        }

        // MARK: finishing. b: the visible picture in pixels.
        bool Out(float2 at) { return any(at < b.xy) || any(at >= b.xy + b.zw); }
        float2 Held(float2 at) { return clamp(at, b.xy + 0.5, b.xy + b.zw - 0.5) * more.zw; }
        float4 Rush(P p) : SV_Target {
            float4 c = done.SampleLevel(soft, p.uv, 0);
            if (Out(p.at.xy)) return c;
            float2 way = p.at.xy - a.xy;
            float u = saturate((length(way) / a.w - 0.12) / 0.48);
            float4 sum = 0;
            for (int i = 0; i < 24; i++) sum += done.SampleLevel(soft, Held(a.xy + way * (1 - a.z * i / 24)), 0);
            return lerp(c, sum / 24, u * u * (3 - 2 * u));
        }
        float4 Sharpen(P p) : SV_Target {
            float4 c = done.SampleLevel(soft, p.uv, 0);
            if (Out(p.at.xy)) return c;
            float3 sum = 0; float all = 0;
            for (int y = -3; y <= 3; y++) for (int x = -3; x <= 3; x++) {
                float2 d = float2(x, y) * max(1, a.x * 0.75);
                float w = exp(-dot(d, d) / (2 * a.x * a.x));
                sum += w * done.SampleLevel(soft, Held(p.at.xy + d), 0).rgb;
                all += w;
            }
            return float4(saturate(c.rgb + (c.rgb - sum / all) * a.y), c.a);
        }
        float4 Vignette(P p) : SV_Target {
            float4 c = done.SampleLevel(soft, p.uv, 0);
            if (Out(p.at.xy)) return c;
            float u = saturate((length((p.at.xy - b.xy) / b.zw * 2 - 1) / sqrt(2.0) - a.y) / 0.6);
            return float4(saturate(c.rgb * (1 + a.x * u * u * (3 - 2 * u))), c.a);
        }
        Texture2D<float> dots : register(t1);
        float4 Grain(P p) : SV_Target {
            float4 c = done.SampleLevel(soft, p.uv, 0);
            if (Out(p.at.xy)) return c;
            float n = (dots.SampleLevel(tiled, (p.at.xy - b.xy) * a.x + a.zw, 0) - 0.5) * a.y + 0.5;
            // Overlay leaves black and white alone, so grain sits in the middle tones, as on film.
            return float4(c.rgb < 0.5 ? 2 * c.rgb * n : 1 - 2 * (1 - c.rgb) * (1 - n), c.a);
        }
        """;

    public void Dispose()
    {
        while (sheets.TryPop(out var s)) s.Dispose();
        noise?.Dispose();
        foreach (var x in tiles) x?.Dispose();
        colours.Dispose();
        words.Dispose();
        people.Dispose();
    }
}
