// Historical transformer experiment. Keep it separate from the live map.
// Derive the in-map package from the same Wurst implementation as the desktop
// tests. Only storage, the order of independent output rows and yield points differ.
import {readFileSync, writeFileSync, openSync, closeSync, mkdirSync, renameSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {fileURLToPath} from 'node:url'
process.chdir(fileURLToPath(new URL('.',import.meta.url)))
let s=readFileSync('../wurst-offline/PixelArtClassifier.wurst','utf8').replaceAll('\r','')
s=s.replaceAll(/\bversion\b/g,'modelVersion')
function replace(a,b) {
    if(!s.includes(a)) throw Error('Classifier changed at '+a)
    s=s.replace(a,b)
}
replace('native highFloat(int bits) returns real',`native paSkipWeights(int n)
native paWeight(int index) returns real
native paCheckpoint()
native paStage(int stage)`)
replace('real array w // size 87849216','real array rowWeights // size 128')
replace(`    for i = 0 to n-1
        w[cursor] = highFloat(readU16())
        cursor++`,`    paSkipWeights(n)
    cursor += n`)
replace(s.slice(s.indexOf('    // All widths'),s.indexOf('function norm(')),`    // Load one set of 128 adjacent bfloat16s once for all the image rows.
    // Each output still accumulates in strictly ascending input order.
    for block = 0 to (cols div 128)-1
        for j = 0 to inputs-1
            let weightBase = weights+j*cols+block*128
            for p = 0 to 127
                rowWeights[p] = paWeight(weightBase+p)
            for i = 0 to rows-1
                let outBase = dst+i*cols+block*128
                let value = z[src+i*inputs+j]
                for p = 0 to 127
                    z[outBase+p] = f(z[outBase+p]+f(value*rowWeights[p]))

`)
s=s.replace(/\bw\[([^\]]+)\]/g,'paWeight($1)')
replace('    resize()', '    paStage(0)\n    resize()')
replace('        norm(X,A,50,ln1[l])','        paStage(l+1)\n        norm(X,A,50,ln1[l])')
replace('    encode()','    encode()\n    paStage(13)')
replace('    let lang = languageIndex(language)','    paStage(-1)\n    let lang = languageIndex(language)')
replace('    for i = 0 to categories-1\n        names', '    for i = 0 to categories-1\n        paCheckpoint()\n        names')
replace('    while k < tail','    while k < tail\n        if k mod 256 == 0\n            paCheckpoint()')
replace('        let y = i div 60','        if i mod 256 == 0\n            paCheckpoint()\n        let y = i div 60')
replace('    for i = 0 to rows*cols-1','    for i = 0 to rows*cols-1\n        if i mod 4096 == 0\n            paCheckpoint()')
replace('    for n = 0 to 38399','    for n = 0 to 38399\n        if n mod 4096 == 0\n            paCheckpoint()')
// Keep the desktop binary32 literal rounding on the double precision Lua backend.
replace('-meanRGB[c])/stdRGB[c]', '-f(meanRGB[c]))/f(stdRGB[c])')
for(const m of [...s.matchAll(/^native (\w+)\(/gm)]) {
    const name=m[1]
    if(!name.startsWith('pa')) s=s.replaceAll(new RegExp('\\b'+name+'\\(', 'g'),'pa_'+name+'(')
}
mkdirSync('../../_build/transformer',{recursive:true})
writeFileSync('../../_build/transformer/PixelArtClassifier.wurst','// Generated from NN/wurst-offline/PixelArtClassifier.wurst by NN/warcraft/generate.mjs\n'+s)

// The Wurst editor and Grill both inject lua/pre_* before their native guards.
// Stage outside lua/ because the compiler injects every file in that directory.
const model=readFileSync('../inference-only/pixelart.bin')
if(createHash('sha256').update(model).digest('hex')!=='1949465e39dc92cbb55f1b75b34391b33a030150a6c9e7ae0963697367dc9e65')
    throw Error('Unexpected pixelart.bin')
const parts=readFileSync('runtime.lua','utf8').split('-- MODEL_PAGES')
if(parts.length!==2) throw Error('Expected one model marker')
mkdirSync('../../lua',{recursive:true})
mkdirSync('../../_build',{recursive:true})
const temp='../../_build/pre_pixelart.lua.tmp'
const fd=openSync(temp,'w')
try {
    writeFileSync(fd,parts[0])
    for(let i=0;i<model.length;i+=12288)
        writeFileSync(fd,'"'+model.subarray(i,i+12288).toString('base64')+'",\n')
    writeFileSync(fd,parts[1]+'\n')
} finally { closeSync(fd) }
renameSync(temp,'../../_build/transformer/pre_pixelart.lua')


