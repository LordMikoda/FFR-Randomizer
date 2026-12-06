# Builds a release: the app, then FFRRandomizer-Setup.exe with the app, README
# and mod folder inside, then FFRRandomizer-<version>.zip holding Setup, the
# portable app (Portable\FFRRandomizer.exe) and the README. Output goes to release/<version>/.
# Run: powershell -ExecutionPolicy Bypass -File tools/make_release.ps1 -Version 0.1.1
# -Ue4ss is a folder laid out like the game's Win64 folder (dwmapi.dll, ue4ss\...)
# plus ue4ss-version.txt; Setup offers to install it when a player has no UE4SS.
# It lives outside the vault: copy it from a tested game install. Pass "" to
# leave UE4SS out.
param([Parameter(Mandatory)] [string]$Version, [string]$Ue4ss = "D:\AI Stuff\Exports\UE4SS-4.0.0-rc1")
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root "release\$Version"
$payload = Join-Path $out "payload"
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
New-Item -ItemType Directory -Force (Join-Path $payload "FFRRandomizer") | Out-Null

& cmd /c (Join-Path $root "gui\build.cmd")
if ($LASTEXITCODE -ne 0) { throw "GUI build failed" }
Copy-Item (Join-Path $root "gui\build\FFRRandomizer.exe") $payload
Copy-Item (Join-Path $root "release\README.txt") $payload

# The mod folder, without a player's Randomizer File or spoiler logs.
$mod = Join-Path $root "mod\FFRRandomizer"
foreach ($file in Get-ChildItem $mod -Recurse -File) {
    if ($file.Name -eq "Randomizer.txt" -or $file.Name -like "Spoiler_*") { continue }
    $target = Join-Path (Join-Path $payload "FFRRandomizer") $file.FullName.Substring($mod.Length + 1)
    New-Item -ItemType Directory -Force (Split-Path -Parent $target) | Out-Null
    Copy-Item $file.FullName $target
}

if ($Ue4ss -ne "") {
    if (-not (Test-Path (Join-Path $Ue4ss "ue4ss-version.txt"))) { throw "No ue4ss-version.txt in $Ue4ss" }
    Copy-Item -Recurse $Ue4ss (Join-Path $payload "ue4ss")
}

$setup = Join-Path $out "FFRRandomizer-Setup.exe"
& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root "installer\build.ps1") -Payload $payload -Version $Version -Out $setup
if ($LASTEXITCODE -ne 0) { throw "Installer build failed" }

# Entry names are written by hand so they use forward slashes.
$zipPath = Join-Path $out "FFRRandomizer-$Version.zip"
$zip = [System.IO.Compression.ZipFile]::Open($zipPath, "Create")
try {
    [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $setup, "FFRRandomizer-Setup.exe")
    # The portable app: the same exe Setup installs, for players who only
    # need the new app over a mod that's already new enough.
    [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, (Join-Path $payload "FFRRandomizer.exe"), "Portable/FFRRandomizer.exe")
    [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, (Join-Path $root "release\README.txt"), "README.txt")
    # The app embeds these fonts; the SIL OFL asks for the license to travel with them.
    foreach ($license in "Outfit-OFL.txt", "JetBrainsMono-OFL.txt") {
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, (Join-Path $root "art\fonts\$license"), "Licenses/$license")
    }
} finally {
    $zip.Dispose()
}
Write-Output "Wrote $zipPath ($([Math]::Round((Get-Item $zipPath).Length / 1KB)) KB)"

# The mod-only zip, for sites that hold back uploads with programs in them
# (Nexus): only the mod's Lua and text files, laid out to extract into the
# game folder, plus the three presets as ready Randomizer files with an empty
# seed (the mod picks one on first launch) and README-ModOnly.txt.
$modZipDir = "FFRS/Binaries/Win64/ue4ss/Mods/FFRRandomizer"
# Preset switches, the same as Preset() in the app: WoL, Dark Knight, True Chaos.
$toggleKeys = "items", "shops", "visions", "enemies", "bosses", "abilities", "mix_physical_magic", "finishers",
    "supports", "character_moves", "character_finishers", "mix_character_moves", "character_stats", "gear_stats",
    "gear_passives", "enemy_weaknesses", "status_resistances", "enemy_passives",
    "random_stats", "swap_gear_types", "full_strength", "shops_sell_anything", "story_items"
$presets = @(
    @{ Name = "WoL Mode"; On = 0, 2, 3; Chest = "default"; Encounter = "normal"; Music = "off" },
    @{ Name = "Dark Knight Mode"; On = 0, 1, 2, 3, 4, 5, 7, 8, 9, 10, 14, 15, 16, 17; Chest = "9"; Encounter = "normal"; Music = "shuffle" },
    @{ Name = "True Chaos Mode"; On = (0..22 | Where-Object { $_ -ne 8 -and $_ -ne 12 }); Chest = "50"; Encounter = "double"; Music = "mixed" }
)
$mainLua = [IO.File]::ReadAllText((Join-Path $mod "Scripts\main.lua"))
$template = [regex]::Match($mainLua, '(?s)local SETTINGS_TEMPLATE = \[\[\r?\n(.*?)\]\]').Groups[1].Value
if ($template -eq "") { throw "SETTINGS_TEMPLATE not found in main.lua" }
$modZipPath = Join-Path $out "FFRRandomizer-$Version-ModOnly.zip"
$modZip = [System.IO.Compression.ZipFile]::Open($modZipPath, "Create")
try {
    foreach ($file in Get-ChildItem $mod -Recurse -File) {
        if ($file.Name -eq "Randomizer.txt" -or $file.Name -eq "Status.txt" -or $file.Name -like "Spoiler_*") { continue }
        $entry = "$modZipDir/" + $file.FullName.Substring($mod.Length + 1).Replace('\', '/')
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($modZip, $file.FullName, $entry)
    }
    [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($modZip, (Join-Path $root "release\README-ModOnly.txt"), "$modZipDir/README-ModOnly.txt")
    foreach ($preset in $presets) {
        $values = @{ seed = ""; chest_quantity = $preset.Chest; encounter_rate = $preset.Encounter; music = $preset.Music;
            exp_rate = "1"; gil_rate = "1"; mrp_rate = "1"; open_world = "off";
            shards_hidden = "12"; shards_needed = "8"; start_level = "10"; shard_hints = "on" }
        for ($i = 0; $i -lt $toggleKeys.Count; $i++) {
            $values[$toggleKeys[$i]] = if ($preset.On -contains $i) { "on" } else { "off" }
        }
        $lines = foreach ($line in ($template -split "\r?\n")) {
            if ($line -match '^([a-z_]+)=%s$') {
                if (-not $values.ContainsKey($Matches[1])) { throw "Preset has no value for $($Matches[1])" }
                "$($Matches[1])=$($values[$Matches[1]])"
            } else { $line }
        }
        $entry = $modZip.CreateEntry("$modZipDir/Presets/$($preset.Name).txt")
        $writer = New-Object IO.StreamWriter($entry.Open(), (New-Object Text.UTF8Encoding($false)))
        try { $writer.Write(($lines -join "`r`n")) } finally { $writer.Dispose() }
    }
} finally {
    $modZip.Dispose()
}
Remove-Item -Recurse -Force $payload
Write-Output "Wrote $modZipPath ($([Math]::Round((Get-Item $modZipPath).Length / 1KB)) KB)"
