import java.awt.*;
import java.awt.geom.Path2D;
import java.awt.image.BufferedImage;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.stream.Collectors;
import java.util.stream.Stream;
import javax.imageio.ImageIO;

/** Converts reviewed sprites and annotated photo instances directly to packed RGB images. */
class ImageCorpus {
    static final int BACKGROUND = 0xffffff;

    static BufferedImage read(Path path) throws IOException {
        BufferedImage image = ImageIO.read(path.toFile());
        if (image == null) throw new IOException("Unreadable image: " + path);
        return image;
    }

    static Rectangle trim(BufferedImage image) {
        int left = image.getWidth(), top = image.getHeight(), right = -1, bottom = -1;
        for (int y = 0; y < image.getHeight(); y++) {
            for (int x = 0; x < image.getWidth(); x++) {
                if ((image.getRGB(x, y) >>> 24) == 0) continue;
                left = Math.min(left, x);
                top = Math.min(top, y);
                right = Math.max(right, x);
                bottom = Math.max(bottom, y);
            }
        }
        if (right < left) throw new IllegalArgumentException("Empty subject");
        return new Rectangle(left, top, right - left + 1, bottom - top + 1);
    }

    static String save(BufferedImage input, Rectangle crop, boolean nearest, Path output, String name)
            throws IOException {
        int[][] pixels = Bitmap60.convert(input, crop.x, crop.y, crop.width, crop.height, BACKGROUND, 4, nearest);
        BufferedImage image = new BufferedImage(60, 60, BufferedImage.TYPE_INT_RGB);
        for (int y = 0; y < 60; y++) image.setRGB(0, y, 60, 1, pixels[y], 0, 60);
        String relative = "images/" + name + ".png";
        Files.createDirectories(output.resolve("images"));
        if (!ImageIO.write(image, "png", output.resolve(relative).toFile()))
            throw new IOException("PNG writer unavailable");
        return relative;
    }

    static void sprites(String[] args) throws Exception {
        if (args.length != 7) throw new IllegalArgumentException("sprites split source group directory map output.tsv");
        Path root = Paths.get(args[4]), manifest = Paths.get(args[6]), output = manifest.toAbsolutePath().getParent();
        List<String> rows = new ArrayList<>(Collections.singletonList(AccuracyCorpus.HEADER));
        for (String line : Files.readAllLines(Paths.get(args[5]))) {
            if (line.isEmpty() || line.startsWith("#")) continue;
            String[] values = line.split("\t", -1);
            if (values.length != 3 && values.length != 7) throw new IOException("Invalid sprite mapping: " + line);
            Path file = root.resolve(values[0]);
            BufferedImage image = read(file);
            String original = AccuracyCorpus.digest(file);
            if (values.length == 7) {
                int x = Integer.parseInt(values[3]), y = Integer.parseInt(values[4]);
                int w = Integer.parseInt(values[5]), h = Integer.parseInt(values[6]);
                image = image.getSubimage(x, y, w, h);
                original = QuickDraw60.hex(MessageDigest.getInstance("SHA-256")
                        .digest((original + ":" + x + "," + y + "," + w + "," + h).getBytes(StandardCharsets.UTF_8)));
            }
            // The group keeps the entire source artist or sheet in one split.
            String imagePath = save(image, trim(image), true, output, args[2] + "-" + (rows.size()));
            rows.add(String.join("\t", args[1], args[2], args[3], original, values[1], values[2],
                    imagePath, "nearest60-white-margin4"));
        }
        Files.write(manifest, rows);
    }

    static void photos(String[] args) throws Exception {
        if (args.length != 4) throw new IllegalArgumentException("photos coco8-root class-map output.tsv");
        Path dataset = Paths.get(args[1]), manifest = Paths.get(args[3]), output = manifest.toAbsolutePath().getParent();
        Map<Integer, String> classes = new TreeMap<>();
        for (String line : Files.readAllLines(Paths.get(args[2]))) {
            if (line.isEmpty() || line.startsWith("#")) continue;
            String[] values = line.split("\t", -1);
            classes.put(Integer.parseInt(values[0]), values[1]);
        }
        List<String> rows = new ArrayList<>(Collections.singletonList(AccuracyCorpus.HEADER));
        MessageDigest hash = MessageDigest.getInstance("SHA-256");
        for (String subset : Arrays.asList("train", "val")) {
            for (Path file : files(dataset.resolve("images").resolve(subset), ".jpg")) {
                BufferedImage source = read(file);
                String stem = file.getFileName().toString().replaceFirst("\\.jpg$", "");
                String original = AccuracyCorpus.digest(file);
                Path annotations = dataset.resolve("labels").resolve(subset).resolve(stem + ".txt");
                int index = 0;
                for (String line : Files.readAllLines(annotations)) {
                    index++;
                    String[] values = line.trim().split("\\s+");
                    if (values.length < 7 || values.length % 2 == 0) throw new IOException("Invalid polygon: " + annotations);
                    String label = classes.get(Integer.parseInt(values[0]));
                    if (label == null) continue;
                    Path2D polygon = new Path2D.Double();
                    polygon.moveTo(Double.parseDouble(values[1]) * source.getWidth(),
                                   Double.parseDouble(values[2]) * source.getHeight());
                    for (int i = 3; i < values.length; i += 2)
                        polygon.lineTo(Double.parseDouble(values[i]) * source.getWidth(),
                                       Double.parseDouble(values[i + 1]) * source.getHeight());
                    polygon.closePath();
                    Rectangle box = polygon.getBounds().intersection(new Rectangle(source.getWidth(), source.getHeight()));
                    if (box.width < 24 || box.height < 24) continue;
                    BufferedImage cutout = new BufferedImage(box.width, box.height, BufferedImage.TYPE_INT_ARGB);
                    int visible = 0;
                    for (int y = 0; y < box.height; y++) {
                        for (int x = 0; x < box.width; x++) {
                            if (!polygon.contains(box.x + x + 0.5, box.y + y + 0.5)) continue;
                            cutout.setRGB(x, y, source.getRGB(box.x + x, box.y + y));
                            visible++;
                        }
                    }
                    if (visible < source.getWidth() * source.getHeight() * 0.015) continue;
                    String key = QuickDraw60.hex(hash.digest((original + ":" + index).getBytes(StandardCharsets.UTF_8)));
                    String relative = save(cutout, trim(cutout), false, output, "coco-" + stem + "-" + index);
                    rows.add(String.join("\t", "train", "coco8-seg", "coco-source-" + original, key, label,
                            "?", relative, "polygon-area60-white-margin4"));
                }
            }
        }
        Files.write(manifest, rows);
    }

    static List<Path> files(Path directory, String suffix) throws IOException {
        try (Stream<Path> paths = Files.list(directory)) {
            return paths.filter(p -> p.getFileName().toString().endsWith(suffix)).sorted().collect(Collectors.toList());
        }
    }

    static void sheet(Path directory, Path output) throws IOException {
        List<Path> files = files(directory, ".png");
        if (files.isEmpty()) throw new IOException("No PNGs in " + directory);
        int cols = 10, cell = 86;
        BufferedImage sheet = new BufferedImage(cols * cell, ((files.size() + cols - 1) / cols) * cell,
                BufferedImage.TYPE_INT_RGB);
        Graphics2D g = sheet.createGraphics();
        try {
            g.setColor(new Color(0xeeeeee));
            g.fillRect(0, 0, sheet.getWidth(), sheet.getHeight());
            g.setColor(Color.BLACK);
            g.setFont(new Font(Font.MONOSPACED, Font.PLAIN, 11));
            for (int i = 0; i < files.size(); i++) {
                int x = (i % cols) * cell, y = (i / cols) * cell;
                BufferedImage item = read(files.get(i));
                double scale = 54.0 / Math.max(item.getWidth(), item.getHeight());
                g.drawImage(item, x + 12, y + 6, (int)(scale * item.getWidth()), (int)(scale * item.getHeight()), null);
                String name = files.get(i).getFileName().toString().replaceFirst("\\.png$", "").replaceFirst("^tile_", "");
                g.drawString(name.substring(0, Math.min(13, name.length())), x + 3, y + 76);
            }
        } finally {
            g.dispose();
        }
        if (!ImageIO.write(sheet, "png", output.toFile())) throw new IOException("PNG writer unavailable");
    }

    public static void main(String[] args) throws Exception {
        if (args.length == 0) throw new IllegalArgumentException("Expected sprites, photos, or sheet");
        switch (args[0]) {
            case "sprites": sprites(args); break;
            case "photos": photos(args); break;
            case "sheet": sheet(Paths.get(args[1]), Paths.get(args[2])); break;
            default: throw new IllegalArgumentException("Expected sprites, photos, or sheet");
        }
    }
}
