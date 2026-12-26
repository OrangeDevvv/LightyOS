using System;
using System.Threading;
using System.Windows.Forms;

namespace LightyOS.Setup
{
    static class Program
    {
        [STAThread]
        static void Main()
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            using (var mutex = new Mutex(true, "Global\\LightyOS-Setup", out bool first))
            {
                if (!first)
                {
                    MessageBox.Show("LightyOS Setup is already running.", "LightyOS Setup", MessageBoxButtons.OK, MessageBoxIcon.Information);
                    return;
                }
                Application.Run(new MainForm());
            }
        }
    }
}
