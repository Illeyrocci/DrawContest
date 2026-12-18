import java.util.*;
/** Run with java -cp ... Test. Requires only PixelArt plus its model resource. */
class Test {
    static int[][] sprite(int bg,int fill,String... rows) {
        int[][] rgb=new int[60][60];
        for (int[] row:rgb) Arrays.fill(row,bg);
        int scale=52/Math.max(rows.length,rows[0].length());
        for (int y=0;y<rows.length;y++) for (int x=0;x<rows[y].length();x++) {
            char c=rows[y].charAt(x);
            if (c=='.') continue;
            int color=c=='#'?0x0c0c0c : c=='o'?0xffffff : c=='r'?0xef3344 : fill;
            for (int j=0;j<scale;j++) for (int i=0;i<scale;i++)
                rgb[(60-rows.length*scale)/2+y*scale+j][(60-rows[0].length()*scale)/2+x*scale+i]=color;
        }
        return rgb;
    }
    static int[][] dog(int bg,int fill) {
        return sprite(bg,fill,
          "....########......",
          "...#xxxxxxxx#.....",
          "..#xxx##xxxxx#....",
          "..#xx#xx#xx#x#....",
          "..#xx#xx#xx#x####.",
          "..#xx#xx#xxxxxx##.",
          "..#xx#xx#xxxxxxx#.",
          "...#xx##xxxxxxx#..",
          "....#xxxxx#####...",
          "....#rrrrrr#......",
          ".#..#xxxxxx#......",
          "#x##xxxxxxx#......",
          "#xx#xxxx#xx#......",
          ".##xxxxxx#x#......",
          "..#xxx#xx#x##.....",
          "..#xxx#xx#xxx#....",
          "...##########.....");
    }
    static int[][] heart(int color) {
        return sprite(0xffffff,color,"..xxx...xxx..",".xxxxx.xxxxx.","xxxxxxxxxxxxx",
            "xxxxxxxxxxxxx","xxxxxxxxxxxxx",".xxxxxxxxxxx.","..xxxxxxxxx..","...xxxxxxx...",
            "....xxxxx....",".....xxx.....","......x......");
    }
    static void check(String expected,int[][] rgb) {
        long t=System.nanoTime();
        int hash=Arrays.deepHashCode(rgb);
        String actual=PixelArt.classify(rgb);
        System.out.printf("%-12s -> %-23s %5d ms%n",expected,actual,(System.nanoTime()-t)/1000000);
        if (hash!=Arrays.deepHashCode(rgb)) throw new AssertionError("Pixels modified");
        if (!actual.equals(expected)) throw new AssertionError(actual+" instead of "+expected);
    }
    static void tintTests() {
        int[] representative = {0x0a0a0a, 0xffffff, 0x909090, 0x865126, 0xd40000, 0xff8000, 0xffff00,
                                0x00b038, 0x00e4e4, 0x1956ff, 0x9229d6, 0xff91b5, 0xe8c8a4};
        String[] names = {"black", "white", "gray", "brown", "red", "orange", "yellow", "green",
                          "cyan", "blue", "purple", "pink", "beige"};
        for (int i = 0; i < names.length; i++) {
            int[][] ring = new int[60][60];
            int bg = representative[i] == 0xffffff ? 0 : 0xffffff;
            for (int y = 0; y < 60; y++) for (int x = 0; x < 60; x++) {
                boolean stroke = (y == 12 || y == 47) && x >= 12 && x <= 47
                              || (x == 12 || x == 47) && y >= 12 && y <= 47;
                ring[y][x] = 0x7f000000 | (stroke ? representative[i] : bg);
            }
            String actual = PixelArt.subject(ring).tint();
            if (!names[i].equals(actual)) throw new AssertionError(actual + " instead of " + names[i]);
        }
        int[][] argb = heart(0xff0000);
        for (int[] row : argb) for (int i = 0; i < row.length; i++) row[i] |= 0x81000000;
        check("red heart", argb);
        System.out.println("All 13 tint names and one-ink loops passed");
    }
    public static void main(String[] args) {
        check("blank",new int[60][60]);
        for (int[][] bad:new int[][][]{null,new int[59][60],new int[60][],new int[60][61]}) {
            try { PixelArt.classify(bad); throw new AssertionError("invalid array accepted"); }
            catch (IllegalArgumentException ok) {}
        }
        check("red heart",heart(0xffff0000));
        check("blue heart",heart(0x1956ff));
        check("white dog",dog(0xffffff,0xffffff));
        check("black dog",dog(0xffffff,0x262626));
        if (args.length != 0 && args[0].equals("--tints")) tintTests();
    }
}
