# Pobiera biblioteki FFmpeg i model do znajdowania osób do folderów ffmpeg i modele obok tego skryptu. Wystarczy raz.
$ErrorActionPreference = 'Stop'
$target = Join-Path $PSScriptRoot 'ffmpeg'
$work = Join-Path ([IO.Path]::GetTempPath()) ('zmora-ffmpeg-' + [guid]::NewGuid())
winget download --id Gyan.FFmpeg.Shared --version 9.1 --source winget -d $work --accept-package-agreements --accept-source-agreements
if ($LASTEXITCODE -ne 0) { throw 'Nie udało się pobrać FFmpeg.' }
Expand-Archive (Get-ChildItem $work -Filter *.zip).FullName "$work\x"
New-Item -ItemType Directory -Force $target | Out-Null
Get-ChildItem "$work\x" -Recurse -Include avcodec-*.dll, avformat-*.dll, avutil-*.dll, swresample-*.dll, swscale-*.dll, LICENSE | Copy-Item -Destination $target
Remove-Item $work -Recurse -Force
$models = Join-Path $PSScriptRoot 'modele'
$model = Join-Path $models 'rvm_mobilenetv3_fp32.onnx'
New-Item -ItemType Directory -Force $models | Out-Null
Invoke-WebRequest 'https://github.com/PeterL1n/RobustVideoMatting/releases/download/v1.0.0/rvm_mobilenetv3_fp32.onnx' -OutFile $model -UseBasicParsing
if ((Get-FileHash $model -Algorithm SHA256).Hash -ne '88D4531297118F595BF2FD60F6F566AEC2E559393802D1F436C380F0CBBD2828') { Remove-Item $model; throw 'Pobrany model jest inny niż oczekiwany.' }
Write-Host "Gotowe: $target, $models"
