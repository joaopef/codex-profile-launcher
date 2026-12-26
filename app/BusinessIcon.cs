using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

// Keep the icon handles alive for the lifetime of the Business process, even
// when the launcher closes. Only decorate normal, unowned Electron windows.
internal static class BusinessIcon
{
    private const string GroupId = "CodexProfileLauncher.Business";
    private const string StoreAppId = "OpenAI.Codex_2p2nqsd0c76g0!App";
    private const int GetIcon = 0x7f, SetIcon = 0x80;
    private const int ExtendedStyle = -20, ToolWindow = 0x80, Owner = 4;
    private const int RelaunchCommand = 2, RelaunchIcon = 3, RelaunchName = 4, AppId = 5;
    private static readonly string Folder = AppDomain.CurrentDomain.BaseDirectory;
    private static readonly string IconPath = Path.Combine(Folder, "Business.ico");
    private static IntPtr smallIcon, largeIcon;
    private static int processId;

    [STAThread]
    private static int Main(string[] args)
    {
        long ticks;
        if (args.Length != 2 || !int.TryParse(args[0], out processId) ||
            !long.TryParse(args[1], out ticks) || !File.Exists(IconPath)) return 1;
        try
        {
            bool created;
            using (var guard = new Mutex(false, @"Local\CodexProfileLauncher.BusinessIcon." + processId, out created))
            using (var process = Process.GetProcessById(processId))
            {
                if (!created) return 0;
                var identity = new StringBuilder(512);
                int length = identity.Capacity;
                if (process.StartTime.ToUniversalTime().Ticks != ticks ||
                    !string.Equals(process.ProcessName, "ChatGPT", StringComparison.OrdinalIgnoreCase) ||
                    GetApplicationUserModelId(process.Handle, ref length, identity) != 0 ||
                    !string.Equals(identity.ToString(), StoreAppId, StringComparison.OrdinalIgnoreCase))
                    return 2;

                smallIcon = LoadIconFile(24);
                largeIcon = LoadIconFile(64);
                if (smallIcon == IntPtr.Zero || largeIcon == IntPtr.Zero) return 3;
                // Electron can recreate its main window after it goes to the tray.
                int attempts = 0;
                while (!process.HasExited)
                {
                    EnumWindows(DecorateWindow, IntPtr.Zero);
                    if (process.WaitForExit(attempts++ < 12 ? 300 : 4000)) break;
                }
                return 0;
            }
        }
        catch (ArgumentException) { return 2; }
        catch (InvalidOperationException) { return 2; }
        catch (System.ComponentModel.Win32Exception) { return 2; }
        finally
        {
            if (smallIcon != IntPtr.Zero) DestroyIcon(smallIcon);
            if (largeIcon != IntPtr.Zero) DestroyIcon(largeIcon);
        }
    }

    private static IntPtr LoadIconFile(int size)
    {
        const uint ImageIcon = 1, LoadFromFile = 0x10;
        return LoadImage(IntPtr.Zero, IconPath, ImageIcon, size, size, LoadFromFile);
    }

    private static bool DecorateWindow(IntPtr window, IntPtr unused)
    {
        int ownerPid;
        GetWindowThreadProcessId(window, out ownerPid);
        if (ownerPid != processId || !IsWindowVisible(window) ||
            GetWindow(window, Owner) != IntPtr.Zero ||
            (GetWindowLong(window, ExtendedStyle) & ToolWindow) != 0) return true;
        var name = new StringBuilder(96);
        GetClassName(window, name, name.Capacity);
        if (name.ToString() != "Chrome_WidgetWin_1") return true;

        SetWindowIcon(window, 0, smallIcon);
        SetWindowIcon(window, 1, largeIcon);
        Guid iid = typeof(IPropertyStore).GUID;
        IPropertyStore store;
        if (SHGetPropertyStoreForWindow(window, ref iid, out store) < 0) return true;
        try
        {
            var idKey = new PropertyKey(AppId);
            PropVariant current;
            store.GetValue(ref idKey, out current);
            try
            {
                if (current.Type == 31 && Marshal.PtrToStringUni(current.Value) == GroupId) return true;
            }
            finally { PropVariantClear(ref current); }

            var launcher = Path.GetFullPath(Path.Combine(Folder, @"..\Abrir-Codex.exe"));
            SetString(store, RelaunchCommand, "\"" + launcher + "\" --business");
            SetString(store, RelaunchName, "Codex Business");
            SetString(store, RelaunchIcon, IconPath + ",0");
            // The shell reads the relaunch properties when the group changes.
            SetString(store, AppId, GroupId);
        }
        catch (COMException) { /* A window can disappear during enumeration. */ }
        finally { Marshal.ReleaseComObject(store); }
        return true;
    }

    private static void SetWindowIcon(IntPtr window, int kind, IntPtr icon)
    {
        IntPtr current;
        const int AbortIfHung = 2;
        if (SendMessageTimeout(window, GetIcon, new IntPtr(kind), IntPtr.Zero, AbortIfHung, 300, out current)
            != IntPtr.Zero && current != icon)
            SendMessageTimeout(window, SetIcon, new IntPtr(kind), icon, AbortIfHung, 300, out current);
    }

    private static void SetString(IPropertyStore store, int id, string text)
    {
        var key = new PropertyKey(id);
        var value = new PropVariant { Type = 31, Value = Marshal.StringToCoTaskMemUni(text) };
        try { store.SetValue(ref key, ref value); }
        finally { PropVariantClear(ref value); }
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct PropertyKey
    {
        public Guid Format;
        public int Id;
        public PropertyKey(int id)
        {
            Format = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");
            Id = id;
        }
    }

    [StructLayout(LayoutKind.Explicit, Size = 24)]
    private struct PropVariant
    {
        [FieldOffset(0)] public ushort Type;
        [FieldOffset(8)] public IntPtr Value;
    }

    [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IPropertyStore
    {
        void GetCount(out uint count);
        void GetAt(uint index, out PropertyKey key);
        void GetValue(ref PropertyKey key, out PropVariant value);
        void SetValue(ref PropertyKey key, ref PropVariant value);
    }

    private delegate bool WindowCallback(IntPtr window, IntPtr data);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern int GetApplicationUserModelId(IntPtr handle, ref int length, StringBuilder id);
    [DllImport("shell32.dll")]
    private static extern int SHGetPropertyStoreForWindow(IntPtr window, ref Guid iid, out IPropertyStore store);
    [DllImport("ole32.dll")]
    private static extern int PropVariantClear(ref PropVariant value);
    [DllImport("user32.dll")]
    private static extern bool EnumWindows(WindowCallback callback, IntPtr data);
    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr window, out int pid);
    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")]
    private static extern IntPtr GetWindow(IntPtr window, int command);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowLong(IntPtr window, int index);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetClassName(IntPtr window, StringBuilder name, int capacity);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr LoadImage(IntPtr instance, string file, uint type, int width, int height, uint flags);
    [DllImport("user32.dll")]
    private static extern bool DestroyIcon(IntPtr icon);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr SendMessageTimeout(IntPtr window, int message, IntPtr wParam, IntPtr lParam,
        int flags, int timeout, out IntPtr result);
}
