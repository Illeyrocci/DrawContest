import java.nio.file.*;
class IconSet {
    public static void main(String[] args)throws Exception{
        Probe.model=new PixelArt.Vision(new Export(Paths.get("open_clip_model.safetensors")));
        for(String line:Files.readAllLines(Paths.get("tools/icons.txt"))){
            for(int cp:line.split(" ")[1].codePoints().toArray()){
                String name=Integer.toHexString(cp);
                if(!Files.exists(Paths.get("build/"+name+".emb")))Probe.probe(Probe.glyph(cp,0,0xffffff),name);
            }
        }
    }
}

