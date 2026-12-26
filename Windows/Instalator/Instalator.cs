// The installer and the uninstaller of Zmora. Built by Zrob.ps1 with the compiler that every Windows has, so it needs nothing on the other computer. That compiler knows only C# 5.
// With the program packed inside it installs, without it it removes.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("Instalator Zmory")]
[assembly: AssemblyProduct("Zmora")]

static class Instalator
{
    const string Entry = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\Zmora", List = "pliki.txt", Remover = "Odinstaluj.exe";
    static string Home = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Programs\Zmora");
    static string Menu { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Zmora.lnk"); } }
    static string Desk { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "Zmora.lnk"); } }
    static Stream Pack { get { return Assembly.GetExecutingAssembly().GetManifestResourceStream("zmora.zip"); } }

    sealed class Refusal : Exception { public Refusal(string text) : base(text) { } }

    /// /cicho: no window. /katalog=…: another folder. /usun: works from a copy, because a running program cannot remove itself.
    [STAThread]
    static int Main(string[] args)
    {
        Application.EnableVisualStyles();
        var quiet = args.Contains("/cicho");
        var folder = args.FirstOrDefault(a => a.StartsWith("/katalog="));
        var installs = Pack != null;
        if (folder != null) Home = Path.GetFullPath(folder.Substring(9));
        else if (!installs) Home = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
        if (!installs && !args.Contains("/usun"))
        {
            var copy = Path.Combine(Path.GetTempPath(), "Zmora-odinstaluj-" + Guid.NewGuid().ToString("N") + ".exe");
            File.Copy(Assembly.GetExecutingAssembly().Location, copy);
            // shortcut: the small copy stays in the folder for temporary files, which Windows cleans by itself.
            Process.Start(new ProcessStartInfo(copy, "/usun /po=" + Process.GetCurrentProcess().Id + " \"/katalog=" + Home + "\"" + (quiet ? " /cicho" : "")) { UseShellExecute = false, WorkingDirectory = Path.GetTempPath() });
            return 0;
        }
        // The one that started this copy has to end first, or its file could not be removed.
        var first = args.FirstOrDefault(a => a.StartsWith("/po="));
        if (first != null) try { Process.GetProcessById(int.Parse(first.Substring(4))).WaitForExit(10000); } catch (ArgumentException) { }
        if (quiet)
        {
            try { if (installs) Install(true, null); else Remove(); return 0; }
            catch (Exception e) { Console.Error.WriteLine(e.Message); return 1; }
        }
        Application.Run(new Window(installs));
        return 0;
    }

    // MARK: work

    /// Every file that belongs to the program. Anything else in its folder is the user's and stays.
    static string[] Mine()
    {
        var list = Path.Combine(Home, List);
        if (!File.Exists(list)) return new string[0];
        var root = Path.GetFullPath(Home).TrimEnd('\\') + "\\";
        return File.ReadAllLines(list).Where(l => l != "").Select(l => Path.GetFullPath(Path.Combine(root, l))).Where(p => p.StartsWith(root, StringComparison.OrdinalIgnoreCase)).ToArray();
    }
    static void Closed()
    {
        var exe = Path.Combine(Home, "Zmora.exe");
        if (!File.Exists(exe)) return;
        try { using (File.Open(exe, FileMode.Open, FileAccess.ReadWrite, FileShare.None)) { } }
        catch (Exception e)
        {
            if (e is IOException || e is UnauthorizedAccessException) throw new Refusal("Zmora jest teraz otwarta. Zapisz montaż, zamknij ją i spróbuj jeszcze raz.");
            throw;
        }
    }
    static void Clear(IEnumerable<string> files)
    {
        var folders = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var f in files)
        {
            // An antivirus may hold a file for a moment.
            for (var i = 0; File.Exists(f); i++)
                try { File.Delete(f); break; }
                catch (Exception e) { if (i == 10 || !(e is IOException || e is UnauthorizedAccessException)) throw; Thread.Sleep(300); }
            for (var d = Path.GetDirectoryName(f); d != null && d.Length > Home.Length; d = Path.GetDirectoryName(d)) folders.Add(d);
        }
        foreach (var d in folders.OrderByDescending(x => x.Length)) if (Directory.Exists(d) && !Directory.EnumerateFileSystemEntries(d).Any()) Directory.Delete(d);
    }

    static void Install(bool desk, Action<int> told)
    {
        if (!Environment.Is64BitOperatingSystem || Environment.OSVersion.Version < new Version(10, 0, 19041)) throw new Refusal("Zmora potrzebuje 64-bitowego Windows 10 w wersji 2004 albo nowszego.");
        Closed();
        // Unpacked beside first, so a full disk leaves the old version working.
        var fresh = Home + ".nowa";
        if (Directory.Exists(fresh)) Directory.Delete(fresh, true);
        try
        {
            long all = 0, done = 0;
            using (var zip = new ZipArchive(Pack, ZipArchiveMode.Read))
            {
                foreach (var e in zip.Entries) all += e.Length;
                var drive = new DriveInfo(Path.GetPathRoot(Path.GetFullPath(Home)));
                if (drive.AvailableFreeSpace < all + 100000000) throw new Refusal("Za mało miejsca na dysku " + drive.Name.TrimEnd('\\') + " Potrzeba " + (all / 1000000 + 100) + " MB.");
                foreach (var e in zip.Entries)
                {
                    if (e.Name == "") continue;
                    var to = Path.Combine(fresh, e.FullName.Replace('/', '\\'));
                    Directory.CreateDirectory(Path.GetDirectoryName(to));
                    e.ExtractToFile(to);
                    done += e.Length;
                    if (told != null) told((int)(done * 95 / all));
                }
            }
            Closed();
            Clear(Mine());
            // The list goes last. Until then the old one says what is here.
            foreach (var f in Directory.GetFiles(fresh, "*", SearchOption.AllDirectories).OrderBy(f => Path.GetFileName(f) == List))
            {
                var to = Path.Combine(Home, f.Substring(fresh.Length + 1));
                Directory.CreateDirectory(Path.GetDirectoryName(to));
                if (File.Exists(to)) File.Delete(to);
                File.Move(f, to);
            }
        }
        finally { if (Directory.Exists(fresh)) Directory.Delete(fresh, true); }
        var exe = Path.Combine(Home, "Zmora.exe");
        Link(Menu, exe);
        if (desk) Link(Desk, exe);
        using (var k = Registry.CurrentUser.CreateSubKey(Entry))
        {
            k.SetValue("DisplayName", "Zmora");
            k.SetValue("DisplayVersion", FileVersionInfo.GetVersionInfo(exe).ProductVersion.Split('+')[0]);
            k.SetValue("DisplayIcon", exe);
            k.SetValue("InstallLocation", Home);
            k.SetValue("UninstallString", "\"" + Path.Combine(Home, Remover) + "\"");
            k.SetValue("QuietUninstallString", "\"" + Path.Combine(Home, Remover) + "\" /cicho");
            k.SetValue("EstimatedSize", (int)(Mine().Where(File.Exists).Sum(f => new FileInfo(f).Length) / 1024), RegistryValueKind.DWord);
            k.SetValue("NoModify", 1, RegistryValueKind.DWord);
            k.SetValue("NoRepair", 1, RegistryValueKind.DWord);
        }
        if (told != null) told(100);
    }

    static void Remove()
    {
        if (Mine().Length == 0) throw new Refusal("Tu nie ma zainstalowanej Zmory.");
        Closed();
        Clear(Mine());
        if (Directory.Exists(Home) && !Directory.EnumerateFileSystemEntries(Home).Any()) Directory.Delete(Home);
        foreach (var l in new[] { Menu, Desk }) if (File.Exists(l)) File.Delete(l);
        Registry.CurrentUser.DeleteSubKeyTree(Entry, false);
    }

    static void Link(string at, string exe)
    {
        var type = Type.GetTypeFromProgID("WScript.Shell");
        var shell = Activator.CreateInstance(type);
        var link = type.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { at });
        Action<string, string> set = (name, value) => link.GetType().InvokeMember(name, BindingFlags.SetProperty, null, link, new object[] { value });
        set("TargetPath", exe);
        set("WorkingDirectory", Path.GetDirectoryName(exe));
        set("Description", "Montaż filmów");
        link.GetType().InvokeMember("Save", BindingFlags.InvokeMethod, null, link, null);
    }

    // MARK: window

    sealed class Window : Form
    {
        readonly Label words = new Label { Left = 96, Top = 58, Width = 380, Height = 62 };
        readonly CheckBox desk = new CheckBox { Left = 98, Top = 122, Width = 360, Height = 24, Text = "Skrót na pulpicie", Checked = true };
        readonly Label rights = new Label { Left = 24, Top = 206, Width = 440, Height = 18, ForeColor = Color.Gray, Font = new Font("Segoe UI", 8), Text = "Zmora 2.0, licencja GPL 3.0. Używa bibliotek FFmpeg (LGPL 3.0)." };
        readonly ProgressBar bar = new ProgressBar { Left = 98, Top = 124, Width = 366, Height = 16, Visible = false };
        readonly Button go = new Button { Left = 266, Top = 166, Width = 96, Height = 30 }, quit = new Button { Left = 368, Top = 166, Width = 96, Height = 30, Text = "Anuluj" };
        readonly bool installs;
        bool done, busy;

        public Window(bool installs)
        {
            this.installs = installs;
            AutoScaleDimensions = new SizeF(96, 96);
            AutoScaleMode = AutoScaleMode.Dpi;
            Font = new Font("Segoe UI", 9);
            Text = installs ? "Instalator Zmory" : "Odinstaluj Zmorę";
            ClientSize = new Size(484, 232);
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Color.White;
            var icon = Icon = Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location);
            var update = installs && File.Exists(Path.Combine(Home, "Zmora.exe"));
            words.Text = !installs ? "Program zostanie usunięty z tego komputera. Twoje filmy, projekty i ustawienia zostaną."
                : update ? "Zmora jest już na tym komputerze. Instalator zamieni ją na tę wersję. Projekty i ustawienia zostaną." : "Edytor filmów. Zainstaluje się tylko dla Ciebie, bez hasła administratora.";
            go.Text = !installs ? "Usuń" : update ? "Zaktualizuj" : "Zainstaluj";
            desk.Visible = installs;
            Controls.AddRange(new Control[] { new PictureBox { Left = 24, Top = 24, Width = 48, Height = 48, Image = icon.ToBitmap(), SizeMode = PictureBoxSizeMode.Zoom }, new Label { Left = 94, Top = 22, Width = 380, Height = 32, Text = "Zmora", Font = new Font("Segoe UI Semibold", 15) }, words, desk, bar, go, quit, rights });
            AcceptButton = go;
            CancelButton = quit;
            go.Click += delegate { if (done) { Process.Start(new ProcessStartInfo(Path.Combine(Home, "Zmora.exe")) { WorkingDirectory = Home }); Close(); } else Work(); };
            quit.Click += delegate { Close(); };
            FormClosing += (s, e) => { if (busy) e.Cancel = true; };
        }

        void Work()
        {
            busy = true;
            var link = desk.Checked;
            go.Enabled = quit.Enabled = desk.Visible = false;
            bar.Visible = true;
            if (!installs) bar.Style = ProgressBarStyle.Marquee;
            words.Text = installs ? "Instaluję…" : "Usuwam…";
            var t = new Thread(() =>
            {
                string trouble = null;
                try { if (installs) Install(link, v => BeginInvoke((Action)(() => bar.Value = Math.Min(100, v)))); else Remove(); }
                catch (Refusal e) { trouble = e.Message; }
                catch (Exception e) { trouble = "Nie udało się: " + e.Message + " Spróbuj uruchomić ten program jeszcze raz."; }
                BeginInvoke((Action)(() => Finished(trouble)));
            });
            // The shell that makes the links wants it.
            t.SetApartmentState(ApartmentState.STA);
            t.Start();
        }
        void Finished(string trouble)
        {
            busy = false;
            bar.Visible = false;
            quit.Enabled = true;
            if (trouble != null) { words.Text = trouble; go.Enabled = true; desk.Visible = installs; return; }
            done = true;
            words.Text = installs ? "Gotowe. Zmora jest w menu Start." : "Zmora została usunięta.";
            quit.Text = "Zamknij";
            if (installs) { go.Text = "Uruchom"; go.Enabled = true; go.Focus(); } else { go.Visible = false; quit.Focus(); }
        }
    }
}
