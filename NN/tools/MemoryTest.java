import java.util.Arrays;

/** Repeated end-to-end checks for wall time and correctness. Measure process memory externally. */
class MemoryTest {
    public static void main(String[] args) {
        int[][][] images = {Test.dog(0xffffff,0xffffff), Test.heart(0x1956ff),
                            Test.dog(0xffffff,0x262626), Test.heart(0xff0000)};
        String[] labels = {"white dog","blue heart","black dog","red heart"};
        long[] ms=new long[40];
        for (int i=0;i<ms.length;i++) {
            int which=i%images.length;
            long start=System.nanoTime();
            String output=PixelArt.classify(images[which]);
            ms[i]=(System.nanoTime()-start)/1000000;
            if (!output.equals(labels[which])) throw new AssertionError("Unexpected "+output);
        }
        long cold=ms[0];
        Arrays.sort(ms);
        System.out.printf("40 calls, cold %d ms, median %.1f ms, p95 %d ms, max %d ms%n",
                cold,(ms[19]+ms[20])/2.0,ms[37],ms[39]);
        if (ms[39]>=10000) throw new AssertionError("10 second target missed");
    }
}
