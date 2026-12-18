import java.util.*;
import java.util.concurrent.*;

/** Separate JVM test of concurrent first use and repeated shared-model inference. */
class ConcurrencyTest {
    public static void main(String[] args) throws Exception {
        ExecutorService pool = Executors.newFixedThreadPool(2);
        try {
            List<Callable<String>> calls = Arrays.asList(
                    () -> PixelArt.classify(Test.heart(0xff0000)),
                    () -> PixelArt.classify(Test.dog(0xffffff, 0xffffff)),
                    () -> PixelArt.classify(Test.heart(0x1956ff)),
                    () -> PixelArt.classify(Test.dog(0xffffff, 0x262626)));
            List<Future<String>> results = pool.invokeAll(calls);
            List<String> expected = Arrays.asList("red heart", "white dog", "blue heart", "black dog");
            for (int i = 0; i < expected.size(); i++) {
                if (!expected.get(i).equals(results.get(i).get()))
                    throw new AssertionError("Concurrent prediction differs for " + expected.get(i));
            }
            System.out.println("Concurrent first use and four predictions passed");
        } finally {
            pool.shutdownNow();
        }
    }
}
