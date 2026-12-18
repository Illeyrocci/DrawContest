import java.io.*;
import java.nio.*;
import java.nio.file.*;
import java.nio.channels.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.regex.*;

// Build-only utility for the pinned timm/open_clip ViT-B/32 checkpoint.
class Export implements PixelArt.Weights {
    final ByteBuffer data;
    final String header;
    final int offset;
    final Map<String,Integer> tokens=new HashMap<>();
    final Map<String,Integer> merges=new HashMap<>();
    Export(Path path) throws IOException {
        try (FileChannel f=FileChannel.open(path)) {
            data=f.map(FileChannel.MapMode.READ_ONLY,0,f.size()).order(ByteOrder.LITTLE_ENDIAN);
        }
        int n=Math.toIntExact(data.getLong());
        if (n<=0 || n>2000000) throw new IOException("Bad safetensors header");
        byte[] bytes=new byte[n];
        data.get(bytes);
        header=new String(bytes,StandardCharsets.UTF_8).replaceAll("\\s+","");
        offset=8+n;
    }
    public float[] read(String key,int n) throws IOException {
        int start=header.indexOf("\""+key+"\":{");
        if (start<0) throw new IOException("Missing "+key);
        String info=header.substring(start,header.indexOf('}',start));
        Matcher m=Pattern.compile("\"data_offsets\":\\[(\\d+),(\\d+)\\]").matcher(info);
        if (!info.contains("\"F32\"") || !m.find() ||
                Integer.parseInt(m.group(2))-Integer.parseInt(m.group(1))!=4*n)
            throw new IOException("Unexpected tensor "+info);
        data.position(offset+Integer.parseInt(m.group(1)));
        float[] raw=new float[n];
        data.asFloatBuffer().get(raw);
        if (!key.equals("token_embedding.weight") && (key.endsWith(".weight") || key.endsWith("in_proj_weight"))) {
            int dim=key.startsWith("visual.") ? 768:512;
            if (n<=dim) return raw;
            int rows=key.contains("in_proj_weight") ? 3*dim : key.contains("c_fc.") ? 4*dim : dim;
            int cols=n/rows;
            float[] out=new float[n];
            for (int i=0;i<rows;i++) for (int j=0;j<cols;j++) out[j*rows+i]=raw[i*cols+j];
            return out;
        }
        return raw;
    }
    void tokenizer(Path file) throws IOException {
        // All prompts use lowercase ASCII words and punctuation only.
        for (int i=33;i<=126;i++) {
            tokens.put(""+(char)i,i-33);
            tokens.put((char)i+"</w>",i-33+256);
        }
        int id=512;
        InputStream input=Files.newInputStream(file);
        if (file.toString().endsWith(".gz")) input=new java.util.zip.GZIPInputStream(input);
        try (BufferedReader reader=new BufferedReader(new InputStreamReader(input, StandardCharsets.UTF_8))) {
        for (String line; (line=reader.readLine())!=null;) {
            if (line.contains("#version") || line.isEmpty()) continue;
            if (id==49406) break;
            merges.put(line,id);
            tokens.put(line.replace(" ",""),id++);
        }
        }
        if (id!=49406) throw new IOException("Incomplete BPE merge file: "+id);
    }
    int[] encode(String phrase) {
        ArrayList<Integer> seq=new ArrayList<>();
        seq.add(49406);
        Matcher matcher=Pattern.compile("[a-z]+|[0-9]|[^a-z0-9\\s]+").matcher(phrase);
        while (matcher.find()) {
            String word=matcher.group();
            List<String> a=new ArrayList<>();
            for (int i=0;i<word.length();i++) a.add(word.substring(i,i+1)+(i==word.length()-1?"</w>":""));
            while (a.size()>1) {
                int best=Integer.MAX_VALUE,idx=-1;
                for (int i=1;i<a.size();i++) {
                    Integer r=merges.get(a.get(i-1)+" "+a.get(i));
                    if (r!=null && r<best) { best=r; idx=i; }
                }
                if (idx<0) break;
                String u=a.get(idx-1),v=a.get(idx);
                for (int i=1;i<a.size();i++) if (u.equals(a.get(i-1)) && v.equals(a.get(i))) {
                    a.set(i-1,u+v);
                    a.remove(i);
                }
            }
            for (String part:a) seq.add(Objects.requireNonNull(tokens.get(part),part));
        }
        seq.add(49407);
        return seq.stream().mapToInt(i->i).toArray();
    }
    static class Text {
        final float[] vocab,pos;
        final PixelArt.Block[] blocks=new PixelArt.Block[12];
        final PixelArt.Norm norm;
        final PixelArt.Dense proj;
        Text(Export e) throws IOException {
            vocab=e.read("token_embedding.weight",49408*512);
            pos=e.read("positional_embedding",77*512);
            for (int i=0;i<12;i++) blocks[i]=new PixelArt.Block(e,"transformer.resblocks."+i+".",512);
            norm=new PixelArt.Norm(e,"ln_final",512);
            proj=new PixelArt.Dense(e,"text_projection",512,512,false);
        }
        float[][] forward(List<int[]> batch) {
            int n=batch.size(), len=batch.get(0).length;
            float[][] x=new float[n*len][512];
            for (int i=0;i<n;i++) for (int j=0;j<len;j++) {
                int id=batch.get(i)[j];
                for (int c=0;c<512;c++) x[i*len+j][c]=vocab[id*512+c]+pos[j*512+c];
            }
            for (PixelArt.Block block:blocks) block.run(x,len,true);
            float[][] eot=new float[n][];
            for (int i=0;i<n;i++) eot[i]=x[i*len+len-1];
            float[][] out=proj.run(norm.run(eot));
            for (float[] v:out) PixelArt.normalize(v);
            return out;
        }
    }
    void export(Path labels,Path target) throws IOException {
        List<String> names=new ArrayList<>();
        Map<Integer,List<int[]>> groups=new TreeMap<>();
        IdentityHashMap<int[],Integer> owners=new IdentityHashMap<>();
        for (String line:Files.readAllLines(labels)) {
            if (line.startsWith("#") || line.trim().isEmpty()) continue;
            for (String spec:line.split(",")) {
                String[] p=spec.trim().split("=");
                if (names.contains(p[0])) throw new IOException("Duplicate: "+p[0]);
                int id=names.size();
                names.add(p[0]);
                String label=p[p.length-1];
                String article="aeiou".indexOf(label.charAt(0))>=0 ? "an " : "a ";
                for (String prompt:new String[]{"pixel art of "+article+label+".",
                        "a simple drawing of "+article+label+".", "a photo of "+article+label+".",
                        "a black and white icon of "+article+label+".", "a cartoon "+label+".",
                        "a sketch of "+article+label+"."}) {
                    int[] ids=encode(prompt);
                    groups.computeIfAbsent(ids.length,k->new ArrayList<>()).add(ids);
                    owners.put(ids,id);
                }
            }
        }
        System.out.println("Labels "+names.size()+", prompts "+owners.size());
        Text text=new Text(this);
        float[][] vectors=new float[names.size()][512];
        int done=0;
        long t=System.nanoTime();
        for (List<int[]> seq:groups.values()) for (int i=0;i<seq.size();i+=16) {
            List<int[]> batch=seq.subList(i,Math.min(seq.size(),i+16));
            float[][] result=text.forward(batch);
            for (int j=0;j<batch.size();j++) {
                float[] dest=vectors[owners.get(batch.get(j))];
                for (int c=0;c<512;c++) dest[c]+=result[j][c];
            }
            done+=batch.size();
            if (i%160==0) System.out.printf("%d/%d prompts %.1fs%n",done,owners.size(),(System.nanoTime()-t)/1e9);
        }
        try (DataOutputStream out=new DataOutputStream(new BufferedOutputStream(Files.newOutputStream(target),65536))) {
            out.writeInt(0x50495831);
            new PixelArt.Vision((key,n)->{
                float[] a=read(key,n);
                for (float f:a) {
                    int bits=Float.floatToRawIntBits(f);
                    out.writeShort((bits+0x7fff+((bits>>>16)&1))>>>16);
                }
                return a;
            });
            out.writeShort(names.size());
            for (int i=0;i<names.size();i++) {
                out.writeUTF(names.get(i));
                PixelArt.normalize(vectors[i]);
                for (float f:vectors[i]) out.writeFloat(f);
            }
        }
        System.out.println("Wrote "+Files.size(target)+" bytes");
    }
    public static void main(String[] args) throws Exception {
        Export e=new Export(Paths.get(args[0]));
        e.tokenizer(Paths.get(args[1]));
        if (!Arrays.equals(e.encode("a photo of a cat."),new int[]{49406,320,1125,539,320,2368,269,49407}))
            throw new IOException("Unexpected tokenizer result: "+Arrays.toString(e.encode("a photo of a cat.")));
        e.export(Paths.get(args[2]),Paths.get(args[3]));
    }
}

