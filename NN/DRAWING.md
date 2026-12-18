# Draw and classify

Double-click `Draw.cmd` in the project folder. Keep `PixelArtDraw.jar` and `PixelArt.jar` beside it. Java 8 or newer is required. The launcher prefers the project's existing local JDK 17, then Java on PATH. No network or additional libraries are used.

1. Set R, G and B to integers from 0 to 255; the preview shows the selected ink.
2. Click or drag on the 60 by 60 grid. Right-drag or select Eraser to paint white. Clear resets the canvas to white.
3. Select Result language below the RGB controls (English by default; Korean, Russian, Spanish, Italian, French and German are available), then click Inference. The selected code is passed to `PixelArt.classify(pixels, language)`. The result appears at the bottom of the window, including the broad color and category, or a localized blank result for a uniform canvas.

The screen grid is only an overlay. The program copies the underlying 60 by 60 bitmap into `int[60][60]`, indexed as `pixels[y][x]`, with RGB packed as `(r << 16) | (g << 8) | b`. It calls `PixelArt.classify(pixels, language)` on a background worker. The language translates the final English verdict only. Editing is disabled during inference, and the drawing is preserved afterward.

The window uses the current `PixelArt.jar`. Replacing that file with a newer compatible model updates the classifier used by the drawing app on its next launch. The interface does not change the model's accuracy.

Source: `PixelArtDraw.java`. Rebuild and run the drawing/inference tests with `tools/BuildDrawing.ps1`. Tests cover RGB preservation, row/column ordering, continuous mouse strokes, edge coordinates, grid exclusion, independent snapshots, clearing, and a real red-heart classification.

With Java configured, you can also launch it with:

```
java -Xmx1024m -jar PixelArtDraw.jar
```
