# Author: David M. Anderson
# Built with AI assistance (Claude, Anthropic)
[CmdletBinding()]
param(
    [string] $OutDir,
    [switch] $SelfSign
)
$ErrorActionPreference = 'Stop'

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent (Split-Path -Parent $here)
$app = Join-Path $root 'app'
if (-not $OutDir) { $OutDir = Join-Path $root 'dist' }

function Refuse([string] $message) {
    Write-Error "build-msix.ps1: $message"
}

function Find-SdkTool([string] $name) {
    $kits = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    Get-ChildItem $kits -Directory |
        Where-Object { $_.Name -match '^10\.' } |
        Sort-Object { [version] $_.Name } -Descending |
        ForEach-Object { Join-Path $_.FullName "x64\$name" } |
        Where-Object { Test-Path $_ } |
        Select-Object -First 1
}

$identity = Import-PowerShellDataFile (Join-Path $here 'identity.psd1')
$publisher = $env:STORE_PUBLISHER
if ($publisher -notmatch '^CN=') {
    Refuse 'STORE_PUBLISHER must hold the Package/Identity/Publisher string Partner Center shows, beginning CN='
}
$pubspec = Get-Content (Join-Path $app 'pubspec.yaml') -Raw
if ($pubspec -notmatch '(?m)^version:\s*(\d+\.\d+\.\d+)') { Refuse 'no version in app/pubspec.yaml' }
$version = "$($Matches[1]).0"
if (-not (Test-Path (Join-Path $app 'google_oauth.json'))) {
    Refuse 'app\google_oauth.json is missing; Google sign-in needs it'
}
$makeappx = Find-SdkTool 'makeappx.exe'
$makepri = Find-SdkTool 'makepri.exe'
if (-not $makeappx -or -not $makepri) { Refuse 'no makeappx.exe or makepri.exe in any Windows SDK' }

Push-Location $app
try {
    flutter build windows --release --dart-define-from-file=google_oauth.json
    if ($LASTEXITCODE -ne 0) { Refuse "flutter build windows failed ($LASTEXITCODE)" }
} finally { Pop-Location }
$release = Join-Path $app 'build\windows\x64\runner\Release'

New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$OutDir = (Resolve-Path $OutDir).Path
$stage = Join-Path $OutDir 'msix-stage'
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
Copy-Item $release $stage -Recurse
Copy-Item (Join-Path $here 'assets') (Join-Path $stage 'Assets') -Recurse

$manifest = (Get-Content (Join-Path $here 'AppxManifest.xml.in') -Raw).
    Replace('@IDENTITY_NAME@', $identity.Name).
    Replace('@PUBLISHER@', $publisher).
    Replace('@PUBLISHER_DISPLAY_NAME@', $identity.PublisherDisplayName).
    Replace('@VERSION_APPX@', $version)
[System.IO.File]::WriteAllText((Join-Path $stage 'AppxManifest.xml'), $manifest,
    (New-Object System.Text.UTF8Encoding $false))

$priConfig = Join-Path $OutDir 'priconfig.xml'
& $makepri createconfig /cf $priConfig /dq en-US_de-DE /o | Out-Null
if ($LASTEXITCODE -ne 0) { Refuse "makepri createconfig failed ($LASTEXITCODE)" }
[xml] $priXml = Get-Content $priConfig
foreach ($split in @($priXml.SelectNodes('//autoResourcePackage'))) {
    $split.ParentNode.RemoveChild($split) | Out-Null
}
$priXml.Save($priConfig)
& $makepri new /pr $stage /cf $priConfig /of (Join-Path $stage 'resources.pri') /o | Out-Null
if ($LASTEXITCODE -ne 0) { Refuse "makepri new failed ($LASTEXITCODE)" }
Remove-Item $priConfig -Force

$appId = $identity.Name.Substring($identity.Name.IndexOf('.') + 1)
$package = Join-Path $OutDir "$appId-$version-x64.msix"
& $makeappx pack /d $stage /p $package /o | Out-Null
if ($LASTEXITCODE -ne 0) { Refuse "makeappx pack failed ($LASTEXITCODE)" }
Remove-Item $stage -Recurse -Force

if ($SelfSign) {
    $signtool = Find-SdkTool 'signtool.exe'
    $cert = Get-ChildItem Cert:\CurrentUser\My |
        Where-Object { $_.Subject -eq $publisher -and $_.HasPrivateKey } |
        Sort-Object NotAfter -Descending | Select-Object -First 1
    if (-not $cert) { Refuse "no certificate for $publisher with its private key in Cert:\CurrentUser\My" }
    & $signtool sign /fd SHA256 /sha1 $cert.Thumbprint $package | Out-Null
    if ($LASTEXITCODE -ne 0) { Refuse "signtool failed ($LASTEXITCODE)" }
}
Write-Output $package
