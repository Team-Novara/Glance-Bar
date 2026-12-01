# Windows PowerShell exposes the UI Automation client used by the installed WebView2 window.
param(
    [Parameter(Mandatory)][int]$ProductId,
    [Parameter(Mandatory)][string]$CandidateCommit,
    [Parameter(Mandatory)][string]$InstallerSha256
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/fixtures/windows-focus-registry.ps1"
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$os = Get-CimInstance Win32_OperatingSystem
$revision = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').UBR
$timer = [Diagnostics.Stopwatch]::StartNew()
$events = [Collections.Generic.List[object]]::new()
$report = [ordered]@{
    result = 'failed'; commit = $CandidateCommit; installerSha256 = $InstallerSha256
    windows = "$($os.Caption) $($os.Version).$revision $($os.OSArchitecture)"; productPid = $ProductId
    source = 'HKCU QuietHours/NFPEnabled registry fixture'; observations = $events
}

function Add-Observation([string]$phase, $value) {
    $entry = [ordered]@{ phase = $phase; elapsedMs = $timer.ElapsedMilliseconds; value = $value }
    $events.Add($entry)
    Write-Host ($entry | ConvertTo-Json -Depth 3 -Compress)
}

function Read-FocusView {
    $product = Get-Process -Id $ProductId -ErrorAction Stop
    $root = [System.Windows.Automation.AutomationElement]::FromHandle($product.MainWindowHandle)
    if ($root.Current.ProcessId -ne $ProductId) { throw 'The UIA root no longer belongs to the installed product.' }
    $tree = [System.Windows.Automation.TreeScope]::Descendants
    $all = [System.Windows.Automation.Condition]::TrueCondition
    $nodes = $root.FindAll($tree, $all)
    $names = [Collections.Generic.List[string]]::new()
    $buttons = [Collections.Generic.List[object]]::new()
    $document = $false
    foreach ($node in $nodes) {
        $name = $node.Current.Name
        $names.Add($name)
        $type = $node.Current.ControlType
        if ($type -eq [System.Windows.Automation.ControlType]::Document) { $document = $true }
        if ($type -eq [System.Windows.Automation.ControlType]::Button -and $name -in @('Stop session','结束专注')) {
            $buttons.Add($node)
        }
    }
    $text = $names -join "`n"
    [pscustomobject]@{
        Document = $document; Resident = ($text -match 'CPU' -and $text -match 'Memory|内存')
        Focus = ($names -contains 'Focus Mode' -or $names -contains '专注模式')
        Ended = ($names -contains 'Focus session ended' -or $names -contains '专注会话已结束')
        StopButtons = $buttons
    }
}

function Wait-Card([string]$phase) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    do {
        try {
            $view = Read-FocusView
            $count = $view.StopButtons.Count
            $matches = switch ($phase) {
                'active' { $view.Focus -and !$view.Resident -and !$view.Ended -and $count -eq 1 -and $view.StopButtons[0].Current.IsEnabled }
                'completion' { $view.Ended -and !$view.Resident -and $count -eq 0 }
                'resident' { $view.Resident -and !$view.Focus -and !$view.Ended -and $count -eq 0 }
            }
            if ($view.Document -and $matches) {
                Add-Observation $phase ([ordered]@{ document=$view.Document; resident=$view.Resident; focus=$view.Focus; completion=$view.Ended; stopButtons=$count })
                return $view
            }
        } catch [System.Windows.Automation.ElementNotAvailableException] {
            # WebView2 replaces accessibility nodes when the selected card changes.
        }
        Start-Sleep -Milliseconds 125
    } while ($clock.Elapsed.TotalSeconds -lt 16)
    throw "Timed out waiting for $phase in the product WebView2 window (document=$($view.Document), resident=$($view.Resident), focus=$($view.Focus), completion=$($view.Ended), stopButtons=$($view.StopButtons.Count))."
}

try {
    if ((Get-FocusRegistrySnapshot).HadValue) { throw 'NFPEnabled must be missing at the initial observation.' }
    Add-Observation 'unavailable-source' 'NFPEnabled absent'
    $null = Wait-Card resident
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($FocusRegistryPath)
    try { $key.SetValue($FocusValueName, 1, [Microsoft.Win32.RegistryValueKind]::DWord) } finally { $key.Dispose() }
    Add-Observation 'source-active' 'Set NFPEnabled DWORD 1'
    $active = Wait-Card active
    $action = $active.StopButtons[0].GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
    $action.Invoke()
    Add-Observation 'stop-invoked' 'Invoked the enabled Stop session button'
    $deadline = [Diagnostics.Stopwatch]::StartNew()
    do {
        $source = Get-FocusRegistrySnapshot
        if ($source.HadValue -and $source.Kind -eq [Microsoft.Win32.RegistryValueKind]::DWord -and $source.Value -eq 0) { break }
        if ($deadline.Elapsed.TotalSeconds -ge 6) { throw 'Invoking Stop did not write DWORD zero to NFPEnabled.' }
        Start-Sleep -Milliseconds 75
    } while ($true)
    Add-Observation 'stopped-source' 'Observed NFPEnabled DWORD 0'
    $null = Wait-Card completion
    $firstCompletion = $timer.ElapsedMilliseconds
    $null = Wait-Card resident
    $duration = $timer.ElapsedMilliseconds - $firstCompletion
    Add-Observation 'completion-to-resident-ms' $duration
    # The native poll discovers the change before the UI can be sampled. Allow for UIA sampling and scheduling.
    if ($duration -lt 6000 -or $duration -gt 11000) { throw "Unexpected visible completion duration: $duration ms (expected an eight-second card)." }
    $report.result = 'passed'
} finally {
    $report | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath output/windows-focus-desktop.json -Encoding utf8
}
