#requires -Version 7.2
# Disposable Windows CI only. This checks a real GUI launch, not audio or translation.
[CmdletBinding()]
param([ValidateNotNullOrEmpty()][string]$Archive)

$ErrorActionPreference = 'Stop'
if (!$IsWindows -or $env:CI -ne 'true') { throw 'Requires a clean Windows CI runner.' }
if (Get-Process -Name chrome -ErrorAction SilentlyContinue) { throw 'Chrome already running. Refusing to reuse a browser session.' }

$base = Split-Path $PSScriptRoot -Parent
$id = [guid]::NewGuid().ToString('N')
$stage = Join-Path ([IO.Path]::GetTempPath()) "译澜 smoke #$id"
$root = Join-Path $stage 'LingoWave'
$app = Join-Path $root 'app'
$exe = Join-Path $root 'LingoWave.exe'
$assets = 'index.html','style.css','app.js','engine.js','store.js','locale.js'
[void][IO.Directory]::CreateDirectory($app)
try {
    if ($PSBoundParameters.ContainsKey('Archive')) {
        $archivePath = Convert-Path -LiteralPath $Archive
        $name = [IO.Path]::GetFileName($archivePath)
        $checksum = [IO.File]::ReadAllText($archivePath + '.sha256').ReplaceLineEndings("`n")
        # Compute the digest and extract from the same read-only handle.
        $stream = [IO.File]::OpenRead($archivePath)
        try {
            $hash = [Security.Cryptography.SHA256]::Create()
            try { $digest = [Convert]::ToHexString($hash.ComputeHash($stream)).ToLowerInvariant() }
            finally { $hash.Dispose() }
            $expected = $digest + '  ' + $name
            if (!$checksum.Equals($expected) -and !$checksum.Equals($expected + "`n")) {
                throw 'Archive SHA-256 or filename does not match the companion .sha256 file.'
            }

            $stream.Position = 0
            $zip = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Read, $true)
            try {
                $required = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
                [void]$required.Add('LingoWave/LingoWave.exe')
                [void]$required.Add('LingoWave/使用说明.txt')
                [void]$required.Add('LingoWave/app/AppIcon.png')
                foreach ($asset in $assets) { [void]$required.Add("LingoWave/app/$asset") }
                if ($zip.Entries.Count -ne $required.Count) { throw 'Expected exactly nine files in the archive.' }
                # Validate all names before extraction. Remove rejects duplicates,
                # including a duplicate replacing one of the required files.
                foreach ($entry in $zip.Entries) {
                    if (!$required.Remove($entry.FullName)) { throw 'Unexpected or duplicate ZIP entry.' }
                    $kind = ($entry.ExternalAttributes -shr 28) -band 15
                    if ($entry.Length -le 0 -or $kind -notin @(0,8) -or ($entry.ExternalAttributes -band 0x410)) {
                        throw 'ZIP entries must be non-empty regular files.'
                    }
                }
                foreach ($entry in $zip.Entries) {
                    $destination = [IO.Path]::Combine($stage, $entry.FullName)
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $destination, $false)
                    if ([IO.FileInfo]::new($destination).Length -ne $entry.Length) { throw 'Extracted ZIP file size mismatch.' }
                }
                Write-Host "Verified $name SHA-256 $digest and all nine package files."
            } finally { $zip.Dispose() }
        } finally { $stream.Dispose() }
    } else {
        # Mirror package.py, including the icon URL and BOM/CRLF readme.
        Copy-Item -LiteralPath "$base\launcher\LingoWave.exe" -Destination $exe
        Copy-Item -LiteralPath "$base\..\Resources\AppIcon.png" -Destination $app
        $guide = [IO.File]::ReadAllText("$base\使用说明.txt").ReplaceLineEndings([Environment]::NewLine)
        [IO.File]::WriteAllText("$root\使用说明.txt", $guide, [Text.UTF8Encoding]::new($true))
        foreach ($name in $assets) {
            $text = [IO.File]::ReadAllText("$base\src\$name").Replace('../../Resources/AppIcon.png','AppIcon.png')
            [IO.File]::WriteAllText("$app\$name", $text)
        }
    }

    $launcher = Start-Process -FilePath $exe -WorkingDirectory $root -PassThru
    if (!$launcher.WaitForExit(10000) -or $launcher.ExitCode -ne 0) { throw 'Launcher failed or displayed an error dialog.' }
    $until = [DateTime]::UtcNow.AddSeconds(40)
    do {
        $matchesApp = Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" |
            Where-Object { $_.CommandLine -like "*--app=file:///*$id*/LingoWave/app/index.html*" }
        foreach ($browser in $matchesApp) {
            $window = Get-Process -Id $browser.ProcessId -ErrorAction SilentlyContinue
            if ($window.MainWindowHandle -and $window.MainWindowTitle -like '*译澜 · LingoWave*') {
                Write-Host "GUI launch passed: $($window.MainWindowTitle). Speech and translation remain unverified."
                [void]$window.CloseMainWindow() # Only the verified app window in this unique staging directory.
                return
            }
        }
        Start-Sleep -Milliseconds 400
    } while ([DateTime]::UtcNow -lt $until)
    throw 'No matching LingoWave app window. Check desktop access, Chrome installation and first-run prompts.'
} finally {
    if ($launcher -and !$launcher.HasExited) { [void]$launcher.CloseMainWindow() }
    Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction Continue
}
