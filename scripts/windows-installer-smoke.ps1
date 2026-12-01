# Run on the disposable Windows candidate runner after downloading the published NSIS artifact.
$ErrorActionPreference = 'Stop'
$artifact = 'output/downloaded-candidate'
$report = 'output/windows-installer-smoke.txt'
$work = Join-Path $env:RUNNER_TEMP ("glance-smoke-" + [guid]::NewGuid())
$installDir = Join-Path $work 'installed'
# src-tauri/Cargo.toml sets default-run = "app". The NSIS process check uses this name.
$product = Join-Path $installDir 'app.exe'

function Record([string]$message) {
    $line = "$(Get-Date -AsUTC -Format 'yyyy-MM-ddTHH:mm:ssZ') $message"
    Write-Host $line
    Add-Content -LiteralPath $report -Value $line
    Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value "- $line"
}

function Run-Nsis([string]$stage, [string]$file, [string]$arguments, [int]$seconds) {
    $proc = Start-Process -FilePath $file -ArgumentList $arguments -PassThru
    if (!$proc.WaitForExit($seconds * 1000)) {
        throw "$stage timed out after $seconds seconds."
    }
    Record "$stage exited with code $($proc.ExitCode)."
    if ($proc.ExitCode -ne 0) { throw "$stage failed." }
}

function Assert-NoOtherApp([int]$ownedId) {
    # The pinned NSIS template checks active processes by executable name. Never let
    # it operate on an unrelated app.exe, even on this single-use hosted runner.
    $other = @(Get-Process -Name 'app' -ErrorAction SilentlyContinue | Where-Object Id -ne $ownedId)
    if ($other.Count) { throw 'Another app.exe exists on the runner. NSIS was not invoked.' }
}

try {
    New-Item -ItemType Directory -Path $work | Out-Null
    $installers = @(Get-ChildItem -LiteralPath $artifact -Filter '*.exe' -File)
    if ($installers.Count -ne 1) { throw 'Expected exactly one published installer.' }
    $installer = $installers[0]
    $digest = (Get-FileHash -LiteralPath $installer.FullName -Algorithm SHA256).Hash
    $manifest = Get-Content -LiteralPath (Join-Path $artifact 'candidate.txt')
    foreach ($expected in "Commit: $env:GITHUB_SHA", "Installer: $($installer.Name)", "SHA256: $digest") {
        if ($manifest -cnotcontains $expected) { throw "Artifact manifest mismatch for $expected" }
    }
    Record "Verified $($installer.Name) at commit $env:GITHUB_SHA, SHA-256 $digest."

    foreach ($scope in 'HKCU:', 'HKLM:') {
        foreach ($root in 'Software', 'Software\WOW6432Node') {
            if (Test-Path "$scope\$root\Microsoft\Windows\CurrentVersion\Uninstall\Glance Bar") {
                throw 'A Glance Bar installation already exists on this runner.'
            }
        }
    }
    Assert-NoOtherApp 0
    # NSIS consumes the unquoted remainder of its command line as the destination.
    Run-Nsis 'Silent install' $installer.FullName "/S /D=$installDir" 180
    if (!(Test-Path -LiteralPath $product -PathType Leaf)) { throw 'Installed app.exe is missing.' }
    $uninstaller = Join-Path $installDir 'uninstall.exe'
    if (!(Test-Path -LiteralPath $uninstaller -PathType Leaf)) { throw 'Installed uninstaller is missing.' }
    Record 'Found the installed app.exe and uninstall.exe in the isolated directory.'

    # As NSIS normally does, run its uninstaller from outside the directory it removes.
    # _?= sets INSTDIR and skips a second background copy, so the exit code is observable.
    $uninstallCopy = Join-Path $work 'uninstall.exe'
    Copy-Item -LiteralPath $uninstaller -Destination $uninstallCopy
    $app = $null
    try {
        $app = Start-Process -FilePath $product -WorkingDirectory $installDir -PassThru
        $sawWindow = $false
        foreach ($second in 1..10) {
            if ($app.WaitForExit(1000)) { throw "Product exited during launch with code $($app.ExitCode)." }
            $app.Refresh()
            if ($app.MainWindowHandle -ne [IntPtr]::Zero -and $app.MainWindowTitle -ceq 'Glance Bar') {
                $sawWindow = $true
            }
        }
        Record "Installed app.exe (PID $($app.Id)) stayed running for ten seconds. Observed a Glance Bar main window: $sawWindow."
    } finally {
        $ownedId = if ($app -and !$app.HasExited) { $app.Id } else { 0 }
        Assert-NoOtherApp $ownedId
        Record "Invoking the silent uninstaller. Installed process running: $([bool]$ownedId)."
        Run-Nsis 'Silent uninstall' $uninstallCopy "/S _?=$installDir" 90
        if ($app -and !$app.WaitForExit(10000)) { throw 'Installed product process survived uninstall.' }
        if (Test-Path -LiteralPath $product) { throw 'Installed product executable survived uninstall.' }
        Assert-NoOtherApp 0
        Record 'Verified removal of the installed executable and absence of the product process.'
    }
} catch {
    Record "FAIL: $($_.Exception.Message)"
    throw
}
