Add-Type -AssemblyName System.Drawing

function New-IconBitmap([int]$size) {
    $bmp = New-Object System.Drawing.Bitmap($size, $size)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)

    $navy = [System.Drawing.Color]::FromArgb(255, 13, 18, 36)
    $radius = [Math]::Max(2, [int]($size * 0.18))
    $rect = New-Object System.Drawing.Rectangle(0, 0, $size, $size)

    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $radius * 2
    $path.AddArc(0, 0, $d, $d, 180, 90)
    $path.AddArc($size - $d, 0, $d, $d, 270, 90)
    $path.AddArc($size - $d, $size - $d, $d, $d, 0, 90)
    $path.AddArc(0, $size - $d, $d, $d, 90, 90)
    $path.CloseFigure()

    $bgBrush = New-Object System.Drawing.SolidBrush($navy)
    $g.FillPath($bgBrush, $path)

    $g.SetClip($path)
    $green1 = [System.Drawing.Color]::FromArgb(255, 16, 180, 16)
    $green2 = [System.Drawing.Color]::FromArgb(255, 16, 90, 16)
    $p1 = New-Object System.Drawing.Point(0, [int]($size * 0.75))
    $p2 = New-Object System.Drawing.Point($size, [int]($size * 0.25))
    $band = New-Object System.Drawing.Drawing2D.LinearGradientBrush($p1, $p2, $green1, $green2)
    $bandWidth = [int]($size * 0.30)
    $diag = New-Object System.Drawing.Drawing2D.GraphicsPath
    [System.Drawing.Point[]]$pts = @(
        (New-Object System.Drawing.Point(0, [int]($size * 0.95))),
        (New-Object System.Drawing.Point([int]($size * 0.55), 0)),
        (New-Object System.Drawing.Point(([int]($size * 0.55) + $bandWidth), 0)),
        (New-Object System.Drawing.Point($bandWidth, [int]($size * 0.95)))
    )
    $diag.AddPolygon([System.Drawing.Point[]]$pts)
    $g.FillPath($band, $diag)
    $g.ResetClip()

    $g.Dispose()
    return $bmp
}

function Get-DibBytes([System.Drawing.Bitmap]$bmp) {
    $w = $bmp.Width
    $h = $bmp.Height
    $rowSize = $w * 4
    $imageSize = $rowSize * $h
    $maskRowBytes = [int](([Math]::Ceiling($w / 32.0)) * 4)
    $maskSize = $maskRowBytes * $h

    $ms = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter($ms)

    # BITMAPINFOHEADER (height doubled per ICO convention: color + mask)
    $bw.Write([int32]40)            # biSize
    $bw.Write([int32]$w)            # biWidth
    $bw.Write([int32]($h * 2))      # biHeight (xor+and)
    $bw.Write([int16]1)             # biPlanes
    $bw.Write([int16]32)            # biBitCount
    $bw.Write([int32]0)             # biCompression (BI_RGB)
    $bw.Write([int32]($imageSize + $maskSize)) # biSizeImage
    $bw.Write([int32]0)             # biXPelsPerMeter
    $bw.Write([int32]0)             # biYPelsPerMeter
    $bw.Write([int32]0)             # biClrUsed
    $bw.Write([int32]0)             # biClrImportant

    # XOR (color) data, bottom-up, BGRA
    for ($y = $h - 1; $y -ge 0; $y--) {
        for ($x = 0; $x -lt $w; $x++) {
            $px = $bmp.GetPixel($x, $y)
            $bw.Write([byte]$px.B)
            $bw.Write([byte]$px.G)
            $bw.Write([byte]$px.R)
            $bw.Write([byte]$px.A)
        }
    }

    # AND mask: all zero (fully opaque via alpha channel above)
    $maskBytes = New-Object byte[] $maskSize
    $bw.Write($maskBytes)

    $bw.Flush()
    $bytes = $ms.ToArray()
    $bw.Dispose()
    $ms.Dispose()
    return ,$bytes
}

$sizes = @(16, 32, 48, 128)
$dibs = @()
foreach ($s in $sizes) {
    $bmp = New-IconBitmap $s
    $dibs += ,(Get-DibBytes $bmp)
    $bmp.Dispose()
}

for ($i = 0; $i -lt $dibs.Count; $i++) {
    Write-Host ("size {0}: dib bytes = {1}" -f $sizes[$i], $dibs[$i].Length)
}

$outPath = "D:\Git\XboxOneShaders\src\app.ico"
$fs = New-Object System.IO.FileStream($outPath, [System.IO.FileMode]::Create)
$bw = New-Object System.IO.BinaryWriter($fs)

$count = $dibs.Count
$bw.Write([int16]0)      # idReserved
$bw.Write([int16]1)      # idType = icon
$bw.Write([int16]$count) # idCount

$headerSize = 6 + 16 * $count
$offset = $headerSize
for ($i = 0; $i -lt $count; $i++) {
    $s = $sizes[$i]
    $byteWidth = [byte]($s -band 0xFF)  # 256 wraps to 0, which is the ICO convention anyway
    $bw.Write([byte]$byteWidth)  # bWidth
    $bw.Write([byte]$byteWidth)  # bHeight
    $bw.Write([byte]0)           # bColorCount
    $bw.Write([byte]0)           # bReserved
    $bw.Write([int16]1)          # wPlanes
    $bw.Write([int16]32)         # wBitCount
    $bw.Write([int32]$dibs[$i].Length) # dwBytesInRes
    $bw.Write([int32]$offset)          # dwImageOffset
    $offset += $dibs[$i].Length
}
foreach ($d in $dibs) {
    $bw.Write($d)
}

$bw.Flush()
$bw.Dispose()
$fs.Dispose()

Write-Host "Wrote $outPath ($((Get-Item $outPath).Length) bytes)"
