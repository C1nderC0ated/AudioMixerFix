trap { Write-Host ('    FAIL  harness error: ' + $_); $global:AnyFail = $true; continue }
. "$PSScriptRoot\..\lib\TestLib.ps1"
# -CleanGhostEndpoints can delete an endpoint's keys only after making Administrators their
# owner and giving them full control: as Windows secures those keys, an administrator may
# read them and set values in them, no more. A removal that then failed left every key of
# the entry with the new owner and the new permissions - the run said so, and that was all.
# The helper (RegDel) now records each key's owner and permission list before it changes
# them, and PutBack writes both back on whatever is still there.
#
# This is the real helper, compiled from the script under test with one change: its root is
# HKEY_CURRENT_USER instead of HKEY_LOCAL_MACHINE, so it can reach nothing but the tree made
# here, under the test key. That tree is secured the way an endpoint is (read on the machine
# this was written on, build 26100): SYSTEM as the owner, an auto-inherited permission list,
# administrators allowed to read and to set values only - plus one key with a protected list
# and one with a plain one, to cover the flags. What the keys look like before and after is
# read by a second helper of the test's own, not by the one under test.
# Needs an elevated window: making SYSTEM the owner of a key takes a privilege. Without one
# only the checks on the source run. If a run is killed half-way, keys that belong to SYSTEM
# stay under the test key; the next elevated run of this file removes them first.
$fn = Get-ShippedFunction 'Initialize-RegDel'
$m = [regex]::Match($fn, "(?s)@'\r?\n(.*?)\r?\n'@")
Assert $m.Success 'took the helper''s C# source out of the script under test'
$src = $m.Groups[1].Value

Write-Host '  -- read from the source --'
$iGrant = $src.IndexOf('static void Grant(string sub)')
$iRec = if ($iGrant -ge 0) { $src.IndexOf('_was.Add(', $iGrant) } else { -1 }
$iOwn = if ($iGrant -ge 0) { $src.IndexOf('RegSetKeySecurity(h,1,_owner)', $iGrant) } else { -1 }
Assert ($iGrant -ge 0 -and $iRec -gt $iGrant -and $iOwn -gt $iRec) 'Grant records a key''s owner and permissions before it changes either'
$hasPutBack = $src -match 'public static string PutBack\(\)'
Assert $hasPutBack 'the helper has a PutBack'
$rootText = 'new IntPtr(unchecked((int)0x80000002))'
$hkcu = $src.Replace($rootText, 'new IntPtr(unchecked((int)0x80000001))')
Assert (([regex]::Matches($src, [regex]::Escape($rootText))).Count -eq 1 -and $hkcu -ne $src) 'the helper has one root, and for this test it is HKEY_CURRENT_USER'
if (-not $hasPutBack -or $hkcu -eq $src) { Complete-Test }

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host '     (this window is not elevated: a key cannot be given SYSTEM as its owner here, so the helper itself was not run - skipped)'
    Complete-Test
}

Add-Type -TypeDefinition $hkcu
# The test's own eyes and hands: reads a key's owner and permission list as text, gives a
# key the owner and the list of an SDDL string, and switches a privilege of this process on
# or off. Nothing here is taken from the helper.
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class KeySec {
  [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
  [DllImport("advapi32.dll", SetLastError=true)] static extern bool OpenProcessToken(IntPtr h, int a, out IntPtr t);
  [DllImport("advapi32.dll", SetLastError=true, CharSet=CharSet.Unicode)] static extern bool LookupPrivilegeValue(string s, string n, out long l);
  [StructLayout(LayoutKind.Sequential, Pack=4)] struct TP { public int Count; public long Luid; public int Attr; }
  [DllImport("advapi32.dll", SetLastError=true)] static extern bool AdjustTokenPrivileges(IntPtr t, bool d, ref TP n, int l, IntPtr p, IntPtr r);
  [DllImport("advapi32.dll", CharSet=CharSet.Unicode)] static extern int RegOpenKeyEx(IntPtr h, string s, int o, int sam, out IntPtr r);
  [DllImport("advapi32.dll")] static extern int RegCloseKey(IntPtr h);
  [DllImport("advapi32.dll", CharSet=CharSet.Unicode)] static extern int RegEnumKeyEx(IntPtr h, int i, StringBuilder n, ref int cch, IntPtr r, StringBuilder c, IntPtr cc, IntPtr ft);
  [DllImport("advapi32.dll")] static extern int RegSetKeySecurity(IntPtr h, int si, byte[] sd);
  [DllImport("advapi32.dll")] static extern int RegGetKeySecurity(IntPtr h, int si, byte[] sd, ref int cb);
  [DllImport("advapi32.dll", CharSet=CharSet.Unicode)] static extern int RegDeleteTree(IntPtr h, string s);
  [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool ConvertStringSecurityDescriptorToSecurityDescriptor(string s, int rev, out IntPtr psd, out int sz);
  [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool ConvertSecurityDescriptorToStringSecurityDescriptor(byte[] sd, int rev, int si, out IntPtr str, out int len);
  [DllImport("kernel32.dll")] static extern IntPtr LocalFree(IntPtr p);
  static readonly IntPtr HKCU = new IntPtr(unchecked((int)0x80000001));
  const int WRITE_OWNER=0x00080000, WRITE_DAC=0x00040000, READ_CONTROL=0x00020000, KEY_ENUM=0x0008;
  // switches one privilege of this process on or off; true when the token then has it that way
  public static bool Privilege(string n, bool on){
    IntPtr t; long l;
    if(!OpenProcessToken(GetCurrentProcess(),0x28,out t) || !LookupPrivilegeValue(null,n,out l)) return false;
    TP tp; tp.Count=1; tp.Luid=l; tp.Attr=on ? 2 : 0;
    return AdjustTokenPrivileges(t,false,ref tp,0,IntPtr.Zero,IntPtr.Zero) && Marshal.GetLastWin32Error()==0;
  }
  static void Priv(){ Privilege("SeTakeOwnershipPrivilege",true); Privilege("SeRestorePrivilege",true); }
  static byte[] FromSddl(string sddl){ IntPtr p; int sz; if(!ConvertStringSecurityDescriptorToSecurityDescriptor(sddl,1,out p,out sz)) return null; byte[] b=new byte[sz]; Marshal.Copy(p,b,0,sz); LocalFree(p); return b; }
  // owner and permission list as text, then the descriptor's control word: "O:..D:..  [0x8404]"
  public static string Show(string sub){
    IntPtr h; int rc=RegOpenKeyEx(HKCU,sub,0,READ_CONTROL,out h);
    if(rc!=0) return rc==2 ? "gone" : "cannot read (" + rc + ")";
    int cb=0; RegGetKeySecurity(h,5,null,ref cb); byte[] b=new byte[cb]; rc=RegGetKeySecurity(h,5,b,ref cb); RegCloseKey(h);
    if(rc!=0) return "cannot read (" + rc + ")";
    IntPtr s; int len; if(!ConvertSecurityDescriptorToStringSecurityDescriptor(b,1,5,out s,out len)) return "cannot convert";
    string r=Marshal.PtrToStringUni(s); LocalFree(s);
    return r + "  [0x" + BitConverter.ToUInt16(b,2).ToString("X4") + "]";
  }
  static int SetOne(string sub, int access, int si, byte[] sd){ IntPtr h; int rc=RegOpenKeyEx(HKCU,sub,0,access,out h); if(rc!=0) return rc; rc=RegSetKeySecurity(h,si,sd); RegCloseKey(h); return rc; }
  // makes Administrators the owner of one key and gives them full control
  public static int Take(string sub){ Priv(); int a=SetOne(sub,WRITE_OWNER,1,FromSddl("O:BA")); int b=SetOne(sub,WRITE_DAC,4,FromSddl("D:(A;OICI;KA;;;BA)(A;OICI;KA;;;SY)")); return a!=0 ? a : b; }
  public static void TakeTree(string sub){
    Take(sub); IntPtr h; if(RegOpenKeyEx(HKCU,sub,0,KEY_ENUM,out h)!=0) return;
    List<string> kids=new List<string>(); int i=0;
    while(true){ StringBuilder nm=new StringBuilder(512); int cch=512; if(RegEnumKeyEx(h,i,nm,ref cch,IntPtr.Zero,null,IntPtr.Zero,IntPtr.Zero)!=0) break; kids.Add(nm.ToString()); i++; }
    RegCloseKey(h);
    foreach(string k in kids) TakeTree(sub+"\\"+k);
  }
  // gives one key the owner and the permission list of an SDDL string, its flags included
  public static string Set(string sub, string sddl){
    byte[] sd=FromSddl(sddl); if(sd==null) return "bad sddl";
    int t=Take(sub); if(t!=0) return "take:" + t;
    if((sd[3]&0x04)!=0) sd[3]|=0x01;
    IntPtr h; int rc=RegOpenKeyEx(HKCU,sub,0,WRITE_DAC|WRITE_OWNER,out h); if(rc!=0) return "open:" + rc;
    int a=RegSetKeySecurity(h,4,sd), o=RegSetKeySecurity(h,1,sd); RegCloseKey(h);
    return (a==0&&o==0) ? "ok" : "dacl:" + a + " owner:" + o;
  }
  public static int DeleteTree(string sub){ return RegDeleteTree(HKCU,sub); }
}
'@

$rel = 'Software\AudioMixerFixTest\ghostsec'
$top = "$rel\{ghost}"
$keys = @($top, "$top\Properties", "$top\FxProperties", "$top\FxProperties\{deep}")
# whatever state a case leaves the tree in, it is taken over and deleted before the test key goes
function Remove-Tree { if (Test-Path "HKCU:\$rel") { [KeySec]::TakeTree($rel); [void][KeySec]::DeleteTree($rel) } }
$Cleanups.Add({ Remove-Tree })
$endpointList = '(A;ID;KA;;;SY)(A;CIIOID;GA;;;SY)(A;CIID;CCDCSWRPRC;;;BA)(A;ID;KR;;;BU)(A;CIIOID;GXGR;;;BU)'
$like = @{}
$like[$keys[0]] = 'O:SYD:PAI(A;;KA;;;SY)(A;CIIO;GA;;;SY)(A;CI;CCDCSWRPRC;;;BA)(A;;KR;;;BU)(A;CIIO;GXGR;;;BU)'   # a protected list of its own
$like[$keys[1]] = 'O:SYD:AI' + $endpointList      # as an endpoint's keys are: auto-inherited, every entry inherited
$like[$keys[2]] = 'O:SYD:AI' + $endpointList
$like[$keys[3]] = 'O:SYD:(A;;KA;;;SY)(A;;CCDCSWRPRC;;;BA)'   # a plain list, no flags

function New-Tree {
    Remove-Tree
    foreach ($k in $keys) { New-Item -Path "HKCU:\$k" -Force | Out-Null }
    New-ItemProperty -Path "HKCU:\$top" -Name DeviceState -Value 4 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path "HKCU:\$top\Properties" -Name Name -Value 'a made-up ghost' -PropertyType String -Force | Out-Null
    $bad = @()
    foreach ($k in ($keys | Sort-Object Length -Descending)) { $r = [KeySec]::Set($k, $like[$k]); if ($r -ne 'ok') { $bad += ($k + ': ' + $r) } }
    if ($bad.Count) { throw ('the tree could not be secured: ' + ($bad -join '; ')) }
}
function Get-Look { $h = @{}; foreach ($k in $keys) { $h[$k] = [KeySec]::Show($k) }; $h }
function Count-Same($a, $b, [string[]]$which) { @($which | Where-Object { $a[$_] -ceq $b[$_] }).Count }
$np = [Reflection.BindingFlags]'NonPublic,Static'
$mReady = [RegDel].GetMethod('Ready', $np); $mGrant = [RegDel].GetMethod('Grant', $np)
Assert ($null -ne $mReady -and $null -ne $mGrant) 'found the helper''s own take-over (Ready, Grant)'
# what Delete does before it deletes: every key of the entry taken over, each one recorded first
function Invoke-TakeOver { [void]$mReady.Invoke($null, @()); [void]$mGrant.Invoke($null, [object[]]@($top)) }
$takenLook = 'O:BAD:(A;OICI;KA;;;BA)(A;OICI;KA;;;SY)  `[0x8004`]'

try {
    Write-Host '  -- a tree secured like an endpoint --'
    New-Tree
    $before = Get-Look
    foreach ($k in $keys) { Write-Host ('     {0,-34} {1}' -f $k.Substring($rel.Length + 1), $before[$k]) }
    Assert (@($keys | Where-Object { $before[$_] -like 'O:SYD:*' }).Count -eq $keys.Count) 'SYSTEM owns every key'
    Assert ($before[$keys[0]] -like 'O:SYD:PAI(*`[0x9404`]' -and $before[$keys[1]] -like 'O:SYD:AI(*`[0x8404`]' -and $before[$keys[3]] -like 'O:SYD:(*`[0x8004`]') 'one list is protected and auto-inherited, two are auto-inherited, one is plain'
    $deleted = $true
    try { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($top) } catch { $deleted = $false }
    Assert (-not $deleted -and @($keys | Where-Object { Test-Path "HKCU:\$_" }).Count -eq $keys.Count) 'and an administrator cannot simply delete it, as with an endpoint'

    Write-Host '  -- taken over, then put back --'
    Invoke-TakeOver
    $taken = Get-Look
    Assert (@($keys | Where-Object { $taken[$_] -like $takenLook }).Count -eq $keys.Count) ('the take-over is real: Administrators own every key and have full control ({0})' -f $taken[$keys[0]])
    $r = [RegDel]::PutBack()
    $after = Get-Look
    $same = Count-Same $before $after $keys
    foreach ($k in $keys) { if ($after[$k] -cne $before[$k]) { Write-Host ('     {0}: {1}' -f $k.Substring($rel.Length + 1), $after[$k]) } }
    Assert ($r -eq 'OK') ('PutBack says OK ({0})' -f $r)
    Assert ($same -eq $keys.Count) ('every key has its owner and its permission list back - flags and inherited entries too ({0} of {1})' -f $same, $keys.Count)
    Assert ([RegDel]::PutBack() -eq 'OK' -and (Count-Same $before (Get-Look) $keys) -eq $keys.Count) 'a second PutBack has nothing left to do and changes nothing'

    Write-Host '  -- part of the entry was already removed --'
    New-Tree
    $before = Get-Look
    Invoke-TakeOver
    $rc = [KeySec]::DeleteTree("$top\FxProperties")
    $r = [RegDel]::PutBack()
    $after = Get-Look
    $left = @($keys[0], $keys[1])
    Assert ($rc -eq 0 -and $after[$keys[2]] -eq 'gone' -and $after[$keys[3]] -eq 'gone') 'two of the four keys are gone'
    Assert ($r -eq 'OK' -and (Count-Same $before $after $left) -eq 2) ('the two that are left are put back, and the missing ones are no failure ({0})' -f $r)

    Write-Host '  -- a key whose owner and permissions could not be read beforehand --'
    New-Tree
    $r0 = [KeySec]::Set($keys[1], 'O:SYD:P(A;;KA;;;SY)')
    $before = Get-Look
    Assert ($r0 -eq 'ok' -and $before[$keys[1]] -like 'cannot read*') ('set up: administrators may not even read this key''s permissions ({0})' -f $before[$keys[1]])
    Invoke-TakeOver
    $r = [RegDel]::PutBack()
    $after = Get-Look
    $others = @($keys[0], $keys[2], $keys[3])
    Assert ($r -eq '1') ('PutBack says that one key could not be put back ({0})' -f $r)
    Assert ((Count-Same $before $after $others) -eq 3) 'the other three are back as they were'
    Assert ($after[$keys[1]] -like $takenLook) 'and that one stays as the take-over left it: what it was is not known'

    Write-Host '  -- a removal that really fails: the take-over does not work --'
    # Without the take-ownership privilege the helper can change nothing on keys like these,
    # so Delete fails for real. Keys nothing was changed on are as they were: PutBack must
    # leave them alone and must not count them (it would be refused on every one of them,
    # and the run would then say "changed in the attempt and could not be put back").
    New-Tree
    $before = Get-Look
    [void]$mReady.Invoke($null, @())           # the helper has switched its privileges on by now
    $off = [KeySec]::Privilege('SeTakeOwnershipPrivilege', $false)
    try { $r = [RegDel]::Delete($top); $mid = Get-Look; $back = [RegDel]::PutBack() }
    finally { [void][KeySec]::Privilege('SeTakeOwnershipPrivilege', $true) }
    $after = Get-Look
    Assert ($off -and $r -like 'delete-err:*' -and (Count-Same $before $mid $keys) -eq $keys.Count) ('Delete fails, and no key''s owner or permissions were changed ({0})' -f $r)
    Assert ($back -eq 'OK' -and (Count-Same $before $after $keys) -eq $keys.Count) ('PutBack leaves them alone and counts none of them as a failure ({0})' -f $back)

    Write-Host '  -- ... and one that fails half-way --'
    # Three of the four keys now let Administrators do everything, so the helper takes those
    # over even without the privilege and deletes what it can of them. The fourth
    # (Properties) it can neither change nor delete: the removal stops there, with the top
    # key taken over and still in place.
    New-Tree
    $s3 = [KeySec]::Set($keys[3], 'O:SYD:(A;;KA;;;SY)(A;;KA;;;BA)')
    $s2 = [KeySec]::Set($keys[2], 'O:SYD:AI(A;ID;KA;;;SY)(A;ID;KA;;;BA)')
    $s0 = [KeySec]::Set($keys[0], 'O:SYD:PAI(A;;KA;;;SY)(A;CI;KA;;;BA)')
    $before = Get-Look
    $off = [KeySec]::Privilege('SeTakeOwnershipPrivilege', $false)
    try { $r = [RegDel]::Delete($top); $back = [RegDel]::PutBack() }
    finally { [void][KeySec]::Privilege('SeTakeOwnershipPrivilege', $true) }
    $after = Get-Look
    $gone = @($keys | Where-Object { $after[$_] -eq 'gone' })
    $asWas = @($keys | Where-Object { $after[$_] -ceq $before[$_] })
    Write-Host ('     Delete: {0}; gone: {1} of 4; as before: {2} of 4' -f $r, $gone.Count, $asWas.Count)
    Assert ($s0 -eq 'ok' -and $s2 -eq 'ok' -and $s3 -eq 'ok' -and $off -and $r -like 'delete-err:*' -and $gone.Count -ge 1 -and $gone.Count -lt $keys.Count) ('the removal got part of the way and then failed ({0})' -f $r)
    Assert ($back -eq 'OK' -and ($gone.Count + $asWas.Count) -eq $keys.Count -and $asWas -contains $keys[0] -and $asWas -contains $keys[1]) ('every key that is left has the owner and permissions it had, and PutBack says OK ({0})' -f $back)

    Write-Host '  -- the removal itself --'
    New-Tree
    $r = [RegDel]::Delete($top)
    Assert ($r -eq 'OK' -and -not (Test-Path "HKCU:\$top")) ('Delete removes the whole entry, which an administrator could not delete as it stood ({0})' -f $r)
    Assert ([RegDel]::PutBack() -eq 'OK') 'and after a removal that worked PutBack has nothing to do'

    Write-Host '  -- what was recorded for one entry is never written onto another --'
    # Two ghosts in one run. The first is removed - nobody asks PutBack about a removal that
    # worked - and its key comes back before the second is dealt with (Windows registers a
    # reconnected device anew). Whatever PutBack is asked after the second removal, it must
    # not write the first entry's old owner and permissions onto the key that came back.
    New-Tree
    $r1 = [RegDel]::Delete($top)
    foreach ($k in $keys) { New-Item -Path "HKCU:\$k" -Force | Out-Null }
    $fresh = Get-Look
    $top2 = "$rel\{ghost2}"
    New-Item -Path "HKCU:\$top2\Properties" -Force | Out-Null
    $r2 = [RegDel]::Delete($top2)
    $r3 = [RegDel]::PutBack()
    Assert ($r1 -eq 'OK' -and $r2 -eq 'OK' -and $r3 -eq 'OK' -and -not (Test-Path "HKCU:\$top2")) 'both removals worked'
    Assert ($fresh[$keys[0]] -notlike 'O:SYD:*' -and (Count-Same $fresh (Get-Look) $keys) -eq $keys.Count) 'the key that came back keeps the owner and permissions it came back with'
} finally {
    # also on Ctrl+C: the privilege back on, and no key of SYSTEM's left under the test key
    [void][KeySec]::Privilege('SeTakeOwnershipPrivilege', $true)
    Remove-Tree
}

Complete-Test
