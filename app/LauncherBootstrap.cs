using System;
using System.IO;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Threading;
using System.Windows.Forms;

internal static class LauncherBootstrap
{
    [STAThread]
    private static int Main(string[] args)
    {
        bool verifyLayout = args.Length == 1 && args[0] == "--verify";
        bool verifyCatalog = args.Length == 1 && args[0] == "--verify-catalog";
        try
        {
            string root = AppDomain.CurrentDomain.BaseDirectory;
            bool business = args.Length == 1 && args[0] == "--business";
            string script = Path.Combine(root, "app", business ? "Invoke-CodexPilot.ps1" : "Codex-Launcher.ps1");
            if (!File.Exists(script))
                throw new FileNotFoundException("Extrai a pasta inteira do ZIP antes de abrir o launcher.");

            var session = InitialSessionState.CreateDefault();
            session.AuthorizationManager = new Microsoft.PowerShell.PSAuthorizationManager("Microsoft.PowerShell");
            using (Runspace runspace = RunspaceFactory.CreateRunspace(session))
            using (PowerShell powershell = PowerShell.Create())
            {
                runspace.ApartmentState = ApartmentState.STA;
                runspace.ThreadOptions = PSThreadOptions.UseCurrentThread;
                runspace.Open();
                powershell.Runspace = runspace;
                powershell.AddCommand(script);
                if (business)
                    powershell.AddParameter("Action", "Start");
                if (verifyLayout)
                    powershell.AddParameter("VerifyLayout").AddParameter("RequireNoConsole");
                if (verifyCatalog)
                    powershell.AddParameter("VerifyCatalog").AddParameter("RequireNoConsole");
                powershell.Invoke();
                if (powershell.Streams.Error.Count > 0)
                    throw new InvalidOperationException(powershell.Streams.Error[0].ToString());
                return 0;
            }
        }
        catch (Exception error)
        {
            if (!verifyLayout && !verifyCatalog)
                MessageBox.Show(error.Message, "Erro do Codex Profile Launcher", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
