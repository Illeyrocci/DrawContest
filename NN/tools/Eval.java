import java.io.*;
import java.nio.file.*;
import java.util.*;
class Eval {
    static float dot(float[] a,float[] b){
        float s=0; for(int i=0;i<512;i++)s+=a[i]*b[i];return s;
    }
    static float[] read(String name)throws Exception {
        float[] v=new float[512];
        try(DataInputStream in=new DataInputStream(new FileInputStream("build/"+name+".emb"))) {
            for(int i=0;i<512;i++)v[i]=in.readFloat();
        }
        return v;
    }
    public static void main(String[] args)throws Exception{
        PixelArt.Model m=new PixelArt.Model(new DataInputStream(new BufferedInputStream(new FileInputStream(args[0]))));
        Map<String,String> labels=new LinkedHashMap<>();
        for(String line:Files.readAllLines(Paths.get("tools/icons.txt"))) {
            for(int cp:line.split(" ")[1].codePoints().toArray()) {
                String key=Integer.toHexString(cp);
                if(Files.exists(Paths.get("build/"+key+".emb")))labels.put(key,line.split(" ")[0].replace('_',' '));
            }
        }
        int n=labels.size();
        float[] avg=new float[512];
        for(String k:labels.keySet()){
            float[] v=read(k); for(int i=0;i<512;i++)avg[i]+=v[i]/n;
        }
        System.out.println("icons "+n+" mean embedding norm "+Math.sqrt(dot(avg,avg)));
        for(String k:new String[]{"white_dog","black_dog","blue_heart","red_heart"})labels.put(k,k.split("_")[1]);
        for(float weight:new float[]{0f,0.25f,0.5f,0.75f,1f}){
            int hit=0;
            String sample="";
            for(String k:labels.keySet()){
                float[] v=read(k);
                float mx=-999;
                String winner="";
                for(int i=0;i<m.names.length;i++) {
                    float score=dot(v,m.vectors[i])+m.biases[i]-weight*dot(avg,m.vectors[i]);
                    if(score>mx){mx=score;winner=m.names[i];}
                }
                if(labels.get(k).equals(winner))hit++;
                if(k.contains("_")||labels.get(k).equals("dog"))sample+=" "+k+"="+winner;
            }
            System.out.println(weight+" "+hit+"/"+labels.size()+sample);
        }
        try(DataOutputStream out=new DataOutputStream(new FileOutputStream("build/mean.dat"))) {
            for(float f:avg)out.writeFloat(f);
        }
    }
}

