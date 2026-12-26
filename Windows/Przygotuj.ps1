# Pobiera biblioteki FFmpeg (LGPL) i model do znajdowania osób do folderów ffmpeg i modele obok tego skryptu. Wystarczy raz.
# Modelu używają tylko testy. Zmora pobiera go sama, przyciskiem.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
function Get-Exact($from, $to, $sum) {
    Invoke-WebRequest $from -OutFile $to -UseBasicParsing
    if ((Get-FileHash $to -Algorithm SHA256).Hash -ne $sum) { Remove-Item $to; throw "Pobrany plik jest inny niż oczekiwany: $from" }
}
# shortcut: takie wydanie znika z GitHuba po dwóch tygodniach. Wtedy trzeba podać tu nowsze "win64-lgpl-shared-9.1" i jego sumę.
$name = 'ffmpeg-n9.1-60-g6e8d120833-win64-lgpl-shared-9.1'
$target = Join-Path $PSScriptRoot 'ffmpeg'
$work = Join-Path ([IO.Path]::GetTempPath()) ('zmora-ffmpeg-' + [guid]::NewGuid())
New-Item -ItemType Directory -Force $target, $work | Out-Null
Get-Exact "https://github.com/BtbN/FFmpeg-Builds/releases/download/autobuild-2026-12-25-12-42/$name.zip" "$work\f.zip" '3143029E8494062ECA050446B27AD2D96830C6449FB54CC1FCF7B7691034260A'
Expand-Archive "$work\f.zip" "$work\x"
Remove-Item "$target\*"
Get-ChildItem "$work\x\$name" -Recurse -Include avcodec-*.dll, avformat-*.dll, avutil-*.dll, swresample-*.dll, swscale-*.dll, LICENSE.txt | Copy-Item -Destination $target
Remove-Item $work -Recurse -Force
$models = Join-Path $PSScriptRoot 'modele'
New-Item -ItemType Directory -Force $models | Out-Null
Get-Exact 'https://github.com/PeterL1n/RobustVideoMatting/releases/download/v1.0.0/rvm_mobilenetv3_fp32.onnx' (Join-Path $models 'rvm_mobilenetv3_fp32.onnx') '88D4531297118F595BF2FD60F6F566AEC2E559393802D1F436C380F0CBBD2828'
Write-Host "Gotowe: $target, $models"
