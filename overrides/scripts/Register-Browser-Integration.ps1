[CmdletBinding()]
param([switch]$Unregister)
$ErrorActionPreference = 'Stop'
$HostName = 'com.bestdownloadmanager.host'
$ExtensionId = 'fhmlcdlhnahfbnhjfbfncknkembbdfjc'
$FirefoxId = 'bestdownloadmanager@mdnasirnnn30-eng'
$ResourceDir = $PSScriptRoot
$HostExe = Join-Path $ResourceDir 'bdm-native-host.exe'
$ExtensionRoot = Join-Path $env:LOCALAPPDATA 'BestDownloadManager\BrowserExtensions'
$ManifestRoot = Join-Path $env:LOCALAPPDATA 'BestDownloadManager\NativeHost'

function Set-NativeHostManifest([string]$FileName, [hashtable]$Manifest, [string[]]$RegistryPaths) {
    $manifestPath = Join-Path $ManifestRoot $FileName
    $Manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manifestPath -Encoding UTF8
    foreach ($registryPath in $RegistryPaths) {
        New-Item -Path $registryPath -Force | Out-Null
        Set-Item -Path $registryPath -Value $manifestPath
    }
}
if ($Unregister) {
    @("HKCU:\Software\Google\Chrome\NativeMessagingHosts\$HostName",
      "HKCU:\Software\Microsoft\Edge\NativeMessagingHosts\$HostName",
      "HKCU:\Software\Mozilla\NativeMessagingHosts\$HostName") | ForEach-Object {
        if (Test-Path $_) { Remove-Item -LiteralPath $_ -Force -Recurse }
    }
    Write-Host 'Native messaging registration removed. Extension folders were kept.'
    exit 0
}
if (-not (Test-Path $HostExe)) { throw "Native host executable not found: $HostExe. Reinstall the latest build." }
$ChromiumSource = Join-Path $ResourceDir 'browser-extension\chromium'
$FirefoxSource = Join-Path $ResourceDir 'browser-extension\firefox'
if (-not (Test-Path (Join-Path $ChromiumSource 'manifest.json'))) { throw 'Chromium extension files are missing from the installation.' }
if (-not (Test-Path (Join-Path $FirefoxSource 'manifest.json'))) { throw 'Firefox extension files are missing from the installation.' }
New-Item -ItemType Directory -Path $ExtensionRoot -Force | Out-Null
New-Item -ItemType Directory -Path $ManifestRoot -Force | Out-Null
$ChromiumTarget = Join-Path $ExtensionRoot 'chromium'
$FirefoxTarget = Join-Path $ExtensionRoot 'firefox'
Copy-Item -Path $ChromiumSource -Destination $ChromiumTarget -Recurse -Force
Copy-Item -Path $FirefoxSource -Destination $FirefoxTarget -Recurse -Force
$chromeManifest = @{ name=$HostName; description='Best Download Manager native bridge'; path=$HostExe; type='stdio'; allowed_origins=@("chrome-extension://$ExtensionId/") }
$firefoxManifest = @{ name=$HostName; description='Best Download Manager native bridge'; path=$HostExe; type='stdio'; allowed_extensions=@($FirefoxId) }
Set-NativeHostManifest 'com.bestdownloadmanager.host.chrome.json' $chromeManifest @(
    "HKCU:\Software\Google\Chrome\NativeMessagingHosts\$HostName",
    "HKCU:\Software\Microsoft\Edge\NativeMessagingHosts\$HostName"
)
Set-NativeHostManifest 'com.bestdownloadmanager.host.firefox.json' $firefoxManifest @(
    "HKCU:\Software\Mozilla\NativeMessagingHosts\$HostName"
)
Write-Host ''
Write-Host 'Native messaging host registered for Chrome, Edge and Firefox.' -ForegroundColor Green
Write-Host "Chromium extension folder: $ChromiumTarget"
Write-Host "Firefox extension folder:  $FirefoxTarget"
Write-Host ''
Write-Host 'Chrome / Edge: open chrome://extensions or edge://extensions, enable Developer mode, choose Load unpacked, and select the chromium folder above.'
Write-Host 'Firefox: open about:debugging#/runtime/this-firefox, choose Load Temporary Add-on, and select manifest.json in the firefox folder.'
Write-Host 'The Firefox temporary add-on may need to be loaded again after Firefox restarts until it is published/signed.'