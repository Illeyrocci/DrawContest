import java.io.*;
import java.nio.file.*;
import java.util.*;

/** Fits and compares offline scoring heads with the original image encoder frozen. */
class AccuracyHead {
    static final int DIM = AccuracyCorpus.DIMENSION;
    static final long VISION_BYTES = 2L * 87849216;
    static final int[] VOCABULARIES = {1800, 1500, 1200, 1000, 800};
    static final Set<String> ANATOMY = new HashSet<>(Arrays.asList(
            "eye", "ear", "nose", "mouth", "lips", "tongue", "tooth", "teeth", "brain",
            "anatomical heart", "lungs", "bone", "foot", "leg", "arm", "hand", "fist",
            "mustache", "beard", "hair", "ass", "dick", "breasts", "vulva", "intestines",
            "liver", "kidney", "stomach", "skeleton", "spine", "rib cage", "skull",
            "head", "bald head", "neck", "shoulder", "elbow", "knee", "torso", "finger", "fingernail"));

    static final class Head {
        final String[] labels;
        final float[][] weights;
        final float[] biases;
        final Set<String> vocabulary;

        Head(String[] labels, float[][] weights, float[] biases) {
            this.labels = labels;
            this.weights = weights;
            this.biases = biases;
            vocabulary = new HashSet<>(Arrays.asList(labels));
            if (vocabulary.size() != labels.length) throw new IllegalArgumentException("Duplicate label");
        }

        String predict(float[] feature) {
            if (feature == null) return "blank";
            int best = 0;
            float high = -Float.MAX_VALUE;
            for (int i = 0; i < labels.length; i++) {
                float score = dot(feature, weights[i]) + biases[i];
                if (score > high) { high = score; best = i; }
            }
            return labels[best];
        }

        Head limit(int count) {
            if (count == labels.length) return this;
            String[] names = new String[count];
            float[][] vectors = new float[count][];
            float[] offsets = new float[count];
            int anatomyLater = 0;
            for (String label : labels) if (ANATOMY.contains(label)) anatomyLater++;
            int written = 0;
            for (int i = 0; i < labels.length; i++) {
                if (ANATOMY.contains(labels[i])) anatomyLater--;
                else if (written >= count - anatomyLater) continue;
                names[written] = labels[i];
                vectors[written] = weights[i];
                offsets[written++] = biases[i];
            }
            if (written != count) throw new IllegalArgumentException("Invalid vocabulary size " + count);
            return new Head(names, vectors, offsets);
        }
    }

    static float dot(float[] a, float[] b) {
        float result = 0;
        for (int i = 0; i < DIM; i++) result += a[i] * b[i];
        return result;
    }

    static final class Training {
        final float[] mean = new float[DIM];
        final Map<String, float[]> prototypes = new TreeMap<>();
        final Map<String, float[]> ridge = new TreeMap<>();
        final Map<String, float[]> discriminants = new TreeMap<>();
        final Map<String, Float> intercepts = new TreeMap<>();

        Training(List<AccuracyCorpus.Row> samples, Head original) {
            // Collapse any augmented rows to one vector per original before fitting.
            Map<String, List<AccuracyCorpus.Row>> originals = new LinkedHashMap<>();
            for (AccuracyCorpus.Row sample : samples) {
                if (sample.vector == null || !original.vocabulary.contains(sample.label))
                    throw new IllegalArgumentException("Invalid training label or blank image: " + sample.image);
                originals.computeIfAbsent(sample.original, key -> new ArrayList<>()).add(sample);
            }
            Map<String, List<float[]>> classes = new TreeMap<>();
            for (List<AccuracyCorpus.Row> views : originals.values()) {
                String label = views.get(0).label;
                float[] pooled = new float[DIM];
                for (AccuracyCorpus.Row view : views) {
                    if (!view.label.equals(label)) throw new IllegalArgumentException("Conflicting labels for " + view.image);
                    for (int j = 0; j < DIM; j++) pooled[j] += view.vector[j] / views.size();
                }
                classes.computeIfAbsent(label, key -> new ArrayList<>()).add(pooled);
                for (int j = 0; j < DIM; j++) mean[j] += pooled[j] / originals.size();
            }

            double[][] covariance = new double[DIM][DIM];
            for (List<float[]> vectors : classes.values()) {
                for (float[] vector : vectors) {
                    for (int j = 0; j < DIM; j++) {
                        double scaled = (vector[j] - mean[j]) / (vectors.size() * (double) classes.size());
                        for (int k = 0; k <= j; k++) covariance[j][k] += scaled * (vector[k] - mean[k]);
                    }
                }
            }
            // Identity regularization protects directions underrepresented in the sketch sample.
            for (int j = 0; j < DIM; j++) covariance[j][j] += 0.003;
            cholesky(covariance);
            double totalNorm = 0;
            for (Map.Entry<String, List<float[]>> entry : classes.entrySet()) {
                float[] average = new float[DIM];
                for (float[] vector : entry.getValue())
                    for (int j = 0; j < DIM; j++) average[j] += (vector[j] - mean[j]) / entry.getValue().size();
                float[] linear = solve(covariance, average);
                discriminants.put(entry.getKey(), linear.clone());
                intercepts.put(entry.getKey(), -0.5f * dot(linear, average) - dot(linear, mean));
                totalNorm += Math.sqrt(dot(linear, linear));
                PixelArt.normalize(average);
                PixelArt.normalize(linear);
                prototypes.put(entry.getKey(), average);
                ridge.put(entry.getKey(), linear);
            }
            float scale = (float)(classes.size() / totalNorm);
            for (String label : discriminants.keySet()) {
                float[] vector = discriminants.get(label);
                for (int j = 0; j < DIM; j++) vector[j] *= scale;
                intercepts.put(label, intercepts.get(label) * scale);
            }
        }

        Head discriminant(Head original, float strength, float offset) {
            float[][] weights = new float[original.labels.length][];
            float[] biases = original.biases.clone();
            for (int i = 0; i < weights.length; i++) {
                float[] learned = discriminants.get(original.labels[i]);
                weights[i] = original.weights[i];
                if (learned == null) continue;
                weights[i] = weights[i].clone();
                for (int j = 0; j < DIM; j++) weights[i][j] += strength * learned[j];
                biases[i] += strength * (intercepts.get(original.labels[i]) - offset);
            }
            return new Head(original.labels, weights, biases);
        }

        Head blend(Head original, float centering, Map<String, float[]> learned, float strength, float offset) {
            float[][] weights = new float[original.labels.length][];
            float[] biases = new float[weights.length];
            for (int i = 0; i < weights.length; i++) {
                float[] text = original.weights[i], image = learned.get(original.labels[i]);
                biases[i] = original.biases[i] - centering * dot(text, mean);
                if (image == null || strength == 0) {
                    weights[i] = text;
                    continue;
                }
                weights[i] = text.clone();
                for (int j = 0; j < DIM; j++) weights[i][j] += strength * image[j];
                biases[i] -= strength * (dot(image, mean) + offset);
            }
            return new Head(original.labels, weights, biases);
        }
    }

    static void cholesky(double[][] matrix) {
        for (int i = 0; i < DIM; i++) {
            for (int j = 0; j <= i; j++) {
                double value = matrix[i][j];
                for (int k = 0; k < j; k++) value -= matrix[i][k] * matrix[j][k];
                matrix[i][j] = i == j ? Math.sqrt(value) : value / matrix[j][j];
            }
        }
    }

    static float[] solve(double[][] lower, float[] rhs) {
        double[] temporary = new double[DIM];
        float[] result = new float[DIM];
        for (int i = 0; i < DIM; i++) {
            double value = rhs[i];
            for (int j = 0; j < i; j++) value -= lower[i][j] * temporary[j];
            temporary[i] = value / lower[i][i];
        }
        for (int i = DIM - 1; i >= 0; i--) {
            double value = temporary[i];
            for (int j = i + 1; j < DIM; j++) value -= lower[j][i] * result[j];
            result[i] = (float)(value / lower[i][i]);
        }
        return result;
    }

    static final class Counts {
        int total, correct, covered, tintTotal, tintCorrect, exact;

        void add(boolean object, boolean coverage, boolean hasTint, boolean tint) {
            total++;
            if (object) correct++;
            if (coverage) covered++;
            if (hasTint) {
                tintTotal++;
                if (tint) tintCorrect++;
                if (object && tint) exact++;
            }
        }

        String summary() {
            return String.format(Locale.ROOT, "object %d/%d (%.2f%%), covered %d/%d, tint %d/%d, exact %d/%d",
                    correct, total, 100.0 * correct / total, covered, total, tintCorrect, tintTotal, exact, tintTotal);
        }
    }

    static final class Evaluation {
        final int correct;
        final double sourceAccuracy;

        Evaluation(int correct, double sourceAccuracy) {
            this.correct = correct;
            this.sourceAccuracy = sourceAccuracy;
        }
    }

    static Evaluation evaluate(Head head, List<AccuracyCorpus.Row> rows, Set<String> fitted, Path details,
                        boolean legacyTint) throws IOException {
        Counts totals = new Counts();
        Map<String, Counts> labels = new TreeMap<>(), sources = new TreeMap<>();
        Counts controls = new Counts();
        int anatomyFalsePositives = 0;
        int explicitFalsePositives = 0;
        Set<String> explicit = new HashSet<>(Arrays.asList(
                "ass", "dick", "breasts", "vulva", "testicles", "anus", "nipple", "sperm", "uterus"));
        Map<String, Integer> falsePositives = new TreeMap<>();
        List<String> predictions = new ArrayList<>();
        predictions.add("source\tgroup\tfile\texpected_object\tpredicted_object\texpected_tint\tpredicted_tint");
        for (AccuracyCorpus.Row row : rows) {
            boolean covered = head.vocabulary.contains(row.label);
            String prediction = head.predict(row.vector);
            boolean object = prediction.equals(row.label);
            boolean hasTint = !row.tint.equals("?");
            String predictedTint = legacyTint ? row.baselineTint : row.predictedTint;
            boolean tint = row.tint.equals(predictedTint);
            totals.add(object, covered, hasTint, tint);
            labels.computeIfAbsent(row.label, key -> new Counts()).add(object, covered, hasTint, tint);
            sources.computeIfAbsent(row.source, key -> new Counts()).add(object, covered, hasTint, tint);
            if (!fitted.contains(row.label)) controls.add(object, covered, hasTint, tint);
            if (!object) falsePositives.merge(prediction, 1, Integer::sum);
            if (!object && (ANATOMY.contains(prediction) || explicit.contains(prediction))) anatomyFalsePositives++;
            if (!object && explicit.contains(prediction)) explicitFalsePositives++;
            predictions.add(String.join("\t", row.source, row.group, row.image.getFileName().toString(),
                    row.label, prediction, row.tint, predictedTint));
        }
        double macro = labels.values().stream().mapToDouble(c -> (double)c.correct / c.total).average().orElse(0);
        double sourceAccuracy = sources.values().stream().mapToDouble(c -> (double)c.correct / c.total).average().orElse(0);
        long coveredClasses = labels.keySet().stream().filter(head.vocabulary::contains).count();
        System.out.printf(Locale.ROOT, "%s, macro %.2f%%, source mean %.2f%%, classes %d/%d",
                totals.summary(), 100 * macro, 100 * sourceAccuracy, coveredClasses, labels.size());
        if (controls.total != 0) System.out.printf(", controls %d/%d", controls.correct, controls.total);
        System.out.println();
        if (details != null) {
            Files.write(details, predictions);
            List<String> classCounts = new ArrayList<>(Collections.singletonList(
                    "object\tcorrect\ttotal\tcovered\ttint_correct\ttint_total\texact"));
            labels.forEach((label, counts) -> classCounts.add(String.join("\t", label,
                    Integer.toString(counts.correct), Integer.toString(counts.total), Integer.toString(counts.covered),
                    Integer.toString(counts.tintCorrect), Integer.toString(counts.tintTotal), Integer.toString(counts.exact))));
            Files.write(details.resolveSibling(details.getFileName().toString().replace(".tsv", "-classes.tsv")), classCounts);
            System.out.printf("Incorrect anatomy outputs %d/%d, including explicit anatomy %d/%d%n",
                    anatomyFalsePositives, totals.total, explicitFalsePositives, totals.total);
            sources.forEach((source, counts) -> System.out.println(source + " " + counts.summary()));
            falsePositives.entrySet().stream().sorted(Map.Entry.<String,Integer>comparingByValue().reversed())
                    .limit(12).forEach(entry -> System.out.println("false positive " + entry.getKey() + " " + entry.getValue()));
        }
        return new Evaluation(totals.correct, sourceAccuracy);
    }

    static Head readHead(Path path) throws IOException {
        try (RandomAccessFile in = new RandomAccessFile(path.toFile(), "r")) {
            int format = in.readInt();
            if (format != PixelArt.Model.ORIGINAL && format != PixelArt.Model.AFFINE_HEAD)
                throw new IOException("Unexpected model format: " + path);
            in.seek(4 + VISION_BYTES);
            int count = in.readUnsignedShort();
            String[] names = new String[count];
            float[][] weights = new float[count][DIM];
            float[] biases = new float[count];
            for (int i = 0; i < count; i++) {
                names[i] = in.readUTF();
                for (int j = 0; j < DIM; j++) weights[i][j] = in.readFloat();
                if (format == PixelArt.Model.AFFINE_HEAD) biases[i] = in.readFloat();
            }
            if (in.getFilePointer() != in.length()) throw new IOException("Trailing weights data: " + path);
            return new Head(names, weights, biases);
        }
    }

    static void export(Path baseline, Head head, Path directory) throws IOException {
        Files.createDirectories(directory);
        Path temporary = Files.createTempFile(directory, "head-", ".tmp");
        try {
            try (DataInputStream original = new DataInputStream(new BufferedInputStream(Files.newInputStream(baseline)));
                 DataOutputStream out = new DataOutputStream(new BufferedOutputStream(Files.newOutputStream(temporary)))) {
                original.readInt();
                out.writeInt(PixelArt.Model.AFFINE_HEAD);
                byte[] buffer = new byte[65536];
                for (long remaining = VISION_BYTES; remaining != 0;) {
                    int copy = (int)Math.min(remaining, buffer.length);
                    original.readFully(buffer, 0, copy);
                    out.write(buffer, 0, copy);
                    remaining -= copy;
                }
                out.writeShort(head.labels.length);
                for (int i = 0; i < head.labels.length; i++) {
                    out.writeUTF(head.labels[i]);
                    for (int j = 0; j < DIM; j++) out.writeFloat(head.weights[i][j]);
                    out.writeFloat(head.biases[i]);
                }
            }
            if (Files.size(temporary) >= 300_000_000) throw new IOException("Model alone exceeds artifact budget");
            Files.move(temporary, directory.resolve("pixelart.bin"), StandardCopyOption.REPLACE_EXISTING);
            Files.write(directory.resolve("classes.txt"), Arrays.asList(head.labels));
        } finally {
            Files.deleteIfExists(temporary);
        }
    }

    static final class Choice {
        final Head head;
        final int correct;
        final double sourceAccuracy;
        final String config;

        Choice(Head head, Evaluation result, String config) {
            this.head = head; this.correct = result.correct; this.config = config;
            this.sourceAccuracy = result.sourceAccuracy;
        }

        boolean betterThan(Choice previous, int total) {
            if (previous == null) return true;
            boolean meets = sourceAccuracy >= 0.6;
            boolean previousMeets = previous.sourceAccuracy >= 0.6;
            if (meets != previousMeets) return meets;
            if (meets && head.labels.length != previous.head.labels.length)
                return head.labels.length > previous.head.labels.length;
            if (sourceAccuracy != previous.sourceAccuracy) return sourceAccuracy > previous.sourceAccuracy;
            if (correct != previous.correct) return correct > previous.correct;
            return head.labels.length > previous.head.labels.length;
        }
    }

    static Choice compare(Head head, String config, Choice best, List<AccuracyCorpus.Row> dev,
                          Set<String> fitted, float[][] smoke) throws IOException {
        for (int count : VOCABULARIES) {
            Head current = head.limit(count);
            String[] expected = {"heart", "heart", "dog", "dog"};
            boolean smokePassed = true;
            for (int i = 0; i < expected.length; i++) smokePassed &= current.predict(smoke[i]).equals(expected[i]);
            System.out.printf(Locale.ROOT, "%s classes=%d smoke=%s ", config, count, smokePassed ? "pass" : "fail");
            Choice candidate = new Choice(current, evaluate(current, dev, fitted, null, config.equals("baseline")), config);
            // Smaller prefixes are coverage diagnostics. They cannot replace a vocabulary
            // without a reviewed semantic merge map, so keep all original labels deployable.
            if (count == head.labels.length && smokePassed && candidate.betterThan(best, dev.size())) best = candidate;
        }
        return best;
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 6)
            throw new IllegalArgumentException("fit|test original.bin cache train.tsv dev.tsv|test.tsv candidate-directory");
        Path baseline = Paths.get(args[1]), cache = Paths.get(args[2]), output = Paths.get(args[5]);
        List<AccuracyCorpus.Row> train = AccuracyCorpus.read(Paths.get(args[3]));
        List<AccuracyCorpus.Row> evaluate = AccuracyCorpus.read(Paths.get(args[4]));
        boolean fit = args[0].equals("fit");
        if (!fit && !args[0].equals("test")) throw new IllegalArgumentException("Use fit or test");
        if (!train.get(0).split.equals("train") || !evaluate.get(0).split.equals(fit ? "dev" : "test"))
            throw new IOException("Unexpected manifest split");
        List<AccuracyCorpus.Row> all = new ArrayList<>(train);
        all.addAll(evaluate);
        AccuracyCorpus.checkSplits(all);
        PixelArt.Model model = AccuracyCorpus.model(baseline);
        Head original = new Head(model.names, model.vectors, model.biases);
        Set<String> fitted = new TreeSet<>();
        for (AccuracyCorpus.Row row : train) fitted.add(row.label);
        if (!fit) {
            AccuracyCorpus.embed(baseline, model.vision, cache, evaluate);
            System.out.print("Baseline: ");
            evaluate(original, evaluate, fitted, output.resolve("baseline-test.tsv"), true);
            System.out.print("Locked candidate: ");
            evaluate(readHead(output.resolve("pixelart.bin")), evaluate, fitted, output.resolve("candidate-test.tsv"), false);
            return;
        }
        AccuracyCorpus.embed(baseline, model.vision, cache, all);
        System.out.printf("Fit: %d rows, %d classes. Development: %d rows.%n", train.size(), fitted.size(), evaluate.size());
        Training training = new Training(train, original);
        float[][] smoke = {
                model.vision.encode(PixelArt.subject(Test.heart(0xff0000))),
                model.vision.encode(PixelArt.subject(Test.heart(0x1956ff))),
                model.vision.encode(PixelArt.subject(Test.dog(0xffffff, 0xffffff))),
                model.vision.encode(PixelArt.subject(Test.dog(0xffffff, 0x262626)))
        };
        Choice best = compare(original, "baseline", null, evaluate, fitted, smoke);
        for (float centering : new float[]{0.35f, 0.7f}) {
            Head centered = training.blend(original, centering, Collections.emptyMap(), 0, 0);
            best = compare(centered, "center=" + centering, best, evaluate, fitted, smoke);
        }
        for (float centering : new float[]{0, 0.35f}) {
            for (float strength : new float[]{0.15f, 0.30f, 0.50f, 0.75f}) {
                for (float offset : new float[]{0.06f, 0.14f}) {
                    String parameters = " center=" + centering + " strength=" + strength + " offset=" + offset;
                    best = compare(training.blend(original, centering, training.prototypes, strength, offset),
                            "prototypes" + parameters, best, evaluate, fitted, smoke);
                    best = compare(training.blend(original, centering, training.ridge, strength, offset),
                            "ridge" + parameters, best, evaluate, fitted, smoke);
                }
            }
        }
        for (float strength : new float[]{0.5f, 1f, 2f, 4f}) {
            for (float offset : new float[]{-0.03f, 0, 0.03f}) {
                best = compare(training.discriminant(original, strength, offset),
                        "discriminant strength=" + strength + " offset=" + offset,
                        best, evaluate, fitted, smoke);
            }
        }
        List<AccuracyCorpus.Row> sketches = new ArrayList<>(), otherSources = new ArrayList<>();
        for (AccuracyCorpus.Row row : train) {
            if (row.source.equals("quickdraw")) sketches.add(row);
            else otherSources.add(row);
        }
        if (!sketches.isEmpty() && !otherSources.isEmpty()) {
            Training sketchTraining = new Training(sketches, original);
            Training broadTraining = new Training(otherSources, original);
            for (float broadStrength : new float[]{0.25f, 0.5f}) {
                Head broad = broadTraining.blend(original, 0, broadTraining.prototypes, broadStrength, 0.08f);
                for (float strength : new float[]{0.5f, 1f, 2f}) {
                    best = compare(sketchTraining.discriminant(broad, strength, 0),
                            "dual broad=" + broadStrength + " discriminant=" + strength,
                            best, evaluate, fitted, smoke);
                    best = compare(sketchTraining.blend(broad, 0.35f, sketchTraining.prototypes, strength, 0.06f),
                            "dual broad=" + broadStrength + " prototypes=" + strength,
                            best, evaluate, fitted, smoke);
                }
            }
        }
        if (best == null) throw new IOException("No head passed smoke checks");
        export(baseline, best.head, output);
        System.out.printf("Selected %s with %d classes, %d/%d development hits.%n",
                best.config, best.head.labels.length, best.correct, evaluate.size());
        Files.write(output.resolve("selection.txt"), Arrays.asList(best.config,
                "classes=" + best.head.labels.length, "development_hits=" + best.correct + "/" + evaluate.size(),
                "source_mean_accuracy=" + best.sourceAccuracy,
                "train_sha256=" + AccuracyCorpus.digest(Paths.get(args[3])),
                "dev_sha256=" + AccuracyCorpus.digest(Paths.get(args[4])),
                "model_sha256=" + AccuracyCorpus.digest(output.resolve("pixelart.bin"))));
        evaluate(best.head, evaluate, fitted, output.resolve("candidate-dev.tsv"), false);
    }
}
