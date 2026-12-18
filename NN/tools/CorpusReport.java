import java.nio.file.*;
import java.util.*;

/** Source-to-class coverage inventory. Uncovered classes and subjects remain visible. */
class CorpusReport {
    public static void main(String[] args) throws Exception {
        if (args.length < 3) throw new IllegalArgumentException("classes.txt output.tsv manifest.tsv [manifest.tsv ...]");
        List<String> vocabulary = Files.readAllLines(Paths.get(args[0]));
        Set<String> labels = new LinkedHashSet<>(vocabulary);
        if (labels.size() != vocabulary.size()) throw new IllegalArgumentException("Duplicate vocabulary label");
        List<AccuracyCorpus.Row> rows = new ArrayList<>();
        for (int i = 2; i < args.length; i++) rows.addAll(AccuracyCorpus.read(Paths.get(args[i])));
        AccuracyCorpus.checkSplits(rows);
        Set<String> sources = new TreeSet<>();
        Map<String, Map<String, Set<String>>> counts = new TreeMap<>();
        for (AccuracyCorpus.Row row : rows) {
            labels.add(row.label);
            sources.add(row.source);
            counts.computeIfAbsent(row.label, key -> new TreeMap<>())
                    .computeIfAbsent(row.source + "/" + row.split, key -> new HashSet<>()).add(row.original);
        }
        List<String> header = new ArrayList<>(Arrays.asList("object", "in_output_vocabulary"));
        for (String source : sources)
            for (String split : QuickDraw60.SPLITS) header.add(source + "/" + split);
        List<String> output = new ArrayList<>(Collections.singletonList(String.join("\t", header)));
        int fitted = 0;
        for (String label : labels) {
            Map<String, Set<String>> bySource = counts.getOrDefault(label, Collections.emptyMap());
            List<String> values = new ArrayList<>(Arrays.asList(label, Boolean.toString(vocabulary.contains(label))));
            int training = 0;
            for (String source : sources) {
                for (String split : QuickDraw60.SPLITS) {
                    int count = bySource.getOrDefault(source + "/" + split, Collections.emptySet()).size();
                    if (split.equals("train")) training += count;
                    values.add(Integer.toString(count));
                }
            }
            if (training != 0 && vocabulary.contains(label)) fitted++;
            output.add(String.join("\t", values));
        }
        Files.write(Paths.get(args[1]), output);
        System.out.printf("Vocabulary %d, classes with training originals %d, text-only classes %d%n",
                vocabulary.size(), fitted, vocabulary.size() - fitted);
        for (String source : sources) {
            for (String split : QuickDraw60.SPLITS) {
                long count = rows.stream().filter(row -> row.source.equals(source) && row.split.equals(split)).count();
                if (count != 0) System.out.printf("%s %s %d rows%n", source, split, count);
            }
        }
    }
}
