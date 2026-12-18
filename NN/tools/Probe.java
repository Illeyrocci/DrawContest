import java.awt.*;
import java.awt.image.BufferedImage;
import java.nio.file.*;
import java.io.*;
import java.util.*;
class Probe {
    static int[][] glyph(int code, int fg, int bg) throws Exception {
        Font f=Font.createFont(0,new File("C:/Windows/Fonts/seguiemj.ttf")).deriveFont(46f);
        BufferedImage pic=new BufferedImage(60,60,BufferedImage.TYPE_INT_RGB);
        Graphics2D g=pic.createGraphics();
        g.setColor(new Color(bg));
        g.fillRect(0,0,60,60);
        Shape s=f.createGlyphVector(g.getFontRenderContext(),new String(Character.toChars(code))).getOutline();
        Rectangle r=s.getBounds();
        g.translate(30-r.getCenterX(),30-r.getCenterY());
        g.setColor(new Color(fg));
        g.fill(s);g.dispose();
        int[][] a=new int[60][60];
        for(int i=0;i<60;i++) pic.getRGB(0,i,60,1,a[i],0,60);
        return a;
    }
    static PixelArt.Vision model;
    static void probe(int[][] a,String name) {
        int[] v=new int[3600];
        for(int i=0;i<3600;i++) v[i]=a[i/60][i%60]&0xffffff;
        PixelArt.Subject s=new PixelArt.Subject(v);
        long start=System.nanoTime();
        float[] emb=model.encode(s);
        System.out.println(name+" "+s.tint()+" "+s.count+" "+(System.nanoTime()-start)/1000000+"ms "+emb[0]);
        try(DataOutputStream out=new DataOutputStream(new FileOutputStream("build/"+name+".emb"))) {
            for(float f:emb) out.writeFloat(f);
        } catch(Exception e) {throw new RuntimeException(e);}
    }
    public static void main(String[] args) throws Exception {
        model=new PixelArt.Vision(new Export(Paths.get("open_clip_model.safetensors")));
        probe(Test.dog(0xffffff,0xffffff),"white_dog");
        probe(Test.dog(0xffffff,0x262626),"black_dog");
        probe(Test.heart(0xff0000),"red_heart");
        probe(Test.heart(0x1956ff),"blue_heart");
        int[] codes={0x1f415,0x1f429,0x1f436,0x1f408,0x1f431,0x1f34e,0x1f332,0x1f697,0x2708,0x1f3e0,0x1f355,0x1f41f,0x1f680,0x1f40e,0x1f438,0x1f47b,0x1f4a9,0x1f351,0x1f346,0x1f600};
        for(int code:codes) probe(glyph(code,0,0xffffff),Integer.toHexString(code));
    }
}
