# Windows 11: Fix for Per-App Volume (Volume Mixer) Memory

Store this folder, and also keep a backup on external or cloud storage (since a system reset will delete everything on C:\). 
After reinstalling Windows, copy it back and then run just one file.

**Download:** the [latest release](https://github.com/C1nderC0ated/AudioMixerFix/releases/latest) has everything as one zip, and the booster, the script and its launcher as single files. (Code > Download ZIP gives the whole repository, tests included.)

## Quick Guide

1. Double-click the file **`Fix-AudioMixer.cmd`** (and approve the administrator prompt).
2. Set the volume for each application in the Volume Mixer. Then, **close and reopen that application one time** (Windows saves an app's volume settings only when the app closes).
3. First, test with an app that is not a web browser (like a media player or a game). When that works, you are finished.
4. For a Chromium browser: close it completely after the script has run, and start it again from its shortcut. The fix only reaches a browser that was started with it (details below).

If an issue still occurs, open PowerShell in this folder and run `powershell -NoProfile -ExecutionPolicy Bypass -File .\Fix-AudioMixer.ps1 -Status` for a complete diagnosis. That form runs a downloaded copy of the script without changing any setting; a bare `.\Fix-AudioMixer.ps1` is refused on a PC that has never allowed scripts. 
This will check the store variant, Bluetooth settings, audio effects (APOs), and devices. 
Afterward, check the table of symptoms below.

---

## Symptom, cause, and solution

| Symptom | Probable cause | Action to take |
|---|---|---|
| All applications reset to 100% volume after a restart or reopening | The store key was deleted (by a cleaner) or has an incorrect integrity label | Run the script with its default settings; for the worst case, use `-RebuildStore` |
| Only your **browser** does not remember its volume setting | Chromium's audio sandbox (affects Chrome, Edge, Thorium, Brave, Vivaldi, Opera, Opera GX and Yandex Browser; Firefox is not affected) | The default script adds launch flags to the browser's shortcuts. Close the browser completely and start it from one of them. Run the script again after a browser update; `-Status` tells you when a running browser lacks the flags |
| Volume behaves erratically with **Bluetooth** (slider jumps back, large volume changes, buttons conflict with the slider) | Bluetooth absolute volume is active | To confirm, check if the main volume slider misbehaves on the Bluetooth device. Then, run `-DisableBtAbsoluteVolume` and restart your computer. |
| Volumes reset randomly when an audio device restarts; an OEM effect app is installed (such as Nahimic, Dolby, DTS, Waves, or Realtek Console) | Audio enhancements or third-party APOs are rebuilding the endpoint | Use `-DisableEnhancements` and manually stop the OEM service (see instructions below) |
| One app is back at 100% after each of its own updates (Discord, and other apps that install every version into a new folder) | The saved volume belongs to the exe's full path, and the update changed that path | Set the volume again after such an update; nothing is broken |
| Everything sounds about half as loud as it should at 100% (and a boost makes up for it) | One of three things, and `-Status` shows all of them: audio enhancements switched off (by `-DisableEnhancements` or the Settings toggle) - on a laptop, or with a vendor sound app such as Dolby, DTS, Waves or Nahimic, the enhancements carry the loudness stage; a Bluetooth headset with absolute volume off, whose own volume now counts as well; or Windows lowering every other sound while a call or microphone app is active (Sound control panel, Communications tab) | `-EnableEnhancements` and reboot; turn the headset up with its own buttons, or `-EnableBtAbsoluteVolume` and reboot; set Communications to "Do nothing". None of these is the volume store, and the booster is not the fix - it only hides the cause |
| Volumes "reset" after changing the output device | This is by design: volumes are stored for each specific combination of device and application | Set volumes once for every device you use |
| Volumes disappear after reinstalling an audio driver | This is also expected; a new driver creates new endpoint IDs, making old entries unusable | Reset volumes again after any driver reinstallation |
| Applications forget their **assigned output device** after a full shutdown (for virtual cables or multi-device setups) | Device enumeration during cold boot, combined with Fast Startup | Disable Fast Startup (see manual instructions below) |

---

## What actually caused the problem on my computer (three reasons)

**1. A cleaning program was deleting the storage location.** Windows stores each app's saved volume settings in a registry location. 
BleachBit's winapp2 rule called **"Windows Volume Mixer"** removes this data every time it cleans. 
The script disables that rule (`winapp2_windows.windows_volume_mixer = False`), and you must never re-enable it.

**2. The store needs a specific "low integrity" label.** This storage location resides in a *low-integrity* registry area. 
This allows low-integrity writers (Microsoft Store/UWP apps, and sandboxed processes in general) to write to it. 
If a key is recreated manually (using `reg add`, `.reg` import, or `New-Item`), it will have **Medium** integrity. 
In this case, ordinary medium-integrity apps (such as Firefox) save their settings correctly, but low-integrity writers silently fail to do so. 
This specific distinction is documented in winutil issue #3294. The correct label is `S:(ML;OICI;NW;;;LW)`. 
The script applies this label using the Windows security API, or you can use `-RebuildStore` to have the audio service recreate the key with the correct settings.

**3. Chromium browsers need more than the label.** On the builds checked here, their sandboxed audio process did not save a volume even with the label in place. 
The reliable solution is to launch them with these flags, which make the browser play its sound from its main process - and that saves like any other app:

```
--disable-features=AudioServiceSandbox,AudioServiceOutOfProcess
```

If a shortcut already carries its own `--disable-features=...`, these two are merged into it rather than added as a second switch: Chromium honours only the last `--disable-features` on a command line, so a second one would silently undo yours. `-Revert` removes just these two. 
This involves a trade-off: audio-process sandboxing becomes slightly weaker. 
An alternative is to use an in-browser volume extension and skip using these flags.

The flags only work for a browser that was *started* with them, and a shortcut is only one of the ways a browser gets started:

- An update of the browser can recreate its Start Menu shortcut without the flags. (Seen here with Thorium: the Desktop and taskbar shortcuts kept them, the Start Menu one lost them.) Run the script again after a browser update.
- A browser opened by something else - a link clicked in another program, a file association, the browser's own "keep running in the background" setting - never reads a shortcut, and every window opened later joins that flag-less process. Close the browser completely (tray icon included) and start it from a fixed shortcut.
- `-Status` looks at the browser that is running right now, and says whether it has the flags and whether they took effect.

## Where the store lives (it varies by build)

| Location | Status |
|---|---|
| `HKCU\Software\Microsoft\Internet Explorer\LowRegistry\Audio\PolicyConfig\PropertyStore` | This is the standard location, used in official versions 23H2, 24H2, and 25H2. |
| `HKCU\Software\Microsoft\Multimedia\Audio\PolicyConfig\PropertyStore` | This version appeared in some 24H2 pre-release builds. It might be an empty placeholder next to the standard one. |
| `%LocalAppData%\Microsoft\Windows\Audio\AppVolume` folder | **This is false.** Many AI-generated "reset audio" articles mention it, but no reliable source confirms it stores volume data. The script ignores this folder, so do not delete folders based on that advice. |

The script checks both registry variations. It then labels the one that exists and uses `-Status` to show you which one contains entries. 
Volumes are stored per device because entries are identified by a combination of the output device's endpoint GUID and the application's path. 
This also explains why reinstalling a driver, which creates new GUIDs, resets volume settings.

**An observation from a specific computer (build 26100.9168):** The IE-LowRegistry path was not present at first. 
The audio service never created it on its own, nor did it use the default Multimedia placeholder when the standard path was missing. 
I had to manually create the standard key and apply the Low label to make persistence work, which I confirmed from beginning to end. 
Therefore, do not rely on advice like "Windows will just rebuild it." The script explicitly creates and labels the key. 
If the service fails to recreate the key, `-RebuildStore` uses this method as a backup.

The standard path is found within the Internet Explorer section. Community reports connect removing the IE-mode component (a Feature on Demand) with a broken store. 
The `-Status` command shows whether this component is installed, as information only: current Windows 11 (24H2, LTSC 2024) does not ship it, and the store works without it.

---

## The script

You can run this script multiple times without issues. It saves a copy of every file and registry key it changes to a `backups\` folder located next to the script (wherever you place the kit). If that folder cannot be written to (for example, the kit is on a write-protected USB stick or a read-only share), the backups go to `%LOCALAPPDATA%\AudioMixerFix\backups` instead, and the script tells you so. If no backup can be written anywhere, the steps that need one are reported as `[FAIL]` and change nothing. Three settings have no copy file: a service's start mode and the Bluetooth value - the line that reports the change says what each was before - and the store's security label, where there is nothing to put back. 
An unexpected error inside one step does not stop the whole run: it shows up as a `[FAIL]` line naming that step, and the remaining steps and the Summary still run. 
It works correctly regardless of your system's language settings (for example, on Cyrillic Windows) because it uses SIDs and service names and never interprets localized output. A user name in an alphabet that the system's code page does not hold (a Cyrillic name on an English Windows) is fine as well: until 2026-12-07 the store's label could be neither read nor set on such a PC, because the C# compiler behind the script's label helper cannot work in a temp folder with such a name.
The commands below are written as `.\Fix-AudioMixer.ps1 ...`. On a PC where PowerShell has never been allowed to run scripts, a downloaded copy is refused in that form; run it as `powershell -NoProfile -ExecutionPolicy Bypass -File .\Fix-AudioMixer.ps1 <switch>`, which bypasses the policy for that one run only (the launcher does the same).
`Fix-AudioMixer.cmd` and `Check-Store.bat` always start Windows PowerShell 5.1, the one that is part of Windows. Started from a PowerShell 7 window, they first clear the module path they inherit from it, and the script puts its own modules folder first for itself when it is started by hand in a cmd window opened from PowerShell 7: otherwise Windows PowerShell can find 7's modules ahead of its own, fail to load them, and with them every cmdlet of those modules. That comes from Microsoft's documentation (`about_PSModulePath`) and was tested with a stand-in for 7's module folders - the PC this was written on has no PowerShell 7.

| Command | What it does |
|---|---|
| `Fix-AudioMixer.cmd` (double-click) | This file automatically elevates its permissions and applies the main fixes. The elevated window waits for a keypress before closing, so you can actually read the results, and if you decline the administrator prompt it tells you nothing was changed instead of closing silently. The same goes for a copy it cannot relaunch elevated - one on a mapped network drive, or in a folder whose path holds a `%NAME%` pair that Windows would expand as a variable - and for one started from inside a ZIP archive, where the script is not next to it: extract the whole folder first. |
| `Check-Store.bat` (double-click) | This provides a quick visual check. It lists the applications that have a saved volume, in both store variants, each one once, and says what a missing app means. No administrator rights are required. |
| `.\Fix-AudioMixer.ps1` | This performs the main fixes: it disables the cleaner rule, manages the store and its label, adjusts services, and sets browser flags. |
| `.\Fix-AudioMixer.ps1 -CheckOnly` | This reports what any mode *would* do without making any changes. |
| `.\Fix-AudioMixer.ps1 -Status` | This offers a complete diagnosis: the store variants and their labels, the saved apps with their saved levels, whether each running Chromium browser has the launch flags, Bluetooth status, enhancements and APOs for each output, what Windows does to other sounds during a call, device and driver information, Fast Startup status, and the IE-mode component. |
| `.\Fix-AudioMixer.ps1 -Revert` | This command removes the two audio flags from the browser shortcuts - whoever put them there. A `--disable-features` list of your own keeps its other entries. |
| `.\Fix-AudioMixer.ps1 -RebuildStore` | **This is an optional action.** It backs up the store - and stops, changing nothing, if that backup fails - then deletes it, then restarts the audio service (always, even if something in between fails) so Windows can rebuild it naturally. If Windows does not rebuild it (as was the case on my machine's build), the script explicitly recreates and labels it. **Warning: Any running applications will have their volume reset to 100%, and all saved entries will be cleared (starting fresh).** |
| `.\Fix-AudioMixer.ps1 -CleanGhostEndpoints` | **This is an optional action.** It removes `NOTPRESENT` "ghost" render and capture endpoints left by old drivers, HDMI/NVIDIA outputs, and virtual devices. It first backs up `MMDevices\Audio`, then takes ownership of these keys (Windows lets an administrator read them, not delete them), and then restarts audio - always, even if a removal fails part-way. An entry it could not remove gets its owner and permissions back as they were; if that cannot be done either, the run says on how many of its keys. It is mostly cosmetic, with one catch: `NOTPRESENT` also covers real devices that are simply disconnected (a Bluetooth headset that is switched off, an unplugged USB DAC). Those come back when reconnected, but with default settings - their custom name, enhancement settings and default format are gone. Preview the list first with `-CleanGhostEndpoints -CheckOnly`. The backup is a record of what was removed, not an undo: Windows does not allow the key of a removed endpoint to be imported again. |
| `.\Fix-AudioMixer.ps1 -DisableEnhancements` / `-EnableEnhancements` | **This is an optional action.** It turns off "Audio enhancements" for every active output. This sets the documented `Disable_SysFx` value to 1 in the endpoint's `FxProperties` key, and the endpoint key is backed up beforehand. A reboot is needed afterwards. Mind what it costs: on a laptop, or with a vendor sound app, the enhancements include the loudness stage, so everything can sound noticeably quieter at 100% with them off. `-EnableEnhancements` turns them back on (value 0, same backup, same reboot). (Until 2026-09-30 this kit wrote the value to the `Properties` key, where Windows does not look for it - it said `[OK]` and changed nothing. If you used the switch before, run it again.) |
| `.\Fix-AudioMixer.ps1 -DisableBtAbsoluteVolume` / `-EnableBtAbsoluteVolume` | **This is an optional action.** Use this to change the Bluetooth absolute volume setting (`HKLM\SYSTEM\CurrentControlSet\Control\Bluetooth\Audio\AVRCP\CT\DisableAbsoluteVolume`, a value documented by the community rather than by Microsoft). **A reboot is required.** This change affects all Bluetooth audio devices globally. |

The `-CheckOnly` command can be combined with the optional switches. For example, you can use `.\Fix-AudioMixer.ps1 -DisableEnhancements -CheckOnly`. 
Only one action switch runs per invocation. Passing two at once (say `-Status -Revert`, or `-DisableBtAbsoluteVolume -EnableBtAbsoluteVolume`) is refused by name rather than silently running whichever comes first. 
Exit codes: **0** nothing failed, **1** at least one `[FAIL]` line, **2** the command line itself was wrong - an unknown or misspelled switch (named in the message, with the list of valid ones), or two action switches at once. 
On a **standard (non-admin) account**, approving the prompt with an administrator's password runs the script as *that* administrator. The per-user steps - volume store, BleachBit rule, browser shortcuts - are then skipped with a `[FAIL]` instead of being applied to the administrator's profile; run the script from an ordinary PowerShell window for those (they need no admin rights), as `powershell -NoProfile -ExecutionPolicy Bypass -File .\Fix-AudioMixer.ps1` - the form the Quick Guide gives. `-RebuildStore` is the one exception: it needs your own account and admin rights at once, which a standard account cannot have - the default fix, run as yourself, creates and labels the store without them. One thing an ordinary window cannot do is change a browser shortcut that is shared by all users: the run reports each such shortcut with a `[WARN]` that says so. 
Run the kit from a local drive: an elevated window cannot see a drive letter mapped in your session, so `Fix-AudioMixer.cmd` refuses to start from a mapped network drive and says so. If BleachBit is open, close it first - while it runs it can save its settings over the fix, so the script leaves its config alone and tells you.

---

## Manual Tasks

**Turn Off Fast Startup** (Apps sometimes lose their assigned *device* after a complete shutdown, especially with virtual audio cables or multiple audio setups):
Go to Control Panel → Hardware and Sound → Power Options → Select "Choose what the power buttons do" → Then "Change settings that are currently unavailable" → Uncheck the box for **Turn on fast startup** → Click Save.

**Prevent OEM Effect Services from Re-enabling Enhancements** (Only do this if you do not use these effects):
Open `services.msc` → Locate *NahimicService*, *DTS APO*, *Dolby*, *Waves MaxxAudio*, or *SmartByte* → Stop the service and change its Startup type to **Disabled**; alternatively, uninstall the application from Settings → Apps. 
(If your computer uses **Conexant AudioSmart** via the Realtek driver for its audio effects; leave it active unless problems arise. You can use `-DisableEnhancements` to bypass it cleanly.)

**Audio Enhancements via the User Interface** (as an alternative to using a switch):
Go to Settings → System → Sound → Click *All sound devices* → For each output device, set **Audio enhancements: Off**. 
For the older method: Press `Win+R` → Type `mmsys.cpl` → Select the device → Click Properties → Go to the Enhancements tab → Check "Disable all enhancements." 
(Note: this tab might not appear with the Realtek UAD driver; use the Settings app instead.)

**Clean Up Old or Ghost Output Devices** (Mostly cosmetic - it reduces clutter in your device list; see the caveat about disconnected devices in the command table above).
The simplest way is to run **`-CleanGhostEndpoints`**. This tool backs up `MMDevices\Audio`, takes ownership of the `NOTPRESENT` registry keys, and then deletes them. 
These ghost devices are *only found in the registry*; they usually do not show up as removable Plug and Play devices. 
Because of this, `pnputil /enum-devices /disconnected` often shows nothing, and Device Manager's "show hidden devices" will not reveal them. The script removes them by clearing their registry keys. 
To also stop Windows from *using* a device you physically own (like the audio output from an HDMI monitor), disable it in the UI: 
Press `Win+R` → Type `mmsys.cpl` → Go to the Playback tab → Right-click → Select "Show Disabled Devices" and "Show Disconnected Devices" → **Disable** any devices you never use → Set your preferred device as the **Default Device** and **Default Communication Device**.

**Reinstall or Roll Back an Audio Driver** (If the audio output itself is faulty, such as crackling sounds, missing jacks, or phantom devices that will not disappear):
- *For Realtek:* Open Device Manager → Expand "Sound, video and game controllers" → Right-click the Realtek device → Select "Uninstall device" → Tick the box for **"Attempt to remove the driver"** → Restart your computer (Windows will reinstall a clean driver; or you can install an OEM package). 
Alternatively, go to Properties → Driver → Select **Roll Back Driver** if a recent update caused the issue.
- *For NVIDIA HDMI/Virtual Audio:* These are part of the GPU driver. Clean them using **DDU in Safe Mode**, then reinstall the NVIDIA driver with a *Custom install* and uncheck any audio components you do not need.
- In either case, be aware that any saved per-application volumes for that device will reset (a new driver means new endpoint IDs). Adjust your volumes once this is done.

**Bluetooth Absolute Volume (Confirm Before Changing):**
With your Bluetooth device active, gently move the master volume slider. If it springs back or moves in large steps, absolute volume is likely active. In this case, use `-DisableBtAbsoluteVolume` and reboot. 
If the master volume works correctly but only one app has issues, the problem is with that specific app, not Bluetooth. 
After disabling, set the headset's own hardware volume close to maximum once; its buttons will then no longer control the Windows slider (you will have two separate volume controls).

## How to Check if It's Working

- **`Check-Store.bat`** provides a quick visual check. Double-click it. Every app it lists has a saved volume. A Chromium browser *missing* from the list after you set its volume and closed it was most likely started without the launch flags (after a browser update, from a link, or in the background - see above), and `-Status` says so when the browser is running. The other cause is a wrong security label on the store, and that is the only one for a missing Microsoft Store app (ordinary apps still save fine then). `Fix-AudioMixer.cmd` repairs both. (An app only shows up after you adjust its volume and then close it.)
- For a more detailed look, run `.\Fix-AudioMixer.ps1 -Status`. This shows the same list of apps, along with the integrity label `S:(ML;OICI;NW;;;LW)`, Bluetooth settings, Audio Processing Objects (APOs), and the status of various devices.
- To test it, set a media player's volume to around 30%. Close the player completely, then open it again. The volume should still be at 30%.
- Volume settings save when you close an application, and this applies to each output device separately. Browsers require specific flags to save their settings, while Discord handles some of its volume internally and installs each of its versions into a new folder (which starts it at 100% again), making it an unreliable test app.

## What Won't Help (for this issue)

- The **Reset** button in Settings → Sound → Volume mixer will only restore default values; it will not fix the volume saving problem.
- Tools like the audio **troubleshooter**, `sfc /scannow`, or DISM are generally useful for fixing audio issues, but they do not rebuild or relabel the volume store, so they are unlikely to help here.
- As of August 2026, Microsoft has **no official knowledge base article** addressing this issue; it is a problem identified by the user community.

## After Reinstalling or Resetting

A standard, new Windows installation usually retains volume memory. However, systems using debloated images or IoT/LTSC installs might completely lack the store key from the start (as was the case with my machine). Therefore:

1. Keep a copy of this `AudioMixerFix` folder on external or cloud storage, as a system reset will wipe `C:\`.
2. After reinstalling Windows, copy the folder back. Install your applications and browser. Then, run `Fix-AudioMixer.cmd` once. 
This script will detect and create any missing components, such as the store, label, cleaner guard, or browser flags. You can confirm its success by running `-Status`.
3. Set your application volumes once. Each app will save its setting when you close it.

## How to Revert Changes

- To revert browser flags, use `-Revert`. For Bluetooth, use `-EnableBtAbsoluteVolume` and then restart your computer.
- For enhancements, run `-EnableEnhancements` and reboot (it sets the `{1da5d803-d492-4edd-8c23-e0c0ffee7f0e},5` value in the endpoint's `FxProperties` key back to 0); the toggle in Settings does the same. Timestamped `.reg` backups of all affected endpoints are in the `backups\` folder.
- A ghost endpoint removed by `-CleanGhostEndpoints` cannot be brought back from its backup (Windows refuses to create those keys again). Reconnect the device, or reinstall its driver, and Windows registers it anew.
- The other files and registry keys it changes have timestamped copies in `backups\` (or in `%LOCALAPPDATA%\AudioMixerFix\backups`, if the script said it used that folder), including `bleachbit.ini.*`, `PropertyStore.*.reg`, `*.lnk.*.bak`, and `endpoint.*.reg`.
- Three changes have no copy file. For two of them the line that reports the change says what the setting was: an audio service set to Automatic (`... set to Automatic (it was Manual).` - put it back in `services.msc`), and the Bluetooth value (`... written (it was <not set>).`). The third is the store's security label, where there is nothing to put back. 
- Shortcut backups are named `<name>.lnk.<hash>.<timestamp>.bak`. The hash identifies which folder the shortcut came from: Desktop, the Start Menu and the taskbar pin folder routinely hold shortcuts with the *same* file name, so the name alone cannot tell them apart. `backups\shortcut-sources.txt` maps every backup file back to the exact path it was copied from.

## Primary Information Sources

Information came from winutil issues #3294/#2776 (store path and Chromium/integrity split), NirSoft AppAudioConfig (store location), and Microsoft Learn resources: PKEY_AudioEndpoint_Disable_SysFx, PKEY_FX_* APO slots, and Bluetooth AVRCP absolute-volume guidelines. 
Other sources include elevenforum (for BT absolute volume, enhancements, endpoint pruning), Level1Techs (Multimedia store variant, DefaultEndpoint), dechamps/APO README (FxProperties, endpoint GUIDs changing after driver reinstallation), and Microsoft Q&A threads discussing 24H2 mixer resets.

## Maintenance

This utility **will not** be actively maintained, unless it becomes popular for some reason and i'd get requests.

## Optional Add-on: Per-App Volume Booster

`VolumeBooster\AppVolumeBooster.exe` (optional, added 2026-08-23, multi-app update 2026-09-20, audit and rebuild 2026-09-30, tray and automatic boost 2026-10, the slider's zones 2026-12) boosts one or more chosen applications past 100% - up to 500% - and can optionally include Windows system sounds or all audio on the default device. It can sit in the tray, start a chosen app's boost by itself whenever that app plays, and be driven by keyboard shortcuts. While it boosts, its slider shows how far the sound that is playing can go before the limiter starts to round it off. No drivers, no admin rights, nothing installed; if you never run it, it changes nothing.

![The booster window](VolumeBooster/booster-window.png)

Full documentation, including how it interacts with the volume memory this kit protects, is in **VOLUME-BOOSTER.md**.

## Tests

The `tests` folder holds the checks that keep the kit from bringing back a bug it has already had. You do not need it to use the kit. To run them, open PowerShell in the kit folder:

```
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1
```

That takes about four minutes. Add `-Audio` to include the booster's tests, which take about ten more minutes and play a faint tone from a hidden test process. The tests leave the machine as they found it; **tests\README.md** says exactly what they touch and what each one guards.
