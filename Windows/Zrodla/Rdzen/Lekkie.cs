namespace Zmora.Rdzen;

/// A smaller copy of a whole film, for computers on which the preview of the original is not smooth. As Proxy.swift.
/// Made only when the user asks. The export and the sound always read the original.
sealed record Proxy(Media Media, int High) : Need(Media)
{
    public static readonly int[] Heights = [540, 720];
    /// Whether the preview takes them.
    public static bool On { get; set; }
    public override string Stage => "Tworzę proxy";

    // The name changes with the recording, so an outdated copy is never used.
    public static string Start(string path) => "proxy-" + Podklad.Short("1|" + Zyroskop.Stamp(path));
    /// The best copy there is.
    public static string? Best(Media m) => Podklad.Files(Start(m.Path)).Max(StringComparer.Ordinal);
    public override string Target => Path.Combine(Podklad.Folder, $"{Start(Media.Path)}-{High}.mov");
    public override string? Find() => File.Exists(Target) ? Target : null;

    double Part => Math.Min(1, High / (double)Math.Min(Media.Width, Media.Height));
    /// For one picture. The card that writes these files needs a bit more than the processor.
    double Bits => Media.Width * Part * Media.Height * Part * 0.2;
    public long Bytes => (long)(Bits * Math.Max(24, Media.Fps) * Media.Duration / 8 * 1.1);

    public override void Make(CancellationToken stop, Action<double>? progress = null, Action? rest = null)
    {
        if (Find() != null) return;
        if (Media.Missing || !Media.HasPicture) throw new Failure(Tr("Brakuje pliku źródłowego."));
        var target = Target;
        static int Even(double v) => Math.Max(2, (int)Math.Round(v / 2) * 2);
        Podklad.Write(Media, target, 0, Media.Duration, Bytes, Tr($"Za mało miejsca na proxy. Potrzeba około {Math.Max(0.1, Bytes / 1e9):0.0} GB i 1 GB zapasu."), Tr("Kończy się miejsce na dysku. Przerwano tworzenie proxy."),
            p => Podklad.Wish(Even(p.Texture.Description.Width * Part), Even(p.Texture.Description.Height * Part), p.Codes.Ten, Bits, p.Codes, Media.Transfer),
            (karta, koder, p, _) =>
            {
                var d = koder.Sheet.Texture.Description;
                karta.Through("SmallY", default, default, koder.Luma, (int)d.Width, (int)d.Height, p.Luma);
                karta.Through("SmallC", default, default, koder.Chroma, (int)d.Width / 2, (int)d.Height / 2, p.Chroma);
                koder.Send(Podklad.At(p.Source));
            }, stop, progress, rest);
        if (target != Target) { File.Delete(target); throw new Failure(Tr("Film zmienił się podczas tworzenia proxy.")); }
    }

    /// Joined to the shaders of Karta and of Between. Numbers of the recording stay what they were, so HDR and log look the same.
    public const string Source = """

        float4 Area(float2 at) {
            float4 s = 0;
            [unroll] for (int y = 0; y < 4; y++) [unroll] for (int x = 0; x < 4; x++) s += Look(m0, at + (float2(x, y) - 1.5) / 4 * more.zw);
            return s / 16;
        }
        float SmallY(P p) : SV_Target { return Area(p.uv).r; }
        float2 SmallC(P p) : SV_Target { return Area(p.uv).rg; }
        """;
}
