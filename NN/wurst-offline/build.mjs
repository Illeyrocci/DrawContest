// Lower the classifier's small imperative
// subset to C# for the desktop host. No Java code runs during inference.
import {readFileSync as read, writeFileSync as write, mkdirSync} from 'node:fs'
import {fileURLToPath} from 'node:url'
process.chdir(fileURLToPath(new URL('.',import.meta.url)))
mkdirSync('.build',{recursive:true})
const source=read('PixelArtClassifier.wurst','utf8')
    .replace(/(string array \w+ = \[)[^\]]*\]/g, a=>a.replace(/\r?\n */g,''))
// Backend conventions: Wurst real scalars use double, f() rounds to single,
// real arrays are packed singles. The only int divisions use Wurst div.
const type=t=>({boolean:'bool',real:'double',let:'var'}[t]??t)
const arrayType=t=>t==='real'?'float':type(t)
const expr=s=>s.replace(/"[^"]*"|\b(and|or|not|div|mod)\b/g,(s,k)=>
    k?({and:'&&',or:'||',not:'!',div:'/',mod:'%'})[k]:s)
const cs=[], stack=[]
const close=indent=>{while(stack.length && stack.at(-1)>=indent) cs.push(' '.repeat(stack.pop())+'}')}
for(const line of source.split(/\r?\n/)){
    let s=line.trim(), m
    if(!s || s.startsWith('//') || /^(package |native )/.test(s)) continue
    let indent=line.length-s.length
    close(indent)
    const emit=t=>cs.push(' '.repeat(indent)+t)
    const block=t=>{emit(t+' {');stack.push(indent)}
    if((m=s.match(/^public interface (\w+)$/))) block('public interface '+m[1])
    else if((m=s.match(/^(public )?function (\w+)\(([^)]*)\)(?: returns (\w+))?$/))){
        let sig=type(m[4]||'void')+' '+m[2]+'('+m[3].replace(/\breal\b/g,'double').replace(/\bboolean\b/g,'bool')+')'
        if(indent) emit(sig+';')
        else block((m[1]||'')+'static '+sig)
    } else if((m=s.match(/^(\w+) array (\w+) (?:\/\/ size (\d+)|= \[(.*)\])$/))){
        let t=arrayType(m[1])
        let values=m[4]
        if(t==='float' && values) values=values.split(',').map(v=>v+'f').join(',')
        emit('static '+t+'[] '+m[2]+' = new '+t+(m[3]?'['+m[3]+']':'[]{'+values+'}')+';')
    } else if(s.startsWith('constant ')) emit('const int '+s.slice(9)+';')
    else if((m=s.match(/^(int|real|boolean|let|string) (.+)$/)))
        emit((indent?'':'static ')+type(m[1])+' '+expr(m[2])+';')
    else if((m=s.match(/^for (\w+) = (.+) to (.+)$/))){
        let [,v,a,b]=m
        block('for(int '+v+'='+expr(a)+'; '+v+'<='+expr(b)+'; '+v+'++)')
    } else if((m=s.match(/^(if|else if|while) (.+)$/))) block(m[1]+' ('+expr(m[2])+')')
    else if(s==='else') block(s)
    else if(indent && /^(return$|return |break$|\w+(\[.*?\])? *(\(|=|\+=|\+\+))/.test(s)) emit(expr(s)+';')
    else throw Error(line)
}
close(0)
let body=cs.join('\n')
// Vectorize only independent float32 lanes, never a reduction. Keep multiply
// and add separate. Vector<float>.Count divides 128 on supported hosts.
const loop=/for\(int p=0; p<=127; p\+\+\) \{\s*z\[outBase\+p\] = f\(z\[outBase\+p\]\+f\(value\*w\[weightBase\+p\]\)\);\s*\}/
if(!process.argv.includes('--scalar')) {
    if(!loop.test(body)) throw Error('Dense loop changed, review SIMD lowering or use --scalar')
    body=body.replace(loop, 'for(int p=0;p<128;p+=V.Count){\n'+
        'var product = new V(value) * new V(w,weightBase+p);\n'+
        '(new V(z,outBase+p)+product).CopyTo(z,outBase+p);\n}')
}
write('.build/Classifier.cs',read('Host.cs','utf8')+'\npublic static partial class PixelArtClassifier {\n'+body+'\n}\n')


