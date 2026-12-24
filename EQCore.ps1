# EQHotbars core logic (no UI here). Windows PowerShell 5.1.

$script:Enc = [Text.Encoding]::GetEncoding(1252)
$script:LootKinds = 'AN', 'Nvr', 'Rnd'
$script:ChatSection = '^(ChatManager|MainChat|ChatWindow|Chat \d+)$'
$script:MountNamePattern = '\b(saddle|bridle|reins|whistle|drum)\b'
$script:DriveRoots = $null    # where to look for Google Drive; $null = every drive on this PC

# ---------- Running game ----------

function Test-EqRunning { return [bool](Get-Process eqgame -ErrorAction SilentlyContinue) }

# Warning text for 'Save', 'Apply' or 'Undo' while EverQuest is running.
function Get-EqWarning([string]$Action) {
    $why = 'EverQuest is running. It keeps your settings in memory and writes them to its files later.'
    switch ($Action) {
        'Save' { "$why The setup saved now may be missing changes you made since logging in." }
        'Apply' { "$why It can overwrite what is applied now. Quit EverQuest first to be safe." }
        'Undo' { "$why It can overwrite the restored files. Quit EverQuest first to be safe." }
    }
}

# ---------- INI files(everything not touched is written back unchanged) ----------

function Read-Ini([string]$Path) {
    $list = New-Object System.Collections.ArrayList
    $cur = @{ Name = $null; Lines = (New-Object System.Collections.ArrayList) }
    [void]$list.Add($cur)
    if (Test-Path -LiteralPath $Path) {
        $text = [IO.File]::ReadAllText($Path, $script:Enc)
        $text = $text -replace "(\r\n|\n)$", ''
        if ($text.Length) {
            foreach ($line in ($text -split "\r\n|\n")) {
                if ($line -match '^\[(.+)\]\s*$') {
                    $cur = @{ Name = $matches[1]; Lines = (New-Object System.Collections.ArrayList) }
                    [void]$list.Add($cur)
                } else { [void]$cur.Lines.Add($line) }
            }
        }
    }
    return , $list
}

function ConvertTo-IniText($Ini) {
    $out = New-Object System.Text.StringBuilder
    foreach ($s in $Ini) {
        if ($null -ne $s.Name) { [void]$out.Append("[$($s.Name)]`r`n") }
        foreach ($l in $s.Lines) { [void]$out.Append("$l`r`n") }
    }
    return $out.ToString()
}

function Get-Section($Ini, [string]$Name) {
    foreach ($s in $Ini) { if ($s.Name -eq $Name) { return $s } }
    return $null
}

function Set-SectionLines($Ini, [string]$Name, $Lines) {
    $s = Get-Section $Ini $Name
    if ($null -eq $s) {
        $s = @{ Name = $Name; Lines = (New-Object System.Collections.ArrayList) }
        [void]$Ini.Add($s)
    }
    $s.Lines.Clear()
    foreach ($l in @($Lines)) { if ($null -ne $l) { [void]$s.Lines.Add([string]$l) } }
}

function Set-IniKey($Ini, [string]$Section, [string]$Key, [string]$Value) {
    $s = Get-Section $Ini $Section
    if ($null -eq $s) { Set-SectionLines $Ini $Section @(); $s = Get-Section $Ini $Section }
    for ($i = 0; $i -lt $s.Lines.Count; $i++) {
        if ($s.Lines[$i].StartsWith("$Key=", [StringComparison]::OrdinalIgnoreCase)) { $s.Lines[$i] = "$Key=$Value"; return }
    }
    $at = $s.Lines.Count
    while ($at -gt 0 -and $s.Lines[$at - 1] -eq '') { $at-- }
    $s.Lines.Insert($at, "$Key=$Value")
}

function ConvertTo-Pairs($Lines) {
    $h = [ordered]@{}
    foreach ($l in @($Lines)) { if ($l -match '^([^=]+)=(.*)$') { $h[$matches[1]] = $matches[2] } }
    return $h
}

# ---------- Characters and files ----------

function Get-Characters([string]$EqPath) {
    Get-ChildItem -LiteralPath $EqPath -Filter *.ini -File -ErrorAction SilentlyContinue | ForEach-Object {
        if ($_.Name -cmatch '^([A-Za-z]+)_([a-z0-9]+)_([A-Z]{3})\.ini$' -and $matches[1] -ne 'UI') {
            [pscustomobject]@{ Name = $matches[1]; Server = $matches[2]; Class = $matches[3] }
        }
    }
}

function Get-CharPaths([string]$EqPath, $Char) {
    $id = "$($Char.Name)_$($Char.Server)"
    $p = @{
        Char = Join-Path $EqPath "${id}_$($Char.Class).ini"
        Ui = Join-Path $EqPath "UI_${id}_$($Char.Class).ini"
        Inventory = Join-Path $EqPath "${id}-Inventory.txt"
        Client = Join-Path $EqPath 'eqclient.ini'
    }
    foreach ($k in $script:LootKinds) { $p["LF_$k"] = Join-Path $EqPath "userdata\LF_${k}_$id.ini" }
    return $p
}

# Items in bags and worn slots. Returns $null when the character has no exported list.
function Get-Inventory([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $items = New-Object System.Collections.ArrayList
    foreach ($line in [IO.File]::ReadAllLines($Path, $script:Enc)) {
        if ($line -match '^KeyRing\t') { break }
        $f = $line -split "`t"
        if ($f.Count -lt 3 -or $f[0] -eq 'Location' -or $f[0] -match '^(Bank|SharedBank)' -or $f[2] -notmatch '^\d+$' -or [int]$f[2] -le 0) { continue }
        [void]$items.Add([pscustomobject]@{ Id = [int]$f[2]; Name = $f[1] })
    }
    return , $items
}

function Get-Resolution([string]$EqPath, $UiIni) {
    $found = @{}
    foreach ($s in $UiIni) { foreach ($l in $s.Lines) { if ($l -match '^XPos(\d+x\d+)=') { $found[$matches[1]] = 1 + $found[$matches[1]] } } }
    $client = Read-Ini (Join-Path $EqPath 'eqclient.ini')
    $v = Get-Section $client 'VideoMode'
    $here = $null
    if ($v) {
        $p = ConvertTo-Pairs $v.Lines
        $here = if ($p['Fullscreen'] -eq '1') { "$($p['Width'])x$($p['Height'])" } else { "$($p['WindowedWidth'])x$($p['WindowedHeight'])" }
        if ($here -notmatch '^\d+x\d+$') { $here = $null }
    }
    $common = $found.Keys | Sort-Object { $found[$_] } -Descending | Select-Object -First 1
    return @{ Here = $here; InUi = $common; HasHere = ($here -and $found.ContainsKey($here)) }
}

# The screen size most windows in a layout are stored under. eqclient.ini can be out of date
# (a maximized window is one cause to suspect), so the layout itself is the better guide.
function Get-MainSize($Sections, [string]$Preferred) {
    $count = @{}
    foreach ($s in $Sections) { foreach ($l in $s.Lines) { if ($l -match '^XPos(\d+x\d+)=') { $count[$matches[1]] = 1 + $count[$matches[1]] } } }
    if (-not $count.Count) { return $Preferred }
    $most = ($count.Values | Measure-Object -Maximum).Maximum
    if ($Preferred -and $count[$Preferred] -eq $most) { return $Preferred }
    return $count.Keys | Where-Object { $count[$_] -eq $most } | Sort-Object | Select-Object -First 1
}

# ---------- Hotbar buttons ----------

function ConvertFrom-Button([string]$Value) {
    $f = $Value -split ',', 6
    if ($f.Count -ge 6 -and $f[1] -match '^A\d+$' -and $f[3] -match '^\d+$' -and [int]$f[3] -gt 0) {
        return [pscustomobject]@{ IsItem = $true; Id = [int]$f[3]; Icon = $f[1]; Name = $f[5] }
    }
    return [pscustomobject]@{ IsItem = $false }
}

function Get-ItemButtons($CharIni) {
    foreach ($s in $CharIni) {
        if ($s.Name -notmatch '^HotButtons\d*$') { continue }
        foreach ($l in $s.Lines) {
            if ($l -match '^(Page\d+Button\d+)=(.*)$') {
                $slot = $matches[1]; $value = $matches[2]
                $b = ConvertFrom-Button $value
                if ($b.IsItem) { [pscustomobject]@{ Section = $s.Name; Slot = $slot; Value = $value; Id = $b.Id; Icon = $b.Icon; Name = $b.Name } }
            }
        }
    }
}

# ---------- Setups saved by other computers ----------

# Google Drive shows folders backed up by other PCs under "Other computers\<PC name>".
# Returns those that hold saved setups. They are only read, never written.
function Get-OtherStores([string]$StorePath) {
    $roots = $script:DriveRoots
    if ($null -eq $roots) { $roots = @(Get-PSDrive -PSProvider FileSystem | ForEach-Object { $_.Root }) }
    foreach ($root in $roots) {
        # A PC saving somewhere else still needs what was saved to My Drive.
        $shared = Join-Path $root 'My Drive\EQHotbars'
        if ($shared -ne $StorePath -and (Test-Path -LiteralPath (Join-Path $shared 'setups'))) {
            [pscustomobject]@{ Computer = 'My Drive'; Path = $shared }
        }
        $others = Join-Path $root 'Other computers'
        foreach ($pc in Get-ChildItem -LiteralPath $others -Directory -ErrorAction SilentlyContinue) {
            # The backed-up folder is the setups folder itself, or has it one level down.
            $folders = @(Get-ChildItem -LiteralPath $pc.FullName -Directory -ErrorAction SilentlyContinue)
            $folders += @($folders | ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Directory -ErrorAction SilentlyContinue })
            foreach ($f in $folders) {
                if ($f.FullName -ne $StorePath -and (Test-Path -LiteralPath (Join-Path $f.FullName 'setups'))) {
                    [pscustomobject]@{ Computer = $pc.Name; Path = $f.FullName }
                }
            }
        }
    }
}

# ---------- Mount list (shared through the storage folder) ----------

# This PC's list, plus anything other computers have added.
function Read-Mounts([string]$StorePath) {
    $m = Read-MountFile $StorePath
    foreach ($o in @(Get-OtherStores $StorePath)) {
        if (-not (Test-Path -LiteralPath (Join-Path $o.Path 'mounts.json'))) { continue }
        $theirs = Read-MountFile $o.Path
        foreach ($x in $theirs.Mounts) { if ($m.NotMounts -notcontains $x.Id) { Add-Mount $m $x.Id $x.Name $x.Icon } }
        foreach ($id in $theirs.NotMounts) { if (-not (Find-Mount $m $id '') -and $m.NotMounts -notcontains $id) { [void]$m.NotMounts.Add($id) } }
        foreach ($k in @($theirs.Choices.Keys)) { if (-not $m.Choices.ContainsKey($k)) { $m.Choices[$k] = $theirs.Choices[$k] } }
    }
    return $m
}

function Read-MountFile([string]$StorePath) {
    $m = @{ Mounts = (New-Object System.Collections.ArrayList); NotMounts = (New-Object System.Collections.ArrayList); Choices = @{} }
    $path = Join-Path $StorePath 'mounts.json'
    if (Test-Path -LiteralPath $path) {
        $j = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
        foreach ($x in @($j.Mounts)) { if ($x) { [void]$m.Mounts.Add(@{ Id = [int]$x.Id; Name = [string]$x.Name; Icon = [string]$x.Icon }) } }
        foreach ($x in @($j.NotMounts)) { if ($x) { [void]$m.NotMounts.Add([int]$x) } }
        if ($j.Choices) { foreach ($p in $j.Choices.PSObject.Properties) { $m.Choices[$p.Name] = [int]$p.Value } }
    } else {
        [void]$m.Mounts.Add(@{ Id = 166853; Name = "Bestowed Ivory Steed's Saddle"; Icon = 'A2902' })
    }
    return $m
}

function Save-Mounts([string]$StorePath, $Mounts) {
    New-Item -ItemType Directory -Force $StorePath | Out-Null
    ConvertTo-Json -InputObject $Mounts -Depth 5 | Set-Content -LiteralPath (Join-Path $StorePath 'mounts.json') -Encoding UTF8
}

function Find-Mount($Mounts, [int]$Id, [string]$Name) {
    foreach ($m in $Mounts.Mounts) {
        if ($m.Id -gt 0 -and $m.Id -eq $Id) { return $m }
        if ($m.Id -le 0 -and $m.Name -eq $Name) { return $m }
    }
    return $null
}

function Add-Mount($Mounts, [int]$Id, [string]$Name, [string]$Icon) {
    $m = Find-Mount $Mounts $Id $Name
    if (-not $m) { $m = @{ Id = $Id; Name = $Name; Icon = $Icon }; [void]$Mounts.Mounts.Add($m) }
    if ($Id -gt 0) { $m.Id = $Id; [void]$Mounts.NotMounts.Remove($Id) }
    if ($Icon) { $m.Icon = $Icon }
}

# Returns $true if the item is a mount. Unknown items with mount-like names are confirmed once.
function Test-Mount($Mounts, [int]$Id, [string]$Name, [string]$Icon, [scriptblock]$Confirm) {
    if (Find-Mount $Mounts $Id $Name) { if ($Icon) { Add-Mount $Mounts $Id $Name $Icon }; return $true }
    if ($Mounts.NotMounts -contains $Id -or $Name -notmatch $script:MountNamePattern) { return $false }
    if (-not $Confirm) { return $false }
    if (& $Confirm $Name) { Add-Mount $Mounts $Id $Name $Icon; return $true }
    [void]$Mounts.NotMounts.Add($Id)
    return $false
}

# ---------- Save ----------

function Save-Setup {
    param([string]$EqPath, [string]$StorePath, $Char, [scriptblock]$ConfirmMount)
    $paths = Get-CharPaths $EqPath $Char
    if (-not (Test-Path -LiteralPath $paths.Char)) { throw "No settings file for $($Char.Name)." }
    $ci = Read-Ini $paths.Char
    $ui = Read-Ini $paths.Ui
    $res = Get-Resolution $EqPath $ui
    $size = Get-MainSize $ui $res.Here
    $setup = [ordered]@{
        Version = 1
        Class = $Char.Class
        Source = $Char.Name
        Server = $Char.Server
        SavedAt = (Get-Date -Format 's')
        Resolution = $size
        CharSections = @($ci | Where-Object { $_.Name -match '^(Socials|HotButtons\d*)$' } | ForEach-Object { @{ Name = $_.Name; Lines = @($_.Lines) } })
        UiSections = @($ui | Where-Object { $null -ne $_.Name } | ForEach-Object { @{ Name = $_.Name; Lines = @($_.Lines) } })
        Loot = @{}
        TextColors = @()
    }
    foreach ($k in $script:LootKinds) {
        $f = $paths["LF_$k"]
        if (Test-Path -LiteralPath $f) { $setup.Loot[$k] = @([IO.File]::ReadAllLines($f, $script:Enc)) }
    }
    $colors = Get-Section (Read-Ini $paths.Client) 'TextColors'
    if ($colors) { $setup.TextColors = @($colors.Lines | Where-Object { $_ }) }

    $mounts = Read-Mounts $StorePath
    foreach ($b in @(Get-ItemButtons $ci)) { [void](Test-Mount $mounts $b.Id $b.Name $b.Icon $ConfirmMount) }
    Save-Mounts $StorePath $mounts

    $dir = Join-Path $StorePath 'setups'
    New-Item -ItemType Directory -Force (Join-Path $dir 'history') | Out-Null
    $file = Join-Path $dir "$($Char.Class).json"
    if (Test-Path -LiteralPath $file) {
        Copy-Item -LiteralPath $file (Join-Path $dir "history\$($Char.Class)-$(Get-Date -Format 'yyyyMMdd-HHmmssfff').json")
    }
    ConvertTo-Json -InputObject $setup -Depth 6 | Set-Content -LiteralPath $file -Encoding UTF8
    return $setup
}

# This PC's setups and those from other computers, newest first within each class.
# Computer is empty for this PC's own.
function Get-Setups([string]$StorePath) {
    $stores = @([pscustomobject]@{ Computer = ''; Path = $StorePath }) + @(Get-OtherStores $StorePath)
    $seen = @{}
    $all = foreach ($store in $stores) {
        Get-ChildItem -LiteralPath (Join-Path $store.Path 'setups') -Filter *.json -File -ErrorAction SilentlyContinue | ForEach-Object {
            # Other folders named "setups" may hold unrelated or half-synced files; skip those.
            try { $s = Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return }
            if (-not ($s.Class -and $s.Source -and $s.SavedAt -and $s.CharSections)) { return }
            $key = "$($s.Class)|$($s.Source)|$($s.SavedAt)"
            if ($seen[$key]) { return }
            $seen[$key] = $true
            $s | Add-Member -NotePropertyName Computer -NotePropertyValue $store.Computer -PassThru
        }
    }
    $all | Sort-Object Class, @{ Expression = 'SavedAt'; Descending = $true }
}

# ---------- Apply ----------

function Convert-UiLine([string]$Key, [string]$Value, [string]$From, [string]$To) {
    if (-not $From -or -not $To -or $From -eq $To -or -not $Key.EndsWith($From)) { return @($Key, $Value) }
    $base = $Key.Substring(0, $Key.Length - $From.Length)
    $a = $From -split 'x'; $b = $To -split 'x'
    $n = 0
    if ([int]::TryParse($Value, [ref]$n) -and $n -gt 0) {
        if ($base -match '^(Restore)?(XPos|Width)$') { $Value = [string][int][Math]::Round($n * [double]$b[0] / [double]$a[0]) }
        elseif ($base -match '^(Restore)?(YPos|Height)$') { $Value = [string][int][Math]::Round($n * [double]$b[1] / [double]$a[1]) }
    }
    return @("$base$To", $Value)
}

function Merge-Hotbars($Setup, $Target, $Inventory, $Mounts, [string]$CharKey, [scriptblock]$ConfirmMount, [scriptblock]$ChooseMount, $Log) {
    $source = @($Setup.CharSections | Where-Object { $_.Name -match '^HotButtons\d*$' })
    if (-not $source.Count) { $Log.Add('Hotbars: the saved setup has none; yours are kept.'); return }

    $own = @{}; foreach ($b in @(Get-ItemButtons $Target)) { $own[$b.Id] = $b.Value }
    $old = @{}
    foreach ($s in $Target) {
        if ($s.Name -match '^HotButtons\d*$') { $old[$s.Name] = ConvertTo-Pairs $s.Lines }
    }

    $myMounts = @()
    if ($null -ne $Inventory) {
        $seen = @{}
        $myMounts = @(foreach ($i in $Inventory) {
            if (-not $seen[$i.Id] -and (Test-Mount $Mounts $i.Id $i.Name '' $ConfirmMount)) { $seen[$i.Id] = $true; $i }
        })
    }

    $written = @{}
    foreach ($sec in $source) {
        $lines = New-Object System.Collections.ArrayList
        $bar = if ($sec.Name -eq 'HotButtons') { 1 } else { [int]($sec.Name -replace '\D') }
        foreach ($line in @($sec.Lines)) {
            if ($line -notmatch '^(Page(\d+)Button(\d+))=(.*)$') { [void]$lines.Add($line); continue }
            $slot = $matches[1]; $where = "bar $bar, page $($matches[2]), button $($matches[3])"; $value = $matches[4]
            $b = ConvertFrom-Button $value
            if ($b.IsItem) {
                $isMount = Test-Mount $Mounts $b.Id $b.Name $b.Icon $ConfirmMount
                $has = ($null -eq $Inventory) -or [bool]($Inventory | Where-Object { $_.Id -eq $b.Id })
                if ($has) {
                    if ($own.ContainsKey($b.Id)) { $value = $own[$b.Id] }
                    $Log.Add("  item: $($b.Name) -> $where")
                } else {
                    $pick = $null
                    if ($isMount -and $myMounts.Count -eq 1) { $pick = $myMounts[0] }
                    elseif ($isMount -and $myMounts.Count -gt 1) {
                        $pick = $myMounts | Where-Object { $_.Id -eq $Mounts.Choices[$CharKey] } | Select-Object -First 1
                        if (-not $pick -and $ChooseMount) {
                            $name = & $ChooseMount @($myMounts | ForEach-Object { $_.Name })
                            $pick = $myMounts | Where-Object { $_.Name -eq $name } | Select-Object -First 1
                            if ($pick) { $Mounts.Choices[$CharKey] = $pick.Id }
                        }
                    }
                    $new = $null
                    if ($pick) {
                        if ($own.ContainsKey($pick.Id)) { $new = $own[$pick.Id] }
                        else {
                            $known = Find-Mount $Mounts $pick.Id $pick.Name
                            if ($known.Icon) { $new = "M-1,$($known.Icon),0000000000000000,$($pick.Id),,$($pick.Name)" }
                            else { $Log.Add("  ! $($pick.Name) has no known icon. Put it on a hotbar once on that character, then apply again.") }
                        }
                    }
                    if ($new) { $value = $new; $Log.Add("  mount: $($pick.Name) in place of $($b.Name) -> $where") }
                    elseif ($old[$sec.Name] -and $old[$sec.Name].Contains($slot)) {
                        $value = $old[$sec.Name][$slot]; $Log.Add("  skipped $($b.Name): $where keeps what it had")
                    } else { $Log.Add("  skipped $($b.Name): $where left empty"); continue }
                }
            }
            [void]$lines.Add("$slot=$value")
        }
        Set-SectionLines $Target $sec.Name $lines
        $written[$sec.Name] = $true
        $Log.Add("Hotbar ${bar}: included.")
    }
    foreach ($s in @($Target | Where-Object { $_.Name -match '^HotButtons\d*$' -and -not $written[$_.Name] })) {
        $Target.Remove($s)
        $Log.Add("  removed [$($s.Name)] (not in the saved setup)")
    }
}

# New position, along one axis, for a window whose size stays the same: keep its distance from the
# near edge, the far edge or the middle, whichever it is closest to. Neighbours stay side by side.
function Move-FixedWindow([int]$Pos, [int]$Length, [int]$From, [int]$To) {
    $middle = $Pos + $Length / 2
    $shift = if ($middle -lt $From / 3) { 0 } elseif ($middle -gt 2 * $From / 3) { $To - $From } else { ($To - $From) / 2 }
    return [Math]::Max(0, [int][Math]::Round($Pos + $shift))
}

# One window's settings, with its positions and sizes worked out for each screen size in $To.
# $From is the size the layout was really made at; a window without it uses what it has.
function Convert-UiSection($Lines, [string]$From, [string[]]$To, [string]$Fallback, [switch]$FixedSize) {
    $out = [ordered]@{}; $sized = [ordered]@{}
    $pairs = ConvertTo-Pairs $Lines
    foreach ($k in $pairs.Keys) {
        if ($k -match '^(.*\D)(\d+x\d+)$') {
            if (-not $sized.Contains($matches[1])) { $sized[$matches[1]] = [ordered]@{} }
            $sized[$matches[1]][$matches[2]] = $pairs[$k]
        } else { $out[$k] = $pairs[$k] }
    }
    foreach ($size in $To) {
        foreach ($base in $sized.Keys) {
            $have = $sized[$base]
            $src = @($From, $size, $Fallback | Where-Object { $_ -and $have.Contains($_) }) + @($have.Keys) | Select-Object -First 1
            if (-not $FixedSize) {
                $r = Convert-UiLine "$base$src" $have[$src] $src $size
                $out[$r[0]] = $r[1]
                continue
            }
            $value = $have[$src]
            if ($src -ne $size -and $base -match '^(Restore)?([XY])Pos$') {
                $length = "$($matches[1])$(@{ X = 'Width'; Y = 'Height' }[$matches[2]])"
                $axis = @{ X = 0; Y = 1 }[$matches[2]]
                $n = 0
                if ([int]::TryParse($value, [ref]$n) -and $n -gt 0) {
                    $len = if ($sized.Contains($length)) { [int]$sized[$length][$src] } else { 0 }
                    $value = [string](Move-FixedWindow $n $len ($src -split 'x')[$axis] ($size -split 'x')[$axis])
                }
            }
            $out["$base$size"] = $value
        }
    }
    return $out
}

# Builds the new file contents without writing anything.
function New-ApplyPlan {
    param(
        [string]$EqPath, [string]$StorePath, $Setup, $Char,
        [string[]]$Parts, [string]$FollowTarget, $Macro,
        [scriptblock]$ConfirmMount, [scriptblock]$ChooseMount
    )
    if ($Char.Class -ne $Setup.Class) { throw "$($Char.Name) is a $($Char.Class); this setup is for $($Setup.Class)." }
    $paths = Get-CharPaths $EqPath $Char
    $log = New-Object 'System.Collections.Generic.List[string]'
    $files = [ordered]@{}
    $mounts = Read-Mounts $StorePath
    $inv = Get-Inventory $paths.Inventory
    $ci = Read-Ini $paths.Char
    $ciBefore = ConvertTo-IniText $ci

    if ($Parts -contains 'Macros') {
        $src = @($Setup.CharSections | Where-Object { $_.Name -eq 'Socials' })
        if ($src.Count) {
            $now = Get-Section $ci 'Socials'
            $newPairs = ConvertTo-Pairs $src[0].Lines
            if ($now) {
                $p = ConvertTo-Pairs $now.Lines
                foreach ($k in @($p.Keys)) { if ($k -match 'Name$' -and -not $newPairs.Contains($k)) { $log.Add("  removed macro '$($p[$k])'") } }
            }
            Set-SectionLines $ci 'Socials' $src[0].Lines
            foreach ($k in @($newPairs.Keys)) { if ($k -match 'Name$') { $log.Add("  macro '$($newPairs[$k])'") } }
            $log.Add('Macros: included.')
        } else { $log.Add('Macros: the saved setup has none; yours are kept.') }
    }

    if ($Parts -contains 'Hotbars') {
        if ($null -eq $inv) { $log.Add('No inventory list for this character: assuming it has every item.') }
        else { $log.Add("Using inventory list from $((Get-Item -LiteralPath $paths.Inventory).LastWriteTime).") }
        Merge-Hotbars $Setup $ci $inv $mounts "$($Char.Name)_$($Char.Server)" $ConfirmMount $ChooseMount $log
        if ($Parts -notcontains 'Macros') { $log.Add('Note: macro buttons point at macro positions, and you are not copying macros.') }
    }

    if ($FollowTarget) {
        $s = Get-Section $ci 'Socials'
        if ($s) {
            $follow = @{}
            foreach ($l in $s.Lines) { if ($l -match '^(Page\d+Button\d+)Line\d+=.*/follow') { $follow[$matches[1]] = $true } }
            for ($i = 0; $i -lt $s.Lines.Count; $i++) {
                if ($s.Lines[$i] -match '^(Page\d+Button\d+)(Line\d+=.*)$' -and $follow[$matches[1]]) {
                    $s.Lines[$i] = $matches[1] + ($matches[2] -replace '(?i)(/target\s+)[A-Za-z]+', "`${1}$FollowTarget")
                }
            }
            if ($follow.Count) { $log.Add("Follow macros now target $FollowTarget.") }
        }
    }

    # $Macro: @{ Name; Lines; Page; Button; Bar; Slot }  (Bar 0 = no hotbar button)
    if ($Macro) {
        $key = "Page$($Macro.Page)Button$($Macro.Button)"
        $s = Get-Section $ci 'Socials'
        $keep = @()
        if ($s) {
            $p = ConvertTo-Pairs $s.Lines
            if ($p.Contains("${key}Name")) { $log.Add("  ! replaces macro '$($p["${key}Name"])' at page $($Macro.Page), button $($Macro.Button)") }
            $keep = @($s.Lines | Where-Object { $_ -notmatch "^$key(Name|Color|Line\d+)=" })
        }
        $new = @("${key}Name=$($Macro.Name)", "${key}Color=0")
        $n = 1; foreach ($l in @($Macro.Lines)) { $new += "${key}Line$n=$l"; $n++ }
        Set-SectionLines $ci 'Socials' (@($keep) + $new)
        $log.Add("Macro '$($Macro.Name)' added at page $($Macro.Page), button $($Macro.Button).")
        if ($Macro.Bar -gt 0) {
            $section = if ($Macro.Bar -eq 1) { 'HotButtons' } else { "HotButtons$($Macro.Bar)" }
            $index = ($Macro.Page - 1) * 12 + $Macro.Button - 1
            $bs = Get-Section $ci $section
            if ($bs -and (ConvertTo-Pairs $bs.Lines).Contains("Page1Button$($Macro.Slot)")) { $log.Add("  ! replaces what was on bar $($Macro.Bar), button $($Macro.Slot)") }
            Set-IniKey $ci $section "Page1Button$($Macro.Slot)" "E$index,@-1,0000000000000000,0,$($Macro.Name),"
            $log.Add("  button placed on bar $($Macro.Bar), button $($Macro.Slot).")
        }
    }
    if ((ConvertTo-IniText $ci) -cne $ciBefore) { $files[$paths.Char] = ConvertTo-IniText $ci }

    if ($Parts -contains 'Windows' -or $Parts -contains 'Chat') {
        $ui = Read-Ini $paths.Ui
        $before = ConvertTo-IniText $ui
        $res = Get-Resolution $EqPath $ui
        $from = Get-MainSize $Setup.UiSections $Setup.Resolution
        $mine = Get-MainSize $ui $res.Here
        if (-not (Test-Path -LiteralPath $paths.Ui)) {
            # A character new to this PC: go by the layout used here most recently.
            foreach ($f in Get-ChildItem -LiteralPath $EqPath -Filter UI_*.ini -File | Sort-Object LastWriteTime -Descending) {
                $mine = Get-MainSize (Read-Ini $f.FullName) $res.Here
                if ($mine) { break }
            }
        }
        $to = @($res.Here, $mine | Where-Object { $_ } | Select-Object -Unique)
        if (-not $to.Count) { $to = @($from) }
        foreach ($sec in @($Setup.UiSections)) {
            $isChat = $sec.Name -match $script:ChatSection
            if (($isChat -and $Parts -notcontains 'Chat') -or (-not $isChat -and $Parts -notcontains 'Windows')) { continue }
            if ($sec.Name -eq 'ChatManager' -or -not (Get-Section $ui $sec.Name)) { Set-SectionLines $ui $sec.Name @() }
            if ($sec.Name -eq 'ChatManager') { Set-SectionLines $ui $sec.Name $sec.Lines; continue }
            # Hotbar buttons are a fixed number of pixels; a narrower window wraps them onto more rows.
            $new = Convert-UiSection $sec.Lines $from $to $Setup.Resolution -FixedSize:($sec.Name -match '^HotButtonWnd\d*$')
            foreach ($k in $new.Keys) { Set-IniKey $ui $sec.Name $k $new[$k] }
        }
        if ($from) { $log.Add("Window layout: made at $from, written for $($to -join ' and ').") }
        if ($Parts -contains 'Windows') { $log.Add('Window positions and sizes: included.') }
        if ($Parts -contains 'Chat') { $log.Add('Chat windows and routing: included.') }
        if ((ConvertTo-IniText $ui) -cne $before) { $files[$paths.Ui] = ConvertTo-IniText $ui }
    }

    if ($Parts -contains 'Loot') {
        foreach ($k in $script:LootKinds) {
            $lines = $Setup.Loot.$k
            if ($null -eq $lines) { $log.Add("Loot filter ${k}: not in the saved setup; yours is kept."); continue }
            $files[$paths["LF_$k"]] = (@($lines) -join "`r`n") + "`r`n"
            $log.Add("Loot filter ${k}: included ($(@($lines | Where-Object { $_ -match '^\d' }).Count) items).")
        }
    }

    if ($Parts -contains 'Colors' -and @($Setup.TextColors).Count) {
        $client = Read-Ini $paths.Client
        $before = ConvertTo-IniText $client
        $pairs = ConvertTo-Pairs $Setup.TextColors
        foreach ($k in $pairs.Keys) { Set-IniKey $client 'TextColors' $k $pairs[$k] }
        if ((ConvertTo-IniText $client) -cne $before) {
            $files[$paths.Client] = ConvertTo-IniText $client
            $log.Add('Chat text colors: included (affects every character on this PC).')
        } else { $log.Add('Chat text colors already match.') }
    }

    return @{ Files = $files; Log = $log; Mounts = $mounts; Char = $Char; ClientPath = $paths.Client }
}

# ---------- Writing, backups, restore ----------

function Invoke-ApplyPlan($Plan, [string]$StorePath, [string]$BackupRoot) {
    Save-Mounts $StorePath $Plan.Mounts
    if (-not $Plan.Files.Count) { return $null }
    $dir = Join-Path $BackupRoot "$($Plan.Char.Name)_$($Plan.Char.Server)\$(Get-Date -Format 'yyyyMMdd-HHmmssfff')"
    New-Item -ItemType Directory -Force $dir | Out-Null
    $manifest = @(); $i = 0
    foreach ($path in $Plan.Files.Keys) {
        $existed = Test-Path -LiteralPath $path
        $copy = "$i-$(Split-Path $path -Leaf)"; $i++
        if ($existed) { Copy-Item -LiteralPath $path (Join-Path $dir $copy) }
        $manifest += @{ Path = $path; Copy = $copy; Existed = $existed }
    }
    ConvertTo-Json -InputObject $manifest | Set-Content -LiteralPath (Join-Path $dir 'manifest.json') -Encoding UTF8
    foreach ($path in $Plan.Files.Keys) {
        New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
        [IO.File]::WriteAllText("$path.eqhb", $Plan.Files[$path], $script:Enc)
        Move-Item -LiteralPath "$path.eqhb" -Destination $path -Force
    }
    return $dir
}

function Restore-LastBackup($Char, [string]$BackupRoot) {
    $root = Join-Path $BackupRoot "$($Char.Name)_$($Char.Server)"
    $last = Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Where-Object Name -notmatch 'restored' | Sort-Object Name | Select-Object -Last 1
    if (-not $last) { throw "No backup for $($Char.Name)." }
    $manifest = Get-Content -LiteralPath (Join-Path $last.FullName 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($m in @($manifest)) {
        if ($m.Existed) { Copy-Item -LiteralPath (Join-Path $last.FullName $m.Copy) -Destination $m.Path -Force }
        elseif (Test-Path -LiteralPath $m.Path) { Remove-Item -LiteralPath $m.Path }
    }
    Rename-Item -LiteralPath $last.FullName "$($last.Name)-restored"
    return $last.Name
}
