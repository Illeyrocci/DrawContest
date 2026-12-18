import java.awt.BasicStroke;
import java.awt.Color;
import java.awt.Graphics2D;
import java.awt.geom.Path2D;
import java.awt.image.BufferedImage;
import java.io.*;
import java.nio.file.*;
import java.security.MessageDigest;
import java.util.*;
import javax.imageio.ImageIO;

/** Development import of Google's Quick, Draw! simplified vector binary files. */
class QuickDraw60 {
    static final String HEADER = "split\tsource\tgroup\toriginal_sha256\tobject\ttint\timage\ttransform";
    static final List<String> SPLITS = Arrays.asList("train", "dev", "test");
    static final Set<String> DEV = new HashSet<>(Arrays.asList("GB", "FR", "CA", "ES", "PL", "TR", "NZ"));
    static final Set<String> TEST = new HashSet<>(Arrays.asList("AU", "BR", "DE", "IN", "JP", "RU", "MX", "SE"));
    static final int MAX_RECORDS = 4096;

    static int read16(DataInputStream in) throws IOException {
        int low = in.readUnsignedByte();
        return low | in.readUnsignedByte() << 8;
    }

    static String hex(byte[] bytes) {
        char[] alphabet = "0123456789abcdef".toCharArray();
        char[] encoded = new char[bytes.length * 2];
        for (int i = 0; i < bytes.length; i++) {
            encoded[2*i] = alphabet[(bytes[i] & 255) >>> 4];
            encoded[2*i+1] = alphabet[bytes[i] & 15];
        }
        return new String(encoded);
    }

    static final class Drawing {
        final long key;
        final String country;
        final byte[][] x, y;

        Drawing(long key, DataInputStream in) throws IOException {
            this.key = key;
            country = new String(new char[]{(char) in.readUnsignedByte(), (char) in.readUnsignedByte()});
            in.readUnsignedByte(); // Keep both recognized and unrecognized submissions.
            in.readInt(); // Timestamp is not needed for this split.
            int strokes = read16(in);
            x = new byte[strokes][];
            y = new byte[strokes][];
            for (int i = 0; i < strokes; i++) {
                int size = read16(in);
                x[i] = new byte[size];
                y[i] = new byte[size];
                in.readFully(x[i]);
                in.readFully(y[i]);
            }
        }

        String sha(MessageDigest hash) {
            for (int i = 0; i < x.length; i++) {
                int n = x[i].length;
                hash.update((byte) (n >>> 8));
                hash.update((byte) n);
                hash.update(x[i]);
                hash.update(y[i]);
            }
            return hex(hash.digest());
        }

        BufferedImage render() {
            int left = 255, top = 255, right = 0, bottom = 0;
            for (int i = 0; i < x.length; i++) {
                for (int j = 0; j < x[i].length; j++) {
                    int px = x[i][j] & 255, py = y[i][j] & 255;
                    left = Math.min(left, px);
                    top = Math.min(top, py);
                    right = Math.max(right, px);
                    bottom = Math.max(bottom, py);
                }
            }
            int side = Math.max(right-left, bottom-top);
            if (side <= 0) throw new IllegalArgumentException("Degenerate drawing " + key);
            double scale = 50.0 / side;
            BufferedImage image = new BufferedImage(60, 60, BufferedImage.TYPE_INT_RGB);
            Graphics2D graphics = image.createGraphics();
            try {
                graphics.setColor(Color.WHITE);
                graphics.fillRect(0, 0, 60, 60);
                graphics.setColor(Color.BLACK);
                graphics.setStroke(new BasicStroke(2, BasicStroke.CAP_ROUND, BasicStroke.JOIN_ROUND));
                for (int i = 0; i < x.length; i++) {
                    if (x[i].length == 0) continue;
                    double px = 30 + ((x[i][0] & 255) - (left + right) / 2.0) * scale;
                    double py = 30 + ((y[i][0] & 255) - (top + bottom) / 2.0) * scale;
                    if (x[i].length == 1) {
                        graphics.fillOval((int)Math.round(px) - 1, (int)Math.round(py) - 1, 2, 2);
                        continue;
                    }
                    Path2D path = new Path2D.Double();
                    path.moveTo(px, py);
                    for (int j = 1; j < x[i].length; j++) {
                        path.lineTo(30 + ((x[i][j] & 255) - (left + right) / 2.0) * scale,
                                    30 + ((y[i][j] & 255) - (top + bottom) / 2.0) * scale);
                    }
                    graphics.draw(path);
                }
            } finally {
                graphics.dispose();
            }
            return image;
        }
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 6)
            throw new IllegalArgumentException("downloads pilot.tsv output trainPerClass devPerClass testPerClass");
        Path downloads = Paths.get(args[0]), output = Paths.get(args[2]);
        int[] quotas = {Integer.parseInt(args[3]), Integer.parseInt(args[4]), Integer.parseInt(args[5])};
        Path images = Files.createDirectories(output.resolve("images"));
        MessageDigest hash = MessageDigest.getInstance("SHA-256");
        Map<String, List<String>> rows = new LinkedHashMap<>();
        for (String split : SPLITS) rows.put(split, new ArrayList<>(Collections.singletonList(HEADER)));
        Set<String> originals = new HashSet<>();
        for (String line : Files.readAllLines(Paths.get(args[1]))) {
            if (line.isEmpty() || line.startsWith("#")) continue;
            String[] fields = line.split("\t", -1);
            if (fields.length != 3 || !(fields[2].equals("fit") || fields[2].equals("control")))
                throw new IOException("Invalid mapping: " + line);
            String category = fields[0], label = fields[1];
            int[] remaining = quotas.clone();
            if (fields[2].equals("control")) remaining[0] = 0;
            Path input = downloads.resolve(category + ".bin");
            try (DataInputStream in = new DataInputStream(new BufferedInputStream(Files.newInputStream(input)))) {
                List<Drawing> pool = new ArrayList<>();
                for (int i = 0; i < MAX_RECORDS; i++) {
                    if (in.available() == 0) break;
                    pool.add(new Drawing(Long.reverseBytes(in.readLong()), in));
                }
                // Use a fixed pseudorandom order instead of the provider's submission order.
                pool.sort(Comparator.comparingLong(d -> mix(d.key)));
                for (Drawing drawing : pool) {
                    if (!drawing.country.matches("[A-Z]{2}")) continue;
                    int split = TEST.contains(drawing.country) ? 2 : DEV.contains(drawing.country) ? 1 : 0;
                    if (remaining[split] == 0) continue;
                    String original = drawing.sha(hash);
                    if (originals.contains(original)) continue;
                    BufferedImage image;
                    try {
                        image = drawing.render();
                    } catch (IllegalArgumentException invalid) {
                        continue;
                    }
                    String filename = category.replace(' ', '_') + "-" + Long.toUnsignedString(drawing.key) + ".png";
                    if (!ImageIO.write(image, "png", images.resolve(filename).toFile()))
                        throw new IOException("PNG writer unavailable");
                    rows.get(SPLITS.get(split)).add(String.join("\t", SPLITS.get(split), "quickdraw",
                            "quickdraw-country-" + drawing.country, original, label, "black",
                            "images/" + filename, "quickdraw-vector60-v1"));
                    originals.add(original);
                    remaining[split]--;
                    if (remaining[0] + remaining[1] + remaining[2] == 0) break;
                }
            }
            if (remaining[0] + remaining[1] + remaining[2] != 0)
                throw new IOException("Insufficient distinct samples for " + category + ": " + Arrays.toString(remaining));
            System.out.println(category + " -> " + label);
        }
        for (String split : SPLITS) Files.write(output.resolve(split + ".tsv"), rows.get(split));
    }

    private static long mix(long key) {
        key = (key ^ (key >>> 30)) * 0xbf58476d1ce4e5b9L;
        key = (key ^ (key >>> 27)) * 0x94d049bb133111ebL;
        return key ^ (key >>> 31);
    }
}
