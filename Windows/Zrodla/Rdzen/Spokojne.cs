namespace Zmora.Rdzen;

/// A clip steadied by the gyroscope, drawn once into a file for the preview. Reading a finished 1080p film is light, bending every 4K frame is not.
/// The export never uses these files. As Spokojne.swift.
sealed record Quiet(Clip Clip, (double, double) Beyond, Media From, string Mark) : Need(Clip.Media)
{
    /// Off until the user asks for it: an ordinary preview keeps up on most computers.
    public static bool On { get; set; }
    const double High = 1080;
    public override string Stage => "Renderuję podgląd";

    /// Nothing as long as something else has to be worked out first.
    public static Quiet? Of(Montage m, Clip c)
    {
        if (!On || c.Steady <= 0 || c.Gyro is not { } g || c.Media.Missing || Zyroskop.State(c.Media) != GyroState.Ready) return null;
        if (Erased.Hidden && c.Erased.Count > 0 || Erased.Clean(m, c) is not { } read) return null;
        if (Dense.Of(m, c) is { } more)
        {
            if (more.Best() is not { } best) return null;
            read = more.Media with { Path = best.Path, Start = 0, Fps = read.Fps * best.Times };
        }
        var beyond = m.Beyond(c);
        return new(c, beyond, read, $"{Glide.Span(c, beyond)}|{c.Start}|{c.End}|{c.Speed}|{c.SpeedEnd}|{string.Join("|", c.Knots)}|{c.Steady}|{g}|{(read.Path == c.Media.Path ? "" : Path.GetFileName(read.Path))}");
    }
    public static List<Quiet> All(Montage m) => [.. m.Clips.Concat(m.Layers.Where(l => !l.Sound && !l.Off).Select(l => l.Clip)).Select(c => Of(m, c)).OfType<Quiet>()];

    /// Beginning of names of every file made from a recording.
    public static string Start(string path) => "spokojne-" + Podklad.Short("1|" + Zyroskop.Stamp(path));
    public override string Target => Path.Combine(Podklad.Folder, $"{Start(Media.Path)}-{Podklad.Short(Mark)}.mov");
    public override string? Find() => File.Exists(Target) ? Target : null;

    public override void Make(CancellationToken stop, Action<double>? progress = null, Action? rest = null)
    {
        if (Find() != null) return;
        var glide = Zyroskop.Take(Clip, Beyond, true)!;
        var (a, b) = Glide.Span(Clip, Beyond);
        double from = Math.Max(0, a - 0.1), to = Math.Min(From.Duration, b + 0.1), pace = Math.Max(24, From.Fps);
        double k = Math.Min(1, High / Math.Min(Media.Width, Media.Height)), bits = Math.Min(Media.Width * k * Media.Height * k * 0.2, 100e6 / pace);
        var small = Tr("Za mało miejsca na dysku, żeby przygotować płynny podgląd.");
        Sheet? sheet = null;
        static int Even(double v) => Math.Max(2, (int)Math.Round(v / 2) * 2);
        try
        {
            Podklad.Write(From, Target, from, to, (long)((to - from) * pace * bits / 8), small, small,
                // The finished picture is written the way the export writes it, whatever the numbers of the recording mean.
                p => Podklad.Wish(Even(p.Texture.Description.Width * k), Even(p.Texture.Description.Height * k), p.Codes.Ten, bits, new(FFmpeg.AutoGen.AVColorSpace.AVCOL_SPC_BT709, false, p.Codes.Ten), Media.Transfer),
                (karta, koder, p, _) =>
                {
                    var d = koder.Sheet.Texture.Description;
                    int w = (int)d.Width, h = (int)d.Height;
                    sheet ??= new(karta, w, h);
                    using var net = karta.Net(glide.Net(p.Source), Glide.Columns, Glide.Lines);
                    // As it was recorded. It is turned upright where it is shown.
                    karta.Draw(p, From with { Turn = 0 }, null, null, 0, net, new(0, 0, w, h), null, false, new(0, 0, w, h), sheet.Target, w, h);
                    karta.Encode(sheet.View, koder.Luma, koder.Chroma, w, h, p.Codes.Ten);
                    koder.Send(Podklad.At(p.Source));
                }, stop, progress, rest);
        }
        finally { sheet?.Dispose(); }
    }

    /// Every change of a knob leaves a file behind. A few of the newest stay, so going back is quick.
    public static void Tidy(Media m, IEnumerable<string> keep, int spare = 4)
    {
        foreach (var f in Podklad.Files(Start(m.Path)).Except(keep, StringComparer.OrdinalIgnoreCase).OrderByDescending(File.GetLastWriteTimeUtc).Skip(spare).ToList())
            // The preview may still be reading it.
            try { File.Delete(f); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
