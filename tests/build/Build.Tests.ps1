trap { Write-Host ('    FAIL  harness error: ' + $_); $global:AnyFail = $true; continue }
. "$PSScriptRoot\..\lib\TestLib.ps1"
. "$PSScriptRoot\..\lib\AudioRig.ps1"
# The booster has to rebuild on a bare Windows: one .cs file, the C# compiler that ships
# inside .NET Framework 4.x, three references - and warning-clean at level 4, as a 64-bit
# and as a 32-bit build. Everything is built into a scratch folder: the kit's own exe is
# never replaced. Nothing is played.
# The exe that ships has to BE that source, built: every other test compiles the source
# into a scratch folder, so a kit whose exe was never rebuilt after a fix passed them all
# while the file people actually double-click still had the bug (on 2026-09-30 it was a
# week behind its source). Two builds of one source differ only in the time stamp and the
# module id the compiler gives each build; the shipped exe may differ from a fresh build
# only there.
$d = New-TestScratch 'build'
Write-Host ('     compiler: ' + $script:Csc)
$w = New-Build $Rig.Src (Join-Path $d 'AppVolumeBooster.exe') -Warn4
Assert ($w.Count -eq 0) ('AnyCPU build at warning level 4: {0} warning(s)' -f $w.Count)
$w = New-Build $Rig.Src (Join-Path $d 'x86\AppVolumeBooster.exe') -Platform x86 -Warn4
Assert ($w.Count -eq 0) ('32-bit build at warning level 4: {0} warning(s)' -f $w.Count)
$bb = [IO.File]::ReadAllText((Get-KitFile 'VolumeBooster\Build-Booster.cmd'))
Assert ($bb -match [regex]::Escape(($script:CscRefs -join ' '))) 'Build-Booster.cmd uses exactly the same three references'

Write-Host '  -- Build-Booster.cmd itself, from a folder with an ampersand in its name --'
# The script echoed its paths without quotes: from "R&D kit" the [OK] line ended at "...\R"
# and cmd went on to run the rest of the path as a command ('D' is not recognized ...). A
# copy of the script, its pause taken out, builds a copy of the source in a scratch folder of
# that name. The kit's own exe is not touched.
$amp = Join-Path $d 'R&D kit'
New-Item -ItemType Directory -Force -Path $amp | Out-Null
$copy = $bb.Replace("`r`npause`r`n", "`r`necho [PAUSE-REACHED]`r`n")
Assert (-not $copy.Contains("`r`npause`r`n") -and $copy.Contains('[PAUSE-REACHED]')) 'the copy of the script does not wait for a key'
[IO.File]::WriteAllText((Join-Path $amp 'Build-Booster.cmd'), $copy, (New-Object Text.ASCIIEncoding))
Copy-Item -LiteralPath $Rig.Src -Destination (Join-Path $amp 'AppVolumeBooster.cs')
$r = Invoke-Child $env:ComSpec ('/d /s /c "' + (Q (Join-Path $amp 'Build-Booster.cmd')) + '"')
$built = Join-Path $amp 'AppVolumeBooster.exe'
Assert ($r.Code -eq 0 -and (Test-Path -LiteralPath $built) -and $r.Out -match '\[PAUSE-REACHED\]') ('it builds there and ends with exit code 0 (got {0})' -f $r.Code)
Assert ($r.Out.IndexOf('[OK]   Built: "' + $built + '"', [StringComparison]::OrdinalIgnoreCase) -ge 0) 'the [OK] line names the whole path (it stopped at the ampersand)'
Assert ($r.Out -notmatch 'is not recognized') '... and nothing after it is run as a command'

Write-Host '  -- the .NET Framework version it declares --'
# The in-box compiler writes no target framework into an exe, and a program without one is
# run with the behaviour of .NET Framework 4.0 (legacy path handling, none of the
# accessibility work since 4.7.1 ...). The source declares its target itself, in an assembly
# attribute. Asked here of a build of that source - the probe is the booster's source with
# another Main - so the answer is what the runtime makes of it, plus one behaviour that
# depends on it.
$declared = [regex]::Match([IO.File]::ReadAllText($Rig.Src), '(?m)^\[assembly: System\.Runtime\.Versioning\.TargetFramework\("([^"]+)"')
Assert $declared.Success 'the source declares a target framework'
New-Build $Rig.Src (Join-Path $d 'probe.exe') -Main 'AppVolumeBoosterNs.Probes' -Console -Extra @(Join-Path $Rig.Lib 'Probes.cs') | Out-Null
$tf = Join-Path $d 'target.txt'
& (Join-Path $d 'probe.exe') target $tf | Out-Null
$seen = if (Test-Path -LiteralPath $tf) { @([IO.File]::ReadAllLines($tf)) } else { @() }
Write-Host ('     ' + ($seen -join ', '))
Assert ($declared.Success -and $seen -contains ('target=' + $declared.Groups[1].Value)) 'the runtime sees that target in a build of the source'
Assert ($seen -contains 'longPaths=accepted') 'and gives it current behaviour: a path over 260 characters is accepted (with no target declared it is refused, as in .NET Framework 4.0)'

Write-Host '  -- the exe that ships is this source, built --'
$shipSrc = Join-Path $Kit 'VolumeBooster\AppVolumeBooster.cs'
if ($Rig.Src -ne $shipSrc) { Write-Host '     (another source is under test - skipped)' }
else {
    function Get-Diff([byte[]]$x, [byte[]]$y) {
        $r = New-Object System.Collections.Generic.List[int]
        $n = [Math]::Min($x.Length, $y.Length)
        for ($i = 0; $i -lt $n; $i++) { if ($x[$i] -ne $y[$i]) { $r.Add($i) } }
        , $r.ToArray()
    }
    # built the way Build-Booster.cmd builds it: to "AppVolumeBooster.exe.new" (the name goes
    # into the file), with no other switch
    Assert ($bb -match '/out:"%NEW%"' -and $bb -match 'set "NEW=%~dp0AppVolumeBooster\.exe\.new"') 'Build-Booster.cmd still builds to AppVolumeBooster.exe.new (this check builds the same way)'
    New-Build $Rig.Src (Join-Path $d 'one\AppVolumeBooster.exe.new') | Out-Null
    Start-Sleep -Milliseconds 1100          # a different second, so the time stamps differ
    New-Build $Rig.Src (Join-Path $d 'two\AppVolumeBooster.exe.new') | Out-Null
    $a = [IO.File]::ReadAllBytes((Join-Path $d 'one\AppVolumeBooster.exe.new'))
    $b = [IO.File]::ReadAllBytes((Join-Path $d 'two\AppVolumeBooster.exe.new'))
    $shipped = Join-Path $Kit 'VolumeBooster\AppVolumeBooster.exe'
    $s = if (Test-Path -LiteralPath $shipped) { [IO.File]::ReadAllBytes($shipped) } else { New-Object byte[] 0 }
    $pe = [BitConverter]::ToInt32($a, 0x3C)
    $stamp = ($pe + 8)..($pe + 11)                       # the PE header's time stamp
    $own = @((Get-Diff $a $b) | Where-Object { $stamp -notcontains $_ })
    Assert ($a.Length -eq $b.Length -and $own.Count -ge 1 -and ($own[-1] - $own[0]) -lt 16) ('two builds of the same source differ only in the time stamp and one 16-byte id ({0} other bytes, {1} apart)' -f $own.Count, $(if ($own.Count) { $own[-1] - $own[0] } else { 0 }))
    # any 16-byte id that holds every byte that differed lies inside this window
    $lo = $own[-1] - 15; $hi = $own[0] + 15
    $bad = @((Get-Diff $a $s) | Where-Object { $stamp -notcontains $_ -and ($_ -lt $lo -or $_ -gt $hi) })
    $why = if ($s.Length -eq 0) { 'it is missing' } elseif ($s.Length -ne $a.Length) { '{0} bytes, a fresh build has {1}' -f $s.Length, $a.Length } elseif ($bad.Count) { '{0} bytes differ' -f $bad.Count } else { '' }
    Assert ($why -eq '') ('VolumeBooster\AppVolumeBooster.exe is a build of AppVolumeBooster.cs as it is now{0}' -f $(if ($why) { " - it is NOT ($why): run Build-Booster.cmd" } else { '' }))
}
Complete-Test
