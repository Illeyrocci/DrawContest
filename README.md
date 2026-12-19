# Draw Contest

A multiplayer map for Warcraft III Reforged. Up to eight players draw on their own fields and compete in one of three modes. The built map is `_build/Draw Contest.w3x`.

## Building the w3x

The script targets Windows. These tools must already be installed; they are not in git:

- [Grill / Wurst](https://wurstlang.org/) on `PATH`, and `%USERPROFILE%\.wurst` with `wurst-compiler` and `wurst-runtime`
- JDK 17: `JAVA_HOME`, or a folder under `%USERPROFILE%\.jdks\jdk17*`
- Node.js (`node` on `PATH`)
- Local Python: `NN/build/python-gpu/python.exe`
- The Wurst dependency cache in `_build`: the `dependencies` folder and the files `common.j` and `blizzard.j`

`_build` and `NN/build` are not in the repository. The script does not modify the source map `drawcontest.w3m`.

From the project root:

```powershell
powershell -NoProfile -File NN/warcraft/Build.ps1
```

Windows PowerShell 5.1 and PowerShell 7 both work. The result is `_build/Draw Contest.w3x`. Restart the map after a rebuild.

To check the build without launching Warcraft:

```powershell
powershell -NoProfile -File NN/fast/Smoke.ps1
```

The Lua tests in `Smoke.ps1` need PowerShell 7 (`pwsh`) and `C:\Program Files\vc\lua5.1.dll`.

To pack only the built-in photos from `imports/Photo`, after a full build has already succeeded:

```powershell
powershell -NoProfile -File NN/warcraft/Build.ps1 -PhotosOnly
```

The lobby preview and the loading screen come from the already prepared `war3mapMap.blp`, `FullScreen.blp` and `LoadingScreen.mdx`. They are rebuilt only when the source PNG files are in the project root.

## How to play

The lobby has eight separate slots. All of them are open to people, and there is no computer on red. At the start everyone votes for a mode. A vote can be changed until the timer ends. A tie goes to the player who is further left.

The same buttons work in every mode:

| Button | Action |
| --- | --- |
| Q / W | Speed +100 and −100. The range is 300–600. |
| D | Draw while moving, or move without drawing. |
| F | Fill the connected area of one color. Turn the brush off with D to walk there. |
| E | Color. All 16,777,216 colors are available. Saved colors last until you leave the map. |
| Z / X | Brush radius from 1 to 5. 1 is a single tile. |
| B | Teleport to a point up to 9000 away. |
| H | Erase the whole drawing and cancel the current check. |

Chat commands:

- `-clear` — clear your own messages.
- `-noinfo` — stop showing the speed and brush notices.
- `-zoom 2000` … `-zoom 4000` — camera distance. The mouse wheel also zooms.
- `-game` — vote to return to mode selection. Each player votes once, and at least half of the players must agree. The command is ignored during the five-second introduction. Returning to mode selection also resets brush radius and speed.

The same text is in the Warcraft quest log. Those entries never complete, so they can be opened at any time. The map interface uses one of seven languages: English, Russian, Spanish, Italian, German, Korean, French.

### Repeat

Copy the reference as closely as you can. A closer copy scores more points.

You have 100 seconds to choose. Enter an 8-character DrawPhoto code or press Random. The choice ends early once everyone is ready. [DrawPhoto](https://github.com/Illeyrocci/DrawPhotos) prepares your own photo: the program saves the picture on this computer, and the game only asks for the code. Other players do not need the program. A bad code or a failed transfer is replaced by a built-in picture.

There is one picture per player. Uploaded photos come first, in slot order, then the random pictures of the others. Each one starts with 5 seconds on the reference, then 5 minutes of drawing.

`-photo` finishes the drawing early. One vote each, and at least half of the players must agree.

When the round ends, painting stops and the drawings are compared. The best field is shown for 5 seconds. Tied players share a place, and the camera goes to the lowest slot among them. The Overall column adds each round’s place: a lower total is better. Players who leave are left out.

Round results stay for 6 seconds, then the next picture starts on clean boards. After the last picture the table stays for 12 seconds, and mode voting opens again.

### Classic

Draw the most beautiful picture on the chosen theme. The players decide the winners by vote.

You have 100 seconds to enter one word or phrase of 1 to 60 characters. Entry ends early when everyone has sent one. A missed entry becomes a random word from the Race dictionary.

Themes run in slot order. Each one opens with a 5-second camera shot, then 5 minutes of drawing. Afterwards everyone looks at each field for 15 seconds. You can move, but the picture is locked.

Rate other drawings from 1 to 10. The last choice during that visit counts. You cannot rate your own drawing, and a missing vote is ignored. Results show the average score, or a note that there were no votes. The table stays for 12 seconds, then the next theme starts on clean boards. After the last theme, mode voting opens again.

### Race

Draw the assigned object before the others. A faster correct drawing takes a higher place.

One random object is chosen for everyone. It is shown at the center of the map for 5 seconds, then it stays in the standings title. When the drawing is ready, press Check at the top left. The word must match; the color does not matter. Places follow the order of correct answers, and each player can finish only once. Clearing the field removes the label and cancels the current check. A place you already earned stays.

`-word` votes for a new random task. One vote each, and at least half of the players must agree. The standings reset and the introduction plays again. The command is ignored during the introduction.

## How it works

Map logic is written in Wurst (`wurst/`) and Lua (`lua/`). Each player has a 60×60 canvas. Brush color is ordinary 24-bit RGB.

The build compiles Wurst with Grill, embeds the drawing-recognition network in the script, and packs the MPQ into `_build/Draw Contest.w3x`. Rebuilding does not need training: the weights are already in `NN/fast/sketch.bin`.

In Race, each client recognizes only its own drawing and sends a category id. In Repeat, only the computer that saved a custom photo reads it; the map then sends it to everyone else. Classic synchronizes themes and ratings. Classifier, scoring and packaging details are in [NN/warcraft/README.md](NN/warcraft/README.md).

Questions and suggestions: Discord `illeyrocci`.
