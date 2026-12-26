using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Zmora.Rdzen;

public interface IKeyBox
{
    string? Read(string name);
    /// No key: it is removed.
    void Write(string name, string? key);
}

/// Keys lie only in the Windows credential store, encrypted for this user and on this computer only: not in the project, settings or notes.
public sealed class Vault : IKeyBox
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct Credential
    {
        public uint Flags, Type;
        public string TargetName;
        public string? Comment;
        public long LastWritten;
        public uint BlobSize;
        public nint Blob;
        public uint Persist, AttributeCount;
        public nint Attributes;
        public string? TargetAlias, UserName;
    }
    [DllImport("advapi32", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CredReadW(string target, uint type, uint flags, out nint found);
    [DllImport("advapi32", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CredWriteW(ref Credential c, uint flags);
    [DllImport("advapi32", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CredDeleteW(string target, uint type, uint flags);
    [DllImport("advapi32")] static extern void CredFree(nint p);
    static string Target(string name) => "Zmora – klucz AI – " + name;

    public string? Read(string name)
    {
        if (!CredReadW(Target(name), 1, 0, out var p)) return null;
        try
        {
            var c = Marshal.PtrToStructure<Credential>(p);
            return c.BlobSize == 0 ? null : Marshal.PtrToStringUTF8(c.Blob, (int)c.BlobSize);
        }
        finally { CredFree(p); }
    }
    public void Write(string name, string? key)
    {
        if (key == null) { CredDeleteW(Target(name), 1, 0); return; }
        var b = Encoding.UTF8.GetBytes(key);
        var blob = Marshal.AllocHGlobal(b.Length);
        try
        {
            Marshal.Copy(b, 0, blob, b.Length);
            // A generic key that stays on this computer.
            var c = new Credential { Type = 1, TargetName = Target(name), BlobSize = (uint)b.Length, Blob = blob, Persist = 2, UserName = name };
            if (!CredWriteW(ref c, 0)) throw new Failure(Tr("Windows nie przyjął klucza. Spróbuj ponownie."));
        }
        finally { Marshal.FreeHGlobal(blob); }
    }
    public static string Clean(string raw, bool anthropic)
    {
        var k = raw.Trim();
        if (k.Length is < 20 or > 400 || k.Any(c => c is <= ' ' or >= '\x7F')) throw new Failure(Tr("To nie wygląda na klucz API."));
        if (!k.StartsWith("sk-") || k.StartsWith("sk-ant-") != anthropic) throw new Failure(Tr($"To nie jest klucz {(anthropic ? "Anthropic" : "OpenAI")}."));
        return k;
    }
}

/// Small settings of the program, one file, words only.
public sealed class Notes(string file)
{
    readonly JsonObject all = Open(file);
    static JsonObject Open(string file)
    {
        try { return JsonNode.Parse(File.ReadAllText(file)) as JsonObject ?? []; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { return []; }
    }
    public string? this[string key]
    {
        get => GradeText.Word(all[key]) is { Length: > 0 } w ? w : null;
        set
        {
            if (this[key] == value) return;
            if (string.IsNullOrEmpty(value)) all.Remove(key); else all[key] = value;
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(file)!);
                File.WriteAllText(file + ".tmp", all.ToJsonString());
                File.Move(file + ".tmp", file, true);
            }
            // It works until the program is closed.
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        }
    }
}
