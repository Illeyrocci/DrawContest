import java.io.*;
import java.nio.file.*;

// Adjust only the class vectors, leaving the vision tower unchanged.
// args: source.bin mean.dat coefficient destination.bin
class Calibrate {
    public static void main(String[] args) throws Exception {
        float[] mean=new float[512];
        try (DataInputStream in=new DataInputStream(Files.newInputStream(Paths.get(args[1])))) {
            for(int i=0;i<512;i++) mean[i]=in.readFloat();
        }
        float strength=Float.parseFloat(args[2]);
        Path dest=Paths.get(args[3]);
        Path tmp=Files.createTempFile(dest.toAbsolutePath().getParent(),"calibration",".tmp");
        try {
            Files.copy(Paths.get(args[0]),tmp,StandardCopyOption.REPLACE_EXISTING);
            calibrate(tmp,mean,strength);
            Files.move(tmp,dest,StandardCopyOption.REPLACE_EXISTING);
        } finally {Files.deleteIfExists(tmp);}
    }
    static void calibrate(Path tmp,float[] mean,float strength)throws IOException {
        try(RandomAccessFile f=new RandomAccessFile(tmp.toFile(),"rw")) {
            if (f.readInt()!=0x50495831) throw new IOException("Bad model magic");
            f.seek(4+2L*87849216); // count of vision weights, checked against file end below
            int n=f.readUnsignedShort();
            for(int i=0;i<n;i++){
                f.readUTF();
                long start=f.getFilePointer();
                float[] w=new float[512];
                float dot=0;
                for(int j=0;j<512;j++) {w[j]=f.readFloat();dot+=w[j]*mean[j];}
                f.seek(start);
                for(int j=0;j<512;j++) f.writeFloat(w[j]-strength*dot*mean[j]);
            }
            if(f.getFilePointer()!=f.length())throw new IOException("Unexpected size");
        }
    }
}
