using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Text;

namespace AppVolumeBoosterNs
{
    // The arithmetic behind the slider's zones, on made-up sound: no audio device is touched
    // and nothing is played. LevelTally gets samples as a capture delivers them - the app held
    // at DUCK - and LevelView has to say from which boost on a given share of them passes the
    // limiter. A triangle wave is used where a figure is checked: every size up to its peak is
    // equally frequent, so the right answer can be written down.
    internal static class LevelTest
    {
        static readonly StringBuilder log = new StringBuilder();
        static bool anyFail;
        static void Check(bool c, string what) { log.AppendLine((c ? "    PASS  " : "    FAIL  ") + what); if (!c) anyFail = true; }
        static string N(double d) { return d.ToString("0.###", CultureInfo.InvariantCulture); }
        static bool Near(double got, double want, double tolerance) { return Math.Abs(got - want) <= tolerance; }

        // seconds of a triangle wave whose peak is that share of full scale in the app itself
        static void Triangle(LevelTally t, double peak, double seconds)
        {
            float[] packet = new float[960];
            int n = (int)(seconds * 96000 / packet.Length);
            int at = 0;
            for (int p = 0; p < n; p++)
            {
                for (int i = 0; i < packet.Length; i++, at++)
                {
                    double phase = (at % 1994) / 1994.0;                   // 0..1
                    double tri = phase < 0.5 ? 4 * phase - 1 : 3 - 4 * phase;   // -1..1..-1
                    packet[i] = (float)(tri * peak * BoostEngine.DUCK);
                }
                t.Add(packet, packet.Length);
            }
        }

        // seconds of the tests' own player: a sine of 40/32768, as tests\lib\AudioRig.ps1 writes it
        static void PlayerTone(LevelTally t, double seconds)
        {
            float[] packet = new float[960];
            int n = (int)(seconds * 96000 / packet.Length);
            int at = 0;
            for (int p = 0; p < n; p++)
            {
                for (int i = 0; i < packet.Length; i++, at++)
                    packet[i] = (float)(Math.Sin((at / 2) * 0.05) * 40 / 32768.0 * BoostEngine.DUCK);
                t.Add(packet, packet.Length);
            }
        }

        static void Silence(LevelTally t, double seconds)
        {
            int n = (int)(seconds * 100);
            for (int p = 0; p < n; p++) t.Skip(960);
        }

        static LevelView View(LevelTally t) { LevelView v = new LevelView(); t.AddTo(v); return v; }

        public static int Main(string[] a)
        {
            log.AppendLine("  -- the limiter itself: values above its knee, which no other test looks at --");
            Check(Native.Knee == 0.95f, "the knee is at 0.95 of full scale");
            Check(Native.SoftClip(0.5f) == 0.5f && Native.SoftClip(-0.5f) == -0.5f && Native.SoftClip(0.95f) == 0.95f, "up to the knee a sample goes out as it is");
            double one = Native.SoftClip(1.0f), want = 0.95 + 0.05 * Math.Tanh(1.0);
            Check(Near(one, want, 0.00001) && Near(Native.SoftClip(-1.0f), -want, 0.00001), "a full-scale sample is rounded to " + N(want) + " (" + N(one) + ")");
            double far = Native.SoftClip(3.0f);
            Check(far > 0.9999 && far <= 1.0, "and nothing gets past 1.0 (3.0 comes out as " + far.ToString("0.#####", CultureInfo.InvariantCulture) + ")");

            log.AppendLine("  -- the classes --");
            int fullScale = 8 * LevelTally.PerDoubling;
            Check(LevelTally.Classes == 288 && LevelTally.ClassOf(1f / 256) == 0 && LevelTally.ClassOf(1.0f) == fullScale && LevelTally.ClassOf(1.999f) == LevelTally.Classes - 1, "288 classes: 1/256 is the first, full scale is class " + fullScale + ", just under 2.0 the last");
            Check(LevelTally.ClassOf(-1.0f) == fullScale && LevelTally.ClassOf(-0.01f) == LevelTally.ClassOf(0.01f), "the sign does not matter");
            Check(LevelTally.ClassOf(0f) < LevelTally.Silence && LevelTally.ClassOf(1f / 200000) < LevelTally.Silence && LevelTally.ClassOf(1f / 100000) >= LevelTally.Silence, "zero and anything below 1/131072 is silence; 1/100000 is not");
            bool edges = LevelTally.EdgeOf(0) == 1.0 / 256 && LevelTally.EdgeOf(fullScale) == 1.0 && LevelTally.EdgeOf(LevelTally.Classes) == 2.0;
            int wrong = 0;
            for (int k = 0; k < LevelTally.Classes; k++)
            {
                double lo = LevelTally.EdgeOf(k), hi = LevelTally.EdgeOf(k + 1);
                if (!(hi > lo) || LevelTally.ClassOf((float)lo) != k || LevelTally.ClassOf((float)((lo + hi) / 2)) != k) wrong++;
            }
            Check(edges && wrong == 0, "every class begins where the one before it ends, and a size is found in the class it lies in (" + wrong + " wrong)");

            log.AppendLine("  -- nothing, silence, and too little --");
            LevelView none = new LevelView();
            Check(none.Total == 0 && !none.Enough && none.ShareAt(500) == 0 && none.PercentFor(LevelView.SomeShare) == int.MaxValue, "an empty view says nothing: no share, no boost at which one is reached");
            LevelTally quietOne = new LevelTally();
            Silence(quietOne, 2);
            quietOne.Add(new float[960], 960);
            Check(View(quietOne).Total == 0, "silence is not counted - as silent packets or as zeros");
            LevelTally brief = new LevelTally();
            Triangle(brief, 0.5, 0.2);
            Check(View(brief).Total > 0 && !View(brief).Enough, "a fifth of a second of sound is not enough to speak of");

            log.AppendLine("  -- sound of every size up to half of full scale --");
            LevelTally half = new LevelTally();
            Triangle(half, 0.5, 3);
            LevelView hv = View(half);
            int some = hv.PercentFor(LevelView.SomeShare), much = hv.PercentFor(LevelView.MuchShare);
            // share s is over the knee when the knee is at peak * (1 - s): boost = 0.95 / (0.5 * (1 - s))
            Check(hv.Enough && Near(some, 95 / (0.5 * 0.995), 4), "half a percent of it is rounded off from " + some + "% on (worked out by hand: " + N(95 / (0.5 * 0.995)) + "%)");
            Check(Near(much, 95 / (0.5 * 0.95), 4), "five percent from " + much + "% on (by hand: 200%)");
            Check(hv.ShareAt(100) == 0 && hv.ShareAt(175) == 0, "at 100% and at 175% none of it is: the knee is above its peak");
            Check(some >= 185 && some <= 191 && much >= 194 && much <= 200, "both within one class of the hand-worked figure (a class is about 3% wide), and here not above it");
            Check(Near(hv.ShareAt(200), 0.05, 0.01) && Near(hv.ShareAt(380), 0.5, 0.02), "at 200% a twentieth of it is rounded off, at 380% half (" + N(hv.ShareAt(200)) + ", " + N(hv.ShareAt(380)) + ")");
            bool rising = true;
            for (int p = 105; p <= 500; p += 5) if (hv.ShareAt(p) < hv.ShareAt(p - 5)) rising = false;
            Check(rising, "and the share never falls as the boost rises");

            log.AppendLine("  -- a quiet film with loud moments: a tenth of the time at 0.8 of full scale, the rest at 0.05 --");
            LevelTally film = new LevelTally();
            for (int s = 0; s < 6; s++) { Triangle(film, 0.05, 0.9); Triangle(film, 0.8, 0.1); }
            LevelView fv = View(film);
            some = fv.PercentFor(LevelView.SomeShare); much = fv.PercentFor(LevelView.MuchShare);
            // over the knee: 0.1 * (1 - knee / 0.8); half a percent at knee 0.76, five percent at 0.4
            Check(Near(some, 95 / 0.76, 5), "its loudest moments are rounded off from " + some + "% on (by hand: 125%)");
            Check(Near(much, 95 / 0.4, 8), "its loud passages are squashed from " + much + "% on (by hand: 237%)");
            Check(much > some + 50, "so the two zones are far apart - a single peak figure would have said \"118%\" and nothing more");

            log.AppendLine("  -- sound that is at full level already --");
            LevelTally full = new LevelTally();
            Triangle(full, 1.0, 3);
            LevelView uv = View(full);
            Check(uv.PercentFor(LevelView.SomeShare) < 100 && uv.PercentFor(LevelView.MuchShare) <= 100, "there is no boost that leaves it clean: both zones begin at or below 100% (" + uv.PercentFor(LevelView.SomeShare) + "%, " + uv.PercentFor(LevelView.MuchShare) + "%)");
            Check(Near(uv.ShareAt(100), 0.05, 0.01), "at 100% a twentieth of it is over the knee (" + N(uv.ShareAt(100)) + ")");

            log.AppendLine("  -- the tests' own player: the faint tone, as the capture gets it --");
            LevelTally tone = new LevelTally();
            PlayerTone(tone, 2);
            LevelView tv = View(tone);
            Check(tv.Enough, "two seconds of it are enough to speak of (" + tv.Total + " samples counted as sound)");
            long inClasses = 0;
            foreach (long c in tv.Counts) inClasses += c;
            Check(inClasses == 0 && tv.Quiet == tv.Total, "all of it is below the smallest class");
            Check(tv.PercentFor(LevelView.SomeShare) == int.MaxValue && tv.ShareAt(500) == 0, "so no boost rounds any of it off - the window test can only ever see this state from real sound");

            log.AppendLine("  -- the tally covers the last 16 seconds: one second of loud sound, then silence --");
            Check(LevelTally.Seconds == 16, "it is kept in 16 seconds");
            LevelTally old = new LevelTally();
            Triangle(old, 0.8, 1);
            Check(View(old).PercentFor(LevelView.SomeShare) < 200, "the loud second is in it");
            Silence(old, 14);
            Check(View(old).PercentFor(LevelView.SomeShare) < 200, "and still there fourteen seconds later");
            Silence(old, 1);
            Check(View(old).Total == 0, "a second after that - the sixteenth since it began - it is gone");
            old = new LevelTally();
            Triangle(old, 0.8, 1);
            PlayerTone(old, 14);
            Check(View(old).PercentFor(LevelView.SomeShare) < 200, "quiet sound after it does not hide it for fourteen seconds either");
            PlayerTone(old, 1);
            Check(View(old).Enough && View(old).PercentFor(LevelView.SomeShare) == int.MaxValue, "and then pushes it out: what is left is quiet sound that no boost rounds off");

            log.AppendLine("  -- when the start of a zone counts as moved (the window's rule) --");
            MethodInfo same = typeof(MainForm).GetMethod("SamePlace", BindingFlags.NonPublic | BindingFlags.Static);
            Check(same != null, "the window has a rule for it");
            if (same != null)
            {
                Func<int, int, bool> sp = delegate(int x, int y) { return (bool)same.Invoke(null, new object[] { x, y }); };
                Check(sp(230, 230) && sp(230, 236) && sp(236, 230), "within 3% - the width of one class - it has not: 230% and 236% are one place");
                Check(!sp(230, 238) && !sp(238, 230) && !sp(100, 110), "beyond that it has: 230% and 238% are two");
                Check(sp(int.MaxValue, int.MaxValue) && !sp(int.MaxValue, 499) && !sp(499, int.MaxValue), "and \"never\" is the same place only as itself");
            }

            log.AppendLine("  -- which boosts the engine has a view for --");
            BindingFlags np = BindingFlags.NonPublic | BindingFlags.Instance;
            BoostEngine e = new BoostEngine(null, 150, true, false);   // never started
            List<LevelTally> ts = (List<LevelTally>)typeof(BoostEngine).GetField("tallies", np).GetValue(e);
            Check(e.Levels() == null, "none while nothing is captured");
            ts.Add(half);
            LevelView ev = e.Levels();
            Check(ev != null && ev.Total == hv.Total, "one capture: its tally is the view");
            ts.Add(new LevelTally());
            Check(e.Levels() == null, "two captures: none - what goes out is their sum, which neither can vouch for");

            log.AppendLine(anyFail ? "LEVELTEST FAIL" : "LEVELTEST PASS");
            File.WriteAllText(a[0], log.ToString());
            return anyFail ? 1 : 0;
        }
    }
}
