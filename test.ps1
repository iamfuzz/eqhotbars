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
$script:DriveRoots = @()    # keep real Google Drive contents out of the tests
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
Check 'centred window stays centred' ((Move-Window 700 200 1600 1920) -eq 860)
Check 'window kept on a smaller screen' ((Move-Window 1300 300 1600 1024) -eq 724)
$m = @{ Name = 'Follow'; Lines = '/target Abc', '/pause 3', '/follow'; Page = 3; Button = 2; Bar = 2; Slot = 4 }
$plan = New-ApplyPlan -EqPath $fake -StorePath $store -Setup $setup -Char $to -Parts @() -Macro $m
Check 'new macro and its button' ($plan.Files[$p.Char] -match 'Page3Button2Line3=/follow' -and $plan.Files[$p.Char] -match 'Page1Button4=E25,@-1')

$new = [pscustomobject]@{ Name = 'Newguy'; Server = $Server; Class = 'WAR' }
$plan = New-ApplyPlan -EqPath $fake -StorePath $store -Setup $setup -Char $new -Parts $all
[void](Invoke-ApplyPlan $plan $store $backup)
Check 'character with no files yet' (Test-Path (Get-CharPaths $fake $new).Ui)

'--- layout made at a different size than eqclient.ini said'
$odd = [pscustomobject]@{ Class = 'WAR'; Resolution = '1024x705'; CharSections = @(); Loot = @{}; TextColors = @()
    UiSections = @(
        [pscustomobject]@{ Name = 'WinA'; Lines = 'XPos1600x837=800', 'YPos1600x837=837', 'XPos1024x705=10', 'Show=1' },
        [pscustomobject]@{ Name = 'WinB'; Lines = @('XPos1600x837=100') },
        [pscustomobject]@{ Name = 'WinD'; Lines = @('XPos1600x837=200') },
        [pscustomobject]@{ Name = 'WinC'; Lines = @('XPos1024x705=512') }) }
$client = Read-Ini "$fake\eqclient.ini"
foreach ($kv in @{ Fullscreen = '0'; WindowedWidth = '1600'; WindowedHeight = '829' }.GetEnumerator()) { Set-IniKey $client 'VideoMode' $kv.Key $kv.Value }
[IO.File]::WriteAllText("$fake\eqclient.ini", (ConvertTo-IniText $client), $script:Enc)
$fresh = [pscustomobject]@{ Name = 'Fresh'; Server = $Server; Class = 'WAR' }
$plan = New-ApplyPlan -EqPath $fake -StorePath $store -Setup $odd -Char $fresh -Parts 'Windows'
$t = $plan.Files[(Get-CharPaths $fake $fresh).Ui]
Check 'main layout is used, not the stale one' ($t -match 'XPos1600x829=800\r\nYPos1600x829=829')
Check 'window with only the main size is converted' ($t -match '\[WinB\]\r\nXPos1600x829=100')
Check 'window with only another size is moved' ($t -match '\[WinC\]\r\nXPos1600x829=800')
Check 'preview names both sizes' ([bool]($plan.Log -match 'made at 1600x837, written for 1600x829'))

'--- hotbar windows on a smaller screen'
$i = 0
$bars = foreach ($y in 629, 681, 733, 784) {
    $i++
    [pscustomobject]@{ Name = "HotButtonWnd$i"; Lines = 'XPos1600x837=-1', "YPos1600x837=$y", 'Width1600x837=517', 'Height1600x837=52' }
}
$odd.UiSections = @($bars)
$client = Read-Ini "$fake\eqclient.ini"
foreach ($kv in @{ WindowedWidth = '1360'; WindowedHeight = '705' }.GetEnumerator()) { Set-IniKey $client 'VideoMode' $kv.Key $kv.Value }
[IO.File]::WriteAllText("$fake\eqclient.ini", (ConvertTo-IniText $client), $script:Enc)
$plan = New-ApplyPlan -EqPath $fake -StorePath $store -Setup $odd -Char $fresh -Parts 'Windows'
$t = $plan.Files[(Get-CharPaths $fake $fresh).Ui]
Check 'bars keep their size' ([regex]::Matches($t, '(?m)^Width1360x705=517\r?$').Count -eq 4 -and [regex]::Matches($t, '(?m)^Height1360x705=52\r?$').Count -eq 4)
$ys = [regex]::Matches($t, '(?m)^YPos1360x705=(\d+)') | ForEach-Object { [int]$_.Groups[1].Value }
Check 'bars stay stacked without overlapping' (($ys -join ',') -eq '497,549,601,652')

'--- fixed-size dialog on a smaller screen'
$odd.UiSections = @([pscustomobject]@{ Name = 'SocialEditWnd'; Lines = 'XPos1600x837=552', 'YPos1600x837=244', 'Width1600x837=355', 'Height1600x837=240' })
$plan = New-ApplyPlan -EqPath $fake -StorePath $store -Setup $odd -Char $fresh -Parts 'Windows'
$t = $plan.Files[(Get-CharPaths $fake $fresh).Ui]
Check 'dialog keeps its size' ($t -match '(?m)^Width1360x705=355\r?$' -and $t -match '(?m)^Height1360x705=240\r?$')

'--- setups from another computer'
$script:DriveRoots = @("$Work\drive")
$theirs = "$Work\drive\Other computers\Other PC\Documents"
New-Item -ItemType Directory -Force "$theirs\setups" | Out-Null
'{"Class":"RNG","Source":"Someone","SavedAt":"2026-01-01T00:00:00","CharSections":[{"Name":"Socials","Lines":[]}]}' | Set-Content "$theirs\setups\RNG.json"
'not json' | Set-Content "$theirs\setups\junk.json"
'{"Mounts":[{"Id":777,"Name":"Far Drum","Icon":"A1"}],"NotMounts":[],"Choices":{}}' | Set-Content "$theirs\mounts.json"
$found = @(Get-Setups $store)
$rng = @($found | Where-Object Class -eq 'RNG')
Check 'their setup is listed with the computer name' ($rng.Count -eq 1 -and $rng[0].Computer -eq 'Other PC')
Check 'own setup still listed as own' (@($found | Where-Object { $_.Class -eq 'WAR' -and -not $_.Computer }).Count -eq 1)
Check 'their mounts are merged' ([bool](Find-Mount (Read-Mounts $store) 777 'Far Drum'))
New-Item -ItemType Directory -Force "$Work\drive\My Drive\EQHotbars\setups" | Out-Null
'{"Class":"CLR","Source":"Someone","SavedAt":"2026-01-01T00:00:00","CharSections":[{"Name":"Socials","Lines":[]}]}' | Set-Content "$Work\drive\My Drive\EQHotbars\setups\CLR.json"
Check 'My Drive setups are listed when saving elsewhere' (@(Get-Setups $store | Where-Object { $_.Class -eq 'CLR' -and $_.Computer -eq 'My Drive' }).Count -eq 1)

'--- running game warning'
foreach ($a in 'Save', 'Apply', 'Undo') { Check "warning text for $a" ((Get-EqWarning $a) -match 'in memory') }
Check 'running check matches the process list' ((Test-EqRunning) -eq [bool](Get-Process eqgame -ErrorAction SilentlyContinue))

Remove-Item -Recurse -Force $Work
"failures: $script:fail"
