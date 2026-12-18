import java.awt.image.BufferedImage;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.security.MessageDigest;
import java.util.*;
import javax.imageio.ImageIO;

/** Known interface fixtures are training regressions, never accuracy-test examples. */
class RegressionBitmaps {
    public static void main(String[] args) throws Exception {
        Path root = Paths.get(args[0]);
        Files.createDirectories(root.resolve("images"));
        List<String> lines = new ArrayList<>();
        lines.add("split\tsource\tgroup\toriginal_sha256\tobject\ttint\timage\ttransform");
        String[] names = {"red-heart", "blue-heart", "white-dog", "black-dog"};
        String[] labels = {"heart", "heart", "dog", "dog"};
        String[] tints = {"red", "blue", "white", "black"};
        int[][][] images = {Test.heart(0xffff0000), Test.heart(0x1956ff),
                            Test.dog(0xffffff,0xffffff), Test.dog(0xffffff,0x262626)};
        for (int index=0; index<images.length; index++) {
            BufferedImage image = new BufferedImage(60,60,BufferedImage.TYPE_INT_RGB);
            for (int y=0;y<60;y++) for(int x=0;x<60;x++) image.setRGB(x,y,images[index][y][x]);
            String relative="images/"+names[index]+".png";
            Path path=root.resolve(relative);
            ImageIO.write(image,"PNG",path.toFile());
            byte[] digest=MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(path));
            StringBuilder hex=new StringBuilder();
            for(byte value:digest) hex.append(String.format("%02x",value&255));
            lines.add(String.join("\t","train","known-regression","fixture-"+names[index],hex.toString(),
                                  labels[index],tints[index],relative,"known-interface-fixture-v1"));
        }
        Files.write(root.resolve("train.tsv"),lines,StandardCharsets.UTF_8);
        System.out.println("Exported four known training fixtures; excluded from accuracy denominators");
    }
}
