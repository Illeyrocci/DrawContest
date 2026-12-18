import java.awt.image.BufferedImage;
import java.io.*;
import java.lang.reflect.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;
import javax.imageio.ImageIO;

/** Compare the standalone copy to the maintained library; this test is not delivered. */
class InferenceOnlyParity {
    static void require(boolean value, String message) { if (!value) throw new AssertionError(message); }
    public static void main(String[] args) throws Exception {
        Class<?> translations = Class.forName("PixelArtClassifier$Translations");
        Method translate = translations.getDeclaredMethod("translate", String.class, String.class);
        translate.setAccessible(true);
        List<String> categories = new ArrayList<String>();
        try (BufferedReader in = new BufferedReader(new InputStreamReader(PixelArt.class.getResourceAsStream("classes.txt"),StandardCharsets.UTF_8))) {
            String line;
            while ((line=in.readLine()) != null) if (!line.trim().isEmpty()) categories.add(line.trim());
        }
        String[] languages = {"en","kr","ru","es","it","fr","de"};
        String[] colors = {"black","white","gray","brown","red","orange","yellow","green","cyan","blue","purple","pink","beige"};
        int variants = 0;
        for (String category : categories) for (String color : colors) for (String language : languages) {
            String english = color+" "+category;
            require(PixelArtTranslations.translate(english,language).equals(translate.invoke(null,english,language)), "Translation mismatch: "+english+"/"+language);
            variants++;
        }
        int[][][] fixtures = {Test.heart(0xd40000), Test.heart(0x1956ff),Test.dog(0xffffff,0xffffff),Test.dog(0xffffff,0x262626)};
        int predictions = 0;
        for (int[][] image : fixtures) { compare(image); predictions++; }
        if (args.length > 0) for (String file : Files.readAllLines(Paths.get(args[0]),StandardCharsets.UTF_8)) {
            if (file.trim().isEmpty()) continue;
            BufferedImage image = ImageIO.read(Paths.get(file).toFile());
            require(image.getWidth()==60 && image.getHeight()==60, "Unexpected fixture dimensions");
            int[][] rgb = new int[60][60];
            for (int y=0;y<60;y++) for (int x=0;x<60;x++) rgb[y][x]=image.getRGB(x,y);
            compare(rgb); predictions++;
        }
        Method subject = PixelArtClassifier.class.getDeclaredMethod("subject",int[][].class);
        subject.setAccessible(true);
        Method tint = Class.forName("PixelArtClassifier$Subject").getDeclaredMethod("tint");
        tint.setAccessible(true);
        int[] samples = {0x0a0a0a,0xffffff,0x909090,0x865126,0xd40000,0xff8000,0xffff00,0x00b038,0x00e4e4,0x1956ff,0x9229d6,0xff91b5,0xe8c8a4};
        for (int color : samples) {
            int[][] ring = new int[60][60];
            int bg = color==0xffffff ? 0 : 0xffffff;
            for (int y=0;y<60;y++) for (int x=0;x<60;x++) {
                boolean edge = (y==12 || y==47) && x>=12 && x<=47 || (x==12 || x==47) && y>=12 && y<=47;
                ring[y][x] = edge ? color : bg;
            }
            require(PixelArt.subject(ring).tint().equals(tint.invoke(subject.invoke(null,(Object)ring))), "Tint changed");
        }
        for (int[][] invalid : new int[][][]{null,new int[59][60],new int[60][],new int[60][61]}) {
            try { PixelArtClassifier.classify(invalid); throw new AssertionError("Invalid input accepted"); }
            catch (IllegalArgumentException expected) { }
        }
        require(PixelArtClassifier.classify(fixtures[0],"ru").equals(PixelArt.classify(fixtures[0],"ru")), "Localized inference changed");
        System.out.printf("Parity passed: %d verdict translations, %d image predictions, all 13 tint names, input checks and localized inference%n",variants,predictions);
    }
    static void compare(int[][] image) {
        int hash = Arrays.deepHashCode(image);
        require(PixelArt.classify(image).equals(PixelArtClassifier.classify(image)), "Prediction mismatch");
        require(hash==Arrays.deepHashCode(image), "Input modified");
    }
}
