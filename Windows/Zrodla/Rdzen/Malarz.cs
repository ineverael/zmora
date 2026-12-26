using System.Security.Cryptography;
using Microsoft.ML.OnnxRuntime;

namespace Zmora.Rdzen;

/// A model is not a part of Zmora: the user fetches it with a button, and then it works without the internet.
/// source: one exact version, so nobody can put another file in its place.
class AiModel(string folder, string source)
{
    public required string Title { get; init; }
    public required string License { get; init; }
    public required string Page { get; init; }
    public required long Bytes { get; init; }
    public required string Sha256 { get; init; }
    public string Host => new Uri(source).Host;
    public string Path => System.IO.Path.Combine(folder, source[(source.LastIndexOf('/') + 1)..]);
    public bool Ready => File.Exists(Path);
    /// While it is being fetched, and how much is here.
    public CancellationTokenSource? Fetching;
    public volatile float Part;

    /// Finds people.
    public static AiModel People(string folder) => new(folder, "https://github.com/PeterL1n/RobustVideoMatting/releases/download/v1.0.0/rvm_mobilenetv3_fp32.onnx")
    {
        Title = "Robust Video Matting", License = "GPL-3.0", Page = "https://github.com/PeterL1n/RobustVideoMatting",
        Bytes = 14975696, Sha256 = "88d4531297118f595bf2fd60f6f566aec2e559393802d1f436c380f0cbbd2828"
    };

    /// The file appears under its name only when it is whole and exactly the right one.
    public async Task Get(Action<double> progress, CancellationToken stop, HttpMessageHandler? handler = null)
    {
        if (Ready) return;
        Directory.CreateDirectory(folder);
        if (Podklad.Free(folder) < Bytes + 500_000_000) throw new Failure(Tr("Za mało miejsca na model AI."));
        var partial = System.IO.Path.Combine(folder, $"niepelne-{Guid.NewGuid():N}.onnx");
        try
        {
            using var http = new HttpClient(handler ?? new SocketsHttpHandler { UseCookies = false, ConnectTimeout = TimeSpan.FromSeconds(30) }) { Timeout = Timeout.InfiniteTimeSpan };
            http.DefaultRequestHeaders.Add("User-Agent", "Zmora");
            using var idle = CancellationTokenSource.CreateLinkedTokenSource(stop);
            idle.CancelAfter(TimeSpan.FromSeconds(60));
            using var answer = await http.GetAsync(source, HttpCompletionOption.ResponseHeadersRead, idle.Token);
            if (!answer.IsSuccessStatusCode) throw new Failure(Tr("Serwer z modelem nie odpowiada. Spróbuj później."));
            using var sum = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
            long done = 0;
            using (var from = await answer.Content.ReadAsStreamAsync(idle.Token))
            using (var to = File.Create(partial))
            {
                var part = new byte[1 << 17];
                while (await from.ReadAsync(part, idle.Token) is > 0 and var n)
                {
                    idle.CancelAfter(TimeSpan.FromSeconds(60));
                    if ((done += n) > Bytes) break;
                    sum.AppendData(part, 0, n);
                    await to.WriteAsync(part.AsMemory(0, n), stop);
                    progress((double)done / Bytes);
                }
            }
            if (done != Bytes || Convert.ToHexStringLower(sum.GetHashAndReset()) != Sha256) throw new Failure(Tr("Pobrany model ma złą sumę kontrolną, więc został odrzucony."));
            File.Move(partial, Path, true);
        }
        catch (Exception e) when (e is HttpRequestException or IOException or OperationCanceledException && !stop.IsCancellationRequested) { throw new Failure(Tr("Nie udało się pobrać modelu. Sprawdź internet i spróbuj ponownie.")); }
        finally { File.Delete(partial); }
    }
    /// bin: takes the file away.
    public virtual void Remove(Action<string> bin) => bin(Path);
}

/// The model that draws what was never recorded.
sealed class PaintModel : AiModel
{
    [System.Diagnostics.CodeAnalysis.SetsRequiredMembers]
    public PaintModel(string folder) : base(folder, "https://huggingface.co/Carve/LaMa-ONNX/resolve/c3c0c9e468934d62e79c329e35d82dd09ff8c444/lama_fp32.onnx") =>
        (Title, License, Page, Bytes, Sha256) = ("LaMa", "Apache-2.0", "https://huggingface.co/Carve/LaMa-ONNX", 208044816, "1faef5301d78db7dda502fe59966957ec4b79dd64e16f03ed96913c7a4eb68d6");
    LamaPainter? painter;
    readonly Lock door = new();
    public IPainter? Painter() { lock (door) return Ready ? painter ??= new(Path) : null; }
    public override void Remove(Action<string> bin) { lock (door) { painter?.Dispose(); painter = null; bin(Path); } }
}

/// On the processor: DirectML refuses one of its steps. A picture takes about two seconds, and a clip usually needs one.
/// shortcut: once used, the network stays in memory until the program ends or the model is removed.
sealed class LamaPainter(string path) : IPainter, IDisposable
{
    public int Side => 512;
    readonly Lock work = new();
    InferenceSession? net;

    public float[] Paint(float[] picture, float[] hole)
    {
        lock (work)
            try
            {
                if (net == null) { using var o = new SessionOptions { LogSeverityLevel = OrtLoggingLevel.ORT_LOGGING_LEVEL_ERROR }; net = new(path, o); }
                using var image = OrtValue.CreateTensorValueFromMemory(picture, [1, 3, Side, Side]);
                using var mask = OrtValue.CreateTensorValueFromMemory(hole, [1, 1, Side, Side]);
                using var how = new RunOptions();
                using var made = net.Run(how, ["image", "mask"], [image, mask], ["output"]);
                // This version answers in 0...255.
                return [.. made[0].GetTensorDataAsSpan<float>().ToArray().Select(v => v / 255)];
            }
            catch (OnnxRuntimeException) { throw new Failure(Tr("Model AI nie policzył obrazu na tym komputerze.")); }
    }
    public void Dispose() { lock (work) { net?.Dispose(); net = null; } }
}
