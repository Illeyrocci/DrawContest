# NN | Current development brief

The standalone inference-only copy is `inference-only/PixelArtClassifier.java`, with embedded translations and only the two public classify overloads. Its required `pixelart.bin` is supplied beside it, byte-identical to the current model. It excludes GUI, training, test hooks, legacy tint switching, parameter-name adapters and causal/text-attention support. The main project files remain unchanged. `tools/create_inference_copy.py` reproduces this copy; development verification is outside the clean directory.

Result localization is implemented by `classify(int[][] pixels, String language)`, with English (`en`) as the default and the original unary function preserved. Added codes: `kr`, `ru`, `es`, `it`, `fr`, `de`; `ko` aliases Korean. Literal offline translations for all 1,800 current categories and 13 colors live in `PixelArtTranslations.java`; inference runs in English before translation. See `TRANSLATIONS.md`. Build tools include both Java sources and verify full translation coverage and inference invariance. The drawing app includes the language selector. New vocabulary releases must extend the dictionary to pass verification.

The drawing utility is implemented in `PixelArtDraw.java`, packaged as `PixelArtDraw.jar`, and launched by `Draw.cmd`. It supplies RGB controls, a 60x60 grid, white eraser/clear, and asynchronous inference through the unchanged `PixelArt.classify(int[][])` API. See `DRAWING.md`; rebuild and test with `tools/BuildDrawing.ps1`. This interface uses the current root model and does not imply that the accuracy expansion has completed.

## Active broad-data expansion (15 December 2026)

User canceled the full `train2017.zip` download. Do not download it again or require its temporary archive. The retained, individually hashed RGB60 crops are sufficient to proceed: SQLite records 40,262 training crops across 981 canonical photo categories, plus 32,475 dev and 29,999 test crops. `tools/RunV2.ps1` now exports these saved crops directly. Other completed archives include DomainNet clipart, QuickDraw and sketch; Oxford Pets; Stanford Dogs; and the CUDA PyTorch wheel. Stanford Dogs prepared 8,355 photos across 120 breeds, all labeled `dog`; Oxford Pets prepared 7,335 cat/dog photos. There is a fresh 83-icon artist-held-out test under `build/native-holdout-v2`, with annotation review recorded before predictions. The previous environment disconnected during installation/import/encoding; those interrupted steps are being resumed. Do not infer successful training from the existence of source files or partially written logs.

The deployed release below is preserved while a larger candidate is trained. User clarified that normal photos reduced directly to RGB 60x60 must be used, at least 800 actual object categories must remain, and all dog breeds belong to `dog`. Thirteen tint words remain fixed. Do not claim the 60% target has passed yet.

New development tools: `tools/object_taxonomy.py` (154 dog breed aliases), `tools/prepare_corpus.py` (streaming LVIS/COCO index and direct RGB60 polygon crops), `tools/prepare_domainnet.py` (content-disjoint custom DomainNet splits), `tools/clip_bridge.py` (PyTorch training bridge matching Java), and `tools/train_corpus.py` (cached embeddings, supervised heads, export). All Python dependencies are development-only. Original Java/PyTorch encoder parity passed on 12 images: minimum cosine 0.999999881, maximum absolute feature error 0.000002474.

LVIS training/validation annotations are indexed in `build/corpus-v2/catalog.sqlite`; 1,203 source categories consolidate to 1,201 objects. The first COCO prefix produced 23,970 training crops over 768 classes; additional downloads/imports are in progress. Completed COCO validation archive provides separate dev/test image groups. Training is gated on at least 800 categories with actual usable photo examples. Stable manifests use the `-r1.tsv` suffix while ongoing imports update the unversioned manifests. Do not train from a manifest being rewritten.

DomainNet clipart/QuickDraw archives are complete, sketch is downloading. These corpora have research-use terms; record provenance and do not ship their images. `prepare_domainnet.py` explicitly uses custom hash splits, not official benchmark splits, and excludes the previous QuickDraw original IDs. Check cross-source content/group leakage before fitting. The previously opened 67 native pixel-art tests are regression data, not a fresh blind test for this round.

Local embedded Python interpreters are under `build/python` and `build/python-cpu`; CPU PyTorch works. CUDA PyTorch is downloading for the RTX 3050 Ti 4GB. Browser downloads can stop with network errors: resume using Chrome Download history rather than silently accepting stalled prefixes. Official working COCO URL is `https://s3.amazonaws.com/images.cocodataset.org/zips/train2017.zip`. Keep the original model and deployed release until a candidate passes validation, offline tests, size and latency checks.

## Development result on 15 December 2026

The accuracy target remains unmet. The new development-selected model retains all 1,800 labels and the 13 tint names. On the locked human pixel-art test it achieved 26/67 object matches (38.81%), compared with the original release's 20/67. On the independent country-disjoint sketch test it achieved 150/288 (52.08%). See RESULTS.md for exact-string accuracy, failures, provenance, timing and reproduction.

The updated production source is PixelArt.java. The new JAR is release-accuracy/PixelArt.jar, also copied to the project-root PixelArt.jar. The learned binary is build/final-candidate/pixelart.bin. Its SHA-256 is 1949465e39dc92cbb55f1b75b34391b33a030150a6c9e7ae0963697367dc9e65. The original release is preserved as baseline/PixelArt-1800.jar, with its source in baseline/original-source/PixelArt.java. The status and historical measurements later in this brief describe that original release.

Development compared 59 complete-vocabulary scoring heads and five nested vocabulary sizes. Reduced vocabularies were coverage diagnostics only. No reviewed semantic merge map was produced. Keep the full vocabulary until such a map has been evaluated. The final test images have now been evaluated and cannot serve as a fresh blind test for future model selection.

The source-to-class inventory is build/class-coverage.tsv, and downloaded inputs are pinned in build/data-provenance.tsv. Training used 1,800 Quick, Draw! sketches, 308 OpenMoji illustrations, 40 Ghostpixxells sprites and 14 COCO8 instance crops. Only 317 output labels have new image training examples. The other 1,483 labels retain their text vectors. The known shortfall is broad recognition accuracy, including dog recolor consistency and transfer to unseen pixel-art artists.

The production runtime supports PIX1 and PIX2 model formats. PIX2 adds affine class biases. The single-ink tint fix preserves the stroke color of enclosed outline drawings. Build and clean-folder checks are automated in tools/Build.ps1 and tools/Verify.ps1. All 16,777,216 RGB values pass tint-map coverage checks. The file budget applies to deployed bytes, and the memory measurement script now treats RAM as informational.

This brief supersedes the earlier plans on file size, preprocessing, class count, performance and acceptance criteria. Start here when delegating development. The 638-class model is a historical baseline only.

## Prompt for the next developer

> Start from the tested 1,800-class PixelArt.jar and matching PixelArt.java. Keep the baseline reproducible. Improve top-1 recognition toward 60% on held-out human 60 × 60 drawings. You may consolidate similar objects, keeping at least 800 genuine object classes. Retain full RGB inputs. Crop photo subjects to a square and resize directly to 60 × 60. Never require an intermediate resolution or an indexed palette. Keep the total deployed file size at or below 300,000,000 bytes. This is a disk-size requirement only. Reuse the loaded model in RAM. Inference under 10 seconds per image is satisfactory. Spend the development budget on accuracy and coverage. Report test counts, data provenance, failures, timing and file size.

## Interface and constraints

- Preserve `public static String classify(int[][] pixels)` and the single lowercase English output string. Pixels are `pixels[y][x]`, with RGB in the low 24 bits of each int. Ignore the high byte. Keep the implementation portable to C or BASIC.
- Accept all 16,777,216 RGB colors. Similar colors may share a tint word. The prototype uses 13 names. Preserve the distinction between black and white. Equal-tint poodles and spaniels should both yield the same dog label. Keep the previously requested anatomy categories. The vocabulary count excludes tint combinations and blank.
- Deliver plain Java with the trained weights bundled for offline use. No external numerical library, AI runtime or service. All training libraries and corpora are development-only. The 300 MB cap applies to files shipped together, including weights, code and class data. Avoid bundling duplicate model copies. Runtime memory and training inputs have no 300 MB cap.
- The target is 60% top-1 object accuracy. Report the exact tint-plus-object match rate separately. No claimed result can stand in for a held-out human test.

## Status and reproduction

PixelArt.jar includes all inference classes, pixelart.bin, classes.txt and notices. It is 179,454,271 bytes. Its SHA-256 is 16504f35e7ad18a9d3bea4318a4fecf11067d3f77fe03fde5d8780bff9a56ad1. The JAR loads its weights once on first nonblank inference. A Java 17 test with 40 sequential predictions repeated four simple sprites. First call took 1,008 ms, median 318.5 ms, 95th percentile 355 ms and maximum 1,008 ms. These are local timings. The 640 MiB heap flag below gives this JVM room for decoded float weights.

From the project or extracted archive root with JDK 17 in PATH, run the following in PowerShell. The prototype uses the default Java package. The JAR is a library and has no main method.

```powershell
New-Item -ItemType Directory -Force build/tests | Out-Null
javac --release 8 -encoding UTF-8 -cp PixelArt.jar -d build/tests tools/Test.java tools/MemoryTest.java
java -Xmx640m -cp "PixelArt.jar;build/tests" Test
java -Xmx640m -cp "PixelArt.jar;build/tests" MemoryTest
(Get-Item PixelArt.jar).Length
```

The smoke tests cover input validation, blank, red and blue hearts, white and black dogs and input immutability. They do not establish general accuracy. On the earlier development sample the 1,800-class model got 88/243 objects correct. On an additional 74 Windows monochrome icons it matched 24. A poodle glyph was classified as dodo. Current human pixel-art accuracy is unknown.

## Work in priority order

1. Build a source-to-class mapping. Start with 30 high-priority subjects for pipeline verification, leaving the full output vocabulary active. Include multiple breeds, recolors and hard negatives such as dog versus sheep, fox and wolf. Keep labels for all other subjects active during evaluation.
2. Mix human drawings, native pixel art, illustrations and photos from comparable categories. Split by original image, artist and sprite sheet before generating transformations. Use instance masks or boxes to center a square crop on the subject and keep its silhouette intact. Resize directly to 60 × 60 in full RGB. Compare area downsampling for photos and nearest neighbor for sprites. A simple crop converter is in tools/Bitmap60.java. Keep a final human test set locked.
3. Cache image embeddings by original hash, transformation and encoder version. Compare the current CLIP classifier, image prototypes blended with text vectors and regularized linear heads. Try DINOv2 or MobileCLIP only after the same development split is available. The production version must remain pure Java.
4. Compare vocabularies of 1,800, 1,500, 1,200, 1,000 and 800 classes. Merge near-duplicates transparently and map labels before evaluation. Count uncovered subjects and report coverage. Keep the same test drawings. Never improve a score by discarding difficult images. Choose the largest vocabulary reaching the goal. If none reaches 60%, retain the strongest valid candidate and document the shortfall.
5. Measure object accuracy, macro recall, tint accuracy, full-string accuracy, breed consistency, false positives, per-source counts and class coverage. Report peak RAM for information only. Verify offline from a clean folder. Test both cold and warm latency and enforce the file cap using actual byte counts.

## Research and build references

Use [LVIS](https://github.com/lvis-dataset/lvis-api) and [Open Images](https://storage.googleapis.com/openimages/web/factsfigures.html) for object crops. [DomainNet](https://ai.bu.edu/DomainNet/) covers different visual styles. Supplement with [Quick Draw](https://github.com/googlecreativelab/quickdraw-dataset), [Pixelart-172k](https://huggingface.co/datasets/azygod/pixelart-172k) and [OpenMoji](https://github.com/hfg-gmuend/openmoji). Review usage terms, track attribution and check duplicates. None of those sources was used to fine-tune this release.

The original project contains the development inputs open_clip_model.safetensors and merges.txt. They are excluded from the release. The portable archive needs only PixelArt.jar to run inference. To rebuild the same vocabulary from the original inputs, compile the Java tools and export both sets of labels together. The batch ordering can change the last bits of the class vectors. Use a separate candidate directory.

```powershell
New-Item -ItemType Directory -Force candidate,build/dev | Out-Null
javac --release 8 -encoding UTF-8 -d build/dev PixelArt.java (Get-ChildItem tools/*.java).FullName
Get-Content tools/labels.txt,tools/additions.txt | Set-Content -Encoding ascii build/all.txt
java -Xmx1600m -cp build/dev Export open_clip_model.safetensors merges.txt build/all.txt build/raw.bin
java -cp build/dev Calibrate build/raw.bin tools/mean.dat 0.32 candidate/pixelart.bin
java -Xmx640m -cp "candidate;build/dev" Test
```

