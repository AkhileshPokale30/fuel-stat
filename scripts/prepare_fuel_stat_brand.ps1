[CmdletBinding()]
param()

# Raster packaging only: the logo cleanup lives in docs/branding.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$brandProjectRoot = Split-Path -Parent $PSScriptRoot
$brandMasterPath = Join-Path $brandProjectRoot 'docs/branding/fuel-stat-clean-master.png'
$brandMaster = [System.Drawing.Bitmap]::new($brandMasterPath)
$brandLogoRect = [System.Drawing.Rectangle]::new(232, 194, 1064, 684)
$brandMarkRect = [System.Drawing.Rectangle]::new(576, 194, 432, 486)
$brandBackground = [System.Drawing.ColorTranslator]::FromHtml('#F6F5F0')

function Save-BrandRaster {
    param([string]$RelativePath, [int]$Width, [int]$Height,
        [System.Drawing.Rectangle]$SourceRect, [double]$Fill = 1,
        [bool]$Opaque = $false)
    $brandDestination = Join-Path $brandProjectRoot $RelativePath
    [IO.Directory]::CreateDirectory((Split-Path -Parent $brandDestination)) | Out-Null
    $brandPixelFormat = if ($Opaque -and $RelativePath.StartsWith('ios/')) {
        # iOS store icons must not carry an alpha channel, even when opaque.
        [System.Drawing.Imaging.PixelFormat]::Format24bppRgb
    } else { [System.Drawing.Imaging.PixelFormat]::Format32bppArgb }
    $brandBitmap = [System.Drawing.Bitmap]::new($Width, $Height, $brandPixelFormat)
    $brandGraphics = [System.Drawing.Graphics]::FromImage($brandBitmap)
    try {
        $brandGraphics.Clear($(if ($Opaque) { $brandBackground } else { [System.Drawing.Color]::Transparent }))
        $brandGraphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $brandGraphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $brandScale = [Math]::Min($Width / $SourceRect.Width, $Height / $SourceRect.Height) * $Fill
        $brandDrawWidth = [single]($SourceRect.Width * $brandScale)
        $brandDrawHeight = [single]($SourceRect.Height * $brandScale)
        $brandTarget = [System.Drawing.RectangleF]::new(
            [single](($Width - $brandDrawWidth) / 2), [single](($Height - $brandDrawHeight) / 2),
            $brandDrawWidth, $brandDrawHeight)
        $brandGraphics.DrawImage($brandMaster, $brandTarget, $SourceRect,
            [System.Drawing.GraphicsUnit]::Pixel)
        $brandBitmap.Save($brandDestination, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally { $brandGraphics.Dispose(); $brandBitmap.Dispose() }
}

try {
    Save-BrandRaster 'assets/branding/fuel_stat_logo.png' 1064 684 $brandLogoRect
    Save-BrandRaster 'assets/branding/fuel_stat_mark.png' 512 512 $brandMarkRect 0.94
    $brandDensities = @(
        @{ Name='mdpi'; Scale=1 }, @{ Name='hdpi'; Scale=1.5 },
        @{ Name='xhdpi'; Scale=2 }, @{ Name='xxhdpi'; Scale=3 },
        @{ Name='xxxhdpi'; Scale=4 })
    foreach ($brandDensity in $brandDensities) {
        $brandLegacySize = [int](48 * $brandDensity.Scale)
        $brandForegroundSize = [int](108 * $brandDensity.Scale)
        Save-BrandRaster "android/app/src/main/res/mipmap-$($brandDensity.Name)/ic_launcher.png" $brandLegacySize $brandLegacySize $brandMarkRect 0.72 $true
        # Keep the symbol inside Android's adaptive-icon safe area.
        Save-BrandRaster "android/app/src/main/res/mipmap-$($brandDensity.Name)/ic_launcher_foreground.png" $brandForegroundSize $brandForegroundSize $brandMarkRect 0.58
        Save-BrandRaster "android/app/src/main/res/drawable-$($brandDensity.Name)/fuel_stat_splash.png" ([int](224 * $brandDensity.Scale)) ([int](144 * $brandDensity.Scale)) $brandLogoRect
    }
    $brandIosIcons = Get-Content (Join-Path $brandProjectRoot 'ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json') -Raw | ConvertFrom-Json
    foreach ($brandIosIcon in $brandIosIcons.images) {
        if (-not $brandIosIcon.filename) { continue }
        $brandIosSize = [int]([double]($brandIosIcon.size.Split('x')[0]) * [double]$brandIosIcon.scale.TrimEnd('x'))
        Save-BrandRaster "ios/Runner/Assets.xcassets/AppIcon.appiconset/$($brandIosIcon.filename)" $brandIosSize $brandIosSize $brandMarkRect 0.72 $true
    }
    foreach ($brandWebSize in @(192, 512)) {
        Save-BrandRaster "web/icons/Icon-$brandWebSize.png" $brandWebSize $brandWebSize $brandMarkRect 0.72 $true
        Save-BrandRaster "web/icons/Icon-maskable-$brandWebSize.png" $brandWebSize $brandWebSize $brandMarkRect 0.58 $true
    }
    Save-BrandRaster 'web/favicon.png' 32 32 $brandMarkRect 0.8 $true
} finally { $brandMaster.Dispose() }
Write-Output 'Packaged Fuel Stat branding, launcher icons and Android splash images.'
