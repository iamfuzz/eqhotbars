# EQHotbars window. Start with EQHotbars.cmd.
param([string]$Screenshot)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -AssemblyName Microsoft.VisualBasic
[Windows.Forms.Application]::EnableVisualStyles()
. (Join-Path $PSScriptRoot 'EQCore.ps1')

$local = Join-Path $env:LOCALAPPDATA 'EQHotbars'
$settingsFile = Join-Path $local 'settings.json'
$backupRoot = Join-Path $local 'backups'

function Find-DriveStore {
    # When run from the Drive folder itself, use that folder.
    if ($PSScriptRoot -match 'My Drive') { return (Split-Path $PSScriptRoot) }
    foreach ($d in Get-PSDrive -PSProvider FileSystem) {
        $p = Join-Path $d.Root 'My Drive'
        if (Test-Path -LiteralPath $p) { return (Join-Path $p 'EQHotbars') }
    }
    return (Join-Path $local 'store')
}

$cfg = @{ EqPath = 'C:\Users\Public\Daybreak Game Company\Installed Games\EverQuest'; StorePath = '' }
if (Test-Path $settingsFile) {
    $j = Get-Content $settingsFile -Raw | ConvertFrom-Json
    if ($j.EqPath) { $cfg.EqPath = $j.EqPath }
    if ($j.StorePath) { $cfg.StorePath = $j.StorePath }
}
if (-not $cfg.StorePath) { $cfg.StorePath = Find-DriveStore }

# ---------- controls ----------

$form = New-Object Windows.Forms.Form -Property @{ Text = 'EQ Hotbars'; ClientSize = '660,720'; StartPosition = 'CenterScreen'; FormBorderStyle = 'FixedSingle'; MaximizeBox = $false; Font = (New-Object Drawing.Font('Segoe UI', 9)) }

function Add-Control($parent, $type, $x, $y, $w, $h, $text) {
    $c = New-Object "Windows.Forms.$type"
    $c.SetBounds($x, $y, $w, $h)
    if ($null -ne $text) { $c.Text = $text }
    $parent.Controls.Add($c)
    return $c
}

[void](Add-Control $form Label 12 14 90 20 'EverQuest folder')
$eqBox = Add-Control $form TextBox 110 11 450 23 $cfg.EqPath
$eqBtn = Add-Control $form Button 570 10 78 25 'Browse'
[void](Add-Control $form Label 12 44 90 20 'Setups folder')
$storeBox = Add-Control $form TextBox 110 41 450 23 $cfg.StorePath
$storeBtn = Add-Control $form Button 570 40 78 25 'Browse'
$warn = Add-Control $form Label 110 66 540 18 ''
$warn.ForeColor = 'Firebrick'

$save = Add-Control $form GroupBox 12 88 636 60 'Save a character''s setup'
[void](Add-Control $save Label 12 26 65 20 'Character')
$saveChar = Add-Control $save ComboBox 90 22 250 23 $null
$saveChar.DropDownStyle = 'DropDownList'
$saveBtn = Add-Control $save Button 352 21 120 26 'Save setup'

$apply = Add-Control $form GroupBox 12 156 636 320 'Apply a saved setup'
[void](Add-Control $apply Label 12 28 75 20 'Setup')
$setupBox = Add-Control $apply ComboBox 90 24 400 23 $null
$setupBox.DropDownStyle = 'DropDownList'
[void](Add-Control $apply Label 12 60 75 20 'To character')
$targetBox = Add-Control $apply ComboBox 90 56 250 23 $null
[void](Add-Control $apply Label 350 60 270 20 '(or type a name not on this PC yet)')

$checks = [ordered]@{}
$labels = [ordered]@{ Macros = 'Macros'; Hotbars = 'Hotbars'; Windows = 'Window layout'; Chat = 'Chat windows'; Loot = 'Loot filters'; Colors = 'Chat colors (all characters on this PC)' }
$x = 12; $y = 90
foreach ($k in $labels.Keys) {
    $c = Add-Control $apply CheckBox $x $y 200 22 $labels[$k]
    $c.Checked = $true
    if ($k -eq 'Colors') { $c.Width = 260 }
    $checks[$k] = $c
    $x += 205; if ($x -gt 450) { $x = 12; $y += 24 }
}

[void](Add-Control $apply Label 12 146 185 20 'Follow macros should target')
$followBox = Add-Control $apply TextBox 200 143 140 23 ''
[void](Add-Control $apply Label 350 146 270 20 '(blank = leave as saved)')

$addMacro = Add-Control $apply CheckBox 12 178 180 22 'Also add a follow macro'
[void](Add-Control $apply Label 200 180 85 20 'who to follow')
$macroWho = Add-Control $apply TextBox 290 177 120 23 ''
[void](Add-Control $apply Label 30 210 90 20 'Socials page')
$macroPage = Add-Control $apply NumericUpDown 120 207 50 23 $null
[void](Add-Control $apply Label 180 210 45 20 'button')
$macroButton = Add-Control $apply NumericUpDown 228 207 50 23 $null
[void](Add-Control $apply Label 300 210 140 20 'Hotbar (0 = none)')
$macroBar = Add-Control $apply NumericUpDown 440 207 50 23 $null
[void](Add-Control $apply Label 500 210 45 20 'button')
$macroSlot = Add-Control $apply NumericUpDown 548 207 50 23 $null
foreach ($n in $macroPage, $macroButton, $macroSlot) { $n.Minimum = 1; $n.Maximum = 12 }
$macroPage.Maximum = 10
$macroBar.Minimum = 0; $macroBar.Maximum = 10

[void](Add-Control $apply Label 12 244 610 20 'The character you apply to must be camped out (character select or closed).')
$previewBtn = Add-Control $apply Button 12 272 120 30 'Preview'
$applyBtn = Add-Control $apply Button 142 272 120 30 'Apply'
$restoreBtn = Add-Control $apply Button 272 272 150 30 'Undo last apply'
$mountBtn = Add-Control $apply Button 502 272 120 30 'Add a mount...'

$out = Add-Control $form TextBox 12 486 636 222 ''
$out.Multiline = $true; $out.ScrollBars = 'Vertical'; $out.ReadOnly = $true; $out.BackColor = 'White'

# ---------- behaviour ----------

function Say($text) { $out.AppendText("$text`r`n") }

function Save-Settings {
    New-Item -ItemType Directory -Force $local | Out-Null
    $store = if ($storeBox.Text -eq (Join-Path $local 'store')) { '' } else { $storeBox.Text }
    @{ EqPath = $eqBox.Text; StorePath = $store } | ConvertTo-Json | Set-Content $settingsFile -Encoding UTF8
}

function Update-Lists {
    $script:chars = @(if (Test-Path -LiteralPath $eqBox.Text) { Get-Characters $eqBox.Text })
    $saveChar.Items.Clear()
    foreach ($c in $script:chars) { [void]$saveChar.Items.Add("$($c.Name) ($($c.Class), $($c.Server))") }
    $script:setups = @(Get-Setups $storeBox.Text)
    $setupBox.Items.Clear()
    foreach ($s in $script:setups) { $where = if ($s.Computer) { " on $($s.Computer)" }; [void]$setupBox.Items.Add("$($s.Class) - from $($s.Source), saved $($s.SavedAt -replace 'T', ' ')$where") }
    if ($setupBox.Items.Count) { $setupBox.SelectedIndex = 0 } else { $targetBox.Items.Clear() }
    $warn.Text = if ($storeBox.Text -match 'My Drive') { '' } else { 'Not in My Drive: other PCs see these only if Google Drive backs up this folder.' }
}

function Update-Targets {
    $targetBox.Items.Clear(); $targetBox.Text = ''
    if ($setupBox.SelectedIndex -lt 0) { return }
    $class = $script:setups[$setupBox.SelectedIndex].Class
    foreach ($c in $script:chars | Where-Object Class -eq $class) { [void]$targetBox.Items.Add($c.Name) }
}

$confirmMount = { param($name) [Windows.Forms.MessageBox]::Show("Is '$name' a mount?", 'EQ Hotbars', 'YesNo', 'Question') -eq 'Yes' }
$chooseMount = {
    param($names)
    $dlg = New-Object Windows.Forms.Form -Property @{ Text = 'Which mount?'; ClientSize = '320,200'; StartPosition = 'CenterParent'; FormBorderStyle = 'FixedDialog'; MaximizeBox = $false; MinimizeBox = $false }
    $list = Add-Control $dlg ListBox 10 10 300 140 $null
    foreach ($n in $names) { [void]$list.Items.Add($n) }
    $list.SelectedIndex = 0
    $ok = Add-Control $dlg Button 230 160 80 28 'OK'
    $ok.DialogResult = 'OK'; $dlg.AcceptButton = $ok
    if ($dlg.ShowDialog() -eq 'OK') { $list.SelectedItem }
}

function Get-Target {
    if ($setupBox.SelectedIndex -lt 0) { throw 'Save a setup first.' }
    $setup = $script:setups[$setupBox.SelectedIndex]
    $name = $targetBox.Text.Trim()
    if ($name -notmatch '^[A-Za-z]+$') { throw 'Pick or type a character name.' }
    $known = @($script:chars | Where-Object { $_.Name -eq $name -and $_.Class -eq $setup.Class })
    if ($known.Count) { return @{ Setup = $setup; Char = $known[0] } }
    if ($script:chars | Where-Object Name -eq $name) { throw "$name is not a $($setup.Class)." }
    $name = $name.Substring(0, 1).ToUpper() + $name.Substring(1).ToLower()
    return @{ Setup = $setup; Char = [pscustomobject]@{ Name = $name; Server = $setup.Server; Class = $setup.Class } }
}

function Get-Plan {
    $t = Get-Target
    $parts = @($checks.Keys | Where-Object { $checks[$_].Checked })
    foreach ($box in $followBox, $macroWho) { if ($box.Text.Trim() -and $box.Text.Trim() -notmatch '^[A-Za-z]+$') { throw 'Character names are letters only.' } }
    $macro = $null
    if ($addMacro.Checked) {
        if (-not $macroWho.Text.Trim()) { throw 'Type who the new follow macro should follow.' }
        $macro = @{ Name = 'Follow'; Lines = @("/target $($macroWho.Text.Trim())", '/pause 3', '/follow'); Page = [int]$macroPage.Value; Button = [int]$macroButton.Value; Bar = [int]$macroBar.Value; Slot = [int]$macroSlot.Value }
    }
    $plan = New-ApplyPlan -EqPath $eqBox.Text -StorePath $storeBox.Text -Setup $t.Setup -Char $t.Char -Parts $parts -FollowTarget $followBox.Text.Trim() -Macro $macro -ConfirmMount $confirmMount -ChooseMount $chooseMount
    if (Test-EqRunning) {
        $plan.Log.Insert(0, "! $(Get-EqWarning 'Apply')")
        if ($plan.Files.Contains($plan.ClientPath)) {
            $plan.Files.Remove($plan.ClientPath)
            $plan.Log.Add('! Chat colors will NOT be written while EverQuest is running. Close it and apply again for those.')
        }
    }
    return $plan
}

# True when it is fine to go on: EverQuest is closed, or the user chose to continue anyway.
function Confirm-EqRunning([string]$Action) {
    if (-not (Test-EqRunning)) { return $true }
    $a = [Windows.Forms.MessageBox]::Show("$(Get-EqWarning $Action)`n`nContinue anyway?", 'EverQuest is running', 'YesNo', 'Warning', 'Button2')
    if ($a -eq 'Yes') { return $true }
    Say 'Cancelled.'
    return $false
}

function Invoke-Safely([scriptblock]$Action) {
    try { & $Action } catch { Say "ERROR: $($_.Exception.Message)" }
}

$saveBtn.Add_Click({ Invoke-Safely {
    if ($saveChar.SelectedIndex -lt 0) { throw 'Pick a character.' }
    $c = $script:chars[$saveChar.SelectedIndex]
    if (-not (Confirm-EqRunning 'Save')) { return }
    $existing = $script:setups | Where-Object { $_.Class -eq $c.Class -and -not $_.Computer }
    if ($existing) {
        $a = [Windows.Forms.MessageBox]::Show("Replace the saved $($c.Class) setup (from $($existing.Source)) with $($c.Name)'s?", 'EQ Hotbars', 'YesNo', 'Question')
        if ($a -ne 'Yes') { return }
    }
    Save-Settings
    $s = Save-Setup -EqPath $eqBox.Text -StorePath $storeBox.Text -Char $c -ConfirmMount $confirmMount
    Say "Saved the $($s.Class) setup from $($c.Name). Camp first if you changed things since logging in, then save again."
    Update-Lists
} })

$previewBtn.Add_Click({ Invoke-Safely {
    $out.Clear()
    $plan = Get-Plan
    Say "PREVIEW for $($plan.Char.Name) - nothing has been written."
    $plan.Log | ForEach-Object { Say $_ }
    Say 'Files that would change:'
    $plan.Files.Keys | ForEach-Object { Say "  $_" }
} })

$applyBtn.Add_Click({ Invoke-Safely {
    $out.Clear()
    $plan = Get-Plan
    if (-not (Confirm-EqRunning 'Apply')) { return }
    $a = [Windows.Forms.MessageBox]::Show("Is $($plan.Char.Name) camped out? EverQuest can overwrite these changes if that character is logged in.`n`nWrite $($plan.Files.Count) file(s)?", 'EQ Hotbars', 'YesNo', 'Warning')
    if ($a -ne 'Yes') { Say 'Cancelled.'; return }
    Save-Settings
    $backup = Invoke-ApplyPlan $plan $storeBox.Text $backupRoot
    $plan.Log | ForEach-Object { Say $_ }
    if ($backup) { Say "Done. Previous files are backed up in $backup" } else { Say 'Nothing needed changing.' }
    Update-Lists
} })

$restoreBtn.Add_Click({ Invoke-Safely {
    $t = Get-Target
    if (-not (Confirm-EqRunning 'Undo')) { return }
    $a = [Windows.Forms.MessageBox]::Show("Put $($t.Char.Name)'s files back as they were before the last apply? The character must be camped out.", 'EQ Hotbars', 'YesNo', 'Warning')
    if ($a -ne 'Yes') { return }
    $when = Restore-LastBackup $t.Char $backupRoot
    Say "Restored $($t.Char.Name) from the backup made at $when."
} })

$mountBtn.Add_Click({ Invoke-Safely {
    $name = [Microsoft.VisualBasic.Interaction]::InputBox('Exact item name of the mount:', 'Add a mount').Trim()
    if (-not $name) { return }
    $id = 0; $icon = ''
    foreach ($c in $script:chars) {
        $p = Get-CharPaths $eqBox.Text $c
        $b = Get-ItemButtons (Read-Ini $p.Char) | Where-Object Name -eq $name | Select-Object -First 1
        if ($b) { $id = $b.Id; $icon = $b.Icon }
        $i = Get-Inventory $p.Inventory | Where-Object Name -eq $name | Select-Object -First 1
        if ($i) { $id = $i.Id }
    }
    $m = Read-Mounts $storeBox.Text
    Add-Mount $m $id $name $icon
    Save-Mounts $storeBox.Text $m
    Say "Added mount '$name'. Known mounts: $(($m.Mounts | ForEach-Object { $_.Name }) -join '; ')"
} })

$browse = {
    param($box)
    $d = New-Object Windows.Forms.FolderBrowserDialog
    $d.SelectedPath = $box.Text
    if ($d.ShowDialog() -eq 'OK') { $box.Text = $d.SelectedPath; Save-Settings; Invoke-Safely { Update-Lists } }
}
$eqBtn.Add_Click({ & $browse $eqBox })
$storeBtn.Add_Click({ & $browse $storeBox })
$eqBox.Add_Leave({ Invoke-Safely { Update-Lists } })
$storeBox.Add_Leave({ Invoke-Safely { Update-Lists } })
$setupBox.Add_SelectedIndexChanged({ Update-Targets })

Invoke-Safely { Update-Lists }

if ($Screenshot) {
    $form.Show(); [Windows.Forms.Application]::DoEvents()
    $bmp = New-Object Drawing.Bitmap($form.Width, $form.Height)
    $form.DrawToBitmap($bmp, (New-Object Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
    $bmp.Save($Screenshot); $form.Close()
    $out.Text
    return
}
[void]$form.ShowDialog()
