import fs from 'node:fs'
import {fileURLToPath} from 'node:url'
process.chdir(fileURLToPath(new URL('.',import.meta.url)))
const data=fs.readFileSync('sketch.bin')
const labels=data.readUInt32LE(0)
const ids=Array.from({length:labels},(_,i)=>data.readUInt16LE(4+i*2))
const floats=data.subarray(4+2*labels)
const expected=24*10+32*217+64*289+96*577+96*865+256*1537+labels*257
if(!labels || floats.length!==4*expected || new Set(ids).size!==labels || ids.some(i=>i>=1800))
    throw Error('Invalid CNN dimensions or dictionary indices')
const escaped=Array.from({length:256},(_,i)=>'\\'+String(i).padStart(3,'0'))
const chunks=[]
for(let i=0;i<floats.length;i+=16384){
    const bytes=Buffer.alloc(16384)
    floats.copy(bytes,0,i,i+16384)
    chunks.push('"'+Array.from(bytes,b=>escaped[b]).join('')+'"')
}
const lua=fs.readFileSync('locale.lua','utf8')+'\n'+fs.readFileSync('runtime.lua','utf8').replace('-- WEIGHTS',()=>chunks.join(',\n')).replace('-- LABELS',()=>ids.join(','))
fs.mkdirSync('../../lua',{recursive:true})
fs.writeFileSync('../../lua/pre_pixelart.lua',lua+'\n')
console.log('Embedded',labels,'categories and',expected,'parameters.')

