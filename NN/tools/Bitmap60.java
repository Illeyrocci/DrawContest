import java.awt.image.BufferedImage;
import java.io.File;
import java.io.IOException;
import javax.imageio.ImageIO;
import java.util.Arrays;

/** Development only. Area integration over a crop, or nearest-neighbor sampling.
 * Pass a transparent cutout to isolate the object. For an opaque photo the crop
 * still includes any background inside the box. No foreground detection here.
 */
class Bitmap60 {
    static int mix(int c,int bg,int shift) {
        int a=c>>>24;
        return ((c>>shift&255)*a+(bg>>shift&255)*(255-a)+127)/255;
    }
    static int[][] convert(BufferedImage im,int x,int y,int w,int h,int bg,int margin,boolean nearest) {
        if(im==null || x<0 || y<0 || w<=0 || h<=0 || x>im.getWidth()-w || y>im.getHeight()-h ||
                margin<0 || margin>=30)throw new IllegalArgumentException("Invalid crop or margin");
        int size=60-2*margin;
        int dw=Math.max(1,(int)Math.round(size*(double)w/Math.max(w,h)));
        int dh=Math.max(1,(int)Math.round(size*(double)h/Math.max(w,h)));
        int[][] dst=new int[60][60];
        for(int[] row:dst) Arrays.fill(row,bg&0xffffff);
        for(int j=0;j<dh;j++)for(int i=0;i<dw;i++){
            double l=(double)i*w/dw,r=(double)(i+1)*w/dw;
            double t=(double)j*h/dh,b=(double)(j+1)*h/dh;
            double red=0,green=0,blue=0,sum=0;
            if(nearest) {
                l=Math.floor((l+r)/2);r=l+1;
                t=Math.floor((t+b)/2);b=t+1;
            }
            for(int v=(int)t;v<b;v++)for(int u=(int)l;u<r;u++){
                double area=(Math.min(u+1,r)-Math.max(u,l))*(Math.min(v+1,b)-Math.max(v,t));
                int c=im.getRGB(x+u,y+v);
                red+=area*mix(c,bg,16);green+=area*mix(c,bg,8);blue+=area*mix(c,bg,0);
                sum+=area;
            }
            dst[(60-dh)/2+j][(60-dw)/2+i]=(int)Math.round(red/sum)<<16 |
                    (int)Math.round(green/sum)<<8 | (int)Math.round(blue/sum);
        }
        return dst;
    }
    public static void main(String[] args)throws Exception {
        if(args.length==0) {
            BufferedImage test=new BufferedImage(600,600,BufferedImage.TYPE_INT_ARGB);
            for(int y=0;y<600;y++)test.setRGB(100,y,0xff000000);
            int a=convert(test,0,0,600,600,0xffffff,0,true)[30][10];
            int b=convert(test,0,0,600,600,0xffffff,0,false)[30][10];
            System.out.printf("Black line, white background. Nearest #%06X, area #%06X%n",a,b);
            if(a!=0xffffff || b!=0xe6e6e6)throw new AssertionError();
            test.setRGB(10,10,0xffff0000);
            int[][] narrow=convert(test,10,10,1,2,0x0000ff,4,false);
            if(narrow[4][17]!=0xff0000 || narrow[4][16]!=255 || narrow[55][17]!=255)throw new AssertionError();
            return;
        }
        if(args.length!=9 || !(args[6].equals("area") || args[6].equals("nearest")))
            throw new IllegalArgumentException("input output.png x y width height area|nearest backgroundHex margin");
        BufferedImage im=ImageIO.read(new File(args[0]));
        int[][] pixels=convert(im,Integer.parseInt(args[2]),Integer.parseInt(args[3]),
                Integer.parseInt(args[4]),Integer.parseInt(args[5]),Integer.parseInt(args[7],16),
                Integer.parseInt(args[8]),args[6].equals("nearest"));
        BufferedImage result=new BufferedImage(60,60,BufferedImage.TYPE_INT_RGB);
        for(int i=0;i<60;i++)result.setRGB(0,i,60,1,pixels[i],0,60);
        File out=new File(args[1]);
        if(out.exists())throw new IOException("Choose a new output path");
        if(!ImageIO.write(result,"png",out))throw new IOException("PNG writer unavailable");
    }
}
