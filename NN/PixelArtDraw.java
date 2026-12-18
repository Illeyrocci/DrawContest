import java.awt.*;
import java.awt.event.*;
import java.awt.image.BufferedImage;
import java.util.concurrent.ExecutionException;
import javax.swing.*;

/** Small offline drawing interface for PixelArt.classify(int[60][60]). */
public final class PixelArtDraw {
    private final JFrame window = new JFrame("PixelArt — draw and classify");
    private final DrawingCanvas canvas = new DrawingCanvas();
    private final JSpinner red = channel(), green = channel(), blue = channel();
    private final JPanel preview = new JPanel();
    private final JCheckBox eraser = new JCheckBox("Eraser (white)");
    private final JComboBox<OutputLanguage> language = new JComboBox<OutputLanguage>(OutputLanguage.values());
    private final JButton infer = new JButton("Inference"), clear = new JButton("Clear");
    private final JLabel result = new JLabel("Draw something, then click Inference.");

    enum OutputLanguage {
        ENGLISH("en", "English"), KOREAN("kr", "Korean"), RUSSIAN("ru", "Russian"),
        SPANISH("es", "Spanish"), ITALIAN("it", "Italian"), FRENCH("fr", "French"), GERMAN("de", "German");
        final String code;
        private final String label;
        OutputLanguage(String code, String label) { this.code = code; this.label = label; }
        @Override public String toString() { return label + " (" + code + ")"; }
    }

    private static JSpinner channel() {
        JSpinner spinner = new JSpinner(new SpinnerNumberModel(0, 0, 255, 1));
        spinner.setPreferredSize(new Dimension(65, 28));
        return spinner;
    }

    private PixelArtDraw() {
        window.setDefaultCloseOperation(WindowConstants.EXIT_ON_CLOSE);
        JPanel colors = new JPanel(new FlowLayout(FlowLayout.LEFT, 8, 6));
        colors.add(new JLabel("R")); colors.add(red);
        colors.add(new JLabel("G")); colors.add(green);
        colors.add(new JLabel("B")); colors.add(blue);
        preview.setPreferredSize(new Dimension(36, 28));
        preview.setBorder(BorderFactory.createLineBorder(Color.GRAY));
        colors.add(preview); colors.add(eraser); colors.add(clear);
        red.addChangeListener(e -> updateColor());
        green.addChangeListener(e -> updateColor());
        blue.addChangeListener(e -> updateColor());
        eraser.addActionListener(e -> canvas.erase = eraser.isSelected());
        clear.addActionListener(e -> {
            canvas.clear();
            result.setText("Canvas cleared.");
        });
        JPanel header = new JPanel(new BorderLayout());
        header.add(colors, BorderLayout.NORTH);
        JPanel languageRow = new JPanel(new FlowLayout(FlowLayout.LEFT, 9, 4));
        languageRow.add(new JLabel("Result language:"));
        language.setToolTipText("Choose the language for the result, then click Inference");
        languageRow.add(language);
        header.add(languageRow, BorderLayout.CENTER);
        JLabel help = new JLabel("60 × 60 pixels · drag to draw · right-drag to erase · white background");
        help.setBorder(BorderFactory.createEmptyBorder(0, 9, 6, 9));
        header.add(help, BorderLayout.SOUTH);
        JPanel footer = new JPanel(new BorderLayout(12, 8));
        footer.setBorder(BorderFactory.createEmptyBorder(8, 10, 10, 10));
        footer.add(infer, BorderLayout.WEST);
        result.setFont(result.getFont().deriveFont(Font.BOLD, 15f));
        footer.add(result, BorderLayout.CENTER);
        infer.addActionListener(e -> classify());
        window.add(header, BorderLayout.NORTH);
        window.add(canvas, BorderLayout.CENTER);
        window.add(footer, BorderLayout.SOUTH);
        updateColor();
        window.pack();
        Rectangle usable = GraphicsEnvironment.getLocalGraphicsEnvironment().getMaximumWindowBounds();
        window.setSize(Math.min(window.getWidth(), usable.width), Math.min(window.getHeight(), usable.height));
        window.setMinimumSize(new Dimension(Math.min(usable.width, 540), Math.min(usable.height, 450)));
        window.setLocationRelativeTo(null);
    }

    private void updateColor() {
        int rgb = ((Integer) red.getValue() << 16) | ((Integer) green.getValue() << 8) | (Integer) blue.getValue();
        canvas.ink = rgb;
        preview.setBackground(new Color(rgb));
        preview.setToolTipText(String.format("RGB %d, %d, %d / #%06X", red.getValue(), green.getValue(), blue.getValue(), rgb));
    }

    private void busy(boolean value) {
        canvas.setEnabled(!value);
        for (JComponent control : new JComponent[]{red, green, blue, eraser, clear, infer, language}) control.setEnabled(!value);
    }

    private void classify() {
        try {
            red.commitEdit(); green.commitEdit(); blue.commitEdit();
            updateColor();
        } catch (java.text.ParseException invalid) {
            result.setText("Enter RGB values from 0 to 255.");
            return;
        }
        // Screen grid lines are never included. Indexing is pixels[y][x].
        final int[][] pixels = canvas.snapshot();
        final String selectedLanguage = ((OutputLanguage) language.getSelectedItem()).code;
        busy(true);
        result.setText("Running inference…");
        new SwingWorker<String, Void>() {
            @Override protected String doInBackground() {
                return PixelArt.classify(pixels, selectedLanguage);
            }
            @Override protected void done() {
                try {
                    String verdict = get();
                    result.setText(verdict);
                    result.setToolTipText(verdict);
                } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt();
                    result.setText("Inference interrupted.");
                } catch (ExecutionException failed) {
                    Throwable cause = failed.getCause();
                    result.setText("Inference failed. See error details.");
                    JOptionPane.showMessageDialog(window, cause.toString(), "Inference error", JOptionPane.ERROR_MESSAGE);
                } finally {
                    busy(false);
                }
            }
        }.execute();
    }

    static final class DrawingCanvas extends JPanel {
        static final int SIZE = 60;
        private final BufferedImage image = new BufferedImage(SIZE, SIZE, BufferedImage.TYPE_INT_RGB);
        int ink;
        boolean erase;
        private Point last;
        private int strokeColor;

        DrawingCanvas() {
            setPreferredSize(new Dimension(600, 600));
            setBackground(new Color(0xe8e8e8));
            clear();
            MouseAdapter mouse = new MouseAdapter() {
                @Override public void mousePressed(MouseEvent event) {
                    if (!isEnabled() || !(SwingUtilities.isLeftMouseButton(event) || SwingUtilities.isRightMouseButton(event))) return;
                    last = cellAt(event.getX(), event.getY());
                    strokeColor = erase || SwingUtilities.isRightMouseButton(event) ? 0xffffff : ink;
                    if (last != null) stroke(last.x, last.y, last.x, last.y, strokeColor);
                }
                @Override public void mouseDragged(MouseEvent event) {
                    if (!isEnabled() || (event.getModifiersEx() & (InputEvent.BUTTON1_DOWN_MASK | InputEvent.BUTTON3_DOWN_MASK)) == 0) return;
                    Point cell = cellAt(event.getX(), event.getY());
                    if (cell == null) { last = null; return; }
                    if (last == null) last = cell;
                    stroke(last.x, last.y, cell.x, cell.y, strokeColor);
                    last = cell;
                }
                @Override public void mouseReleased(MouseEvent event) { last = null; }
            };
            addMouseListener(mouse);
            addMouseMotionListener(mouse);
        }

        void clear() {
            Graphics2D g = image.createGraphics();
            g.setColor(Color.WHITE);
            g.fillRect(0, 0, SIZE, SIZE);
            g.dispose();
            last = null;
            repaint();
        }

        int cellSize() { return Math.max(1, Math.min((getWidth()-2)/SIZE, (getHeight()-2)/SIZE)); }
        int left() { return (getWidth() - SIZE * cellSize())/2; }
        int top() { return (getHeight() - SIZE * cellSize())/2; }
        Point cellAt(int x, int y) {
            int size = cellSize(), dx = x-left(), dy = y-top();
            if (dx < 0 || dy < 0 || dx >= SIZE*size || dy >= SIZE*size) return null;
            return new Point(dx/size, dy/size);
        }

        // Interpolate skipped mouse cells so quick drags produce continuous lines.
        void stroke(int x0, int y0, int x1, int y1, int rgb) {
            int dx = Math.abs(x1-x0), sx = x0 < x1 ? 1 : -1;
            int dy = -Math.abs(y1-y0), sy = y0 < y1 ? 1 : -1;
            int error = dx+dy;
            while (true) {
                image.setRGB(x0, y0, rgb & 0xffffff);
                if (x0 == x1 && y0 == y1) break;
                int twice = 2*error;
                if (twice >= dy) { error += dy; x0 += sx; }
                if (twice <= dx) { error += dx; y0 += sy; }
            }
            repaint();
        }

        int[][] snapshot() {
            int[][] pixels = new int[SIZE][SIZE];
            for (int y=0; y<SIZE; y++) for (int x=0; x<SIZE; x++) pixels[y][x] = image.getRGB(x,y) & 0xffffff;
            return pixels;
        }

        @Override protected void paintComponent(Graphics graphics) {
            super.paintComponent(graphics);
            int size = cellSize(), x = left(), y = top(), extent = SIZE*size;
            Graphics2D g = (Graphics2D) graphics.create();
            g.setRenderingHint(RenderingHints.KEY_INTERPOLATION, RenderingHints.VALUE_INTERPOLATION_NEAREST_NEIGHBOR);
            g.drawImage(image, x, y, extent, extent, null);
            g.setColor(new Color(0, 0, 0, 55));
            for (int i=0; i<=SIZE; i++) {
                g.drawLine(x+i*size, y, x+i*size, y+extent);
                g.drawLine(x, y+i*size, x+extent, y+i*size);
            }
            g.dispose();
        }
    }

    public static void main(String[] args) {
        SwingUtilities.invokeLater(() -> new PixelArtDraw().window.setVisible(true));
    }
}
