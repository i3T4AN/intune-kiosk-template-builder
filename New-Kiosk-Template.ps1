# Kiosk Template Builder
# Creates a ready-to-deploy Windows Assigned Access kiosk script for Intune.
# Run this builder in an interactive PowerShell window; do not run it as SYSTEM.

$ErrorActionPreference = "Stop"

function Write-BuilderHeader {
    Write-Host "Intune Kiosk Script Template Builder: Made by i3T4AN" -ForegroundColor Cyan
}

function Read-RequiredValue {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Prompt
    )

    do {
        $Value = Read-Host $Prompt
        if ([string]::IsNullOrWhiteSpace($Value)) {
            Write-Host "A value is required. Please try again." -ForegroundColor Yellow
        }
    } while ([string]::IsNullOrWhiteSpace($Value))

    return $Value.Trim()
}

function ConvertTo-PowerShellSingleQuotedLiteral {
    param(
        [AllowNull()]
        [string]$Value
    )

    if ($null -eq $Value) {
        return "`$null"
    }

    return "'$($Value.Replace("'", "''"))'"
}

function Get-SafeFileNamePart {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Value
    )

    $InvalidCharacters = [IO.Path]::GetInvalidFileNameChars()
    $SafeValue = -join ($Value.ToCharArray() | ForEach-Object {
        if ($InvalidCharacters -contains $_) { "-" } else { $_ }
    })
    $SafeValue = $SafeValue -replace '\s+', '-'
    $SafeValue = $SafeValue.Trim('-').Trim()

    if ([string]::IsNullOrWhiteSpace($SafeValue)) {
        return "Kiosk"
    }

    return $SafeValue.Substring(0, [Math]::Min($SafeValue.Length, 60))
}

function Read-MenuSelection {
    param(
        [Parameter(Mandatory = $true)][string]$Title,
        [Parameter(Mandatory = $true)][string]$Instructions,
        [Parameter(Mandatory = $true)][object[]]$Options
    )

    $SelectedIndex = 0
    do {
        Clear-Host
        Write-BuilderHeader
        Write-Host ""
        Write-Host $Title -ForegroundColor Cyan
        Write-Host $Instructions -ForegroundColor DarkGray
        Write-Host ""

        for ($Index = 0; $Index -lt $Options.Count; $Index++) {
            $Prefix = if ($Index -eq $SelectedIndex) { ">" } else { " " }
            $Color = if ($Index -eq $SelectedIndex) { "Black" } else { "Gray" }
            $BackgroundColor = if ($Index -eq $SelectedIndex) { "Cyan" } else { "Black" }
            Write-Host "$Prefix $($Options[$Index].Label)" -ForegroundColor $Color -BackgroundColor $BackgroundColor
        }

        $Key = [Console]::ReadKey($true).Key.ToString()
        switch ($Key) {
            "UpArrow" { $SelectedIndex = ($SelectedIndex - 1 + $Options.Count) % $Options.Count }
            "DownArrow" { $SelectedIndex = ($SelectedIndex + 1) % $Options.Count }
            "Enter" { return $Options[$SelectedIndex] }
        }
    } while ($true)
}

function Read-KioskType {
    $Options = @(
        [pscustomobject]@{ Label = "Microsoft Edge website kiosk"; Value = "Edge" },
        [pscustomobject]@{ Label = "Desktop application kiosk"; Value = "DesktopApp" }
    )
    return (Read-MenuSelection -Title "Choose the kiosk type" -Instructions "Use Up/Down arrows, then press Enter." -Options $Options).Value
}

function Read-WebsiteUrl {
    do {
        Clear-Host
        $WebsiteUrl = Read-RequiredValue -Prompt "Website URL (must start with http:// or https://)"
        $IsValidUrl = $false
        try {
            $Uri = [uri]$WebsiteUrl
            $IsValidUrl = $Uri.IsAbsoluteUri -and $Uri.Scheme -in @("http", "https")
        }
        catch {
            $IsValidUrl = $false
        }

        if (-not $IsValidUrl) {
            Write-Host "Enter a complete http:// or https:// URL." -ForegroundColor Yellow
            Start-Sleep -Seconds 2
        }
    } while (-not $IsValidUrl)

    return $WebsiteUrl
}

function Edit-EdgeKioskSettings {
    $WebsiteUrl = $null
    [Nullable[int]]$IdleTimeoutMinutes = 5
    $SelectedIndex = 0

    do {
        Clear-Host
        Write-BuilderHeader
        Write-Host ""
        Write-Host "Configure Microsoft Edge kiosk" -ForegroundColor Cyan
        Write-Host "Use Up/Down to select. Use Left/Right to change timeout. Enter edits a field or continues." -ForegroundColor DarkGray
        Write-Host ""

        $WebsiteLabel = if ($WebsiteUrl) { $WebsiteUrl } else { "Not set" }
        $TimeoutLabel = if ($null -eq $IdleTimeoutMinutes) { "No timeout" } else { "$IdleTimeoutMinutes minute(s)" }
        $Options = @("Website: $WebsiteLabel", "Idle timeout: $TimeoutLabel", "Continue")
        for ($Index = 0; $Index -lt $Options.Count; $Index++) {
            $Prefix = if ($Index -eq $SelectedIndex) { ">" } else { " " }
            $Color = if ($Index -eq $SelectedIndex) { "Black" } else { "Gray" }
            $BackgroundColor = if ($Index -eq $SelectedIndex) { "Cyan" } else { "Black" }
            Write-Host "$Prefix $($Options[$Index])" -ForegroundColor $Color -BackgroundColor $BackgroundColor
        }
        Write-Host ""
        Write-Host "Press N while Idle timeout is selected to use no timeout." -ForegroundColor DarkGray

        $Key = [Console]::ReadKey($true).Key.ToString()
        switch ($Key) {
            "UpArrow" { $SelectedIndex = ($SelectedIndex - 1 + $Options.Count) % $Options.Count }
            "DownArrow" { $SelectedIndex = ($SelectedIndex + 1) % $Options.Count }
            "LeftArrow" {
                if ($SelectedIndex -eq 1 -and $null -ne $IdleTimeoutMinutes) {
                    $IdleTimeoutMinutes = [Math]::Max(0, $IdleTimeoutMinutes - 1)
                }
            }
            "RightArrow" {
                if ($SelectedIndex -eq 1) {
                    if ($null -eq $IdleTimeoutMinutes) { $IdleTimeoutMinutes = 1 }
                    else { $IdleTimeoutMinutes = [Math]::Min(1440, $IdleTimeoutMinutes + 1) }
                }
            }
            "N" { if ($SelectedIndex -eq 1) { $IdleTimeoutMinutes = $null } }
            "Enter" {
                if ($SelectedIndex -eq 0) { $WebsiteUrl = Read-WebsiteUrl }
                elseif ($SelectedIndex -eq 2) {
                    if (-not $WebsiteUrl) {
                        Write-Host "Set a website before continuing." -ForegroundColor Yellow
                        Start-Sleep -Seconds 2
                    }
                    else {
                        return [pscustomobject]@{ Url = $WebsiteUrl; IdleTimeoutMinutes = $IdleTimeoutMinutes }
                    }
                }
            }
        }
    } while ($true)
}

function Get-DiscoverableDesktopApps {
    Write-Host "Scanning machine-wide desktop apps on this computer. This can take a moment..." -ForegroundColor Cyan
    $Apps = New-Object System.Collections.Generic.List[object]
    $SeenPaths = @{}
    $ExcludedNames = "(?i)(unins|uninstall|setup|installer|update|crashreport)"
    $UserProfilesRoot = "$env:SystemDrive\Users\"

    function Add-DiscoveredApp {
        param([string]$Name, [string]$Path)
        $IsPerUserPath = $Path -and $Path.StartsWith($UserProfilesRoot, [StringComparison]::OrdinalIgnoreCase)
        if ($Path -and -not $IsPerUserPath -and (Test-Path -LiteralPath $Path -PathType Leaf) -and $Path.EndsWith(".exe", [StringComparison]::OrdinalIgnoreCase) -and -not $SeenPaths.ContainsKey($Path)) {
            if ($Name -notmatch $ExcludedNames -and [IO.Path]::GetFileName($Path) -notmatch $ExcludedNames) {
                $SeenPaths[$Path] = $true
                $Apps.Add([pscustomobject]@{ Name = $Name; Path = $Path })
            }
        }
    }

    $ShortcutPaths = @(
        "$env:ProgramData\Microsoft\Windows\Start Menu\Programs"
    ) | Where-Object { Test-Path $_ }
    try {
        $Shell = New-Object -ComObject WScript.Shell
        foreach ($Shortcut in ($ShortcutPaths | ForEach-Object { Get-ChildItem -Path $_ -Filter "*.lnk" -File -Recurse -ErrorAction SilentlyContinue })) {
            $TargetPath = $Shell.CreateShortcut($Shortcut.FullName).TargetPath
            Add-DiscoveredApp -Name $Shortcut.BaseName -Path $TargetPath
        }
    }
    catch { }

    $SearchRoots = @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ -and (Test-Path $_) }
    foreach ($SearchRoot in $SearchRoots) {
        Get-ChildItem -Path $SearchRoot -Filter "*.exe" -File -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
            Add-DiscoveredApp -Name $_.BaseName -Path $_.FullName
        }
    }

    return @($Apps | Sort-Object Name, Path)
}

function Select-DesktopApp {
    Clear-Host
    $Apps = Get-DiscoverableDesktopApps
    if ($Apps.Count -eq 0) {
        throw "No desktop application EXEs were found on this computer."
    }

    $SelectedIndex = 0
    do {
        Clear-Host
        Write-BuilderHeader
        Write-Host ""
        Write-Host "Choose an installed desktop application" -ForegroundColor Cyan
        Write-Host "Use Up/Down arrows to browse, then press Enter. Found $($Apps.Count) apps." -ForegroundColor DarkGray
        Write-Host ""

        $FirstIndex = [Math]::Max(0, $SelectedIndex - 6)
        $LastIndex = [Math]::Min($Apps.Count - 1, $FirstIndex + 12)
        for ($Index = $FirstIndex; $Index -le $LastIndex; $Index++) {
            $Prefix = if ($Index -eq $SelectedIndex) { ">" } else { " " }
            $Color = if ($Index -eq $SelectedIndex) { "Black" } else { "Gray" }
            $BackgroundColor = if ($Index -eq $SelectedIndex) { "Cyan" } else { "Black" }
            Write-Host "$Prefix $($Apps[$Index].Name)" -ForegroundColor $Color -BackgroundColor $BackgroundColor
            if ($Index -eq $SelectedIndex) { Write-Host "  $($Apps[$Index].Path)" -ForegroundColor DarkGray }
        }

        $Key = [Console]::ReadKey($true).Key.ToString()
        switch ($Key) {
            "UpArrow" { $SelectedIndex = ($SelectedIndex - 1 + $Apps.Count) % $Apps.Count }
            "DownArrow" { $SelectedIndex = ($SelectedIndex + 1) % $Apps.Count }
            "Enter" { return $Apps[$SelectedIndex] }
        }
    } while ($true)
}

function Confirm-KioskPackage {
    param(
        [Parameter(Mandatory = $true)][string]$TemplateName,
        [Parameter(Mandatory = $true)][string]$DisplayName,
        [Parameter(Mandatory = $true)][string]$KioskType,
        [AllowNull()][string]$WebsiteUrl,
        [AllowNull()][string]$AppPath,
        [AllowNull()][string]$AppArguments,
        [AllowNull()][Nullable[int]]$IdleTimeoutMinutes
    )

    Clear-Host
    Write-BuilderHeader
    Write-Host ""
    Write-Host "Final review" -ForegroundColor Cyan
    Write-Host "Template name: $TemplateName"
    Write-Host "Kiosk display name: $DisplayName"
    Write-Host "Kiosk type: $KioskType"
    if ($KioskType -eq "Edge") {
        Write-Host "Website: $WebsiteUrl"
        Write-Host "Idle timeout: $(if ($null -eq $IdleTimeoutMinutes) { 'No timeout' } else { "$IdleTimeoutMinutes minute(s)" })"
    }
    else {
        Write-Host "Application: $AppPath"
        Write-Host "Arguments: $AppArguments"
    }
    Write-Host ""
    Write-Host "This will create installer and uninstaller scripts in Downloads\$TemplateName." -ForegroundColor Yellow
    Write-Host ""
    $SelectedIndex = 0
    $OptionsStartTop = [Console]::CursorTop
    do {
        $Options = @("Create kiosk package", "Cancel without creating files")
        [Console]::SetCursorPosition(0, $OptionsStartTop)
        for ($Index = 0; $Index -lt $Options.Count; $Index++) {
            $Prefix = if ($Index -eq $SelectedIndex) { ">" } else { " " }
            $Color = if ($Index -eq $SelectedIndex) { "Black" } else { "Gray" }
            $BackgroundColor = if ($Index -eq $SelectedIndex) { "Cyan" } else { "Black" }
            Write-Host "$Prefix $($Options[$Index])" -ForegroundColor $Color -BackgroundColor $BackgroundColor
        }

        $Key = [Console]::ReadKey($true).Key.ToString()
        if ($Key -eq "UpArrow" -or $Key -eq "DownArrow") {
            $SelectedIndex = 1 - $SelectedIndex
        }
        elseif ($Key -eq "Enter") {
            return $SelectedIndex -eq 0
        }
    } while ($true)
}

$KioskType = Read-KioskType
$KioskTemplateName = Read-RequiredValue -Prompt "Kiosk template name (used for the Downloads folder and script file names)"
$KioskDisplayName = Read-RequiredValue -Prompt "Kiosk display name (shown on the Windows sign-in screen)"

$KioskUrl = $null
$KioskIdleTimeoutMinutes = "`$null"
$KioskAppPath = $null
$KioskAppArguments = $null

if ($KioskType -eq "Edge") {
    $EdgeSettings = Edit-EdgeKioskSettings
    $KioskUrl = $EdgeSettings.Url
    $KioskIdleTimeoutMinutes = if ($null -eq $EdgeSettings.IdleTimeoutMinutes) { "`$null" } else { [string]$EdgeSettings.IdleTimeoutMinutes }
}
else {
    $SelectedApp = Select-DesktopApp
    $KioskAppPath = $SelectedApp.Path
    Clear-Host
    Write-Host "Selected application:" -ForegroundColor Cyan
    Write-Host $KioskAppPath
    $KioskAppArguments = Read-Host "App arguments (optional; press Enter for none)"
}

$FinalIdleTimeoutMinutes = if ($KioskIdleTimeoutMinutes -eq "`$null") { $null } else { [int]$KioskIdleTimeoutMinutes }
if (-not (Confirm-KioskPackage -TemplateName $KioskTemplateName -DisplayName $KioskDisplayName -KioskType $KioskType -WebsiteUrl $KioskUrl -AppPath $KioskAppPath -AppArguments $KioskAppArguments -IdleTimeoutMinutes $FinalIdleTimeoutMinutes)) {
    Clear-Host
    Write-Host "No files were created." -ForegroundColor Yellow
    return
}

$Replacements = @{
    "{{KIOSK_TYPE}}" = (ConvertTo-PowerShellSingleQuotedLiteral -Value $KioskType)
    "{{TEMPLATE_NAME}}" = (ConvertTo-PowerShellSingleQuotedLiteral -Value $KioskTemplateName)
    "{{DISPLAY_NAME}}" = (ConvertTo-PowerShellSingleQuotedLiteral -Value $KioskDisplayName)
    "{{KIOSK_URL}}" = (ConvertTo-PowerShellSingleQuotedLiteral -Value $KioskUrl)
    "{{IDLE_TIMEOUT}}" = $KioskIdleTimeoutMinutes
    "{{APP_PATH}}" = (ConvertTo-PowerShellSingleQuotedLiteral -Value $KioskAppPath)
    "{{APP_ARGUMENTS}}" = (ConvertTo-PowerShellSingleQuotedLiteral -Value $KioskAppArguments)
}

$DeploymentTemplate = @'
# Generated by Kiosk Template Builder
# Upload this script to Intune as a Windows PowerShell script.
# Run this script as SYSTEM in 64-bit PowerShell. It restarts the device after 15 seconds.

$ErrorActionPreference = "Stop"

# Kiosk settings selected in the template builder
$KioskTemplateName = {{TEMPLATE_NAME}}
$KioskType = {{KIOSK_TYPE}}
$KioskDisplayName = {{DISPLAY_NAME}}
$KioskUrl = {{KIOSK_URL}}
$KioskIdleTimeoutMinutes = {{IDLE_TIMEOUT}}
$KioskAppPath = {{APP_PATH}}
$KioskAppArguments = {{APP_ARGUMENTS}}
$ProfileGuid = ([guid]::NewGuid()).ToString("B").ToUpper()
$KioskStatePath = "HKLM:\SOFTWARE\i3T4AN\KioskTemplateBuilder"
$LogRoot = Join-Path $env:ProgramData "KioskTemplateBuilder\Logs"
$SafeLogName = $KioskTemplateName -replace "[^a-zA-Z0-9._-]", "_"

function Write-Step {
    param([Parameter(Mandatory = $true)][string]$Message)
    $LogLine = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message"
    Write-Output $LogLine
    if ($script:LogFile) {
        Add-Content -Path $script:LogFile -Value $LogLine -ErrorAction SilentlyContinue
    }
}

function Initialize-Logging {
    New-Item -Path $LogRoot -ItemType Directory -Force | Out-Null
    $script:LogFile = Join-Path $LogRoot "Install-$SafeLogName-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"
    Write-Step "Logging to $script:LogFile"
}

function Assert-RunContext {
    $Identity = whoami
    if ($Identity -ne "nt authority\system") {
        throw "This script must run as SYSTEM. Current identity: $Identity"
    }

    if (-not [Environment]::Is64BitProcess) {
        throw "This script must run in 64-bit PowerShell."
    }

    $SystemPolicy = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -ErrorAction SilentlyContinue
    if ($SystemPolicy.EnableLUA -ne 1) {
        throw "Assigned Access requires UAC to be enabled. EnableLUA is not 1."
    }
}

function Clear-ManualAutologonState {
    $WinlogonPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon"
    "DefaultUserName", "DefaultDomainName", "DefaultPassword", "AutoLogonCount", "ForceAutoLogon", "AutoLogonSID" | ForEach-Object {
        Remove-ItemProperty -Path $WinlogonPath -Name $_ -Force -ErrorAction SilentlyContinue
    }
    New-ItemProperty -Path $WinlogonPath -Name "AutoAdminLogon" -Value "0" -PropertyType String -Force | Out-Null
}

function Save-LogonPolicyBackup {
    if (Test-Path -Path $KioskStatePath) {
        $ExistingState = Get-ItemProperty -Path $KioskStatePath -ErrorAction SilentlyContinue
        if ($ExistingState.PSObject.Properties.Name -contains "StateVersion") {
            Write-Step "An existing kiosk policy backup was found. Preserving the original pre-kiosk policy values."
            return
        }
    }

    $SystemPolicyPath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System"
    $SystemPolicy = Get-ItemProperty -Path $SystemPolicyPath -ErrorAction SilentlyContinue
    New-Item -Path $KioskStatePath -Force | Out-Null

    foreach ($PolicyName in @("legalnoticecaption", "legalnoticetext", "DisableCAD")) {
        $OriginalProperty = $SystemPolicy.PSObject.Properties[$PolicyName]
        $Existed = $null -ne $OriginalProperty
        New-ItemProperty -Path $KioskStatePath -Name "$PolicyName-Exists" -Value ([int]$Existed) -PropertyType DWord -Force | Out-Null
        if ($Existed) {
            $PropertyType = if ($PolicyName -eq "DisableCAD") { "DWord" } else { "String" }
            New-ItemProperty -Path $KioskStatePath -Name "$PolicyName-Value" -Value $OriginalProperty.Value -PropertyType $PropertyType -Force | Out-Null
        }
    }

    New-ItemProperty -Path $KioskStatePath -Name "StateVersion" -Value 1 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $KioskStatePath -Name "TemplateName" -Value $KioskTemplateName -PropertyType String -Force | Out-Null
    Write-Step "Backed up existing logon-policy values for restoration by the uninstaller."
}

function Set-AutologonCompatibleLogonPolicy {
    $SystemPolicyPath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System"
    $SystemPolicy = Get-ItemProperty -Path $SystemPolicyPath -ErrorAction SilentlyContinue
    if ($SystemPolicy.legalnoticecaption -or $SystemPolicy.legalnoticetext) {
        Write-Step "Clearing Windows legal notice banner because it blocks automatic logon."
        "legalnoticecaption", "legalnoticetext" | ForEach-Object {
            Remove-ItemProperty -Path $SystemPolicyPath -Name $_ -Force -ErrorAction SilentlyContinue
        }
    }

    Write-Step "Allowing logon without Ctrl+Alt+Del because required CAD blocks automatic logon."
    New-ItemProperty -Path $SystemPolicyPath -Name "DisableCAD" -Value 1 -PropertyType DWord -Force | Out-Null

    $SystemPolicyAfter = Get-ItemProperty -Path $SystemPolicyPath -ErrorAction SilentlyContinue
    if ($SystemPolicyAfter.legalnoticecaption -or $SystemPolicyAfter.legalnoticetext) {
        throw "Windows legal notice banner is still configured after clearing."
    }
    if ($SystemPolicyAfter.DisableCAD -ne 1) {
        throw "Ctrl+Alt+Del is still required for logon."
    }
}

function Get-EdgePath {
    $EdgeCandidates = @(
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
        "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
    )
    $EdgePath = $EdgeCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $EdgePath) {
        throw "Microsoft Edge was not found at either Program Files path."
    }
    return $EdgePath
}

function Get-ValidatedKioskAppPath {
    $ExpandedKioskAppPath = [Environment]::ExpandEnvironmentVariables($KioskAppPath)
    if (-not (Test-Path -Path $ExpandedKioskAppPath -PathType Leaf)) {
        throw "Kiosk app was not found at: $ExpandedKioskAppPath"
    }
    return $ExpandedKioskAppPath
}

function Get-AssignedAccessConfigurationText {
    param([Parameter(Mandatory = $true)]$AssignedAccess)
    if ($null -eq $AssignedAccess.Configuration) { return "" }
    return [System.Net.WebUtility]::HtmlDecode([string]$AssignedAccess.Configuration)
}

Initialize-Logging

try {
Assert-RunContext
Save-LogonPolicyBackup
Clear-ManualAutologonState
Set-AutologonCompatibleLogonPolicy

if ($KioskType -eq "Edge") {
    $KioskExecutablePath = Get-EdgePath
    $KioskArguments = "--kiosk $KioskUrl --edge-kiosk-type=fullscreen"
    if ($null -ne $KioskIdleTimeoutMinutes) {
        $KioskArguments = "$KioskArguments --kiosk-idle-timeout-minutes=$KioskIdleTimeoutMinutes"
    }
}
elseif ($KioskType -eq "DesktopApp") {
    $KioskExecutablePath = Get-ValidatedKioskAppPath
    $KioskArguments = $KioskAppArguments
}
else {
    throw "Unsupported kiosk type: $KioskType"
}

$EscapedKioskPath = [System.Security.SecurityElement]::Escape($KioskExecutablePath)
$EscapedKioskArguments = [System.Security.SecurityElement]::Escape([string]$KioskArguments)
$EscapedKioskDisplayName = [System.Security.SecurityElement]::Escape($KioskDisplayName)

Write-Step "Building Assigned Access config with Windows-managed AutoLogonAccount."
$AssignedAccessConfiguration = @"
<?xml version="1.0" encoding="utf-8"?>
<AssignedAccessConfiguration
    xmlns="http://schemas.microsoft.com/AssignedAccess/2017/config"
    xmlns:rs5="http://schemas.microsoft.com/AssignedAccess/201810/config"
    xmlns:v4="http://schemas.microsoft.com/AssignedAccess/2021/config">
  <Profiles>
    <Profile Id="$ProfileGuid">
      <KioskModeApp v4:ClassicAppPath="$EscapedKioskPath" v4:ClassicAppArguments="$EscapedKioskArguments" />
      <v4:BreakoutSequence Key="Ctrl+Alt+Del" />
    </Profile>
  </Profiles>
  <Configs>
    <Config>
      <AutoLogonAccount rs5:DisplayName="$EscapedKioskDisplayName" />
      <DefaultProfile Id="$ProfileGuid" />
    </Config>
  </Configs>
</AssignedAccessConfiguration>
"@

Write-Step "Applying Assigned Access kiosk config."
$AssignedAccess = Get-CimInstance -Namespace "root\cimv2\mdm\dmmap" -ClassName "MDM_AssignedAccess"
if ($null -eq $AssignedAccess -or -not ($AssignedAccess.PSObject.Properties.Name -contains "Configuration")) {
    throw "Assigned Access CIM instance or its Configuration property was not found."
}

$AssignedAccess.Configuration = [System.Net.WebUtility]::HtmlEncode($AssignedAccessConfiguration)
Set-CimInstance -CimInstance $AssignedAccess

$AssignedAccessAfter = Get-CimInstance -Namespace "root\cimv2\mdm\dmmap" -ClassName "MDM_AssignedAccess"
$AssignedAccessTextAfter = Get-AssignedAccessConfigurationText -AssignedAccess $AssignedAccessAfter
if (-not $AssignedAccessTextAfter.Contains("<AutoLogonAccount")) {
    throw "Assigned Access configuration did not retain AutoLogonAccount."
}
if ($AssignedAccessTextAfter.Contains("<Account>")) {
    throw "Assigned Access configuration still contains a manual Account node."
}
if (-not $AssignedAccessTextAfter.Contains("ClassicAppPath")) {
    throw "Assigned Access configuration did not retain the kiosk app path."
}

Write-Step "Assigned Access kiosk config applied. Windows will manage the kiosk autologon account. Rebooting in 15 seconds..."
Start-Sleep -Seconds 15
Restart-Computer -Force
}
catch {
    Write-Step "ERROR: $($_.Exception.Message)"
    throw
}
'@

$UninstallerTemplate = @'
# Generated by Kiosk Template Builder
# Upload this script to Intune when you need to remove this kiosk configuration.
# Run this script as SYSTEM in 64-bit PowerShell. It restarts the device after 15 seconds.

$ErrorActionPreference = "Stop"
$KioskTemplateName = {{TEMPLATE_NAME}}
$KioskStatePath = "HKLM:\SOFTWARE\i3T4AN\KioskTemplateBuilder"
$LogRoot = Join-Path $env:ProgramData "KioskTemplateBuilder\Logs"
$SafeLogName = $KioskTemplateName -replace "[^a-zA-Z0-9._-]", "_"

function Write-Step {
    param([Parameter(Mandatory = $true)][string]$Message)
    $LogLine = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message"
    Write-Output $LogLine
    if ($script:LogFile) {
        Add-Content -Path $script:LogFile -Value $LogLine -ErrorAction SilentlyContinue
    }
}

function Initialize-Logging {
    New-Item -Path $LogRoot -ItemType Directory -Force | Out-Null
    $script:LogFile = Join-Path $LogRoot "Uninstall-$SafeLogName-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"
    Write-Step "Logging to $script:LogFile"
}

function Assert-RunContext {
    $Identity = whoami
    if ($Identity -ne "nt authority\system") {
        throw "This script must run as SYSTEM. Current identity: $Identity"
    }
    if (-not [Environment]::Is64BitProcess) {
        throw "This script must run in 64-bit PowerShell."
    }
}

function Get-AssignedAccessConfigurationText {
    param([Parameter(Mandatory = $true)]$AssignedAccess)
    if ($null -eq $AssignedAccess.Configuration) { return "" }
    return [System.Net.WebUtility]::HtmlDecode([string]$AssignedAccess.Configuration)
}

function Get-AssignedAccessInstance {
    $AssignedAccess = Get-CimInstance -Namespace "root\cimv2\mdm\dmmap" -ClassName "MDM_AssignedAccess"
    if ($null -eq $AssignedAccess) {
        throw "Assigned Access CIM instance was not found."
    }
    if (-not ($AssignedAccess.PSObject.Properties.Name -contains "Configuration")) {
        throw "Assigned Access CIM instance does not expose a Configuration property."
    }
    return $AssignedAccess
}

function Clear-AssignedAccessConfiguration {
    $AssignedAccess = Get-AssignedAccessInstance
    $AssignedAccessText = Get-AssignedAccessConfigurationText -AssignedAccess $AssignedAccess
    if ([string]::IsNullOrWhiteSpace($AssignedAccessText)) {
        Write-Step "No Assigned Access configuration found."
        return
    }

    Write-Step "Clearing Assigned Access kiosk configuration for template: $KioskTemplateName"
    $AssignedAccess.Configuration = $null
    Set-CimInstance -CimInstance $AssignedAccess

    $AssignedAccessAfter = Get-AssignedAccessInstance
    $AssignedAccessTextAfter = Get-AssignedAccessConfigurationText -AssignedAccess $AssignedAccessAfter
    if (-not [string]::IsNullOrWhiteSpace($AssignedAccessTextAfter)) {
        throw "Assigned Access configuration is still present after clearing."
    }
}

function Clear-KioskAutologonState {
    $WinlogonPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon"
    Write-Step "Clearing kiosk autologon values."
    "DefaultUserName", "DefaultDomainName", "DefaultPassword", "AutoLogonCount", "ForceAutoLogon", "AutoLogonSID" | ForEach-Object {
        Remove-ItemProperty -Path $WinlogonPath -Name $_ -Force -ErrorAction SilentlyContinue
    }
    New-ItemProperty -Path $WinlogonPath -Name "AutoAdminLogon" -Value "0" -PropertyType String -Force | Out-Null
}

function Restore-LogonPolicyBackup {
    if (-not (Test-Path -Path $KioskStatePath)) {
        Write-Step "No kiosk policy backup was found. Leaving current logon policies unchanged."
        return
    }

    $State = Get-ItemProperty -Path $KioskStatePath -ErrorAction Stop
    if (-not ($State.PSObject.Properties.Name -contains "StateVersion")) {
        Write-Step "Kiosk policy backup is incomplete. Leaving current logon policies unchanged."
        return
    }

    $SystemPolicyPath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System"
    foreach ($PolicyName in @("legalnoticecaption", "legalnoticetext", "DisableCAD")) {
        $ExistsProperty = $State.PSObject.Properties["$PolicyName-Exists"]
        if ($null -eq $ExistsProperty) {
            throw "Kiosk policy backup is missing $PolicyName-Exists."
        }

        if ([int]$ExistsProperty.Value -eq 1) {
            $ValueProperty = $State.PSObject.Properties["$PolicyName-Value"]
            if ($null -eq $ValueProperty) {
                throw "Kiosk policy backup is missing $PolicyName-Value."
            }
            $PropertyType = if ($PolicyName -eq "DisableCAD") { "DWord" } else { "String" }
            New-ItemProperty -Path $SystemPolicyPath -Name $PolicyName -Value $ValueProperty.Value -PropertyType $PropertyType -Force | Out-Null
        }
        else {
            Remove-ItemProperty -Path $SystemPolicyPath -Name $PolicyName -Force -ErrorAction SilentlyContinue
        }
    }

    Remove-Item -Path $KioskStatePath -Recurse -Force
    Write-Step "Restored the original legal-notice and Ctrl+Alt+Del policy values."
}

Initialize-Logging

try {
Assert-RunContext
Clear-AssignedAccessConfiguration
Clear-KioskAutologonState
Restore-LogonPolicyBackup

Write-Step "Single-app kiosk configuration removed. Rebooting in 15 seconds..."
Start-Sleep -Seconds 15
Restart-Computer -Force
}
catch {
    Write-Step "ERROR: $($_.Exception.Message)"
    throw
}
'@

foreach ($Token in $Replacements.Keys) {
    $DeploymentTemplate = $DeploymentTemplate.Replace($Token, $Replacements[$Token])
    $UninstallerTemplate = $UninstallerTemplate.Replace($Token, $Replacements[$Token])
}

$DownloadsPath = Join-Path ([Environment]::GetFolderPath("UserProfile")) "Downloads"
if (-not (Test-Path -Path $DownloadsPath -PathType Container)) {
    throw "Downloads folder was not found: $DownloadsPath"
}

$SafeTemplateName = Get-SafeFileNamePart -Value $KioskTemplateName
$OutputFolder = Join-Path $DownloadsPath $SafeTemplateName
New-Item -Path $OutputFolder -ItemType Directory -Force | Out-Null

$InstallerPath = Join-Path $OutputFolder "Install-$SafeTemplateName-Kiosk.ps1"
$UninstallerPath = Join-Path $OutputFolder "Uninstall-$SafeTemplateName-Kiosk.ps1"
Set-Content -Path $InstallerPath -Value $DeploymentTemplate -Encoding UTF8
Set-Content -Path $UninstallerPath -Value $UninstallerTemplate -Encoding UTF8

Write-Host ""
Write-Host "Kiosk package created successfully:" -ForegroundColor Green
Write-Host "Folder:      $OutputFolder" -ForegroundColor Green
Write-Host "Installer:   $InstallerPath" -ForegroundColor Green
Write-Host "Uninstaller: $UninstallerPath" -ForegroundColor Green
Write-Host ""
Write-Host "Upload the installer to configure the kiosk. Keep the uninstaller for removing it later."
