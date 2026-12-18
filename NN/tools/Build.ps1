param(
    [string]$Candidate = "candidate",
    [string]$Destination = "release-accuracy",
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
        } elseif ($env:JAVA_HOME -and (Test-Path -LiteralPath "$env:JAVA_HOME/bin/javac.exe")) {
            $JdkBin = Join-Path $env:JAVA_HOME "bin"
        } else {
            $localJdk = Join-Path $env:USERPROFILE ".jdks/jdk17.0.21_1/bin"
            if (Test-Path -LiteralPath "$localJdk/javac.exe") { $JdkBin = $localJdk }
        }
    }
    if (!$JdkBin) { throw "Set -JdkBin to a JDK 17 bin directory" }
    $candidatePath = (Resolve-Path -LiteralPath $Candidate).Path
    foreach ($file in @("pixelart.bin", "classes.txt")) {
        if (!(Test-Path -LiteralPath (Join-Path $candidatePath $file))) { throw "Missing candidate $file" }
    }
    $labels = @(Get-Content -LiteralPath (Join-Path $candidatePath "classes.txt"))
    if ($labels.Count -lt 800 -or @($labels | Select-Object -Unique).Count -ne $labels.Count) {
        throw "Expected at least 800 distinct labels"
    }
    $release = New-Item -ItemType Directory -Force $Destination
    $compiled = New-Item -ItemType Directory -Force ("build/package-" + [Guid]::NewGuid().ToString("N"))
    & "$JdkBin/javac.exe" --release 8 -encoding UTF-8 -d $compiled.FullName PixelArt.java PixelArtTranslations.java
    if ($LASTEXITCODE) { throw "Runtime compilation failed" }
    $temporaryJar = Join-Path $release.FullName ("package-" + [Guid]::NewGuid().ToString("N") + ".jar")
    $jarArgs = @("--create", "--file", $temporaryJar, "--no-compress",
        "-C", $compiled.FullName, ".", "-C", $candidatePath, "pixelart.bin",
        "-C", $candidatePath, "classes.txt", "-C", $root, "NOTICE.txt",
        "-C", $root, "LICENSE-Apache-2.0.txt", "-C", $root, "TRAINING-NOTICE.md")
    & "$JdkBin/jar.exe" @jarArgs
    if ($LASTEXITCODE) { throw "JAR packaging failed" }
    Move-Item -LiteralPath $temporaryJar -Destination (Join-Path $release.FullName "PixelArt.jar") -Force
    Copy-Item -LiteralPath PixelArt.java -Destination $release.FullName -Force
    Copy-Item -LiteralPath PixelArtTranslations.java -Destination $release.FullName -Force
    foreach ($optional in @("RESULTS.md", "README.md", "TRANSLATIONS.md")) {
        if (Test-Path -LiteralPath $optional) { Copy-Item -LiteralPath $optional -Destination $release.FullName -Force }
    }
    [long]$bytes = (Get-ChildItem -LiteralPath $release.FullName -Recurse -File |
        Measure-Object -Property Length -Sum).Sum
    if ($bytes -gt 300000000) { throw "Deployed files total $bytes bytes, above 300,000,000" }
    Write-Output "Deployed files total $bytes bytes"
    Get-FileHash -LiteralPath (Join-Path $release.FullName "PixelArt.jar") -Algorithm SHA256
} finally {
    Pop-Location
}
