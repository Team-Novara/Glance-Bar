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
    source = 'Development #151 actual HKCU QuietHours/NFPEnabled with a test-owned deny-SetValue ACL'; observations = $events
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

function Wait-Card([string]$phase, [long]$completionSince = -1) {
    $lastCompletion = $completionSince
    $clock = [Diagnostics.Stopwatch]::StartNew()
    do {
        try {
            $view = Read-FocusView
            $count = $view.StopButtons.Count
            if ($completionSince -ge 0 -and $view.Document) {
                if ($view.Focus -or $count -gt 0) { throw 'Active Focus or its Stop action reappeared during completion.' }
                if ($view.Ended -and !$view.Resident) { $lastCompletion = $timer.ElapsedMilliseconds }
            }
            $matches = switch ($phase) {
                'active' { $view.Focus -and !$view.Resident -and !$view.Ended -and $count -eq 0 }
                'completion' { $view.Ended -and !$view.Resident -and $count -eq 0 }
                'resident' { $view.Resident -and !$view.Focus -and !$view.Ended -and $count -eq 0 }
            }
            if ($view.Document -and $matches) {
                Add-Observation $phase ([ordered]@{ document=$view.Document; resident=$view.Resident; focus=$view.Focus; completion=$view.Ended; stopButtons=$count })
                if ($completionSince -ge 0) {
                    $duration = $timer.ElapsedMilliseconds - $completionSince
                    $lastVisible = $lastCompletion - $completionSince
                    Add-Observation 'external-end-to-resident-ms' $duration
                    Add-Observation 'external-end-to-last-visible-completion-ms' $lastVisible
                    # UIA samples follow the product's poll and animation frames.
                    if ($lastVisible -lt 6000 -or $duration -gt 13000) { throw "Unexpected completion interval: last seen at $lastVisible ms, Resident at $duration ms." }
                }
                return $view
            }
        } catch [System.Windows.Automation.ElementNotAvailableException] {
            # WebView2 replaces accessibility nodes when the selected card changes.
        }
        Start-Sleep -Milliseconds 125
    } while ($clock.Elapsed.TotalSeconds -lt 16)
    throw "Timed out waiting for $phase in the product WebView2 window (document=$($view.Document), resident=$($view.Resident), focus=$($view.Focus), completion=$($view.Ended), stopButtons=$($view.StopButtons.Count))."
}

$aclKey = $null
$writer = $null
$savedAcl = $null
$restricted = $false
$aclSection = [Security.AccessControl.AccessControlSections]::Access
function Confirm-DeniedWriter {
    $probe = $null
    try {
        $probe = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($FocusRegistryPath, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, [Security.AccessControl.RegistryRights]::SetValue)
    } catch [UnauthorizedAccessException] { return }
      catch [System.Security.SecurityException] { return }
    finally { if ($probe) { $probe.Dispose() } }
    throw 'A fresh request for SetValue was not denied.'
}

try {
    if ((Get-FocusRegistrySnapshot).HadValue) { throw 'NFPEnabled must be missing at the initial observation.' }
    Add-Observation 'unavailable-source' 'NFPEnabled absent'
    $null = Wait-Card resident
    # Hold a fixture writer before applying the policy. The product opens its own handle.
    $writer = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($FocusRegistryPath)
    $rights = [Security.AccessControl.RegistryRights]::ReadPermissions -bor [Security.AccessControl.RegistryRights]::ChangePermissions
    $aclKey = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($FocusRegistryPath, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, $rights)
    $acl = $aclKey.GetAccessControl($aclSection)
    $savedAcl = $acl.GetSecurityDescriptorSddlForm($aclSection)
    $originalRules = $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]).Count
    $deny = [Security.AccessControl.RegistryAccessRule]::new([Security.Principal.WindowsIdentity]::GetCurrent().User, [Security.AccessControl.RegistryRights]::SetValue, [Security.AccessControl.AccessControlType]::Deny)
    $acl.AddAccessRule($deny)
    $aclKey.SetAccessControl($acl)
    $restricted = $true
    Confirm-DeniedWriter
    $writer.SetValue($FocusValueName, 1, [Microsoft.Win32.RegistryValueKind]::DWord)
    $source = Get-FocusRegistrySnapshot
    if (!$source.HadValue -or $source.Value -ne 1 -or $source.Kind -ne [Microsoft.Win32.RegistryValueKind]::DWord) { throw 'The actual active source was not readable.' }
    Add-Observation 'source-readonly' 'Fresh SetValue access denied; fresh read returned DWORD 1'
    $null = Wait-Card active
    $stable = [Diagnostics.Stopwatch]::StartNew()
    $samples = 0
    while ($stable.Elapsed.TotalSeconds -lt 5) {
        $view = Read-FocusView
        if (!$view.Document -or !$view.Focus -or $view.Resident -or $view.Ended -or $view.StopButtons.Count) { throw 'Read-only Focus lost its card or exposed a Stop button.' }
        $samples++
        Start-Sleep -Milliseconds 180
    }
    Add-Observation 'read-only-card-stable' ([ordered]@{ sampledMs=$stable.ElapsedMilliseconds; samples=$samples; stopButtons=0 })
    Confirm-DeniedWriter
    $externalEnd = $timer.ElapsedMilliseconds
    $writer.SetValue($FocusValueName, 0, [Microsoft.Win32.RegistryValueKind]::DWord)
    $source = Get-FocusRegistrySnapshot
    if (!$source.HadValue -or $source.Value -ne 0 -or $source.Kind -ne [Microsoft.Win32.RegistryValueKind]::DWord) { throw 'The external source did not end.' }
    Add-Observation 'source-ended-externally' 'The pre-existing test writer set DWORD 0; fresh SetValue access remained denied'
    $null = Wait-Card completion
    $null = Wait-Card resident -completionSince $externalEnd
    $report.result = 'passed'
} finally {
    try {
        if ($restricted) {
            # Remove only the explicit ACE that this test added. Rebuilding an entire DACL
            # from SDDL can change Windows inheritance-control flags on a newly created key.
            $acl.RemoveAccessRuleSpecific($deny)
            $aclKey.SetAccessControl($acl)
            $restored = $aclKey.GetAccessControl($aclSection)
            $actualAcl = $restored.GetSecurityDescriptorSddlForm($aclSection)
            $probe = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($FocusRegistryPath, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, [Security.AccessControl.RegistryRights]::SetValue)
            if (!$probe) { throw 'Fresh SetValue access did not recover after removing the fixture rule.' }
            $probe.Dispose()
            # Windows can mark a previously untouched inherited DACL auto-inherited (AI)
            # when the first explicit ACE is set. Require the original ordered ACEs and
            # every other flag. The parent then checks that this test-created key is absent.
            $descriptorEqual = $actualAcl -ceq $savedAcl
            $onlyAutoInherited = $savedAcl.StartsWith('D:(') -and $actualAcl -ceq $savedAcl.Insert(2,'AI')
            if (!$descriptorEqual -and !$onlyAutoInherited) { throw 'The ordered ACL entries or effective protection flags differed after removing the test rule.' }
            Add-Observation 'acl-restored' ([ordered]@{ originalRuleCount=$originalRules; identicalOrderedRules=$true; originalSetValueAccessRestored=$true; windowsAddedAutoInheritedMarker=$onlyAutoInherited; sameDescriptor=$descriptorEqual })
        }
    } catch { $report.result = 'failed'; throw }
    finally {
        if ($writer) { $writer.Dispose() }
        if ($aclKey) { $aclKey.Dispose() }
        $report | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath output/windows-readonly-focus-desktop.json -Encoding utf8
    }
}
