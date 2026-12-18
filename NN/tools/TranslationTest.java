import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;

/** Full dictionary coverage plus inference invariance across every supported language. */
class TranslationTest {
    static void require(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }

    public static void main(String[] args) throws Exception {
        String[] languages = {"kr", "ru", "es", "it", "fr", "de"};
        String[] colors = {"black", "white", "gray", "brown", "red", "orange", "yellow", "green", "cyan", "blue", "purple", "pink", "beige"};
        List<String> categories = new ArrayList<String>();
        try (BufferedReader reader = new BufferedReader(new InputStreamReader(
                PixelArt.class.getResourceAsStream("classes.txt"), StandardCharsets.UTF_8))) {
            String line;
            while ((line=reader.readLine()) != null) if (!line.trim().isEmpty()) categories.add(line.trim());
        }
        require(categories.size() >= 800, "Model category count");
        require(PixelArtTranslations.categoryCount() == 1800, "Expected 1800 translated categories");
        int checked = 0;
        for (String category : categories) {
            require(PixelArtTranslations.hasCategory(category), "Missing translations for " + category);
            for (String color : colors) {
                String english = color + " " + category;
                require(english.equals(PixelArtTranslations.translate(english,"en")), "English changed");
                for (String language : languages) {
                    String local = PixelArtTranslations.translate(english,language);
                    require(local != null && !local.equals(english) && local.contains(": "), "Missing translated verdict: " + language + "/" + english);
                    require(local.indexOf('\ufffd') < 0, "Broken Unicode encoding");
                    checked++;
                }
            }
        }
        require("собака (цвет: белый)".equals(PixelArtTranslations.translate("white dog","ru")), "Russian dog");
        require("개 (색상: 흰색)".equals(PixelArtTranslations.translate("white dog","kr")), "Korean dog");
        require("arancia (colore: arancione)".equals(PixelArtTranslations.translate("orange orange","it")), "Color/fruit ambiguity");
        require("линейка (цвет: красный)".equals(PixelArtTranslations.translate("red ruler","ru")), "Object sense");
        require("Feder (Farbe: rot)".equals(PixelArtTranslations.translate("red spring","de")), "Mechanical spring");
        int[][][] fixtures = {Test.heart(0xd40000), Test.dog(0xffffff,0xffffff), Test.dog(0xffffff,0x262626)};
        for (int[][] pixels : fixtures) {
            int hash = Arrays.deepHashCode(pixels);
            String english = PixelArt.classify(pixels);
            require(english.equals(PixelArt.classify(pixels,"en")), "Explicit en changed inference");
            require(english.equals(PixelArt.classify(pixels,(String)null)), "Null default");
            require(english.equals(PixelArt.classify(pixels,"  ")), "Empty default");
            for (String language : languages) {
                require(PixelArtTranslations.translate(english,language).equals(PixelArt.classify(pixels,language)), "Language affected inference: " + language);
            }
            require(Arrays.deepHashCode(pixels) == hash, "Input mutated");
            require(english.equals(PixelArt.classify(pixels)), "English changed after translation");
        }
        int[][] blank = new int[60][60];
        for (String language : languages) require(!PixelArt.classify(blank,language).equals("blank"), "Missing blank translation");
        require(PixelArt.classify(blank,"kr").equals(PixelArt.classify(blank,"ko")), "Korean alias");
        require(PixelArt.classify(blank,"ru").equals(PixelArt.classify(blank," RU ")), "Case/whitespace normalization");
        try {
            PixelArt.classify(blank,"xx");
            throw new AssertionError("Unknown language accepted");
        } catch (IllegalArgumentException expected) { }
        System.out.printf("Passed %d translated verdicts, %d model categories, all 13 colors, Unicode, defaults and inference invariance%n", checked, categories.size());
    }
}
