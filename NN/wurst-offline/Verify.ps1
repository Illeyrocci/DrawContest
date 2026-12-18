param([string]$JdkBin, [switch]$ReuseOracle, [switch]$Scalar)
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    $options = @()
    if ($Scalar) { $options += '--scalar' }
    node build.mjs @options
    if ($LASTEXITCODE) { throw 'Desktop build failed' }
    Push-Location .build
    try {
        $log = wurstscript -lua -out ./checked.lua ../PixelArtClassifier.wurst ../Probe.wurst 2>&1
        $log
        if ($LASTEXITCODE -or "$log" -notmatch 'errors: 0' -or (Get-Item checked.lua).Length -lt 100000) {
            throw 'Wurst compilation failed'
        }
    } finally { Pop-Location }
    if (-not $ReuseOracle) {
        if (!$JdkBin) {
            if ($env:JAVA_HOME -and (Test-Path "$env:JAVA_HOME/bin/javac.exe")) {
                $JdkBin = "$env:JAVA_HOME/bin"
            } else {
                $JdkBin = (Get-Item ~/.jdks/jdk17*/bin)[0].FullName
            }
        }
        & "$JdkBin/javac" -encoding UTF-8 -d .build ../inference-only/PixelArtClassifier.java ../tools/Test.java ../PixelArt.java ../PixelArtTranslations.java Oracle.java
        if ($LASTEXITCODE) { throw 'Reference compilation failed' }
        $pngs = 1000144,1000147,1000148 | ForEach-Object { "../build/corpus-v2/images/lvis-train-$_.png" }
        & "$JdkBin/java" -XX:ActiveProcessorCount=6 -cp ".build;../inference-only" Oracle .build/oracle.bin @pngs
        if ($LASTEXITCODE) { throw 'Java reference failed' }
    }
    Add-Type -Path .build/Classifier.cs,Verify.cs -CompilerOptions '/optimize'
    [PixelArtClassifier]::ModelPath = (Resolve-Path ../inference-only/pixelart.bin).Path
    [PixelArtClassifier]::Verify((Resolve-Path .build/oracle.bin).Path)
} finally { Pop-Location }

