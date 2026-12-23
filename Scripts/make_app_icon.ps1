# Generates the 1024x1024 FrameMind app icon (dark ink, signal-lime plate,
# viewfinder brackets and a lens). Requires Windows PowerShell / .NET System.Drawing.
# Usage: powershell -ExecutionPolicy Bypass -File Scripts/make_app_icon.ps1
Add-Type -AssemblyName System.Drawing

$root = Split-Path -Parent $PSScriptRoot
$outPath = Join-Path $root "FrameMind\Resources\Assets.xcassets\AppIcon.appiconset\AppIcon.png"

$size = 1024
$bmp = New-Object System.Drawing.Bitmap $size, $size
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic

function New-RoundedRectPath([single]$x, [single]$y, [single]$w, [single]$h, [single]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $r * 2
    $p.AddArc($x, $y, $d, $d, 180, 90)
    $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    return $p
}

# Background: deep ink with a soft green-lit corner.
$bgRect = New-Object System.Drawing.RectangleF 0, 0, $size, $size
$bgBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
    $bgRect,
    [System.Drawing.Color]::FromArgb(255, 22, 33, 26),
    [System.Drawing.Color]::FromArgb(255, 7, 9, 8),
    50.0
)
$g.FillRectangle($bgBrush, $bgRect)

# Signal-lime plate.
$plateRect = New-Object System.Drawing.RectangleF 128, 128, 768, 768
$plateBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
    $plateRect,
    [System.Drawing.Color]::FromArgb(255, 230, 255, 107),
    [System.Drawing.Color]::FromArgb(255, 178, 238, 58),
    45.0
)
$plate = New-RoundedRectPath 128 128 768 768 188
$g.FillPath($plateBrush, $plate)

# Soft highlight along the top of the plate.
$highlightRect = New-Object System.Drawing.RectangleF 128, 128, 768, 360
$highlightBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
    $highlightRect,
    [System.Drawing.Color]::FromArgb(70, 255, 255, 255),
    [System.Drawing.Color]::FromArgb(0, 255, 255, 255),
    90.0
)
$g.SetClip($plate)
$g.FillRectangle($highlightBrush, $highlightRect)
$g.ResetClip()

$ink = [System.Drawing.Color]::FromArgb(255, 10, 12, 11)

# Viewfinder corner brackets.
$pen = New-Object System.Drawing.Pen $ink, 58
$pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
$pen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
$pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round

$length = 132
$gap = 58
$left = 128 + $gap + 96
$right = 128 + 768 - $gap - 96
$top = $left
$bottom = $right

$tl = [System.Drawing.PointF[]]@(
    (New-Object System.Drawing.PointF $left, ($top + $length)),
    (New-Object System.Drawing.PointF $left, $top),
    (New-Object System.Drawing.PointF ($left + $length), $top)
)
$tr = [System.Drawing.PointF[]]@(
    (New-Object System.Drawing.PointF ($right - $length), $top),
    (New-Object System.Drawing.PointF $right, $top),
    (New-Object System.Drawing.PointF $right, ($top + $length))
)
$br = [System.Drawing.PointF[]]@(
    (New-Object System.Drawing.PointF $right, ($bottom - $length)),
    (New-Object System.Drawing.PointF $right, $bottom),
    (New-Object System.Drawing.PointF ($right - $length), $bottom)
)
$bl = [System.Drawing.PointF[]]@(
    (New-Object System.Drawing.PointF ($left + $length), $bottom),
    (New-Object System.Drawing.PointF $left, $bottom),
    (New-Object System.Drawing.PointF $left, ($bottom - $length))
)
$g.DrawLines($pen, $tl)
$g.DrawLines($pen, $tr)
$g.DrawLines($pen, $br)
$g.DrawLines($pen, $bl)

# Horizon ticks either side of the lens.
$tickPen = New-Object System.Drawing.Pen $ink, 34
$tickPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
$tickPen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
$g.DrawLine($tickPen, 178, 512, 292, 512)
$g.DrawLine($tickPen, 732, 512, 846, 512)

# Lens: ink outer disc, lime iris, ink pupil, tiny lime glint.
$inkBrush = New-Object System.Drawing.SolidBrush $ink
$limeBrush = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 216, 252, 86))
$g.FillEllipse($inkBrush, 512 - 132, 512 - 132, 264, 264)
$g.FillEllipse($limeBrush, 512 - 82, 512 - 82, 164, 164)
$g.FillEllipse($inkBrush, 512 - 46, 512 - 46, 92, 92)
$g.FillEllipse($limeBrush, 512 - 14, 512 - 14, 28, 28)

$dir = Split-Path -Parent $outPath
if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
$bmp.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)

$g.Dispose()
$bmp.Dispose()
$pen.Dispose()
$tickPen.Dispose()
$inkBrush.Dispose()
$limeBrush.Dispose()
$plateBrush.Dispose()
$bgBrush.Dispose()
$highlightBrush.Dispose()
$plate.Dispose()

Write-Output "Wrote $outPath"
