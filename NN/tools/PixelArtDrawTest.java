import java.awt.*;
import java.awt.image.BufferedImage;
import javax.swing.*;

/** Verify drawing coordinates, continuous strokes and the exact inference input. */
class PixelArtDrawTest {
    static void require(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }
    public static void main(String[] args) throws Exception {
        SwingUtilities.invokeAndWait(() -> {
            PixelArtDraw.DrawingCanvas canvas = new PixelArtDraw.DrawingCanvas();
            canvas.setSize(620, 640);
            require(canvas.snapshot().length == 60 && canvas.snapshot()[0].length == 60, "Array dimensions");
            require("blank".equals(PixelArt.classify(canvas.snapshot())), "White canvas should be blank");
            Point first = canvas.cellAt(canvas.left(),canvas.top());
            Point last = canvas.cellAt(canvas.left()+60*canvas.cellSize()-1, canvas.top()+60*canvas.cellSize()-1);
            require(first.equals(new Point(0,0)) && last.equals(new Point(59,59)), "Corner mapping");
            require(canvas.cellAt(canvas.left()-1,canvas.top()) == null, "Outside left border");
            require(canvas.cellAt(canvas.left()+60*canvas.cellSize(),canvas.top()) == null, "Outside right border");
            canvas.stroke(7,13,7,13,0x1753bf);
            int[][] pixels = canvas.snapshot();
            require(pixels[13][7] == 0x1753bf && pixels[7][13] == 0xffffff, "RGB / row-column mapping");
            canvas.stroke(0,0,59,59,0x123456);
            for (int i=0;i<60;i++) require(canvas.snapshot()[i][i] == 0x123456, "Fast drag gap");
            BufferedImage screen = new BufferedImage(620,640,BufferedImage.TYPE_INT_RGB);
            canvas.paint(screen.getGraphics());
            require(canvas.snapshot()[13][7] == 0x1753bf, "Grid lines changed inference pixels");
            canvas.clear();
            require(pixels[13][7] == 0x1753bf, "Inference snapshot mutated after editing");
            require(canvas.snapshot()[13][7] == 0xffffff, "Clear failed");
            int[][] heart = Test.heart(0xd40000);
            for (int y=0;y<60;y++) for (int x=0;x<60;x++) canvas.stroke(x,y,x,y,heart[y][x]);
            require("red heart".equals(PixelArt.classify(canvas.snapshot())), "Drawn bitmap did not reach classifier");
            JComboBox<PixelArtDraw.OutputLanguage> language = new JComboBox<PixelArtDraw.OutputLanguage>(PixelArtDraw.OutputLanguage.values());
            require(((PixelArtDraw.OutputLanguage) language.getSelectedItem()).code.equals("en"), "English should be selected by default");
            language.setSelectedItem(PixelArtDraw.OutputLanguage.RUSSIAN);
            String selectedCode = ((PixelArtDraw.OutputLanguage) language.getSelectedItem()).code;
            require("сердце (цвет: красный)".equals(PixelArt.classify(canvas.snapshot(), selectedCode)), "Language selection did not reach classifier");
        });
        System.out.println("Passed RGB, 60x60 mapping, drag continuity, borders, grid isolation, snapshots, language selection and real inference");
    }
}
