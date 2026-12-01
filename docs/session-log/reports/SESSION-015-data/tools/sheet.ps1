param([string]$Dir, [string]$Out)
Add-Type -AssemblyName System.Drawing
$files = @(Get-ChildItem $Dir -Filter *.png | Sort-Object Name)
$w = 360; $h = 460; $cols = 6; $rows = [int][math]::Ceiling($files.Count / $cols)
$sheet = New-Object System.Drawing.Bitmap ($w*$cols), ($h*$rows)
$g = [System.Drawing.Graphics]::FromImage($sheet); $g.Clear([System.Drawing.Color]::Black)
$font = New-Object System.Drawing.Font 'Arial', 16
for ($i = 0; $i -lt $files.Count; $i++) {
    $img = [System.Drawing.Image]::FromFile($files[$i].FullName)
    $x = ($i % $cols) * $w; $y = [int][math]::Floor($i / $cols) * $h
    # crop: pile and HUD (original rows 900..2180)
    $g.DrawImage($img, (New-Object System.Drawing.Rectangle $x, ($y+30), $w, 427), (New-Object System.Drawing.Rectangle 0, 900, 1080, 1280), [System.Drawing.GraphicsUnit]::Pixel)
    $g.DrawString($files[$i].BaseName, $font, [System.Drawing.Brushes]::White, $x+6, $y+4)
    $img.Dispose()
}
$sheet.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $sheet.Dispose()
