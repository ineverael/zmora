# Builds the program and packs it into one file for another computer: Wydania\Zmora-instalator.exe
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot)
$out = Join-Path $root 'Wydania'
$work = Join-Path $out 'pakowanie'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$dotnet = Join-Path $env:ProgramFiles 'dotnet\dotnet.exe'
if (!(Test-Path "$root\Windows\ffmpeg\LICENSE.txt")) { throw 'Najpierw uruchom Windows\Przygotuj.ps1.' }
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
Copy-Item "$root\Windows\FFMPEG.md" "$work\Zmora\ffmpeg\FFMPEG.txt"
Copy-Item "$PSScriptRoot\ffmpeg-licencje.txt" "$work\Zmora\ffmpeg"
Copy-Item "$root\LICENCJE.md" "$work\Zmora\LICENCJE.txt"
# The licence of every library that is packed. A package without the text names MIT or an address in its description. A reference is a part of another package.
$cache = Join-Path $env:USERPROFILE '.nuget\packages'
$mit = (Get-Content -Raw (Get-ChildItem "$cache\microsoft.netcore.app.runtime.win-x64\*\LICENSE.TXT" | Select-Object -Last 1).FullName) -replace '(?s)^.*?(?=Permission is hereby)'
$deps = Get-Content -Raw "$work\Zmora\Zmora.deps.json" | ConvertFrom-Json
foreach ($p in $deps.libraries.PSObject.Properties.Name) {
    $from = Join-Path $cache ($p -replace '^runtimepack\.').ToLower()
    if (!(Test-Path $from)) { if ($deps.libraries.$p.type -in 'project', 'reference') { continue }; throw "Nie ma paczki $p, więc nie wiadomo, jaką ma licencję." }
    $to = Join-Path "$work\Zmora\Licencje" ($p -replace '^runtimepack\.' -replace '/', ' ')
    New-Item -ItemType Directory -Force $to | Out-Null
    $texts = @(Get-ChildItem -File $from | Where-Object { $_.Name -match 'licen|notice' })
    if ($texts) { $texts | Copy-Item -Destination $to }
    if (!($texts | Where-Object { $_.Name -match 'licen' })) {
        $about = ([xml](Get-Content -Raw -Encoding UTF8 (Get-ChildItem "$from\*.nuspec").FullName)).package.metadata
        if ($about.license.'#text' -eq 'MIT') { $text = "The MIT License (MIT)`r`n`r`n$($about.copyright)`r`n`r`n$mit" }
        elseif (!$about.license -and $about.licenseUrl) { $text = "$($about.copyright)`r`n$($about.licenseUrl)" }
        else { throw "Paczka $p nie ma licencji." }
        [IO.File]::WriteAllText("$to\LICENSE.txt", $text)
    }
}
Build-Exe "$work\Zmora\Odinstaluj.exe" @()
# What belongs to the program. The rest of its folder is never touched.
$files = @(Get-ChildItem -Recurse -File "$work\Zmora" | ForEach-Object { $_.FullName.Substring("$work\Zmora\".Length) }) + 'pliki.txt'
[IO.File]::WriteAllLines("$work\Zmora\pliki.txt", $files)
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory("$work\Zmora", "$work\zmora.zip", 'Optimal', $false)
Build-Exe "$out\Zmora-instalator.exe" @("/resource:$work\zmora.zip,zmora.zip")
Remove-Item -Recurse -Force $work
Get-Item "$out\Zmora-instalator.exe" | ForEach-Object { '{0}  {1:0} MB' -f $_.FullName, ($_.Length / 1MB) }
