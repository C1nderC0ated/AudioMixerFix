# Shared by every test. Dot-source it right after the test's own trap line - a trap only
# covers the file it is written in, so each test file carries its own:
#
#   trap { Write-Host ('    FAIL  harness error: ' + $_); $global:AnyFail = $true; continue }
#   . "$PSScriptRoot\..\lib\TestLib.ps1"
#
#   $Kit                      the kit folder (two levels up from this file)
#   Get-KitFile <relative>    a kit file, or the copy an AMF_* variable points at (below)
#   New-TestScratch <tag>     a fresh folder under %TEMP%\AudioMixerFix-tests, removed by
#                             Complete-Test; returned in its 8.3 form (no spaces)
#   $TestKey                  HKCU:\Software\AudioMixerFixTest - the ONLY registry place a
#                             test may write to; removed by Complete-Test
#   Get-ShippedFunction <n>   one function's text out of Fix-AudioMixer.ps1, via the real
#                             parser, so what a test runs is exactly what ships
#   Assert <cond> <what>      one PASS / FAIL line
#   Q <path>                  the path in double quotes, for Start-Process -ArgumentList
#   Complete-Test             cleans up and exits 0 (all passed) or 1
#   Invoke-Child <exe> <arguments> [<variables>]
#                             runs a program with some environment variables of its own
#                             (this process keeps its own); returns its exit code and output
#   Get-StandInEnv <folder>   the variables for a child "started below PowerShell 7": two
#                             module folders named like Windows PowerShell's own that it
#                             cannot load, first in PSModulePath - what 7's copies are to it
#   $Cleanups                 script blocks Complete-Test runs first (the audio rig puts the
#                             booster's crash note back through one)
#
# Any file under test can be swapped for another copy - an older version, or a mutated
# one - without touching the tests. The variables and the files they replace:
#   AMF_PS1    Fix-AudioMixer.ps1               AMF_CMD    Fix-AudioMixer.cmd
#   AMF_BAT    Check-Store.bat                  AMF_CS     VolumeBooster\AppVolumeBooster.cs
#   AMF_README README.md                        AMF_VBDOC  VOLUME-BOOSTER.md
#   AMF_BUILD  VolumeBooster\Build-Booster.cmd

$global:AnyFail = $false
$Kit = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$TestKey = 'HKCU:\Software\AudioMixerFixTest'
$script:AmfVars = @{
    'Fix-AudioMixer.ps1'                = 'AMF_PS1'
    'Fix-AudioMixer.cmd'                = 'AMF_CMD'
    'Check-Store.bat'                   = 'AMF_BAT'
    'VolumeBooster\AppVolumeBooster.cs' = 'AMF_CS'
    'README.md'                         = 'AMF_README'
    'VOLUME-BOOSTER.md'                 = 'AMF_VBDOC'
    'VolumeBooster\Build-Booster.cmd'   = 'AMF_BUILD'
}
$script:AmfShown = @{}
$script:Scratches = New-Object System.Collections.Generic.List[string]
$script:Cleanups = New-Object System.Collections.Generic.List[scriptblock]

function Get-KitFile([string]$relative) {
    $var = $script:AmfVars[$relative]
    if ($var) {
        $other = [Environment]::GetEnvironmentVariable($var)
        if ($other) {
            if (-not (Test-Path -LiteralPath $other)) { throw "$var points at a missing file: $other" }
            if (-not $script:AmfShown[$var]) { Write-Host ('  (testing {0} = {1})' -f $var, $other); $script:AmfShown[$var] = $true }
            return $other
        }
    }
    Join-Path $Kit $relative
}

function New-TestScratch([string]$tag = 't') {
    $d = Join-Path (Join-Path $env:TEMP 'AudioMixerFix-tests') ($tag + '-' + [guid]::NewGuid().ToString('N').Substring(0, 10))
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    $script:Scratches.Add($d)
    # PS 5.1's Start-Process does NOT quote -ArgumentList elements, so a path with a space
    # reaches a child as two arguments (it once made a probe write a stray file named after
    # the first half of a user name). The 8.3 form has no spaces; Q() covers the rest.
    try { (New-Object -ComObject Scripting.FileSystemObject).GetFolder($d).ShortPath } catch { $d }
}

function Q([string]$s) { '"' + $s + '"' }

function Invoke-Child([string]$exe, [string]$arguments, [hashtable]$variables = @{}) {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = $arguments
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.RedirectStandardInput = $true
    foreach ($k in $variables.Keys) { $psi.EnvironmentVariables[$k] = $variables[$k] }
    $p = [Diagnostics.Process]::Start($psi)
    $p.StandardInput.Close()
    # read asynchronously on one side, or a child that fills the other pipe never ends
    $err = $p.StandardError.ReadToEndAsync()
    $out = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    [pscustomobject]@{ Code = $p.ExitCode; Out = ($out + $err.Result) }
}

# A cmd window opened from PowerShell 7 hands 7's module folders on in PSModulePath, ahead of
# Windows PowerShell's own, and Windows PowerShell then finds copies of its built-in modules
# there that it cannot load (Microsoft Learn, about_PSModulePath). PowerShell 7 is not
# needed to test that, and was not on the machine these tests were written on: any module
# folder of that name which Windows PowerShell cannot load does the same to it. These two
# ask for PowerShell 7.0 in their manifests. The children also keep their module cache in
# the scratch folder, so that the made-up modules never enter the user's own.
# A test recognises the failure by its error id, CouldNotAutoloadMatchingModule: that is the
# same in every display language, while the sentence around it ("... was found in the module
# ..., but the module could not be loaded") is translated - and wrapped at the console width.
function Get-StandInEnv([string]$folder) {
    $ascii = New-Object Text.ASCIIEncoding
    $mods = Join-Path $folder 'Modules'
    foreach ($m in @(
            @('Microsoft.PowerShell.Utility', '1DA87E53-152B-403E-98DC-74D7B4D63D59', "'Write-Host', 'Write-Output', 'Get-Date', 'Sort-Object', 'Select-Object', 'New-Object', 'Add-Type', 'Out-String'"),
            @('Microsoft.PowerShell.Management', 'EEFCB906-B326-4E99-9F54-8B4BB6EF3C6D', "'Start-Process', 'Get-Item', 'Get-ItemProperty', 'Set-Content', 'Test-Path', 'Get-ChildItem', 'Join-Path', 'Split-Path', 'Get-Process'"))) {
        $d = Join-Path $mods $m[0]
        New-Item -ItemType Directory -Force -Path $d | Out-Null
        $psd = @('@{', ('GUID="{0}"' -f $m[1]), 'ModuleVersion="7.0.0.0"', 'CompatiblePSEditions = @("Core")', 'PowerShellVersion="7.0"',
                 ('CmdletsToExport = @({0})' -f $m[2]), 'FunctionsToExport = @()', 'AliasesToExport = @()', '}') -join "`r`n"
        [IO.File]::WriteAllText((Join-Path $d ($m[0] + '.psd1')), $psd + "`r`n", $ascii)
    }
    @{
        PSModulePath              = $mods + ';' + [Environment]::GetEnvironmentVariable('PSModulePath')
        PSModuleAnalysisCachePath = Join-Path $folder 'ModuleAnalysisCache'
    }
}

function Get-ShippedFunction([string]$name) {
    $t = $null; $e = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Get-KitFile 'Fix-AudioMixer.ps1'), [ref]$t, [ref]$e)
    $f = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true) | Select-Object -First 1
    if (-not $f) { throw "function $name not found in the script under test" }
    $f.Extent.Text
}

function Assert([bool]$cond, [string]$what) {
    if ($cond) { Write-Host ('    PASS  ' + $what) } else { Write-Host ('    FAIL  ' + $what); $global:AnyFail = $true }
}

function Complete-Test {
    foreach ($c in $script:Cleanups) { try { & $c } catch { Write-Host ('    FAIL  cleanup: ' + $_); $global:AnyFail = $true } }
    foreach ($d in $script:Scratches) { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $TestKey) { Remove-Item -LiteralPath $TestKey -Recurse -Force -ErrorAction SilentlyContinue }
    if ($global:AnyFail) { exit 1 } else { exit 0 }
}
