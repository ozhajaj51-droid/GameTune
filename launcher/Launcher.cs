// GameTune launcher
// - extracts the bundled app on first run
// - checks GitHub for a newer version and updates itself
// - starts the WPF app via PowerShell 5.1
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;

namespace GameTune
{
    internal static class Program
    {
        private const string PayloadResource = "payload.zip";

        private static string _baseDir;
        private static string _appDir;
        private static string _dataDir;
        private static string _logPath;

        private static Form _dlg;
        private static Label _lblTitle;
        private static Label _lblSub;
        private static ProgressBar _bar;

        [STAThread]
        private static int Main(string[] args)
        {
            try { ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072; } catch { }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            bool noUpdate = HasArg(args, "--no-update");
            bool selfTest = HasArg(args, "--selftest");
            bool checkOnly = HasArg(args, "--check");

            _baseDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "GameTune");
            _appDir = Path.Combine(_baseDir, "app");
            _dataDir = Path.Combine(_baseDir, "data");
            _logPath = Path.Combine(_baseDir, "update.log");

            try
            {
                Directory.CreateDirectory(_baseDir);
                Directory.CreateDirectory(_dataDir);
            }
            catch { }

            CleanupOld();
            Log("--- start ---");

            if (!File.Exists(Path.Combine(_appDir, "GameTune.ps1")))
            {
                try
                {
                    InstallEmbedded();
                }
                catch (Exception ex)
                {
                    Log("install failed: " + ex);
                    MessageBox.Show("שגיאה בהתקנת קבצי האפליקציה:\n" + ex.Message,
                        "GameTune", MessageBoxButtons.OK, MessageBoxIcon.Error);
                    return 2;
                }
            }

            MigrateData();

            string installed = ReadInstalledVersion();
            Log("installed=" + installed);

            if (!noUpdate)
            {
                try
                {
                    string manifest = HttpGet(UpdateBase() + "version.json?t=" + DateTime.UtcNow.Ticks.ToString(), 12000);
                    string remoteVer = JsonValue(manifest, "version");
                    string url = JsonValue(manifest, "url");
                    string notes = JsonValue(manifest, "notes");
                    Log("remote=" + remoteVer);

                    if (!string.IsNullOrEmpty(remoteVer) && IsNewer(remoteVer, installed))
                    {
                        if (checkOnly)
                        {
                            WriteResult("update-available " + remoteVer);
                            return 0;
                        }
                        if (!string.IsNullOrEmpty(url) && url.IndexOf("http", StringComparison.OrdinalIgnoreCase) != 0)
                            url = UpdateBase() + url.TrimStart('/');
                        DownloadAndApply(url, remoteVer);
                        installed = ReadInstalledVersion();
                    }
                    else if (checkOnly)
                    {
                        WriteResult("up-to-date " + installed);
                        return 0;
                    }
                }
                catch (Exception ex)
                {
                    Log("update check failed: " + ex.Message);
                }
            }

            if (selfTest)
            {
                WriteResult("app=" + _appDir);
                AppendResult("version=" + installed);
                return 0;
            }

            return LaunchApp();
        }

        // ---------- update ----------

        private static string UpdateBase()
        {
            string env = Environment.GetEnvironmentVariable("GAMETUNE_UPDATE_BASE");
            if (!string.IsNullOrEmpty(env))
            {
                if (!env.EndsWith("/")) env += "/";
                return env;
            }
            return "https://raw.githubusercontent.com/" + BuildConfig.Repo + "/main/";
        }

        private static void DownloadAndApply(string url, string version)
        {
            string tmpDir = Path.Combine(Path.GetTempPath(), "GameTuneUpdate_" + Guid.NewGuid().ToString("N"));
            string newApp = Path.Combine(_baseDir, "app.new");
            Directory.CreateDirectory(tmpDir);
            ShowUpdateUi(version);
            try
            {
                SetUpdateText("מוריד את הגרסה " + version + "...");
                string zip = Path.Combine(tmpDir, "payload.zip");
                Download(url, zip);

                SetUpdateText("מחלץ קבצים...");
                if (Directory.Exists(newApp)) Directory.Delete(newApp, true);
                Directory.CreateDirectory(newApp);
                using (FileStream fs = File.OpenRead(zip))
                {
                    ExtractZip(fs, newApp);
                }

                SetUpdateText("מעדכן את האפליקציה...");
                ApplyUpdate(newApp);
                Log("updated to " + version);
            }
            catch (Exception ex)
            {
                Log("update failed: " + ex);
                try { if (Directory.Exists(newApp)) Directory.Delete(newApp, true); } catch { }
                HideUpdateUi();
                MessageBox.Show("העדכון האוטומטי נכשל. האפליקציה תיפתח בגרסה הקיימת.\n\n" + ex.Message,
                    "GameTune", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
            finally
            {
                HideUpdateUi();
                try { Directory.Delete(tmpDir, true); } catch { }
            }
        }

        private static void ApplyUpdate(string newApp)
        {
            string oldApp = _baseDir + "\\app.old";
            if (Directory.Exists(oldApp)) Directory.Delete(oldApp, true);
            if (Directory.Exists(_appDir)) Directory.Move(_appDir, oldApp);
            try
            {
                Directory.Move(newApp, _appDir);
            }
            catch
            {
                if (!Directory.Exists(_appDir) && Directory.Exists(oldApp)) Directory.Move(oldApp, _appDir);
                throw;
            }
            try { Directory.Delete(oldApp, true); } catch { }
        }

        private static void InstallEmbedded()
        {
            Log("extracting embedded payload");
            string tmp = _baseDir + "\\app.new";
            if (Directory.Exists(tmp)) Directory.Delete(tmp, true);
            Directory.CreateDirectory(tmp);
            using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream(PayloadResource))
            {
                if (s == null) throw new Exception("payload resource is missing");
                ExtractZip(s, tmp);
            }
            if (Directory.Exists(_appDir)) Directory.Delete(_appDir, true);
            Directory.Move(tmp, _appDir);
        }

        private static void MigrateData()
        {
            MoveIfMissing(Path.Combine(_appDir, "state.json"), Path.Combine(_dataDir, "state.json"));
            MoveIfMissing(Path.Combine(_appDir, "paths.json"), Path.Combine(_dataDir, "paths.json"));
            string oldBackups = Path.Combine(_appDir, "Backups");
            string newBackups = Path.Combine(_dataDir, "Backups");
            if (Directory.Exists(oldBackups) && !Directory.Exists(newBackups))
            {
                try { Directory.Move(oldBackups, newBackups); } catch { }
            }
        }

        private static void MoveIfMissing(string from, string to)
        {
            try
            {
                if (File.Exists(from) && !File.Exists(to)) File.Move(from, to);
            }
            catch { }
        }

        private static string ReadInstalledVersion()
        {
            try
            {
                string p = Path.Combine(_appDir, "version.json");
                if (File.Exists(p))
                {
                    string v = JsonValue(File.ReadAllText(p, Encoding.UTF8), "version");
                    if (!string.IsNullOrEmpty(v)) return v;
                }
            }
            catch { }
            return "0.0.0";
        }

        private static bool IsNewer(string remote, string local)
        {
            Version r, l;
            if (!Version.TryParse(Clean(remote), out r)) return false;
            if (!Version.TryParse(Clean(local), out l)) return true;
            return r > l;
        }

        private static string Clean(string v)
        {
            if (v == null) return "0.0.0";
            Match m = Regex.Match(v, @"\d+(\.\d+){0,3}");
            return m.Success ? m.Value : "0.0.0";
        }

        // ---------- http ----------

        private static string HttpGet(string url, int timeoutMs)
        {
            HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
            req.Timeout = timeoutMs;
            req.ReadWriteTimeout = timeoutMs;
            req.UserAgent = "GameTune-Updater";
            req.CachePolicy = new System.Net.Cache.RequestCachePolicy(System.Net.Cache.RequestCacheLevel.NoCacheNoStore);
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            using (Stream s = resp.GetResponseStream())
            using (StreamReader r = new StreamReader(s, Encoding.UTF8))
            {
                return r.ReadToEnd();
            }
        }

        private static void Download(string url, string path)
        {
            HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
            req.Timeout = 20000;
            req.ReadWriteTimeout = 120000;
            req.UserAgent = "GameTune-Updater";
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            using (Stream s = resp.GetResponseStream())
            using (FileStream fs = File.Create(path))
            {
                byte[] buf = new byte[81920];
                int read;
                while ((read = s.Read(buf, 0, buf.Length)) > 0)
                {
                    fs.Write(buf, 0, read);
                    Application.DoEvents();
                }
            }
        }

        private static void ExtractZip(Stream stream, string dest)
        {
            using (ZipArchive archive = new ZipArchive(stream, ZipArchiveMode.Read))
            {
                foreach (ZipArchiveEntry entry in archive.Entries)
                {
                    string name = entry.FullName.Replace('/', Path.DirectorySeparatorChar);
                    string target = Path.Combine(dest, name);
                    if (entry.FullName.EndsWith("/") || entry.FullName.EndsWith("\\"))
                    {
                        Directory.CreateDirectory(target);
                        continue;
                    }
                    string dir = Path.GetDirectoryName(target);
                    if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
                    entry.ExtractToFile(target, true);
                }
            }
        }

        // ---------- app ----------

        private static int LaunchApp()
        {
            string script = Path.Combine(_appDir, "GameTune.ps1");
            string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System),
                @"WindowsPowerShell\v1.0\powershell.exe");
            if (!File.Exists(ps)) ps = "powershell.exe";

            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = ps;
            psi.Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\" -DataDir \"" + _dataDir + "\"";
            psi.WorkingDirectory = _appDir;
            psi.UseShellExecute = true;
            psi.Verb = "runas";
            try
            {
                Process.Start(psi);
            }
            catch (Exception ex)
            {
                Log("launch failed: " + ex.Message);
                MessageBox.Show("לא ניתן להפעיל את GameTune בהרשאות מנהל.\n" + ex.Message,
                    "GameTune", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return 3;
            }
            Log("launched");
            return 0;
        }

        // ---------- ui ----------

        private static void ShowUpdateUi(string version)
        {
            try
            {
                _dlg = new Form();
                _dlg.FormBorderStyle = FormBorderStyle.None;
                _dlg.StartPosition = FormStartPosition.CenterScreen;
                _dlg.Size = new Size(430, 132);
                _dlg.BackColor = Color.FromArgb(17, 10, 32);
                _dlg.RightToLeft = RightToLeft.Yes;
                _dlg.RightToLeftLayout = true;
                _dlg.TopMost = true;
                _dlg.Paint += delegate (object s, PaintEventArgs e)
                {
                    using (Pen p = new Pen(Color.FromArgb(124, 58, 237), 1))
                        e.Graphics.DrawRectangle(p, 0, 0, _dlg.Width - 1, _dlg.Height - 1);
                };

                _lblTitle = new Label();
                _lblTitle.Text = "מעדכן את GameTune";
                _lblTitle.Font = new Font("Segoe UI", 13F, FontStyle.Bold);
                _lblTitle.ForeColor = Color.FromArgb(237, 233, 254);
                _lblTitle.BackColor = Color.Transparent;
                _lblTitle.SetBounds(18, 16, 394, 28);
                _dlg.Controls.Add(_lblTitle);

                _lblSub = new Label();
                _lblSub.Text = "גרסה " + version;
                _lblSub.Font = new Font("Segoe UI", 9.5F);
                _lblSub.ForeColor = Color.FromArgb(167, 139, 250);
                _lblSub.BackColor = Color.Transparent;
                _lblSub.SetBounds(18, 46, 394, 22);
                _dlg.Controls.Add(_lblSub);

                _bar = new ProgressBar();
                _bar.Style = ProgressBarStyle.Marquee;
                _bar.MarqueeAnimationSpeed = 28;
                _bar.SetBounds(18, 80, 394, 14);
                _dlg.Controls.Add(_bar);

                _dlg.Show();
                Application.DoEvents();
            }
            catch { }
        }

        private static void SetUpdateText(string text)
        {
            try
            {
                if (_lblSub != null) _lblSub.Text = text;
                Application.DoEvents();
            }
            catch { }
        }

        private static void HideUpdateUi()
        {
            try
            {
                if (_dlg != null) { _dlg.Close(); _dlg.Dispose(); _dlg = null; }
            }
            catch { }
        }

        // ---------- helpers ----------

        private static bool HasArg(string[] args, string name)
        {
            return Array.Exists(args, delegate (string a) { return string.Equals(a, name, StringComparison.OrdinalIgnoreCase); });
        }

        private static void CleanupOld()
        {
            try
            {
                string old = _baseDir + "\\app.old";
                if (Directory.Exists(old)) Directory.Delete(old, true);
                string tmp = _baseDir + "\\app.new";
                if (Directory.Exists(tmp)) Directory.Delete(tmp, true);
            }
            catch { }
        }

        private static string JsonValue(string json, string key)
        {
            if (string.IsNullOrEmpty(json)) return null;
            Match m = Regex.Match(json, "\"" + key + "\"\\s*:\\s*\"((?:\\\\.|[^\"\\\\])*)\"");
            if (!m.Success) return null;
            return Regex.Unescape(m.Groups[1].Value);
        }

        private static void Log(string line)
        {
            try
            {
                FileInfo fi = new FileInfo(_logPath);
                if (fi.Exists && fi.Length > 200000) fi.Delete();
                File.AppendAllText(_logPath,
                    DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + line + Environment.NewLine, Encoding.UTF8);
            }
            catch { }
        }

        private static void WriteResult(string line)
        {
            try
            {
                File.WriteAllText(Path.Combine(_baseDir, "selftest.txt"), line + Environment.NewLine, Encoding.UTF8);
            }
            catch { }
        }

        private static void AppendResult(string line)
        {
            try
            {
                File.AppendAllText(Path.Combine(_baseDir, "selftest.txt"), line + Environment.NewLine, Encoding.UTF8);
            }
            catch { }
        }
    }

    internal static class BuildConfig
    {
        public const string Repo = "__REPO__";
    }
}
