#requires -Version 7.2
# Disposable Windows CI only. This checks a real GUI launch, not audio or translation.
$ErrorActionPreference = 'Stop'
if (!$IsWindows -or $env:CI -ne 'true') { throw 'Requires a clean Windows CI runner.' }
if (Get-Process -Name chrome -ErrorAction SilentlyContinue) { throw 'Chrome already running. Refusing to reuse a browser session.' }

$base = Split-Path $PSScriptRoot -Parent
$id = [guid]::NewGuid().ToString('N')
$stage = Join-Path ([IO.Path]::GetTempPath()) "译澜 smoke #$id"
$root = Join-Path $stage 'LingoWave'
$app = Join-Path $root 'app'
$exe = Join-Path $root 'LingoWave.exe'
New-Item -ItemType Directory -Path $app -Force | Out-Null
try {
    # Mirror package.py, including the icon URL and BOM/CRLF readme.
    Copy-Item -LiteralPath "$base\launcher\LingoWave.exe" -Destination $exe
    Copy-Item -LiteralPath "$base\..\Resources\AppIcon.png" -Destination $app
    $guide = [IO.File]::ReadAllText("$base\使用说明.txt").ReplaceLineEndings([Environment]::NewLine)
    [IO.File]::WriteAllText("$root\使用说明.txt", $guide, [Text.UTF8Encoding]::new($true))
    foreach ($name in 'index.html','style.css','app.js','engine.js','store.js','locale.js') {
        $text = [IO.File]::ReadAllText("$base\src\$name").Replace('../../Resources/AppIcon.png','AppIcon.png')
        [IO.File]::WriteAllText("$app\$name", $text)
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
