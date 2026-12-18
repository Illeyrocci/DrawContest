# NN implementation and evaluation results

Recorded on 15 December 2026 with OpenJDK 17.0.21.1.

The current result-localization release is `release-localized/PixelArt.jar`, also copied to the project root. It is 179,774,824 bytes with SHA-256 `dded191a9f527d4c7c2c079c7ff5e424d3bf92a6bc851cc218e6b5fc591bfaf9`. It adds `classify(pixels, language)` with English as default and fixed Korean, Russian, Spanish, Italian, French and German dictionaries. All 1,800 categories and 13 colors are covered. The weights and class list are byte-identical to the retained model described below; the language is applied after the original English inference. This change does not improve the recorded recognition accuracy.

Clean-folder verification passed all 140,400 category/color/language combinations, Unicode/default/invalid-code checks, real inference invariance across six languages, input preservation, all 13 tint checks and concurrent first use. Local timing was 1,044 ms cold, 354 ms median and 401 ms p95 over 40 calls. The drawing application also passed bitmap/input and real inference checks and now includes a language selector. See `TRANSLATIONS.md` and `build/localization-invariance.json`. The historical artifact hashes and byte counts later in this report describe `release-accuracy`, whose model weights are unchanged in this addition.

**The 60% top-1 object target is unmet.** The retained model achieved 26/67 correct objects on the locked native human pixel-art test, or 38.81%. The original release achieved 20/67, or 29.85%. The updated implementation and trained scoring head are usable offline, with all 1,800 vocabulary labels and all 13 broad tint words active.

The independent human sketch test improved from 48/288 (16.67%) to 150/288 (52.08%). These sketches were rendered directly at 60 by 60. They provide a separate drawing-domain result. The 67 native pixel-art images supply the application-domain measurement.

## Locked test results

| Test and metric | Original release | Retained model |
| --- | ---: | ---: |
| Native human pixel-art object top-1 | 20/67, 29.85% | 26/67, 38.81% |
| Native pixel-art macro object recall, 42 subjects | 28.37% | 31.75% |
| Native pixel-art tint, where annotated | 40/56, 71.43% | 40/56, 71.43% |
| Native pixel-art exact tint-plus-object match | 14/56, 25.00% | 19/56, 33.93% |
| Human sketch object top-1, 36 subjects | 48/288, 16.67% | 150/288, 52.08% |
| Human sketch macro object recall | 16.67% | 52.08% |
| Human sketch tint | 99/288, 34.38% | 288/288, 100.00% |
| Human sketch exact tint-plus-object match | 8/288, 2.78% | 150/288, 52.08% |

All 1,800 labels competed during both tests. One native test subject, takeout box, is absent from the vocabulary and counts as an object failure. Native object-label coverage is 66/67 images and 41/42 subjects. Sketch label coverage is 288/288 images and 36/36 subjects. Eleven multicolor native sprites have unknown reference tint and remain in the object denominator. Tint and exact-string denominators include the 56 images with a manually assigned tint.

| Native pixel-art source | Images | Original object matches | Retained object matches |
| --- | ---: | ---: | ---: |
| reodesuxz, Pixel Farm Animals | 49 | 15/49 | 23/49 |
| Kenney, Pixel Platformer Food Expansion | 14 | 4/14 | 2/14 |
| Airos, 32px Food Items | 4 | 1/4 | 1/4 |

The Kenney subset regressed. The three farm dog variants improved from zero correct objects to two correct objects. The black dog still becomes tiger. Recolor and breed invariance are incomplete, and poodles versus spaniels have no adequate held-out breed benchmark in this run.

Frequent candidate false positives on native sprites include duck (7), candy (4), cow (3) and sheep (3). Goat becomes sheep or cow. The gray cat becomes zebra. A white horse becomes cow. The sketch test frequently produces frog (23), mushroom (10), whale (10), cat (9) and spider (9) on unrelated subjects. Incorrect anatomy outputs were zero on both retained-model tests. The original sketch model produced three incorrect anatomy outputs, including one explicit anatomy output.

Per-image predictions and per-class counts are preserved in build/human-final/candidate-test.tsv and build/human-final/candidate-test-classes.tsv for native pixel art, and build/final-candidate/candidate-test.tsv and build/final-candidate/candidate-test-classes.tsv for sketches. Matching baseline files are in the same directories.

## Training, selection and coverage

The deployed CLIP ViT-B/32 image encoder is frozen. The trained head is an affine function of its 512-dimensional normalized embedding. A regularized shared-covariance discriminant adjustment is blended into the original text vectors. The selected configuration has strength 2.0 and offset -0.03. The encoder bytes are identical to expanded/pixelart.bin.

Development compared 59 complete-vocabulary configurations, including the baseline, mean-centering, image prototypes, regularized linear directions, discriminant heads and separate broad/sketch blends. Thirty-seven configurations passed the four established heart/dog regression constraints. Each configuration also ran with 1,800, 1,500, 1,200, 1,000 and 800 nested labels, for 295 diagnostic comparisons. The smaller sets omit labels by inherited vocabulary order while protecting the listed anatomy labels. They lack reviewed semantic merge maps and were ineligible for deployment.

Selection used the mean of per-source object accuracy over 540 country-disjoint Quick, Draw! development sketches and 12 native Detective Items sprites from a separate artist. This equal source weighting prevents the larger sketch sample from dominating selection. The selected head scored 284/552 overall (51.45%), comprising 283/540 sketches and 1/12 Detective Items. Its mean per-source accuracy was 30.37%. The development set contains 48 subjects, including one uncovered net. No candidate satisfied the 60% goal under this selection rule.

The model and its settings were fixed before the two final test runs. Final test drawings did not enter training or head selection. The tests have now been opened, so subsequent development requires a fresh final test for a new blind accuracy claim.

| Source | Training images | Development images | Final test images |
| --- | ---: | ---: | ---: |
| Quick, Draw! human sketches | 1,800 | 540 | 288 |
| OpenMoji 16.0.0 illustrations | 308 | 0 | 0 |
| Ghostpixxells native pixel-food sprites | 40 | 0 | 0 |
| COCO8 segmented photo instances | 14 | 0 | 0 |
| Detective Items native pixel art | 0 | 12 | 0 |
| Farm Animals, Kenney and Airos native pixel art | 0 | 0 | 67 |

There are image training examples for 317 of the 1,800 labels. The other 1,483 labels retain their text-only vectors. Broad 800-class accuracy remains unverified. The final native test covers three artists and 42 subject labels, with correlated recolors and repeated animal silhouettes. It is too narrow to establish accuracy across the entire vocabulary or arbitrary player drawings.

Quick, Draw! sampling uses the first 4,096 records of each downloaded category, ordered with a fixed mixing function over submission IDs. Both recognized and unrecognized submissions are eligible. Sixty training, fifteen development and eight test drawings are selected per pilot class. Six control categories have development and test examples only in this source. Those categories can have training examples in other sources.

Country groups are disjoint between Quick, Draw! splits. The public files omit artist IDs, so country grouping supplies a proxy and cannot prove artist independence. Native source artists and all their recolors stay in one split. The manifest checker rejects overlap in original hashes, rendered image hashes and group IDs across splits. Empty vector drawings are excluded during import. Photo crops exclude boxes below 24 pixels on either dimension or visible instance area below 1.5% of the source image. The final native test includes every sprite listed in its pre-evaluation mapping files.

Human vectors are rasterized directly at 60 by 60. Native sprites are cropped to their visible alpha bounds and resized directly using nearest neighbor. Photos use polygon masks, aspect-preserving square padding, full RGB and direct area reduction to 60 by 60. The classifier's internal transformer sampling remains part of the encoder. There is no caller-side intermediate-resolution or indexed-palette requirement.

The 30-class pilot includes dog, cat, sheep, horse, cow, rabbit, pig, bear, lion, tiger, elephant, giraffe, zebra, bird, owl, duck, fish, shark, whale, frog, butterfly, spider, apple, banana, mushroom, tree, house, car, bicycle and airplane. Fox and wolf illustrations provide additional competition. The coverage inventory is build/class-coverage.tsv. Source URLs, usage rights, byte counts and input SHA-256 values are in build/data-provenance.tsv. Attribution and usage details are in TRAINING-NOTICE.md.

## Implementation and runtime verification

The public method remains public static String classify(int[][] pixels). It accepts all packed RGB colors, ignores the high byte and returns one lowercase English tint-plus-object string. The input array is preserved. Black and white remain distinct. The 13 tint words are black, white, gray, brown, red, orange, yellow, green, cyan, blue, purple, pink and beige.

The tint fix detects a drawing made with one ink color against a uniform canvas. It prevents enclosed background regions from outvoting the stroke. Multicolor tint logic retains the previous thresholds. Model format PIX2 adds float32 class biases and preserves the original vision payload. PIX1 remains supported.

Passed checks include malformed and null inputs, blank, four existing colored heart/dog sprites, input immutability, high-byte masking, all 13 tint names on enclosed outlines, an exhaustive sweep of 16,777,216 RGB values through the tint mapper, anatomy-label retention, encoder byte identity, cross-split leakage rejection and twelve exported-head prediction parity checks.

The new JAR also passed concurrent first use and repeated predictions in a clean folder containing only the JAR and test classes. Its runtime uses standard Java APIs, primitive arrays and no numerical dependency, AI runtime, service or network call. The loaded model is reused. The underlying numerical loops and affine head are portable to C or BASIC.

| Clean-folder latency over 40 sequential calls | Measured result |
| --- | ---: |
| First nonblank call | 1,009 ms |
| Median | 328.0 ms |
| 95th percentile | 468 ms |
| Maximum | 1,009 ms |

A separate monitored process reached a peak working set of 631,603,200 bytes and maximum sampled private allocation of 792,190,976 bytes. Its first call took 971 ms, median 326 ms and maximum 971 ms. RAM is informational. The 300,000,000-byte requirement applies to deployed files.

## Deployed files and hashes

The release directory is release-accuracy. PixelArt.jar is 179,465,394 bytes. PixelArt.java, README.md and this report accompany it. The complete release directory totals 179500773 bytes, below the 300,000,000-byte cap. Weights, class data and notices are inside the JAR, with one model copy in the release directory. The project-root PixelArt.jar is the same release.

| Artifact | SHA-256 |
| --- | --- |
| New PixelArt.jar | 889320a191582a81fdeee3f2625ed531ba7707ca83eeb24852f312340f77430e |
| New PixelArt.java | 1c0217e1a4de7754615b7bd8fae2b73189013e36be3028fdb303234af4ac5656 |
| New pixelart.bin, 179,410,659 bytes | 1949465e39dc92cbb55f1b75b34391b33a030150a6c9e7ae0963697367dc9e65 |
| Original JAR, preserved in baseline/PixelArt-1800.jar | 16504f35e7ad18a9d3bea4318a4fecf11067d3f77fe03fde5d8780bff9a56ad1 |
| Training manifest, build/quickdraw-large/mixed-train.tsv | 94a2d27af5560f163cce4656fa8fcf90372e1d77423d13768b838e4a73beb486 |
| Development manifest, build/quickdraw-large/mixed-dev.tsv | 371ab703678a59e694217dc8bcd0620145ae21016348e9d31cc9c3d28b6b4cd0 |
| Locked sketch test manifest | 9f1e0fe07514d5a98ae80eb303ba8afddf4c281b941429004f72dfb9eb9a5933 |
| Locked human pixel-art test manifest | 84aaff7846476c8a2eb6bedd44217435ce7dc55ee845a1bfa52df743ebec5e84 |

## Reproduce from the retained local inputs

Use PowerShell from the NN directory with JDK 17. The raw data files are in the user's Downloads directory, and extracted artist packs are in build/corpora. The mapping files in tools identify all imported objects. Recreating an import requires the same input hashes in build/data-provenance.tsv.

```powershell
$jdk = Join-Path $HOME ".jdks/jdk17.0.21_1/bin"
New-Item -ItemType Directory -Force build/accuracy-tools | Out-Null
& "$jdk/javac.exe" --release 8 -encoding UTF-8 -d build/accuracy-tools PixelArt.java (Get-ChildItem tools/*.java).FullName
& "$jdk/java.exe" -Xmx640m -cp build/accuracy-tools AccuracyHead fit expanded/pixelart.bin build/quickdraw-cache build/quickdraw-large/mixed-train.tsv build/quickdraw-large/mixed-dev.tsv build/reproduced-candidate
& "$jdk/java.exe" -Xmx640m -cp build/accuracy-tools ContractTest expanded/pixelart.bin build/reproduced-candidate/pixelart.bin build/quickdraw-large/mixed-train.tsv
./tools/Build.ps1 -Candidate build/reproduced-candidate -Destination release-reproduced
./tools/Verify.ps1 -Jar release-reproduced/PixelArt.jar
```

Evaluation commands reproduce the already-opened final measurements. Each candidate directory must contain its fixed pixelart.bin before evaluation. AccuracyHead test writes baseline-test.tsv and candidate-test.tsv in that directory.

```powershell
& "$jdk/java.exe" -Xmx640m -cp build/accuracy-tools AccuracyHead test expanded/pixelart.bin build/quickdraw-cache build/quickdraw-large/mixed-train.tsv build/quickdraw-large/test.tsv build/reproduced-candidate
& "$jdk/java.exe" -Xmx640m -cp build/accuracy-tools AccuracyHead test expanded/pixelart.bin build/quickdraw-cache build/quickdraw-large/mixed-train.tsv build/quickdraw-large/human-pixelart-test.tsv build/reproduced-candidate
```

The two evaluation commands reuse output filenames. Copy the first test's outputs or use separate candidate directories when retaining both result tables. build/heldout-sketch.log, build/heldout-pixelart.log, build/final-fit.log, build/contracts.log, build/offline-verification.log and build/peak-memory.log preserve this run's complete numerical outputs.
