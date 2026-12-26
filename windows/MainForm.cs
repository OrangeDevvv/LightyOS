using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Management;
using System.Net;
using System.Reflection;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace LightyOS.Setup
{
    public class MainForm : Form
    {
        const int PageWidth = 720;
        const int PageHeight = 540;
        const int Left0 = 48;
        const int Content = PageWidth - 2 * Left0;

        readonly List<Panel> pages = new List<Panel>();
        readonly Panel installed, updating, removing;
        Panel home;
        readonly Panel welcome, pending, blocked, usb, config, confirm, working, done;

        readonly Label blockedText = Theme.Label("", Left0, 130, Content, 200, 11F);
        readonly Button blockedAction;
        readonly Label pendingText = Theme.Label("Restart the PC to install LightyOS, or undo it and give the space back to Windows.", Left0, 130, Content, 60, 11F);

        readonly ComboBox drives = Theme.List(Left0, 168, 470);
        readonly RadioButton usbNow = Theme.Radio("Now. The USB drive will then install LightyOS by itself", 12, 4, 560, true);
        readonly RadioButton usbLater = Theme.Radio("When I start the PC from the USB drive", 12, 36, 560, false);
        readonly Label usbError = Theme.Label("", Left0, 400, Content, 44, 10F, false, Theme.Error);

        readonly Panel pcTarget = new Panel { Bounds = new Rectangle(Left0, 100, Content, 66) };
        readonly Panel usbTarget = new Panel { Bounds = new Rectangle(Left0, 100, Content, 66) };
        readonly NumericUpDown pcSize = Theme.Number(0, 26, 110);
        readonly Label pcSizeHint = Theme.Label("", 120, 29, 500, 24, 10F, false, Theme.Muted);
        readonly RadioButton keepSystem = Theme.Radio("Keep the current system. Space for LightyOS (GB):", 0, 24, 370, true);
        readonly NumericUpDown usbSize = Theme.Number(374, 25, 90);
        readonly RadioButton eraseDisk = Theme.Radio("Erase the disk", 484, 24, 140, false);
        readonly TextBox hostName = Theme.Input(Left0, 200, 300);
        readonly TextBox userName = Theme.Input(Left0 + 324, 200, 300);
        readonly TextBox password = Theme.Input(Left0, 266, 300, true);
        readonly TextBox repeat = Theme.Input(Left0 + 324, 266, 300, true);
        readonly ComboBox keyboard = Theme.List(Left0, 332, 300);
        readonly ComboBox zone = Theme.List(Left0 + 324, 332, 300);
        readonly Label configError = Theme.Label("", Left0, 386, Content, 48, 10F, false, Theme.Error);
        readonly LinkLabel later;

        readonly Label confirmTitle = Theme.Label("", Left0, 40, Content, 44, 20F, true);
        readonly Label confirmText = Theme.Label("", Left0, 110, Content, 330, 11F);
        readonly Button confirmButton;

        readonly Label workText = Theme.Label("", Left0, 200, Content, 60, 11F);
        readonly ProgressBar workBar = new ProgressBar { Bounds = new Rectangle(Left0, 270, Content, 10), Maximum = 1000 };
        readonly Button cancelButton;

        readonly Label doneTitle = Theme.Label("", Left0, 40, Content, 44, 20F, true);
        readonly Label doneText = Theme.Label("", Left0, 110, Content, 300, 11F);
        readonly Button donePrimary, doneSecondary;

        bool forPc;
        bool configured;
        bool busy;
        bool doneIsRestart;
        SystemDrive systemDrive;
        CancellationTokenSource cancel;
        Action blockedClick;

        public MainForm()
        {
            SuspendLayout();
            AutoScaleDimensions = new SizeF(96F, 96F);
            AutoScaleMode = AutoScaleMode.Dpi;
            ClientSize = new Size(PageWidth, PageHeight);
            Text = "LightyOS Setup";
            using (Stream icon = Assembly.GetExecutingAssembly().GetManifestResourceStream("lightyos.ico"))
                if (icon != null) Icon = new Icon(icon);
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Theme.Background;
            ForeColor = Theme.Text;

            welcome = Page("Welcome to LightyOS",
                Theme.Label("Where do you want to install it?", Left0, 92, Content, 28, 11F, false, Theme.Muted),
                Theme.Card("Install to a USB drive", "Create a drive that installs LightyOS on any PC.", Left0, 150, Content, 116, (s, e) => ShowUsb()),
                Theme.Card("Install on this PC", "Keep Windows and choose between them when the PC starts.", Left0, 286, Content, 116, async (s, e) => await ShowPc()),
                Theme.Label("Nothing changes until you confirm.", Left0, 484, Content, 24, 9F, false, Theme.Muted));

            installed = Page("LightyOS is installed",
                Theme.Label("What do you want to do?", Left0, 92, Content, 28, 11F, false, Theme.Muted),
                Theme.Card("Update LightyOS", "Keep your games, account, Wi-Fi and settings.", Left0, 132, Content, 100, (s, e) => Open(updating)),
                Theme.Card("Uninstall LightyOS", "Delete it and give the space back to Windows.", Left0, 244, Content, 100, (s, e) => Open(removing)),
                Theme.Card("Create a USB drive", "Install LightyOS on another PC.", Left0, 356, Content, 100, (s, e) => ShowUsb()),
                Theme.Label("Nothing changes until you confirm.", Left0, 484, Content, 24, 9F, false, Theme.Muted));

            updating = Page("Update LightyOS",
                Theme.Label("The new version is copied to Windows and LightyOS installs it the next time it starts.\n\n" +
                    "Your games, account, Wi-Fi and settings are kept.\n\nIf this version is already installed, nothing changes.", Left0, 110, Content, 250, 11F),
                Primary("Update", async (s, e) => await RunUpdate()), Back((s, e) => Open(home)));

            removing = Page("Uninstall LightyOS",
                Theme.Label("\u2022  LightyOS and everything saved in it, including its games, will be deleted.\n\n" +
                    "\u2022  The Windows start files are repaired and the start menu is removed.\n\n" +
                    "\u2022  The space goes back to Windows. Your Windows files stay in place.\n\n" +
                    "\u2022  If you have another Linux that starts from the LightyOS menu, you will have to repair its boot loader.\n\n" +
                    "Keep a laptop plugged in.", Left0, 110, Content, 300, 11F),
                Primary("Delete LightyOS", async (s, e) => await RunUninstall()), Back((s, e) => Open(home)));

            blockedAction = Primary("", (s, e) => blockedClick());
            blocked = Page("LightyOS cannot be installed yet", blockedText, blockedAction, Back((s, e) => Open(home)));

            pending = Page("LightyOS is ready to install", pendingText,
                Primary("Restart now", (s, e) => Restart("/r /t 0")),
                Theme.Button("Undo", PageWidth - Left0 - 312, 472, 140, 40, false, async (s, e) => await UndoSetup()));

            var when = new Panel { Bounds = new Rectangle(Left0 - 12, 262, Content, 70) };
            when.Controls.AddRange(new Control[] { usbNow, usbLater });
            usb = Page("Install to a USB drive",
                Theme.Label("USB drive", Left0, 142, 300, 22, 10F, false, Theme.Muted), drives,
                Theme.Button("Refresh", Left0 + 484, 166, 140, 30, false, (s, e) => LoadDrives()),
                Theme.Label("When do you want to configure LightyOS?", Left0, 232, Content, 24, 10F, false, Theme.Muted), when, usbError,
                Primary("Next", (s, e) => UsbNext()), Back((s, e) => Open(home)));

            pcTarget.Controls.AddRange(new Control[] { Theme.Label("Space for LightyOS and your games (GB)", 0, 0, 400, 22, 10F, false, Theme.Muted), pcSize, pcSizeHint });
            usbTarget.Controls.AddRange(new Control[] { Theme.Label("On the PC where you use the USB drive", 0, 0, 400, 22, 10F, false, Theme.Muted), keepSystem, usbSize, eraseDisk });
            eraseDisk.CheckedChanged += (s, e) => usbSize.Enabled = !eraseDisk.Checked;
            usbSize.Minimum = SetupJob.MinimumGb;
            usbSize.Maximum = 8000;
            usbSize.Value = 100;
            later = new LinkLabel
            {
                Text = "I'll configure it when it boots",
                Bounds = new Rectangle(Left0, 482, 230, 22),
                Font = new Font("Segoe UI", 9F),
                LinkColor = Theme.Muted,
                ActiveLinkColor = Theme.Accent,
                LinkBehavior = LinkBehavior.HoverUnderline
            };
            later.LinkClicked += (s, e) => ShowConfirm(false);
            config = Page("Configure LightyOS", pcTarget, usbTarget,
                Theme.Label("Computer name", Left0, 176, 300, 22, 10F, false, Theme.Muted), hostName,
                Theme.Label("User name", Left0 + 324, 176, 300, 22, 10F, false, Theme.Muted), userName,
                Theme.Label("Password", Left0, 242, 300, 22, 10F, false, Theme.Muted), password,
                Theme.Label("Repeat the password", Left0 + 324, 242, 300, 22, 10F, false, Theme.Muted), repeat,
                Theme.Label("Keyboard", Left0, 308, 300, 22, 10F, false, Theme.Muted), keyboard,
                Theme.Label("Time zone", Left0 + 324, 308, 300, 22, 10F, false, Theme.Muted), zone,
                configError, later,
                Theme.Button("Back", PageWidth - Left0 - 272, 472, 100, 40, false, (s, e) => Open(forPc ? home : usb)),
                Primary("Next", (s, e) => ConfigNext()));
            hostName.Text = "lightyos";
            keyboard.Items.AddRange(Locales.Keyboards);
            string layout = Locales.DefaultKeyboard(InputLanguage.CurrentInputLanguage.Culture);
            keyboard.SelectedIndex = Array.FindIndex(Locales.Keyboards, k => k.Value == layout);
            zone.Items.AddRange(Locales.Zones());
            zone.SelectedItem = Locales.DefaultZone(TimeZoneInfo.Local.Id, RegionInfo.CurrentRegion.TwoLetterISORegionName);

            confirmButton = Primary("Continue", async (s, e) => await RunJob());
            confirm = Page(null, confirmTitle, confirmText, confirmButton, Back((s, e) => Open(configured || forPc ? config : usb)));

            cancelButton = Theme.Button("Cancel", PageWidth - Left0 - 160, 472, 160, 40, false, (s, e) => cancel?.Cancel());
            working = Page("Please wait", workText, workBar, cancelButton);

            donePrimary = Primary("", (s, e) => { if (doneIsRestart) Restart("/r /t 0"); else Close(); });
            doneSecondary = Theme.Button("Restart later", PageWidth - Left0 - 332, 472, 160, 40, false, (s, e) => Close());
            done = Page(null, doneTitle, doneText, donePrimary, doneSecondary);

            home = welcome;
            FormClosing += (s, e) => e.Cancel = busy;
            Open(home);
            ResumeLayout(false);
            Shown += async (s, e) => await CheckPending();
        }

        Panel Page(string title, params Control[] controls)
        {
            var page = new Panel { Bounds = new Rectangle(0, 0, PageWidth, PageHeight), Visible = false };
            if (title != null) page.Controls.Add(Theme.Label(title, Left0 - 3, 40, Content, 44, 20F, true));
            page.Controls.AddRange(controls);
            Controls.Add(page);
            pages.Add(page);
            return page;
        }

        static Button Primary(string text, EventHandler click) => Theme.Button(text, PageWidth - Left0 - 160, 472, 160, 40, true, click);

        static Button Back(EventHandler click) => Theme.Button("Back", Left0, 472, 100, 40, false, click);

        void Open(Panel page)
        {
            foreach (Panel other in pages) other.Visible = other == page;
        }

        void Restart(string arguments)
        {
            Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "shutdown.exe"), arguments) { UseShellExecute = false, CreateNoWindow = true });
            Close();
        }

        void Block(string text, string action = null, Action click = null)
        {
            blockedText.Text = text;
            blockedAction.Visible = action != null;
            blockedAction.Text = action ?? "";
            blockedClick = click;
            Open(blocked);
        }

        static bool IsExpected(Exception e)
        {
            return e is SetupException || e is Win32Exception || e is IOException || e is UnauthorizedAccessException || e is ManagementException || e is WebException;
        }

        async Task CheckPending()
        {
            try
            {
                bool staging = false, found = false;
                if (!await Busy("Checking this PC", () => Task.Run(() =>
                {
                    staging = Storage.HasStaging;
                    if (!staging) found = Installed.Find().Count > 0;
                }))) return;
                if (found) home = installed;
                Open(staging ? pending : home);
            }
            catch (Exception e) when (IsExpected(e))
            {
                Open(home);
            }
        }

        async Task RunUpdate()
        {
            busy = true;
            cancelButton.Visible = true;
            Report("Starting", -1);
            Open(working);
            using (cancel = new CancellationTokenSource())
            {
                CancellationToken token = cancel.Token;
                Action noReturn = () => Invoke((Action)(() => cancelButton.Visible = false));
                try
                {
                    await Task.Run(() => Installed.PrepareUpdate(ReportSafe, token, noReturn));
                    Finish("The update is ready", "Restart the PC and start LightyOS. It installs the update by itself and keeps your games and settings.\n\n" +
                        "When it has finished you can delete the folder \"LightyOS Update\" on the Windows drive.", true);
                }
                catch (Exception e) when (token.IsCancellationRequested && (e is OperationCanceledException || e is WebException || e is IOException))
                {
                    Open(updating);
                }
                catch (Exception e) when (IsExpected(e))
                {
                    Block(e.Message);
                }
                finally
                {
                    busy = false;
                }
            }
            cancel = null;
        }

        async Task RunUninstall()
        {
            if (!await Busy("Uninstalling LightyOS", () => Task.Run(() => Installed.Uninstall(ReportSafe)))) return;
            home = welcome;
            Finish("LightyOS was uninstalled", "Windows starts directly again and has its space back.", false);
        }

        async Task<bool> Busy(string text, Func<Task> work)
        {
            busy = true;
            cancelButton.Visible = false;
            Report(text, -1);
            Open(working);
            try
            {
                await work();
                return true;
            }
            catch (Exception e) when (IsExpected(e))
            {
                Block(e.Message);
                return false;
            }
            finally
            {
                busy = false;
            }
        }

        async Task UndoSetup()
        {
            if (await Busy("Undoing the changes", () => Task.Run(() => SetupJob.Undo())))
                Finish("The changes were undone", "The space was given back to Windows.", false);
        }

        void ShowUsb()
        {
            forPc = false;
            LoadDrives();
            Open(usb);
        }

        void LoadDrives()
        {
            usbError.Text = "";
            drives.Items.Clear();
            try
            {
                foreach (UsbDrive drive in Storage.UsbDrives()) drives.Items.Add(drive);
            }
            catch (Exception e) when (IsExpected(e))
            {
                usbError.Text = e.Message;
                return;
            }
            if (drives.Items.Count > 0) drives.SelectedIndex = 0;
            else usbError.Text = "No USB drive was found. Connect one and choose Refresh.";
        }

        void UsbNext()
        {
            if (drives.SelectedItem == null)
            {
                usbError.Text = "Select a USB drive.";
                return;
            }
            if (usbNow.Checked) ShowConfig();
            else ShowConfirm(false);
        }

        async Task ShowPc()
        {
            forPc = true;
            string problem = null;
            bool secureBoot = false;
            bool ok = await Busy("Checking this PC", () => Task.Run(() =>
            {
                problem = SetupJob.CheckComputer(out secureBoot);
                if (problem != null) return;
                systemDrive = Storage.FindSystemDrive();
                problem = SetupJob.CheckDisk(systemDrive);
            }));
            if (!ok) return;
            if (problem != null)
            {
                if (secureBoot) Block(problem, "Open firmware", () => Restart("/r /fw /t 0"));
                else Block(problem);
                return;
            }
            int maximum = SetupJob.MaximumGb(systemDrive);
            if (maximum < SetupJob.MinimumGb) Block("Windows can only free " + Math.Max(0, maximum) + " GB on drive " + systemDrive.Letter + ":. LightyOS needs at least " + SetupJob.MinimumGb + " GB.\n\nFree up space on the drive and try again.");
            else
            {
                pcSize.Minimum = SetupJob.MinimumGb;
                pcSize.Maximum = maximum;
                pcSize.Value = Math.Max(SetupJob.MinimumGb, Math.Min(maximum, Math.Max(64, maximum / 2)));
                pcSizeHint.Text = "Up to " + maximum + " GB. It is taken from drive " + systemDrive.Letter + ":";
                ShowConfig();
            }
        }

        void ShowConfig()
        {
            configError.Text = "";
            pcTarget.Visible = forPc;
            usbTarget.Visible = !forPc;
            later.Visible = forPc;
            Open(config);
        }

        void ConfigNext()
        {
            string error = Answers.CheckHostName(hostName.Text) ?? Answers.CheckUserName(userName.Text);
            if (error == null && password.Text.Length == 0) error = "Enter a password.";
            if (error == null && password.Text != repeat.Text) error = "The passwords do not match.";
            configError.Text = error ?? "";
            if (error == null) ShowConfirm(true);
        }

        void ShowConfirm(bool isConfigured)
        {
            configured = isConfigured;
            if (forPc)
            {
                confirmTitle.Text = "Install on this PC";
                confirmText.Text =
                    "\u2022  Drive " + systemDrive.Letter + ": will give " + pcSize.Value + " GB to LightyOS. Windows and your files stay in place.\n\n" +
                    "\u2022  Fast Startup will be turned off in Windows.\n\n" +
                    "\u2022  The PC will restart and " + (configured ? "install LightyOS by itself." : "ask you how to configure LightyOS.") + "\n\n" +
                    "\u2022  When it finishes, a menu will let you choose LightyOS or Windows.\n\n" +
                    (systemDrive.IsRaid ? "\u2022  This disk uses RAID or Intel RST. If LightyOS cannot see it, the PC will go back to Windows after a restart.\n\n" : "") +
                    "Back up your important files before you continue, and keep a laptop plugged in.";
                confirmButton.Text = "Continue";
            }
            else
            {
                var drive = (UsbDrive)drives.SelectedItem;
                confirmTitle.Text = "Erase the USB drive?";
                confirmText.Text =
                    "Everything on this drive will be deleted:\n\n" + drive + "\n\n" +
                    (!configured ? "LightyOS will ask how to configure it when you start a PC from the drive." :
                        eraseDisk.Checked ? "The PC where you use it will be erased. If its disk is not empty, LightyOS asks once before erasing it." :
                        "The PC where you use it will keep its system and give " + usbSize.Value + " GB to LightyOS.");
                confirmButton.Text = "Erase and create";
            }
            Open(confirm);
        }

        Answers Collect()
        {
            var answers = new Answers { Target = forPc ? "pc" : "usb", Automatic = configured };
            if (!configured) return answers;
            answers.Mode = eraseDisk.Checked ? "erase" : "alongside";
            answers.SizeGb = (int)usbSize.Value;
            answers.HostName = hostName.Text;
            answers.UserName = userName.Text;
            answers.PasswordHash = Sha512Crypt.Hash(password.Text);
            answers.Keymap = ((Choice)keyboard.SelectedItem).Value;
            answers.TimeZone = (string)zone.SelectedItem;
            return answers;
        }

        async Task RunJob()
        {
            Answers answers = Collect();
            var drive = drives.SelectedItem as UsbDrive;
            int size = (int)pcSize.Value;
            busy = true;
            cancelButton.Visible = true;
            Report("Starting", -1);
            Open(working);
            using (cancel = new CancellationTokenSource())
            {
                CancellationToken token = cancel.Token;
                Action noReturn = () => Invoke((Action)(() => cancelButton.Visible = false));
                try
                {
                    await Task.Run(() =>
                    {
                        if (forPc) SetupJob.PrepareComputer(size, answers, ReportSafe, token, noReturn);
                        else SetupJob.WriteUsb(drive, configured ? answers : null, ReportSafe, token, noReturn);
                    });
                    password.Clear();
                    repeat.Clear();
                    if (forPc)
                        Finish("Ready to install", "The PC will restart to install LightyOS" + (configured ? ". You don't need to do anything else." : ", and it will ask you how to configure it.") +
                            "\n\nSave your work first. If you restart later, the installation starts the next time the PC restarts.", true);
                    else
                        Finish("The USB drive is ready", "Connect it to the PC where you want LightyOS and choose it in the boot menu (usually F12, F11, F8 or Esc when the PC starts).\n\n" +
                            "Secure Boot must be turned off on that PC.", false);
                }
                catch (Exception e) when (token.IsCancellationRequested && (e is OperationCanceledException || e is WebException || e is IOException))
                {
                    Open(confirm);
                }
                catch (Exception e) when (IsExpected(e))
                {
                    Block(e.Message);
                }
                finally
                {
                    busy = false;
                }
            }
            cancel = null;
        }

        void Finish(string title, string text, bool restart)
        {
            doneTitle.Text = title;
            doneText.Text = text;
            doneIsRestart = restart;
            donePrimary.Text = restart ? "Restart now" : "Close";
            doneSecondary.Visible = restart;
            Open(done);
        }

        int lastReport;

        void ReportSafe(string text, double fraction)
        {
            int now = Environment.TickCount;
            if (fraction >= 0 && fraction < 1 && unchecked(now - lastReport) < 80) return;
            lastReport = now;
            BeginInvoke((Action)(() => Report(text, fraction)));
        }

        void Report(string text, double fraction)
        {
            workText.Text = text;
            workBar.Style = fraction < 0 ? ProgressBarStyle.Marquee : ProgressBarStyle.Continuous;
            if (fraction >= 0) workBar.Value = Math.Min(1000, (int)(fraction * 1000));
        }
    }
}
