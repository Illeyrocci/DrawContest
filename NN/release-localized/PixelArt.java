import java.io.*;
import java.util.*;
import java.util.stream.IntStream;

/** Offline classifier. Pixels are [row][column], RGB in the low 24 bits. */
public final class PixelArt {
    private PixelArt() {}

    public static String classify(int[][] pixels) {
        Subject s = subject(pixels);
        if (s.count == 0) return "blank";
        return s.tint() + " " + Holder.MODEL.predict(s);
    }

    /** Language changes only the final text; inference always runs in English. */
    public static String classify(int[][] pixels, String language) {
        String code = PixelArtTranslations.language(language);
        String english = classify(pixels);
        return PixelArtTranslations.translate(english, code);
    }

    static Subject subject(int[][] pixels) {
        if (pixels == null || pixels.length != 60) throw invalid();
        int[] rgb = new int[3600];
        for (int y = 0; y < 60; y++) {
            if (pixels[y] == null || pixels[y].length != 60) throw invalid();
            for (int x = 0; x < 60; x++) rgb[y*60+x] = pixels[y][x] & 0xffffff;
        }
        return new Subject(rgb);
    }

    private static IllegalArgumentException invalid() {
        return new IllegalArgumentException("Expected int[60][60] RGB pixels");
    }

    private static final class Holder {
        static final Model MODEL = load();
        static Model load() {
            InputStream stream = PixelArt.class.getResourceAsStream("pixelart.bin");
            if (stream == null) throw new IllegalStateException("Place pixelart.bin beside PixelArt.class");
            try (DataInputStream in = new DataInputStream(new BufferedInputStream(stream, 65536))) {
                Model model = new Model(in);
                if (in.read() != -1) throw new IOException("Trailing model data");
                return model;
            } catch (IOException e) { throw new UncheckedIOException(e); }
        }
    }

    // Flood from the edges. An enclosed white fill survives a white background.
    static final class Subject {
        final int[] rgb;
        final boolean[] bg = new boolean[3600];
        int canvas = -1;
        int x0=59, y0=59, x1=0, y1=0, count;
        Subject(int[] rgb) {
            this.rgb = rgb;
            int[] queue = new int[3600];
            Map<Integer,Integer> border = new HashMap<>();
            int best=0, color=0;
            for (int i=0; i<3600; i++) if (edge(i)) {
                int n = border.merge(rgb[i],1,Integer::sum);
                if (n>best) { best=n; color=rgb[i]; }
            }
            if (best >= 80) {
                canvas = color;
                int tail=0;
                for (int i=0;i<3600;i++) if (edge(i) && rgb[i]==color) {
                    bg[i]=true;
                    queue[tail++]=i;
                }
                for (int k=0;k<tail;k++) {
                    int i=queue[k];
                    if (i%60>0) tail=visit(queue,tail,i-1,color);
                    if (i%60<59) tail=visit(queue,tail,i+1,color);
                    if (i>=60) tail=visit(queue,tail,i-60,color);
                    if (i<3540) tail=visit(queue,tail,i+60,color);
                }
            }
            for (int i=0;i<3600;i++) if (!bg[i]) {
                count++;
                x0=Math.min(x0,i%60); x1=Math.max(x1,i%60);
                y0=Math.min(y0,i/60); y1=Math.max(y1,i/60);
            }
        }
        int visit(int[] q,int n,int i,int color) {
            if (!bg[i] && rgb[i]==color) { bg[i]=true; q[n++]=i; }
            return n;
        }
        static boolean edge(int i) { return i<60 || i>=3540 || i%60==0 || i%60==59; }

        // De-emphasize thin outlines, without eliminating single-pixel strokes.
        String tint() {
            return tint(true);
        }
        String tint(boolean useCanvasInk) {
            int[] votes=new int[COLORS.length];
            int ink = -1;
            boolean singleInk = canvas >= 0;
            for (int i=0;i<3600;i++) if (!bg[i]) {
                if (rgb[i] != canvas) {
                    if (ink < 0) ink = rgb[i];
                    else if (ink != rgb[i]) singleInk = false;
                }
                boolean rim=!edge(i) && (bg[i-1] || bg[i+1] || bg[i-60] || bg[i+60]);
                int weight = rim ? 1 : 4;
                votes[colorIndex(rgb[i])] += weight;
            }
            // Holes in a one-ink drawing contain canvas, including when a line closes a loop.
            if (useCanvasInk && singleInk && ink >= 0) return COLORS[colorIndex(ink)];
            int top=0;
            for (int j=1;j<votes.length;j++) if (votes[j]>votes[top]) top=j;
            return COLORS[top];
        }
        static final String[] COLORS={"black","white","gray","brown","red","orange","yellow",
                                       "green","cyan","blue","purple","pink","beige"};
        static int colorIndex(int c) {
            int r=c>>16, g=c>>8&255, b=c&255;
            int v=Math.max(r,Math.max(g,b)), d=v-Math.min(r,Math.min(g,b));
            if (v<46 || (v<77 && d<19)) return 0;
            if (d<12 || d<0.115*v) return v>=211 ? 1 : 2;
            double h=60.0*(v==r ? (g-b)/(double)d : v==g ? 2+(b-r)/(double)d : 4+(r-g)/(double)d);
            if (h<0) h+=360;
            if (h>=12 && h<51 && v<176) return 3;
            if (h>=19 && h<53 && d<0.38*v && v>=176) return 12;
            if ((h>=327 || h<14) && d<0.57*v && v>175) return 11;
            if (h<15 || h>=345) return 4;
            if (h<44) return 5;
            if (h<70) return 6;
            if (h<165) return 7;
            if (h<198) return 8;
            if (h<254) return 9;
            if (h<310) return 10;
            return 11;
        }
    }


    // CLIP transformer. Dense matrices use [input][output] order so each
    // inner loop has consecutive reads and independent accumulators.
    interface Weights { float[] read(String name, int size) throws IOException; }

    static final class Dense {
        final int cols;
        final float[] w,b;
        Dense(Weights src,String name,int in,int out,boolean bias) throws IOException {
            cols=out;
            w=src.read(name+(bias ? "weight":""),in*out);
            b=bias ? src.read(name+"bias",out) : new float[out];
        }
        float[][] run(float[][] x) {
            float[][] y=new float[x.length][cols];
            for (float[] row:y) System.arraycopy(b,0,row,0,cols);
            int blocks=cols/128;
            IntStream range=IntStream.range(0,blocks);
            if (x.length>2) range=range.parallel();
            range.forEach(t -> {
                int left=t*128;
                for (int k=0;k<x[0].length;k+=64) {
                    int end=Math.min(x[0].length,k+64);
                    for (int i=0;i<x.length;i++) {
                        float[] a=x[i], z=y[i];
                        for (int j=k;j<end;j++) {
                            float value=a[j];
                            int offset=j*cols;
                            for (int p=left;p<left+128;p++) z[p]+=value*w[offset+p];
                        }
                    }
                }
            });
            return y;
        }
    }
    static final class Norm {
        final float[] scale,bias;
        Norm(Weights src,String key,int n) throws IOException {
            scale=src.read(key+".weight",n);
            bias=src.read(key+".bias",n);
        }
        float[][] run(float[][] x) {
            int d=scale.length;
            float[][] y=new float[x.length][d];
            for (int i=0;i<x.length;i++) {
                float sum=0,ss=0;
                for (float a:x[i]) sum+=a;
                float mean=sum/d;
                for (float a:x[i]) ss+=(a-mean)*(a-mean);
                float inv=(float)(1/Math.sqrt(ss/d+1e-5));
                for (int j=0;j<d;j++) y[i][j]=(x[i][j]-mean)*inv*scale[j]+bias[j];
            }
            return y;
        }
    }
    static final class Block {
        final Norm ln1,ln2;
        final Dense qkv,output,fc1,fc2;
        final int width;
        Block(Weights src,String k,int d) throws IOException {
            width=d;
            ln1=new Norm(src,k+"ln_1",d);
            qkv=new Dense(src,k+"attn.in_proj_",d,3*d,true);
            output=new Dense(src,k+"attn.out_proj.",d,d,true);
            ln2=new Norm(src,k+"ln_2",d);
            fc1=new Dense(src,k+"mlp.c_fc.",d,4*d,true);
            fc2=new Dense(src,k+"mlp.c_proj.",4*d,d,true);
        }
        void run(float[][] x, int sequence, boolean causal) {
            int d=width;
            float[][] q=qkv.run(ln1.run(x)), a=new float[x.length][d];
            float[] scores=new float[sequence];
            for (int i=0;i<x.length;i++) {
                int start=i-i%sequence, length=causal ? i-start+1 : sequence;
                for (int h=0;h<d;h+=64) {
                    float max=-Float.MAX_VALUE;
                    for (int j=0;j<length;j++) {
                        float dot=0;
                        for (int c=h;c<h+64;c++) dot+=q[i][c]*q[start+j][d+c];
                        scores[j]=dot*0.125f;
                        max=Math.max(max,scores[j]);
                    }
                    float total=0;
                    for (int j=0;j<length;j++) total+=(scores[j]=(float)Math.exp(scores[j]-max));
                    for (int j=0;j<length;j++) {
                        float p=scores[j]/total;
                        for (int c=h;c<h+64;c++) a[i][c]+=p*q[start+j][2*d+c];
                    }
                }
            }
            add(x,output.run(a));
            float[][] y=fc1.run(ln2.run(x));
            for (float[] row:y) for (int j=0;j<row.length;j++)
                row[j]/=1+(float)Math.exp(-1.702f*row[j]);
            add(x,fc2.run(y));
        }
        static void add(float[][] x,float[][] y) {
            for (int i=0;i<x.length;i++) for (int j=0;j<x[i].length;j++) x[i][j]+=y[i][j];
        }
    }
    static void normalize(float[] v) {
        float ss=0;
        for (float a:v) ss+=a*a;
        float scale=(float)(1/Math.sqrt(ss+1e-30));
        for (int i=0;i<v.length;i++) v[i]*=scale;
    }

    static final class Vision {
        final float[] cls,pos;
        final Dense patch,projection;
        final Norm before,after;
        final Block[] blocks=new Block[12];
        Vision(Weights src) throws IOException {
            cls=src.read("visual.class_embedding",768);
            pos=src.read("visual.positional_embedding",50*768);
            patch=new Dense(src,"visual.conv1.weight",3072,768,false);
            before=new Norm(src,"visual.ln_pre",768);
            for (int i=0;i<12;i++) blocks[i]=new Block(src,"visual.transformer.resblocks."+i+".",768);
            after=new Norm(src,"visual.ln_post",768);
            projection=new Dense(src,"visual.proj",768,512,false);
        }
        float[] encode(Subject s) {
            int side=Math.max(s.x1-s.x0+1,s.y1-s.y0+1);
            int size=side<49 ? Math.min(60,Math.max(6,(side*6+4)/5)) : 60;
            int left=Math.max(0,Math.min(60-size,(s.x0+s.x1+1-size)/2));
            int top=Math.max(0,Math.min(60-size,(s.y0+s.y1+1-size)/2));
            float[][] tiles=new float[49][3072];
            // Resize with bilinear interpolation to reduce high-frequency aliasing.
            float[] mean={0.48145466f,0.4578275f,0.40821073f};
            float[] std={0.26862954f,0.26130258f,0.27577711f};
            for (int y=0;y<224;y++) for (int x=0;x<224;x++) {
                float fx=Math.max(0,Math.min(size-1,(x+0.5f)*size/224-0.5f));
                float fy=Math.max(0,Math.min(size-1,(y+0.5f)*size/224-0.5f));
                int i=(top+(int)fy)*60+left+(int)fx;
                int dx=(int)fx<size-1 ? 1:0, dy=(int)fy<size-1 ? 60:0;
                float u=fx-(int)fx, v=fy-(int)fy;
                for (int c=0;c<3;c++) {
                    int shift=16-8*c;
                    float t=(1-u)*(s.rgb[i]>>shift&255)+u*(s.rgb[i+dx]>>shift&255);
                    float b=(1-u)*(s.rgb[i+dy]>>shift&255)+u*(s.rgb[i+dx+dy]>>shift&255);
                    tiles[(y/32)*7+x/32][c*1024+y%32*32+x%32]=(((1-v)*t+v*b)/255-mean[c])/std[c];
                }
            }
            float[][] x=new float[50][];
            x[0]=cls.clone();
            System.arraycopy(patch.run(tiles),0,x,1,49);
            for (int i=0;i<50;i++) for (int j=0;j<768;j++) x[i][j]+=pos[i*768+j];
            x=before.run(x);
            for (Block block:blocks) block.run(x,50,false);
            float[] vector=projection.run(after.run(new float[][]{x[0]}))[0];
            normalize(vector);
            return vector;
        }
    }
    static final class Model {
        static final int ORIGINAL = 0x50495831;
        static final int AFFINE_HEAD = 0x50495832;
        final Vision vision;
        final String[] names;
        final float[][] vectors;
        final float[] biases;
        Model(DataInputStream in) throws IOException {
            int format = in.readInt();
            if (format != ORIGINAL && format != AFFINE_HEAD) throw new IOException("Bad pixelart.bin format");
            vision=new Vision((key,n) -> {
                float[] a=new float[n];
                for (int i=0;i<n;i++) a[i]=Float.intBitsToFloat(in.readUnsignedShort()<<16);
                return a;
            });
            int n=in.readUnsignedShort();
            if (n == 0) throw new IOException("Empty vocabulary");
            names=new String[n];
            vectors=new float[n][512];
            biases=new float[n];
            for (int i=0;i<n;i++) {
                names[i]=in.readUTF();
                for (int j=0;j<512;j++) vectors[i][j]=in.readFloat();
                if (format == AFFINE_HEAD) biases[i]=in.readFloat();
            }
        }
        String predict(Subject s) {
            return predict(vision.encode(s));
        }
        String predict(float[] features) {
            float max=-Float.MAX_VALUE;
            int winner=0;
            for (int i=0;i<names.length;i++) {
                float score=0;
                for (int j=0;j<512;j++) score+=features[j]*vectors[i][j];
                score += biases[i];
                if (score>max) { max=score; winner=i; }
            }
            return names[winner];
        }
    }
}
