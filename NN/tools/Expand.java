import java.io.*;
import java.nio.file.*;
import java.util.*;

// Merge two calibrated PIX1 heads after checking that their image encoders match.
class Expand {
    static final int PREFIX=4+87849216*2;
    static void copyHead(DataInputStream in,int count,DataOutputStream out,Set<String> names) throws IOException {
        for(int i=0;i<count;i++){
            String label=in.readUTF();
            if(!names.add(label))throw new IOException("Repeated label "+label);
            out.writeUTF(label);
            for(int j=0;j<512;j++){
                float v=in.readFloat();
                if(!Float.isFinite(v))throw new IOException("Invalid weight "+label);
                out.writeFloat(v);
            }
        }
        if(in.read()!=-1)throw new IOException("Trailing data");
    }
    public static void main(String[] args)throws Exception{
        Path dest=Paths.get(args[2]);
        Path tmp=Files.createTempFile(dest.toAbsolutePath().getParent(),"expanded",".tmp");
        Set<String> names=new LinkedHashSet<>();
        try {
            try(DataInputStream a=new DataInputStream(new BufferedInputStream(Files.newInputStream(Paths.get(args[0]))));
                DataInputStream b=new DataInputStream(new BufferedInputStream(Files.newInputStream(Paths.get(args[1]))));
                DataOutputStream out=new DataOutputStream(new BufferedOutputStream(Files.newOutputStream(tmp)))) {
                if(a.readInt()!=0x50495831 || b.readInt()!=0x50495831)throw new IOException("Expected PIX1 files");
                out.writeInt(0x50495831);
                byte[] x=new byte[65536],y=new byte[65536];
                for(int left=PREFIX-4;left>0;left-=x.length){
                    int len=Math.min(left,x.length);
                    a.readFully(x,0,len);b.readFully(y,0,len);
                    if(!Arrays.equals(x,y))throw new IOException("Image weights differ");
                    out.write(x,0,len);
                }
                int na=a.readUnsignedShort(),nb=b.readUnsignedShort();
                if(na+nb>65535)throw new IOException("Too many classes");
                out.writeShort(na+nb);
                copyHead(a,na,out,names);copyHead(b,nb,out,names);
            }
            Files.move(tmp,dest,StandardCopyOption.REPLACE_EXISTING);
            Files.write(Paths.get(args[3]),names);
            System.out.println(names.size()+" classes in "+Files.size(dest)+" bytes");
        } finally { Files.deleteIfExists(tmp); }
    }
}
