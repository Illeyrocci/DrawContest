# 60 × 60 pixel-art classifier | Development handoff

## Copy this prompt to the next coding model

> Work in the NN project. Read HANDOFF.md and README.md, then run the existing Java smoke tests. Keep the reference model in baseline/ unchanged. Implement milestones 1 and 2 first. Cache image embeddings before testing any scoring changes. Continue through milestones 3–5 if the data and environment allow. Preserve the single public method, offline inference, broad object vocabulary and the 300,000,000-byte total distribution limit. Use the two local input files for any re-export. Record commands, test splits, actual metrics, remaining failures and artifact size. Never use the final test set for tuning. If a download is blocked, complete independent tests, give the exact missing URL and destination, and distinguish unmeasured quality from measured results.

## Contract

- One public method `public static String classify(int[][] pixels)`. Each of the 60 rows holds 60 packed RGB integers. Read `pixels[y][x] & 0xffffff`. Ignore the high byte and leave the input intact.
- Return one lowercase English label such as `white dog` or `black dog`. The same color of poodle and spaniel should produce the same string. No breed output, confidence scores or top-five list. Keep `ass` and `dick` as requested. Do not treat peach or eggplant as synonyms for anatomy.
- Current conventions to preserve unless changed by the owner include `blank` for a uniform canvas, IllegalArgumentException for malformed arrays, 13 tint names and a forced best match for any nonblank drawing. The current tint rule also applies to scenes. One object per canvas is the primary use case.
- Inference must use only standard Java. No Python process, native library, network call, model server or AI/math dependency. Include weights as an ordinary classpath resource in the same JAR. Count all runtime resources, code and bundled sources against 300 MB. Offline development tools and the original checkpoint are separate.
- The owner has no dataset. Choose and document data sources. The 638 labels in tools/labels.txt are curated candidates. They are not an empirical popularity ranking. Keep one broad dog category and test look-alikes such as cats, wolves and foxes.

## Findings from this workspace

Both local model inputs are present. Their hashes and build instructions are in README.md. A working Java prototype already handles the image transformer, text encoder at export time, foreground color, label scoring and model loading. Reuse it. No Python installation is needed to run the baseline. The test machine has JDK 17 and a 4 GB NVIDIA GPU. Budget training memory accordingly.

The baseline stores 87,849,216 image parameters as bfloat16 plus 638 class vectors of 512 floats. The original text encoder is used only to generate those vectors. The runtime expands the image parameters to float32, so heap usage exceeds the file size. The model file is 177,010,698 bytes. A clean Java run with a 640 MiB heap took about 0.94 s for the first nonblank image and 0.31–0.33 s for subsequent images. These few timings are indicative.

| Local experiment | Object matches out of 243 | Interpretation |
| --- | ---: | --- |
| Three prompts per label | 103 | A white dog was labeled cursor |
| Six prompts, unchanged scores | 97 | More prompts alone failed to help |
| Six prompts, partial removal of the mean icon direction | 117 | Both dog colors and both hearts matched |
| Six prompts, full mean score subtraction | 127 | Both hearts became heart with arrow |

The first three rows used cached full-precision image features. The last row is an exploratory scoring rule, not the shipped version. The 243 examples consist of 239 Windows monochrome glyphs and four sprite variants from two hand-coded shapes. They were used for development. The mean was estimated from the glyphs and the strength was selected using these examples. The result of 117/243 (48.1%) measures object names only on that diagnostic set. It cannot estimate accuracy on real player drawings. The bfloat16 runtime separately passed the four sprite checks, blank canvas and malformed-array tests. A generic side-view dog glyph was still labeled sheep. The dog-face and poodle glyphs were labeled dog in the calibrated diagnostic.

## Research and data choices

| Source | Best use | Limitations and action |
| --- | --- | --- |
| [CLIP ViT-B/32 weights](https://huggingface.co/timm/vit_base_patch32_clip_224.openai) and [configuration](https://huggingface.co/timm/vit_base_patch32_clip_224.openai/blob/main/open_clip_config.json) | Reuse local weights. Image size 224, patch size 32, QuickGELU, 512-dimensional projection | The [original model card](https://github.com/openai/CLIP/blob/main/model-card.md) explains the sensitivity to label choices and calls for task-specific evaluation. The 60 × 60 upsample adds no detail. |
| [Pixelart-172k](https://huggingface.co/datasets/azygod/pixelart-172k) | Closest visual match among the reviewed sources. Start with the 720-item validation split and 192-item val_binding split for unseen color and object pairs. Use the training split for development examples. | The card lists MIT and 172,330 synthetic 32 × 32 RGBA training icons. Its 166 categories are broad groups. Map subjects from text and captions manually or via a reviewed dictionary. Keep unrelated or ambiguous objects out of scored examples and count exclusions. Human drawings remain essential. |
| [Google Quick, Draw!](https://github.com/googlecreativelab/quickdraw-dataset) | Human doodle stress test. Sample overlapping objects from simplified NDJSON by class. Rasterize strokes to 60 × 60 and randomly recolor them. | 345 prompted categories, CC BY 4.0. Keep attribution. The strokes have no reliable natural fill color and balanced prompts do not measure user preference. |
| [OpenMoji](https://github.com/hfg-gmuend/openmoji) | Optional separate icon-style evaluation with 72 × 72 PNGs in black and color. | CC BY-SA 4.0 graphics. Keep attribution and review terms before redistributing any assets. Keep this source out of training if used to evaluate cross-style performance. |
| [Tip-Adapter, ECCV 2022](https://www.ecva.net/papers/eccv_2022/papers_ECCV/html/154_ECCV_2022_paper.php) | Basis for an optional few-shot experiment with a cache of labeled image features. | A new experiment is justified only after a held-out benchmark exists. Compare against the simpler linear head and include cache bytes in the budget. |

No reviewed dataset establishes the most frequent drawings in this particular application. No coverage of the requested anatomy classes was verified. Source or commission original, clearly labeled, non-photographic adult anatomy doodles for those classes, plus confusable negatives. Keep provenance, discard ambiguous labels, and evaluate false positives separately.

## Milestones in priority order

### 1. Reproduce and freeze the reference

1. Run the README commands and save outputs. Keep baseline/pixelart.bin immutable. Work in a fresh candidate directory.
2. Add a batch CLI under tools/, outside the public runtime API. Read a manifest with image path, source, source ID, group ID, expected object, expected color, split and license. Store the top prediction, optional diagnostic scores, time and the 512-dimensional vector.
3. Compare the Java encoder with the same checkpoint in a trusted OpenCLIP implementation if a development environment is available. Feed both the same resized tensor first, then compare preprocessing. Check token IDs, QuickGELU, patch order, projection orientation and bfloat16 effects. A prior bug transposed the token embedding table. Keep the existing tokenizer test.
4. Cache features using the pixel hash, preprocessing version and encoder hash. One thousand float32 vectors take about 2 MB. Reuse the cache for every label-only experiment.

**Exit check** — The smoke tests pass offline, a second run reuses cached features, and the baseline has a reproducible score report.

### 2. Build a small honest benchmark before training

1. Start with a proposed pilot of 30 high-priority classes and at least 10 distinct base drawings per class. Include dog, cat, fox, wolf, heart, car, house, apple, tree, human figure, smiley face, ass and dick. Track missing classes separately. Expand using actual drawing frequencies if representative opt-in samples become available.
2. Define a canonical mapping, such as puppy, poodle and spaniel to dog. Avoid collisions between heart and heart with arrow or car and taxi by documenting how much visible detail warrants a separate class. Keep original annotations alongside the mapping.
3. Split by artist, drawing ID, sprite sheet and near-duplicate group **before** recoloring, scaling or flipping. Respect published validation splits. Keep any final test data untouched. If only synthetic images are available, explicitly leave human accuracy unmeasured.
4. Composite alpha onto known backgrounds before packing RGB. Resize sprites by nearest neighbor, preserve aspect ratio and pad to 60 × 60. Include dark, light and colored backgrounds, matching fill and background with a closed outline, sparse lines, tiny sprites and off-center placement. Keep multicolor or ambiguous cases separate.
5. Record object top-1, macro recall, tint accuracy, full-string accuracy, same-shape recolor consistency, same-tint breed consistency, and requested anatomy false positives on unrelated drawings. Record counts and confusion pairs by source. Avoid scoring multiply recolored copies as independent drawings.

**Exit check** — Produce a versioned manifest, exclusions report, baseline metrics by source, and a short list of the dominant failure modes. No target accuracy was supplied. Propose targets after measuring the pilot.

### 3. Improve scoring first

- Compare three and six prompts, partial centering and a small image-based classifier on exactly the same development split. Tune using only training and development data. Include the fixed smoke cases as regressions.
- Start with per-class means of normalized image features. Blend with text vectors and tune a single mixing weight. Use the text-only vector for classes without samples. If needed, fit a regularized linear classifier and export its weights and biases. Keep the encoder frozen. Compare development macro recall and false positives before selecting a candidate.
- If a few-shot cache helps, cap it. For example, 16 examples × 638 classes × 512 floats × 4 bytes is about 21 MB before labels and indexes. Measure the actual output. Avoid full fine-tuning until the evidence warrants it.
- Address systematic errors with hard negatives, especially dog versus sheep, heart versus heart with arrow, and explicit classes versus foods. Never hard-code particular test bitmaps.

**Exit check** — Keep a candidate only if held-out development scores improve without breaking the contract or masking regressions. Preserve both metrics and failure examples.

### 4. Improve tint independently

The current algorithm flood-fills a common exact border color and discounts one-pixel outlines. It can confuse outlines with filled objects, gradients with foreground and dark backgrounds with dark subjects. Compare it with tolerant border clustering plus edge-connected flood fill and a weighted foreground color histogram. Test one change at a time. Decide how to label an outline whose fill matches the background. A completely invisible object on a uniform canvas is indistinguishable from blank.

**Exit check** — Paired black/white dog examples keep the noun, same-color dog breeds share the noun, and changing only the background does not change the result on clear foreground cases. Report the number of distinct drawings tested.

### 5. Package and verify

- Put the production class in a named Java package for import by applications. Keep one public static method. Load the binary relative to that class. Package a single JAR with classes, model, source, credits and notices. Keep test and export utilities separate.
- Verify offline in a clean directory with only the JAR and a minimal caller. Test null, ragged and oversized arrays, packed signed colors, no input mutation, concurrent calls, determinism, missing or truncated resources and blank input.
- Measure cold start, median and p95 latency after warmup, peak heap and total bytes. Check total distribution size below 300,000,000 bytes. Run the locked final set once and publish aggregate and per-class results with known limitations.

**Return to the owner** — A tested JAR, readable Java source, class list, build and evaluation commands, provenance, measured size, error examples and a concise integration example. If data are missing, describe exactly which classes or drawing styles are still unvalidated.
