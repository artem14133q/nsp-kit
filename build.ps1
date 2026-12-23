param(
    [string]$Project = "$PSScriptRoot\input",
    [string]$Title = "Homebrew",
    [string]$Author = "Developer",
    [string]$Version = "1.0.0",
    [string]$Keys = "$HOME\.switch\prod.keys"
)
$ErrorActionPreference = 'Stop'
$bin = "$PSScriptRoot\runtime\tools\bin"
$logo = "$PSScriptRoot\runtime\deps\logo"
function RunTool([string]$Name, [string[]]$Arguments) {
    & "$bin\$Name.exe" @Arguments | Where-Object { $_ -notmatch '^\s*Key area key' }
    if ($LASTEXITCODE -ne 0) { throw "$Name failed: $LASTEXITCODE" }
}
$Project = (Resolve-Path -LiteralPath $Project).ProviderPath
$Keys = (Resolve-Path -LiteralPath $Keys).ProviderPath
foreach ($file in 'app.elf','app.json','icon.jpg') {
    if (!(Test-Path -LiteralPath "$Project\$file" -PathType Leaf)) { throw "Missing $Project\$file" }
}
$config = Get-Content -LiteralPath "$Project\app.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$id = $config.program_id
if (!$id) { $id = $config.title_id }
if ($id -notmatch '^0x[0-9a-f]{16}$') { throw 'Invalid program_id or title_id in app.json' }
$id = $id.Substring(2)
$work = New-Item -ItemType Directory -Path "$PSScriptRoot\.build-$([guid]::NewGuid())"
Push-Location -LiteralPath $work.FullName
try {
    New-Item -ItemType Directory -Path 'exefs','control' | Out-Null
    RunTool elf2nso @("$Project\app.elf", 'exefs\main')
    RunTool npdmtool @("$Project\app.json", 'exefs\main.npdm')
    # Windows nacptool uses narrow argv. Populate the 12 language entries in UTF-8.
    RunTool nacptool @('--create', 'Homebrew', 'Developer', $Version, 'control\control.nacp', "--titleid=$id")
    $nameBytes = [Text.Encoding]::UTF8.GetBytes($Title)
    $authorBytes = [Text.Encoding]::UTF8.GetBytes($Author)
    if ($nameBytes.Length -ge 0x200 -or $authorBytes.Length -ge 0x100) { throw 'Title or author too long' }
    $entry = New-Object byte[] 0x300
    $nameBytes.CopyTo($entry, 0)
    $authorBytes.CopyTo($entry, 0x200)
    $nacp = [IO.File]::OpenWrite("$($work.FullName)\control\control.nacp")
    try {
        for ($i = 0; $i -lt 12; $i++) { $nacp.Write($entry, 0, $entry.Length) }
    } finally { $nacp.Dispose() }
    $langs = 'AmericanEnglish BritishEnglish Japanese French German LatinAmericanSpanish Spanish Italian Dutch CanadianFrench Portuguese Russian Korean TraditionalChinese SimplifiedChinese BrazilianPortuguese'
    foreach ($lang in $langs.Split(' ')) {
        Copy-Item -LiteralPath "$Project\icon.jpg" -Destination "control\icon_$lang.dat"
    }
    $romfs = "$Project\romfs"
    if (!(Test-Path -LiteralPath $romfs -PathType Container)) {
        $romfs = 'romfs'
        New-Item -ItemType Directory -Path $romfs | Out-Null
        Set-Content -Path 'romfs\README.txt' -Value 'No bundled assets' -Encoding ASCII
    }
    RunTool hacbrewpack @('-k', $Keys, '--titleid', $id, '--exefsdir', 'exefs',
        '--controldir', 'control', '--romfsdir', $romfs, '--logodir', $logo,
        '--nspdir', 'out', '--ncadir', 'nca', '--tempdir', 'temp', '--backupdir', 'backup')
    $packages = @(Get-ChildItem -Path 'out\*.nsp' -File)
    if ($packages.Count -ne 1 -or !$packages[0].Length) { throw 'Expected one NSP file' }
    Move-Item -LiteralPath $packages[0].FullName -Destination "$PSScriptRoot\$id.nsp" -Force
    Write-Host "OK: $PSScriptRoot\$id.nsp"
} finally {
    Pop-Location
    Remove-Item -LiteralPath $work.FullName -Recurse -Force
}
