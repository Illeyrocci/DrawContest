param(
    [string]$Jar = "release-accuracy/PixelArt.jar",
    [string]$JdkBin = ""
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root
try {
    if (!$JdkBin) {
        $compiler = Get-Command javac.exe -ErrorAction SilentlyContinue
        if ($compiler) {
            $JdkBin = Split-Path -Parent $compiler.Source
        } else {
            $JdkBin = Join-Path $env:USERPROFILE ".jdks/jdk17.0.21_1/bin"
        }
    }
    $artifact = (Resolve-Path -LiteralPath $Jar).Path
    $clean = New-Item -ItemType Directory -Force ("build/offline-" + [Guid]::NewGuid().ToString("N"))
    Copy-Item -LiteralPath $artifact -Destination (Join-Path $clean.FullName "PixelArt.jar")
    & "$JdkBin/javac.exe" --release 8 -encoding UTF-8 -cp $artifact -d $clean.FullName tools/Test.java tools/MemoryTest.java tools/ConcurrencyTest.java tools/TranslationTest.java
    if ($LASTEXITCODE) { throw "Verification compilation failed" }
    Push-Location $clean.FullName
    try {
        & "$JdkBin/java.exe" -Xmx640m -cp "PixelArt.jar;." ConcurrencyTest
        if ($LASTEXITCODE) { throw "Concurrent first use failed" }
        & "$JdkBin/java.exe" -Xmx640m -cp "PixelArt.jar;." Test --tints
        if ($LASTEXITCODE) { throw "Input and tint checks failed" }
        & "$JdkBin/java.exe" -Xmx640m -cp "PixelArt.jar;." TranslationTest
        if ($LASTEXITCODE) { throw "Translation or inference invariance checks failed" }
        & "$JdkBin/java.exe" -Xmx640m -cp "PixelArt.jar;." MemoryTest
        if ($LASTEXITCODE) { throw "Latency or repeated inference check failed" }
    } finally { Pop-Location }
    if ((Get-Item -LiteralPath $artifact).Length -gt 300000000) { throw "JAR exceeds the file limit" }
    Write-Output "Clean offline verification passed in $($clean.FullName)"
} finally { Pop-Location }
