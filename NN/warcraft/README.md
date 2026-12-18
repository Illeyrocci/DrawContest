# Draw Contest — classifying drawings in Warcraft III

Launch `_build/Draw Contest.w3x` and draw on your field. In Race mode, press
`Check` to classify the current drawing. Each client uses its Warcraft text
locale (en, ru, es, it, de, ko, fr). Unsupported locales use English.
The result shows elapsed game seconds, including field copying. A blank field
returns the localized blank verdict. Clearing the field cancels a pending check.

The check copies the current 60×60 RGB field, top row first. Drawing can
continue during classification. Each player can have one pending check.
The artist sees the result and elapsed inference time in chat. Each viewer
sees the result in their own language below the artist's field. The next
result replaces the label. The clear-canvas ability removes the label and
cancels any pending request.

## Race mode

Every completed opening vote starts an unskippable five-second introduction.
The native cinematic UI and input controls are disabled, artists are paused,
and all cameras stay at the map center. When the timer ends, each player
returns to their field at their previous zoom and regains control. The mode
choice cannot shorten the timer. The third option in the opening vote starts one race. Every player gets
the same random target from the 741 outputs of the embedded model. Look
at the map center during the introduction or the multiboard title afterward
to see the category. Scoring only begins once the introduction ends. Press
`Check` to classify the current drawing. Predictions from before the race
are discarded.

The public field labels and multiboard show the viewer’s localized category without the
color. Some categories have distinct race labels to disambiguate translations.
The category ID must match the target exactly. Correct results receive places
in synchronized delivery order, regardless of color. Each player can finish
only once. Clearing a field removes its label but keeps an earned place.
The center of the map displays the complete instructions as a transparent
world-space texture with six pre-rendered single-line bullets, avoiding
the engine's floating-text wrapping. `-word` votes
for a different randomly selected task; `-game` votes to return to mode
selection. Each connected human player may vote once for each command,
and at least half (rounded up) must vote. Either successful vote clears
the ballots, cancels pending predictions and clears the fields. A new
word resets the standings and shows the introduction again. A full game
restart also resets the brush controls and reuses the mode
selection UI. Saved personal paint colors remain available for the session.

## Multiplayer

Each client copies and evaluates only its own drawing. Every peer creates
the same Warcraft timers, sync trigger, labels and Wurst grid. One shared
4 ms timer resumes only the local player's coroutine. The artist sends the
request number and a numeric category/color code via `BlzSendSyncData`.
The receiving trigger uses the actual sender's board and the viewer’s local language to rebuild the label from the map dictionary. The label
excludes private timing information. Elapsed inference time excludes the
network round trip.

The receiver ignores unknown labels and stale replies. An eight-second
watchdog releases a pending slot if the owner disconnects or synchronization
fails. Race places rely on client predictions. The map cannot verify whether
a modified client actually ran inference. Network delay can affect finish order.

## Model and limitations

The five-second target motivated a separate compact CNN for the game.
It has 748,021 float32 parameters, five convolution layers, two dense layers
and 741 possible object labels. It uses a 32×32 contrast image with a cropped,
centered subject. Wurst handles field capture, border flood fill, the original
13-color vote and translation of the final English prediction. Lua runs the
CNN in small steps and reuses decoded weights across local requests. All
inference runs offline in the map.

Predictions can differ from the original 1,800-label transformer. That model
and its implementations remain under `NN/inference-only` and
`NN/wurst-offline`. The older `NN/warcraft/generate.mjs` writes the transformer
files only to `_build/transformer`.

The CNN was trained from scratch on 69,915 local training examples plus
synthetic hearts. Sources include DomainNet, LVIS, OpenMoji, Ghostpixxells,
Oxford-IIIT Pet, Stanford Dogs and four project regression drawings.
See TRAINING-NOTICE.md for dataset credits and usage limits, including
DomainNet's research and educational use notice. The original CLIP model
notices are included for reference. The map contains no CLIP weights.

Held-out top-1 accuracy on 700 examples per domain was 26.57% for clipart,
50.57% for Quick Draw and 20.00% for sketches on the project's custom split.
The four heart and dog regression fixtures are training examples and only
check the implementation. They do not measure generalization.

## Build and test

From the project root with the project's local Python, Node, JDK 17,
Grill/Wurst and PowerShell 7 installations, run

```powershell
pwsh -NoProfile -File NN/warcraft/Build.ps1
pwsh -NoProfile -File NN/fast/Smoke.ps1
```

The build regenerates the Wurst package and embeds `NN/fast/sketch.bin` in
`lua/pre_pixelart.lua`. It also regenerates the flat color picker BLP1 assets
in `imports/PaletteUI`. The custom FDF/TOC and BLP files are registered in
`war3map.imp` and verified when packing. The compact picker uses basic and saved-color swatches, with HEX/RGB inputs, a vertical brightness scale, and a full-width 72-step hue strip.
Dynamic preview
swatches display the nearest of 12 levels per RGB channel while the entered
and applied brush color remains full 24-bit RGB. Editor Run also uses the
generated files. Restart the
map after rebuilding. Packaging verifies the archived script and retained
base map assets. The original `drawcontest.w3m` stays untouched. Rebuilding
needs no training. The optional training pipeline under `NN/fast` runs
prepare.py, train.py and export.py in that order and requires the local
audited corpus, CUDA and PyTorch.

The host smoke test uses the local Lua 5.1 DLL, a binary float reader,
a direct coroutine callback and simulated Warcraft natives. It compares
compiled chat-handler predictions to PyTorch on the exported parameters,
simulates eight separate clients and checks all 64 displayed answers,
input preservation, cancellation, stale packets, translations and colors.
It budgets 1,250 timer ticks at 4 ms each. Actual game timing depends on the
engine and hardware. Use the elapsed time beside each in-game verdict for
the real measurement.
