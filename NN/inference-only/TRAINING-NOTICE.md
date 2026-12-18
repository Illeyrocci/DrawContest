# Development data and attribution

The Java image encoder starts from the pretrained OpenAI CLIP ViT-B/32 distribution identified in NOTICE.txt. Development compares a frozen encoder with supervised fine-tuning of its final vision blocks. RESULTS.md identifies the selected release and its measurements. Scoring heads and, when selected, vision weights include learned contributions from the development sources listed here. Source images and training libraries are excluded from the deployed JAR.

The broad-data expansion uses LVIS instance annotations on retained COCO 2017 photos. Subjects are masked or boxed, padded to squares and reduced directly to full-RGB 60 by 60 bitmaps. Original photo ownership remains with each image's owner; dataset annotation rights do not replace photo rights. The canceled full train2017 archive is not required: retained crops have original-photo hashes, image groups and manifests. LVIS train and validation image IDs are separated before transformations; validation is divided deterministically into development and test groups.

https://www.lvisdataset.org/

https://github.com/lvis-dataset/lvis-api

https://cocodataset.org/#termsofuse

DomainNet, by Xingchao Peng, Qinxun Bai, Xide Xia, Zijun Huang, Kate Saenko and Bo Wang (ICCV 2019), supplies clipart, QuickDraw and sketch examples. The official source describes the collection as non-commercial research/educational material under its fair-use notice; it is not an unrestricted image collection. No source images are shipped. This project uses explicitly custom original-content-hash splits, not the published DomainNet benchmark splits. Previously used QuickDraw original IDs are excluded, and rendered RGB duplicates are audited across sources and splits. A completed download prefix may be used only with complete CRC-checked members and a pinned prefix digest; its coverage is recorded instead of claiming the whole archive was consumed.

https://ai.bu.edu/DomainNet/

The Oxford-IIIT Pet Dataset, by O. M. Parkhi, A. Vedaldi, A. Zisserman and C. V. Jawahar, supplies breed-annotated cat/dog photos and foreground trimaps under CC BY-SA 4.0, as stated on the official dataset page. All breeds are consolidated into the two object categories cat and dog. The official test split is retained; a content-hash subset of trainval forms development. Source-image ownership remains with the original owners.

https://www.robots.ox.ac.uk/~vgg/data/pets/

Stanford Dogs, by Aditya Khosla, Nityananda Jayadevaprakash, Bangpeng Yao and Li Fei-Fei, supplies ImageNet-derived images and bounding boxes across 120 breed groups for research. All 120 groups are labeled dog, including poodles, spaniels and bulldogs; they do not count as 120 output categories. Custom content-hash train/development/test splits and breed coverage are recorded. Source images are not redistributed.

https://vision.stanford.edu/aditya86/ImageNetDogs/

Google, Inc. and Quick, Draw! contributors supplied the human vector sketches under Creative Commons Attribution 4.0. The historical vector importer renders simplified files directly at 60 by 60 pixels and selects deterministic country-disjoint subsets. Both recognized and unrecognized submissions are eligible. The expanded DomainNet QuickDraw images do not carry country metadata, so the expanded model's sketch scores must not be described as country-disjoint. They are audited for original-image and rendered-content overlap instead.

https://github.com/googlecreativelab/quickdraw-dataset

https://creativecommons.org/licenses/by/4.0/

OpenMoji is a project of HfG Schwäbisch Gmünd by Benedikt Groß, Daniel Utz, students and external contributors. Development illustrations use OpenMoji 16.0.0 under Creative Commons Attribution-ShareAlike 4.0. The images were cropped, composited against white and resized directly to 60 by 60. Learned head contributions from these illustrations are made available under that same license. The model exporter and mapping files provide the reproducible transformation and training process.

https://github.com/hfg-gmuend/openmoji/releases/tag/16.0.0

https://creativecommons.org/licenses/by-sa/4.0/

Ghostpixxells supplied the hand-drawn Free Pixel Foods pack under CC0. Individual food sprites were used for development training, with all derivatives assigned to the same source group.

https://ghostpixxells.itch.io/pixelfood

https://creativecommons.org/publicdomain/zero/1.0/

ARoachIFoundOnMyPillow supplied the 16x16 Detective Items pack under CC0. Its twelve sprites are assigned entirely to development evaluation, with no training use. This development artist is disjoint from the locked final test artists.

https://opengameart.org/content/16x16-detective-items

The COCO8 segmentation sample distributed by Ultralytics supplies a small development photo conversion check. Its images originate in COCO train2017. Polygon annotations isolate instances before square padding and direct area reduction to 60 by 60. Original image rights remain with their respective owners. The downloaded archive's included license is retained with the local development inputs. Those images and annotations are excluded from the release.

https://docs.ultralytics.com/datasets/segment/coco8-seg/

https://cocodataset.org/#termsofuse

The held-out pixel-art evaluation sources are Kenney's Pixel Platformer Food Expansion, under CC0, Airos's 32px Food Items, under CC0, and reodesuxz's Pixel Farm Animals Sprites. Reodesuxz prohibits AI training and redistribution of the asset files. Those animal sprites are used only for the locked final inference evaluation. The source pack, modified images and cached features are excluded from the release.

https://kenney.nl/assets/pixel-platformer-food-expansion

https://opengameart.org/content/32px-food-items

https://reodesuxz.itch.io/free-pixel-farm-animals-sprites-32x32

Telex Operator / tstamborski supplies Pixel Art Icons 2026.02 under CC0. Eighty-three named physical-object, body-part, weather and familiar fantasy-object icons form a fresh artist-held-out test. Application actions, logos and abstract signs were excluded by a documented rule before predictions. The annotation review, original and reviewed manifest digests, source archive hash and lock are recorded locally. No icons from this artist enter training or model selection. The test remains fully in the accuracy denominator, including unsupported categories.

https://tstamborski.itch.io/pixel-art-icons
