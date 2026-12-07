using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace AppVolumeBoosterNs
{
    // Drives the real MainForm (via reflection): first its app list, then the stop/start
    // race, the slider's zones, then the tray, the remembered level, the automatic boost, the keyboard shortcuts,
    // the X-to-tray option and the Start-with-Windows shortcut - with real engines on private
    // near-silent player processes, never on any real app.
    // Arguments: <report file> <player pid> [<second player pid>]. The second player is
    // KILLED in step 7 to check the status line after a self-stop; the first is left alone.
    internal static class UiTest
    {
        static readonly BindingFlags NP = BindingFlags.NonPublic | BindingFlags.Instance;
        [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
        static StringBuilder log = new StringBuilder();
        static bool anyFail;
        static void Check(bool c, string what) { log.AppendLine((c ? "    PASS  " : "    FAIL  ") + what); if (!c) anyFail = true; }
        static object F(MainForm f, string n) { return typeof(MainForm).GetField(n, NP).GetValue(f); }
        static void SetF(MainForm f, string n, object v) { typeof(MainForm).GetField(n, NP).SetValue(f, v); }
        static void Toggle(MainForm f) { typeof(MainForm).GetMethod("ToggleBoost", NP).Invoke(f, null); }
        static void Pump() { for (int i = 0; i < 30; i++) { Application.DoEvents(); Thread.Sleep(10); } }
        // the start runs off the UI thread now: pump until the window has heard back
        static void WaitStart(MainForm f)
        {
            for (int i = 0; i < 1500; i++)
            {
                Application.DoEvents();
                if (!(bool)F(f, "starting")) return;
                Thread.Sleep(10);
            }
        }
        static void FireStopped(BoostEngine e)
        {
            EventHandler h = (EventHandler)typeof(BoostEngine).GetField("StoppedEvent", NP).GetValue(e);
            if (h != null) h(e, EventArgs.Empty);
        }
        // the list as the window would have filled it: one checked entry for that player
        static void ListOnly(MainForm f, uint pid, string label)
        {
            CheckedListBox list = (CheckedListBox)F(f, "list");
            List<uint> listPids = (List<uint>)F(f, "listPids");
            List<string> listNames = (List<string>)F(f, "listNames");
            list.Items.Clear(); listPids.Clear(); listNames.Clear();
            list.Items.Add(label); listPids.Add(pid); listNames.Add(Process.GetProcessById((int)pid).ProcessName);
            list.SetItemChecked(0, true);
        }

        // a view of sound of every size up to that share of full scale (LevelTest.cs has the arithmetic)
        static LevelView Sound(double quietPeak, double loudPeak)
        {
            LevelTally t = new LevelTally();
            float[] packet = new float[960];
            int at = 0;
            for (int p = 0; p < 300; p++)
            {
                double peak = (p % 10 == 9) ? loudPeak : quietPeak;   // a tenth of the time loud
                for (int i = 0; i < packet.Length; i++, at++)
                {
                    double phase = (at % 1994) / 1994.0;
                    packet[i] = (float)((phase < 0.5 ? 4 * phase - 1 : 3 - 4 * phase) * peak * BoostEngine.DUCK);
                }
                t.Add(packet, packet.Length);
            }
            LevelView v = new LevelView();
            t.AddTo(v);
            return v;
        }

        // a view made by hand: so many samples in each of two size classes, the rest of a million quiet
        static LevelView Made(int k1, long n1, int k2, long n2)
        {
            LevelView v = new LevelView();
            v.Counts[k1] += n1;
            v.Counts[k2] += n2;
            v.Quiet = 1000000 - n1 - n2;
            return v;
        }

        static AppEntry Row(string name, bool playing)
        {
            AppEntry e = new AppEntry();
            e.Name = name; e.Title = name; e.Playing = playing;
            return e;
        }

        [STAThread]
        public static int Main(string[] a)
        {
            Native.MarkAlive();   // as Program.Main does: this process holds boosts too
            uint player = uint.Parse(a[1]);
            uint player2 = a.Length > 2 ? uint.Parse(a[2]) : 0;
            MainForm f = new MainForm();
            // shown, in step 9, far off the screen
            f.StartPosition = FormStartPosition.Manual;
            f.Location = new System.Drawing.Point(-4000, -4000);
            IntPtr h = f.Handle;
            Label status = (Label)F(f, "status");
            ListOnly(f, player, "player");
            BoostEngine leftover = null;
            try
            {
                log.AppendLine("  -- 0. the app list: what a row says, and what happens to a check when the list is refreshed --");
                MethodInfo fill = typeof(MainForm).GetMethod("FillSessions", NP);      // the Refresh button
                MethodInfo refresh = typeof(MainForm).GetMethod("RefreshList", NP);    // (true) = the window's own periodic refresh
                CheckedListBox rows = (CheckedListBox)F(f, "list");
                List<uint> rowPids = (List<uint>)F(f, "listPids");
                List<string> rowNames = (List<string>)F(f, "listNames");
                fill.Invoke(f, null);
                int at = rowPids.IndexOf(player);
                Check(at >= 0, "the player is in the list");
                if (at >= 0)
                {
                    AppEntry row = rows.Items[at] as AppEntry;
                    Check(row != null && row.Title == "Windows PowerShell" && row.Picture != null,
                        "under the name and icon Windows shows for it: \"" + (row == null ? "?" : row.Title) + "\" (the list used to say \"powershell (pid ...)\")");
                    Check(row != null && row.ToString().StartsWith("powershell  (pid " + player), "its plain-text form still names the process and the pid");
                    rows.SetItemChecked(at, true);
                    // another app starting or stopping its sound changes the list for real, so this gets three tries
                    bool leftAlone = false;
                    for (int i = 0; i < 3 && !leftAlone; i++)
                    {
                        at = rowPids.IndexOf(player);
                        object before = at >= 0 ? rows.Items[at] : null;
                        refresh.Invoke(f, new object[] { true });
                        at = rowPids.IndexOf(player);
                        leftAlone = at >= 0 && object.ReferenceEquals(rows.Items[at], before);
                    }
                    at = rowPids.IndexOf(player);
                    Check(leftAlone, "the periodic refresh leaves a list alone that has not changed");
                    Check(at >= 0 && rows.GetItemChecked(at), "and the check is still there");
                    fill.Invoke(f, null);
                    at = rowPids.IndexOf(player);
                    Check(at >= 0 && rows.GetItemChecked(at), "a rebuilt list (the Refresh button) keeps the check on the same app");
                    // the checked app "restarts": its old process id is gone, its name is back under a new one
                    if (at >= 0) rowPids[at] = 3999999996;
                    fill.Invoke(f, null);
                    int byName = 0;
                    for (int i = 0; i < rows.Items.Count; i++)
                        if (rows.GetItemChecked(i) && rowNames[i] == "powershell") byName++;
                    Check(byName == 1, "when the checked app comes back as a new process, the check goes to a row of the same name (" + byName + " checked)");
                }
                // "Auto-refresh": off, the list only changes on Refresh; on, a second or two
                // brings a missing app back. (The box is set from code here, which saves nothing:
                // only a click of the user's writes the setting.)
                CheckBox auto = (CheckBox)F(f, "chkAuto");
                MethodInfo tick = typeof(MainForm).GetMethod("OnTick", NP);
                bool autoWas = auto.Checked;
                auto.Checked = false;
                rows.Items.Clear(); rowPids.Clear(); rowNames.Clear();
                for (int i = 0; i < 6; i++) tick.Invoke(f, null);
                Check(rows.Items.Count == 0, "with Auto-refresh off, the list is left as it is (" + rows.Items.Count + " rows after 6 ticks)");
                auto.Checked = true;
                for (int i = 0; i < 4 && rowPids.IndexOf(player) < 0; i++) tick.Invoke(f, null);
                Check(rowPids.IndexOf(player) >= 0, "with it on, the player is back in the list within a few ticks");
                auto.Checked = autoWas;
                string ready = status.Text;
                Check(ready.IndexOf("press Start boost") >= 0, "the window says what to do next (" + ready + ")");
                ListOnly(f, player, "player");   // from here on, exactly one known row

                log.AppendLine("  -- 1. start a real boost on the private player --");
                Toggle(f);
                WaitStart(f);
                BoostEngine A = (BoostEngine)F(f, "engine");
                Check(A != null && !A.Stopped, "engine A is running (" + status.Text + ")");

                log.AppendLine("  -- 2. A stops itself (as on 'target closed'); its notification is still queued --");
                A.Stop(true);

                log.AppendLine("  -- 3. user clicks the button, which still reads 'Stop boost' --");
                Toggle(f);
                object afterClick = F(f, "engine");
                Check(afterClick == null, "the click was a STOP - no new boost was started");
                if (afterClick != null) leftover = (BoostEngine)afterClick;

                log.AppendLine("  -- 4. user immediately starts again; engine C takes over --");
                ListOnly(f, player, "player");   // the stop refreshed the list; check the player again
                if (afterClick == null) { Toggle(f); WaitStart(f); }
                BoostEngine C = (BoostEngine)F(f, "engine");
                Check(C != null && !C.Stopped && !object.ReferenceEquals(C, A), "engine C is running");

                log.AppendLine("  -- 5. A's stale notification finally arrives --");
                FireStopped(A);
                Pump();
                Check(object.ReferenceEquals(F(f, "engine"), C), "C is still the current engine (not orphaned)");
                leftover = C;

                log.AppendLine("  -- 6. stop C normally --");
                Toggle(f);
                Check(F(f, "engine") == null && C.Stopped, "C stopped from the UI");
                leftover = null;

                log.AppendLine("  -- 6a. the slider's zones: what the boosted app's own sound makes of a boost --");
                DarkSlider gs = (DarkSlider)F(f, "slider");
                Label hint = (Label)F(f, "boostHint");
                System.Windows.Forms.Timer uiTimer = (System.Windows.Forms.Timer)F(f, "uiTimer");
                gs.Value = 150;
                Check(hint.Text == "1.5 times the normal volume." && gs.CleanTo == 0 && gs.RoughFrom == 0, "with no boost running the line says what the number means, and the slider has no zones (" + hint.Text + ")");
                ListOnly(f, player, "player");
                Toggle(f);
                WaitStart(f);
                BoostEngine G = (BoostEngine)F(f, "engine");
                leftover = G;
                // Real sound through the real capture. The faint tone can only ever be "clean", so what
                // is asserted first is that it was heard at all - a dead tally would look the same.
                LevelView heard = null;
                for (int i = 0; i < 500 && G != null && (heard == null || !heard.Enough); i++) { Application.DoEvents(); Thread.Sleep(10); heard = G.Levels(); }
                Check(heard != null && heard.Enough && heard.Quiet > 0, "the capture's tally hears the player (" + (heard == null ? 0 : heard.Total) + " samples of sound in it)");
                uiTimer.Stop();   // from here on the test does the ticking, so that no view is swapped under an assert
                typeof(MainForm).GetMethod("OnTick", NP).Invoke(f, null);
                Check(hint.Text == "1.5 times the normal volume. This sound stays clean at any setting." && gs.CleanTo == 0 && gs.RoughFrom == 0,
                    "and the window says what that means: no boost rounds the tone off (" + hint.Text + ")");
                // The other states cannot come from the tone: views of the test's own making, of a
                // "quiet film with loud moments" and of sound that is at full level already.
                LevelView film = Sound(0.05, 0.8);
                int clean = film.PercentFor(LevelView.SomeShare), rough = film.PercentFor(LevelView.MuchShare);
                string upTo = "clean up to about " + (clean / 10 * 10) + "%";
                f.ShowLevels(film);
                Check(clean >= 115 && rough > clean + 40 && rough < 480 && gs.CleanTo == clean && gs.RoughFrom == rough, "a view with two zones: the slider gets them where the view puts them (" + clean + "% and " + rough + "%)");
                gs.Value = (clean / 5 - 1) * 5;
                string times = (gs.Value / 100.0).ToString("0.##", System.Globalization.CultureInfo.InvariantCulture) + " times the normal volume. ";
                Check(gs.Value > 100 && gs.Value < clean && hint.Text == times + "C" + upTo.Substring(1) + " for this sound." && hint.ForeColor == Theme.Muted, "below them, at " + gs.Value + "%, the line says how far the sound stays clean (" + hint.Text + ")");
                gs.Value = (clean / 5 + 2) * 5;
                Check(gs.Value < rough && hint.Text == "The loudest moments are being rounded off - " + upTo + "." && hint.ForeColor == Theme.Warn, "in the first zone, at " + gs.Value + "%: the loudest moments are rounded off, in amber (" + hint.Text + ")");
                gs.Value = (rough / 5 + 2) * 5;
                Check(hint.Text == "Loud passages are being squashed - " + upTo + "." && hint.ForeColor == Theme.Hot, "in the second, at " + gs.Value + "%: loud passages are squashed, in red (" + hint.Text + ")");
                TrayPopup gp = new TrayPopup(f);
                SetF(f, "popup", gp);
                typeof(MainForm).GetMethod("SyncTray", NP).Invoke(f, null);
                Check(gp.What.Text == hint.Text && gp.Slider.CleanTo == clean && gp.Slider.RoughFrom == rough, "the tray panel says the same and has the same zones");
                gs.Value = 150;
                f.ShowLevels(Sound(1.0, 1.0));
                Check(gs.CleanTo == 100 && gs.RoughFrom >= 100 && gs.RoughFrom <= 102 && hint.Text == "Loud passages are being squashed - this sound is at full level already." && hint.ForeColor == Theme.Hot, "sound at full level already: the whole scale is in the zones, and the line names no boost that would be clean (" + hint.Text + ")");
                gs.Value = 100;
                Check(hint.Text == "100% is the normal volume - no boost." && hint.ForeColor == Theme.Muted && gp.What.Text == "The slider changes the boost at once.", "at 100% neither the line nor the tray panel says anything about the sound - there is no boost (the panel: " + gp.What.Text + ")");
                // a clean stretch that ends within a tenth above "no boost" is none worth naming
                LevelView nearly = Sound(0.05, 0.952);
                int nearlyClean = nearly.PercentFor(LevelView.SomeShare);
                f.ShowLevels(nearly);
                gs.Value = 105;
                Check(nearlyClean > 100 && nearlyClean < 110 && gs.CleanTo == 100 && hint.Text == "Already at full level: any boost rounds off its loudest moments." && hint.ForeColor == Theme.Warn,
                    "a sound whose loudest moments are rounded off from " + nearlyClean + "% on: the zone begins where the scale does, and at 105% the line is one sentence that agrees with it (" + hint.Text + ")");
                // The same sound a second later: starts that moved by less than the tally can tell
                // apart stay where they are, and a start that moved further takes the other one along -
                // both come from one view or neither does. The views are made by hand.
                double knee100 = Native.Knee * BoostEngine.DUCK * 100.0;
                int kc = LevelTally.ClassOf((float)(knee100 / 230)), kr = LevelTally.ClassOf((float)(knee100 / 400));
                LevelView s1 = Made(kc, 5000, kr, 100000), s2 = Made(kc, 10000, kr, 100000), s3 = Made(kc - 3, 5000, kr, 60000);
                f.ShowLevels(s1);
                int c1 = gs.CleanTo, r1 = gs.RoughFrom;
                int c2 = s2.PercentFor(LevelView.SomeShare);
                f.ShowLevels(s2);
                Check(c1 == s1.PercentFor(LevelView.SomeShare) && c2 != c1 && Math.Abs(c2 - c1) * 100 <= c1 * 3 && gs.CleanTo == c1 && gs.RoughFrom == r1,
                    "a view whose zones begin within 3% of where they are leaves them there (" + c1 + "% stays, the new view said " + c2 + "%)");
                int c3 = s3.PercentFor(LevelView.SomeShare), r3 = s3.PercentFor(LevelView.MuchShare);
                f.ShowLevels(s3);
                Check(Math.Abs(c3 - c1) * 100 > c1 * 3 && r3 != r1 && Math.Abs(r3 - r1) * 100 <= r1 * 3 && gs.CleanTo == c3 && gs.RoughFrom == r3,
                    "when one start has moved further, both are taken from the new view (" + c3 + "% and " + r3 + "%; the second alone had moved from " + r1 + "% only)");
                // a zone that would begin at the very end of the scale is none
                int ke = LevelTally.ClassOf((float)(knee100 / 500.4));
                LevelView atEnd = null;
                for (long n = 5000; n <= 400000 && atEnd == null; n += 25) { LevelView t = Made(ke, n, 0, 0); if (t.PercentFor(LevelView.SomeShare) == 500) atEnd = t; }
                gs.Value = 150;
                if (atEnd != null) f.ShowLevels(atEnd);
                Check(atEnd != null && gs.CleanTo == 0 && gs.RoughFrom == 0 && hint.Text == "1.5 times the normal volume. This sound stays clean at any setting.",
                    "a first zone that would begin at exactly 500%, the end of the scale, is none: no zone, and the line does not speak of \"about 500%\" (" + hint.Text + ")");
                SetF(f, "popup", null);
                gp.Dispose();
                gs.Value = 150;
                f.ShowLevels(film);
                Toggle(f);   // Stop
                leftover = null;
                Check(F(f, "levels") == null && gs.CleanTo == 0 && gs.RoughFrom == 0 && hint.Text == "1.5 times the normal volume." && hint.ForeColor == Theme.Muted, "when the boost ends, what was known about its sound goes with it (" + hint.Text + ")");
                if (player2 != 0)
                {
                    // two apps at once: what goes out is their sum, and neither capture can vouch for that
                    CheckedListBox both = (CheckedListBox)F(f, "list");
                    List<uint> bothPids = (List<uint>)F(f, "listPids");
                    List<string> bothNames = (List<string>)F(f, "listNames");
                    ListOnly(f, player, "player");
                    both.Items.Add("player2"); bothPids.Add(player2); bothNames.Add(Process.GetProcessById((int)player2).ProcessName);
                    both.SetItemChecked(1, true);
                    Toggle(f);
                    WaitStart(f);
                    BoostEngine G2 = (BoostEngine)F(f, "engine");
                    leftover = G2;
                    for (int i = 0; i < 150; i++) { Application.DoEvents(); Thread.Sleep(10); }
                    typeof(MainForm).GetMethod("OnTick", NP).Invoke(f, null);
                    Check(G2 != null && !G2.Stopped && G2.Levels() == null && gs.CleanTo == 0 && hint.Text == "1.5 times the normal volume.", "with two apps boosted at once there are no zones and no claim (" + hint.Text + ")");
                    Toggle(f);
                    leftover = null;
                }
                uiTimer.Start();
                ListOnly(f, player, "player");

                if (player2 != 0)
                {
                    log.AppendLine("  -- 7. boost the second player, then kill it: the status line must say why the boost ended --");
                    ListOnly(f, player2, "player2");
                    Toggle(f);
                    WaitStart(f);
                    BoostEngine D = (BoostEngine)F(f, "engine");
                    Check(D != null && !D.Stopped, "engine D is running on the second player");
                    leftover = D;
                    try { Process.GetProcessById((int)player2).Kill(); } catch { }
                    for (int i = 0; i < 800 && F(f, "engine") != null; i++) { Application.DoEvents(); Thread.Sleep(10); }
                    Pump();
                    Check(F(f, "engine") == null, "the engine stopped itself after its target was killed");
                    Check(status.Text.StartsWith("Stopped: the app was closed"), "the status keeps the reason, in plain words (" + status.Text + ")");
                    leftover = null;

                    log.AppendLine("  -- 8. the list still shows that dead player checked (a stale entry): Start must refuse it --");
                    CheckedListBox list = (CheckedListBox)F(f, "list");
                    List<uint> listPids = (List<uint>)F(f, "listPids");
                    List<string> listNames = (List<string>)F(f, "listNames");
                    list.Items.Clear(); listPids.Clear(); listNames.Clear();
                    list.Items.Add("player2"); listPids.Add(player2); listNames.Add("powershell"); list.SetItemChecked(0, true);
                    Toggle(f);
                    WaitStart(f);
                    Check(F(f, "engine") == null, "no boost was started on a process that is gone");
                    Check(status.Text.IndexOf("has closed or restarted") >= 0, "and the window says so (" + status.Text + ")");
                }

                log.AppendLine("  -- 9. the tray: what Start there takes, minimising into it, Start/Stop and the slider in its panel --");
                // no "still running" notice on the screen during a test (the rig puts settings.txt back)
                Settings.TrayHintShown = true;
                // the choice when nothing is checked - on made-up rows, nothing is boosted here
                string why;
                AppEntry aimp = Row("AIMP", true), thorQuiet = Row("thorium", false), thorPlaying = Row("thorium", true), ps = Row("powershell", true);
                List<int> pick = MainForm.TrayPick(new List<AppEntry> { aimp, thorQuiet, ps }, new string[] { "thorium" }, out why);
                Check(pick.Count == 1 && pick[0] == 1 && why == "boosted last time", "the app of the last boost is taken, also while it is quiet");
                pick = MainForm.TrayPick(new List<AppEntry> { aimp, thorQuiet, thorPlaying }, new string[] { "Thorium" }, out why);
                Check(pick.Count == 1 && pick[0] == 2, "of two rows of that app, the one that is playing");
                pick = MainForm.TrayPick(new List<AppEntry> { aimp, thorQuiet, ps }, new string[0], out why);
                Check(pick.Count == 1 && pick[0] == 0 && why == "playing now", "with no last boost, the first app that is playing - and only that one");
                pick = MainForm.TrayPick(new List<AppEntry> { thorQuiet, ps }, new string[] { "gone" }, out why);
                Check(pick.Count == 1 && pick[0] == 1, "a last app that is not running falls back to the one playing");
                pick = MainForm.TrayPick(new List<AppEntry> { thorQuiet }, new string[] { "gone" }, out why);
                Check(pick.Count == 0, "nothing playing and nothing remembered: nothing is taken");

                // minimised, the window goes to the tray (it is shown far off the screen)
                NotifyIcon tray = (NotifyIcon)F(f, "tray");
                f.Show();
                Pump();
                f.WindowState = FormWindowState.Minimized;
                Pump();
                Check(!f.Visible && tray.Visible, "minimised, the window leaves the taskbar and its icon is in the tray");
                f.RestoreFromTray();
                Pump();
                Check(f.Visible && f.WindowState == FormWindowState.Normal && !tray.Visible, "a click on the icon brings it back, and the icon goes");

                // Start in the panel, with the player checked in the window. The checks are looked
                // at BEFORE anything starts: a Start from the tray must never reach a real app.
                ListOnly(f, player, "player");
                TrayPopup pop = new TrayPopup(f);
                SetF(f, "popup", pop);
                bool prepared = (bool)typeof(MainForm).GetMethod("PrepareTrayBoost", NP).Invoke(f, null);
                List<uint> chosen = (List<uint>)typeof(MainForm).GetMethod("CheckedPids", NP).Invoke(f, null);
                bool onlyPlayer = prepared && chosen.Count == 1 && chosen[0] == player;
                typeof(MainForm).GetMethod("SyncTray", NP).Invoke(f, null);   // as a right-click on the icon does
                Check(onlyPlayer, "with the player checked in the window, the tray takes that - and only that (" + chosen.Count + " checked)");
                Check(pop.What.Text.IndexOf("as chosen in the window") >= 0, "and the panel says so (" + pop.What.Text + ")");
                if (onlyPlayer)
                {
                    Toggle(f);
                    WaitStart(f);
                    BoostEngine T = (BoostEngine)F(f, "engine");
                    leftover = T;
                    Check(T != null && !T.Stopped, "Start boosts it");
                    Check(pop.Go.Text == "Stop boost" && pop.Go.Enabled, "the panel's button now reads Stop boost");
                    string[] last = Settings.LastApps;
                    Check(last.Length == 1 && last[0] == "powershell", "the app is remembered as the last boost (" + string.Join("|", last) + ")");
                    pop.Slider.Value = 200;
                    DarkSlider main = (DarkSlider)F(f, "slider");
                    Check(main.Value == 200 && T != null && T.BoostPercent == 200, "the panel's slider changes the running boost (" + (T == null ? 0 : T.BoostPercent) + "%)");
                    main.Value = 150;
                    Check(pop.Slider.Value == 150, "and follows the window's slider");
                    f.TrayToggle();
                    Check(F(f, "engine") == null && T != null && T.Stopped, "Stop in the panel stops it");
                    Check(pop.Go.Text == "Start boost", "and the button reads Start boost again");
                    leftover = null;
                }

                log.AppendLine("  -- 10. the exe started again while the window is in the tray: that window comes back --");
                // as Program.Main does it, under a name of this test's own (never the real one)
                string name = "AppVolumeBooster.Test." + Process.GetCurrentProcess().Id;
                Check(SingleWindow.Claim(name), "the first start claims the window");
                SingleWindow.Listen(name, delegate { try { f.BeginInvoke((MethodInvoker)delegate { f.RestoreFromTray(); }); } catch { } });
                f.ToTray();
                Pump();
                Check(!f.Visible && tray.Visible, "the window is in the tray");
                Check(!SingleWindow.Claim(name), "a second start finds it, asks it to show itself, and opens nothing of its own");
                for (int i = 0; i < 300 && !f.Visible; i++) { Application.DoEvents(); Thread.Sleep(10); }
                Check(f.Visible && f.WindowState == FormWindowState.Normal && !tray.Visible, "and the window is back, out of the tray");
                f.Hide();

                log.AppendLine("  -- 11. the level an app was last boosted at --");
                DarkSlider slider = (DarkSlider)F(f, "slider");
                Settings.SetLevel("powershell", 220);   // the rig puts settings.txt back afterwards
                slider.Value = 150;
                ListOnly(f, player, "player");          // checks the player: the slider follows
                Pump();
                Check(slider.Value == 220, "checking an app sets the slider to the level it was boosted at last (" + slider.Value + "%)");
                slider.Value = 170;
                Toggle(f);
                WaitStart(f);
                BoostEngine L = (BoostEngine)F(f, "engine");
                leftover = L;
                Check(L != null && !L.Stopped && Settings.LevelOf("powershell") == 170, "a boost that starts saves the slider for its app (" + Settings.LevelOf("powershell") + "%)");
                slider.Value = 190;
                tick.Invoke(f, null);
                Check(Settings.LevelOf("powershell") == 190, "and the slider moved during the boost is saved on the next tick (" + Settings.LevelOf("powershell") + "%)");
                Toggle(f);
                leftover = null;
                slider.Value = 150;

                log.AppendLine("  -- 12. the automatic boost: it starts when the app plays, not again after Stop until the app was quiet --");
                SetF(f, "autoNames", new string[] { "powershell" });
                SetF(f, "autoHold", false);
                Check(F(f, "engine") == null, "nothing is boosted");
                for (int i = 0; i < 3 && F(f, "engine") == null; i++) tick.Invoke(f, null);
                WaitStart(f);
                BoostEngine A2 = (BoostEngine)F(f, "engine");
                leftover = A2;
                Check(A2 != null && !A2.Stopped && (bool)F(f, "autoStarted"), "the playing player starts a boost by itself");
                Check(status.Text.StartsWith("Boosting") && ((Label)F(f, "detail")).Text.StartsWith("Started by itself"), "and the window says it started by itself (" + ((Label)F(f, "detail")).Text + ")");
                Toggle(f);   // Stop, by hand
                leftover = null;
                Check((bool)F(f, "autoHold"), "a Stop by hand holds the automatic boost");
                for (int i = 0; i < 6; i++) tick.Invoke(f, null);
                WaitStart(f);
                Check(F(f, "engine") == null, "... so the still-playing app is NOT boosted again (6 ticks)");
                SetF(f, "autoHold", false);   // as the app going quiet does
                for (int i = 0; i < 3 && F(f, "engine") == null; i++) tick.Invoke(f, null);
                WaitStart(f);
                BoostEngine A3 = (BoostEngine)F(f, "engine");
                leftover = A3;
                Check(A3 != null && !A3.Stopped, "once the hold is gone (the app was quiet), its sound starts the boost again");
                Toggle(f);
                leftover = null;
                SetF(f, "autoNames", new string[0]);
                SetF(f, "autoHold", false);
                SetF(f, "autoStarted", false);

                log.AppendLine("  -- 13. the keyboard shortcuts: Ctrl+Alt+B starts and stops, Ctrl+Alt+Up and Down change the boost --");
                ListOnly(f, player, "player");
                slider.Value = 150;
                bool hk = f.SetHotkeys(true);
                if (!hk) log.AppendLine("    (Ctrl+Alt+B, Up or Down belongs to another program on this machine - the shortcuts are not tried)");
                else
                {
                    IntPtr hwnd = f.Handle;
                    const int WM_HOTKEY = 0x0312;
                    SendMessage(hwnd, WM_HOTKEY, (IntPtr)1, IntPtr.Zero);
                    WaitStart(f);
                    BoostEngine H = (BoostEngine)F(f, "engine");
                    leftover = H;
                    Check(H != null && !H.Stopped, "Ctrl+Alt+B starts the boost on the checked app");
                    SendMessage(hwnd, WM_HOTKEY, (IntPtr)2, IntPtr.Zero);
                    Check(slider.Value == 160 && H != null && H.BoostPercent == 160, "Ctrl+Alt+Up: 10% louder (" + slider.Value + "%)");
                    SendMessage(hwnd, WM_HOTKEY, (IntPtr)3, IntPtr.Zero);
                    SendMessage(hwnd, WM_HOTKEY, (IntPtr)3, IntPtr.Zero);
                    Check(slider.Value == 140, "Ctrl+Alt+Down twice: 20% quieter (" + slider.Value + "%)");
                    SendMessage(hwnd, WM_HOTKEY, (IntPtr)1, IntPtr.Zero);
                    Check(F(f, "engine") == null && H != null && H.Stopped, "Ctrl+Alt+B again stops it");
                    leftover = null;
                    Check(f.SetHotkeys(false), "the shortcuts can be given up again");
                    slider.Value = 150;
                }

                log.AppendLine("  -- 14. the X button with 'hide to the tray' on, and the Start-with-Windows shortcut --");
                f.CloseToTray = true;
                f.Show();
                Pump();
                f.Close();
                Pump();
                Check(!f.IsDisposed && !f.Visible && tray.Visible, "with the option on, X hides the window to the tray instead of quitting");
                f.RestoreFromTray();
                Pump();
                f.CloseToTray = false;
                f.Hide();
                // the shortcut, in a folder of the test's own under the tests' temp area
                string startupDir = Path.Combine(Path.Combine(Path.GetTempPath(), "AudioMixerFix-tests"), "startup-" + Process.GetCurrentProcess().Id);
                Directory.CreateDirectory(startupDir);
                try
                {
                    string exe = Application.ExecutablePath;
                    Startup.Set(true, startupDir, exe);
                    string lnk = Startup.LinkPath(startupDir);
                    Check(File.Exists(lnk) && Startup.IsOn(startupDir, exe), "Start with Windows writes a shortcut to this exe, and reads it back as on");
                    Check(!Startup.IsOn(startupDir, Path.Combine(startupDir, "somewhere-else.exe")), "a shortcut that points at another exe does not count as on");
                    Startup.Set(false, startupDir, exe);
                    Check(!File.Exists(lnk), "switching it off removes the shortcut");
                }
                finally { try { Directory.Delete(startupDir, true); } catch { } }
            }
            finally
            {
                if (leftover != null && !leftover.Stopped) { leftover.Stop(true); log.AppendLine("    (cleanup: stopped an orphaned engine)"); }
            }
            File.WriteAllText(a[0], log.ToString());
            f.Dispose();
            return anyFail ? 1 : 0;
        }
    }
}
