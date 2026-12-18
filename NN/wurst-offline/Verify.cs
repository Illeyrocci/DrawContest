using System;
using System.IO;
public static partial class PixelArtClassifier {
    static int readInt() => (readU16()<<16)|readU16();
    static void invalid(int[][] a,string lang) {
        try { Classify(a,lang); }
        catch(ArgumentException) { return; }
        throw new Exception("Invalid input accepted");
    }
    static void equal(string a,string b) {
        if(a!=b) throw new Exception(a+" != "+b);
    }
    public static void Verify(string path) {
        invalid(null,null);
        invalid(new int[59][],null);
        invalid(new int[60][],null);
        invalid(Array.ConvertAll(new int[60],i=>new int[61]),null);
        invalid(Array.ConvertAll(new int[60],i=>new int[60]),"zz");
        byte[] oracle=File.ReadAllBytes(path);
        stream=oracle;
        index=0;
        int cases=readInt(), wrong=0, different=0, elements=0;
        double maxError=0, warm=0, cold=0;
        for(int n=0;n<cases;n++){
            int[][] a=new int[60][], copy=new int[60][];
            for(int y=0;y<60;y++) {
                a[y]=new int[60];
                for(int x=0;x<60;x++) a[y][x]=readInt();
                copy[y]=(int[])a[y].Clone();
            }
            string lang=readUTF(), expected=readUTF(), en=readUTF();
            int offset=index;
            bool first=!loaded;
            var watch=System.Diagnostics.Stopwatch.StartNew();
            string result=Classify(a,lang=="<null>"?null:lang);
            watch.Stop();
            double ms=watch.Elapsed.TotalMilliseconds;
            if(first && loaded) cold=ms;
            else if(loaded) warm=Math.Max(warm,ms);
            stream=oracle;
            index=offset;
            for(int y=0;y<60;y++) if(!a[y].AsSpan().SequenceEqual(copy[y])) throw new Exception("Input mutated");
            double error=0;
            if(en!="blank") {
                for(int j=0;j<512;j++){
                    float expectedValue=readFloat();
                    double delta=Math.Abs((double)expectedValue-z[j]);
                    if(!double.IsFinite(delta)) throw new Exception("Nonfinite");
                    error=Math.Max(error,delta);
                    if(BitConverter.SingleToInt32Bits(z[j])!=BitConverter.SingleToInt32Bits(expectedValue)) different++;
                    elements++;
                }
            } else if(loaded) throw new Exception("Blank loaded model");
            maxError=Math.Max(maxError,error);
            if(result!=expected) { wrong++; Console.WriteLine("Mismatch "+expected+" / "+result); }
            Console.WriteLine($"{n+1,2} {en,-18} {lang,-7} {ms,7:F1} ms  max |delta| {error:G6}");
        }
        string[] langs={"en","kr","ru","es","it","fr","de","ko","  KO  ","",null};
        foreach(string lang in langs) equal(verdict(-1,0,languageIndex(lang)),readUTF());
        int variants=0;
        for(int i=0;i<categories;i++)
            for(int j=0;j<13;j++)
                foreach(string lang in langs) {
                    equal(verdict(i,j,languageIndex(lang)),readUTF());
                    variants++;
                }
        finishModel();
        Console.WriteLine($"{wrong}/{cases} verdict mismatches, {different}/{elements} differing floats, max |delta| {maxError:G9}");
        Console.WriteLine($"{variants} translations, {langs.Length} blanks, invalid inputs and preservation passed. Cold {cold:F1} ms, max warm {warm:F1} ms");
        if(wrong!=0 || different!=0 || cold>=10000 || warm>=10000) throw new Exception("Parity or speed threshold failed");
    }
}

