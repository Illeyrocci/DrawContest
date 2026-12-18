import java.io.*;
import java.lang.reflect.*;
import java.util.*;
import javax.imageio.ImageIO;

class Oracle {
    static Method method(String cls,String name,Class<?>... args) throws Exception {
        Method m=Class.forName("PixelArtClassifier"+cls).getDeclaredMethod(name,args);
        m.setAccessible(true);
        return m;
    }
    static Object field(String cls,String name,Object obj) throws Exception {
        Field f=Class.forName("PixelArtClassifier$"+cls).getDeclaredField(name);
        f.setAccessible(true);
        return f.get(obj);
    }
    public static void main(String[] args) throws Exception {
        try(DataOutputStream out=new DataOutputStream(new BufferedOutputStream(new FileOutputStream(args[0])))) {
            String[] langs={"en","kr","ru","es","it","fr","de","ko","  KO  ","",null};
            int[] palette={0x0a0a0a,0xffffff,0x909090,0x865126,0xd40000,0xff8000,0xffff00,0x00b038,0x00e4e4,0x1956ff,0x9229d6,0xff91b5,0xe8c8a4};
            for(int[][] bad:new int[][][]{null,new int[59][60],new int[60][],new int[60][61]}) {
                try { PixelArtClassifier.classify(bad); throw new AssertionError(); }
                catch(IllegalArgumentException expected) {}
            }
            try { PixelArtClassifier.classify(new int[60][60],"zz"); throw new AssertionError(); }
            catch(IllegalArgumentException expected) {}
            List<int[][]> cases=new ArrayList<>();
            cases.add(new int[60][60]);
            int[][] white=new int[60][60];
            for(int[] row:white) Arrays.fill(row,-1);
            cases.add(white);
            cases.add(Test.heart(0xd40000));
            cases.add(Test.heart(0x1956ff));
            cases.add(Test.dog(0xffffff,0xffffff));
            cases.add(Test.dog(0xffffff,0x262626));
            for(int color:palette) {
                int[][] ring=new int[60][60];
                for(int y=0;y<60;y++) for(int x=0;x<60;x++) {
                    int r=Math.max(Math.abs(2*x-59),Math.abs(2*y-59));
                    ring[y][x]=0x81000000 | (r==35?color:color==0xffffff?0:0xffffff);
                }
                cases.add(ring);
            }
            int[][] dot=new int[60][60]; dot[0][59]=0xffffff; cases.add(dot);
            Random rnd=new Random(81);
            int[][] noise=new int[60][60];
            for(int[] row:noise) for(int x=0;x<60;x++) row[x]=rnd.nextInt();
            cases.add(noise);
            for(int i=1;i<args.length;i++) {
                var im=ImageIO.read(new File(args[i]));
                if(im.getWidth()!=60 || im.getHeight()!=60) throw new IOException(args[i]);
                int[][] a=new int[60][60];
                for(int y=0;y<60;y++) for(int x=0;x<60;x++) a[y][x]=im.getRGB(x,y);
                cases.add(a);
            }
            Object model=field("Holder","MODEL",null), vision=field("Model","vision",model);
            Method subject=method("","subject",int[][].class);
            Method encode=method("$Vision","encode",subject.getReturnType());
            Method translate=method("$Translations","translate",String.class,String.class);
            out.writeInt(cases.size());
            int idx=0;
            for(int[][] a:cases) {
                for(int[] row:a) for(int p:row) out.writeInt(p);
                int hash=Arrays.deepHashCode(a);
                String en=PixelArtClassifier.classify(a);
                String lang=langs[idx++%langs.length];
                String actual=PixelArtClassifier.classify(a,lang);
                if(hash!=Arrays.deepHashCode(a)) throw new AssertionError();
                System.out.println(idx+" "+en);
                out.writeUTF(lang==null?"<null>":lang);
                out.writeUTF(actual);
                out.writeUTF(en);
                if(!en.equals("blank"))
                    for(float f:(float[])encode.invoke(vision,subject.invoke(null,(Object)a))) out.writeFloat(f);
            }
            for(String lang:langs) out.writeUTF(PixelArtClassifier.classify(white,lang));
            for(String name:(String[])field("Model","names",model))
                for(String color:(String[])field("Subject","COLORS",null))
                    for(String lang:langs) out.writeUTF((String)translate.invoke(null,color+" "+name,lang));
        }
    }
}
