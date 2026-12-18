param([int]$FineTuneEpochs = 3)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root
try {
    $cpuPython = Join-Path $root 'build/python-cpu/python.exe'
    $dataPython = Join-Path $root 'build/python/python.exe'
    $gpuPython = Join-Path $root 'build/python-gpu/python.exe'
    $deadline = (Get-Date).AddHours(4)
    function Wait-Artifact([string]$Path) {
        while (-not (Test-Path -LiteralPath $Path)) {
            if ((Get-Date) -gt $deadline) { throw "Timed out waiting for $Path" }
            Start-Sleep -Seconds 5
        }
    }
    function Run-Step([string]$Name, [string]$Python, [string[]]$Arguments) {
        Write-Output "Starting $Name"
        & $Python @Arguments *> "build/v2-$Name.log"
        if ($LASTEXITCODE -ne 0) {
            Get-Content "build/v2-$Name.log" -Tail 30
            throw "$Name failed"
        }
        Get-Content "build/v2-$Name.log" -Tail 3
    }
    # Importers write provenance only after all manifests are complete.
    foreach ($artifact in @('build/domainnet-v2/quickdraw-provenance.json',
            'build/domainnet-v2/sketch-provenance.json', 'build/pets-v2/provenance.json',
            'build/dogs-v2/provenance.json', 'build/features-v2/lvis-train-r1/metadata.json')) {
        Wait-Artifact $artifact
    }
    Wait-Artifact 'build/gpu-check.log'
    if ((Get-Content 'build/gpu-check.log' -Raw) -notmatch 'True') {
        throw 'CUDA device check failed; inspect build/gpu-check.log'
    }
    Run-Step 'cuda-parity' $gpuPython @('tools/train_corpus.py','parity','--device','cuda','--threads','4')
    # The full training-photo archive was canceled by the user. Reuse only the
    # independently saved, hash-tracked crops already indexed in the catalog.
    Run-Step 'photo-export-saved-crops' $dataPython @('tools/prepare_corpus.py','export')
    foreach ($split in @('train','dev','test')) {
        Copy-Item -LiteralPath "build/corpus-v2/lvis-$split.tsv" -Destination "build/corpus-v2/lvis-$split-r3.tsv" -Force
    }
    Run-Step 'catalog' $dataPython @('tools/refresh_catalog.py')
    Run-Step 'text' $gpuPython @('tools/train_corpus.py','text','--device','cuda','--threads','4',
            '--previous-text','build/corpus-v2/text-vectors-r2.npz','--output','build/corpus-v2/text-vectors-r3.npz')
    $manifests = @()
    foreach ($split in @('train','dev','test')) {
        $manifests += "build/corpus-v2/lvis-$split-r3.tsv"
        foreach ($domain in @('clipart','quickdraw','sketch')) {
            $manifests += "build/domainnet-v2/$domain-$split.tsv"
        }
        $manifests += "build/pets-v2/pets-$split.tsv"
        $manifests += "build/dogs-v2/dogs-$split.tsv"
    }
    $manifests += @('build/quickdraw-large/openmoji.tsv','build/quickdraw-large/ghost.tsv',
        'build/quickdraw-large/detective-dev.tsv','build/regressions-v2/train.tsv',
        'build/native-holdout-v2/native-test.tsv','build/quickdraw-large/human-pixelart-test.tsv',
        'build/quickdraw-large/test.tsv')
    Run-Step 'audit' $dataPython (@('tools/audit_corpus.py') + $manifests)
    foreach ($split in @('train','dev')) {
        Run-Step "embed-$split" $gpuPython @('tools/train_corpus.py','embed','--device','cuda',
            '--threads','4','--batch-size','64','--workers','2',
            '--manifest',"build/audited-v2/$split.tsv",'--output',"build/features-v2/audited-$split")
    }
    foreach ($vocabulary in @('full','trained')) {
        Run-Step "head-$vocabulary" $gpuPython @('tools/train_corpus.py','fit','--device','cuda',
            '--threads','4','--batch-size','512','--epochs','20','--vocabulary',$vocabulary,
            '--initial','build/corpus-v2/text-vectors-r3.npz',
            '--train','build/features-v2/audited-train','--dev','build/features-v2/audited-dev',
            '--output',"build/v2-head-$vocabulary")
    }
    $fullScore = (Get-Content 'build/v2-head-full/selected-dev.json' -Raw | ConvertFrom-Json).source_mean
    $trainedScore = (Get-Content 'build/v2-head-trained/selected-dev.json' -Raw | ConvertFrom-Json).source_mean
    $linear = if ($trainedScore -gt $fullScore) { 'build/v2-head-trained' } else { 'build/v2-head-full' }
    $selected = $linear
    $linearScore = [Math]::Max($fullScore,$trainedScore)
    if ($FineTuneEpochs -gt 0) {
        Run-Step 'finetune' $gpuPython @('tools/finetune_corpus.py','--head',"$linear/head.pt",'--epochs',"$FineTuneEpochs",
            '--train','build/audited-v2/train.tsv','--dev','build/audited-v2/dev.tsv','--output','build/v2-finetuned')
        Run-Step 'embed-finetuned-dev' $gpuPython @('tools/train_corpus.py','embed','--device','cuda','--threads','4',
            '--batch-size','64','--workers','2','--model','build/v2-finetuned/pixelart.bin',
            '--manifest','build/audited-v2/dev.tsv','--output','build/features-v2/finetuned-dev')
        Run-Step 'evaluate-finetuned-dev' $gpuPython @('tools/train_corpus.py','evaluate','--device','cuda',
            '--model','build/v2-finetuned/pixelart.bin','--features','build/features-v2/finetuned-dev',
            '--evaluation-split','dev','--output','build/v2-finetuned/exported-dev.json')
        $fineScore = (Get-Content 'build/v2-finetuned/exported-dev.json' -Raw | ConvertFrom-Json).source_mean
        if ($fineScore -gt $linearScore) { $selected = 'build/v2-finetuned' }
    }
    $selection = @{selected=$selected; linear=$linear; full_source_mean=$fullScore;
        trained_source_mean=$trainedScore; fine_tuned_source_mean=$fineScore;
        policy='Highest development mean across sources; fresh native test not used for selection'}
    $selection | ConvertTo-Json | Set-Content -Encoding utf8 build/v2-selection.json
    Run-Step 'embed-final-test' $gpuPython @('tools/train_corpus.py','embed','--device','cuda','--threads','4',
        '--batch-size','64','--workers','2','--model',"$selected/pixelart.bin",'--manifest','build/audited-v2/test.tsv',
        '--output','build/features-v2/final-test')
    Run-Step 'test-all' $gpuPython @('tools/train_corpus.py','evaluate','--device','cuda','--model',"$selected/pixelart.bin",
        '--features','build/features-v2/final-test','--output','build/v2-test-all.json')
    Run-Step 'test-native-fresh' $gpuPython @('tools/train_corpus.py','evaluate','--device','cuda','--model',"$selected/pixelart.bin",
        '--features','build/features-v2/final-test','--sources','telex-icons','--output','build/v2-test-native-fresh.json')
    & "$PSScriptRoot/Build.ps1" -Candidate $selected -Destination build/release-v2-preview *> build/v2-package.log
    if ($LASTEXITCODE -ne 0) { throw 'Java packaging failed' }
    & "$PSScriptRoot/Verify.ps1" -Jar build/release-v2-preview/PixelArt.jar *> build/v2-verify.log
    if ($LASTEXITCODE -ne 0) { throw 'Clean-folder Java verification failed' }
    Write-Output 'Training, held-out evaluation and offline verification completed. Review metrics before replacing root release.'
} finally {
    Pop-Location
}
