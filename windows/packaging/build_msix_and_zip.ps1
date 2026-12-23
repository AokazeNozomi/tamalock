<#
.SYNOPSIS
    Builds reproducible Windows x64 Tamalock release artifacts:
    1. Signed (or unsigned) MSIX package (`Tamalock-<version>-windows-x64.msix`)
    2. Portable ZIP archive (`Tamalock-<version>-windows-x64-portable.zip`)
    3. SHA-256 checksum manifests for both artifacts.

.DESCRIPTION
    Runs `flutter build windows --release` (unless -SkipFlutterBuild is passed),
    stages the portable zip with an opt-in HKCU Explorer "Save to Tamalock"
    context menu helper, stages the MSIX layout from AppxManifest.xml, packs it
    with Windows SDK `makeappx.exe`, and signs it with `signtool.exe`.

.EXAMPLE
    .\windows\packaging\build_msix_and_zip.ps1 -Version 1.0.0.0 -CreateSelfSignedDevCert

.EXAMPLE
    # Preferred for CI and release machines: sign using a certificate installed in
    # the Windows certificate store (avoids passing plaintext PFX passwords on the CLI).
    .\windows\packaging\build_msix_and_zip.ps1 -Version 1.0.0.0 -CertThumbprint <40-CHAR-SHA1-THUMBPRINT>

.EXAMPLE
    # Alternative: sign with a password-protected PFX file.
    .\windows\packaging\build_msix_and_zip.ps1 -Version 1.0.0.0 -CertPath .\release.pfx -CertPassword $env:PFX_PASS
#>

[CmdletBinding()]
param(
    [string]$Version = '1.0.0.0',
    [string]$Publisher = 'CN=AokazeNozomi',
    [string]$CertPath = '',
    [string]$CertPassword = '',
    [string]$CertThumbprint = '',
    [string]$TimestampUrl = 'https://timestamp.digicert.com',
    [string]$OutputDir = '',
    [switch]$SkipFlutterBuild,
    [switch]$CreateSelfSignedDevCert
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Resolve-Path (Join-Path $ScriptDir '..\..')
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $RepoRoot 'build\windows\packaging'
}

if ($Version -notmatch '^\d+\.\d+\.\d+\.\d+$') {
    throw "MSIX Version must be four dot-separated integers (e.g. 1.0.0.0). Got: '$Version'"
}

function Find-WindowsSdkTool {
    param([Parameter(Mandatory = $true)][string]$ToolName)

    $fromPath = Get-Command $ToolName -ErrorAction SilentlyContinue
    if ($null -ne $fromPath) {
        return $fromPath.Source
    }

    $kitsRoot = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    if (-not (Test-Path $kitsRoot)) {
        return $null
    }

    $candidates = Get-ChildItem -Path $kitsRoot -Directory |
        Where-Object { $_.Name -match '^\d+\.\d+\.\d+\.\d+$' } |
        Sort-Object { [version]$_.Name } -Descending

    foreach ($verDir in $candidates) {
        $toolPath = Join-Path $verDir.FullName "x64\$ToolName"
        if (Test-Path $toolPath) {
            return $toolPath
        }
    }
    return $null
}

function New-PngFromIcon {
    param(
        [Parameter(Mandatory = $true)][string]$IconPath,
        [Parameter(Mandatory = $true)][string]$DestPath,
        [Parameter(Mandatory = $true)][int]$Width,
        [Parameter(Mandatory = $true)][int]$Height
    )

    Add-Type -AssemblyName System.Drawing
    $icon = New-Object System.Drawing.Icon($IconPath, 256, 256)
    try {
        $srcBmp = $icon.ToBitmap()
        try {
            $dstBmp = New-Object System.Drawing.Bitmap($Width, $Height)
            try {
                $gfx = [System.Drawing.Graphics]::FromImage($dstBmp)
                try {
                    $gfx.Clear([System.Drawing.Color]::FromArgb(255, 10, 11, 15))
                    $gfx.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                    $side = [Math]::Min($Width, $Height)
                    $x = [int](($Width - $side) / 2)
                    $y = [int](($Height - $side) / 2)
                    $gfx.DrawImage($srcBmp, $x, $y, $side, $side)
                } finally {
                    $gfx.Dispose()
                }
                $dstBmp.Save($DestPath, [System.Drawing.Imaging.ImageFormat]::Png)
            } finally {
                $dstBmp.Dispose()
            }
        } finally {
            $srcBmp.Dispose()
        }
    } finally {
        $icon.Dispose()
    }
}

Write-Host "==> Tamalock Windows Packaging (Version $Version)" -ForegroundColor Cyan

if (-not $SkipFlutterBuild) {
    Write-Host '==> Running flutter build windows --release...' -ForegroundColor Cyan
    Push-Location $RepoRoot
    try {
        & flutter build windows --release
        if ($LASTEXITCODE -ne 0) {
            throw "flutter build windows --release failed with exit code $LASTEXITCODE"
        }
    } finally {
        Pop-Location
    }
}

$ReleaseDir = Join-Path $RepoRoot 'build\windows\x64\runner\Release'
$ExePath = Join-Path $ReleaseDir 'tamalock.exe'
if (-not (Test-Path $ExePath)) {
    throw "Release binary not found at '$ExePath'. Run without -SkipFlutterBuild first."
}

New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

# ---------------------------------------------------------------------------
# 1. Portable ZIP package (with opt-in HKCU Explorer context menu helper)
# ---------------------------------------------------------------------------
$PortableStageDir = Join-Path $OutputDir 'stage_portable'
if (Test-Path $PortableStageDir) {
    Remove-Item -Recurse -Force $PortableStageDir
}
New-Item -ItemType Directory -Force -Path $PortableStageDir | Out-Null

Copy-Item -Path (Join-Path $ReleaseDir '*') -Destination $PortableStageDir -Recurse -Force

$ContextMenuScript = @'
<#
.SYNOPSIS
    Installs or removes the per-user (HKCU) Windows Explorer right-click
    "Save to Tamalock" context menu action for portable Tamalock installs.
#>
param([switch]$Uninstall)

$ErrorActionPreference = 'Stop'
$ExePath = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) 'tamalock.exe'
$ShellKey = 'HKCU:\Software\Classes\*\shell\SaveToTamalock'

if ($Uninstall) {
    if (Test-Path $ShellKey) {
        Remove-Item -Path $ShellKey -Recurse -Force
        Write-Host 'Removed "Save to Tamalock" Explorer context menu.'
    }
    exit 0
}

if (-not (Test-Path $ExePath)) {
    throw "tamalock.exe not found next to this script: $ExePath"
}

New-Item -Path "$ShellKey\command" -Force | Out-Null
Set-ItemProperty -Path $ShellKey -Name '(Default)' -Value 'Save to Tamalock'
Set-ItemProperty -Path $ShellKey -Name 'Icon' -Value "`"$ExePath`",0"
Set-ItemProperty -Path "$ShellKey\command" -Name '(Default)' -Value "`"$ExePath`" --save-files `"%1`""
Write-Host 'Installed "Save to Tamalock" Explorer context menu (current user).'
'@
Set-Content -Path (Join-Path $PortableStageDir 'Install-ExplorerContextMenu.ps1') -Value $ContextMenuScript -Encoding UTF8

$ZipPath = Join-Path $OutputDir "Tamalock-$Version-windows-x64-portable.zip"
if (Test-Path $ZipPath) {
    Remove-Item -Force $ZipPath
}
Write-Host "==> Creating portable ZIP: $ZipPath" -ForegroundColor Cyan
Compress-Archive -Path (Join-Path $PortableStageDir '*') -DestinationPath $ZipPath -CompressionLevel Optimal

$ZipHash = (Get-FileHash -Path $ZipPath -Algorithm SHA256).Hash.ToLowerInvariant()
Set-Content -Path "$ZipPath.sha256" -Value "$ZipHash  $(Split-Path -Leaf $ZipPath)" -Encoding ASCII

# ---------------------------------------------------------------------------
# 2. MSIX package (AppxManifest.xml + makeappx.exe + signtool.exe)
# ---------------------------------------------------------------------------
$MsixStageDir = Join-Path $OutputDir 'stage_msix'
if (Test-Path $MsixStageDir) {
    Remove-Item -Recurse -Force $MsixStageDir
}
New-Item -ItemType Directory -Force -Path $MsixStageDir | Out-Null

Copy-Item -Path (Join-Path $ReleaseDir '*') -Destination $MsixStageDir -Recurse -Force

$ManifestTemplatePath = Join-Path $ScriptDir 'AppxManifest.xml'
[xml]$ManifestXml = Get-Content -Path $ManifestTemplatePath -Raw -Encoding UTF8
$ManifestXml.Package.Identity.Version = $Version
$ManifestXml.Package.Identity.Publisher = $Publisher
$ManifestDestPath = Join-Path $MsixStageDir 'AppxManifest.xml'
$ManifestXml.Save($ManifestDestPath)

$AssetsDir = Join-Path $MsixStageDir 'Assets'
New-Item -ItemType Directory -Force -Path $AssetsDir | Out-Null
$AppIconPath = Join-Path $RepoRoot 'windows\runner\resources\app_icon.ico'
if (-not (Test-Path $AppIconPath)) {
    throw "App icon not found at '$AppIconPath'."
}

New-PngFromIcon -IconPath $AppIconPath -DestPath (Join-Path $AssetsDir 'StoreLogo.png') -Width 50 -Height 50
New-PngFromIcon -IconPath $AppIconPath -DestPath (Join-Path $AssetsDir 'Square44x44Logo.png') -Width 44 -Height 44
New-PngFromIcon -IconPath $AppIconPath -DestPath (Join-Path $AssetsDir 'Square150x150Logo.png') -Width 150 -Height 150
New-PngFromIcon -IconPath $AppIconPath -DestPath (Join-Path $AssetsDir 'Wide310x150Logo.png') -Width 310 -Height 150

$MakeAppx = Find-WindowsSdkTool -ToolName 'makeappx.exe'
if ([string]::IsNullOrWhiteSpace($MakeAppx)) {
    throw 'Windows 10/11 SDK makeappx.exe not found. Install the Windows SDK (Desktop C++ workload).'
}

$MsixPath = Join-Path $OutputDir "Tamalock-$Version-windows-x64.msix"
if (Test-Path $MsixPath) {
    Remove-Item -Force $MsixPath
}
Write-Host "==> Packing MSIX: $MsixPath" -ForegroundColor Cyan
& $MakeAppx pack /d $MsixStageDir /p $MsixPath /o
if ($LASTEXITCODE -ne 0) {
    throw "makeappx pack failed with exit code $LASTEXITCODE"
}

# ---------------------------------------------------------------------------
# 3. Code signing (PFX, store thumbprint, or optional self-signed dev cert)
# ---------------------------------------------------------------------------
if ($CreateSelfSignedDevCert -and [string]::IsNullOrWhiteSpace($CertPath) -and [string]::IsNullOrWhiteSpace($CertThumbprint)) {
    Write-Host "==> Creating self-signed development certificate for $Publisher..." -ForegroundColor Yellow
    $devCert = New-SelfSignedCertificate `
        -Type Custom `
        -Subject $Publisher `
        -KeyUsage DigitalSignature `
        -FriendlyName 'Tamalock Windows Dev Signing' `
        -CertStoreLocation 'Cert:\CurrentUser\My' `
        -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3', '2.5.29.19={text}')
    $CertThumbprint = $devCert.Thumbprint
    Write-Host "    Dev certificate thumbprint: $CertThumbprint" -ForegroundColor Yellow
}

if (-not [string]::IsNullOrWhiteSpace($CertPath) -or -not [string]::IsNullOrWhiteSpace($CertThumbprint)) {
    $SignTool = Find-WindowsSdkTool -ToolName 'signtool.exe'
    if ([string]::IsNullOrWhiteSpace($SignTool)) {
        throw 'Windows 10/11 SDK signtool.exe not found.'
    }

    $signArgs = @('sign', '/fd', 'SHA256', '/v')
    if (-not [string]::IsNullOrWhiteSpace($CertPath)) {
        $signArgs += @('/f', $CertPath)
        if (-not [string]::IsNullOrWhiteSpace($CertPassword)) {
            $signArgs += @('/p', $CertPassword)
        }
    } else {
        $signArgs += @('/sha1', $CertThumbprint)
    }
    if (-not [string]::IsNullOrWhiteSpace($TimestampUrl) -and -not $CreateSelfSignedDevCert) {
        $signArgs += @('/tr', $TimestampUrl, '/td', 'SHA256')
    }
    $signArgs += $MsixPath

    Write-Host "==> Signing MSIX with signtool.exe..." -ForegroundColor Cyan
    & $SignTool @signArgs
    if ($LASTEXITCODE -ne 0) {
        throw "signtool sign failed with exit code $LASTEXITCODE"
    }
} else {
    Write-Warning 'No signing certificate supplied (-CertPath, -CertThumbprint, or -CreateSelfSignedDevCert). MSIX is unsigned.'
}

$MsixHash = (Get-FileHash -Path $MsixPath -Algorithm SHA256).Hash.ToLowerInvariant()
Set-Content -Path "$MsixPath.sha256" -Value "$MsixHash  $(Split-Path -Leaf $MsixPath)" -Encoding ASCII

Write-Host ''
Write-Host '==> Packaging complete:' -ForegroundColor Green
Write-Host "    Portable ZIP : $ZipPath ($ZipHash)"
Write-Host "    MSIX Package : $MsixPath ($MsixHash)"
