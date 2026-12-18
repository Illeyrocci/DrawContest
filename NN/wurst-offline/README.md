# Offline PixelArtClassifier

The implementation and Unicode tables are in `PixelArtClassifier.wurst`. The original file `../inference-only/pixelart.bin` stays in place. Its SHA-256 is `1949465e39dc92cbb55f1b75b34391b33a030150a6c9e7ae0963697367dc9e65`. Keep the notices and license from that directory when redistributing the model.

## Calling from Wurst

Import `PixelArtClassifier` and call `classify(grid)` or `classify(grid, "ru")`. The read-only PixelGrid interface exposes height(), width(y) and pixel(y,x) because Wurst cannot pass a jagged array directly. See `Probe.wurst` for a fixed grid example. Each pixel is a signed int with RGB in the low 24 bits. A missing row should report width -1. Invalid dimensions and unsupported languages raise an error.

English is the default for null, empty and whitespace-only language arguments. Supported codes are en, kr, ko, ru, es, it, fr and de. The winning category and color are selected before localization.

## Desktop execution

Run in 64-bit PowerShell 7 with Node.js installed. From the Draw Contest project root run

```powershell
./NN/wurst-offline/Load.ps1
$pixels = [int[][]]::new(60)
foreach ($y in 0..59) { $pixels[$y] = [int[]]::new(60) }
[PixelArtClassifier]::Classify($pixels)            # blank
$pixels[0][59] = 0xFFFFFF
[PixelArtClassifier]::Classify($pixels, 'en')      # white frog
```

Load once and call repeatedly. The model loads on the first nonblank image. Calls through Classify are serialized to reuse the scratch arrays safely. Start a fresh PowerShell process after editing the source.

The desktop build uses `build.mjs` to translate the imperative subset used here into C# and PowerShell Add-Type to compile it. This is a small source-specific backend. Global array capacity comments supply allocation sizes. Real arrays hold single precision values, f rounds to float32, and scalar color calculations use double precision. The backend vectorizes independent dense output columns with System.Numerics, keeping products and sums separate. Host.cs supplies local binary reads, modified UTF-8, bit reinterpretation, math primitives and the array adapter. There is no Java, network or ML runtime dependency for inference.

The standard Wurst compiler checks the package with Probe.wurst and emits Lua. The desktop host executes the same Wurst source through the separate backend. Generated Lua needs implementations of the native functions and storage for 87,849,216 vision weights. This package does not run inside stock Warcraft III. The Draw Contest map and its build configuration are unchanged.

## Reproduction

From the project root, in a new process with wurstscript on PATH and a JDK 17 installation, run

```powershell
pwsh -NoProfile -File ./NN/wurst-offline/Verify.ps1
```

Use `-JdkBin` to select a JDK bin directory explicitly. The test uses the original Java source, the existing Test.java sprites and three local corpus PNGs. Oracle.java records the input integers, verdicts and raw embedding values. Verify.cs checks every input element after each call and compares every float by its bits. It also checks invalid shapes, invalid language, blank localization and all 1,800 × 13 × 11 category/color/language combinations. The 11 language arguments include ko, padded uppercase KO, empty and null. Use `-ReuseOracle` for an unchanged reference or `-Scalar` to disable SIMD. Generated files live under .build.

The timing measures individual desktop Classify calls, excluding compilation and Java reference generation. The cold nonblank call includes reading and decoding the model. Results depend on the host. See verification.txt for the measured run.
