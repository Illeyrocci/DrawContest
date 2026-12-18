# Grid drawing window. Saves a 64x64 sample of 0 and 1.
param(
    [switch]$SelfTest
)

$ErrorActionPreference = "Stop"
$projectRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$samplesRoot = Join-Path $projectRoot "samples"

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$source = @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;

public class SampleCanvas : Panel {
    public SampleCanvas() {
        this.DoubleBuffered = true;
        this.ResizeRedraw = true;
        this.TabStop = false;
        this.BackColor = Color.White;
        this.Cursor = Cursors.Cross;
    }
}

public class DrawSampleForm : Form {
    const int N = 64;
    readonly string samplesRoot;
    readonly byte[,] cells = new byte[N, N];
    readonly List<byte[,]> history = new List<byte[,]>();
    int cell;
    int brush = 1;
    int inkCount;
    bool drawing;
    bool historyPushed;
    bool lastInside;
    int lastX;
    int lastY;
    int hoverX = -1;
    int hoverY = -1;
    byte paint = 1;

    SampleCanvas canvas;
    ComboBox animalBox;
    NumericUpDown brushBox;
    Label status;
    Label countLabel;

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    static extern bool SetForegroundWindow(IntPtr hWnd);

    protected override CreateParams CreateParams {
        get {
            CreateParams cp = base.CreateParams;
            cp.Style = cp.Style | 0x10000000;
            return cp;
        }
    }

    protected override void OnShown(EventArgs e) {
        base.OnShown(e);
        ShowWindow(this.Handle, 9);
        SetForegroundWindow(this.Handle);
        this.Activate();
    }

    public DrawSampleForm(string samplesRoot) {
        this.samplesRoot = samplesRoot;
        this.cell = ChooseCell();
        Build();
    }

    static int ChooseCell() {
        Rectangle area = Screen.PrimaryScreen.WorkingArea;
        int byHeight = (area.Height - 170) / N;
        int byWidth = (area.Width - 48) / N;
        int size = byHeight < byWidth ? byHeight : byWidth;
        if (size > 12) size = 12;
        if (size < 6) size = 6;
        return size;
    }

    void Build() {
        int canvasPixels = N * cell + 1;
        int formW = canvasPixels + 24;
        if (formW < 760) formW = 760;
        int canvasX = (formW - canvasPixels) / 2;
        int canvasY = 52;
        int statusY = canvasY + canvasPixels + 8;
        int formH = statusY + 26;

        Text = "\u0420\u0438\u0441\u043e\u0432\u0430\u043d\u0438\u0435 \u0441\u0435\u043c\u043f\u043b\u0430  64\u00d764";
        Font = new Font("Segoe UI", 9f);
        FormBorderStyle = FormBorderStyle.FixedSingle;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(formW, formH);
        BackColor = Color.FromArgb(245, 245, 245);

        var animalLabel = new Label();
        animalLabel.Text = "\u0416\u0438\u0432\u043e\u0442\u043d\u043e\u0435";
        animalLabel.SetBounds(12, 16, 72, 22);
        animalLabel.TextAlign = ContentAlignment.MiddleLeft;

        animalBox = new ComboBox();
        animalBox.DropDownStyle = ComboBoxStyle.DropDown;
        animalBox.SetBounds(86, 14, 150, 24);
        animalBox.Items.AddRange(new object[] {
            "\u043a\u043e\u0442",
            "\u0441\u0432\u0438\u043d\u044c\u044f",
            "\u043b\u0438\u0441\u0430",
            "\u0437\u0430\u044f\u0446",
            "\u043c\u0435\u0434\u0432\u0435\u0434\u044c",
            "\u043b\u044f\u0433\u0443\u0448\u043a\u0430",
            "\u0441\u043e\u0432\u0430",
            "\u0443\u0442\u043a\u0430",
            "\u043c\u044b\u0448\u044c",
            "\u0440\u044b\u0431\u0430"
        });
        animalBox.SelectedIndex = 0;

        var saveButton = new Button();
        saveButton.Text = "\u0421\u043e\u0445\u0440\u0430\u043d\u0438\u0442\u044c";
        saveButton.SetBounds(248, 12, 110, 28);
        saveButton.Click += OnSaveClick;

        var clearButton = new Button();
        clearButton.Text = "\u041e\u0447\u0438\u0441\u0442\u0438\u0442\u044c";
        clearButton.SetBounds(366, 12, 100, 28);
        clearButton.Click += OnClearClick;

        var undoButton = new Button();
        undoButton.Text = "\u041e\u0442\u043c\u0435\u043d\u0438\u0442\u044c";
        undoButton.SetBounds(474, 12, 100, 28);
        undoButton.Click += OnUndoClick;

        var brushLabel = new Label();
        brushLabel.Text = "\u0422\u043e\u043b\u0449\u0438\u043d\u0430";
        brushLabel.SetBounds(586, 16, 64, 22);
        brushLabel.TextAlign = ContentAlignment.MiddleLeft;

        brushBox = new NumericUpDown();
        brushBox.Minimum = 1;
        brushBox.Maximum = 4;
        brushBox.Value = 1;
        brushBox.SetBounds(652, 14, 48, 24);
        brushBox.ValueChanged += OnBrushChanged;

        canvas = new SampleCanvas();
        canvas.SetBounds(canvasX, canvasY, canvasPixels, canvasPixels);
        canvas.Paint += OnPaintCanvas;
        canvas.MouseDown += OnMouseDown;
        canvas.MouseMove += OnMouseMove;
        canvas.MouseUp += OnMouseUp;
        canvas.MouseLeave += OnMouseLeave;

        status = new Label();
        status.SetBounds(12, statusY, formW - 190, 22);
        status.TextAlign = ContentAlignment.MiddleLeft;
        status.AutoEllipsis = true;
        status.Text = "\u041f\u0430\u043f\u043a\u0430: " + samplesRoot;

        countLabel = new Label();
        countLabel.SetBounds(formW - 170, statusY, 158, 22);
        countLabel.TextAlign = ContentAlignment.MiddleRight;
        UpdateCount();

        Controls.Add(animalLabel);
        Controls.Add(animalBox);
        Controls.Add(saveButton);
        Controls.Add(clearButton);
        Controls.Add(undoButton);
        Controls.Add(brushLabel);
        Controls.Add(brushBox);
        Controls.Add(canvas);
        Controls.Add(status);
        Controls.Add(countLabel);

        var tip = new ToolTip();
        tip.SetToolTip(saveButton, "Ctrl+S");
        tip.SetToolTip(undoButton, "Ctrl+Z");
        tip.SetToolTip(brushBox, "\u0421\u0442\u043e\u0440\u043e\u043d\u0430 \u043a\u0432\u0430\u0434\u0440\u0430\u0442\u0430 \u0432 \u043a\u043b\u0435\u0442\u043a\u0430\u0445");
        tip.SetToolTip(canvas, "\u041b\u041a\u041c \u2014 \u0440\u0438\u0441\u043e\u0432\u0430\u0442\u044c, \u041f\u041a\u041c \u2014 \u0441\u0442\u0438\u0440\u0430\u0442\u044c.");
    }

    protected override bool ProcessCmdKey(ref Message msg, Keys keyData) {
        if (keyData == (Keys.Control | Keys.S)) {
            SaveCurrentInteractive();
            return true;
        }
        if (keyData == (Keys.Control | Keys.Z)) {
            Undo();
            return true;
        }
        return base.ProcessCmdKey(ref msg, keyData);
    }

    void OnBrushChanged(object sender, EventArgs e) {
        brush = (int)brushBox.Value;
    }

    void OnSaveClick(object sender, EventArgs e) {
        SaveCurrentInteractive();
    }

    void OnClearClick(object sender, EventArgs e) {
        ClearCanvas();
    }

    void OnUndoClick(object sender, EventArgs e) {
        Undo();
    }

    void OnMouseDown(object sender, MouseEventArgs e) {
        if (e.Button == MouseButtons.Left) PointerDown(e.X, e.Y, false);
        else if (e.Button == MouseButtons.Right) PointerDown(e.X, e.Y, true);
    }

    void OnMouseMove(object sender, MouseEventArgs e) {
        UpdateHover(e.X, e.Y);
        if (drawing) PointerMove(e.X, e.Y);
    }

    void OnMouseUp(object sender, MouseEventArgs e) {
        if (e.Button == MouseButtons.Left || e.Button == MouseButtons.Right) PointerUp();
    }

    void OnMouseLeave(object sender, EventArgs e) {
        if (!drawing) {
            hoverX = -1;
            hoverY = -1;
            canvas.Invalidate();
        }
    }

    public void SetBrush(int value) {
        if (value < 1) value = 1;
        if (value > 4) value = 4;
        brush = value;
        brushBox.Value = value;
    }

    public void PointerDown(int px, int py, bool erase) {
        drawing = true;
        historyPushed = false;
        paint = erase ? (byte)0 : (byte)1;
        lastInside = false;
        Plot(px, py);
    }

    public void PointerMove(int px, int py) {
        if (!drawing) return;
        Plot(px, py);
    }

    public void PointerUp() {
        drawing = false;
        lastInside = false;
    }

    public byte Get(int x, int y) {
        return cells[y, x];
    }

    void Plot(int px, int py) {
        int x;
        int y;
        if (!TryCell(px, py, out x, out y)) {
            lastInside = false;
            return;
        }
        if (lastInside) Stroke(lastX, lastY, x, y);
        else Stamp(x, y);
        lastX = x;
        lastY = y;
        lastInside = true;
        UpdateCount();
    }

    bool TryCell(int px, int py, out int x, out int y) {
        x = -1;
        y = -1;
        if (px < 0 || py < 0) return false;
        x = px / cell;
        y = py / cell;
        if (x >= N || y >= N) return false;
        return true;
    }

    void UpdateHover(int px, int py) {
        int x;
        int y;
        if (!TryCell(px, py, out x, out y)) {
            x = -1;
            y = -1;
        }
        if (x == hoverX && y == hoverY) return;
        Rectangle oldRect = CellRect(hoverX, hoverY);
        hoverX = x;
        hoverY = y;
        canvas.Invalidate(oldRect);
        canvas.Invalidate(CellRect(hoverX, hoverY));
    }

    Rectangle CellRect(int x, int y) {
        if (x < 0 || y < 0) return Rectangle.Empty;
        return new Rectangle(x * cell, y * cell, cell + 1, cell + 1);
    }

    void Stroke(int x0, int y0, int x1, int y1) {
        int dx = Math.Abs(x1 - x0);
        int sx = x0 < x1 ? 1 : -1;
        int dy = -Math.Abs(y1 - y0);
        int sy = y0 < y1 ? 1 : -1;
        int err = dx + dy;
        while (true) {
            Stamp(x0, y0);
            if (x0 == x1 && y0 == y1) break;
            int e2 = 2 * err;
            if (e2 >= dy) { err += dy; x0 += sx; }
            if (e2 <= dx) { err += dx; y0 += sy; }
        }
    }

    void Stamp(int cx, int cy) {
        int x0 = cx - (brush - 1) / 2;
        int y0 = cy - (brush - 1) / 2;
        int x1 = x0 + brush - 1;
        int y1 = y0 + brush - 1;
        for (int y = y0; y <= y1; y++) {
            for (int x = x0; x <= x1; x++) SetCell(x, y);
        }
    }

    void SetCell(int x, int y) {
        if (x < 0 || y < 0 || x >= N || y >= N) return;
        if (cells[y, x] == paint) return;
        if (drawing && !historyPushed) {
            PushHistory();
            historyPushed = true;
        }
        if (paint == 1) inkCount++;
        else inkCount--;
        cells[y, x] = paint;
        canvas.Invalidate(CellRect(x, y));
    }

    void PushHistory() {
        if (history.Count == 60) history.RemoveAt(0);
        history.Add((byte[,])cells.Clone());
    }

    void Undo() {
        if (history.Count == 0) return;
        byte[,] snap = history[history.Count - 1];
        history.RemoveAt(history.Count - 1);
        int n = 0;
        for (int y = 0; y < N; y++) {
            for (int x = 0; x < N; x++) {
                cells[y, x] = snap[y, x];
                if (snap[y, x] != 0) n++;
            }
        }
        inkCount = n;
        UpdateCount();
        canvas.Invalidate();
    }

    void ClearCanvas() {
        if (inkCount == 0) return;
        PushHistory();
        for (int y = 0; y < N; y++) {
            for (int x = 0; x < N; x++) cells[y, x] = 0;
        }
        inkCount = 0;
        UpdateCount();
        canvas.Invalidate();
    }

    void UpdateCount() {
        countLabel.Text = "\u0417\u0430\u043a\u0440\u0430\u0448\u0435\u043d\u043e: " + inkCount.ToString();
    }

    void OnPaintCanvas(object sender, PaintEventArgs e) {
        e.Graphics.Clear(Color.White);
        Rectangle clip = e.ClipRectangle;
        int x0 = clip.Left / cell;
        int y0 = clip.Top / cell;
        int x1 = clip.Right / cell;
        int y1 = clip.Bottom / cell;
        if (x0 < 0) x0 = 0;
        if (y0 < 0) y0 = 0;
        if (x1 >= N) x1 = N - 1;
        if (y1 >= N) y1 = N - 1;

        using (SolidBrush ink = new SolidBrush(Color.Black)) {
            for (int y = y0; y <= y1; y++) {
                for (int x = x0; x <= x1; x++) {
                    if (cells[y, x] != 0) {
                        e.Graphics.FillRectangle(ink, x * cell, y * cell, cell, cell);
                    }
                }
            }
        }

        using (Pen minor = new Pen(Color.FromArgb(226, 226, 226)))
        using (Pen major = new Pen(Color.FromArgb(176, 176, 176))) {
            int gx0 = x0;
            int gx1 = x1 + 1;
            int gy0 = y0;
            int gy1 = y1 + 1;
            if (gx1 > N) gx1 = N;
            if (gy1 > N) gy1 = N;
            for (int x = gx0; x <= gx1; x++) {
                Pen pen = (x % 8 == 0) ? major : minor;
                e.Graphics.DrawLine(pen, x * cell, y0 * cell, x * cell, (y1 + 1) * cell);
            }
            for (int y = gy0; y <= gy1; y++) {
                Pen pen = (y % 8 == 0) ? major : minor;
                e.Graphics.DrawLine(pen, x0 * cell, y * cell, (x1 + 1) * cell, y * cell);
            }
        }

        if (hoverX >= 0 && hoverY >= 0) {
            using (Pen hover = new Pen(Color.FromArgb(37, 99, 235))) {
                e.Graphics.DrawRectangle(hover, hoverX * cell, hoverY * cell, cell - 1, cell - 1);
            }
        }
    }

    void SaveCurrentInteractive() {
        try {
            string path = SaveCurrent(animalBox.Text);
            status.ForeColor = Color.FromArgb(20, 110, 40);
            status.Text = "\u0421\u043e\u0445\u0440\u0430\u043d\u0435\u043d\u043e: " + path;
        } catch (InvalidOperationException ex) {
            status.ForeColor = Color.FromArgb(160, 40, 40);
            status.Text = ex.Message;
            animalBox.Focus();
        } catch (Exception ex) {
            status.ForeColor = Color.FromArgb(160, 40, 40);
            status.Text = ex.Message;
            MessageBox.Show(this, ex.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }

    public string SaveCurrent(string animal) {
        string typed = animal == null ? "" : animal.Trim();
        string safe = Sanitize(typed);
        if (safe.Length == 0) {
            throw new InvalidOperationException("\u0412\u0432\u0435\u0434\u0438\u0442\u0435 \u0438\u043c\u044f \u0436\u0438\u0432\u043e\u0442\u043d\u043e\u0433\u043e");
        }

        string folder = Path.Combine(samplesRoot, safe);
        Directory.CreateDirectory(folder);
        int next = 1;
        foreach (string file in Directory.GetFiles(folder, "*.json")) {
            int n;
            string bare = Path.GetFileNameWithoutExtension(file);
            if (int.TryParse(bare, out n) && n >= next) next = n + 1;
        }
        string path = Path.Combine(folder, next.ToString("D3") + ".json");
        File.WriteAllText(path, ToJson(typed), new UTF8Encoding(false));
        return path;
    }

    static string Sanitize(string name) {
        char[] bad = Path.GetInvalidFileNameChars();
        var sb = new StringBuilder(name.Length);
        for (int i = 0; i < name.Length; i++) {
            char c = name[i];
            bool skip = false;
            for (int j = 0; j < bad.Length; j++) {
                if (c == bad[j]) { skip = true; break; }
            }
            if (!skip) sb.Append(c);
        }
        string clean = sb.ToString().Trim().TrimEnd('.');
        if (clean == "." || clean == "..") return "";
        return clean;
    }

    string ToJson(string animal) {
        var sb = new StringBuilder();
        sb.Append("{\n  \"animal\": \"");
        sb.Append(JsonEscape(animal));
        sb.Append("\",\n  \"size\": 64,\n  \"cells\": [\n");
        for (int y = 0; y < N; y++) {
            sb.Append("    [");
            for (int x = 0; x < N; x++) {
                if (x > 0) sb.Append(',');
                sb.Append(cells[y, x] == 0 ? '0' : '1');
            }
            sb.Append(']');
            if (y + 1 < N) sb.Append(',');
            sb.Append('\n');
        }
        sb.Append("  ]\n}\n");
        return sb.ToString();
    }

    static string JsonEscape(string s) {
        var sb = new StringBuilder();
        for (int i = 0; i < s.Length; i++) {
            char c = s[i];
            switch (c) {
                case '\\': sb.Append("\\\\"); break;
                case '"': sb.Append("\\\""); break;
                case '\n': sb.Append("\\n"); break;
                case '\r': sb.Append("\\r"); break;
                case '\t': sb.Append("\\t"); break;
                default:
                    if (c < ' ') {
                        sb.Append("\\u");
                        sb.Append(((int)c).ToString("x4"));
                    } else {
                        sb.Append(c);
                    }
                    break;
            }
        }
        return sb.ToString();
    }

    public void SelfTest() {
        PointerDown(cell / 2, cell / 2, false);
        PointerMove(cell * 63 + cell / 2, cell * 63 + cell / 2);
        PointerUp();
        if (Get(0, 0) != 1 || Get(63, 63) != 1) {
            throw new InvalidOperationException("diagonal endpoints");
        }
        if (Get(0, 1) != 0) {
            throw new InvalidOperationException("diagonal bleed");
        }

        PointerDown(cell * 5 + 1, cell / 2, false);
        PointerMove(cell * 5 + 1, cell * 20 + 1);
        PointerUp();
        if (Get(5, 0) != 1 || Get(5, 10) != 1 || Get(5, 20) != 1) {
            throw new InvalidOperationException("line interpolation");
        }

        string path = SaveCurrent("test");
        string text = File.ReadAllText(path, new UTF8Encoding(false));
        MatchCollection rows = Regex.Matches(text, @"\[(?:[01],){63}[01]\]");
        if (rows.Count != 64) {
            throw new InvalidOperationException("row count " + rows.Count.ToString());
        }
        if (text.IndexOf("\"animal\": \"test\"") < 0) {
            throw new InvalidOperationException("animal field");
        }
        if (!rows[0].Value.StartsWith("[1,")) {
            throw new InvalidOperationException("row 0");
        }
        if (!rows[63].Value.EndsWith(",1]")) {
            throw new InvalidOperationException("row 63");
        }
        string expectedTail = Path.Combine("test", "001.json");
        if (!path.EndsWith(expectedTail)) {
            throw new InvalidOperationException("path " + path);
        }

        string pathCat = SaveCurrent("\u043a\u043e\u0442");
        string catText = File.ReadAllText(pathCat, new UTF8Encoding(false));
        if (catText.IndexOf("\"animal\": \"\u043a\u043e\u0442\"") < 0) {
            throw new InvalidOperationException("cyrillic animal");
        }

        ClearCanvas();
        if (inkCount != 0 || Get(0, 0) != 0) {
            throw new InvalidOperationException("clear");
        }
        SetBrush(3);
        PointerDown(cell * 10 + 1, cell * 10 + 1, false);
        PointerUp();
        if (Get(9, 9) != 1 || Get(10, 10) != 1 || Get(11, 11) != 1 || Get(8, 10) != 0) {
            throw new InvalidOperationException("brush");
        }

        bool emptyRejected = false;
        try {
            SaveCurrent("   ");
        } catch (InvalidOperationException) {
            emptyRejected = true;
        }
        if (!emptyRejected) {
            throw new InvalidOperationException("empty name was accepted");
        }
    }
}
'@

Add-Type -TypeDefinition $source -ReferencedAssemblies System.Windows.Forms, System.Drawing

function Invoke-SelfTest {
    $tmp = Join-Path $env:TEMP ("draw-sample-test-" + [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    $form = $null
    try {
        $form = New-Object DrawSampleForm -ArgumentList $tmp
        $form.SelfTest()
        $sample = Get-ChildItem -LiteralPath (Join-Path $tmp "test") -Filter *.json | Select-Object -First 1
        $json = Get-Content -LiteralPath $sample.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($json.animal -ne "test") { throw "animal json $($json.animal)" }
        if ($json.size -ne 64) { throw "size $($json.size)" }
        if (@($json.cells).Count -ne 64) { throw "rows $(@($json.cells).Count)" }
        $r = 0
        foreach ($row in $json.cells) {
            $line = @($row)
            if ($line.Count -ne 64) { throw "cols row $r = $($line.Count)" }
            foreach ($v in $line) {
                if ($v -ne 0 -and $v -ne 1) { throw "value $v at row $r" }
            }
            $r++
        }
        if ($json.cells[0][0] -ne 1) { throw "origin" }
        if ($json.cells[63][63] -ne 1) { throw "far corner" }
        Write-Output "SELFTEST_OK"
    } finally {
        if ($form -ne $null) { $form.Dispose() }
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    }
}

if ($SelfTest) {
    Invoke-SelfTest
    return
}

try {
    [System.Windows.Forms.Application]::EnableVisualStyles()
    [System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)
    $form = New-Object DrawSampleForm -ArgumentList $samplesRoot
    [System.Windows.Forms.Application]::Run($form)
} catch {
    [System.Windows.Forms.MessageBox]::Show($_.ToString(), "draw-sample")
    exit 1
}
