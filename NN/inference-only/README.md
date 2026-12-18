# Standalone classifier

`PixelArtClassifier.java` is the complete inference-only source. It contains the neural-network execution code, image preprocessing, 13-color selection and all translations. Its only public methods are:

```java
String english = PixelArtClassifier.classify(pixels);
String localized = PixelArtClassifier.classify(pixels, "ru");
```

The input is `int[60][60]`, indexed as `pixels[y][x]`. Pack each pixel as `(r << 16) | (g << 8) | b`; the high byte is ignored. The input array is preserved.

English (`en`) is the default. Added languages are `kr`, `ru`, `es`, `it`, `fr` and `de`; `ko` also selects Korean. Null or an empty language selects English. Translation is applied only after English inference. A uniform canvas returns `blank`, or its translation.

Keep the supplied `pixelart.bin` at the root of the runtime classpath. The file contains the trained weights and object labels; it is required. When using this directory directly, compile the source here and include this directory in your application's classpath:

```powershell
javac --release 8 -encoding UTF-8 PixelArtClassifier.java
```

The command uses JDK 9 or newer; with JDK 8, omit `--release 8`. The implementation uses only Java 8 standard APIs. There are no external libraries or network calls. The model is loaded once and reused in memory.

No training, drawing window, main program, tests or data preparation code is included in this source. All helper types are private, and translations are nested in the same file. The original project files remain separate.

The included trained weights have SHA-256 `1949465e39dc92cbb55f1b75b34391b33a030150a6c9e7ae0963697367dc9e65`. Keep the accompanying attribution and license notices when redistributing.
