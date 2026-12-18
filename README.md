# Draw Contest

A multiplayer drawing contest map for Warcraft III, built with Wurst and Lua.
Players draw on individual 60×60 canvases; in Race mode an embedded drawing
classifier checks their submissions and records finishing places.

## Play and build

The current playable build is `_build/Draw Contest.w3x`. All subsequent builds
use this same filename. The source map is `drawcontest.w3m`.

Build with the project's installed Wurst/Grill, JDK 17, Node, Python and
PowerShell 7 toolchain:

```powershell
pwsh -NoProfile -File NN/warcraft/Build.ps1
pwsh -NoProfile -File NN/fast/Smoke.ps1
```

See [the classifier and map build guide](NN/warcraft/README.md) for game commands,
model details, testing and packaging. Wurst configuration is in `wurst.build`,
map logic in `wurst/`, Lua runtime in `lua/`, and game assets in `imports/`.
The workspace folder name is independent of the name of the map.

## Repeat mode (1)

After the picture introduction, everyone gets five minutes to draw.
The round ends early when at least half the active players vote with
`-photo`. Each player gets one vote per round. The game
freezes painting, scores all active boards and shows the highest-scoring
field for five seconds. Tied players share a rank (1, 1, 3). The lowest slot
among tied winners gets the camera. The overall column ranks the sum of each
player's round places, lowest first. Players who leave are excluded.
After six seconds of results, the next photo starts on clean boards. After
the last photo the final table is sorted by overall rank and stays up for
12 seconds, then the game reopens mode voting automatically.

Standard pictures in `imports/Photo` are packed as single 480×480 TGA
textures. The builder averages each 8×8 block for the 60×60 score template.
It leaves the originals untouched and never scans the players' Public folder.

For a custom photo, only the sender needs [DrawPhoto for Windows](DrawPhoto/README.md).
Open `DrawPhoto.exe`, select a picture, save it for the game and copy its code.
The converter finds the current user's Documents folder and writes 16 local
preload files under `CustomMapData\DrawContest\<code>`. Use files you
generated yourself. Enter the eight-character code on that same computer
in Repeat mode. The code refers to a local picture, not an online service.

When it is that player's turn, the game sends 960 RGB blocks over the
synchronization channel. Each client averages the original 240×240 pixels
in 4×4 blocks for scoring. The floor renderer subdivides regions with high
color variation down to single pixels and merges adjacent equal colors.
This limits the 5760×5760 floor to 14,400 images per custom photo. A timeout
(45 game seconds) or failed checksum selects a built-in picture. Custom
pictures need no map rebuild. Only standard photos require the refresh below.

```powershell
pwsh -NoProfile -File NN/warcraft/Build.ps1 -PhotosOnly
```

## Creative mode (2)

Each active player submits one word or phrase of up to 60 characters.
The 100-second selection ends as soon as everyone submits. A player who
misses the deadline gets a random word from the Race dictionary.
Prompts run in player-slot order, starting with a five-second camera shot.

Everyone draws for five minutes. The artists and camera then visit each
active player's field for 15 seconds. Movement stays available while the
artwork is protected from edits. Rate other drawings from 1 to 10. The
last selection during the visit counts. Self-votes and missing votes are
excluded. Each round's results show the mean of the ratings received,
or a no-votes label. After 12 seconds the next round starts with clean
fields. The last round returns to mode voting automatically.

## Comparing drawings

Import `PixelArtScore` in Wurst and call `scorePixelArt(reference, drawing)` with
two live `PixelGrid` instances. Fill `grid.rgb[y * 60 + x]` with packed
`0xRRGGBB` values from the top left. The call is synchronous, returns an
integer from 0 to 100 and leaves both inputs intact. In Lua the same function
also accepts flat arrays or 60 rows of 60 packed numbers, indexed from 0 or 1.
The implementation is in `lua/pre_score.lua` and is included by `Pack.java`.

One translation aligns the whole scene. Shape contributes 60 points, position
20 (zero at a displacement of 15 cells) and color 20. Below 30 shape points,
the latter two contributions scale down with the match. The game keeps the
higher score from fine contour matching and a 15×15 comparison of horizontal
and vertical contrast. This second pass tolerates simplified shading and
shifts of up to eight pixels per axis. It awards at most 42 of the 60 shape
points. Both passes evaluate color on the original 60×60 grids. A uniform reference
uses whole-field color similarity. An empty white drawing scores zero unless
the reference is also white. For multiplayer, use the same inputs on all
clients or synchronize the result before applying it to shared game state.

Run `lua NN/warcraft/TestPixelArtScore.lua` for the standalone checks or use
the PowerShell smoke suite above to include compiled field captures.
