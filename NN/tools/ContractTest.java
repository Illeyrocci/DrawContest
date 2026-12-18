import java.io.*;
import java.nio.file.*;
import java.util.*;

/** Regression checks for input handling, model export, tint coverage and split leakage. */
class ContractTest {
    static void require(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }

    public static void main(String[] args) throws Exception {
        if (args.length < 3 || args.length > 4)
            throw new IllegalArgumentException("baseline.bin candidate.bin manifest.tsv [--trained-encoder]");
        boolean trainedEncoder = args.length == 4 && args[3].equals("--trained-encoder");
        require(args.length == 3 || trainedEncoder, "Unknown verification option");
        AccuracyHead.Head original = AccuracyHead.readHead(Paths.get(args[0]));
        AccuracyHead.Head candidate = AccuracyHead.readHead(Paths.get(args[1]));
        require(candidate.labels.length >= 800, "Vocabulary too small");
        require(new HashSet<String>(Arrays.asList(candidate.labels)).size() == candidate.labels.length,
                "Duplicate output categories");
        require(candidate.vocabulary.containsAll(AccuracyHead.ANATOMY), "Anatomy categories lost");
        require(!candidate.vocabulary.contains("blank"), "Blank counted as an object");
        require(candidate.vocabulary.contains("dog"), "Broad dog category lost");
        for (String breed : Arrays.asList("poodle", "pudel", "spaniel", "bulldog", "puppy", "pug dog", "shepherd dog"))
            require(!candidate.vocabulary.contains(breed), "Dog breed remains a separate category: " + breed);
        for (int rgb = 0; rgb <= 0xffffff; rgb++) {
            int tint = PixelArt.Subject.colorIndex(rgb);
            require(tint >= 0 && tint < 13, "Unmapped RGB color");
        }

        // Frozen-head candidates retain the encoder byte for byte. A deliberately
        // fine-tuned encoder is checked separately against exported Java features.
        if (!trainedEncoder) try (DataInputStream a = new DataInputStream(new BufferedInputStream(Files.newInputStream(Paths.get(args[0]))));
             DataInputStream b = new DataInputStream(new BufferedInputStream(Files.newInputStream(Paths.get(args[1]))))) {
            a.readInt();
            b.readInt();
            byte[] left = new byte[65536], right = new byte[65536];
            for (long remaining = AccuracyHead.VISION_BYTES; remaining != 0;) {
                int n = (int)Math.min(remaining, left.length);
                a.readFully(left, 0, n);
                b.readFully(right, 0, n);
                for (int i = 0; i < n; i++) require(left[i] == right[i], "Vision weights changed");
                remaining -= n;
            }
        }
        List<AccuracyCorpus.Row> rows = AccuracyCorpus.read(Paths.get(args[2]));
        AccuracyCorpus.checkSplits(rows);
        AccuracyCorpus.Row row = rows.get(0);
        String[] duplicate = {"test", row.source, row.group, row.original, row.label, row.tint,
                row.image.getFileName().toString(), row.transform};
        AccuracyCorpus.Row leaked = new AccuracyCorpus.Row(duplicate, row.image.getParent().toRealPath());
        leaked.imageHash = row.imageHash;
        try {
            AccuracyCorpus.checkSplits(Arrays.asList(row, leaked));
            throw new AssertionError("Split leakage accepted");
        } catch (IOException expected) {
            require(expected.getMessage().contains("leakage"), "Unexpected exception");
        }

        PixelArt.Model runtime = AccuracyCorpus.model(Paths.get(args[1]));
        for (int i = 0; i < Math.min(rows.size(), 12); i++) {
            PixelArt.Subject subject = AccuracyCorpus.image(rows.get(i).image);
            float[] vector = runtime.vision.encode(subject);
            require(runtime.predict(vector).equals(candidate.predict(vector)), "Affine head export changed predictions");
        }
        System.out.printf("Passed RGB sweep, %d labels, anatomy, broad dog category, %s, split rejection and head parity%n",
                candidate.labels.length, trainedEncoder ? "trained encoder reading" : "encoder identity");
    }
}
