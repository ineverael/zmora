using System.Runtime.InteropServices;
using Microsoft.ML.OnnxRuntime;
using Vortice.Direct3D11;
using Vortice.DXGI;

namespace Zmora.Rdzen;

/// Where people are in a picture, found on this computer by Robust Video Matting. White is a person, black is the rest.
/// The use of it is that of Osoba.swift. There the system finds people, and every frame alone.
sealed class Osoby(Karta karta, bool final, Action? ready) : IDisposable
{
    static readonly string[] into = ["r1i", "r2i", "r3i", "r4i"], outOf = ["r1o", "r2o", "r3o", "r4o"];
    // DirectML is quick only with the first size it meets, so every size has its own network. They stay for the whole program, because loading takes a while.
    // shortcut: none is ever let go. At most ten sizes, usually one or two.
    static readonly Dictionary<(int W, int H), Task<InferenceSession>> nets = [];
    static readonly double[] shapes = [16.0 / 9, 4.0 / 3, 1, 3.0 / 4, 9.0 / 16];
    static readonly Lock work = new();
    static volatile bool onCard = true;

    /// What the network remembers from earlier frames of one clip.
    sealed class Trail
    {
        public object? Stamp;
        public double T;
        public Box Seen;
        public InferenceSession? Net;
        public OrtValue[] Past = [];
        public ID3D11ShaderResourceView? Mask;
        public void Forget() { foreach (var x in Past) x.Dispose(); Past = []; }
    }
    readonly List<(object Who, Trail Trail)> trails = [];

    static Task<InferenceSession> Net((int W, int H) size)
    {
        lock (nets) return nets.TryGetValue(size, out var known) ? known : nets[size] = Task.Run(() => Open(size));
    }
    // The network works best on pictures 400 to 500 points wide, and sharpens the edges on the larger one.
    static float Ratio((int W, int H) size) => Math.Max(size.W, size.H) > 640 ? 0.5f : 0.6f;

    /// The user fetches it, so it may not be there yet.
    public static string Model { get; set; } = Path.Combine(AppContext.BaseDirectory, "modele", "rvm_mobilenetv3_fp32.onnx");

    static InferenceSession Open((int W, int H) size)
    {
        var path = Model;
        using var o = new SessionOptions { LogSeverityLevel = OrtLoggingLevel.ORT_LOGGING_LEVEL_ERROR };
        if (onCard)
            try
            {
                o.EnableMemoryPattern = false;
                o.AppendExecutionProvider_DML(Karta.Order());
                var s = new InferenceSession(path, o);
                // The first run prepares the card, and a card that cannot do it says so here.
                var t = new Trail();
                lock (work) Run(s, t, new float[3 * size.W * size.H], size, true);
                t.Forget();
                return s;
            }
            catch (OnnxRuntimeException) { onCard = false; }
        using var plain = new SessionOptions { LogSeverityLevel = OrtLoggingLevel.ORT_LOGGING_LEVEL_ERROR };
        return new(path, plain);
    }

    static OrtValue Number(float v) => OrtValue.CreateTensorValueFromMemory(new[] { v }, [1]);
    static OrtValue[] Blank() => [.. into.Select(_ => OrtValue.CreateTensorValueFromMemory(new float[1], [1, 1, 1, 1]))];

    static byte[] Run(InferenceSession s, Trail trail, float[] picture, (int W, int H) size, bool card)
    {
        var (w, h) = size;
        if (trail.Past.Length == 0) trail.Past = Blank();
        using var src = OrtValue.CreateTensorValueFromMemory(picture, [1, 3, h, w]);
        using var smaller = Number(Ratio(size));
        // What it remembers stays on the card.
        using var there = card ? new OrtMemoryInfo("DML", OrtAllocatorType.DeviceAllocator, 0, OrtMemType.Default) : null;
        using var io = s.CreateIoBinding();
        using var how = new RunOptions();
        io.BindInput("src", src);
        for (var i = 0; i < 4; i++) io.BindInput(into[i], trail.Past[i]);
        io.BindInput("downsample_ratio", smaller);
        io.BindOutputToDevice("pha", OrtMemoryInfo.DefaultInstance);
        foreach (var n in outOf) io.BindOutputToDevice(n, there ?? OrtMemoryInfo.DefaultInstance);
        var made = s.RunWithBoundResults(how, io).ToArray();
        trail.Forget();
        trail.Past = made[1..5];
        using var pha = made[0];
        var from = pha.GetTensorDataAsSpan<float>();
        var mask = new byte[w * h];
        for (var i = 0; i < mask.Length; i++) mask[i] = (byte)(Math.Clamp(from[i], 0, 1) * 255 + 0.5f);
        return mask;
    }

    /// seen: the part of the picture that is looked through, in its pixels. who: what the frames of one film have in common.
    /// stamp: changes when the same moment looks different. Nothing: not known yet, and ready will be called.
    public ID3D11ShaderResourceView? Mask(ID3D11ShaderResourceView picture, int width, int height, Box seen, object who, double t, object stamp)
    {
        if (seen.Width <= 8 || seen.Height <= 8) return null;
        if (!File.Exists(Model)) return final ? throw new Failure(Tr("Do znajdowania osób potrzebny jest model AI. Pobierz go raz: wybierz ujęcie i kliknij „Śledź osobę”.")) : null;
        // The nearest of a few shapes. Being a little stretched does the network no harm.
        var shape = shapes.MinBy(x => Math.Abs(Math.Log(x * seen.Height / seen.Width)));
        int side = final ? 1024 : 640, w = shape >= 1 ? side : (int)(side * shape), h = shape >= 1 ? (int)(side / shape) : side;
        var net = Net((w, h));
        if (!final && !net.IsCompletedSuccessfully)
        {
            // Without the model the preview shows the picture without its person, and the export says why.
            if (!net.IsCompleted) net.ContinueWith(_ => ready?.Invoke(), TaskContinuationOptions.OnlyOnRanToCompletion);
            return null;
        }
        var s = net.GetAwaiter().GetResult();
        var trail = trails.Find(x => x.Who.Equals(who)).Trail;
        if (trail == null)
        {
            if (trails.Count >= 6) { Drop(trails[0].Trail); trails.RemoveAt(0); }
            trails.Add((who, trail = new()));
        }
        if (trail.Mask != null && trail.T == t && trail.Seen == seen && stamp.Equals(trail.Stamp)) return trail.Mask;

        var c = Miniatury.Read(karta, w, h, view => karta.Through("Small", new((float)(seen.X / width), (float)(seen.Y / height), (float)(seen.Width / width), (float)(seen.Height / height)), default, view, w, h, picture));
        var p = new float[3 * w * h];
        var n = w * h;
        Parallel.For(0, h, y => { for (int i = y * w, end = i + w; i < end; i++) (p[i], p[n + i], p[2 * n + i]) = (c[i * 4 + 2] / 255f, c[i * 4 + 1] / 255f, c[i * 4] / 255f); });
        byte[] mask;
        lock (work)
        {
            byte[] Next(bool goes)
            {
                if (goes) return Run(s, trail, p, (w, h), onCard);
                // The first look at a new scene is unsure, the second one knows the first.
                trail.Forget();
                Run(s, trail, p, (w, h), onCard);
                return Run(s, trail, p, (w, h), onCard);
            }
            try { mask = Next(trail.Net == s && t >= trail.T - 0.0005 && t - trail.T < 0.1); }
            catch (OnnxRuntimeException) when (onCard)
            {
                // The card gave up, for example after its driver was changed. The processor is slower, but always there.
                onCard = false;
                lock (nets) nets.Clear();
                s = Open((w, h));
                lock (nets) nets[(w, h)] = Task.FromResult(s);
                mask = Next(false);
            }
            (trail.Net, trail.T, trail.Seen, trail.Stamp) = (s, t, seen, stamp);
        }
        found = (mask, w, h);
        trail.Mask?.Dispose();
        var held = GCHandle.Alloc(mask, GCHandleType.Pinned);
        try
        {
            using var texture = karta.Device.CreateTexture2D(new Texture2DDescription(Format.R8_UNorm, (uint)w, (uint)h, 1, 1, BindFlags.ShaderResource, ResourceUsage.Immutable), [new SubresourceData(held.AddrOfPinnedObject(), (uint)w)]);
            return trail.Mask = karta.Device.CreateShaderResourceView(texture);
        }
        finally { held.Free(); }
    }

    (byte[] P, int W, int H) found;     // the newest mask
    int looks;

    /// The largest person in one picture, in parts of it. A speck is nobody.
    public Box? Largest(Karta karta, Action<ID3D11RenderTargetView> draw, int w, int h)
    {
        using var texture = karta.Device.CreateTexture2D(new Texture2DDescription(Format.B8G8R8A8_UNorm, (uint)w, (uint)h, 1, 1, BindFlags.RenderTarget | BindFlags.ShaderResource));
        using var target = karta.Device.CreateRenderTargetView(texture);
        using var view = karta.Device.CreateShaderResourceView(texture);
        draw(target);
        // Every picture stands alone, so nothing is remembered from the one before.
        Mask(view, w, h, new(0, 0, w, h), "one", looks++, 0);
        var (p, a, b) = found;
        var left = p.Select(v => v >= 128).ToArray();
        (int Count, int X0, int Y0, int X1, int Y1) best = default;
        var next = new Stack<int>();
        for (var i = 0; i < left.Length; i++)
        {
            if (!left[i]) continue;
            (int Count, int X0, int Y0, int X1, int Y1) one = (0, a, b, 0, 0);
            void See(int k) { if (left[k]) { left[k] = false; next.Push(k); } }
            See(i);
            while (next.TryPop(out var k))
            {
                int x = k % a, y = k / a;
                one = (one.Count + 1, Math.Min(one.X0, x), Math.Min(one.Y0, y), Math.Max(one.X1, x + 1), Math.Max(one.Y1, y + 1));
                if (x > 0) See(k - 1);
                if (x < a - 1) See(k + 1);
                if (y > 0) See(k - a);
                if (y < b - 1) See(k + a);
            }
            if (one.Count > best.Count) best = one;
        }
        return best.Count < 0.001 * a * b ? null : new((double)best.X0 / a, (double)best.Y0 / b, (double)(best.X1 - best.X0) / a, (double)(best.Y1 - best.Y0) / b);
    }

    static void Drop(Trail t) { t.Forget(); t.Mask?.Dispose(); }
    public void Dispose() { foreach (var (_, t) in trails) Drop(t); trails.Clear(); }
}
