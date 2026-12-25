# Builds the program and packs it into one file for another computer: Wydania\Zmora-instalator.exe
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot)
$out = Join-Path $root 'Wydania'
$work = Join-Path $out 'pakowanie'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$dotnet = Join-Path $env:ProgramFiles 'dotnet\dotnet.exe'
if (!(Test-Path "$root\Windows\modele\rvm_mobilenetv3_fp32.onnx") -or !(Test-Path "$root\Windows\ffmpeg\avcodec-63.dll")) { throw 'Najpierw uruchom Windows\Przygotuj.ps1.' }
if (Test-Path $work) { Remove-Item -Recurse -Force $work }

function Build-Exe($to, $more) {
    & $csc /nologo /target:winexe /platform:x64 /optimize+ /codepage:65001 "/out:$to" "/win32icon:$root\Windows\Zrodla\Zmora.ico" "/win32manifest:$PSScriptRoot\Instalator.manifest" /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll @more "$PSScriptRoot\Instalator.cs"
    if ($LASTEXITCODE) { throw 'Nie udało się zbudować instalatora.' }
}

& $dotnet publish "$root\Windows\Zrodla\Zmora.csproj" -c Release -o "$work\Zmora" -v q
if ($LASTEXITCODE) { throw 'Nie udało się zbudować Zmory.' }
Remove-Item "$work\Zmora\*.pdb"
Copy-Item "$root\LICENSE" "$work\Zmora\LICENSE.txt"
Copy-Item "$root\Windows\CZYTAJ.md" "$work\Zmora\CZYTAJ.txt"
Build-Exe "$work\Zmora\Odinstaluj.exe" @()
# What belongs to the program. The rest of its folder is never touched.
$files = @(Get-ChildItem -Recurse -File "$work\Zmora" | ForEach-Object { $_.FullName.Substring("$work\Zmora\".Length) }) + 'pliki.txt'
[IO.File]::WriteAllLines("$work\Zmora\pliki.txt", $files)
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory("$work\Zmora", "$work\zmora.zip", 'Optimal', $false)
Build-Exe "$out\Zmora-instalator.exe" @("/resource:$work\zmora.zip,zmora.zip")
Remove-Item -Recurse -Force $work
Get-Item "$out\Zmora-instalator.exe" | ForEach-Object { '{0}  {1:0} MB' -f $_.FullName, ($_.Length / 1MB) }
