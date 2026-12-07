trap { Write-Host ('    FAIL  harness error: ' + $_); $global:AnyFail = $true; continue }
. "$PSScriptRoot\..\lib\TestLib.ps1"
. "$PSScriptRoot\..\lib\AudioRig.ps1"
# The slider's zones: while one app (or all audio) is boosted, the window shows from which
# boost on the sound that is playing has its loudest moments rounded off by the limiter, and
# from which boost on loud passages are squashed. That comes from a tally of sample sizes the
# capture keeps (LevelTally) and the arithmetic on it (LevelView) - and both are checked
# here on made-up sound, with the answers worked out by hand. LevelTest.cs is the booster's
# source with another Main. No audio device is touched and nothing is played, which is why
# this file is in the fast suite. The same run pins what the limiter does above its knee:
# no other test looks at a sample that large.
$d = New-TestScratch 'levels'
New-Build $Rig.Src (Join-Path $d 'leveltest.exe') -Main 'AppVolumeBoosterNs.LevelTest' -Console -Extra @(Join-Path $Rig.Lib 'LevelTest.cs') | Out-Null
$o = Join-Path $d 'levels.txt'
$p = Start-Process (Join-Path $d 'leveltest.exe') -ArgumentList (Q $o) -PassThru -Wait -WindowStyle Hidden
if (Test-Path -LiteralPath $o) { Get-Content -LiteralPath $o | ForEach-Object { Write-Host $_ } } else { Write-Host '  (no report)' }
Assert ($p.ExitCode -eq 0 -and (Test-Path -LiteralPath $o) -and (Get-Content -LiteralPath $o -Raw) -match 'LEVELTEST PASS') ('every check of the arithmetic held (leveltest exit {0})' -f $p.ExitCode)

Write-Host '  -- the capture feeds the tally before the boost --'
# The tally has to see the app's own sound: fed after the gain it would follow the slider, and
# the zones would be worked out from themselves. No run of the tests' player can show which
# it is - at 150% its tone stays below the smallest class either way - so this is read from
# the capture loop itself, comments taken out.
$cs = [IO.File]::ReadAllText($Rig.Src)
$from = $cs.IndexOf('void CaptureLoop(')
$to = if ($from -ge 0) { $cs.IndexOf('void NoteRenderResult(', $from) } else { -1 }
Assert ($from -ge 0 -and $to -gt $from) 'found the capture loop in the source'
if ($from -ge 0 -and $to -gt $from) {
    $loop = [regex]::Replace($cs.Substring($from, $to - $from), '//[^\r\n]*', '')
    $copy = $loop.IndexOf('Marshal.Copy(p, tmp, 0, samples);')
    $add  = $loop.IndexOf('tally.Add(tmp, samples);')
    $gain = $loop.IndexOf('tmp[i] = Native.SoftClip(tmp[i] * g);')
    $push = $loop.IndexOf('ring.Push(tmp, samples);')
    Assert ($copy -ge 0 -and $add -gt $copy -and $gain -gt $add -and $push -gt $gain) 'the packet is copied, tallied, and only then multiplied and handed on'
    Assert (([regex]::Matches($loop, 'tally\.Add\(')).Count -eq 1 -and ([regex]::Matches($loop, 'tally\.Skip\(samples\)')).Count -eq 1) 'tallied once, and a silent packet lets the time pass'
}
Complete-Test
