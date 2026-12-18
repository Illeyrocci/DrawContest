# Run once per PowerShell 7 process.
$ErrorActionPreference = 'Stop'
if (-not ('PixelArtClassifier' -as [type])) {
    node "$PSScriptRoot/build.mjs"
    if ($LASTEXITCODE) { throw 'Desktop build failed' }
    Add-Type -Path "$PSScriptRoot/.build/Classifier.cs" -CompilerOptions '/optimize'
    [PixelArtClassifier]::ModelPath = (Resolve-Path "$PSScriptRoot/../inference-only/pixelart.bin").Path
}
