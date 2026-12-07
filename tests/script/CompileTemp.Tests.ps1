trap { Write-Host ('    FAIL  harness error: ' + $_); $global:AnyFail = $true; continue }
. "$PSScriptRoot\..\lib\TestLib.ps1"
# The two helper types the script compiles with Add-Type - the one that reads and sets the
# store's integrity label, and the one behind -CleanGhostEndpoints - have to build on a PC
# whose temp folder has a character outside the system's ANSI code page: a user name in
# another alphabet. The C# compiler works in the temp folder and cannot use such a path, so
# Add-Type failed with "The filename, directory name, or volume label syntax is incorrect".
# The label could then be neither read nor applied: -Status and the default fix's store step
# both ended in a [FAIL].
# The shipped functions run here, in a child PowerShell whose TMP and TEMP point at a scratch
# folder named in another alphabet. The folder the script compiles in for such a case is
# pointed at a scratch folder as well: its own is under %SystemRoot%\Temp, where a test
# must not write. The two types are only compiled - neither is ever called.
$ansi = [Text.Encoding]::Default
$names = @(
    (-join [char[]](0x0422, 0x0435, 0x0441, 0x0442)),      # Cyrillic
    (-join [char[]](0x03A9, 0x03BC, 0x03AD, 0x03B3, 0x03B1)),   # Greek
    (-join [char[]](0x6E2C, 0x8A66))                       # CJK
)
$odd = @($names | Where-Object { -not [string]::Equals($ansi.GetString($ansi.GetBytes($_)), $_, [StringComparison]::Ordinal) } | Select-Object -First 1)
$scratch = New-TestScratch 'compile'

# the functions as they ship; Add-KitType is the fix, so a version from before it has none
$parts = @()
foreach ($f in 'Add-KitType', 'Initialize-RegLabel', 'Initialize-RegDel') {
    try { $parts += (Get-ShippedFunction $f) } catch { if ($f -ne 'Add-KitType') { throw } }
}
Assert ($parts.Count -ge 2) ('took the functions out of the script under test ({0})' -f $parts.Count)
$driver = Join-Path $scratch 'driver.ps1'
$body = @(
    'param([string]$Root)',
    '$ErrorActionPreference = ''Stop''',
    '$CompileRoot = $Root',
    ($parts -join "`r`n"),
    '$before = $env:TMP',
    'try { Initialize-RegLabel; Initialize-RegDel } catch { Write-Output (''ERROR '' + $_.Exception.Message) }',
    'Write-Output (''RegLabel='' + [bool](''RegLabel'' -as [type]))',
    'Write-Output (''RegDel='' + [bool](''RegDel'' -as [type]))',
    'Write-Output (''tmpRestored='' + [string]::Equals($env:TMP, $before, [StringComparison]::Ordinal))',
    'Write-Output (''left='' + @(Get-ChildItem -LiteralPath $Root -Force).Count)'
) -join "`r`n"
[IO.File]::WriteAllText($driver, $body + "`r`n", (New-Object Text.ASCIIEncoding))
$exe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
function Invoke-Driver([string]$temp) {
    $root = Join-Path $scratch ('root-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Force -Path $root | Out-Null
    $vars = @{}
    if ($temp) { $vars['TMP'] = $temp; $vars['TEMP'] = $temp }
    (Invoke-Child $exe ('-NoProfile -ExecutionPolicy Bypass -File ' + (Q $driver) + ' ' + (Q $root)) $vars).Out
}

Write-Host '  -- an ordinary temp folder --'
$o = Invoke-Driver ''
Assert ($o -match '(?m)^RegLabel=True' -and $o -match '(?m)^RegDel=True' -and $o -notmatch '(?m)^ERROR') 'both helper types compile'
Assert ($o -match '(?m)^left=0') 'and nothing is left in the folder kept for the other case'

Write-Host ('  -- a temp folder with a name outside the ANSI code page ({0}) --' -f $ansi.CodePage)
if ($odd.Count -eq 0) { Write-Host '     (this code page holds every name tried, so the case cannot arise here - skipped)' }
else {
    $temp = Join-Path $scratch $odd[0]
    New-Item -ItemType Directory -Force -Path $temp | Out-Null
    $o = Invoke-Driver $temp
    $err = if ($o -match '(?m)^ERROR (.*)$') { ' - ' + $Matches[1].Trim() } else { '' }
    Assert ($o -match '(?m)^RegLabel=True' -and $o -match '(?m)^RegDel=True') ('both helper types compile there too{0}' -f $err)
    Assert ($o -match '(?m)^tmpRestored=True') 'TMP is what it was again afterwards'
    Assert ($o -match '(?m)^left=0') 'and the folder they were compiled in is gone'
    Assert (@(Get-ChildItem -LiteralPath $temp -Force).Count -eq 0) 'nothing was left in the temp folder either'
}

Complete-Test
