trap { Write-Host ('    FAIL  harness error: ' + $_); $global:AnyFail = $true; continue }
. "$PSScriptRoot\..\lib\TestLib.ps1"
# A wrong command line exits 2 and says what was wrong (README: "2 the command line itself
# was wrong"). A misspelled switch used to be rejected by PowerShell itself, before the
# script ran, with exit 1 - the code that means "a fix failed". Every case here stops
# before the first step, so these runs of the real script change nothing.
$ps1 = Get-KitFile 'Fix-AudioMixer.ps1'
$t = $null; $e = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($ps1, [ref]$t, [ref]$e)
$declared = @($ast.ParamBlock.Parameters | Where-Object { $_.StaticType -eq [switch] } | ForEach-Object { '-' + $_.Name.VariablePath.UserPath })
Write-Host ('     switches in param(): ' + ($declared -join ' '))
Assert ($declared.Count -ge 8) ('read the declared switches ({0})' -f $declared.Count)
function Invoke-Script([string[]]$a) {
    $o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps1 @a 2>&1 | Out-String
    [pscustomobject]@{ Code = $LASTEXITCODE; Out = $o }
}

Write-Host '  -- a misspelled switch --'
$r = Invoke-Script @('-Statuss')
Assert ($r.Code -eq 2) ('exit code 2 (got {0})' -f $r.Code)
Assert ($r.Out -match '\[FAIL\] Unknown argument\(s\): -Statuss\.') 'the [FAIL] names it'
$listed = if ($r.Out -match 'Valid switches: ([^\r\n]+)\.') { @($Matches[1] -split ' ') } else { @() }
Assert (($listed.Count -eq $declared.Count) -and (@($declared | Where-Object { $listed -notcontains $_ }).Count -eq 0)) 'and lists exactly the switches the script declares'

Write-Host '  -- a stray extra word --'
$r = Invoke-Script @('-Status', 'extra')
Assert ($r.Code -eq 2 -and $r.Out -match 'Unknown argument\(s\): extra\.') ('exit code 2, naming it (got {0})' -f $r.Code)

Write-Host '  -- two action switches at once --'
$r = Invoke-Script @('-Status', '-Revert')
Assert ($r.Code -eq 2 -and $r.Out -match 'Mutually exclusive switches: -Status, -Revert') ('exit code 2, naming both (got {0})' -f $r.Code)

Write-Host '  -- started by a 32-bit PowerShell --'
# A 32-bit PowerShell sees no audio endpoints (a different view of HKLM\SOFTWARE), so the
# script hands the run to the 64-bit one - with its arguments, and passing on its exit code.
$ps32 = Join-Path $env:WINDIR 'SysWOW64\WindowsPowerShell\v1.0\powershell.exe'
if ([Environment]::Is64BitOperatingSystem -and (Test-Path -LiteralPath $ps32)) {
    $o = & $ps32 -NoProfile -ExecutionPolicy Bypass -File $ps1 -Status -Revert 2>&1 | Out-String
    $rc = $LASTEXITCODE
    Assert ($o -match 'continuing in the 64-bit one') 'it says that it hands over'
    Assert ($rc -eq 2 -and $o -match 'Mutually exclusive switches: -Status, -Revert') ('the 64-bit run got the same arguments, and its exit code comes back (got {0})' -f $rc)
    $o = & $ps32 -NoProfile -ExecutionPolicy Bypass -File $ps1 -Statuss 2>&1 | Out-String
    Assert ($LASTEXITCODE -eq 2 -and $o -match 'Unknown argument\(s\): -Statuss\.') 'an unknown argument is passed on too'
    $o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps1 -Statuss 2>&1 | Out-String
    Assert ($o -notmatch 'continuing in the 64-bit one') 'a 64-bit PowerShell just runs it'
} else { Write-Host '     (no 32-bit PowerShell on this machine - skipped)' }

Write-Host '  -- started by a Windows PowerShell that inherited PowerShell 7''s module folders (a stand-in) --'
# In a cmd window opened from PowerShell 7 the script's own cmdlets could not be loaded, and
# the run ended in PowerShell's raw error at its first Join-Path, with exit code 1. The
# script now puts its own modules folder first before it uses a cmdlet.
$standIn = Get-StandInEnv (New-TestScratch 'ps7')
$exe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
$r = Invoke-Child $exe '-NoProfile -Command "Write-Host reached"' $standIn
Assert ($r.Code -ne 0 -and $r.Out -match 'CouldNotAutoloadMatchingModule' -and $r.Out -notmatch '(?m)^reached') 'the stand-in does what 7''s folders do: a plain PowerShell line below it cannot use Write-Host'
$r = Invoke-Child $exe ('-NoProfile -ExecutionPolicy Bypass -File ' + (Q $ps1) + ' -Statuss') $standIn
Assert ($r.Code -eq 2 -and $r.Out -match '\[FAIL\] Unknown argument\(s\): -Statuss\.' -and $r.Out -notmatch 'CouldNotAutoloadMatchingModule') ('the script still reaches its own argument check, exit code 2 (got {0})' -f $r.Code)
# What the script does to its own module path, in a child of each kind: nothing on a normal
# start, and its own modules folder first below the stand-in. (The probe prints with .NET
# only - below the stand-in no cmdlet can be relied on.) A 32-bit PowerShell finds its own
# folder in the list as "system32": not knowing that name, the first version of this
# reordered the path on every 32-bit start.
$fn = $null
try { $fn = Get-ShippedFunction 'Set-OwnModulesFirst' } catch { }
Assert ($null -ne $fn) 'the script has a function for it'
if ($fn) {
    $probe = Join-Path (New-TestScratch 'modpath') 'probe.ps1'
    $body = @('$before = $env:PSModulePath', $fn, 'Set-OwnModulesFirst',
        '[Console]::WriteLine(''changed='' + (-not [string]::Equals($env:PSModulePath, $before, [StringComparison]::Ordinal)))',
        '[Console]::WriteLine(''first='' + $env:PSModulePath.Split([char]59)[0])') -join "`r`n"
    [IO.File]::WriteAllText($probe, $body + "`r`n", (New-Object Text.ASCIIEncoding))
    $normal = @{ PSModulePath = [Environment]::GetEnvironmentVariable('PSModulePath') }
    $kinds = @(, @('64-bit', $exe, 'System32'))
    if ([Environment]::Is64BitOperatingSystem -and (Test-Path -LiteralPath $ps32)) { $kinds += , @('32-bit', $ps32, 'SysWOW64') }
    foreach ($k in $kinds) {
        $o = (Invoke-Child $k[1] ('-NoProfile -ExecutionPolicy Bypass -File ' + (Q $probe)) $normal).Out
        Assert ($o -match '(?m)^changed=False') ('{0}, a normal start: the module path is left as it is' -f $k[0])
        $o = (Invoke-Child $k[1] ('-NoProfile -ExecutionPolicy Bypass -File ' + (Q $probe)) $standIn).Out
        $first = if ($o -match '(?m)^first=(.*)$') { $Matches[1].Trim() } else { '' }
        Assert ($o -match '(?m)^changed=True' -and $first -like ('*\' + $k[2] + '\WindowsPowerShell\v1.0\Modules')) ('{0}, below the stand-in: its own modules folder comes first ({1})' -f $k[0], $first)
    }
}
if ([Environment]::Is64BitOperatingSystem -and (Test-Path -LiteralPath $ps32)) {
    $r = Invoke-Child $ps32 ('-NoProfile -ExecutionPolicy Bypass -File ' + (Q $ps1) + ' -Statuss') $standIn
    Assert ($r.Code -eq 2 -and $r.Out -match 'continuing in the 64-bit one' -and $r.Out -match 'Unknown argument\(s\): -Statuss\.' -and $r.Out -notmatch 'CouldNotAutoloadMatchingModule') ('and from the 32-bit PowerShell, through the hand-over (got {0})' -f $r.Code)
}

Complete-Test
