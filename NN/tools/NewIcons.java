import java.io.*;
import java.nio.file.*;
import java.awt.Font;
import java.util.*;
/** Evaluation only. The font is provided by Windows. */
class NewIcons {
    public static void main(String[] args)throws Exception {
        Font f=Font.createFont(0,new File("C:/Windows/Fonts/seguiemj.ttf"));
        int hit=0,count=0;
        Set<String> labels=new HashSet<>(Files.readAllLines(Paths.get("expanded/classes.txt")));
        for(String row:Files.readAllLines(Paths.get("tools/new-icons.txt"))) {
            String[] parts=row.split(" ");
            String name=parts[0].replace('_',' ');
            if(!labels.contains(name))throw new IOException("Absent class "+name);
            int cp=parts[1].codePointAt(0);
            if(!f.canDisplay(cp))continue;
            int[][] rgb=Probe.glyph(cp,0,0xffffff);
            String output=PixelArt.classify(rgb);
            if(output.equals("blank"))continue;
            String pred=output.substring(output.indexOf(' ')+1);
            count++;
            if(name.equals(pred))hit++;
            System.out.printf("%s\t%s%n",name,pred);
        }
        System.out.printf("correct %d/%d%n",hit,count);
    }
}
