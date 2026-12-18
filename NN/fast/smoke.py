"""Prepare a Lua 5.1 harness from the actual map script and independent CPU logits."""
import sys, re
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
from prepare import *
import torch
import torch.nn.functional as F
build=root.parent/'_build'
code=(build/'classifier-functions.lua').read_text(encoding='utf8')
packed=(build/'classifier-packed.lua').read_text(encoding='utf8')
runtime=(root.parent/'lua/pre_pixelart.lua').read_text(encoding='utf8')
scoring=(root.parent/'lua/pre_score.lua').read_text(encoding='utf8')
photo=''.join((root.parent/'lua'/file).read_text(encoding='utf8') for file in ('pre_surface.lua','pre_photo.lua','pre_creative.lua'))
assert runtime+scoring+'\nPHOTO_ASSETS={' in packed and packed.endswith(photo+code)
for stale in ('-snapshot','-print','-nnbench','-classify','snapshotField','nnBenchStart','startNeuralBenchmark'):
    assert stale not in packed, stale
samples=(build/'photo-samples.lua').read_text(encoding='ascii')
assert samples+photo in packed
# Raw 32-bit TGA, solid white up to and including the outermost texels.
tile=(root.parent/'imports/grid/photo-solid.tga').read_bytes()
assert tile[:3]==bytes([0,0,2]) and tile[12:18]==bytes([64,0,64,0,32,8])
assert tile[18:]==b'\xff'*(64*64*4), 'Photo tiles must have no transparent or dark border'
assets=packed[packed.index('\nPHOTO_ASSETS={'):-len(photo+code)]
assert 'PixelGrid_rgb_storage =' in code
# The map owns its drawing controls. Warcraft owns the standard console.
for symbol in ('BlzEnableUIAutoPosition(', 'BlzHideOriginFrames(', 'BlzFrameSetParent(',
               'ORIGIN_FRAME_PORTRAIT', 'ORIGIN_FRAME_MINIMAP', 'ORIGIN_FRAME_COMMAND_BUTTON',
               'ORIGIN_FRAME_ITEM_BUTTON', '"SimpleInfoPanelUnitDetail"', '"ConsoleBottomBar"'):
    assert symbol not in packed, f'Unexpected console override: {symbol}'
parts=[(root/'fast/host.lua').read_text(encoding='utf8'),runtime,scoring,assets,photo]
parts.append('RoundIntro_roundIntroActive=false')
assert 'CAMERA_FIELD_TARGET_DISTANCE, Start_ZOOM_MAX, 0.' in code
assert re.search(r'Painter_brushRadius_storage\[\w+\] = Start_BRUSH_MIN',code)
start_init=re.search(r'^function init_Start\(\).*?^end',code,re.M|re.S)[0]
for key in ('Start_PLAYERS','Start_ZOOM_MIN','Start_ZOOM_MAX','Start_WHEEL_LIMIT','Start_previousZoom','Start_FAR_Z',
            'Start_PAINT_TOGGLE','Start_FILL','Start_TILE','Start_SPAN','Start_FIELD_GAP','Start_FIELD_STEP',
            'Start_BRUSH_MIN','Start_BRUSH_MAX','Start_BRUSH_DOWN','Start_BRUSH_UP'):
    parts.append(re.search(r'^\s*'+key+r' = .+$',start_init,re.M)[0])
parts.append(re.search(r'^\s*String_charset = .+$',code,re.M)[0])
for name in """init_PixelArtClassifier PixelGrid_create PixelGrid_PixelGrid_edge PixelGrid_PixelGrid_visit
boundedZoom enforceLocalZoom applyZoom digits string_toCharsetInt string_toInt int_toReal player_setCameraField
PixelGrid_PixelGrid_subject PixelGrid_PixelGrid_tint PixelGrid_PixelGrid_init PixelGrid_new_PixelGrid
PixelGrid_construct_PixelGrid onChat classifyField capturePhotoBoard celebratePhoto afterPhotoWinner resetDrawingBoards
creativeIntro visitCreativeBoard boardCenter liveVoter
init_RoundIntro startWinnerIntro startRoundIntro finishRoundIntro maintainIntroCamera __wurst_callback_afterPhotoWinner
__wurst_callback_finishRoundIntro
captureField player_getId classifyCapturedField
beginClassification registerClassification clearClassification onBoardResult slotColumn slotRow
init_DrawingControls drawingButton createRaceButton positionStandings onClearBoard clearField image_setColor
onPaintToggle onFill tileAt packColor paintTile stamp enqueueFill fillRegion __wurst_modInt
onBrushDown onBrushUp changeBrushRadius int_toString
releaseClickFocus framehandle_releaseKeyboardFocus framehandle_unfocus framehandle_isEnabled
framehandle_disable framehandle_enable framehandle_setEnabled framehandle_setFocus
init_DrawingRace prepareRace startRace stopRace onRaceCheck onRaceLeave refreshRaceButton registerRaceButton canRace
refreshRaceText recordRaceResult refreshStandings raceRow raceCell raceWord
classify localizedVerdict languageIndex verdict colorIndex larger smaller __wurst_intDiv string_length
string_charAt string_isWhitespace string_substring string_substring1 string_startsWith string_trim""".split():
    fn=re.search(r'^function '+name+r'\(.*?^end',code,re.M|re.S)[0]
    parts.append(re.sub(r'__wurst_safe_(?:[a-zA-Z]+_)*([A-Z]\w*)\(',r'\1(',fn).replace('(a // b)','math.floor(a / b)'))
for name in re.findall(r'^\s*(PixelArtClassifier_\w+) = setmetatable',code,re.M):
    parts.append(name+'={}')
paths=sorted((root/'build/regressions-v2/images').glob('*.png'))
with open(root/'build/audited-v2/test.tsv',encoding='utf8') as f:
    pool=[Path(r['image']) for r in csv.DictReader(f,delimiter='\t') if r['source'].startswith('domainnet')]
    for path in random.Random(123).sample(pool,150):
        a=np.asarray(Image.open(path).convert('RGB'))
        if a.shape==(60,60,3) and a[0].min()==a[-1].min()==a[:,0].min()==a[:,-1].min()==255:
            paths.append(path)
        if len(paths)==16:break
assert len(paths)==16
(build/'fixtures.rgb').write_bytes(b''.join(Image.open(p).convert('RGB').tobytes() for p in paths))
x=torch.tensor(np.stack([pixels(p) for p in paths]))[:,None]/255
f=io.BytesIO((root/'fast/sketch.bin').read_bytes())
n=int.from_bytes(f.read(4),'little')
ids=np.frombuffer(f.read(2*n),dtype='<u2')
def read(*shape):
    return torch.tensor(np.frombuffer(f.read(4*int(np.prod(shape))),dtype='<f4').reshape(shape))
for i,c in enumerate([24,32,64,96,96]):
    x=F.conv2d(x,read(c,x.shape[1],3,3),read(c),stride=2 if i==0 else 1,padding=1).relu()
    if i in (1,2): x=F.max_pool2d(x,2)
x=F.linear(x.flatten(1),read(256,1536),read(256)).relu()
x=F.linear(x,read(n,256),read(n))
assert not f.read()
parts.append('expected={'+','.join(map(str,ids[x.argmax(1).numpy()]))+'}')
parts.append('heartIndex='+str(ids.tolist().index(int(ids[x[1].argmax().item()]))+1))
parts.append((root/'fast/client.lua').read_text(encoding='utf8'))
(build/'fast-client.lua').write_text('\n'.join(parts),encoding='utf8')

