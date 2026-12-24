# Tests against a COPY of the EverQuest files. Never writes to the real folder.
# Needs two warriors on one server: -Source has the setup, -Target receives it.
param(
    [Parameter(Mandatory)][string]$Source,
    [Parameter(Mandatory)][string]$Target,
    [Parameter(Mandatory)][string]$Server,
    [string]$EqPath = 'C:\Users\Public\Daybreak Game Company\Installed Games\EverQuest',
    [string]$Work = (Join-Path ([IO.Path]::GetTempPath()) "eqhb-test-$PID")
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'EQCore.ps1')
$fake = Join-Path $Work 'eq'; $store = Join-Path $Work 'store'; $backup = Join-Path $Work 'backup'
New-Item -ItemType Directory -Force "$fake\userdata" | Out-Null
Copy-Item "$EqPath\*_${Server}_*.ini", "$EqPath\eqclient.ini" $fake
Copy-Item "$EqPath\userdata\LF_*.ini" "$fake\userdata"

$script:fail = 0
function Check($what, $ok) { if ($ok) { "  ok   $what" } else { "  FAIL $what"; $script:fail++ } }
function Hash($p) { (Get-FileHash -LiteralPath $p).Hash }

# Reading and rewriting a file must not change it.
foreach ($f in Get-ChildItem $fake -Filter *.ini) {
    $a = [IO.File]::ReadAllText($f.FullName, $script:Enc)
    $b = ConvertTo-IniText (Read-Ini $f.FullName)
    if ($a -cne $b) { Check "round trip $($f.Name)" $false }
}
Check 'round trip of ini files' ($script:fail -eq 0)

$from = Get-Characters $fake | Where-Object Name -eq $Source
$to = Get-Characters $fake | Where-Object Name -eq $Target
$setup = Save-Setup -EqPath $fake -StorePath $store -Char $from
$setup = Get-Setups $store | Where-Object Class -eq 'WAR'
Check 'setup saved and reloaded' ($setup.Source -eq $Source -and @($setup.UiSections).Count -gt 20)

$all = 'Macros', 'Hotbars', 'Windows', 'Chat', 'Loot', 'Colors'
$p = Get-CharPaths $fake $to
$before = @{}; foreach ($k in 'Char', 'Ui') { $before[$k] = Hash $p[$k] }

'--- no inventory list'
$plan = New-ApplyPlan -EqPath $fake -StorePath $store -Setup $setup -Char $to -Parts $all -FollowTarget $Source
Check 'preview writes nothing' ((Hash $p.Char) -eq $before.Char -and (Hash $p.Ui) -eq $before.Ui)
[void](Invoke-ApplyPlan $plan $store $backup)
$t = [IO.File]::ReadAllText($p.Char)
Check 'boots copied when there is no list' ($t -match "Journeyman's Boots")
Check 'follow macro retargeted' ($t -match "Page2Button1Line1=/target $Source")
Check 'follow button copied' ($t -match 'Page1Button3=E12,')
Check 'loot filter copied' ((Hash $p.LF_AN) -eq (Hash (Get-CharPaths $fake $from).LF_AN))
$ui = [IO.File]::ReadAllText($p.Ui)
Check 'group chat tab copied' ($ui -match 'NumWindows=3' -and $ui -match 'ChannelMap2=2')

[void](Restore-LastBackup $to $backup)
Check 'undo restores both files' ((Hash $p.Char) -eq $before.Char -and (Hash $p.Ui) -eq $before.Ui)

'--- inventory list without boots, with one mount'
"Location`tName`tID`tCount`tSlots`r`nAmmo`tBestowed Ivory Steed's Saddle`t166853`t1`t6`r`nBank1`tJourneyman's Boots`t2300`t1`t6`r`n" | Set-Content $p.Inventory
$src = Get-CharPaths $fake $from
$ci = Read-Ini $src.Char
Set-IniKey $ci 'HotButtons' 'Page1Button5' 'M-1,A999,zzzzzzzzzzzzzzzz,4242,,Test Drum'
[IO.File]::WriteAllText($src.Char, (ConvertTo-IniText $ci), $script:Enc)
$setup = Save-Setup -EqPath $fake -StorePath $store -Char $from -ConfirmMount { param($n) $true }
$setup = Get-Setups $store | Where-Object Class -eq 'WAR'
$plan = New-ApplyPlan -EqPath $fake -StorePath $store -Setup $setup -Char $to -Parts 'Hotbars'
$t = $plan.Files[$p.Char]
Check 'boots skipped (only in bank)' ($t -notmatch "Journeyman's Boots")
Check 'mount swapped in' ($t -match "Page1Button5=M-1,A2902,[^,]+,166853,,Bestowed")
$plan.Log | ForEach-Object { "       $_" }

'--- scaling and new macro'
$r = Convert-UiLine 'XPos1600x829' '800' '1600x829' '1920x1080'
Check 'position scaled' ($r[0] -eq 'XPos1920x1080' -and $r[1] -eq '960')
$m = @{ Name = 'Follow'; Lines = '/target Abc', '/pause 3', '/follow'; Page = 3; Button = 2; Bar = 2; Slot = 4 }
$plan = New-ApplyPlan -EqPath $fake -StorePath $store -Setup $setup -Char $to -Parts @() -Macro $m
Check 'new macro and its button' ($plan.Files[$p.Char] -match 'Page3Button2Line3=/follow' -and $plan.Files[$p.Char] -match 'Page1Button4=E25,@-1')

$new = [pscustomobject]@{ Name = 'Newguy'; Server = $Server; Class = 'WAR' }
$plan = New-ApplyPlan -EqPath $fake -StorePath $store -Setup $setup -Char $new -Parts $all
[void](Invoke-ApplyPlan $plan $store $backup)
Check 'character with no files yet' (Test-Path (Get-CharPaths $fake $new).Ui)

'--- running game warning'
foreach ($a in 'Save', 'Apply', 'Undo') { Check "warning text for $a" ((Get-EqWarning $a) -match 'in memory') }
Check 'running check matches the process list' ((Test-EqRunning) -eq [bool](Get-Process eqgame -ErrorAction SilentlyContinue))

Remove-Item -Recurse -Force $Work
"failures: $script:fail"
