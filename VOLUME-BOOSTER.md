# Optional Add-on: Per-App Volume Booster (100% - 500%)

A small optional tool that makes chosen applications louder than the Windows
maximum - up to 500% - while every other app stays untouched (unless you opt
into boosting all audio). It lives in the `VolumeBooster\` subfolder and
installs nothing on the system: no drivers, no services, no admin rights, no
setup. The few small files it writes are in the table below. If you never run
it, it does nothing.

![The booster window](VolumeBooster/booster-window.png)

| File | Purpose |
|---|---|
| `VolumeBooster\AppVolumeBooster.exe` | The tool (double-click). Needs nothing installed: it runs on the .NET Framework that is part of Windows, and is written for .NET Framework 4.8.1, its last version. |
| `VolumeBooster\AppVolumeBooster.cs` | Complete source code, one file. |
| `VolumeBooster\Build-Booster.cmd` | Rebuilds the exe using the C# compiler that ships inside Windows - works even on a freshly reinstalled machine with no tools. It compiles to a temporary file and only then replaces the exe, so a failed rebuild leaves the working binary you already had and exits non-zero instead of reporting success. |
| `%LocalAppData%\AppVolumeBooster\booster-state.txt` | Appears only while a boost is active (crash-recovery data, see below). Deleted automatically. There is one per Windows user, shared by every copy of the exe, wherever a copy sits - a read-only folder included. Written through a temporary file and an atomic replace, so killing the booster during the write cannot leave it truncated. (Only if that folder cannot be used does the note go next to the exe, and failing that to `%TEMP%`.) |
| `%LocalAppData%\AppVolumeBooster\ducked-before.txt` | The apps the booster has ever held at 4%, with the level each had before (one line per app). Kept for good: it is what puts an app back that Windows saved at 4% (below). |
| `%LocalAppData%\AppVolumeBooster\settings.txt` | What the window remembers: the app of your last boost (for **Start boost** in the tray), the level each app was last boosted at, the apps that are boosted automatically, the three Options, whether you switched **Auto-refresh** off, and that the "still running in the tray" notice was shown once. One short line each; there is no file until one of them is set. |
| `%AppData%\Microsoft\Windows\Start Menu\Programs\Startup\App Volume Booster.lnk` | Exists only while **Start with Windows** (in Options) is on: a shortcut that starts the booster into the tray at logon. Switching the option off deletes it. |

## How to use it

1. Start playback in the app(s) you want louder. An app shows up in the list - by its name and icon, with *playing* next to it - once it has opened audio. A Chromium browser (Chrome, Edge, Thorium, Brave, Vivaldi, Opera, Yandex Browser) gives its audio session up about 5 seconds after its last sound, so a browser that is running but quiet is listed anyway, marked *no sound right now*. It can be checked like any other entry and is boosted from the moment it plays.
2. Double-click `AppVolumeBooster.exe`.
3. Check one or more apps, set the slider (100-500%), press **Start boost**. With **Auto-refresh** checked (it is, unless you switch it off) the list keeps itself up to date every 2 seconds while nothing is being boosted; **Refresh** rebuilds it at once. Without it, the list only changes when you press **Refresh**. The booster remembers which you chose.
4. Optional:
   - **Also boost Windows system sounds** - beeps and notifications, without touching other apps. Windows does not give this mixer entry a real process; if capture fails, the status line says so and the reliable alternative is the next box.
   - **Boost all audio on this device** - boost everything on the default output, including Windows system sounds. The app list is ignored while this is checked.
   - **Boost (the checked app) automatically whenever it plays** - from then on, the moment that app makes a sound the boost starts by itself, in the window or from the tray, at the level it was last boosted at; the status line says *Started by itself*. If you stop such a boost yourself, it is not started again until the app has been quiet - otherwise Stop would be undone two seconds later. The box names the app it stands for; unchecking it forgets it.
5. Keep the booster running while you need the boost - in its window, or in the tray (below). Press **Stop boost** or close the window to return everything to normal.

The line under the button says in plain words what is going on - *Boosting Thorium at 150%*, *Waiting - no sound from Thorium yet*, *Stopped: the app was closed* - and the smaller line below it gives the details. Under the slider the window says what the number means (*1.5 times the normal volume*). The booster remembers the level each app was last boosted at: check Thorium and the slider goes to Thorium's level, check Discord and it goes to Discord's.

**How far the slider can go: its two zones.** While one app (or all audio) is being boosted, the slider shows what that app's own sound makes of a boost. Its track turns amber from the boost at which the loudest moments of what is playing begin to be rounded off, and red from the one at which loud passages are squashed, and the line under it says where you are: *Clean up to about 220% for this sound*, *The loudest moments are being rounded off*, *Loud passages are being squashed*. A quiet film leaves the whole track clear (*This sound stays clean at any setting*). Music that is at full level already has no clean range at all, and the window says that instead of leaving you to hear it. The zones appear a second or two after the app starts to play, follow what it plays, show in the tray panel as well, and are gone when the boost ends.

![The slider while a boost runs: clear, then amber, then red](VolumeBooster/booster-zones.png)

**Options (the gear button).** Three choices that are off unless you switch them on:

- **Start with Windows, in the tray** - a shortcut in your Startup folder starts the booster into the notification area at logon. With an app set to boost automatically, that is all it takes: log on, play, it is loud.
- **Keyboard shortcuts in every app** - **Ctrl+Alt+B** starts or stops the boost (what Start in the tray panel would do), **Ctrl+Alt+Up** and **Ctrl+Alt+Down** change it by 10%. They work whatever is in front; a program that uses the same keys loses them while this is on, and if another program holds them already the booster says so and leaves the option off.
- **The X button hides the window to the tray** - instead of ending the boost and quitting. **Exit** is then in the tray's right-click panel.

**In the tray.** Minimising the window puts the booster in the notification area instead of the taskbar - a boost keeps running there. The icon is purple with sound waves while a boost runs and grey while it does not. Click the icon to bring the window back. Right-click it for a small panel with the boost's slider and **Start boost** / **Stop boost**, plus **Open window** and **Exit**. A Start from the panel boosts what is checked in the window; with nothing checked, it takes the app you boosted last time if it is running, or else the app that is playing sound right now - one app, never a guess at several - and the panel says which before you press it. On Windows 11 a new tray icon starts out in the hidden part of the tray (the ^ arrow); drag it onto the taskbar to keep it in sight. If a boost ends by itself while the window is in the tray (the app was closed), a notification says so. Starting `AppVolumeBooster.exe` again while it is in the tray brings that window back rather than opening a second booster (the command line is not affected).

One instance can boost several apps at once. If one of those apps closes, the others keep boosting; the booster stops when the last selected app is gone (unless you are boosting all audio or system sounds alone).

**The boost belongs to the app, not to the process that happened to be playing.** Browsers and Electron apps such as Discord play their sound from a helper process, which they replace now and then, and the list entry may carry that helper's pid. The booster ties the boost to the app's main process - the top-most process of the same name - and takes in every helper the app starts later. The boost ends when the app itself closes, not when a helper is replaced. While nothing of the checked app is playing, the status line says *Waiting - no sound from (the app) yet*: nothing is boosted until it plays.

## How it works (and why the mixer slider shows 4%)

Windows itself caps every per-app volume at 100% - there is no API to go higher.
The booster uses the same OS feature OBS uses for per-application audio capture
(*process loopback capture*): it captures the chosen app's
audio stream (or, for "all audio", everything except the booster itself),
multiplies the samples (float math, lossless), mixes multiple captures if needed,
and plays the louder copy to your default output.

One quirk discovered while building this (verified on this machine, build
26100.9168): the captured stream already has the app's mixer volume applied, so
simply muting the original would also silence the capture. Instead the booster
holds each target's mixer slider at **4%** (a whisper, 28 dB or more below the boosted
copy) and multiplies the captured signal by `boost / 0.04`. That is why, while
a boost is active:

- each boosted app's slider in the Volume Mixer sits at 4% - **by design, do not "fix" it**. That 4% is also the quickest health check there is: if a boosted app's slider does *not* drop to 4% while the boost is running, the boost is broken, and what you are hearing is the app at full volume plus a copy overdriven by 25x. Stop the boost rather than reaching for the volume knob;
- with **Boost all audio**, every other slider (including System sounds) sits at 4% the same way;
- **mute is never touched.** An app you muted stays muted - and silent - while boosted, and is still muted afterwards. If you meant to boost it, unmute it in the mixer (the status line tells you when a chosen app is muted);
- a new entry `AppVolumeBooster` appears in the mixer - that is the boosted copy (leave it at 100%). Windows does not remember this entry: it starts at 100% every time and leaves nothing behind in the volume store;
- audio arrives with ~60 ms extra latency (fine for music/video/games; noticeable in rhythm games). That is a real 50 ms buffer, filled before the boosted copy starts, so a hiccup of up to ~50 ms passes without a sound. If the machine is busier than that - e.g. a demanding game - the booster grows the buffer by 20 ms per audible dropout, up to 150 ms (about 160 ms of delay), instead of continuing to glitch. The glitch counter counts exactly those dropouts: one per gap, however long it lasts. The status line shows the current latency (*Delay about 60 ms*) and the number of dropouts so far. After 90 seconds without a dropout it comes back down by 20 ms, and so on, step by step, to ~60 ms;
- a soft limiter rounds off peaks above 95% full scale, so high boost on already-loud material compresses rather than crackles. At 500% that kicks in earlier. Mixing two loud apps can hit the limiter sooner than one app would. If the result sounds squashed, the source is already near maximum - there is nothing left to boost cleanly.
- the slider's zones come from the sound itself. While it boosts one app (or all audio), the booster keeps a tally of how large that app's samples are - as captured, before the boost, over the last 16 seconds, silence left out - and so knows for every slider position how much of the sound the limiter would round off. The amber zone begins where that is 0.5% of the sound, the red one where it is 5%. Both shares are a choice, not a measurement of what an ear notices: nothing was listened to. The tally sorts sizes into classes about 3% wide, and the line rounds its figure down to the ten (*about 220%*), so neither is exact. With more than one thing boosted at once - two apps, or an app and system sounds - there are no zones: what goes out then is their sum, rounded off once more after the mix, and no single app's sound says what the sum does.

When the boost stops - for any reason - the slider(s) are restored to their previous values, including a level you had set very low yourself: it is kept as it was, not reset to 100%.

## Interplay with the volume memory this kit protects

Windows saves an app's mixer volume when the app closes. While boosting, the
app's live volume is 4%, so the dangerous case is "app closes while boosted".
All of these were tested end-to-end on this machine (originally single-app;
multi-app uses the same restore path per target):

| Scenario | What happens |
|---|---|
| You press Stop / close the booster | Sliders restored instantly. Verified. |
| A boosted app exits or crashes while boosting | That app's saved volume is restored. If other selected apps remain, boosting continues; if it was the last one, the booster stops. Verified for the single-app case: the app came back at its old volume on relaunch. |
| The booster itself is killed hard (or PC loses power) mid-boost | Windows may persist the 4%. The booster leaves a note in `booster-state.txt`; the next time ANY copy of the booster runs (and every few seconds while one is open), it finds each ducked app (and system sounds, if that was the target) and repairs the slider to the saved value. The note itself is written atomically, so a kill landing *during* that write leaves the previous contents intact rather than a half-written file. Verified, including kills timed into the write. An error inside the booster that ends the process restores the sliders on the way out. |
| Windows saved 4% for an app although no note is left (the restore came too late - the app closed in the same moment, a shutdown, a kill - or the note was removed because the restore reported success) | The app then starts at 4% every time; `-Status` lists it as "saved at 4%", and nothing outside the app's own session can change that: the audio service keeps its own copy of the level, so a value written into the store would be ignored (measured). The booster keeps `ducked-before.txt`, the apps it has ever held at 4% with their level before, and whenever such an app is seen at exactly 4% while the booster runs, or the next time it opens, the app is put back (on the second look, 5 s apart, so that a boost just starting is never mistaken for a leftover). Boosting the app again also ends at that level. An app at any other level, or one the booster never held, is not touched. |
| A slider cannot be put back when the boost stops (the audio service was restarted under the booster) | The window and the log say so instead of reporting success, and the note is kept: the next booster start repairs the slider. Tested with a simulated failure. |
| Nothing else available | Just drag the slider(s) back up in the Volume Mixer - they are ordinary volume values, nothing is locked. |

The booster never touches the registry, the PropertyStore, or anything else
this kit manages.

## Honest limitations

- **Boost is per app (its whole process tree), not per tab/stream.** Boosting a browser boosts all of its tabs; Windows groups them into one audio session set. Whether the browser plays from its main process (started with this kit's launch flags) or from a helper process (without them) makes no difference to the boost. The tests for this use a stand-in - a process that starts and replaces audio helpers - not a real browser.
- **The quiet original is still there.** The app itself keeps playing at 4%: 28 dB below the boosted copy at 100%, 42 dB below at 500%, and ahead of it by the latency (about 60 ms, up to 160 ms after dropouts). With sharp sounds on headphones that can be heard as a faint pre-echo.
- **The boosted copy plays on the default output.** Apps are ducked on every active output - the capture is not tied to one - but the louder copy always comes out of the default device, so boosting an app you route to headphones moves its sound to the default output while boosted. If the default output changes mid-boost, the booster stops safely - press Start again.
- **If the audio output stops responding** (device removed, taken over in exclusive mode), the boost stops itself after about 2 seconds and says why, instead of leaving the app ducked and silent. The same goes for the captured app's stream: if it stops answering, the boost ends with "the captured app's audio stream stopped responding".
- **An app that runs as administrator, boosted by a booster that does not:** Windows does not let the booster wait for such an app's exit. The booster used to take that refusal for the app having closed, and stopped at once with "target closed". It now looks at the app twice a second instead. This was tested with a simulated refusal only, not with a real app running as administrator.
- **System sounds as their own target are best-effort.** The Volume Mixer entry has process id 0; there is no supported API to capture that session alone. The checkbox tries anyway. If Windows refuses, use **Boost all audio on this device**, which includes system sounds because it captures everything except the booster.
- **Boost all audio ducks every session** on every active output, not only the apps you had checked. New apps that start making sound are ducked too, until you stop.
- **Boost all audio never runs alongside another booster.** It captures everything except itself - which would include another booster's already-boosted output, boosting it a second time. So it refuses to start while another booster is playing, and while it runs, any other boost refuses to start.
- **The booster will not boost an app it is running inside.** Per-app capture takes the target's whole process tree, so if you launch the booster *from* a program - a shell, a script, a terminal - and then boost that same program, it would capture its own boosted output, amplify it again, and run away into feedback at whatever the slider says. Double-clicking the exe is never affected, because its parent is Explorer. The case is detected before any audio starts and refused with an explanation; "Boost all audio" is immune either way, since it captures everything *except* the booster. If the list of running processes cannot be read at all, a per-app boost refuses to start, because that check could then not be made.
- **The slider's zones are arithmetic, not hearing.** They say how much of the sound passes the limiter, counted over the last 16 seconds; what that sounds like depends on the material and was not listened to. They need half a second of sound before they appear, they are shown only while a single thing is boosted, and after a quiet stretch the first loud moment can land where the slider showed no zone yet.
- **Protected (DRM) audio paths** may deliver silence to the capture API; if an app produces silence when boosted, that is why.
- **Anti-cheat safe by construction**: nothing is injected into any process - the audio is read through a public OS API, same as OBS. Games cannot tell the difference.
- **Unsigned exe**: SmartScreen or an antivirus may warn on first run - expected for any home-built exe. The full source sits next to it, and `Build-Booster.cmd` reproduces the exe from that source using only Windows' own compiler.
- **Hardware care**: 500% is about 14 dB over what the system normally allows. On laptop speakers at full device volume this can sound bad or, on cheap speakers, damage them over time. Prefer boosting quiet content rather than everything. Start low and only go higher if the source is actually quiet. Boosting all audio at a high slider is the most aggressive setting this tool has.
- Needs Windows' process-loopback capture. Microsoft documents Windows 10 build 20348 as the minimum for it (this page used to say version 2004, build 19041); the booster has only ever been run on Windows 11 build 26100. It runs as a 32-bit or a 64-bit process. It is written for .NET Framework 4.8.1, which is part of Windows 11 since 22H2, and declares that, so Windows gives it current behaviour instead of the .NET Framework 4.0 behaviour that a program declaring nothing gets. Nothing compares the declaration with the installed version; on a Windows that has only 4.8 the exe should start all the same, which was not tried.

## Command line (for scripts; the window appears when run with no arguments)

```
AppVolumeBooster.exe --pid <N> [--pid <N> ...] | --name <exe> [--name <exe> ...] | --all
    [--system-sounds] [--boost 100..500] [--seconds <S>] [--padms <10..150>] [--log <file>]
```

Runs headless: boosts the given process(es) until they close, `--seconds`
elapse, or the booster process is terminated; restores volumes on the way out
and writes a one-line result to `--log`.

- Repeat `--pid` / `--name` to boost several programs at once (`--name` matches every running process of that exe).
- `--system-sounds` includes the Windows System sounds session when the OS allows that capture.
- `--all` boosts every sound on the default device, including system sounds (the app list is ignored).
- `--system` is accepted as a synonym for `--system-sounds`.
- `--tray` on its own is not a command-line run: it opens the window straight into the tray (it is what the Start-with-Windows shortcut passes).
- `--padms` sets the starting render-buffer size in milliseconds (10-150, default ~50). It exists for latency testing; leave it alone otherwise.
- An unrecognised or misspelled argument is an **error**: the run stops with exit code 1 rather than quietly continuing on the defaults, which is what `--bost 300` used to do. A flag with no value - at the end of the line, or followed by another flag - is reported the same way.
- `--boost` is clamped to 100-500, and the `--log` line reports the value actually applied rather than the one requested, so `--boost 5000` logs `boost=500`.
- This is a windowless exe with no console, so `--log` is the only place any error can appear. It is resolved before the rest of the command line is parsed, so even an argument error still reaches the log file.
- `--seconds` accepts 0-2147483 (0 = until the target closes); anything else is refused before the boost starts.
- Exit codes: **0** the boost ran - how it ended is in the log's `stopReason=`: `timer`, `target closed`, or the reason it stopped itself (a dead output, a changed output device). **1** an error before or at the start (details in the log). **3** the log file cannot be written - checked before anything starts.
- Besides the fields above, the log line reports `glitches` (audible dropouts, one per gap - each one also raises `latencyMs` by 20, to at most 160), `trimmedMs` (audio dropped to recover from a stall - 0 in normal use), when the window would show one, `warning=` (for example: a chosen app is muted), and `restore=` if a slider could not be put back at the end.

## How this was verified (2026-08-23, this machine)

A test harness (WASAPI tone generator at a known amplitude + endpoint loopback
RMS meter) measured the actual speaker feed: baseline tone RMS 0.1768, boosted
at 200% -> 0.3533 (theoretical 0.3536, i.e. exact 2.00x within 0.1%), with the
target's slider confirmed at 4% during boost and restored after. The
close-while-boosted, kill-while-boosted, and self-heal paths were each
exercised with real process kills; per-app volume memory (the main subject of
this kit) survived every scenario with the correct value. Multi-app mixing
uses that same per-stream gain on each capture, then sums and soft-clips.

Re-verified 2026-09-20, after the multi-app rewrite and a review pass over the source: the code compiles warning-clean at `/warn:4`; the state file survived nine process kills timed across the write window, where a plain non-atomic write corrupted it in two of those nine; and a state-file update that cannot take the cross-process lock is now skipped rather than racing another booster instance.

Audit pass 2026-09-23 (24 findings, each fixed and tested; audio tests used only a private
near-silent test process, never a real app). Measured along the way: before the fix, muting
survived zero boosts and a 3% app came back at 100%; a single 300 ms stall on the render
thread left 260 ms of permanent extra latency (the status line kept saying 60 ms) - 40-50 ms
after that fix, and about 10 ms since the dropout fixes below; a dead output left the boost
'running' until its timer - now it stops within ~3 s; and the old PROPVARIANT layout failed
process-loopback activation in a 32-bit build, which now works.

Follow-up the same day: dropouts. These were measured on what actually comes out - the test
records the booster's own output through the same process-loopback API and finds every run of
digital silence - with a test process playing a quiet tone and hiccups injected into test-only
builds:
- The 50 ms buffer was never actually there. Nothing filled it up front, so it only ever held
  what the first pass happened to find: 0-20 ms, and exactly 0 on every pass in most runs, while
  the status line said ~60 ms. It is now filled with silence to the full 50 ms before the
  boosted copy starts. With 25-50 ms stalls of the output thread every 0.4 s, 7 of 9 runs had
  audible gaps (10-40 ms) before; none do now. With 60 ms stalls: 6 gaps per run before, none of
  them counted; now one 20 ms gap, counted, after which the grown buffer absorbs the rest.
- One stall counted many times: a single 300 ms capture stall read as 14-15 glitches and pushed
  latency to the 160 ms cap. Now it is one glitch and 80 ms.
- A stall of the output thread itself was not counted at all (a 130 ms gap, 0 glitches). Now it
  is counted, once.
- The stray `glitches=1` in about a third of clean CLI runs was never a dropout - the recording
  showed no gap. It came from the last pass during Stop, after capture had been told to stop.
  Gone.

Only a dropout that is actually heard is counted: a buffer found empty just in time (50 ms
stalls against a 50 ms buffer) loses nothing and counts nothing.

Audit pass 2026-09-30, after the report that a boost was sluggish to start and worked only
some of the time with a Chromium browser. Each point has a test in `tests\booster` (named in
brackets); the audio tests again used only the private near-silent test process.
- The boost was tied to whichever process owned the audio session. In a browser started
  without the kit's launch flags that is a helper process; when the browser replaced it, the
  boost ended with "target closed" and the new helper was neither ducked nor boosted. The
  boost now follows the app's main process (ChildTree).
- The session-created callback never fired. The registration is armed only by enumerating
  the sessions once through the same session manager, and that was not done, so new sessions
  were left to the half-second poll. It is armed now, and measured with the poll taken out
  (ChildTree). The "58 ms" quoted further down for 2026-09-20 was the poll arriving early.
- A process the target started mid-boost was captured at once but not ducked until the next
  rebuild of the process tree, up to 10 s later. It is placed in the tree on the spot now.
- Start ran on the window's thread and froze the window for 0.5-2.5 s; a second click during
  the freeze stopped the boost that had just started. Most of that wait was one WMI query
  for the process tree (350-780 ms for the first one in a process). A Toolhelp snapshot
  gives the same answer in about 3 ms, and Start no longer runs on the window's thread.
- Every pass of the watcher asked for process names in a way that snapshots every process
  and thread on the machine: 2-3 ms per name, several names per audio session, twice a
  second. One name now takes about 0.03 ms (ProcessInfo).
- A browser that was running but quiet was missing from the list, because Chromium closes
  its audio session 5 s after the last sound. It is listed now.
- Smaller ones: a refusal to wait on the target (an app running as administrator) counted
  as "target closed" (HookDenied); an unreadable process list let the self-feedback guard
  pass (NoProcessList); a failed slider restore was reported as success (RestoreFail); a
  dead capture stream left the app ducked and silent (CaptureDeath); one app of several that
  could not be captured stayed ducked (CaptureRefused); the crash note sat next to the exe
  (ReadOnlyFolder); the boosted copy left an entry in the volume store for every folder it
  was ever run from; and COM `bool` parameters were marshalled as 2-byte values.
- The level of the boosted copy is a kept test now (Gain): at 100% an rms of 0.000864
  against the test tone's 0.000863, at 200% twice that to three decimals.
- The window was reworked the same day to be easier to read: numbered steps, apps by their
  name and icon, a list that keeps itself up to date, the boost in words, status lines in
  plain language, and purple instead of blue. UiRace covers its list and its status lines.
- Added 2026-10-20: the tray (minimise to the notification area, a right-click panel with the
  slider and Start/Stop, the last boosted app remembered). UiRace covers it too.
- Added 2026-10-21: the automatic boost, the level remembered per app, the keyboard
  shortcuts, Start with Windows, the X button to the tray. UiRace covers each; the automatic
  boost and the shortcuts are exercised on the private player.
- Added 2026-11-05, from a report of "everything is half as loud at 100% until I open the
  booster" (five apps saved at 4% in that machine's store): the list of apps ever held at
  4%, the repair from it, the real level after a boost of an app found at 4%, and the
  restore on a crash. Measured on the way: the audio service does not re-read a level
  written into the store - the repair has to reach the live session. SelfHeal covers it.
- Added 2026-11-12: the exe declares the .NET Framework version it is written for, 4.8.1,
  the last one. Until then it declared none - the in-box compiler does not add one - and
  Windows ran it with the behaviour of .NET Framework 4.0. Measured with a small program
  built both ways: 22 of the 29 framework switches looked at change with the declaration,
  among them legacy path handling, PNG frames in icons and all five accessibility levels of
  Windows Forms, and a 304-character path is refused without it and accepted with it. The
  window was pictured off screen in seven states, four times with each build: each state's
  usual picture is the same to the pixel before and after. (Six of the 56 pictures differ
  from it in the slider's filled part or a checkbox, with the old build as with the new:
  both are drawn differently while they have the keyboard focus, which an off-screen window
  gets or not by chance.) The build test asks a build of the source which target the
  runtime sees and whether it accepts such a path.
- Also 2026-11-12: a program whose exe is renamed while it runs - an updater does that to
  make room for the new version - keeps the name it was started under. The booster read the
  name of the exe file as it is called now, and so knew such a program under the new file
  name, not the one `Get-Process` shows and its saved level and automatic boost go by.
  (`--name` was not affected: it finds its processes the way `Get-Process` does.) Found by
  ProcessInfo on a machine where one process was in that state; the test now starts such a
  process itself.
- Added 2026-12-08: the slider's zones - while one app or all audio is boosted, the track
  turns amber and red from the boosts at which the limiter begins to round off that sound,
  and the line under the slider says how far it stays clean. The arithmetic is checked on
  made-up sound with the answers worked out by hand (Levels, in the fast tests), and each of
  nine deliberately broken copies of the source fails that test. With the tests' faint tone
  only one state can come from real sound - *stays clean at any setting* - and UiRace first
  makes sure the capture heard the tone at all; the amber and red states were made from
  made-up tallies and looked at in pictures of the window taken off screen. Nothing was
  listened to: where rounding becomes audible was not measured, and the two shares the zones
  begin at are a choice. Keeping the tally costs the capture about half a millisecond for
  each second of sound (timed on this machine). The same test pins what the limiter does
  above its knee, which no test had looked at.
- The exe in the kit had not been rebuilt since 2026-09-23 while its source was being fixed,
  and no test could notice. The build test now compares the shipped exe with a fresh build.

Fixed 2026-09-20: **per-app boost was not ducking anything at all.** The COM interop declared
`IsSystemSoundsSession()` without `[PreserveSig]`, so .NET marshalled it as
`HRESULT IsSystemSoundsSession([out,retval] int*)`. The real method takes no such pointer and
never writes it, so the value read back was always 0 - "yes, this is the system sounds session"
for *every* session on the device. `WantSession` therefore rejected every ordinary app, the
target kept its slider at 100% while still being captured, and the captured signal was still
multiplied by `boost / 0.04`. The result was constant heavy distortion at any slider position,
including 100%. **Boost all audio was never affected**, because it returns true before reaching
the system-sounds test - which is exactly why one mode sounded fine and the other did not.

Confirmed by sampling the live mixer volumes for 10 s, with a 50 ms pause after each sample, during a real browser boost: the
browser session read 1.000 in all 164 samples, with zero transitions. With `[PreserveSig]` added,
the same probe reports the browser and Discord as *not* system sounds and the real pid-0 session
as system sounds, ducking resumes, and the boost sounds clean again.

The same flaw applied to every other COM method in the file, so every one of them now carries
`[PreserveSig]` (65 then; 67 today, counting the two `IMMDeviceCollection` methods added since),
and their `int` returns are finally real HRESULTs rather than a constant 0.
That brings one rule with it: **an HRESULT is a failure only when it is negative.** Several
calls made here legitimately return a non-zero *success* - `S_FALSE` from `Stop()` on an
already-stopped client, `AUDCLNT_S_BUFFER_EMPTY` from `GetBuffer` - so `Native.Check` tests
`hr < 0`, not `hr != 0`, which would have started throwing on perfectly good returns. Any new
code that inspects one of these results has to do the same. The capture loop's
`if (GetBuffer(...) != 0) break;` is deliberately left as-is and commented: there the only
non-zero success means "no data", and breaking out is exactly the right response anyway.

Verified after that pass by boosting a silent session and tracing its mixer volume: ducked
1.000 -> 0.040 within 88 ms, held, restored to 1.000 the moment the timer expired, with
`glitches=0` and precisely 6.01 s of audio captured. A session created *during* a boost was
ducked 58 ms after it appeared, which exercises the session-notification callback - one of the
two interfaces the program implements rather than calls, and the ones most at risk from a
marshalling change. (Not so, as the 2026-09-30 audit found: the callback was not armed at the
time, and those 58 ms were the half-second poll arriving early.)

Added 2026-09-20: a guard against boosting a process tree that contains the booster itself.
This was found the hard way, by doing it - the feedback is immediate and loud. The predicate
was checked directly against the real method: targeting the parent shell reports true, while
Discord and the browser report false, so ordinary targets are unaffected. End to end, the
previously-catastrophic case now exits in about a second with "no capture stream started:
... would feed back on itself" and never opens an audio stream, while an unrelated target
still ducks to 0.040 and restores with glitches=0.

The checks from the 2026-09-23 audit on are kept in the kit's `tests` folder and can be rerun;
`tests\README.md` says how, what each one guards and exactly what it touches. Like the audit,
they only ever boost a private near-silent test process.

## Why this approach (alternatives considered)

- **Letasoft Sound Booster** (the commercial reference): code injection into every sound-playing process plus a system-wide APO - powerful (up to 500%, global) but invasive, and injection can upset anti-cheat.
- **Microsoft Store "volume booster" apps**: the one reviewed for this project turned out to be a 151 MB wrapper that requires installing the VB-CABLE virtual audio driver and re-routing the DEFAULT audio device through itself - global boost only, and when it breaks, all system audio goes silent.
- **Equalizer APO preamp**: solid, but system/endpoint-wide, needs an APO install per device and offers no per-app control.
- **This tool**: per-app (one or many), optional all-audio mode, user-mode only, nothing installed - at the cost of ~60 ms latency and the 4% slider quirk. For boosting quiet apps, that is the better trade.

## Maintenance

Same policy as the main kit: not actively maintained. The source is small and
commented; `Build-Booster.cmd` rebuilds it on bare Windows.
