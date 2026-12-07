# GameTune - build the launcher EXE and the update payload
param(
    [string]$Repo = '',
    [string]$Version = '',
    [string]$Notes = ''
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$root = Split-Path -Parent $PSScriptRoot
if (-not $root) { $root = Split-Path -Parent (Split-Path -Parent $PSCommandPath) }
$dist = Join-Path $root 'dist'
$build = Join-Path $root 'build'
$stage = Join-Path $build 'payload'

if (-not $Repo) {
    $cfg = Join-Path $root 'publish\config.json'
    if (Test-Path -LiteralPath $cfg) {
        $Repo = ([IO.File]::ReadAllText($cfg, [Text.Encoding]::UTF8) | ConvertFrom-Json).repo
    }
}
if (-not $Repo) { throw 'Missing -Repo owner/name' }

if (-not $Version) {
    $main = [IO.File]::ReadAllText((Join-Path $root 'GameTune.ps1'), [Text.Encoding]::UTF8)
    $m = [regex]::Match($main, "Version\s*=\s*'([0-9.]+)'")
    if (-not $m.Success) { throw 'version not found in GameTune.ps1' }
    $Version = $m.Groups[1].Value
}

Write-Host "Building GameTune $Version for $Repo"

# ---------- staging ----------
if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
New-Item -ItemType Directory -Path $stage -Force | Out-Null
New-Item -ItemType Directory -Path $dist -Force | Out-Null

Copy-Item -LiteralPath (Join-Path $root 'GameTune.ps1') -Destination $stage
Copy-Item -LiteralPath (Join-Path $root 'README.md') -Destination $stage
Copy-Item -LiteralPath (Join-Path $root 'lib') -Destination $stage -Recurse
Copy-Item -LiteralPath (Join-Path $root 'fonts') -Destination $stage -Recurse
Copy-Item -LiteralPath (Join-Path $root 'images') -Destination $stage -Recurse

$versionJson = [ordered]@{
    version = $Version
    repo    = $Repo
    url     = "https://github.com/$Repo/releases/download/v$Version/GameTune-payload.zip"
    exe     = "https://github.com/$Repo/releases/download/v$Version/GameTune.exe"
    notes   = $Notes
} | ConvertTo-Json -Depth 3
[IO.File]::WriteAllText((Join-Path $stage 'version.json'), $versionJson, (New-Object System.Text.UTF8Encoding($false)))
[IO.File]::WriteAllText((Join-Path $root 'version.json'), $versionJson, (New-Object System.Text.UTF8Encoding($false)))

# ---------- payload zip ----------
$payload = Join-Path $dist 'GameTune-payload.zip'
if (Test-Path -LiteralPath $payload) { Remove-Item -LiteralPath $payload -Force }
[IO.Compression.ZipFile]::CreateFromDirectory($stage, $payload, [IO.Compression.CompressionLevel]::Optimal, $false)
Write-Host ("Payload: {0:N0} KB" -f ((Get-Item $payload).Length / 1KB))

# ---------- icon ----------
function New-AppIcon {
    param([string]$Path)

    $size = 256
    $bmp = New-Object Drawing.Bitmap $size, $size
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.TextRenderingHint = 'AntiAliasGridFit'
    $g.Clear([Drawing.Color]::Transparent)

    $rect = New-Object Drawing.Rectangle 8, 8, 240, 240
    $rounded = New-Object Drawing.Drawing2D.GraphicsPath
    $r = 54
    $rounded.AddArc($rect.X, $rect.Y, $r, $r, 180, 90)
    $rounded.AddArc($rect.Right - $r, $rect.Y, $r, $r, 270, 90)
    $rounded.AddArc($rect.Right - $r, $rect.Bottom - $r, $r, $r, 0, 90)
    $rounded.AddArc($rect.X, $rect.Bottom - $r, $r, $r, 90, 90)
    $rounded.CloseFigure()

    $brush = New-Object Drawing.Drawing2D.LinearGradientBrush $rect, ([Drawing.ColorTranslator]::FromHtml('#8B5CF6')), ([Drawing.ColorTranslator]::FromHtml('#2E1065')), 45
    $g.FillPath($brush, $rounded)

    $pen = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(120, 196, 181, 253)), 6
    $g.DrawPath($pen, $rounded)

    # gamepad
    $pad = New-Object Drawing.Drawing2D.GraphicsPath
    $pad.AddEllipse(54, 92, 62, 62)
    $pad.AddEllipse(140, 92, 62, 62)
    $pad.AddRectangle((New-Object Drawing.Rectangle 84, 108, 88, 30))
    $pb = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(245, 255, 255, 255))
    $g.FillPath($pb, $pad)

    $dotBrush = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(255, 76, 29, 149))
    $g.FillEllipse($dotBrush, 72, 110, 12, 12)
    $g.FillEllipse($dotBrush, 172, 110, 12, 12)

    $g.Dispose()

    $ms = New-Object IO.MemoryStream
    $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
    $png = $ms.ToArray()
    $ms.Dispose(); $bmp.Dispose()

    $fs = [IO.File]::Create($Path)
    $bw = New-Object IO.BinaryWriter($fs)
    $bw.Write([UInt16]0); $bw.Write([UInt16]1); $bw.Write([UInt16]1)
    $bw.Write([Byte]0); $bw.Write([Byte]0)
    $bw.Write([Byte]0); $bw.Write([Byte]0)
    $bw.Write([UInt16]1); $bw.Write([UInt16]32)
    $bw.Write([UInt32]$png.Length); $bw.Write([UInt32]22)
    $bw.Write($png)
    $bw.Flush(); $bw.Close(); $fs.Close()
}

$icon = Join-Path $build 'GameTune.ico'
New-AppIcon -Path $icon

# ---------- manifest ----------
$manifest = @'
<?xml version="1.0" encoding="utf-8"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <assemblyIdentity version="1.0.0.0" name="GameTune.App"/>
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v3">
    <security>
      <requestedPrivileges>
        <requestedExecutionLevel level="asInvoker" uiAccess="false"/>
      </requestedPrivileges>
    </security>
  </trustInfo>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1">
    <application>
      <supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}"/>
      <supportedOS Id="{1f676c76-80e1-4239-95bb-83d0f6d0da78}"/>
    </application>
  </compatibility>
  <application xmlns="urn:schemas-microsoft-com:asm.v3">
    <windowsSettings>
      <dpiAware xmlns="http://schemas.microsoft.com/SMI/2005/WindowsSettings">true</dpiAware>
    </windowsSettings>
  </application>
</assembly>
'@
[IO.File]::WriteAllText((Join-Path $build 'app.manifest'), $manifest, (New-Object System.Text.UTF8Encoding($false)))

# ---------- launcher source ----------
$src = [IO.File]::ReadAllText((Join-Path $root 'launcher\Launcher.cs'), [Text.Encoding]::UTF8)
$src = $src.Replace('__REPO__', $Repo)
[IO.File]::WriteAllText((Join-Path $build 'Launcher.gen.cs'), $src, (New-Object System.Text.UTF8Encoding($true)))

$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $csc)) { $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
if (-not (Test-Path -LiteralPath $csc)) { throw 'csc.exe not found' }

$exe = Join-Path $dist 'GameTune.exe'
if (Test-Path -LiteralPath $exe) { Remove-Item -LiteralPath $exe -Force }

$cscArgs = @(
    '/nologo', '/target:winexe', '/platform:anycpu', '/optimize+',
    ('/out:' + $exe),
    ('/win32icon:' + $icon),
    ('/win32manifest:' + (Join-Path $build 'app.manifest')),
    ('/resource:' + $payload + ',payload.zip'),
    '/r:System.dll', '/r:System.Core.dll', '/r:System.Windows.Forms.dll', '/r:System.Drawing.dll',
    '/r:System.IO.Compression.dll', '/r:System.IO.Compression.FileSystem.dll',
    (Join-Path $build 'Launcher.gen.cs')
)
& $csc $cscArgs | Write-Host
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $exe)) { throw 'compile failed' }

Remove-Item -LiteralPath $stage -Recurse -Force

Write-Host ("EXE: {0} ({1:N0} KB)" -f $exe, ((Get-Item $exe).Length / 1KB))
Write-Host 'BUILD OK'
