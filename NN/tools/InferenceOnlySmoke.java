import java.lang.reflect.*;
import java.util.*;

/** Run using only compiled inference-only source and pixelart.bin on the classpath. */
class InferenceOnlySmoke {
    static void require(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }
    public static void main(String[] args) {
        int[][] pixels = new int[60][60];
        for (int[] row : pixels) Arrays.fill(row, 0xffffff);
        String[] heart = {"..xxx...xxx..",".xxxxx.xxxxx.","xxxxxxxxxxxxx","xxxxxxxxxxxxx",
            "xxxxxxxxxxxxx",".xxxxxxxxxxx.","..xxxxxxxxx..","...xxxxxxx...","....xxxxx....",
            ".....xxx.....","......x......"};
        for (int y=0;y<heart.length;y++) for (int x=0;x<heart[y].length();x++) if (heart[y].charAt(x)=='x')
            for (int dy=0;dy<4;dy++) for (int dx=0;dx<4;dx++) pixels[8+y*4+dy][4+x*4+dx]=0xd40000;
        int hash = Arrays.deepHashCode(pixels);
        long start = System.nanoTime();
        require(PixelArtClassifier.classify(pixels).equals("red heart"), "English result");
        require(PixelArtClassifier.classify(pixels,"en").equals("red heart"), "English overload");
        require(PixelArtClassifier.classify(pixels,"ru").equals("сердце (цвет: красный)"), "Russian result");
        require(PixelArtClassifier.classify(pixels,"kr").equals("심장 (색상: 빨간색)"), "Korean result");
        require(Arrays.deepHashCode(pixels)==hash, "Input changed");
        require(PixelArtClassifier.classify(new int[60][60]).equals("blank"), "Blank result");
        int publicMethods = 0;
        for (Method method : PixelArtClassifier.class.getDeclaredMethods()) if (Modifier.isPublic(method.getModifiers())) {
            require(method.getName().equals("classify") && Modifier.isStatic(method.getModifiers()), "Unexpected public API");
            publicMethods++;
        }
        require(publicMethods==2, "Expected only two classify overloads");
        System.out.printf("Standalone source-only smoke passed: English, Russian, Korean, blank, immutable input and classify-only API (%.2f s)%n",
                (System.nanoTime()-start)/1e9);
    }
}
