# Import-Roms-GUI.ps1 - dark-mode drag & drop ROM importer (console-style UI). Imports run in a background runspace, so the window never freezes.
# Needs: Windows PowerShell 5.1 + 7-Zip (for .7z/.rar). Start it through "Import ROMs.lnk" (Scripts\Launch-ImportGui.ps1 shows any fatal error in a dialog).
param([string[]]$ImportNow)
$ErrorActionPreference = 'Stop'
# High-DPI: render at native resolution instead of being bitmap-scaled by Windows.
try { Add-Type -Namespace RomNative -Name Dpi -MemberDefinition '[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool SetProcessDPIAware();' -ErrorAction Stop; [void][RomNative.Dpi]::SetProcessDPIAware() } catch {}
# Dark title bar + dark scrollbars (Windows 10/11); silently skipped if unsupported.
try { Add-Type -Namespace RomNative -Name Win -MemberDefinition '[System.Runtime.InteropServices.DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(System.IntPtr h, int a, ref int v, int s); [System.Runtime.InteropServices.DllImport("uxtheme.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)] public static extern int SetWindowTheme(System.IntPtr h, string a, string b);' -ErrorAction Stop } catch {}
function Set-DarkChrome($ctl, [bool]$title) {
  try {
    if ($title) { $one = 1; [void][RomNative.Win]::DwmSetWindowAttribute($ctl.Handle, 20, [ref]$one, 4); $cap = 0x0017110D; [void][RomNative.Win]::DwmSetWindowAttribute($ctl.Handle, 35, [ref]$cap, 4); $tc = 0x00F3EDE6; [void][RomNative.Win]::DwmSetWindowAttribute($ctl.Handle, 36, [ref]$tc, 4) }
    else { [void][RomNative.Win]::SetWindowTheme($ctl.Handle, 'DarkMode_Explorer', $null) }
  } catch {}
}
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
. (Join-Path $PSScriptRoot 'Scripts\Emu-Common.ps1')
Initialize-EmuFolders
[System.Windows.Forms.Application]::EnableVisualStyles()

$uiCode = @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Windows.Forms;

namespace RomUi {
  public static class G {
    public static readonly Color Bg = Color.FromArgb(13, 17, 23);
    public static readonly Color Card = Color.FromArgb(22, 27, 34);
    public static readonly Color Border = Color.FromArgb(31, 41, 55);
    public static readonly Color Cyan = Color.FromArgb(56, 189, 248);
    public static readonly Color Indigo = Color.FromArgb(99, 102, 241);
    public static readonly Color Text = Color.FromArgb(230, 237, 243);
    public static readonly Color Muted = Color.FromArgb(139, 148, 158);
    public static GraphicsPath Round(RectangleF r, float rad) {
      float d = rad * 2f; if (d > r.Width) d = r.Width; if (d > r.Height) d = r.Height;
      GraphicsPath p = new GraphicsPath();
      if (d <= 0.5f) { p.AddRectangle(r); return p; }
      p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
      p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
      p.CloseFigure(); return p;
    }
    public static void Quality(Graphics g) {
      g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit; g.PixelOffsetMode = PixelOffsetMode.Half;
    }
    public static Color Shift(Color c, int d) {
      return Color.FromArgb(c.A, Math.Max(0, Math.Min(255, c.R + d)), Math.Max(0, Math.Min(255, c.G + d)), Math.Max(0, Math.Min(255, c.B + d)));
    }
  }

  public class CardPanel : Panel {
    public int Radius = 12;
    public Color Fill = G.Card;
    public Color Line = G.Border;
    public CardPanel() {
      SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
      BackColor = G.Bg;
    }
    protected float Sc { get { return DeviceDpi / 96f; } }
    protected override void OnPaint(PaintEventArgs e) {
      G.Quality(e.Graphics);
      RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
      using (GraphicsPath p = G.Round(r, Radius * Sc))
      using (SolidBrush b = new SolidBrush(Fill))
      using (Pen pen = new Pen(Line, 1f)) { e.Graphics.FillPath(b, p); e.Graphics.DrawPath(pen, p); }
    }
  }

  public class DropZone : CardPanel {
    public string Title = "Drop ZIP / 7z packs here";
    public string Subtitle = "or click to browse - consoles are detected automatically";
    bool active, hover;
    public bool Active { get { return active; } set { active = value; Invalidate(); } }
    public DropZone() { Cursor = Cursors.Hand; Radius = 16; }
    protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnPaint(PaintEventArgs e) {
      Graphics g = e.Graphics; G.Quality(g); float s = Sc; bool hot = active || hover;
      Color fill = active ? Color.FromArgb(14, 38, 58) : (hover ? Color.FromArgb(17, 26, 38) : G.Card);
      Color line = hot ? G.Cyan : Color.FromArgb(55, 65, 81);
      RectangleF r = new RectangleF(1.5f, 1.5f, Width - 3f, Height - 3f);
      using (GraphicsPath p = G.Round(r, Radius * s))
      using (SolidBrush b = new SolidBrush(fill))
      using (Pen pen = new Pen(line, 1.6f * s)) {
        pen.DashStyle = DashStyle.Dash; pen.DashPattern = new float[] { 5f, 4f };
        g.FillPath(b, p); g.DrawPath(pen, p);
      }
      using (Font tf = new Font("Segoe UI Semibold", 16f, FontStyle.Regular))
      using (Font sf = new Font("Segoe UI", 10f, FontStyle.Regular)) {
        SizeF ts = g.MeasureString(Title, tf), ss = g.MeasureString(Subtitle, sf);
        float ic = 60f * s, gap = 20f * s, tw = Math.Max(ts.Width, ss.Width);
        float x0 = (Width - (ic + gap + tw)) / 2f, cy = Height / 2f;
        RectangleF cr = new RectangleF(x0, cy - ic / 2f, ic, ic);
        using (LinearGradientBrush gb = new LinearGradientBrush(cr, hot ? G.Cyan : Color.FromArgb(40, 120, 170), hot ? G.Indigo : Color.FromArgb(70, 72, 170), 45f))
          g.FillEllipse(gb, cr);
        using (Pen ap = new Pen(Color.White, 3.2f * s)) {
          ap.StartCap = LineCap.Round; ap.EndCap = LineCap.Round; ap.LineJoin = LineJoin.Round;
          float cx = cr.X + ic / 2f, top = cr.Y + ic * 0.24f, bot = cr.Y + ic * 0.62f, w = ic * 0.17f;
          g.DrawLine(ap, cx, top, cx, bot);
          g.DrawLines(ap, new PointF[] { new PointF(cx - w, bot - w), new PointF(cx, bot), new PointF(cx + w, bot - w) });
          g.DrawLine(ap, cx - ic * 0.2f, cr.Y + ic * 0.76f, cx + ic * 0.2f, cr.Y + ic * 0.76f);
        }
        float tx = x0 + ic + gap, ty = cy - (ts.Height + ss.Height) / 2f;
        using (SolidBrush tb = new SolidBrush(G.Text)) g.DrawString(Title, tf, tb, tx, ty);
        using (SolidBrush sb = new SolidBrush(G.Muted)) g.DrawString(Subtitle, sf, sb, tx, ty + ts.Height);
      }
    }
  }

  public class ModernButton : Button {
    public string Kind = "secondary";
    bool hover, down;
    public ModernButton() {
      SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
      FlatStyle = FlatStyle.Flat; FlatAppearance.BorderSize = 0; BackColor = G.Bg; Cursor = Cursors.Hand;
      Font = new Font("Segoe UI Semibold", 10.5f, FontStyle.Regular);
    }
    protected override bool ShowFocusCues { get { return false; } }
    protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = false; down = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { down = true; Invalidate(); base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { down = false; Invalidate(); base.OnMouseUp(e); }
    protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnPaint(PaintEventArgs e) {
      Graphics g = e.Graphics; G.Quality(g); float s = DeviceDpi / 96f;
      g.Clear(G.Bg);
      RectangleF r = new RectangleF(1.5f, 1.5f, Width - 3f, Height - 3f);
      Color c1, c2, border = Color.Empty, txt = Color.White;
      if (Kind == "primary") { c1 = G.Cyan; c2 = G.Indigo; }
      else if (Kind == "success") { c1 = Color.FromArgb(34, 197, 94); c2 = Color.FromArgb(16, 148, 120); }
      else { c1 = hover ? Color.FromArgb(31, 41, 55) : G.Card; c2 = c1; border = hover ? G.Cyan : Color.FromArgb(55, 65, 81); txt = G.Text; }
      if (Enabled) { if (hover && Kind != "secondary") { c1 = G.Shift(c1, 22); c2 = G.Shift(c2, 22); } if (down) { c1 = G.Shift(c1, -26); c2 = G.Shift(c2, -26); } }
      else { c1 = Color.FromArgb(30, 36, 44); c2 = c1; border = Color.FromArgb(40, 46, 54); txt = Color.FromArgb(100, 110, 122); }
      using (GraphicsPath p = G.Round(r, 11f * s)) {
        if (Enabled && hover && Kind != "secondary") {
          using (Pen glow = new Pen(Color.FromArgb(55, c1), 5f * s)) g.DrawPath(glow, p);
        }
        using (LinearGradientBrush b = new LinearGradientBrush(new RectangleF(0, 0, Math.Max(1, Width), Math.Max(1, Height)), c1, c2, LinearGradientMode.Horizontal)) g.FillPath(b, p);
        if (border != Color.Empty) using (Pen pen = new Pen(border, 1.4f * s)) g.DrawPath(pen, p);
      }
      using (StringFormat sf = new StringFormat()) {
        sf.Alignment = StringAlignment.Center; sf.LineAlignment = StringAlignment.Center; sf.Trimming = StringTrimming.EllipsisCharacter; sf.FormatFlags = StringFormatFlags.NoWrap;
        using (SolidBrush tb = new SolidBrush(txt)) g.DrawString(Text, Font, tb, new RectangleF(0, 0, Width, Height), sf);
      }
    }
  }

  public class SystemCard : Control {
    public string Label = ""; public int Count = 0; bool hover;
    public SystemCard() {
      SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
      BackColor = G.Bg;
    }
    protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnPaint(PaintEventArgs e) {
      Graphics g = e.Graphics; G.Quality(g); float s = DeviceDpi / 96f; bool has = Count > 0;
      RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
      Color fill = has ? G.Card : Color.FromArgb(15, 19, 25);
      Color line = hover ? Color.FromArgb(150, G.Cyan) : (has ? Color.FromArgb(38, 52, 70) : Color.FromArgb(24, 30, 38));
      using (GraphicsPath p = G.Round(r, 10f * s))
      using (SolidBrush b = new SolidBrush(fill))
      using (Pen pen = new Pen(line, 1f)) { g.FillPath(b, p); g.DrawPath(pen, p); }
      if (has) {
        RectangleF bar = new RectangleF(11f * s, Height / 2f - 15f * s, 3.5f * s, 30f * s);
        using (GraphicsPath bp = G.Round(bar, 2f * s))
        using (LinearGradientBrush gb = new LinearGradientBrush(bar, G.Cyan, G.Indigo, 90f)) g.FillPath(gb, bp);
      }
      using (Font cf = new Font("Segoe UI Semibold", 16f, FontStyle.Regular))
      using (Font nf = new Font("Segoe UI", 9f, FontStyle.Regular))
      using (SolidBrush cb = new SolidBrush(has ? G.Text : Color.FromArgb(72, 79, 88)))
      using (SolidBrush nb = new SolidBrush(has ? G.Muted : Color.FromArgb(88, 96, 105))) {
        g.DrawString(Count.ToString("N0"), cf, cb, 24f * s, 7f * s);
        g.DrawString(Label, nf, nb, 25f * s, Height - 24f * s);
      }
    }
  }

  public class SlimProgress : Control {
    Timer t; float pos = -0.3f; bool running;
    public SlimProgress() {
      SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
      BackColor = G.Bg; t = new Timer(); t.Interval = 16;
      t.Tick += delegate { pos += 0.014f; if (pos > 1.0f) pos = -0.3f; Invalidate(); };
    }
    public bool Running {
      get { return running; }
      set { running = value; pos = -0.3f; if (running) t.Start(); else t.Stop(); Invalidate(); }
    }
    protected override void Dispose(bool disposing) { if (disposing && t != null) { t.Stop(); t.Dispose(); } base.Dispose(disposing); }
    protected override void OnPaint(PaintEventArgs e) {
      Graphics g = e.Graphics; G.Quality(g);
      RectangleF r = new RectangleF(0, 0, Width, Height);
      using (GraphicsPath track = G.Round(r, Height / 2f)) {
        using (SolidBrush tb = new SolidBrush(G.Border)) g.FillPath(tb, track);
        if (running) {
          float w = Width * 0.3f, x = pos * Width;
          RectangleF seg = new RectangleF(x, 0, w, Height);
          g.SetClip(track, CombineMode.Replace);
          using (LinearGradientBrush gb = new LinearGradientBrush(new RectangleF(x - 1, 0, w + 2, Height), G.Cyan, G.Indigo, LinearGradientMode.Horizontal))
            g.FillRectangle(gb, seg);
          g.ResetClip();
        }
      }
    }
  }

  public class HeaderBar : Control {
    public string Title = "ROM Importer"; public string Subtitle = ""; public string Pill = "";
    public HeaderBar() {
      SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
      BackColor = G.Bg;
    }
    protected override void OnPaint(PaintEventArgs e) {
      Graphics g = e.Graphics; G.Quality(g); float s = DeviceDpi / 96f;
      using (LinearGradientBrush bg = new LinearGradientBrush(new RectangleF(0, 0, Width, Math.Max(1, Height)), Color.FromArgb(24, 31, 42), G.Bg, 90f)) g.FillRectangle(bg, 0, 0, Width, Height);
      float lh = 2f * s;
      using (LinearGradientBrush line = new LinearGradientBrush(new RectangleF(0, 0, Width, Math.Max(1, Height)), G.Cyan, Color.FromArgb(0, G.Indigo), LinearGradientMode.Horizontal))
        g.FillRectangle(line, 0, Height - lh, Width, lh);
      float lg = 46f * s, lx = 28f * s, ly = (Height - lg) / 2f - 1f * s;
      RectangleF lr = new RectangleF(lx, ly, lg, lg);
      using (GraphicsPath lp = G.Round(lr, 12f * s))
      using (LinearGradientBrush lb = new LinearGradientBrush(lr, G.Cyan, G.Indigo, 45f)) g.FillPath(lb, lp);
      PointF[] tri = new PointF[] { new PointF(lx + lg * 0.38f, ly + lg * 0.28f), new PointF(lx + lg * 0.38f, ly + lg * 0.72f), new PointF(lx + lg * 0.74f, ly + lg * 0.5f) };
      using (SolidBrush wb = new SolidBrush(Color.White)) g.FillPolygon(wb, tri);
      float tx = lx + lg + 16f * s;
      using (Font tf = new Font("Segoe UI Semibold", 20f, FontStyle.Regular))
      using (Font sf = new Font("Segoe UI", 9.75f, FontStyle.Regular))
      using (SolidBrush tb = new SolidBrush(G.Text))
      using (SolidBrush sb = new SolidBrush(G.Muted)) {
        SizeF ts = g.MeasureString(Title, tf), ss = g.MeasureString(Subtitle, sf);
        float ty = (Height - lh - (ts.Height + ss.Height - 2f * s)) / 2f;
        g.DrawString(Title, tf, tb, tx, ty);
        g.DrawString(Subtitle, sf, sb, tx + 2f * s, ty + ts.Height - 2f * s);
      }
      if (!string.IsNullOrEmpty(Pill)) {
        using (Font pf = new Font("Segoe UI Semibold", 10f, FontStyle.Regular)) {
          SizeF ps = g.MeasureString(Pill, pf);
          float pw = ps.Width + 40f * s, ph = 32f * s, px = Width - 28f * s - pw, py = (Height - lh - ph) / 2f;
          RectangleF pr = new RectangleF(px, py, pw, ph);
          using (GraphicsPath pp = G.Round(pr, ph / 2f))
          using (SolidBrush pb = new SolidBrush(Color.FromArgb(14, 38, 58)))
          using (Pen pen = new Pen(Color.FromArgb(120, G.Cyan), 1f)) { g.FillPath(pb, pp); g.DrawPath(pen, pp); }
          using (SolidBrush dot = new SolidBrush(G.Cyan)) g.FillEllipse(dot, px + 13f * s, py + ph / 2f - 3.5f * s, 7f * s, 7f * s);
          using (SolidBrush cb = new SolidBrush(G.Cyan)) g.DrawString(Pill, pf, cb, px + 26f * s, py + (ph - ps.Height) / 2f);
        }
      }
    }
  }
}
'@
Add-Type -TypeDefinition $uiCode -ReferencedAssemblies System.Windows.Forms, System.Drawing

$bg = [Drawing.Color]::FromArgb(13,17,23); $panel = [Drawing.Color]::FromArgb(22,27,34); $fg = [Drawing.Color]::FromArgb(230,237,243)
$accent = [Drawing.Color]::FromArgb(56,189,248); $green = [Drawing.Color]::FromArgb(34,197,94); $muted = [Drawing.Color]::FromArgb(139,148,158); $amber = [Drawing.Color]::FromArgb(251,191,36)
$fBody = New-Object Drawing.Font('Segoe UI', 10); $fMono = New-Object Drawing.Font('Consolas', 10)

$form = New-Object Windows.Forms.Form
$form.AutoScaleDimensions = New-Object Drawing.SizeF(96, 96); $form.AutoScaleMode = 'Dpi'
$form.Text = 'ROM Importer'; $form.ClientSize = New-Object Drawing.Size(1120, 900); $form.StartPosition = 'CenterScreen'
$form.BackColor = $bg; $form.ForeColor = $fg; $form.Font = $fBody; $form.AllowDrop = $true; $form.MinimumSize = New-Object Drawing.Size(1000, 820)

$tbl = New-Object Windows.Forms.TableLayoutPanel; $tbl.Dock = 'Fill'; $tbl.ColumnCount = 1; $tbl.RowCount = 9; $tbl.BackColor = $bg; $tbl.Padding = New-Object Windows.Forms.Padding(0)
[void]$tbl.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
foreach ($h in @(88, 148, 74, 42, 300, 0)) { [void]$tbl.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute', $h))) }
[void]$tbl.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 100)))
[void]$tbl.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute', 22)))
[void]$tbl.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute', 46)))
$form.Controls.Add($tbl)

# --- header bar ---
$hdr = New-Object RomUi.HeaderBar; $hdr.Dock = 'Fill'; $hdr.Margin = New-Object Windows.Forms.Padding(0)
$hdr.Title = 'ROM Importer'; $hdr.Subtitle = 'Drop packs or single ROMs - consoles are detected and sorted into your ES-DE + RetroArch library'
$tbl.Controls.Add($hdr, 0, 0)

# --- drop zone ---
$drop = New-Object RomUi.DropZone; $drop.Dock = 'Fill'; $drop.Margin = New-Object Windows.Forms.Padding(28, 18, 28, 0); $drop.AllowDrop = $true
$drop.Title = 'Drag & drop ZIP / 7z files here'; $drop.Subtitle = 'or click to browse  -  .zip  .7z  .rar and loose ROMs / disc images'
$tbl.Controls.Add($drop, 0, 1)

# --- action buttons ---
$btnRow = New-Object Windows.Forms.FlowLayoutPanel; $btnRow.Dock = 'Fill'; $btnRow.FlowDirection = 'LeftToRight'; $btnRow.WrapContents = $false; $btnRow.BackColor = $bg; $btnRow.Margin = New-Object Windows.Forms.Padding(28, 16, 28, 0)
function New-Btn($text, $w, $kind) { $b = New-Object RomUi.ModernButton; $b.Text = $text; $b.Kind = $kind; $b.Size = New-Object Drawing.Size($w, 48); $b.Margin = New-Object Windows.Forms.Padding(0, 0, 14, 0); $btnRow.Controls.Add($b); return $b }
$btnPick = New-Btn 'Select ZIP / 7z File(s)...' 270 'primary'
$btnLaunch = New-Btn 'Launch Emulator' 200 'success'
$btnFolder = New-Btn 'Open ROMs Folder' 200 'secondary'
$chkMove = New-Object Windows.Forms.CheckBox; $chkMove.Text = 'Move originals to _archive_backup after import'; $chkMove.ForeColor = $muted; $chkMove.BackColor = $bg; $chkMove.AutoSize = $true; $chkMove.Margin = New-Object Windows.Forms.Padding(10, 14, 0, 0); $chkMove.Cursor = 'Hand'; $btnRow.Controls.Add($chkMove)
$tbl.Controls.Add($btnRow, 0, 2)

# --- library overview ---
$ovLbl = New-Object Windows.Forms.Label; $ovLbl.Text = 'LIBRARY OVERVIEW  (working games per system)'; $ovLbl.ForeColor = $muted; $ovLbl.BackColor = $bg; $ovLbl.Font = New-Object Drawing.Font('Segoe UI Semibold', 9.5); $ovLbl.Dock = 'Fill'; $ovLbl.TextAlign = 'BottomLeft'; $ovLbl.Margin = New-Object Windows.Forms.Padding(30, 0, 28, 6)
$tbl.Controls.Add($ovLbl, 0, 3)
$grid = New-Object Windows.Forms.FlowLayoutPanel; $grid.Dock = 'Fill'; $grid.BackColor = $bg; $grid.AutoScroll = $false; $grid.Margin = New-Object Windows.Forms.Padding(28, 0, 28, 0); $grid.WrapContents = $true
$tbl.Controls.Add($grid, 0, 4)

# --- amber warning banner (collapsed until needed) ---
$warnCard = New-Object RomUi.CardPanel; $warnCard.Dock = 'Fill'; $warnCard.Fill = [Drawing.Color]::FromArgb(36,29,12); $warnCard.Line = [Drawing.Color]::FromArgb(180,83,9); $warnCard.Padding = New-Object Windows.Forms.Padding(16, 8, 16, 8); $warnCard.Margin = New-Object Windows.Forms.Padding(28, 8, 28, 0); $warnCard.Visible = $false
$warn = New-Object Windows.Forms.Label; $warn.Text = ''; $warn.ForeColor = $amber; $warn.BackColor = $warnCard.Fill; $warn.AutoSize = $false; $warn.Dock = 'Fill'; $warn.TextAlign = 'MiddleLeft'; $warnCard.Controls.Add($warn)
$tbl.Controls.Add($warnCard, 0, 5)

# --- activity log ---
$logCard = New-Object RomUi.CardPanel; $logCard.Dock = 'Fill'; $logCard.Fill = [Drawing.Color]::FromArgb(1,4,9); $logCard.Line = [Drawing.Color]::FromArgb(31,41,55); $logCard.Padding = New-Object Windows.Forms.Padding(14, 12, 10, 10); $logCard.Margin = New-Object Windows.Forms.Padding(28, 12, 28, 0)
$log = New-Object Windows.Forms.TextBox; $log.Multiline = $true; $log.ReadOnly = $true; $log.ScrollBars = 'Vertical'; $log.BackColor = $logCard.Fill; $log.ForeColor = [Drawing.Color]::FromArgb(125,211,252); $log.Font = $fMono; $log.BorderStyle = 'None'; $log.Dock = 'Fill'
$logCard.Controls.Add($log)
$tbl.Controls.Add($logCard, 0, 6)

# --- progress + status ---
$prog = New-Object RomUi.SlimProgress; $prog.Dock = 'Fill'; $prog.Margin = New-Object Windows.Forms.Padding(28, 8, 28, 8)
$tbl.Controls.Add($prog, 0, 7)
$statusRow = New-Object Windows.Forms.Panel; $statusRow.Dock = 'Fill'; $statusRow.BackColor = $bg; $statusRow.Margin = New-Object Windows.Forms.Padding(28, 0, 28, 0)
$status = New-Object Windows.Forms.Label; $status.Text = 'Ready.'; $status.ForeColor = $muted; $status.BackColor = $bg; $status.AutoSize = $false; $status.AutoEllipsis = $true; $status.Dock = 'Fill'; $status.TextAlign = 'MiddleLeft'; $statusRow.Controls.Add($status)
$elapsed = New-Object Windows.Forms.Label; $elapsed.Text = ''; $elapsed.ForeColor = $muted; $elapsed.BackColor = $bg; $elapsed.Font = $fMono; $elapsed.AutoSize = $true; $elapsed.Dock = 'Right'; $elapsed.TextAlign = 'MiddleRight'; $statusRow.Controls.Add($elapsed)
$tbl.Controls.Add($statusRow, 0, 8)

$script:Queue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
$script:Job = $null
Set-EmuLogQueue $script:Queue

function Set-Warn([string]$text) {
  $sc = 1.0; try { $sc = $form.DeviceDpi / 96.0 } catch {}
  $warn.Text = $text
  if ($text) { $warnCard.Visible = $true; $tbl.RowStyles[5].Height = [single](84 * $sc) } else { $warnCard.Visible = $false; $tbl.RowStyles[5].Height = [single]0 }
}

function Show-GuiError([string]$Where, $Err) {
  $msg = ('[{0}] {1}: {2}' -f (Get-Date -Format 's'), $Where, ($Err | Out-String).Trim())
  try { Add-Content -LiteralPath (Join-Path $script:LogDir 'gui-error.log') -Value $msg } catch {}
  try { $log.AppendText($msg + [Environment]::NewLine) } catch {}
  try { [void][Windows.Forms.MessageBox]::Show(("Something went wrong ({0}):" -f $Where) + [Environment]::NewLine + [Environment]::NewLine + ($Err | Out-String).Trim() + [Environment]::NewLine + [Environment]::NewLine + 'Details were saved to Logs\gui-error.log', 'ROM Importer', 'OK', 'Error') } catch {}
}

function Fit-Grid {
  if ($grid.Controls.Count -eq 0) { return }
  $c0 = $grid.Controls[0]; $cw = $c0.Width + $c0.Margin.Horizontal; $ch = $c0.Height + $c0.Margin.Vertical
  $per = [Math]::Max(1, [int][Math]::Floor($grid.ClientSize.Width / $cw)); $rows = [Math]::Ceiling($grid.Controls.Count / $per)
  $h = [single]($rows * $ch)
  if ([Math]::Abs($tbl.RowStyles[4].Height - $h) -gt 0.5) { $tbl.RowStyles[4].Height = $h }
}
$grid.Add_SizeChanged({ try { Fit-Grid } catch {} })

function Update-Overview {
  $grid.SuspendLayout(); $grid.Controls.Clear()
  $c = Get-LibraryCounts; $total = 0
  foreach ($k in $script:Pretty.Keys) {
    $n = [int]$c[$k]; $total += $n
    $card = New-Object RomUi.SystemCard; $card.Size = New-Object Drawing.Size(158, 68); $card.Margin = New-Object Windows.Forms.Padding(0, 0, 10, 10)
    $card.Label = [string]$script:Pretty[$k]; $card.Count = $n; $card.AllowDrop = $true
    $grid.Controls.Add($card)
  }
  $grid.ResumeLayout()
  $ovLbl.Text = ('LIBRARY OVERVIEW  -  {0:N0} working games' -f $total)
  $hdr.Pill = ('{0:N0} games in library' -f $total); $hdr.Invalidate()
  Fit-Grid
}

function Read-LogQueue {
  $line = $null; $n = 0
  while ($n -lt 400 -and $script:Queue.TryDequeue([ref]$line)) { $log.AppendText($line + [Environment]::NewLine); $n++ }
}

# Runs the import in a separate runspace (own thread). The UI thread only polls a queue, so the window stays responsive.
function Start-Import([string[]]$files) {
  $files = @($files | Where-Object { $_ -and ([IO.Path]::GetExtension($_).ToLower() -ne '.torrent') })
  if ($files.Count -eq 0) { return }
  if ($script:Job) { $log.AppendText('An import is already running - wait for it to finish, then drop the next file.' + [Environment]::NewLine); return }
  try {
    $btnPick.Enabled = $false; Set-Warn ''; $status.ForeColor = $muted; $status.Text = ('Importing {0} item(s) in the background...' -f $files.Count)
    $prog.Running = $true; $elapsed.Text = '00:00'
    $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript({
      param($common, $paths, $move, $queue)
      $ErrorActionPreference = 'Continue'
      try { . $common; Set-EmuLogQueue $queue; Invoke-RomImport -Paths $paths -MoveOriginals:$move }
      catch { @{ Error = ($_ | Out-String).Trim() } }
    }).AddArgument((Join-Path $PSScriptRoot 'Scripts\Emu-Common.ps1')).AddArgument($files).AddArgument([bool]$chkMove.Checked).AddArgument($script:Queue)
    $script:Job = @{ PS = $ps; RS = $rs; Handle = $ps.BeginInvoke(); Start = Get-Date }
  } catch {
    $script:Job = $null; $prog.Running = $false; $btnPick.Enabled = $true; $status.Text = 'Could not start the import.'
    Show-GuiError 'start import' $_
  }
}

function Complete-Import {
  $job = $script:Job; $script:Job = $null
  $res = $null; $err = $null
  try {
    $out = @($job.PS.EndInvoke($job.Handle))
    $hash = @($out | Where-Object { $_ -and $_.psobject.BaseObject -is [hashtable] }) | Select-Object -Last 1
    if ($hash) { $res = $hash.psobject.BaseObject }
  } catch { $err = ($_ | Out-String).Trim() }
  finally { try { $job.PS.Dispose(); $job.RS.Close(); $job.RS.Dispose() } catch {} }
  Read-LogQueue
  $prog.Running = $false; $btnPick.Enabled = $true
  try {
    if ($res -and $res.Error) { $err = $res.Error }
    if ($err -or -not $res) {
      if (-not $err) { $err = 'The importer returned no result.' }
      $status.ForeColor = [Drawing.Color]::FromArgb(248,113,113); $status.Text = 'Import failed - see log.'
      Show-GuiError 'import' $err
    } else {
      $sys = @($res.Counts.Keys | ForEach-Object { $script:Pretty[$_] }) -join ', '
      if (-not $sys) { $sys = 'your library' }
      $msg = ('Imported {0} games into {1} - ready in ES-DE and RetroArch!' -f $res.Total, $sys)
      if ($res.Pending.Count) { $msg += ('  (still downloading: ' + ($res.Pending -join ', ') + ')') }
      Write-EmuLog $msg; Read-LogQueue
      $status.ForeColor = $green; $status.Text = $msg
      if ($res.Unsorted -gt 0) {
        $dirs = @($res.UnsortedDirs | Select-Object -Unique) -join [Environment]::NewLine
        $names = @($res.UnsortedNames | Select-Object -First 12) -join ', '
        Set-Warn ('WARNING: {0} file(s) could not be matched to a console and were moved to ROMs\_unsorted (ES-DE does not scan that folder). Put the console name in the archive name (e.g. "PS2", "Wii") or move the files into the right ROMs\<system> folder.' -f $res.Unsorted)
        $status.ForeColor = $amber
        $answer = [Windows.Forms.MessageBox]::Show(("{0} file(s) were not imported into a console folder because the console could not be detected:" -f $res.Unsorted) + [Environment]::NewLine + $names + [Environment]::NewLine + [Environment]::NewLine + 'Why: disc images (.iso / .bin / .cue / .chd) look the same for every console, so the console must be in the archive or folder name (for example "Sony PlayStation 2" or "PS2").' + [Environment]::NewLine + [Environment]::NewLine + 'They were safely moved to:' + [Environment]::NewLine + $dirs + [Environment]::NewLine + [Environment]::NewLine + 'Open that folder now?', 'ROM Importer - some files need sorting', 'YesNo', 'Warning')
        if ($answer -eq 'Yes') { Start-Process explorer.exe (Join-Path $script:RomRoot '_unsorted') }
      }
    }
  } catch { Show-GuiError 'finish import' $_ }
  finally { try { Update-Overview } catch { Show-GuiError 'refresh overview' $_ } }
}

$timer = New-Object Windows.Forms.Timer; $timer.Interval = 200
$timer.Add_Tick({
  try {
    Read-LogQueue
    if ($script:Job) {
      $el = (Get-Date) - $script:Job.Start; $elapsed.Text = ('{0:00}:{1:00}' -f [int][Math]::Floor($el.TotalMinutes), $el.Seconds)
      if ($script:Job.Handle.IsCompleted) { Complete-Import }
    }
  } catch { $timer.Stop(); Show-GuiError 'progress timer' $_ }
})
$timer.Start()

$pickFiles = {
  try {
    if ($script:Job) { return }
    $dlg = New-Object Windows.Forms.OpenFileDialog; $dlg.Multiselect = $true; $dlg.Title = 'Select ROM archives or ROM files'
    $dlg.Filter = 'ROM archives & ROMs|*.zip;*.7z;*.rar;*.nes;*.fds;*.sfc;*.smc;*.z64;*.n64;*.v64;*.gdi;*.cdi;*.chd;*.cue;*.iso;*.rvz;*.gcz;*.ciso;*.gcm;*.wbfs;*.md;*.gen;*.smd;*.gb;*.gbc;*.gba;*.nds;*.sms;*.gg;*.32x;*.cso;*.pbp|All files|*.*'
    $dlg.InitialDirectory = (Join-Path $env:USERPROFILE 'Downloads')
    if ($dlg.ShowDialog() -eq 'OK') { Start-Import $dlg.FileNames }
  } catch { Show-GuiError 'file picker' $_ }
}
$btnPick.Add_Click($pickFiles)
$drop.Add_Click($pickFiles)
$dragEnter = { param($s, $e) if ($e.Data.GetDataPresent([Windows.Forms.DataFormats]::FileDrop)) { $e.Effect = 'Copy'; $drop.Active = $true } }
$dragLeave = { $drop.Active = $false }
$dragDrop = { param($s, $e) $drop.Active = $false; try { Start-Import ([string[]]$e.Data.GetData([Windows.Forms.DataFormats]::FileDrop)) } catch { Show-GuiError 'drag and drop' $_ } }
foreach ($c in @($form, $tbl, $hdr, $drop, $btnRow, $grid, $warnCard, $warn, $logCard, $log, $statusRow, $status, $prog)) { $c.AllowDrop = $true; $c.Add_DragEnter($dragEnter); $c.Add_DragLeave($dragLeave); $c.Add_DragDrop($dragDrop) }
$btnLaunch.Add_Click({
  try {
    $es = Join-Path $script:EmuRoot 'ES-DE\ES-DE.exe'; $ra = Join-Path $script:EmuRoot 'RetroArch\retroarch.exe'
    if (Test-Path $es) { Start-Process $es -WorkingDirectory (Split-Path $es) } elseif (Test-Path $ra) { Start-Process $ra -WorkingDirectory (Split-Path $ra) }
  } catch { Show-GuiError 'launch emulator' $_ }
})
$btnFolder.Add_Click({ try { Start-Process explorer.exe $script:RomRoot } catch { Show-GuiError 'open folder' $_ } })
$form.Add_FormClosing({
  param($s, $e)
  if ($script:Job) {
    $a = [Windows.Forms.MessageBox]::Show('An import is still running. Closing now stops it (files already moved stay in your library). Close anyway?', 'ROM Importer', 'YesNo', 'Question')
    if ($a -ne 'Yes') { $e.Cancel = $true; return }
    try { $script:Job.PS.Stop(); $script:Job.RS.Close() } catch {}
  }
  $timer.Stop(); $prog.Running = $false
})
$form.Add_HandleCreated({ Set-DarkChrome $form $true })
$log.Add_HandleCreated({ Set-DarkChrome $log $false })
$form.Add_Shown({
  try {
    Update-Overview; Write-EmuLog ('Library: ' + $script:RomRoot)
    if ($ImportNow -and $ImportNow.Count) { Start-Import $ImportNow }
  } catch { Show-GuiError 'startup' $_ }
})
[void]$form.ShowDialog()
