trap { Write-Host ('    FAIL  harness error: ' + $_); $global:AnyFail = $true; continue }
. "$PSScriptRoot\..\lib\TestLib.ps1"
# Facts written down in more than one place drift apart (pitfall 28 of the windows-shell-dev
# skill: "an accepted-value set stated in more than one place drifts"). Every check below
# pulls the set or the number out of the CODE and compares each copy with it, so a change
# that leaves a copy behind fails here instead of misleading a reader.
$ps1Path = Get-KitFile 'Fix-AudioMixer.ps1'
$ps1    = [IO.File]::ReadAllText($ps1Path)
$bat    = [IO.File]::ReadAllText((Get-KitFile 'Check-Store.bat'))
$readme = [IO.File]::ReadAllText((Get-KitFile 'README.md'))
$vbdoc  = [IO.File]::ReadAllText((Get-KitFile 'VOLUME-BOOSTER.md'))
$cs     = [IO.File]::ReadAllText((Get-KitFile 'VolumeBooster\AppVolumeBooster.cs'))
$t = $null; $e = $null
$ast  = [Management.Automation.Language.Parser]::ParseFile($ps1Path, [ref]$t, [ref]$e)
$help = $ps1.Substring(0, $ps1.IndexOf('[CmdletBinding()]'))
# code without its comments, for the checks on what the code does
$code = @(($ps1 -split "`r?`n") | Where-Object { $_.Trim() -notmatch '^#' } | ForEach-Object { $_ -replace '\s+#\s.*$', '' }) -join "`n"
function Same([string[]]$a, [string[]]$b) { (@($a | Sort-Object -Unique) -join '|') -eq (@($b | Sort-Object -Unique) -join '|') }
function Show([string]$label, [string[]]$set) { Write-Host ('     {0,-20} {1}' -f $label, ($set -join ', ')) }

Write-Host '  -- the two store paths: four copies --'
$storesAst = $ast.Find({ param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$Stores' }, $true)
$fromArray  = @([regex]::Matches($storesAst.Extent.Text, "Reg\s*=\s*'([^']+)'") | ForEach-Object { $_.Groups[1].Value })
$fromHelp   = @([regex]::Matches($help, 'HKCU\\Software\\[^\r\n]*?\\PropertyStore') | ForEach-Object { $_.Value })
$fromBat    = @([regex]::Matches($bat, "'Registry::HKEY_CURRENT_USER\\([^']+)'") | ForEach-Object { 'HKCU\' + $_.Groups[1].Value })
$fromReadme = @([regex]::Matches($readme, '(?m)^\| `(HKCU\\[^`]+)`') | ForEach-Object { $_.Groups[1].Value })
Show '$Stores' $fromArray
Assert ($fromArray.Count -eq 2) ('the script''s $Stores has both variants ({0})' -f $fromArray.Count)
Assert (Same $fromArray $fromHelp)   'the help block at the top of the script lists the same'
Assert (Same $fromArray $fromBat)    'Check-Store.bat lists the same'
Assert (Same $fromArray $fromReadme) 'the README table lists the same'
Assert (($ps1 -match 'this list exists in FOUR places') -and ($bat -match 'change all\s+rem four')) 'both copy notes count four copies'

Write-Host '  -- the switches --'
$declared  = @($ast.ParamBlock.Parameters | Where-Object { $_.StaticType -eq [switch] } | ForEach-Object { $_.Name.VariablePath.UserPath })
$helpUsage = @([regex]::Matches($help, '\.\\Fix-AudioMixer\.ps1 -(\w+)') | ForEach-Object { $_.Groups[1].Value })
$table     = @([regex]::Matches($readme, '(?m)^\| `\.\\Fix-AudioMixer\.ps1 -(\w+)`(?: / `-(\w+)`)?') | ForEach-Object { $_.Groups[1].Value; if ($_.Groups[2].Success) { $_.Groups[2].Value } })
$exclAst   = $ast.Find({ param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$exclusive' }, $true)
$actions   = @([regex]::Matches($exclAst.Extent.Text, "N = '(\w+)'") | ForEach-Object { $_.Groups[1].Value })
$dispatch  = @([regex]::Matches($code, '(?m)^(?:if|elseif)\s+\(\$(\w+)\)\s+\{ Invoke-Step') | ForEach-Object { $_.Groups[1].Value })
Show 'param()' $declared
Assert ($declared.Count -ge 8) ('read the declared switches ({0})' -f $declared.Count)
Assert (Same $declared $helpUsage) 'the USAGE lines at the top of the script name the same switches'
Assert (Same $declared $table) 'the README command table names the same switches'
Assert (Same $declared (@($actions) + 'CheckOnly')) 'the one-action-at-a-time check knows every action switch'
Assert (Same $actions $dispatch) 'and every action switch has its branch in the dispatch'

Write-Host '  -- the browsers the script patches, and the README --'
$exeLine = @($ps1 -split "`r?`n" | Where-Object { $_ -match '^\$BrowserExes\s*=' })
$exes = @(if ($exeLine.Count -eq 1) { [regex]::Matches($exeLine[0], "'([^']+\.exe)'") | ForEach-Object { $_.Groups[1].Value } })
$display = @{ 'thorium.exe' = 'Thorium'; 'chrome.exe' = 'Chrome'; 'msedge.exe' = 'Edge'; 'brave.exe' = 'Brave'
              'vivaldi.exe' = 'Vivaldi'; 'opera.exe' = 'Opera'; 'browser.exe' = 'Yandex Browser'
              'chrome_proxy.exe' = 'Chrome'; 'msedge_proxy.exe' = 'Edge'; 'vivaldi_proxy.exe' = 'Vivaldi' }
$row = @($readme -split "`n" | Where-Object { $_ -match "Chromium's audio sandbox" })
Assert ($exes.Count -ge 1 -and $row.Count -eq 1) ('found the $BrowserExes line ({0} browsers) and the README symptom row' -f $exes.Count)
foreach ($x in $exes) {
    # a new exe without a display name here fails on purpose: add it to $display AND the README
    Assert ($display.ContainsKey($x) -and $row[0].Contains($display[$x])) ('the README names the browser behind {0}' -f $x)
}
# Opera GX has no exe name of its own in the list: its shortcuts point at launcher.exe
Assert ($row.Count -eq 1 -and $row[0].Contains('Opera GX') -and $code -match "launcher\.exe") 'the README names Opera GX, and the script recognises Opera''s launcher.exe'

Write-Host '  -- where backups go --'
$fallback = [regex]::Match($ps1, "Combine\(\`$env:LOCALAPPDATA, '([^']+)'\)").Groups[1].Value
Assert ($fallback -ne '') ('read the fallback folder from Ensure-BackupDir (%LOCALAPPDATA%\{0})' -f $fallback)
Assert ($help.Contains('%LOCALAPPDATA%\' + $fallback)) 'the help block names it'
Assert ($readme.Contains('%LOCALAPPDATA%\' + $fallback)) 'the README names it'

Write-Host '  -- what has no backup file: the help and the README, in three places --'
# The help block, the README's section on the script and its list of how to revert each say
# which changes leave no copy in the backups folder. The revert list said "Two changes" where
# the other two said "Three" - it had left the store's label out. A count is a copy as well.
$noCopy = @(($help + "`n" + $readme) -split "`r?`n" | Where-Object { $_ -match 'have no (backup|copy) file' })
Assert ($noCopy.Count -eq 3) ('found the three places: the help block, the README''s section on the script, its revert list ({0})' -f $noCopy.Count)
$said = @($noCopy | ForEach-Object { [regex]::Match($_, '(\w+) (?:things|settings|changes) have no (?:backup|copy) file').Groups[1].Value })
Show 'they count' $said
Assert ($said.Count -eq 3 -and @($said | Sort-Object -Unique).Count -eq 1) 'all three give the same count (the revert list said Two, the others Three)'
$named = @($noCopy | Where-Object { $_ -match 'service' -and $_ -match 'Bluetooth' -and $_ -match 'security label' })
Assert ($named.Count -eq 3) ('and each names the same three: a service''s start mode, the Bluetooth value, the store''s security label ({0} of 3)' -f $named.Count)
# two of the three are reported with what they were: those are the two lines that print it
Assert (([regex]::Matches($code, '\(it was \{1\}\)')).Count -eq 2) 'the script prints what a setting was in exactly two [OK] lines - the service''s start mode and the Bluetooth value'

Write-Host '  -- file paths are literal ([ and ] are wildcards to -Path) --'
Assert (([regex]::Matches($code, 'Test-Path -LiteralPath \$bk\b')).Count -eq 4) 'the four backup checks use Test-Path -LiteralPath'
Assert (([regex]::Matches($code, 'Get-Item -LiteralPath \$bk\b')).Count -eq 4) '... and Get-Item -LiteralPath'
$plain = @([regex]::Matches($code, '(Test-Path|Get-Item|Get-ChildItem)\s+(-Path\s+)?\$(bk|ini|dll|dirs|_)(?![.\w])') | ForEach-Object { $_.Value })
Assert ($plain.Count -eq 0) ('no file path is read as a wildcard ({0})' -f ($plain -join '; '))

Write-Host '  -- a batch file that starts PowerShell clears PSModulePath first --'
# Started from a PowerShell 7 window, cmd hands 7's module folders on to the Windows
# PowerShell a batch file starts (Launcher and CheckStore run that case). This is the list:
# every batch file in the kit with a PowerShell line has the clearing line above it.
$batches = @(Get-ChildItem -LiteralPath $Kit -Recurse -File | Where-Object { $_.Extension -in '.cmd', '.bat' -and $_.FullName -notlike '*\backups\*' })
$starters = 0
foreach ($b in $batches) {
    $name = $b.FullName.Substring($Kit.Length + 1)
    $src = if ($script:AmfVars.ContainsKey($name)) { Get-KitFile $name } else { $b.FullName }
    $lines = @([IO.File]::ReadAllText($src) -split "`r`n")
    $first = -1; $clear = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($first -lt 0 -and $lines[$i] -match '^\s*powershell(\.exe)?\s') { $first = $i }
        if ($clear -lt 0 -and $lines[$i] -ceq 'set "PSModulePath="') { $clear = $i }
    }
    if ($first -lt 0) { continue }
    $starters++
    Assert ($clear -ge 0 -and $clear -lt $first) ('{0}: clears it before its first PowerShell line' -f $name)
}
Assert ($batches.Count -ge 3 -and $starters -eq 2) ('looked at {0} batch files; {1} of them start PowerShell' -f $batches.Count, $starters)

Write-Host '  -- numbers in VOLUME-BOOSTER.md, recounted from the source --'
$csCode = [regex]::Replace($cs, '//[^\r\n]*', '')
$methods = 0; $covered = 0; $ifaces = 0
foreach ($m in [regex]::Matches($csCode, '\binterface\s+(\w+)\s*\{')) {
    $start = $m.Index + $m.Length; $i = $start; $depth = 1
    while ($depth -gt 0) { $c = $csCode[$i]; if ($c -eq '{') { $depth++ } elseif ($c -eq '}') { $depth-- }; $i++ }
    $decls = @($csCode.Substring($start, $i - 1 - $start) -split ';' | Where-Object { $_ -match '\(' })
    $methods += $decls.Count; $covered += @($decls | Where-Object { $_ -match '\[PreserveSig\]' }).Count; $ifaces++
}
Write-Host ('     {0} COM interfaces, {1} methods, {2} with [PreserveSig]' -f $ifaces, $methods, $covered)
Assert ($methods -gt 0 -and $covered -eq $methods) 'every COM interface method carries [PreserveSig]'
# a plain C# bool in a [ComImport] signature is a 2-byte VARIANT_BOOL against the native
# 4-byte BOOL; it read the right answer only by luck of the padding
$comBlock = $csCode.Substring(0, $csCode.IndexOf('internal static class Native'))
$sigs = @([regex]::Matches($comBlock, '\[PreserveSig\][^;]*;') | ForEach-Object { $_.Value })
$boolSigs = @($sigs | Where-Object { $_ -match '\bbool\b' })
$plain = @($boolSigs | Where-Object { $_ -notmatch 'UnmanagedType\.Bool' })
Assert ($boolSigs.Count -ge 3 -and $plain.Count -eq 0) ('every bool in a COM signature is marshalled as a 4-byte BOOL ({0} bool parameters{1})' -f $boolSigs.Count, $(if ($plain) { '; plain: ' + (($plain | ForEach-Object { $_.Trim() }) -join ' | ') } else { '' }))
Assert ($vbdoc -match ('\b{0} today\b' -f $methods)) ('the doc gives today''s count ({0})' -f $methods)
function Num([string]$pattern) { $g = [regex]::Match($cs, $pattern).Groups[1]; if ($g.Success) { [double]$g.Value } else { [double]::NaN } }
$pad  = Num 'volatile int targetPadFrames = (\d+);'
$step = Num 'int np = targetPadFrames \+ (\d+);'
$cap  = Num 'if \(np > (\d+)\) np = '
$duck = Num 'public const float DUCK = ([0-9.]+)f;'
$maxb = Num 'public const float MAXBOOST = ([0-9.]+)f;'
$pmin = Num 'if \(ms < (\d+)\) ms = '
$pmax = Num 'if \(ms > (\d+)\) ms = '
Assert ($cs.Contains('return targetPadFrames / 48 + 10;')) 'latency is still reported as buffer + 10 ms'
$claims = @(
    ('a real {0} ms buffer' -f ($pad / 48)),
    ('~{0} ms extra latency' -f ($pad / 48 + 10)),
    ('by {0} ms per audible dropout, up to {1} ms (about {2} ms of delay)' -f ($step / 48), ($cap / 48), ($cap / 48 + 10)),
    ('**{0}%**' -f [math]::Round($duck * 100)),
    ('(100-{0}%)' -f [math]::Round($maxb * 100)),
    ('({0}-{1}, default ~{2})' -f $pmin, $pmax, ($pad / 48)),
    ('0-{0}' -f [math]::Floor([int]::MaxValue / 1000))
)
foreach ($c in $claims) { Assert ($vbdoc.Contains($c)) ('the doc says "{0}"' -f $c) }
# the slider's zones: what they are worked out from
$inv = [Globalization.CultureInfo]::InvariantCulture
$knee = Num 'public const float Knee = ([0-9.]+)f;'
$secs = Num 'public const int Seconds = (\d+);'
$some = Num 'SomeShare = ([0-9.]+),'
$much = Num 'MuchShare = ([0-9.]+);'
$per  = Num 'public const int PerDoubling = (\d+);'
$zoneClaims = @(
    ('peaks above {0}% full scale' -f [math]::Round($knee * 100)),
    ('over the last {0} seconds' -f $secs),
    ('begins where that is {0}% of the sound' -f ($some * 100).ToString($inv)),
    ('the red one where it is {0}%' -f ($much * 100).ToString($inv)),
    ('classes about {0}% wide' -f [math]::Round(100 / $per))
)
foreach ($c in $zoneClaims) { Assert ($vbdoc.Contains($c)) ('the doc says "{0}"' -f $c) }

Write-Host '  -- the bytes of every shipped file --'
# cmd needs CRLF to find a label, Windows PowerShell 5.1 reads a BOM-less .ps1 as ANSI, and
# a BOM corrupts a batch file's first line: scripts and sources stay ASCII + CRLF, no BOM.
# The Markdown files are LF, as they have always been.
$scripts = @(Get-ChildItem -LiteralPath $Kit -Recurse -File | Where-Object { $_.Extension -in '.cmd', '.bat', '.ps1', '.cs' })
$wrong = @()
foreach ($f in $scripts) {
    $b = [IO.File]::ReadAllBytes($f.FullName)
    $s = [Text.Encoding]::ASCII.GetString($b)
    $crlf = ([regex]::Matches($s, "`r`n")).Count
    $why = @()
    if ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) { $why += 'BOM' }
    if (@($b | Where-Object { $_ -gt 127 }).Count) { $why += 'non-ASCII' }
    if (([regex]::Matches($s, "`n")).Count -ne $crlf -or ([regex]::Matches($s, "`r")).Count -ne $crlf) { $why += 'not CRLF-only' }
    if (-not $s.EndsWith("`r`n")) { $why += 'no final CRLF' }
    if ($why) { $wrong += ('{0} ({1})' -f $f.FullName.Substring($Kit.Length + 1), ($why -join ', ')) }
}
$names = @($scripts | ForEach-Object { $_.FullName.Substring($Kit.Length + 1) })
$core = 'Fix-AudioMixer.cmd', 'Check-Store.bat', 'Fix-AudioMixer.ps1', 'VolumeBooster\Build-Booster.cmd', 'VolumeBooster\AppVolumeBooster.cs'
Assert (@($core | Where-Object { $names -notcontains $_ }).Count -eq 0) ('checked {0} scripts and sources, the five shipped ones included' -f $scripts.Count)
Assert ($wrong.Count -eq 0) ('all ASCII, CRLF, no BOM{0}' -f $(if ($wrong) { ': ' + ($wrong -join '; ') } else { '' }))
$docs = @(Get-ChildItem -LiteralPath $Kit -Recurse -File -Filter *.md)
$badDocs = @($docs | Where-Object { $b = [IO.File]::ReadAllBytes($_.FullName); ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB) -or (@($b | Where-Object { $_ -eq 13 }).Count -gt 0) } | ForEach-Object { $_.Name })
Assert ($docs.Count -ge 3 -and $badDocs.Count -eq 0) ('{0} Markdown files, LF and no BOM{1}' -f $docs.Count, $(if ($badDocs) { ': ' + ($badDocs -join ', ') } else { '' }))

Write-Host '  -- the .NET Framework version the booster is written for: every copy --'
$tfm = [regex]::Match($cs, '(?m)^\[assembly: System\.Runtime\.Versioning\.TargetFramework\("\.NETFramework,Version=v([\d.]+)", FrameworkDisplayName = "([^"]+)"\)\]')
Assert $tfm.Success 'the source declares its target framework'
$fx = '.NET Framework ' + $tfm.Groups[1].Value
Show 'declared' @($fx)
Assert ($tfm.Success -and $tfm.Groups[2].Value -eq $fx) 'the display name in the declaration says the same version'
Assert ($tfm.Success -and $cs.Substring(0, $cs.IndexOf('using System;')).Contains('Written for ' + $fx)) 'the comment at the top of the source names it'
$exeRow = @($vbdoc -split "`n" | Where-Object { $_.StartsWith('| `VolumeBooster\AppVolumeBooster.exe`') })
Assert ($tfm.Success -and $exeRow.Count -eq 1 -and $exeRow[0].Contains($fx)) 'VOLUME-BOOSTER.md names it in the row for the exe'
$limit = @($vbdoc -split "`n" | Where-Object { $_ -match 'process-loopback capture' -and $_ -match 'only ever been run' })
Assert ($tfm.Success -and $limit.Count -eq 1 -and $limit[0].Contains($fx)) 'and in its limitations'

Write-Host '  -- what the README tells a reader to type --'
$quick = @($readme -split "`n" | Where-Object { $_ -match 'for a complete diagnosis' })
Assert ($quick.Count -eq 1 -and $quick[0] -match 'powershell -NoProfile -ExecutionPolicy Bypass -File \.\\Fix-AudioMixer\.ps1 -Status') 'the Quick Guide''s -Status line uses the launcher''s bypass form (a downloaded copy run as .\Fix-AudioMixer.ps1 is refused by the execution policy)'
$std = @($readme -split "`n" | Where-Object { $_ -match 'standard \(non-admin\) account' -and $_ -match 'per-user steps' })
Assert ($std.Count -eq 1 -and $std[0] -match '-ExecutionPolicy Bypass -File \.\\Fix-AudioMixer\.ps1') 'so does the standard-account note'
Assert ($readme -match '\]\(https://github\.com/C1nderC0ated/AudioMixerFix/releases/latest\)') 'the README links to the latest release'

Write-Host '  -- tests\README.md lists every test file --'
$testsDir = Join-Path $Kit 'tests'
$onDisk = @(Get-ChildItem -LiteralPath $testsDir -Recurse -File -Filter '*.Tests.ps1' | ForEach-Object { $_.Directory.Name + '\' + $_.Name })
$testDoc = [IO.File]::ReadAllText((Join-Path $testsDir 'README.md'))
$inTable = @([regex]::Matches($testDoc, '(?m)^\| `(\w+\\\w+\.Tests\.ps1)`') | ForEach-Object { $_.Groups[1].Value })
$missing = @($onDisk | Where-Object { $inTable -notcontains $_ })
$stale = @($inTable | Where-Object { $onDisk -notcontains $_ })
Assert ($onDisk.Count -ge 20) ('found the test files ({0})' -f $onDisk.Count)
Assert ($missing.Count -eq 0) ('every one has a row in the table{0}' -f $(if ($missing) { ' - missing: ' + ($missing -join ', ') } else { '' }))
Assert ($stale.Count -eq 0 -and $inTable.Count -eq $onDisk.Count) ('and every row names a file that exists, once{0}' -f $(if ($stale) { ' - no such file: ' + ($stale -join ', ') } else { '' }))

Complete-Test
