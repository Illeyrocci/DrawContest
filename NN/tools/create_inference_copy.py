"""Create the standalone inference-only Java source from the maintained runtime."""
from pathlib import Path
import re


def replace_once(text, before, after):
    if text.count(before) != 1:
        raise ValueError("Unexpected runtime source: " + before[:90])
    return text.replace(before, after, 1)


def main():
    source = Path("PixelArt.java").read_text(encoding="utf-8")
    translations = Path("PixelArtTranslations.java").read_text(encoding="utf-8")
    source = source.replace("PixelArtTranslations", "Translations")
    source = re.sub(r"\bPixelArt\b", "PixelArtClassifier", source)
    source = replace_once(source, 'getResourceAsStream("pixelart.bin")', 'getResourceAsStream("/pixelart.bin")')
    source = replace_once(source, 'Place pixelart.bin beside PixelArtClassifier.class',
                          'Place pixelart.bin at the root of the classpath')
    source = replace_once(source, "    static Subject subject(int[][] pixels)", "    private static Subject subject(int[][] pixels)")
    source = source.replace("    static final class ", "    private static final class ")
    source = replace_once(source, "    static void normalize(float[] v)", "    private static void normalize(float[] v)")
    source = replace_once(source, "        String tint() {\n            return tint(true);\n        }\n        String tint(boolean useCanvasInk) {",
                          "        String tint() {")
    source = replace_once(source, "if (useCanvasInk && singleInk && ink >= 0)", "if (singleInk && ink >= 0)")
    source = replace_once(source, "    interface Weights { float[] read(String name, int size) throws IOException; }",
        "    private static float[] readWeights(DataInputStream in, int size) throws IOException {\n"
        "        float[] values = new float[size];\n"
        "        for (int i=0; i<size; i++) values[i] = Float.intBitsToFloat(in.readUnsignedShort()<<16);\n"
        "        return values;\n    }")
    source = replace_once(source, "Dense(Weights src,String name,int in,int out,boolean bias)",
                          "Dense(DataInputStream src,int in,int out,boolean bias)")
    source = replace_once(source, 'w=src.read(name+(bias ? "weight":""),in*out);', 'w=readWeights(src,in*out);')
    source = replace_once(source, 'b=bias ? src.read(name+"bias",out) : new float[out];',
                          'b=bias ? readWeights(src,out) : new float[out];')
    source = replace_once(source, "Norm(Weights src,String key,int n)", "Norm(DataInputStream src,int n)")
    source = replace_once(source, 'scale=src.read(key+".weight",n);', 'scale=readWeights(src,n);')
    source = replace_once(source, 'bias=src.read(key+".bias",n);', 'bias=readWeights(src,n);')
    source = replace_once(source, "Block(Weights src,String k,int d)", "Block(DataInputStream src,int d)")
    for before, after in (
        ('new Norm(src,k+"ln_1",d)', 'new Norm(src,d)'),
        ('new Dense(src,k+"attn.in_proj_",d,3*d,true)', 'new Dense(src,d,3*d,true)'),
        ('new Dense(src,k+"attn.out_proj.",d,d,true)', 'new Dense(src,d,d,true)'),
        ('new Norm(src,k+"ln_2",d)', 'new Norm(src,d)'),
        ('new Dense(src,k+"mlp.c_fc.",d,4*d,true)', 'new Dense(src,d,4*d,true)'),
        ('new Dense(src,k+"mlp.c_proj.",4*d,d,true)', 'new Dense(src,4*d,d,true)'),
        ('void run(float[][] x, int sequence, boolean causal)', 'void run(float[][] x)'),
        ('int d=width;\n            float[][] q=', 'int d=width, sequence=x.length;\n            float[][] q='),
        ('int start=i-i%sequence, length=causal ? i-start+1 : sequence;', 'int start=0, length=sequence;'),
        ('Vision(Weights src)', 'Vision(DataInputStream src)'),
        ('src.read("visual.class_embedding",768)', 'readWeights(src,768)'),
        ('src.read("visual.positional_embedding",50*768)', 'readWeights(src,50*768)'),
        ('new Dense(src,"visual.conv1.weight",3072,768,false)', 'new Dense(src,3072,768,false)'),
        ('new Norm(src,"visual.ln_pre",768)', 'new Norm(src,768)'),
        ('new Block(src,"visual.transformer.resblocks."+i+".",768)', 'new Block(src,768)'),
        ('new Norm(src,"visual.ln_post",768)', 'new Norm(src,768)'),
        ('new Dense(src,"visual.proj",768,512,false)', 'new Dense(src,768,512,false)'),
        ('block.run(x,50,false)', 'block.run(x)'),
    ):
        source = replace_once(source, before, after)
    source = replace_once(source,
        'vision=new Vision((key,n) -> {\n                float[] a=new float[n];\n'
        '                for (int i=0;i<n;i++) a[i]=Float.intBitsToFloat(in.readUnsignedShort()<<16);\n'
        '                return a;\n            });', 'vision=new Vision(in);')
    source = replace_once(source,
        '            return predict(vision.encode(s));\n        }\n        String predict(float[] features) {',
        '            float[] features=vision.encode(s);')
    translations = replace_once(translations, "import java.util.*;\n\n", "")
    translations = replace_once(translations, "final class PixelArtTranslations {", "private static final class Translations {")
    translations = replace_once(translations, "private PixelArtTranslations()", "private Translations()")
    translations = replace_once(translations, '    static final String[] LANGUAGES', '    private static final String[] LANGUAGES')
    translations = replace_once(translations,
        '    static boolean hasCategory(String english) { return Dictionary.OBJECTS.containsKey(english); }\n', '')
    translations = replace_once(translations,
        '    static int categoryCount() { return Dictionary.OBJECTS.size(); }\n', '')
    translations = "\n".join("    " + line if line else "" for line in translations.splitlines())
    if not source.endswith("}\n"):
        raise ValueError("Expected final Java class delimiter")
    source = source[:-2] + "\n" + translations + "\n}\n"
    source = replace_once(source,
        "/** Offline classifier. Pixels are [row][column], RGB in the low 24 bits. */",
        "/**\n * Standalone offline inference. Only public API: classify(pixels[, language]).\n"
        " * Input: int[60][60], indexed [y][x], packed 0xRRGGBB; the high byte is ignored.\n"
        " * Languages: en (default), kr, ru, es, it, fr, de.\n"
        " * Requires the supplied pixelart.bin at the classpath root.\n */")
    for unwanted in ("Weights src", "interface Weights", "causal", "useCanvasInk", "hasCategory(", "categoryCount(", "PixelArtTranslations"):
        if unwanted in source:
            raise ValueError("Unused development hook remains: " + unwanted)
    output = Path("inference-only")
    output.mkdir(exist_ok=True)
    destination = output / "PixelArtClassifier.java"
    destination.write_text(source, encoding="utf-8")
    print(f"Created {destination}: {len(source.splitlines())} lines, {destination.stat().st_size} bytes")


if __name__ == "__main__":
    main()
