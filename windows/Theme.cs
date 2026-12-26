using System;
using System.Drawing;
using System.Windows.Forms;

namespace LightyOS.Setup
{
    static class Theme
    {
        public static readonly Color Background = Color.FromArgb(0x10, 0x12, 0x16);
        public static readonly Color Surface = Color.FromArgb(0x1b, 0x1f, 0x27);
        public static readonly Color Hover = Color.FromArgb(0x24, 0x2a, 0x35);
        public static readonly Color Text = Color.FromArgb(0xf2, 0xf4, 0xf8);
        public static readonly Color Muted = Color.FromArgb(0x9a, 0xa3, 0xb2);
        public static readonly Color Accent = Color.FromArgb(0xf5, 0xb8, 0x2e);
        public static readonly Color Error = Color.FromArgb(0xff, 0x8a, 0x80);

        public static Label Label(string text, int x, int y, int width, int height, float size = 10F, bool bold = false, Color? color = null)
        {
            return new Label
            {
                Text = text,
                Bounds = new Rectangle(x, y, width, height),
                Font = new Font("Segoe UI", size, bold ? FontStyle.Bold : FontStyle.Regular),
                ForeColor = color ?? Text,
                UseMnemonic = false
            };
        }

        public static Button Button(string text, int x, int y, int width, int height, bool primary, EventHandler click)
        {
            var button = new Button
            {
                Text = text,
                Bounds = new Rectangle(x, y, width, height),
                FlatStyle = FlatStyle.Flat,
                BackColor = primary ? Accent : Surface,
                ForeColor = primary ? Background : Text,
                Font = new Font("Segoe UI", 10F, primary ? FontStyle.Bold : FontStyle.Regular),
                UseVisualStyleBackColor = false
            };
            button.FlatAppearance.BorderSize = 0;
            button.FlatAppearance.MouseOverBackColor = primary ? ControlPaint.Light(Accent, 0.4F) : Hover;
            button.Click += click;
            return button;
        }

        public static Button Card(string title, string detail, int x, int y, int width, int height, EventHandler click)
        {
            Button card = Button("", x, y, width, height, false, click);
            card.AccessibleName = title;
            card.Paint += (sender, e) =>
            {
                float scale = e.Graphics.DpiX / 96F;
                int pad = (int)(24 * scale);
                using (var big = new Font("Segoe UI", 14F, FontStyle.Bold))
                using (var small = new Font("Segoe UI", 10F))
                {
                    int half = card.Height / 2;
                    TextRenderer.DrawText(e.Graphics, title, big, new Rectangle(pad, 0, card.Width - 2 * pad, half + (int)(4 * scale)), Text, TextFormatFlags.Left | TextFormatFlags.Bottom);
                    TextRenderer.DrawText(e.Graphics, detail, small, new Rectangle(pad, half + (int)(6 * scale), card.Width - 2 * pad, half), Muted, TextFormatFlags.Left | TextFormatFlags.Top | TextFormatFlags.WordBreak);
                    if (card.Focused)
                        using (var pen = new Pen(Accent, 2 * scale)) e.Graphics.DrawRectangle(pen, scale, scale, card.Width - 2 * scale, card.Height - 2 * scale);
                }
            };
            return card;
        }

        public static TextBox Input(int x, int y, int width, bool password = false)
        {
            return new TextBox
            {
                Bounds = new Rectangle(x, y, width, 27),
                BorderStyle = BorderStyle.FixedSingle,
                BackColor = Surface,
                ForeColor = Text,
                Font = new Font("Segoe UI", 10F),
                UseSystemPasswordChar = password
            };
        }

        public static ComboBox List(int x, int y, int width)
        {
            return new ComboBox
            {
                Bounds = new Rectangle(x, y, width, 27),
                DropDownStyle = ComboBoxStyle.DropDownList,
                FlatStyle = FlatStyle.Flat,
                BackColor = Surface,
                ForeColor = Text,
                Font = new Font("Segoe UI", 10F)
            };
        }

        public static NumericUpDown Number(int x, int y, int width)
        {
            return new NumericUpDown
            {
                Bounds = new Rectangle(x, y, width, 27),
                BorderStyle = BorderStyle.FixedSingle,
                BackColor = Surface,
                ForeColor = Text,
                Font = new Font("Segoe UI", 10F)
            };
        }

        public static RadioButton Radio(string text, int x, int y, int width, bool isChecked)
        {
            return new RadioButton
            {
                Text = text,
                Bounds = new Rectangle(x, y, width, 28),
                Checked = isChecked,
                ForeColor = Text,
                Font = new Font("Segoe UI", 10F),
                UseMnemonic = false
            };
        }
    }
}
