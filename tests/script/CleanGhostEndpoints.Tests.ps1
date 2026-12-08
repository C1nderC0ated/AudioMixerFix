trap { Write-Host ('    FAIL  harness error: ' + $_); $global:AnyFail = $true; continue }
. "$PSScriptRoot\..\lib\TestLib.ps1"
. "$PSScriptRoot\..\lib\ScriptStubs.ps1"
# -CleanGhostEndpoints stops both audio services, removes keys, and starts the services
# again. Whatever happens in between, they must come back, and the summary may only claim
# what happened. The step reads a fake device tree under the test key (never the real
# MMDevices); RegDel, reg.exe and the service cmdlets are stubs.
$Elevated = $true; $CheckOnly = $false
$BackupDir = New-TestScratch 'bk'
function Ensure-BackupDir { }
function Initialize-RegDel { }
# Audiosrv is running, and one vendor service that depends on it was running too
function Get-Service { param([string]$Name, [switch]$DependentServices, $ErrorAction)
    if ($DependentServices) { return @([pscustomobject]@{ Name = 'FakeVendorAudio'; Status = 'Running' }, [pscustomobject]@{ Name = 'FakeIdle'; Status = 'Stopped' }) }
    [pscustomobject]@{ Name = $Name; Status = 'Running' }
}
foreach ($f in 'Get-RunningAudioDependents', 'Start-AudioDependents') { . ([scriptblock]::Create((Get-ShippedFunction $f))) }

$root = "$TestKey\ghosts"
function New-Ghost {
    New-Item -Path "$root\Render\{ghost}\Properties" -Force | Out-Null
    New-ItemProperty -Path "$root\Render\{ghost}" -Name DeviceState -Value 4 -PropertyType DWord -Force | Out-Null
    New-Item -Path "$root\Capture" -Force | Out-Null
}
New-Ghost
$fake = (Get-ShippedFunction 'Clean-GhostEndpoints').
    Replace("'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render'", "'$root\Render'").
    Replace("'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Capture'", "'$root\Capture'")
Assert (([regex]::Matches($fake, [regex]::Escape($root))).Count -eq 2) 'both device roots point at the fake tree, not the real MMDevices'
. ([scriptblock]::Create($fake))
# RegDel stub: "ok" removes nothing (so the fake ghost survives and every run ends in the
# "removed none" branch), "fail" returns an error, "throw" fails in a way nobody anticipated
# PutBack is counted, and says "OK" or - as the real one does - how many keys it could not
# put back; with BackThrows it fails in a way nobody anticipated
Add-Type -TypeDefinition 'public static class RegDel { public static string Mode = "ok"; public static int Calls; public static int PutBacks; public static string Left = "OK"; public static bool BackThrows; public static string Delete(string s) { Calls++; if (Mode == "throw") throw new System.InvalidOperationException("stub: unexpected failure in RegDel"); if (Mode == "fail") return "delete-err:5"; return "OK"; } public static string PutBack() { PutBacks++; if (BackThrows) throw new System.InvalidOperationException("stub: PutBack failed"); return Left; } }'
function reg.exe { $global:Calls.Add('reg.exe ' + ($args -join ' ')); if ($args[0] -eq 'export') { Set-Content -LiteralPath $args[2] -Value 'x' }; $global:LASTEXITCODE = 0 }
function Run-Step([string[]]$FailStart = @()) {
    if (-not (Test-Path "$root\Render\{ghost}")) { New-Ghost }
    Reset-Log; $global:FailStart = $FailStart
    $script:threw = $null
    try { Clean-GhostEndpoints } catch { $script:threw = $_.Exception.Message }
}
function Summary { @($global:Reports | Where-Object { $_ -match 'ghost endpoint\(s\)' }) -join ' | ' }

Write-Host '  -- AudioEndpointBuilder will not start again --'
Run-Step -FailStart @('AudioEndpointBuilder')
Assert ((Count-Reports '`[FAIL`] Could not restart AudioEndpointBuilder*') -eq 1) 'the failed restart is a FAIL'
Assert ((Summary) -notmatch 'audio services restarted') 'the summary does not claim the services restarted'

Write-Host '  -- both start again --'
Run-Step
Assert ((Summary) -match 'audio services restarted') 'the normal case still says restarted'
Assert (($global:Calls.IndexOf('Start-Service FakeVendorAudio')) -gt ($global:Calls.IndexOf('Start-Service Audiosrv')) -and $global:Calls -notcontains 'Start-Service FakeIdle') 'the service that depends on Audiosrv and was running is started again too (it used to stay down until a reboot)'
Assert ((Count-Reports '`[INFO`] A removed device that is connected again gets a fresh entry*cannot simply be imported again*') -eq 1 -and (Count-Reports '*To restore, import*') -eq 0) 'the closing line no longer promises a restore by .reg import (administrators cannot create keys there)'

Write-Host '  -- a removal that fails: the entry''s owner and permissions are put back --'
# The removal takes the entry over (Administrators as owner, full control). When it then
# failed, that was how the entry stayed, and the line said so. What PutBack really does to
# a key is GhostKeySecurity's subject; here it is the step's side: it asks, and it reports.
[RegDel]::Mode = 'fail'; [RegDel]::PutBacks = 0; [RegDel]::Left = 'OK'
Run-Step
Assert ([RegDel]::PutBacks -eq 1) 'the entry that could not be removed is handed to PutBack, once'
Assert ((Count-Reports '`[WARN`] could not remove*delete-err:5*what is left of it has its owner and permissions back as they were') -eq 1 -and (Count-Reports '*are not put back*') -eq 0) 'the line says they are back (it said "changed in the attempt and are not put back")'
[RegDel]::Left = '2'
Run-Step
Assert ((Count-Reports '`[FAIL`] could not remove*delete-err:5*could not be put back on 2 of its keys') -eq 1 -and (Count-Reports '`[WARN`] could not remove*') -eq 0) 'where that does not work it is a [FAIL] that says on how many keys'
[RegDel]::Left = 'OK'; [RegDel]::BackThrows = $true
Run-Step
Assert ($null -eq $script:threw -and (Count-Reports '`[FAIL`] could not remove*delete-err:5*could not be put back on some of its keys') -eq 1) 'and when PutBack itself fails, the step goes on and says "on some of its keys"'
Assert ((Summary) -match 'audio services restarted') '... and still reaches its summary'
[RegDel]::BackThrows = $false; [RegDel]::Mode = 'ok'

Write-Host '  -- a ghost the user had disabled before it went away (DeviceState 0x10000004) --'
New-Item -Path "$root\Render\{ghost2}\Properties" -Force | Out-Null
New-ItemProperty -Path "$root\Render\{ghost2}" -Name DeviceState -Value 0x10000004 -PropertyType DWord -Force | Out-Null
Run-Step
Assert ((Count-Reports '`[INFO`] 2 ghost endpoint(s):') -eq 1) 'it is found (the exact comparison with 4 missed it)'
Remove-Item -LiteralPath "$root\Render\{ghost2}" -Recurse -Force

Write-Host '  -- the preview, in an ordinary (not elevated) window --'
$Elevated = $false; $CheckOnly = $true
Run-Step
Assert ((Count-Reports '`[FAIL`]*') -eq 0 -and (Count-Reports '`[INFO`] CheckOnly - not removing.') -eq 1 -and (Count-Reports '`[INFO`] 1 ghost endpoint(s):') -eq 1) '-CheckOnly lists the ghosts without admin rights (it used to be refused with [FAIL])'
$CheckOnly = $false
Run-Step
Assert ((Count-Reports '`[FAIL`] Requires admin*Re-run this command from an elevated PowerShell window.') -eq 1 -and @($global:Calls | Where-Object { $_ -like 'Stop-Service*' }).Count -eq 0) 'the real run refuses without elevation, and points at the command, not at the launcher'
$Elevated = $true

Write-Host '  -- a removal fails in a way nobody anticipated (RegDel throws) --'
[RegDel]::Mode = 'throw'; [RegDel]::PutBacks = 0
Run-Step
Assert ($null -ne $script:threw) ('the step did stop there ({0})' -f $script:threw)
Assert ($script:threw -match 'stub: unexpected failure in RegDel' -and [RegDel]::PutBacks -eq 1) 'with the error it was stopped by - and the entry was handed to PutBack first'
Assert (($global:Calls.IndexOf('Start-Service AudioEndpointBuilder')) -gt ($global:Calls.IndexOf('Stop-Service AudioEndpointBuilder'))) 'AudioEndpointBuilder was started again anyway'
Assert ($global:Calls -contains 'Start-Service Audiosrv') '... and Audiosrv, which was running before'

[RegDel]::Left = '2'
Run-Step
Assert ($script:threw -match 'stub: unexpected failure in RegDel' -and (Count-Reports '`[FAIL`]*its owner and permissions were changed in the attempt and could not be put back on 2 of its keys') -eq 1) 'a put-back that does not work there gets a [FAIL] line of its own, and the step still stops with the first error'
[RegDel]::Left = 'OK'; [RegDel]::BackThrows = $true
Run-Step
Assert ($script:threw -match 'stub: unexpected failure in RegDel' -and (Count-Reports '`[FAIL`]*could not be put back on some of its keys') -eq 1) '... also when PutBack fails as well: "on some of its keys", and still the first error'
[RegDel]::BackThrows = $false

Write-Host '  -- the fallback delete fails and reg.exe writes an error line (a real process) --'
# Windows PowerShell 5.1 under $ErrorActionPreference = 'Stop' turns a REDIRECTED stderr
# line of a native command into a terminating error. A PowerShell function cannot write
# native stderr, so this uses a small compiled reg.exe, first on PATH.
Remove-Item -LiteralPath function:\reg.exe
$stubDir = New-TestScratch 'regstub'
$stubLog = Join-Path $stubDir 'calls.txt'
Add-Type -OutputType ConsoleApplication -OutputAssembly (Join-Path $stubDir 'reg.exe') -TypeDefinition @'
using System; using System.IO;
public static class RegStub {
    public static int Main(string[] a) {
        string log = Environment.GetEnvironmentVariable("AMF_REGSTUB_LOG");
        if (log != null) File.AppendAllText(log, string.Join(" ", a) + "\r\n");
        if (a.Length > 2 && a[0].ToLowerInvariant() == "export") { File.WriteAllText(a[2], "Windows Registry Editor Version 5.00\r\n"); return 0; }
        if (a.Length > 0 && a[0].ToLowerInvariant() == "delete") { Console.Error.WriteLine("ERROR: Access is denied."); return 1; }
        return 0;
    }
}
'@
$env:AMF_REGSTUB_LOG = $stubLog
$env:PATH = $stubDir + ';' + $env:PATH
$ErrorActionPreference = 'Stop'          # as in the shipped script
[RegDel]::Mode = 'fail'
Run-Step
$ErrorActionPreference = 'Continue'
$stubCalls = if (Test-Path -LiteralPath $stubLog) { @(Get-Content -LiteralPath $stubLog) } else { @() }
Assert (@($stubCalls | Where-Object { $_ -like 'delete *{ghost}* /f' }).Count -eq 1) 'the compiled stub really ran the fallback delete'
Assert ($null -eq $script:threw) ('the step was not aborted by the error line ({0})' -f $script:threw)
Assert ((Count-Reports '`[WARN`] could not remove*delete-err:5*') -eq 1) 'the removal that failed is reported as such'
Assert ($global:Calls -contains 'Start-Service AudioEndpointBuilder' -and $global:Calls -contains 'Start-Service Audiosrv') 'both services were started again'

Write-Host '  -- nowhere else can the same thing happen --'
$src = [IO.File]::ReadAllText((Get-KitFile 'Fix-AudioMixer.ps1'))
$code = @(($src -split "`r?`n") | Where-Object { $_.Trim() -notmatch '^#' } | ForEach-Object { $_ -replace '\s+#\s.*$', '' })
$redirects = @($code | Where-Object { $_ -match '2>\$null|2>&1' })
Assert ($redirects.Count -ge 1) ('found the stderr redirects in the code ({0})' -f $redirects.Count)
Assert (@($redirects | Where-Object { $_ -notmatch "ErrorActionPreference = 'Continue'" }).Count -eq 0) 'no stderr redirect on a native command runs under the Stop preference'

Complete-Test
