using System;
using System.Threading;
using System.Windows;

namespace FloatingLyrics
{
    static class Program
    {
        [STAThread]
        static void Main()
        {
            // One copy at a time: a second launch just exits.
            using var mutex = new Mutex(true, "FloatingLyrics.SingleInstance", out bool first);
            if (!first) return;

            var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
            var shell = new Shell();
            app.Startup += (_, _) => shell.Start();
            app.Exit += (_, _) => shell.Dispose();
            app.Run();
        }
    }
}
