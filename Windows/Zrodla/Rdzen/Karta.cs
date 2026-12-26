using System.Runtime.InteropServices;
using FFmpeg.AutoGen;
using Vortice.D3DCompiler;
using Vortice.Direct3D;
using Vortice.Direct3D11;
using Vortice.DXGI;
using Vortice.Mathematics;
using ID3D11Device = Vortice.Direct3D11.ID3D11Device;
using ID3D11DeviceContext = Vortice.Direct3D11.ID3D11DeviceContext;
using ID3D11Texture2D = Vortice.Direct3D11.ID3D11Texture2D;

namespace Zmora.Rdzen;

/// How the numbers in a decoded frame become colours.
public readonly record struct Codes(AVColorSpace Space, bool Full, bool Ten);

/// A decoded frame in the memory of the graphics card. Dispose gives the texture back for the next one.
public sealed class Picture(Karta karta, ID3D11Texture2D texture, ID3D11ShaderResourceView luma, ID3D11ShaderResourceView chroma) : IDisposable
{
    public ID3D11Texture2D Texture { get; } = texture;
    public ID3D11ShaderResourceView Luma { get; } = luma;
    public ID3D11ShaderResourceView Chroma { get; } = chroma;
    public Codes Codes;
    /// Seconds from the beginning of the film it comes from.
    public double Time;
    /// The same, and it stays so when Time becomes a moment of the montage.
    internal double Source;
    /// The clip it is shown for, when it plays in a montage.
    internal Piece? Piece;
    public void Dispose() => karta.Return(this);
    internal void Free() { Luma.Dispose(); Chroma.Dispose(); Texture.Dispose(); }
}

/// A picture in half floats, to draw on and to look at.
sealed class Sheet : IDisposable
{
    readonly ID3D11Texture2D texture;
    public readonly ID3D11RenderTargetView Target;
    public readonly ID3D11ShaderResourceView View;
    public readonly int Width, Height;
    public Sheet(Karta karta, int width, int height)
    {
        (Width, Height) = (width, height);
        texture = karta.Device.CreateTexture2D(new Texture2DDescription(Format.R16G16B16A16_Float, (uint)width, (uint)height, 1, 1, BindFlags.RenderTarget | BindFlags.ShaderResource));
        Target = karta.Device.CreateRenderTargetView(texture);
        View = karta.Device.CreateShaderResourceView(texture);
    }
    public void Dispose() { View.Dispose(); Target.Dispose(); texture.Dispose(); }
}

/// One graphics card: its decoder, textures and shaders. Preview and export draw with the same shader.
public sealed unsafe class Karta : IDisposable
{
    public ID3D11Device Device { get; }
    public ID3D11DeviceContext Context { get; }
    public string Name { get; }
    public int Vendor { get; }
    /// It draws an HDR film: HLG in Rec.2020, where ordinary white is not the brightest.
    internal bool Hdr;
    internal float White => Hdr ? (float)Light.White : 1;
    /// The same card as FFmpeg sees it.
    internal AVBufferRef* Hardware;

    readonly ID3D11VertexShader vertex;
    readonly ID3D11PixelShader draw, toLuma, toChroma, stamp;
    readonly Dictionary<string, ID3D11PixelShader> more = [];
    readonly ID3D11BlendState over, plus;
    readonly ID3D11Buffer constants;
    readonly ID3D11SamplerState linear, tiled;
    readonly ID3D11RasterizerState raster;
    readonly Dictionary<(int, int, Format), Stack<Picture>> free = [];
    bool closed;

    static Karta()
    {
        ffmpeg.RootPath = Path.Combine(AppContext.BaseDirectory, "ffmpeg");
        ffmpeg.av_log_set_level(ffmpeg.AV_LOG_ERROR);
    }

    /// Which one the fastest card is in the plain order of Windows, by which DirectML counts. A laptop often has a slower one before it.
    internal static int Order()
    {
        using var factory = DXGI.CreateDXGIFactory1<IDXGIFactory6>();
        factory.EnumAdapterByGpuPreference(0, GpuPreference.HighPerformance, out IDXGIAdapter1? best).CheckError();
        using var _ = best;
        for (uint i = 0; factory.EnumAdapters1(i, out var a).Success; i++) using (a) if (a.Description1.Luid.Equals(best!.Description1.Luid)) return (int)i;
        return 0;
    }

    public Karta()
    {
        // On a laptop with two cards the stronger one decodes, draws and encodes.
        using var factory = DXGI.CreateDXGIFactory1<IDXGIFactory6>();
        factory.EnumAdapterByGpuPreference(0, GpuPreference.HighPerformance, out IDXGIAdapter1? adapter).CheckError();
        using (adapter)
        {
            D3D11.D3D11CreateDevice(adapter, DriverType.Unknown, DeviceCreationFlags.BgraSupport | DeviceCreationFlags.VideoSupport,
                [FeatureLevel.Level_11_1, FeatureLevel.Level_11_0], out ID3D11Device? device, out ID3D11DeviceContext? context).CheckError();
            Device = device!;
            Context = context!;
            Name = adapter!.Description1.Description;
            Vendor = (int)adapter.Description1.VendorId;
        }
        // The decoder works on a thread of its own.
        using (var threads = Context.QueryInterface<ID3D11Multithread>()) threads.SetMultithreadProtected(true);

        Hardware = ffmpeg.av_hwdevice_ctx_alloc(AVHWDeviceType.AV_HWDEVICE_TYPE_D3D11VA);
        var d3d = (AVD3D11VADeviceContext*)((AVHWDeviceContext*)Hardware->data)->hwctx;
        Device.AddRef();    // FFmpeg releases it by itself
        d3d->device = (FFmpeg.AutoGen.ID3D11Device*)Device.NativePointer;
        Av.Check(ffmpeg.av_hwdevice_ctx_init(Hardware), Tr("Karta graficzna nie przyjęła dekodera."));

        vertex = Device.CreateVertexShader(Compile("Corner", "vs_5_0"));
        draw = Device.CreatePixelShader(Compile("Draw", "ps_5_0"));
        toLuma = Device.CreatePixelShader(Compile("ToLuma", "ps_5_0"));
        toChroma = Device.CreatePixelShader(Compile("ToChroma", "ps_5_0"));
        stamp = Device.CreatePixelShader(Compile("Stamp", "ps_5_0"));
        over = Device.CreateBlendState(new BlendDescription(Blend.One, Blend.InverseSourceAlpha));
        plus = Device.CreateBlendState(new BlendDescription(Blend.One, Blend.One));
        constants = Device.CreateBuffer(new BufferDescription((uint)sizeof(Constants), BindFlags.ConstantBuffer));
        linear = Device.CreateSamplerState(new SamplerDescription(Filter.MinMagMipLinear, TextureAddressMode.Clamp, TextureAddressMode.Clamp, TextureAddressMode.Clamp));
        tiled = Device.CreateSamplerState(new SamplerDescription(Filter.MinMagMipLinear, TextureAddressMode.Wrap, TextureAddressMode.Wrap, TextureAddressMode.Wrap));
        raster = Device.CreateRasterizerState(new RasterizerDescription(CullMode.None, FillMode.Solid) { ScissorEnable = true });
    }

    /// Shaders of transitions and finishing are made when they are first needed.
    ID3D11PixelShader Shader(string entry) => more.TryGetValue(entry, out var s) ? s : more[entry] = Device.CreatePixelShader(Compile(entry, "ps_5_0"));

    /// One text, so every function in it needs a name of its own.
    internal static string Shaders => Source + Pokaz.Source + Pokaz.TrickSource + Between.Source + Proxy.Source;
    // Many short works open a card of their own, and the compiler is slow.
    static readonly System.Collections.Concurrent.ConcurrentDictionary<string, byte[]> compiled = [];
    static byte[] Compile(string entry, string profile) => compiled.GetOrAdd(entry, _ => Compiler.Compile(Shaders, entry, "Zmora.hlsl", profile).ToArray());

    // MARK: textures

    /// ten: 10 bits in P010, otherwise 8 bits in NV12.
    public Picture Take(int width, int height, bool ten)
    {
        var format = ten ? Format.P010 : Format.NV12;
        lock (free)
            if (free.TryGetValue((width, height, format), out var stack) && stack.TryPop(out var known)) return known;
        var texture = Device.CreateTexture2D(new Texture2DDescription(format, (uint)width, (uint)height, 1, 1, BindFlags.ShaderResource | BindFlags.RenderTarget));
        ID3D11ShaderResourceView View(Format f) => Device.CreateShaderResourceView(texture, new ShaderResourceViewDescription(texture, ShaderResourceViewDimension.Texture2D, f));
        return new(this, texture, View(ten ? Format.R16_UNorm : Format.R8_UNorm), View(ten ? Format.R16G16_UNorm : Format.R8G8_UNorm));
    }

    internal void Return(Picture p)
    {
        var d = p.Texture.Description;
        lock (free)
        {
            var key = ((int)d.Width, (int)d.Height, d.Format);
            if (!free.TryGetValue(key, out var stack)) free[key] = stack = new();
            if (!closed && stack.Count < 8) stack.Push(p); else p.Free();
        }
    }

    public ID3D11ShaderResourceView Cube(Half[] data)
    {
        const int n = Grader.Size;
        fixed (Half* p = data)
        {
            using var texture = Device.CreateTexture3D(new Texture3DDescription(Format.R16G16B16A16_Float, n, n, n, 1, BindFlags.ShaderResource, ResourceUsage.Immutable),
                [new SubresourceData((nint)p, n * 8, n * n * 8)]);
            return Device.CreateShaderResourceView(texture);
        }
    }

    // MARK: drawing

    [StructLayout(LayoutKind.Sequential)]
    internal struct Constants
    {
        public Float4 Red, Green, Blue;     // from (Y, Cb, Cr, 1) to a colour
        public Float4 Wide, High;           // where a corner of the picture lies in the frame, -1...1
        public Float4 Across, Down;         // where it looks in the film
        public Float4 More;                 // cube on (or how visible a stamp is), half a chroma sample, one pixel of the finished film
        public Float4 Edge;                 // nothing around the picture, soft edges, how visible, steadied
        public Float4 A, B;                 // numbers of a transition or of finishing
        public Float4 Level;                // white, the matrix of the film
        public Dozen Extra;                 // and more of them
    }
    [System.Runtime.CompilerServices.InlineArray(12)] internal struct Dozen { Float4 first; }
    internal readonly record struct Float4(float X, float Y, float Z, float W);

    static Float4[] ToRgb(Codes c)
    {
        var (kr, kb) = c.Space switch
        {
            AVColorSpace.AVCOL_SPC_BT2020_NCL or AVColorSpace.AVCOL_SPC_BT2020_CL => (0.2627, 0.0593),
            AVColorSpace.AVCOL_SPC_BT470BG or AVColorSpace.AVCOL_SPC_SMPTE170M => (0.299, 0.114),
            _ => (0.2126, 0.0722)
        };
        double kg = 1 - kr - kb, unit = c.Ten ? 4 : 1, top = c.Ten ? 1023 : 255;
        // Ten bits lie in the upper part of sixteen.
        var read = c.Ten ? 65535.0 / 64 : 255;
        double y = read / (c.Full ? top : 219 * unit), y0 = c.Full ? 0 : -16.0 / 219;
        double k = read / (c.Full ? top : 224 * unit), k0 = -128 * unit / (c.Full ? top : 224 * unit);
        double r = 2 * (1 - kr), b = 2 * (1 - kb), gr = -r * kr / kg, gb = -b * kb / kg;
        Float4 Row(double cb, double cr) => new((float)y, (float)(cb * k), (float)(cr * k), (float)(y0 + (cb + cr) * k0));
        return [Row(0, r), Row(gb, gr), Row(b, 0)];
    }

    /// A rectangle of the target, in pixels.
    static (Float4 Wide, Float4 High) Lay(Box r, int width, int height) =>
        (new((float)(2 * r.Width / width), 0, (float)(2 * r.X / width - 1), 0), new(0, (float)(-2 * r.Height / height), (float)(1 - 2 * r.Y / height), 0));
    /// The same, moved, scaled and turned.
    static (Float4 Wide, Float4 High) Lay(Box slot, Placing? spot, int width, int height)
    {
        if (spot == null) return Lay(slot, width, height);
        var (x0, y0) = spot.Point(0, 0, slot.Width, slot.Height);
        var (x1, y1) = spot.Point(1, 0, slot.Width, slot.Height);
        var (x2, y2) = spot.Point(0, 1, slot.Width, slot.Height);
        return (new((float)(2 * (x1 - x0) / width), (float)(2 * (x2 - x0) / width), (float)(2 * (slot.X + x0) / width - 1), 0),
            new((float)(-2 * (y1 - y0) / height), (float)(-2 * (y2 - y0) / height), (float)(1 - 2 * (slot.Y + y0) / height), 0));
    }
    static readonly Float4 AcrossAll = new(1, 0, 0, 0), DownAll = new(0, 1, 0, 0);

    /// One picture alone in a black frame, whole or filling it, as a clip that nobody has framed.
    public void Draw(Picture? p, Media? m, ID3D11ShaderResourceView? cube, ID3D11RenderTargetView target, int width, int height)
    {
        Context.ClearRenderTargetView(target, new Color4(0, 0, 0, 1));
        if (p != null && m != null) Draw(p, m, cube, null, 0, null, new Framing().Place(m.Width, m.Height, width, height), null, false, new(0, 0, width, height), target, width, height);
    }

    /// next, part: another cube and how far the colour is on its way to it. clear: nothing around the picture instead of black. slot: the part of the target that belongs to the clip. shown: where the whole upright picture lies against it.
    internal void Draw(Picture p, Media m, ID3D11ShaderResourceView? cube, ID3D11ShaderResourceView? next, float part, ID3D11ShaderResourceView? net, Box shown, Placing? spot, bool clear, Box slot, ID3D11RenderTargetView target, int width, int height)
    {
        var rgb = ToRgb(p.Codes);
        // From a corner of the slot to the upright picture, and from it to the recorded one.
        double sx = slot.Width / shown.Width, ox = -shown.X / shown.Width, sy = slot.Height / shown.Height, oy = -shown.Y / shown.Height;
        Float4 X(double k, double add) => new((float)(k * sx), 0, (float)(k * ox + add), 0);
        Float4 Y(double k, double add) => new(0, (float)(k * sy), (float)(k * oy + add), 0);
        var (across, down) = m.Turn switch
        {
            90 => (Y(1, 0), X(-1, 1)),
            180 => (X(-1, 1), Y(-1, 1)),
            270 => (Y(-1, 1), X(1, 0)),
            _ => (X(1, 0), Y(1, 0))
        };
        var (wide, high) = Lay(slot, spot, width, height);
        var c = new Constants
        {
            Red = rgb[0], Green = rgb[1], Blue = rgb[2], Wide = wide, High = high, Across = across, Down = down,
            More = new(cube == null ? 0 : 1, 0.5f / p.Texture.Description.Width, 0, 0),
            Edge = new(clear ? 1 : 0, spot == null ? 0 : 1, (float)(spot?.Opacity ?? 1), net == null ? 0 : 1),
            A = new(p.Texture.Description.Width, p.Texture.Description.Height, part, next == null ? 0 : 1)
        };
        Context.OMSetBlendState(over);
        // A turned or enlarged picture never leaves its pane.
        Context.RSSetScissorRect((int)slot.X, (int)slot.Y, (int)slot.Width, (int)slot.Height);
        Pass(draw, c, target, width, height, p.Luma, p.Chroma, cube, net, next);
        Context.RSSetScissorRect(0, 0, 16384, 16384);
        Context.OMSetBlendState(null);
    }

    /// A finished picture over what is already drawn.
    /// letters: made for an ordinary screen, so its white is ordinary white.
    internal void Stamp(ID3D11ShaderResourceView picture, Box place, float strength, ID3D11RenderTargetView target, int width, int height, bool letters = false)
    {
        var (wide, high) = Lay(place, width, height);
        Context.OMSetBlendState(over);
        Pass(letters && Hdr ? Shader("Lettered") : stamp, new Constants { Wide = wide, High = high, Across = AcrossAll, Down = DownAll, More = new(strength, White, 0, 0) }, target, width, height, picture);
        Context.OMSetBlendState(null);
    }

    /// A clip finished on a sheet of its own goes to its place.
    internal void Stamp(ID3D11ShaderResourceView sheet, Box slot, Placing? spot, ID3D11RenderTargetView target, int width, int height, bool replace = false)
    {
        var (wide, high) = Lay(slot, spot, width, height);
        var c = new Constants
        {
            Wide = wide, High = high, Across = new((float)(slot.Width / width), 0, (float)(slot.X / width), 0), Down = new(0, (float)(slot.Height / height), (float)(slot.Y / height), 0),
            Edge = new(0, spot == null ? 0 : 1, (float)(spot?.Opacity ?? 1), 0)
        };
        if (!replace) Context.OMSetBlendState(over);
        Context.RSSetScissorRect((int)slot.X, (int)slot.Y, (int)slot.Width, (int)slot.Height);
        Pass(Shader("Laid"), c, target, width, height, sheet);
        Context.RSSetScissorRect(0, 0, 16384, 16384);
        Context.OMSetBlendState(null);
    }

    /// Only one rectangle through one of the shaders of Pokaz.
    internal void Part(string shader, Box place, Float4 a, Float4 b, ID3D11RenderTargetView target, int width, int height, params ID3D11ShaderResourceView?[] inputs)
    {
        var (wide, high) = Lay(place, width, height);
        Pass(Shader(shader), new Constants { Wide = wide, High = high, More = new(0, 0, 1f / width, 1f / height), A = a, B = b }, target, width, height, inputs);
    }

    /// Adds light to light, for the mean of a few pictures.
    internal void Add(ID3D11ShaderResourceView picture, float part, ID3D11RenderTargetView target, int width, int height)
    {
        var (wide, high) = Lay(new(0, 0, width, height), width, height);
        Context.OMSetBlendState(plus);
        Pass(Shader("Linear"), new Constants { Wide = wide, High = high, Across = AcrossAll, Down = DownAll, A = new(part, 0, 0, 0) }, target, width, height, picture);
        Context.OMSetBlendState(null);
    }

    /// One colour over what is already drawn.
    internal void Fill(Box place, float grey, float strength, ID3D11RenderTargetView target, int width, int height)
    {
        if (place.Width <= 0 || place.Height <= 0 || strength <= 0) return;
        var (wide, high) = Lay(place, width, height);
        Context.OMSetBlendState(over);
        Pass(Shader("Plain"), new Constants { Wide = wide, High = high, A = new(grey, grey, grey, strength) }, target, width, height);
        Context.OMSetBlendState(null);
    }

    /// Whole pictures through one of the shaders of Pokaz.
    internal void Through(string shader, Float4 a, Float4 b, ID3D11RenderTargetView target, int width, int height, params ID3D11ShaderResourceView?[] inputs) => Through(shader, a, b, [], target, width, height, inputs);
    internal void Through(string shader, Float4 a, Float4 b, Float4[] extra, ID3D11RenderTargetView target, int width, int height, params ID3D11ShaderResourceView?[] inputs)
    {
        var (wide, high) = Lay(new(0, 0, width, height), width, height);
        var c = new Constants { Wide = wide, High = high, Across = AcrossAll, Down = DownAll, More = new(0, 0, 1f / width, 1f / height), A = a, B = b };
        for (var i = 0; i < extra.Length; i++) c.Extra[i] = extra[i];
        Pass(Shader(shader), c, target, width, height, inputs);
    }

    /// Places in the recorded picture for a net of points over the steadied one.
    internal ID3D11ShaderResourceView Net(float[] places, int columns, int lines)
    {
        fixed (float* p = places)
        {
            using var texture = Device.CreateTexture2D(new Texture2DDescription(Format.R32G32_Float, (uint)columns, (uint)lines, 1, 1, BindFlags.ShaderResource, ResourceUsage.Immutable), [new SubresourceData((nint)p, (uint)columns * 8)]);
            return Device.CreateShaderResourceView(texture);
        }
    }

    /// The finished picture as numbers for the encoder, in the video range.
    internal void Encode(ID3D11ShaderResourceView picture, ID3D11RenderTargetView luma, ID3D11RenderTargetView chroma, int width, int height, bool ten)
    {
        // From 8-bit numbers to 0...1. Ten bits are four times larger and lie in the upper part of sixteen.
        var scale = ten ? 4f * 64 / 65535 : 1f / 255;
        var (wide, high) = Lay(new(0, 0, 1, 1), 1, 1);
        var c = new Constants { Wide = wide, High = high, Across = AcrossAll, Down = DownAll, More = new(0, scale, 1f / width, 1f / height) };
        Pass(toLuma, c, luma, width, height, picture);
        Pass(toChroma, c, chroma, width / 2, height / 2, picture);
    }

    bool first = true;
    void Pass(ID3D11PixelShader shader, Constants c, ID3D11RenderTargetView target, int width, int height, params ID3D11ShaderResourceView?[] inputs)
    {
        c.Level = Hdr ? new(White, 0.2627f, 0.0593f, 0) : new(1, 0.2126f, 0.0722f, 0);
        Context.UpdateSubresource(c, constants);
        Context.OMSetRenderTargets(target);
        Context.RSSetViewport(0, 0, width, height);
        Context.RSSetState(raster);
        if (first) Context.RSSetScissorRect(0, 0, 16384, 16384);
        first = false;
        Context.IASetPrimitiveTopology(PrimitiveTopology.TriangleStrip);
        Context.VSSetShader(vertex);
        Context.VSSetConstantBuffer(0, constants);
        Context.PSSetShader(shader);
        Context.PSSetConstantBuffer(0, constants);
        Context.PSSetSampler(0, linear);
        Context.PSSetSampler(1, tiled);
        for (var i = 0; i < inputs.Length; i++) Context.PSSetShaderResource((uint)i, inputs[i]!);
        Context.Draw(4, 0);
        // A texture still being read cannot be drawn on in the next pass.
        for (var i = 0; i < inputs.Length; i++) Context.PSSetShaderResource((uint)i, null!);
        Context.OMSetRenderTargets((ID3D11RenderTargetView)null!);
    }

    const string Source = """
        cbuffer C : register(b0) { float4 red, green, blue, wide, high, across, down, more, edge, a, b, level, extra[12]; };
        Texture2D<float> luma : register(t0);
        Texture2D<float2> chroma : register(t1);
        Texture3D<float4> cube : register(t2);
        Texture2D<float2> net : register(t3);
        Texture3D<float4> next : register(t4);
        Texture2D<float4> done : register(t0);
        Texture2D<float4> other : register(t1);
        SamplerState soft : register(s0);
        SamplerState tiled : register(s1);
        struct P { float4 at : SV_Position; float2 uv : TEXCOORD0; float2 c : TEXCOORD1; };

        P Corner(uint i : SV_VertexID) {
            float3 c = float3(i & 1, i >> 1, 1);
            P p;
            p.at = float4(dot(wide.xyz, c), dot(high.xyz, c), 0, 1);
            p.uv = float2(dot(across.xyz, c), dot(down.xyz, c));
            p.c = c.xy;
            return p;
        }
        float4 Stamp(P p) : SV_Target { return done.SampleLevel(soft, p.uv, 0) * more.x; }
        float4 Lettered(P p) : SV_Target { return done.SampleLevel(soft, p.uv, 0) * more.x * float4(more.yyy, 1); }
        float4 Plain(P p) : SV_Target { return float4(a.rgb * a.a * level.x, a.a); }
        float Seen(P p) {
            float2 far = min(p.c, 1 - p.c) / max(fwidth(p.c), 1e-6);
            return edge.z * (edge.y > 0 ? saturate(min(far.x, far.y) + 0.5) : 1);
        }
        float4 Laid(P p) : SV_Target { return done.SampleLevel(soft, p.uv, 0) * Seen(p); }
        float4 Linear(P p) : SV_Target { float4 c = done.SampleLevel(soft, p.uv, 0); return float4(pow(max(c.rgb, 0), 1.961), c.a) * a.x; }
        // Catmull and Rom's curve keeps an enlarged picture sharp. Pairs of points are read at once.
        float Sharp(float2 uv) {
            float2 at = uv * a.xy, c = floor(at - 0.5) + 0.5, f = at - c;
            float2 p = f * (-0.5 + f * (1 - 0.5 * f)), q = 1 + f * f * (-2.5 + 1.5 * f), d = f * (0.5 + f * (2 - 1.5 * f)), e = f * f * (-0.5 + 0.5 * f), m = q + d;
            float2 x = (c - 1) / a.xy, y = (c + d / m) / a.xy, z = (c + 2) / a.xy;
            #define R(i, j) luma.SampleLevel(soft, float2(i, j), 0)
            return (R(x.x, x.y) * p.x + R(y.x, x.y) * m.x + R(z.x, x.y) * e.x) * p.y + (R(x.x, y.y) * p.x + R(y.x, y.y) * m.x + R(z.x, y.y) * e.x) * m.y
                + (R(x.x, z.y) * p.x + R(y.x, z.y) * m.x + R(z.x, z.y) * e.x) * e.y;
        }
        float4 Draw(P p) : SV_Target {
            // Nothing outside of the recorded picture.
            float k = Seen(p);
            bool inside = all(p.uv >= 0) && all(p.uv <= 1);
            float2 uv = p.uv;
            if (edge.w > 0) uv = net.SampleLevel(soft, (uv * float2(64, 36) + 0.5) / float2(65, 37), 0);
            // Four looks into one pixel keep a 4K picture calm in a small window.
            float2 x = ddx(uv) * 0.25, y = ddy(uv) * 0.25;
            float3 v = 0;
            float2 at[4] = { uv + x + y, uv + x - y, uv - x + y, uv - x - y };
            // Chroma samples lie on the left pixel of each pair.
            for (int i = 0; i < 4; i++) v += float3(luma.SampleLevel(soft, at[i], 0), chroma.SampleLevel(soft, at[i] + float2(more.y, 0), 0));
            float4 n = float4(v / 4, 1);
            if (edge.w > 0 && max(length(x * a.xy), length(y * a.xy)) < 0.25) n.x = Sharp(uv);
            float3 c = saturate(float3(dot(red, n), dot(green, n), dot(blue, n)));
            float3 plain = c, cell = c * (63.0 / 64) + 0.5 / 64;
            if (more.x > 0) c = cube.SampleLevel(soft, cell, 0).rgb;
            if (a.z > 0) c = lerp(c, a.w > 0 ? next.SampleLevel(soft, cell, 0).rgb : plain, a.z);
            if (!inside) return edge.x > 0 ? 0 : float4(0, 0, 0, 1);
            return float4(c, 1) * k;
        }
        float ToLuma(P p) : SV_Target {
            return (16 + 219 * dot(float3(level.y, 1 - level.y - level.z, level.z), done.SampleLevel(soft, p.uv, 0).rgb)) * more.y;
        }
        float2 ToChroma(P p) : SV_Target {
            float2 at = p.uv - float2(more.z * 0.5, 0), side = float2(more.z * 0.5, 0);
            float3 c = (done.SampleLevel(soft, at - side, 0).rgb + done.SampleLevel(soft, at + side, 0).rgb) / 2;
            float y = dot(float3(level.y, 1 - level.y - level.z, level.z), c);
            return (128 + 224 * float2((c.b - y) / (1 - level.z), (c.r - y) / (1 - level.y)) / 2) * more.y;
        }
        """;

    public void Dispose()
    {
        lock (free)
        {
            closed = true;
            foreach (var p in free.Values.SelectMany(s => s)) p.Free();
            free.Clear();
        }
        fixed (AVBufferRef** h = &Hardware) ffmpeg.av_buffer_unref(h);
        foreach (var d in new IDisposable[] { vertex, draw, toLuma, toChroma, stamp, over, plus, constants, linear, tiled, raster }.Concat(more.Values).Concat([Context, Device])) d.Dispose();
    }
}

static unsafe class Av
{
    public static int Check(int code, string problem)
    {
        if (code >= 0) return code;
        var text = stackalloc byte[256];
        ffmpeg.av_strerror(code, text, 256);
        throw new Failure($"{problem} ({Marshal.PtrToStringUTF8((nint)text)})");
    }
}
