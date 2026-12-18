import java.io.*;
import java.nio.file.*;
import java.util.*;

/** Exports exact Java image features for validating the development GPU implementation. */
class BridgeGolden {
    public static void main(String[] args) throws Exception {
        if (args.length != 3) throw new IllegalArgumentException("model.bin manifest.tsv output.bin");
        PixelArt.Model model = AccuracyCorpus.model(Paths.get(args[0]));
        List<AccuracyCorpus.Row> rows = AccuracyCorpus.read(Paths.get(args[1]));
        try (DataOutputStream out = new DataOutputStream(Files.newOutputStream(Paths.get(args[2])))) {
            int count = Math.min(12, rows.size());
            out.writeInt(count);
            for (int i = 0; i < count; i++) {
                out.writeUTF(rows.get(i).image.toString());
                float[] vector = model.vision.encode(AccuracyCorpus.image(rows.get(i).image));
                for (float value : vector) out.writeFloat(value);
            }
        }
        System.out.println("Exported Java parity features");
    }
}
