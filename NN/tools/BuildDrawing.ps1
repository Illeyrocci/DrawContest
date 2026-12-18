$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$compiler = Get-Command javac.exe -ErrorAction SilentlyContinue
$jdkBin = if ($compiler) { Split-Path -Parent $compiler.Source } else { Join-Path $HOME '.jdks/jdk17.0.21_1/bin' }
Push-Location $root
try {
    New-Item -ItemType Directory -Force build/drawing | Out-Null
    & "$jdkBin/javac.exe" --release 8 -encoding UTF-8 -cp PixelArt.jar -d build/drawing PixelArtDraw.java
    if ($LASTEXITCODE) { throw 'Drawing app compilation failed' }
    & "$jdkBin/jar.exe" --create --file PixelArtDraw.jar --manifest tools/DrawingManifest.mf -C build/drawing .
    if ($LASTEXITCODE) { throw 'Drawing app packaging failed' }
    New-Item -ItemType Directory -Force build/drawing-tests | Out-Null
    & "$jdkBin/javac.exe" --release 8 -encoding UTF-8 -cp 'PixelArt.jar;PixelArtDraw.jar' -d build/drawing-tests tools/Test.java tools/PixelArtDrawTest.java
    if ($LASTEXITCODE) { throw 'Drawing tests compilation failed' }
    & "$jdkBin/java.exe" '-Djava.awt.headless=true' -Xmx1024m -cp 'PixelArtDraw.jar;build/drawing-tests' PixelArtDrawTest
    if ($LASTEXITCODE) { throw 'Drawing app tests failed' }
} finally { Pop-Location }
