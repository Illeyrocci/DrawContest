# Windows PowerShell or PowerShell 7, Node, JDK 17 and the installed Wurst/Grill toolchain.
param([string]$JdkBin, [switch]$PhotosOnly)
$ErrorActionPreference='Stop'
$previousOptions=$env:JAVA_TOOL_OPTIONS
Push-Location "$PSScriptRoot/../.."
try {
    if ($PhotosOnly) {
        # Reuse the last full build only for changes to the photo collection.
        if (!(Test-Path '_build/classifier-base.w3x') -or !(Test-Path '_build/Pack.class')) {
            throw 'Build the map once before refreshing its photo templates.'
        }
        if ((Get-Item NN/warcraft/Pack.java).LastWriteTimeUtc -gt (Get-Item _build/Pack.class).LastWriteTimeUtc) {
            if (!$JdkBin) { $JdkBin = (Get-Item ~/.jdks/jdk17*/bin)[0].FullName }
            & "$JdkBin/javac" -d _build NN/warcraft/Pack.java
            if ($LASTEXITCODE) { throw 'Pack compilation failed' }
        }
        & NN/build/python-gpu/python.exe NN/warcraft/MapArt.py
        if ($LASTEXITCODE) { throw 'Map art preparation failed' }
        & "$HOME/.wurst/wurst-runtime/bin/java.exe" -Xmx4g -cp "_build;$HOME/.wurst/wurst-compiler/wurstscript.jar" Pack
        if ($LASTEXITCODE) { throw 'Photo packaging failed' }
        return
    }
    & NN/build/python-gpu/python.exe NN/fast/generate.py
    if ($LASTEXITCODE) { throw 'Wurst generation failed' }
    node NN/fast/embed.mjs
    if ($LASTEXITCODE) { throw "CNN embedding failed" }
    & NN/build/python-gpu/python.exe NN/warcraft/PaletteAssets.py
    if ($LASTEXITCODE) { throw 'Palette asset generation failed' }
    & NN/build/python-gpu/python.exe NN/warcraft/RaceInstructions.py
    if ($LASTEXITCODE) { throw 'Race instruction texture generation failed' }
    if (!$JdkBin) {
        if ($env:JAVA_HOME -and (Test-Path "$env:JAVA_HOME/bin/javac.exe")) {
            $JdkBin = "$env:JAVA_HOME/bin"
        } else {
            $JdkBin = (Get-Item ~/.jdks/jdk17*/bin)[0].FullName
        }
    }
    $jar="$HOME/.wurst/wurst-compiler/wurstscript.jar"
    & "$JdkBin/javac" -d _build NN/warcraft/Pack.java
    if ($LASTEXITCODE) { throw 'Pack compilation failed' }
    $homeDir = "$PWD\_build\compiler-home"
    New-Item -ItemType Directory -Force "$homeDir/.wurst/wurst-compiler","$homeDir/.wurst/logs" | Out-Null
    Copy-Item "$HOME/.wurst/wurst-compiler/*.*" "$homeDir/.wurst/wurst-compiler/"
    $env:JAVA_TOOL_OPTIONS = "-Duser.home=`"$homeDir`""
    # Use a fresh MPQ cache and omit the synchronous Wurst stack trace
    # instrumentation so the task can safely yield between timer ticks.
    $root = $PWD.Path
    $tmp = New-Item -ItemType Directory (Join-Path $env:TEMP ([guid]::NewGuid().ToString()))
    Copy-Item -Path wurst,imports,drawcontest.w3m,wurst.build,wurst_run.args -Destination $tmp -Recurse
    New-Item -ItemType Directory "$tmp/_build" | Out-Null
    Copy-Item -Path _build/dependencies,_build/common.j,_build/blizzard.j -Destination "$tmp/_build" -Recurse
    (Get-Content "$tmp/wurst_run.args") | Where-Object { $_ -notmatch '^[-+]stacktraces|^\+opt$|^\+inline$|^\+localOptimizations$' } | Set-Content "$tmp/wurst_run.args"
    Push-Location $tmp
    try {
        # The JVM prints JAVA_TOOL_OPTIONS to stderr. Windows PowerShell 5.1
        # turns that banner into a terminating error under ErrorAction Stop,
        # so Grill runs through cmd and the banner stays in the build log.
        $log = "$root/_build/inference-build.log"
        cmd.exe /c "grill build drawcontest.w3m --quiet > `"$log`" 2>&1"
        Get-Content $log -Tail 10
        $maps = @(Get-ChildItem _build -File -Filter 'Draw Contest.w3x')
        if ($maps.Count -ne 1) { throw 'Missing or ambiguous Grill output' }
        Copy-Item $maps[0].FullName "$root/_build/classifier-base.w3x"
    } finally { Pop-Location }
    # Packaging does not need the compiler home, and its JVM would reprint the banner.
    $env:JAVA_TOOL_OPTIONS = $previousOptions
    & NN/build/python-gpu/python.exe NN/warcraft/MapArt.py
    if ($LASTEXITCODE) { throw 'Map art preparation failed' }
    & "$HOME/.wurst/wurst-runtime/bin/java.exe" -Xmx4g -cp "_build;$jar" Pack
    if ($LASTEXITCODE) { throw 'MPQ packaging failed' }
} finally {
    $env:JAVA_TOOL_OPTIONS=$previousOptions
    Pop-Location
}



