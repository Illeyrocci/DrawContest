import java.awt.image.BufferedImage;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.security.MessageDigest;
import java.util.*;
import javax.imageio.ImageIO;

/** Development-only manifest checks and cache of actual Java encoder output. */
class AccuracyCorpus {
    static final String HEADER = QuickDraw60.HEADER;
    static final int DIMENSION = 512;

    static final class Row {
        final String split, source, group, original, label, tint, transform;
        final Path image;
        String imageHash;
        String predictedTint, baselineTint;
        float[] vector;

        Row(String[] f, Path directory) throws IOException {
            split = f[0]; source = f[1]; group = f[2]; original = f[3];
            label = f[4]; tint = f[5]; transform = f[7];
            image = directory.resolve(f[6]).normalize();
            if (!image.startsWith(directory) || !image.toRealPath().startsWith(directory)
                    || !Files.isRegularFile(image))
                throw new IOException("Image must be a file within the manifest directory: " + f[6]);
        }
    }

    static List<Row> read(Path manifest) throws Exception {
        Path file = manifest.toRealPath();
        List<String> lines = Files.readAllLines(file);
        if (lines.isEmpty() || !lines.get(0).equals(HEADER)) throw new IOException("Invalid header: " + manifest);
        List<Row> rows = new ArrayList<>();
        Set<String> tints = new HashSet<>(Arrays.asList(PixelArt.Subject.COLORS));
        for (int i = 1; i < lines.size(); i++) {
            String[] fields = lines.get(i).split("\t", -1);
            if (fields.length != 8 || Arrays.asList(fields).contains("")
                    || !QuickDraw60.SPLITS.contains(fields[0]) || !fields[3].matches("[0-9a-f]{64}")
                    || !(fields[5].equals("?") || tints.contains(fields[5])))
                throw new IOException("Invalid row " + (i + 1) + " in " + manifest);
            Row row = new Row(fields, file.getParent());
            if (!row.split.equals(rows.isEmpty() ? row.split : rows.get(0).split))
                throw new IOException("Use a separate manifest for each split: " + manifest);
            row.imageHash = digest(row.image);
            rows.add(row);
        }
        if (rows.isEmpty()) throw new IOException("No samples: " + manifest);
        return rows;
    }

    static void checkSplits(List<Row> rows) throws IOException {
        Map<String, String> splits = new HashMap<>();
        for (Row row : rows) {
            recordSplit(splits, "group " + row.group, row.split);
            recordSplit(splits, "original " + row.original, row.split);
            recordSplit(splits, "image " + row.imageHash, row.split);
        }
    }

    private static void recordSplit(Map<String, String> splits, String key, String split) throws IOException {
        String previous = splits.putIfAbsent(key, split);
        if (previous != null && !previous.equals(split))
            throw new IOException("Split leakage: " + key + " occurs in " + previous + " and " + split);
    }

    static String digest(Path file) throws Exception {
        MessageDigest hash = MessageDigest.getInstance("SHA-256");
        byte[] buffer = new byte[65536];
        try (InputStream in = Files.newInputStream(file)) {
            int n;
            while ((n = in.read(buffer)) != -1) hash.update(buffer, 0, n);
        }
        return QuickDraw60.hex(hash.digest());
    }

    static PixelArt.Model model(Path weights) throws IOException {
        try (DataInputStream in = new DataInputStream(new BufferedInputStream(Files.newInputStream(weights), 65536))) {
            PixelArt.Model result = new PixelArt.Model(in);
            if (in.read() != -1) throw new IOException("Trailing weights data: " + weights);
            return result;
        }
    }

    static PixelArt.Subject image(Path image) throws IOException {
        BufferedImage input = ImageIO.read(image.toFile());
        if (input == null || input.getWidth() != 60 || input.getHeight() != 60)
            throw new IOException("Expected a 60 x 60 image: " + image);
        int[] rgb = input.getRGB(0, 0, 60, 60, null, 0, 60);
        for (int i = 0; i < rgb.length; i++) {
            if ((rgb[i] >>> 24) != 255) throw new IOException("Composite alpha before import: " + image);
            rgb[i] &= 0xffffff;
        }
        return new PixelArt.Subject(rgb);
    }

    static void embed(Path weights, PixelArt.Vision vision, Path directory, List<Row> rows) throws Exception {
        Files.createDirectories(directory);
        String version = "java-vision-v1:" + digest(weights);
        MessageDigest hash = MessageDigest.getInstance("SHA-256");
        int computed = 0;
        for (Row row : rows) {
            PixelArt.Subject subject = image(row.image);
            row.predictedTint = subject.count == 0 ? "blank" : subject.tint();
            row.baselineTint = subject.count == 0 ? "blank" : subject.tint(false);
            String key = version + "\n" + row.original + "\n" + row.transform + "\n" + row.imageHash;
            Path cached = directory.resolve(QuickDraw60.hex(hash.digest(key.getBytes(StandardCharsets.UTF_8))) + ".bin");
            if (Files.exists(cached)) {
                try (DataInputStream in = new DataInputStream(Files.newInputStream(cached))) {
                    if (!in.readUTF().equals("blank")) {
                        row.vector = new float[DIMENSION];
                        for (int j = 0; j < DIMENSION; j++) row.vector[j] = in.readFloat();
                    }
                    if (in.read() != -1) throw new IOException("Invalid cache entry: " + cached);
                }
                continue;
            }
            if (subject.count != 0) row.vector = vision.encode(subject);
            Path temporary = Files.createTempFile(directory, "embedding-", ".tmp");
            try {
                try (DataOutputStream out = new DataOutputStream(new BufferedOutputStream(Files.newOutputStream(temporary)))) {
                    out.writeUTF(row.predictedTint);
                    if (row.vector != null) for (float value : row.vector) out.writeFloat(value);
                }
                Files.move(temporary, cached, StandardCopyOption.REPLACE_EXISTING);
            } finally {
                Files.deleteIfExists(temporary);
            }
            computed++;
            if (computed % 50 == 0) System.out.printf("Encoded %d new images%n", computed);
        }
        System.out.printf("Loaded %d cached and encoded %d images%n", rows.size() - computed, computed);
    }

    public static void main(String[] args) throws Exception {
        if (args.length < 3) throw new IllegalArgumentException("pixelart.bin cache manifest.tsv [manifest.tsv ...]");
        Path weights = Paths.get(args[0]), cache = Paths.get(args[1]);
        List<Row> rows = new ArrayList<>();
        for (int i = 2; i < args.length; i++) rows.addAll(read(Paths.get(args[i])));
        checkSplits(rows);
        embed(weights, model(weights).vision, cache, rows);
    }
}
