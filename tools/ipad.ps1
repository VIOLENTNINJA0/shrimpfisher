$ErrorActionPreference = "Stop"

$GodotExe = "C:\Users\Viole\Downloads\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe"
$ProjectDir = (Get-Item "$PSScriptRoot\..").FullName
$BuildDir = Join-Path $ProjectDir "build"
$NewPck = Join-Path $BuildDir "new.pck"
$BaseIpa = Join-Path $BuildDir "ShrimpFisher-base.ipa"

if (-not (Test-Path $BuildDir)) {
    New-Item -ItemType Directory -Path $BuildDir | Out-Null
}

Write-Host "Exporting PCK via Godot headless..."
& $GodotExe --headless --path "$ProjectDir" --export-pack "iOS" "$NewPck"
if ($LASTEXITCODE -ne 0) {
    throw "Godot export-pack failed with exit code $LASTEXITCODE."
}

if (-not (Test-Path $NewPck)) {
    throw "Exported PCK file not found at $NewPck."
}

if (-not (Test-Path $BaseIpa)) {
    throw "Base IPA file not found at $BaseIpa."
}

$TempIpa = [System.IO.Path]::GetTempFileName() + ".zip"
Copy-Item -Path $BaseIpa -Destination $TempIpa -Force

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$zip = [System.IO.Compression.ZipFile]::Open($TempIpa, [System.IO.Compression.ZipArchiveMode]::Update)
try {
    $matchingEntries = @($zip.Entries | Where-Object {
        $_.FullName -match '^Payload/[^/]+\.app/[^/]+\.pck$' -or $_.FullName -match '^Payload\\[^\\]+\.app\\[^\\]+\.pck$'
    })

    if ($matchingEntries.Count -ne 1) {
        throw "Expected exactly 1 entry matching 'Payload/*.app/*.pck' inside IPA, found $($matchingEntries.Count)."
    }

    $targetEntry = $matchingEntries[0]
    $targetName = $targetEntry.FullName

    $targetEntry.Delete()
    [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $NewPck, $targetName) | Out-Null
}
finally {
    $zip.Dispose()
}

$DownloadsDir = Join-Path $env:USERPROFILE "Downloads"
if (-not (Test-Path $DownloadsDir)) {
    New-Item -ItemType Directory -Path $DownloadsDir | Out-Null
}

$OutputIpa = Join-Path $DownloadsDir "ShrimpFisher.ipa"
Move-Item -Path $TempIpa -Destination $OutputIpa -Force
Write-Host "Output IPA saved to: $OutputIpa"
