# Traductor de chat para Black Desert: el atajo de atajo.txt funciona solo con el juego en foco.
# Traduce, abre el chat, pega y envia (un mensaje por cada Enter tuyo). Lee el chat con OCR, no la memoria del juego.
$codigo = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.Net;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

public class TraductorBDO : Form
{
    [DllImport("user32.dll", SetLastError = true)] static extern bool RegisterHotKey(IntPtr h, int id, uint mod, uint vk);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h, int id);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);

    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int vk);
    [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);

    const int WM_HOTKEY = 0x0312;
    const uint MOD_NOREPEAT = 0x4000;
    static uint modAtajo = 0, vkAtajo = 0x78;
    static string nombreAtajo = "F9";
    static uint modLeer = 0, vkLeer = 0x79;
    static string nombreLeer = "F10";

    // Formato: F9, Shift+F9, Ctrl+Shift+T...
    public static void LeerAtajo(string s) { Analizar(s, out modAtajo, out vkAtajo); nombreAtajo = s.Trim(); }
    public static void LeerAtajoLectura(string s) { Analizar(s, out modLeer, out vkLeer); nombreLeer = s.Trim(); }
    static void Analizar(string s, out uint modSal, out uint vkSal)
    {
        uint mod = 0, vk = 0;
        foreach (string parte in s.Split('+'))
        {
            string k = parte.Trim();
            string b = k.ToLowerInvariant();
            if (b == "shift") mod |= 4;
            else if (b == "ctrl" || b == "control") mod |= 2;
            else if (b == "alt") mod |= 1;
            else
            {
                if (vk != 0) throw new Exception("Atajo no v\u00e1lido: " + s);
                if (k.Length == 1 && char.IsDigit(k[0])) k = "D" + k;
                Keys tecla;
                if (!Enum.TryParse<Keys>(k, true, out tecla) || (int)tecla <= 0 || (int)tecla > 254)
                    throw new Exception("Tecla no reconocida: " + parte);
                vk = (uint)tecla;
            }
        }
        if (vk == 0) throw new Exception("Al atajo le falta una tecla: " + s);
        modSal = mod; vkSal = vk;
    }
    public static string Ver() { return modAtajo + "/" + vkAtajo; }

    readonly TextBox texto = new TextBox();
    readonly ComboBox idioma = new ComboBox();
    readonly Label estado = new Label();
    readonly NotifyIcon icono = new NotifyIcon();
    readonly System.Windows.Forms.Timer reloj = new System.Windows.Forms.Timer();
    readonly string[] codigos = { "en", "pt", "fr", "de", "ru", "ko" };
    // --- lectura del chat ---
    public static Func<string, string> Ocr;
    public static string ErrorOcr = "";
    public static string Carpeta = ".";
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
    readonly System.Windows.Forms.Timer lector = new System.Windows.Forms.Timer();
    readonly Dictionary<string, string> memoria = new Dictionary<string, string>();
    readonly string captura = Path.Combine(Path.GetTempPath(), "traductor_bdo_chat.png");
    Panel2 panel;
    Rectangle zona = Rectangle.Empty;
    bool leyendo, procesando, registradoLeer, eligiendo;
    string ultimo = "";
    DateTime pausa = DateTime.MinValue;

    // Coordenadas reales de pantalla aunque Windows use escala de 125 % o 150 %.
    static IntPtr PonerDpi(IntPtr c) { try { return SetThreadDpiAwarenessContext(c); } catch { return IntPtr.Zero; } }
    static IntPtr DpiReal() { return PonerDpi(new IntPtr(-4)); }
    static void DpiAntes(IntPtr c) { if (c != IntPtr.Zero) PonerDpi(c); }

    // Panel de traduccion: se arrastra por la barra y se agranda por la esquina.
    // El resto deja pasar los clics al juego y nunca le quita el foco.
    class Panel2 : Form
    {
        [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
        [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int i, int v);
        [StructLayout(LayoutKind.Sequential)] struct InfoCursor { public int Tam, Estado; public IntPtr Cursor; public int X, Y; }
        [DllImport("user32.dll")] static extern bool GetCursorInfo(ref InfoCursor c);
        const int Barra = 22, Esquina = 20, Riel = 16;
        const TextFormatFlags Formato = TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix | TextFormatFlags.TextBoxControl;
        public string Contenido = "", Aviso = "";
        int subida, altoTexto; // pixeles subidos desde el final; 0 = mensajes mas nuevos
        bool desplazando, hayNuevos; int agarre;
        public Action AlSoltar;
        public bool Moviendo;
        bool tamano, atravesable = true;
        Point raton; Rectangle inicio;
        readonly Font letra = new Font("Segoe UI", 15, FontStyle.Regular, GraphicsUnit.Pixel);
        readonly Font chica = new Font("Segoe UI", 12, FontStyle.Regular, GraphicsUnit.Pixel);

        public Panel2()
        {
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            AutoScaleMode = AutoScaleMode.None;
            ShowInTaskbar = false; DoubleBuffered = true; ResizeRedraw = true;
            BackColor = Color.FromArgb(18, 18, 22);
            Opacity = 0.88;
        }
        protected override bool ShowWithoutActivation { get { return true; } }
        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams c = base.CreateParams;
                c.ExStyle |= 0x08000000 | 0x00000008 | 0x00000080 | 0x00000020; // sin foco, encima, sin Alt+Tab, clics al juego
                return c;
            }
        }
        protected override void WndProc(ref Message m)
        {
            if (m.Msg == 0x0021) { m.Result = new IntPtr(3); return; } // MA_NOACTIVATE
            base.WndProc(ref m);
        }
        Rectangle Area { get { return new Rectangle(6, Barra + 4, Width - 12 - Riel, Height - Barra - 8); } }
        int Maximo { get { return Math.Max(0, altoTexto - Area.Height); } }
        int Medir(string t)
        {
            if (t.Length == 0) return 0;
            return TextRenderer.MeasureText(t, letra, new Size(Area.Width, 100000), Formato).Height;
        }
        public void Poner(string t)
        {
            if (t != Contenido)
            {
                int antes = altoTexto;
                Contenido = t;
                altoTexto = Medir(t);
                // Si estas leyendo mensajes viejos, no te mueve de donde estas.
                if (subida > 0) { subida += Math.Max(0, altoTexto - antes); hayNuevos = true; }
            }
            Subir(0);
        }
        public void Subir(int px)
        {
            subida = Math.Max(0, Math.Min(Maximo, subida + px));
            if (subida == 0) hayNuevos = false;
            Invalidate();
        }
        public int Subida { get { return subida; } }
        protected override void OnSizeChanged(EventArgs e) { base.OnSizeChanged(e); altoTexto = Medir(Contenido); Subir(0); }
        protected override void OnMouseWheel(MouseEventArgs e) { Subir(e.Delta / 2); }
        Rectangle Pista { get { return new Rectangle(Width - Riel, Barra + 2, Riel - 4, Math.Max(10, Height - Barra - Esquina - 4)); } }
        Rectangle Tirador
        {
            get
            {
                Rectangle p = Pista;
                if (Maximo == 0) return p;
                int al = Math.Min(p.Height, Math.Max(24, p.Height * Area.Height / altoTexto));
                return new Rectangle(p.X, p.Y + (int)((long)(p.Height - al) * (Maximo - subida) / Maximo), p.Width, al);
            }
        }
        static bool CursorVisible()
        {
            InfoCursor c = new InfoCursor(); c.Tam = Marshal.SizeOf(typeof(InfoCursor));
            return GetCursorInfo(ref c) && (c.Estado & 1) != 0;
        }
        bool EnEsquina(Point p) { return p.X >= Width - Esquina && p.Y >= Height - Esquina; }
        public void RevisarRaton(Point pantalla)
        {
            if (!Visible || Moviendo || desplazando) return;
            Point p = new Point(pantalla.X - Left, pantalla.Y - Top);
            bool dentro = p.X >= 0 && p.X < Width && p.Y >= 0 && p.Y < Height;
            bool pasar = !(dentro && (p.Y < Barra || EnEsquina(p) || p.X >= Width - Riel || CursorVisible()));
            if (pasar == atravesable) return;
            atravesable = pasar;
            int ex = GetWindowLong(Handle, -20);
            SetWindowLong(Handle, -20, pasar ? ex | 0x20 : ex & ~0x20);
        }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            if (e.Button != MouseButtons.Left) return;
            if (!EnEsquina(e.Location) && e.Y >= Barra)
            {
                if (e.X < Width - Riel || Maximo == 0) return;
                Rectangle t = Tirador;
                if (t.Contains(new Point(t.X, e.Y))) { desplazando = true; agarre = e.Y - t.Y; }
                else Subir(e.Y < t.Y ? Area.Height * 9 / 10 : -Area.Height * 9 / 10);
                return;
            }
            Moviendo = true; tamano = EnEsquina(e.Location); raton = Cursor.Position; inicio = Bounds; Aviso = "";
        }
        protected override void OnMouseMove(MouseEventArgs e)
        {
            if (desplazando)
            {
                int hueco = Pista.Height - Tirador.Height;
                if (hueco > 0) { subida = Maximo - (int)((long)(e.Y - agarre - Pista.Y) * Maximo / hueco); Subir(0); }
                return;
            }
            Cursor = EnEsquina(e.Location) ? Cursors.SizeNWSE : (e.Y < Barra ? Cursors.SizeAll : Cursors.Default);
            if (!Moviendo) return;
            Point c = Cursor.Position;
            int dx = c.X - raton.X, dy = c.Y - raton.Y;
            if (tamano) Size = new Size(Math.Max(200, inicio.Width + dx), Math.Max(80, inicio.Height + dy));
            else Location = new Point(inicio.X + dx, inicio.Y + dy);
        }
        protected override void OnMouseUp(MouseEventArgs e)
        {
            desplazando = false;
            if (!Moviendo) return;
            Moviendo = false;
            if (AlSoltar != null) AlSoltar();
        }
        public void Deshacer() { Bounds = inicio; Aviso = " - no puede tapar el chat"; Invalidate(); }
        protected override void OnPaint(PaintEventArgs e)
        {
            Rectangle area = Area;
            int y = area.Bottom - altoTexto + subida;
            TextRenderer.DrawText(e.Graphics, Contenido, letra, new Rectangle(area.X, y, area.Width, altoTexto), Color.White, Formato);
            if (Maximo > 0)
            {
                using (Brush b = new SolidBrush(Color.FromArgb(40, 40, 48))) e.Graphics.FillRectangle(b, Pista);
                using (Brush b = new SolidBrush(Color.FromArgb(120, 135, 170))) e.Graphics.FillRectangle(b, Tirador);
            }
            using (Brush b = new SolidBrush(Color.FromArgb(48, 62, 92))) e.Graphics.FillRectangle(b, 0, 0, Width, Barra);
            TextRenderer.DrawText(e.Graphics, "Traducci\u00f3n (arrastra aqu\u00ed)" + Aviso + (hayNuevos ? " - hay mensajes nuevos abajo" : ""), chica, new Point(6, 3), Color.Gainsboro);
            using (Pen l = new Pen(Color.Gray, 2))
            {
                e.Graphics.DrawLine(l, Width - 14, Height - 3, Width - 3, Height - 14);
                e.Graphics.DrawLine(l, Width - 8, Height - 3, Width - 3, Height - 8);
            }
        }
    }

    Rectangle lugar = Rectangle.Empty;
    string RutaPanel { get { return Path.Combine(Carpeta, "panel.txt"); } }
    static Rectangle LeerRect(string ruta)
    {
        try
        {
            string[] n = File.ReadAllText(ruta).Trim().Split(',');
            return new Rectangle(int.Parse(n[0]), int.Parse(n[1]), int.Parse(n[2]), int.Parse(n[3]));
        }
        catch { return Rectangle.Empty; }
    }
    static void GuardarRect(string ruta, Rectangle z)
    {
        try { File.WriteAllText(ruta, z.X + "," + z.Y + "," + z.Width + "," + z.Height); } catch { }
    }
    void PanelSoltado()
    {
        if (panel.Bounds.IntersectsWith(zona)) { panel.Deshacer(); return; }
        lugar = panel.Bounds;
        GuardarRect(RutaPanel, lugar);
    }
    void RestablecerPanel()
    {
        lugar = Rectangle.Empty;
        try { File.Delete(RutaPanel); } catch { }
        if (panel != null && panel.Visible) Mostrar("");
    }

    class Selector : Form
    {
        Point inicio; bool arrastrando;
        public Rectangle Elegida = Rectangle.Empty;
        public Selector()
        {
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            AutoScaleMode = AutoScaleMode.None;
            Bounds = SystemInformation.VirtualScreen;
            TopMost = true; ShowInTaskbar = false; DoubleBuffered = true; KeyPreview = true;
            BackColor = Color.Black; Opacity = 0.45; Cursor = Cursors.Cross;
        }
        protected override void OnKeyDown(KeyEventArgs e) { if (e.KeyCode == Keys.Escape) { Elegida = Rectangle.Empty; Close(); } }
        protected override void OnMouseDown(MouseEventArgs e) { inicio = e.Location; arrastrando = true; }
        protected override void OnMouseMove(MouseEventArgs e)
        {
            if (!arrastrando) return;
            Elegida = Rectangle.FromLTRB(Math.Min(inicio.X, e.X), Math.Min(inicio.Y, e.Y), Math.Max(inicio.X, e.X), Math.Max(inicio.Y, e.Y));
            Invalidate();
        }
        protected override void OnMouseUp(MouseEventArgs e) { if (arrastrando) { arrastrando = false; Close(); } }
        protected override void OnPaint(PaintEventArgs e)
        {
            using (Font f = new Font("Segoe UI", 28, FontStyle.Bold, GraphicsUnit.Pixel))
                e.Graphics.DrawString("Arrastra sobre los mensajes del chat (Esc: cancelar)", f, Brushes.White, 60, 60);
            if (Elegida.Width > 0)
            {
                e.Graphics.FillRectangle(Brushes.SteelBlue, Elegida);
                using (Pen l = new Pen(Color.White, 3)) e.Graphics.DrawRectangle(l, Elegida);
            }
        }
    }

    string RutaZona { get { return Path.Combine(Carpeta, "zona.txt"); } }

    void CargarZona() { zona = LeerRect(RutaZona); lugar = LeerRect(RutaPanel); }

    bool ElegirZona()
    {
        if (eligiendo) return false;
        eligiendo = true;
        if (panel != null) panel.Hide();
        IntPtr antes = DpiReal();
        try
        {
            using (Selector sel = new Selector())
            {
                sel.Shown += delegate { sel.Activate(); SetForegroundWindow(sel.Handle); };
                sel.ShowDialog();
                Rectangle z = sel.Elegida;
                if (juego != IntPtr.Zero) SetForegroundWindow(juego);
                if (z.Width < 60 || z.Height < 20) return false;
                z.Offset(sel.Left, sel.Top);
                zona = z;
            }
            ultimo = "";
            GuardarRect(RutaZona, zona);
            return true;
        }
        finally { DpiAntes(antes); eligiendo = false; }
    }

    void Alternar()
    {
        if (eligiendo) return;
        if (leyendo) { leyendo = false; lector.Stop(); if (panel != null) panel.Hide(); return; }
        if (Ocr == null) { MessageBox.Show("No se puede leer el chat: " + ErrorOcr, "Traductor BDO"); return; }
        if (zona.IsEmpty && !ElegirZona()) return;
        leyendo = true; ultimo = ""; pausa = DateTime.MinValue;
        Mostrar("leyendo el chat...");
        lector.Start();
        Leer();
    }

    // Al lado del chat, nunca encima: si no, se leeria a si mismo.
    public static Rectangle Colocar(Rectangle z, Rectangle p)
    {
        int an = Math.Min(Math.Max(z.Width, 420), p.Width), al = Math.Min(Math.Max(z.Height, 160), p.Height);
        int y = Math.Max(p.Top, Math.Min(z.Bottom - al, p.Bottom - al));
        if (z.Right + 8 + an <= p.Right) return new Rectangle(z.Right + 8, y, an, al);
        if (z.Left - 8 - an >= p.Left) return new Rectangle(z.Left - 8 - an, y, an, al);
        int x = Math.Max(p.Left, Math.Min(z.Left, p.Right - an));
        if (z.Top - 8 - p.Top >= 60) { al = Math.Min(al, z.Top - 8 - p.Top); return new Rectangle(x, z.Top - 8 - al, an, al); }
        al = Math.Max(60, Math.Min(al, p.Bottom - z.Bottom - 8));
        return new Rectangle(x, z.Bottom + 8, an, al);
    }

    class Entrada { public string Clave, Texto; }
    readonly List<Entrada> historial = new List<Entrada>();

    static bool Parecidas(string a, string b)
    {
        if (a == b) return true;
        int n = a.Length, m = b.Length, mayor = Math.Max(n, m);
        if (Math.Min(n, m) < 4 || Math.Abs(n - m) > mayor / 4) return false;
        int[] ant = new int[m + 1], act = new int[m + 1];
        for (int j = 0; j <= m; j++) ant[j] = j;
        for (int i = 1; i <= n; i++)
        {
            act[0] = i;
            for (int j = 1; j <= m; j++)
                act[j] = Math.Min(Math.Min(act[j - 1], ant[j]) + 1, ant[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1));
            int[] x = ant; ant = act; act = x;
        }
        return ant[m] * 5 <= mayor; // hasta 20 % de letras distintas por fallos de lectura
    }

    // Alinea lo que se ve con el historial y devuelve solo lo que viene despues.
    public static List<string> Nuevos(List<string> viejas, List<string> vistos)
    {
        int d = Math.Max(0, viejas.Count - 30), n = viejas.Count - d, m = vistos.Count;
        int[,] l = new int[n + 1, m + 1];
        for (int i = 1; i <= n; i++)
            for (int j = 1; j <= m; j++)
                l[i, j] = Math.Max(Math.Max(l[i - 1, j], l[i, j - 1]),
                    l[i - 1, j - 1] + (Parecidas(viejas[d + i - 1], Clave(vistos[j - 1])) ? 1 : 0));
        int corte = 0;
        while (corte < m && l[n, corte] < l[n, m]) corte++;
        return vistos.GetRange(corte, m - corte);
    }

    string TextoHistorial()
    {
        string[] t = new string[historial.Count];
        for (int i = 0; i < t.Length; i++) t[i] = historial[i].Texto;
        return string.Join("\n", t);
    }

    void Mostrar(string aviso)
    {
        IntPtr antes = DpiReal();
        try
        {
            if (panel == null) panel = new Panel2();
            if (panel.AlSoltar == null) panel.AlSoltar = PanelSoltado;
            panel.Aviso = aviso.Length > 0 ? " - " + aviso : "";
            if (!panel.Moviendo)
            {
                bool vale = lugar.Width >= 200 && lugar.Height >= 80 && !lugar.IntersectsWith(zona)
                    && SystemInformation.VirtualScreen.IntersectsWith(new Rectangle(lugar.X + 40, lugar.Y, 60, 20));
                panel.Bounds = vale ? lugar : Colocar(zona, Screen.FromRectangle(zona).Bounds);
            }
            panel.Poner(TextoHistorial());
            if (!panel.Visible) panel.Show();
        }
        finally { DpiAntes(antes); }
    }

    // Une las lineas partidas: un mensaje nuevo lleva "Nombre:" cerca del inicio.
    public static List<string> Mensajes(string t)
    {
        List<string> l = new List<string>();
        foreach (string linea in t.Split('\n'))
        {
            string x = linea.Trim();
            if (x.Length < 2) continue;
            int i = x.IndexOf(':');
            if ((i > 0 && i < 45) || l.Count == 0) l.Add(x);
            else l[l.Count - 1] += " " + x;
        }
        if (l.Count > 12) l.RemoveRange(0, l.Count - 12);
        return l;
    }

    static string Clave(string t)
    {
        StringBuilder b = new StringBuilder();
        foreach (char c in t) if (char.IsLetterOrDigit(c)) b.Append(char.ToLowerInvariant(c));
        return b.ToString();
    }

    string TraducirMensaje(string m)
    {
        string k = Clave(m), v;
        if (memoria.TryGetValue(k, out v)) return v;
        int i = m.IndexOf(':');
        bool nombre = i > 0 && i < 45 && i < m.Length - 1;
        string cuerpo = nombre ? m.Substring(i + 1).Trim() : m;
        v = Clave(cuerpo).Length < 2 ? m : (nombre ? m.Substring(0, i + 1) + " " : "") + Traducir(cuerpo, "auto", "es");
        if (memoria.Count > 500) memoria.Clear();
        memoria[k] = v;
        return v;
    }

    // Cada filtro deja texto oscuro sobre blanco para un color de chat distinto.
    // 0: sin filtro, 1: azul (grupo), 2: verde, 3: blanco o claro, 4: rosa o morado
    public const int Filtros = 5;
    public static Bitmap Preparar(Bitmap b, int filtro)
    {
        int an = b.Width, al = b.Height;
        using (Bitmap c = new Bitmap(an, al, PixelFormat.Format24bppRgb))
        {
            Rectangle todo = new Rectangle(0, 0, an, al);
            BitmapData o = b.LockBits(todo, ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
            byte[] px = new byte[o.Stride * al];
            Marshal.Copy(o.Scan0, px, 0, px.Length);
            int paso = o.Stride;
            b.UnlockBits(o);
            if (filtro > 0)
                for (int y = 0; y < al; y++)
                    for (int x = 0; x < an; x++)
                    {
                        int i = y * paso + x * 3, B = px[i], G = px[i + 1], R = px[i + 2], v;
                        if (filtro == 1) v = (B - R) * 2 + 60;
                        else if (filtro == 2) v = (G - (R + B) / 2 - 15) * 4;
                        else if (filtro == 3) v = (Math.Min(R, Math.Min(G, B)) - 110) * 2;
                        else v = ((R + B) / 2 - G) * 4;
                        px[i] = px[i + 1] = px[i + 2] = (byte)(255 - Math.Max(0, Math.Min(255, v)));
                    }
            BitmapData d = c.LockBits(todo, ImageLockMode.WriteOnly, PixelFormat.Format24bppRgb);
            Marshal.Copy(px, 0, d.Scan0, px.Length);
            c.UnlockBits(d);
            int f = Math.Max(1, Math.Min(3, 2600 / Math.Max(an, al)));
            Bitmap g2 = new Bitmap(an * f, al * f, PixelFormat.Format24bppRgb);
            using (Graphics g = Graphics.FromImage(g2))
            {
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.DrawImage(c, new Rectangle(0, 0, g2.Width, g2.Height));
            }
            return g2;
        }
    }

    class Fila { public double Centro, Alto; public int X; public string Texto; }

    // Forma tipica de un mensaje: [Nombre] : texto
    static readonly System.Text.RegularExpressions.Regex Formato =
        new System.Text.RegularExpressions.Regex(@"[\[\(][^\[\]\(\):]{2,30}[\]\)]\s?:");

    // Letras en palabras creibles menos lo que parece ruido; 0 si casi todo es ruido.
    public static int Puntos(string t)
    {
        int bien = 0, mal = 0;
        foreach (string w in t.Split(' '))
        {
            string k = w.Trim('.', ',', ':', ';', '?', '!', '[', ']', '(', ')', '"', '\'');
            if (k.Length == 0) continue;
            bool letras = true, numero = true, raras = false;
            for (int n = 0; n < k.Length; n++)
            {
                char c = k[n];
                if (!char.IsLetter(c) && c != '\'' && c != '_') letras = false;
                if (!char.IsDigit(c)) numero = false;
                if (n > 0 && char.IsUpper(c) && char.IsLower(k[n - 1])) raras = true;
            }
            if (numero) continue;
            if (letras && k.Length >= 2 && !raras) bien += k.Length;
            else mal += Math.Max(2, k.Length);
        }
        bool formato = Formato.IsMatch(t);
        if (!formato && (bien < 6 || bien < mal * 3)) return 0;
        return Math.Max(0, bien - 2 * mal) + (formato ? 40 : 0);
    }

    static List<Fila> Filas(string pasada)
    {
        List<Fila> trozos = new List<Fila>(), filas = new List<Fila>();
        foreach (string l in pasada.Split('\n'))
        {
            string[] p = l.Split(new char[] { '|' }, 4);
            if (p.Length < 4) continue;
            double y = double.Parse(p[0], CultureInfo.InvariantCulture), h = double.Parse(p[1], CultureInfo.InvariantCulture);
            trozos.Add(new Fila { Centro = y + h / 2, Alto = h, X = int.Parse(p[2]), Texto = p[3].Trim() });
        }
        trozos.Sort(delegate(Fila a, Fila b) { return a.X.CompareTo(b.X); });
        foreach (Fila t in trozos)
        {
            Fila f = Cercana(filas, t);
            if (f == null) filas.Add(t); else { f.Texto += " " + t.Texto; f.Alto = Math.Max(f.Alto, t.Alto); }
        }
        return filas;
    }
    static Fila Cercana(List<Fila> l, Fila t)
    {
        foreach (Fila f in l) if (Math.Abs(f.Centro - t.Centro) < Math.Max(f.Alto, t.Alto) * 0.5) return f;
        return null;
    }

    // De cada renglon se queda con el filtro que mejor lo leyo.
    public static string Combinar(List<string> pasadas)
    {
        List<List<Fila>> todas = new List<List<Fila>>();
        List<double> altos = new List<double>();
        foreach (string p in pasadas)
        {
            List<Fila> buenas = new List<Fila>();
            foreach (Fila t in Filas(p)) if (Puntos(t.Texto) > 0) buenas.Add(t);
            foreach (Fila t in buenas) if (Formato.IsMatch(t.Texto)) altos.Add(t.Alto);
            todas.Add(buenas);
        }
        altos.Sort();
        double medio = altos.Count > 0 ? altos[altos.Count / 2] : 0;
        // Primero los renglones mas claros; luego los de otros filtros que caigan en huecos.
        List<Fila> orden = new List<Fila>();
        foreach (List<Fila> l in todas) orden.AddRange(l);
        orden.Sort(delegate(Fila a, Fila b) { return Puntos(b.Texto).CompareTo(Puntos(a.Texto)); });
        List<Fila> mejor = new List<Fila>();
        foreach (Fila t in orden)
        {
            if (medio > 0 && (t.Alto > medio * 1.8 || t.Alto < medio * 0.45)) continue;
            bool libre = true;
            foreach (Fila f in mejor)
                if (Math.Abs(f.Centro - t.Centro) < (medio > 0 ? medio : Math.Max(f.Alto, t.Alto)) * 0.75) { libre = false; break; }
            if (libre) mejor.Add(t);
        }
        mejor.Sort(delegate(Fila a, Fila b) { return a.Centro.CompareTo(b.Centro); });
        StringBuilder sb = new StringBuilder();
        foreach (Fila f in mejor)
        {
            string t = f.Texto;
            int c = t.IndexOf('['), d = t.IndexOf(':');
            if (c > 0 && c < 20 && d > c) t = t.Substring(c); // quita la etiqueta del canal
            sb.Append(t).Append('\n');
        }
        return sb.ToString();
    }

    void Leer()
    {
        if (!leyendo || procesando || eligiendo || DateTime.Now < pausa) return;
        IntPtr frente = GetForegroundWindow();
        if (frente == Handle) return;
        if (!EsJuego(frente)) { if (panel != null) panel.Hide(); return; }
        if (panel != null && !panel.Visible) Mostrar("");
        string leido;
        try
        {
            IntPtr antes = DpiReal();
            try
            {
                using (Bitmap b = new Bitmap(zona.Width, zona.Height, PixelFormat.Format24bppRgb))
                {
                    using (Graphics g = Graphics.FromImage(b)) g.CopyFromScreen(zona.Location, Point.Empty, zona.Size);
                    List<string> pasadas = new List<string>();
                    for (int i = 0; i < Filtros; i++)
                    {
                        using (Bitmap lista = Preparar(b, i)) lista.Save(captura, ImageFormat.Png);
                        pasadas.Add(Ocr(captura) ?? "");
                    }
                    leido = Combinar(pasadas);
                }
            }
            finally { DpiAntes(antes); }
        }
        catch (Exception e) { Mostrar("error al leer: " + e.Message); pausa = DateTime.Now.AddSeconds(10); return; }
        string clave = Clave(leido);
        if (clave == ultimo) return;
        ultimo = clave;
        List<string> viejas = new List<string>();
        foreach (Entrada h in historial) viejas.Add(h.Clave);
        List<string> vistos = Mensajes(leido), nuevos = Nuevos(viejas, vistos);
        if (nuevos.Count == 0) { Mostrar(vistos.Count == 0 ? "no se lee texto en esa zona" : ""); return; }
        procesando = true;
        ThreadPool.QueueUserWorkItem(delegate
        {
            string error = null;
            List<Entrada> sal = new List<Entrada>();
            try { foreach (string m in nuevos) sal.Add(new Entrada { Clave = Clave(m), Texto = TraducirMensaje(m) }); }
            catch (Exception e) { error = e.Message; }
            BeginInvoke((MethodInvoker)delegate
            {
                procesando = false;
                historial.AddRange(sal);
                if (historial.Count > 300) historial.RemoveRange(0, historial.Count - 300);
                if (error != null) { ultimo = ""; pausa = DateTime.Now.AddSeconds(30); }
                if (leyendo) Mostrar(error != null ? "error al traducir, reintento en 30 s: " + error : "");
            });
        });
    }

    bool registrado, ocupado, salir, desdeJuego;
    readonly ToolStripMenuItem auto = new ToolStripMenuItem("Enviar autom\u00e1ticamente");
    IntPtr juego = IntPtr.Zero;

    public TraductorBDO()
    {
        Text = "Traducir chat";
        FormBorderStyle = FormBorderStyle.FixedToolWindow;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(520, 62);
        TopMost = true;
        ShowInTaskbar = false;

        texto.SetBounds(8, 8, 400, 24);
        texto.Font = new Font("Segoe UI", 10);
        idioma.SetBounds(416, 8, 96, 24);
        idioma.DropDownStyle = ComboBoxStyle.DropDownList;
        idioma.Items.AddRange(new object[] { "Ingl\u00e9s", "Portugu\u00e9s", "Franc\u00e9s", "Alem\u00e1n", "Ruso", "Coreano" });
        idioma.SelectedIndex = 0;
        estado.SetBounds(8, 40, 504, 18);
        Controls.Add(texto); Controls.Add(idioma); Controls.Add(estado);

        ContextMenuStrip menu = new ContextMenuStrip();
        auto.Checked = true;
        auto.CheckOnClick = true;
        menu.Items.Add(auto);
        menu.Items.Add("Probar", null, delegate { desdeJuego = false; Abrir(); });
        menu.Items.Add("Leer chat: activar o parar (" + nombreLeer + ")", null, delegate { Alternar(); });
        menu.Items.Add("Elegir zona del chat", null, delegate { ElegirZona(); });
        menu.Items.Add("Borrar historial", null, delegate { historial.Clear(); if (panel != null && panel.Visible) Mostrar(""); });
        menu.Items.Add("Devolver el panel a su sitio", null, delegate { RestablecerPanel(); });
        menu.Items.Add("Salir", null, delegate { salir = true; Close(); });
        icono.Icon = SystemIcons.Information;
        icono.ContextMenuStrip = menu;
        icono.Text = "Traductor BDO: esperando el juego";
        icono.Visible = true;

        IntPtr forzar = Handle; // crea la ventana sin mostrarla
        reloj.Interval = 200;
        reloj.Tick += delegate { Revisar(); };
        reloj.Start();
        CargarZona();
        lector.Interval = 2500;
        lector.Tick += delegate { Leer(); };
    }

    static bool EsJuego(IntPtr h)
    {
        if (h == IntPtr.Zero) return false;
        uint pid;
        GetWindowThreadProcessId(h, out pid);
        try
        {
            using (Process p = Process.GetProcessById((int)pid))
                return p.ProcessName.StartsWith("BlackDesert", StringComparison.OrdinalIgnoreCase)
                    && p.ProcessName.IndexOf("Launcher", StringComparison.OrdinalIgnoreCase) < 0;
        }
        catch { return false; }
    }

    void Revisar()
    {
        if (panel != null && panel.Visible)
        {
            IntPtr antes = DpiReal();
            try { panel.RevisarRaton(Cursor.Position); } finally { DpiAntes(antes); }
        }
        IntPtr h = GetForegroundWindow();
        bool enJuego = EsJuego(h);
        if (enJuego) juego = h;
        if (enJuego && !registrado && !registradoLeer)
        {
            registrado = RegisterHotKey(Handle, 1, modAtajo | MOD_NOREPEAT, vkAtajo);
            icono.Text = registrado ? "Traductor BDO: activo (" + nombreAtajo + ")" : "Traductor BDO: " + nombreAtajo + " ocupado";
            registradoLeer = RegisterHotKey(Handle, 2, modLeer | MOD_NOREPEAT, vkLeer);
            if (!registradoLeer) icono.Text = "Traductor BDO: " + nombreLeer + " ocupado";
        }
        else if (!enJuego && (registrado || registradoLeer))
        {
            UnregisterHotKey(Handle, 1);
            UnregisterHotKey(Handle, 2);
            registrado = registradoLeer = false;
            icono.Text = "Traductor BDO: esperando el juego";
        }
    }

    void Abrir()
    {
        if (ocupado) return;
        texto.Clear();
        estado.Text = (desdeJuego && auto.Checked) ? "Enter: traducir y enviar   |   Esc: cancelar" : "Enter: traducir y copiar   |   Esc: cancelar";
        Show();
        Activate();
        SetForegroundWindow(Handle);
        texto.Focus();
    }

    void Volver()
    {
        if (juego != IntPtr.Zero) SetForegroundWindow(juego);
        Hide();
    }

    static bool Pulsada(int vk) { return (GetAsyncKeyState(vk) & 0x8000) != 0; }

    static void Tecla(byte vk, byte scan, bool soltar)
    {
        keybd_event(vk, scan, soltar ? 2u : 0u, UIntPtr.Zero);
        Thread.Sleep(40);
    }

    // Se detiene si el juego pierde el foco, para no escribir en otra ventana.
    static bool EnviarAlJuego(IntPtr h)
    {
        int espera = 0;
        while (GetForegroundWindow() != h || Pulsada(0x0D) || Pulsada(0x10) || Pulsada(0x11) || Pulsada(0x12))
        {
            if (espera++ > 60) return false;
            Thread.Sleep(50);
        }
        Thread.Sleep(150);
        if (GetForegroundWindow() != h) return false;
        Tecla(0x0D, 0x1C, false); Tecla(0x0D, 0x1C, true);
        Thread.Sleep(200);
        if (GetForegroundWindow() != h) return false;
        Tecla(0x11, 0x1D, false); Tecla(0x56, 0x2F, false);
        Tecla(0x56, 0x2F, true); Tecla(0x11, 0x1D, true);
        Thread.Sleep(150);
        if (GetForegroundWindow() != h) return false;
        Tecla(0x0D, 0x1C, false); Tecla(0x0D, 0x1C, true);
        return true;
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == WM_HOTKEY && m.WParam.ToInt32() == 2) BeginInvoke((MethodInvoker)Alternar);
        else if (m.Msg == WM_HOTKEY && !ocupado && !eligiendo) { desdeJuego = true; Abrir(); }
        base.WndProc(ref m);
    }

    protected override bool ProcessCmdKey(ref Message msg, Keys tecla)
    {
        if (tecla == Keys.Escape) { if (!ocupado) Volver(); return true; }
        if (tecla == Keys.Enter) { Enviar(); return true; }
        return base.ProcessCmdKey(ref msg, tecla);
    }

    void Enviar()
    {
        string original = texto.Text.Trim();
        if (ocupado || original.Length == 0) return;
        string destino = codigos[idioma.SelectedIndex];
        ocupado = true;
        estado.Text = "Traduciendo...";
        ThreadPool.QueueUserWorkItem(delegate
        {
            string salida = null, error = null;
            try { salida = Traducir(original, "es", destino); }
            catch (Exception e) { error = e.Message; }
            BeginInvoke((MethodInvoker)delegate
            {
                ocupado = false;
                try
                {
                    if (error != null) throw new Exception(error);
                    Clipboard.SetDataObject(salida, true, 5, 100);
                    Volver();
                    if (desdeJuego && auto.Checked)
                    {
                        IntPtr h = juego;
                        ocupado = true;
                        ThreadPool.QueueUserWorkItem(delegate
                        {
                            try { EnviarAlJuego(h); }
                            finally { ocupado = false; }
                        });
                    }
                }
                catch (Exception e) { estado.Text = "Error: " + e.Message; }
            });
        });
    }

    class Cliente : WebClient
    {
        protected override WebRequest GetWebRequest(Uri u)
        {
            WebRequest r = base.GetWebRequest(u);
            r.Timeout = 8000;
            return r;
        }
    }

    public static string Traducir(string t, string origen, string destino)
    {
        string url = "https://translate.googleapis.com/translate_a/single?client=gtx&dt=t&sl="
            + origen + "&tl=" + destino + "&q=" + Uri.EscapeDataString(t);
        using (Cliente c = new Cliente())
        {
            c.Encoding = Encoding.UTF8;
            return Extraer(c.DownloadString(url));
        }
    }

    public static string Extraer(string json)
    {
        object[] raiz = (object[])new JavaScriptSerializer().DeserializeObject(json);
        StringBuilder sb = new StringBuilder();
        foreach (object parte in (object[])raiz[0]) sb.Append(((object[])parte)[0]);
        string r = sb.ToString().Replace('\r', ' ').Replace('\n', ' ').Trim();
        if (r.Length == 0) throw new Exception("respuesta vac\u00eda");
        return r;
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        if (!salir && e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Volver(); return; }
        reloj.Stop();
        lector.Stop();
        try { File.Delete(captura); } catch { }
        UnregisterHotKey(Handle, 1);
        UnregisterHotKey(Handle, 2);
        icono.Visible = false;
        base.OnFormClosing(e);
        Application.ExitThread();
    }

    public static void Iniciar()
    {
        bool nuevo;
        using (Mutex m = new Mutex(true, "TraductorChatBDO", out nuevo))
        {
            if (!nuevo)
            {
                Console.WriteLine("YA ABIERTO");
                MessageBox.Show("El traductor ya estaba abierto. Para reiniciarlo: clic derecho en su icono junto al reloj, Salir, y vuelve a abrirlo.", "Traductor BDO");
                return;
            }
            ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
            Application.EnableVisualStyles();
            TraductorBDO f = new TraductorBDO();
            Console.WriteLine("INICIADO");
            MessageBox.Show("Traductor abierto. Sigue en segundo plano, con un icono junto al reloj.\n\nEn el juego, pulsa " + nombreAtajo + " para escribir y " + nombreLeer + " para leer el chat.", "Traductor BDO");
            Application.Run(new ApplicationContext());
            GC.KeepAlive(f);
        }
    }
}
'@
try {
    Add-Type -TypeDefinition $codigo -ReferencedAssemblies System.Windows.Forms, System.Drawing, System.Web.Extensions
    $archivo = Join-Path $PSScriptRoot 'atajo.txt'
    if (Test-Path -LiteralPath $archivo) {
        $atajos = @(Get-Content -LiteralPath $archivo | Where-Object { $_.Trim() })
        if ($atajos.Count -ge 1) { [TraductorBDO]::LeerAtajo([string]$atajos[0]) }
        if ($atajos.Count -ge 2) { [TraductorBDO]::LeerAtajoLectura([string]$atajos[1]) }
    }
    [TraductorBDO]::Carpeta = $PSScriptRoot

    # OCR incluido en Windows: la imagen se lee en esta PC, solo el texto va a Google.
    try {
        Add-Type -AssemblyName System.Runtime.WindowsRuntime
        [void][Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
        [void][Windows.Storage.Streams.IRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
        [void][Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]
        [void][Windows.Graphics.Imaging.SoftwareBitmap, Windows.Graphics, ContentType = WindowsRuntime]
        [void][Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
        $script:asTask = @([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
            $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
            $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
        $script:motor = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
        if ($null -eq $script:motor) { throw 'Windows no tiene instalado el reconocimiento de texto de tu idioma.' }
        function Esperar-WinRT($operacion, $tipo) {
            $tarea = $script:asTask.MakeGenericMethod($tipo).Invoke($null, @($operacion))
            if (-not $tarea.Wait(8000)) { throw 'El reconocimiento de texto no responde.' }
            $tarea.Result
        }
        Write-Output "OCR: $($script:motor.RecognizerLanguage.LanguageTag)"
        [TraductorBDO]::Ocr = [Func[string, string]] {
            param($ruta)
            $flujo = $null; $mapa = $null
            try {
                $f = Esperar-WinRT ([Windows.Storage.StorageFile]::GetFileFromPathAsync($ruta)) ([Windows.Storage.StorageFile])
                $flujo = Esperar-WinRT ($f.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
                $d = Esperar-WinRT ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($flujo)) ([Windows.Graphics.Imaging.BitmapDecoder])
                $mapa = Esperar-WinRT ($d.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
                $res = Esperar-WinRT ($script:motor.RecognizeAsync($mapa)) ([Windows.Media.Ocr.OcrResult])
                $lineas = foreach ($l in $res.Lines) {
                    $y1 = 1e9; $y2 = 0; $x1 = 1e9
                    foreach ($w in $l.Words) {
                        $q = $w.BoundingRect
                        $y1 = [Math]::Min($y1, $q.Y); $y2 = [Math]::Max($y2, $q.Y + $q.Height); $x1 = [Math]::Min($x1, $q.X)
                    }
                    '{0}|{1}|{2}|{3}' -f [int]$y1, [int]($y2 - $y1), [int]$x1, $l.Text
                }
                return (@($lineas) -join "`n")
            } finally {
                foreach ($o in @($mapa, $flujo)) {
                    if ($null -eq $o) { continue }
                    try { ([System.IDisposable]$o).Dispose() } catch {
                        try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($o) } catch { }
                    }
                }
            }
        }
    } catch {
        [TraductorBDO]::ErrorOcr = "$_"
        Write-Output "ERROR OCR: $($_ | Out-String)"
    }
    [TraductorBDO]::Iniciar()
} catch {
    Write-Output "ERROR: $($_ | Out-String)"
    Add-Type -AssemblyName System.Windows.Forms
    [Windows.Forms.MessageBox]::Show("No se pudo iniciar el traductor: $_") | Out-Null
}
