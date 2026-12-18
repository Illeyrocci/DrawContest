# NN offline pixel-art classifier

For an interactive drawing window, double-click `Draw.cmd`. Choose RGB values, draw on the 60×60 grid, then click Inference to call the classifier and display its result. See `DRAWING.md` for controls and rebuilding. Keep `PixelArtDraw.jar` beside `PixelArt.jar`.

The public entry point is `public static String classify(int[][] pixels)`. Supply 60 rows of 60 packed RGB integers, with red in bits 16–23, green in bits 8–15 and blue in bits 0–7. The high byte is ignored. The input array is preserved.

```java
String description = PixelArt.classify(pixels);
String translated = PixelArt.classify(pixels, "ru"); // en is the default; also kr, es, it, fr, de
```

The result is one lowercase English string containing a tint and an object label, such as `white dog`. A uniform canvas returns `blank`. The vocabulary contains 1,800 labels, excluding tint combinations and blank. The 13 tint words are black, white, gray, brown, red, orange, yellow, green, cyan, blue, purple, pink and beige.

The optional language argument translates only the final verdict, after the same English inference. All 1,800 categories and 13 colors have fixed translations in six added languages, embedded in `PixelArtTranslations.java`. Localized output uses a category and labeled color, such as `собака (цвет: белый)`. See `TRANSLATIONS.md` for supported codes and behavior. Source embedding requires both `PixelArt.java` and `PixelArtTranslations.java`; the JAR bundles both.

Use the project-root `PixelArt.jar` or `release-localized/PixelArt.jar` for the current release. It bundles the Java classes, trained weights, vocabulary, translations and attribution notices. The previous English-only artifact is retained in `release-accuracy`. Only the JAR is needed for inference. The model loads once on the first nonblank call and stays in RAM. The runtime uses standard Java 8 APIs and primitive arrays. A JDK 17 runtime is used for the recorded tests. There are no external numerical libraries or network calls.

Read `RESULTS.md` for acceptance status, held-out object accuracy, exact tint-plus-object accuracy, timing, file sizes and limitations. The 60% target applies to held-out human drawings. The smoke sprites establish input and regression behavior.

## Build and verify

From the project root in PowerShell, run the scripts with JDK 17 available. If `javac` is missing from PATH, both scripts recognize this machine's JDK under `$HOME/.jdks/jdk17.0.21_1/bin`. A different location can be supplied with `-JdkBin`.

```powershell
./tools/Build.ps1 -Candidate build/final-candidate -Destination release-accuracy
./tools/Verify.ps1 -Jar release-accuracy/PixelArt.jar
```

The verification script creates a clean directory containing the release JAR and test classes. It checks concurrent first use, malformed input, input immutability, the 13 tint words, black/white distinction, repeated predictions and latency under ten seconds.

## Source and weights

`PixelArt.java` contains all production inference code. The bundled `pixelart.bin` is big-endian. Format PIX1 contains the original calibrated text vectors. Format PIX2 preserves the same bfloat16 image encoder and appends a float32 bias to each float32 class vector. The runtime reads both versions.

The learned scoring head is an affine map from the 512-dimensional image embedding to the active vocabulary. All 1,800 scores participate in every nonblank prediction. The code consists of dense matrix products, layer normalization, attention, QuickGELU, image sampling and scalar score comparisons, so the numerical implementation can be translated to C or BASIC.

The deployed file limit is 300,000,000 bytes in total. The build script counts every file in the release directory. Runtime RAM and development datasets have separate requirements. A heap of `-Xmx640m` gives the tested JVM room for decoded float weights.

## Current reproduction files

`baseline/PixelArt-1800.jar` preserves the original release. Its SHA-256 is `16504f35e7ad18a9d3bea4318a4fecf11067d3f77fe03fde5d8780bff9a56ad1`. Its source is preserved in `baseline/original-source/PixelArt.java`. The original 1,800-class binary remains in `expanded/pixelart.bin`, and the earlier 638-class binary remains in `baseline/pixelart.bin`.

The source-to-class inventory is `build/class-coverage.tsv`. The mapping TSV files in `tools/` identify imported categories and canonical output labels. `QuickDraw60` imports human sketches. `ImageCorpus` imports reviewed native sprites and segmented photo instances. `AccuracyCorpus` checks split leakage and caches the Java image encoder's embeddings by original hash, transform, image hash and encoder identity. `AccuracyHead` compares and exports scoring heads. `ContractTest` checks export parity and all 16,777,216 RGB inputs to the tint mapper.

The final test manifests are kept separate from development selection. Original images, derivatives, artist groups and country groups are checked for split overlap. Country is a grouping proxy for Quick, Draw!, whose public files omit artist IDs. See `TRAINING-NOTICE.md` for source rights and `RESULTS.md` for exact reproduction commands and test limitations.

## Historical 638-class baseline notes

Start with [NEXT.md](NEXT.md) for the current requirements and the 1,800-class PixelArt.jar. The instructions below reproduce the historical 638-class baseline only. This is a working research prototype of an offline classifier. The public call is `String result = PixelArt.classify(pixels);`. It accepts 60 rows of 60 packed 0xRRGGBB values. Use the default package for the prototype caller. The exported checkpoint is already included in baseline/pixelart.bin. Java loads it once on the first nonblank call.

## Run the existing tests

From the NN directory with JDK 17 in PATH, use PowerShell.

```powershell
New-Item -ItemType Directory -Force build | Out-Null
javac --release 8 -encoding UTF-8 -d build PixelArt.java tools/Test.java
java -Xmx640m -cp "build;baseline" Test
```

On this machine, if java points to the old Java runtime, prepend the available compiler for this session.

```powershell
$env:Path = "$HOME\.jdks\jdk17.0.21_1\bin;" + $env:Path
```

On macOS/Linux use a colon between classpath entries. The tests check a blank canvas, malformed arrays and four recolors of two simple sprites. They also check for input mutation. No network access or installation is needed for inference.

## Optional re-export

The two original inputs already exist in the owner's NN folder. They are excluded from the portable handoff archive. Only re-export if changing prompts, labels, precision or the model. Download links for a fresh development environment are [checkpoint](https://huggingface.co/timm/vit_base_patch32_clip_224.openai/resolve/main/open_clip_model.safetensors) and [merges](https://huggingface.co/timm/vit_base_patch32_clip_224.openai/resolve/main/merges.txt).

```powershell
New-Item -ItemType Directory -Force build,candidate | Out-Null
javac --release 8 -encoding UTF-8 -d build PixelArt.java (Get-ChildItem tools/*.java).FullName
java -Xmx1600m -cp build Export open_clip_model.safetensors merges.txt tools/labels.txt build/raw.bin
java -cp build Calibrate build/raw.bin tools/mean.dat 0.32 candidate/pixelart.bin
java -Xmx640m -cp "candidate;build" Test
```

The exporter expects the specific float32 safetensors layout below and lowercase ASCII prompts. Each output label in tools/labels.txt can use an equals sign to supply a more precise prompt phrase. The six prompt embeddings are normalized separately, summed and normalized again. Calibrate subtracts 0.32 × dot(mean, weight) × mean from each class vector, with no change to the image encoder. The mean in tools/mean.dat is a 512-float summary of monochrome glyph features. Binary files are big-endian except the original safetensors file. The classifier contains no shipped glyph images or font file.

## Optional reproduction of exploratory tests

These diagnostic scripts use the Segoe UI Emoji font installed on Windows. Run the compile command above first. The tools write temporary features to build/. Probe uses the original float32 vision tower. Eval uses the class vectors of the model file given on the command line. The 0.0 row means no additional adjustment. The remaining rows explore additional score offsets. Expect some differences across font and Java versions.

```powershell
java -Xmx1200m -cp build Probe
java -Xmx1200m -cp build IconSet
java -Xmx768m -cp build Eval baseline/pixelart.bin
```

Probe and IconSet use tools/icons.txt and four generated sprite cases. The icon set supplies the calibration mean and cannot serve as a blind test. Eval writes the recalculated mean to build/mean.dat. For a clean benchmark use a new split as described in HANDOFF.md.

## Verified SHA-256

| File | SHA-256 |
| --- | --- |
| open_clip_model.safetensors | e6d1bd7789aa45192b3bf90570a789b478bae1b74ebcce7eddd908e83a2b7c31 |
| merges.txt | 9fd691f7c8039210e0fced15865466c65820d09b63988b0174bfe25de299051a |
| baseline/pixelart.bin | ede3cb0fa9c0c37a71566d0133307d79daf28933df42d00705e68fc08e729324 |

See NOTICE.txt and LICENSE-Apache-2.0.txt for model provenance and notices.

