using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

namespace CodexProfileLauncher
{
    public static class QuietProcess
    {
        private const uint StartfUseStdHandles = 0x100;
        private const uint CreateUnicodeEnvironment = 0x400;
        private const uint CreateSuspended = 0x4;
        private const uint ExtendedStartupInfoPresent = 0x80000;
        private const uint CreateNoWindow = 0x08000000;
        private static readonly IntPtr HandleListAttribute = new IntPtr(0x20002);

        public static bool HasAppIdentity(Process process, string expectedAppId)
        {
            return HasAppIdentity(process.Handle, expectedAppId);
        }

        private static bool HasAppIdentity(IntPtr process, string expectedAppId)
        {
            var appId = new StringBuilder(512);
            int length = appId.Capacity;
            int result = GetApplicationUserModelId(process, ref length, appId);
            if (result == 15700 || result == 15703) return false; // No package or application identity.
            if (result != 0) throw new Win32Exception(result);
            return string.Equals(appId.ToString(), expectedAppId, StringComparison.OrdinalIgnoreCase);
        }

        public static Process Start(ProcessStartInfo launch)
        {
            return Start(launch, null, null);
        }

        public static Process Start(ProcessStartInfo launch, string expectedAppId, string expectedExecutable)
        {
            var security = new SecurityAttributes();
            security.Size = Marshal.SizeOf(typeof(SecurityAttributes));
            security.InheritHandle = true;
            using (var sink = CreateFile("NUL", 0xC0000000, 3, ref security, 3, 0, IntPtr.Zero))
            {
                if (sink.IsInvalid) throw new Win32Exception();
                return StartWithSink(launch, sink.DangerousGetHandle(), expectedAppId, expectedExecutable);
            }
        }

        private static Process StartWithSink(ProcessStartInfo launch, IntPtr sink, string expectedAppId, string expectedExecutable)
        {
            IntPtr listSize = IntPtr.Zero;
            InitializeProcThreadAttributeList(IntPtr.Zero, 1, 0, ref listSize);
            if (listSize == IntPtr.Zero) throw new Win32Exception();

            var startup = new StartupInfoEx();
            startup.Info.Size = Marshal.SizeOf(typeof(StartupInfoEx));
            startup.Info.Flags = StartfUseStdHandles;
            startup.Info.StdIn = sink;
            startup.Info.StdOut = sink;
            startup.Info.StdErr = sink;
            startup.AttributeList = Marshal.AllocHGlobal(listSize);
            IntPtr handleList = IntPtr.Zero;
            IntPtr environment = IntPtr.Zero;
            int environmentBytes = 0;
            bool listInitialized = false;
            try
            {
                if (!InitializeProcThreadAttributeList(startup.AttributeList, 1, 0, ref listSize))
                    throw new Win32Exception();
                listInitialized = true;
                handleList = Marshal.AllocHGlobal(IntPtr.Size);
                Marshal.WriteIntPtr(handleList, sink);
                if (!UpdateProcThreadAttribute(startup.AttributeList, 0, HandleListAttribute, handleList, new IntPtr(IntPtr.Size), IntPtr.Zero, IntPtr.Zero))
                    throw new Win32Exception();

                environment = BuildEnvironment(launch, out environmentBytes);
                var command = new StringBuilder("\"" + launch.FileName + "\" " + launch.Arguments);
                uint flags = CreateUnicodeEnvironment | ExtendedStartupInfoPresent;
                bool verifyIdentity = !string.IsNullOrEmpty(expectedAppId);
                if (verifyIdentity) flags |= CreateSuspended;
                if (launch.CreateNoWindow) flags |= CreateNoWindow;
                ProcessInformation process;
                if (!CreateProcess(launch.FileName, command, IntPtr.Zero, IntPtr.Zero, true,
                    flags, environment, launch.WorkingDirectory, ref startup, out process))
                    throw new Win32Exception();

                Process tracked = null;
                try
                {
                    tracked = Process.GetProcessById(process.ProcessId);
                    // Cache a managed handle before releasing the original process handle.
                    if (tracked.Handle == IntPtr.Zero) throw new Win32Exception();
                    if (verifyIdentity)
                    {
                        // Validate the Store alias before the new process can access profile data.
                        var image = new StringBuilder(32768);
                        int size = image.Capacity;
                        if (!QueryFullProcessImageName(process.Process, 0, image, ref size))
                            throw new Win32Exception();
                        if (!string.Equals(image.ToString(), expectedExecutable, StringComparison.OrdinalIgnoreCase)
                            || !HasAppIdentity(process.Process, expectedAppId))
                            throw new InvalidOperationException("O Windows não confirmou a identidade da aplicação ChatGPT.");
                        if (ResumeThread(process.Thread) == uint.MaxValue) throw new Win32Exception();
                    }
                    return tracked;
                }
                catch
                {
                    if (verifyIdentity) TerminateProcess(process.Process, 1);
                    if (tracked != null) tracked.Dispose();
                    throw;
                }
                finally
                {
                    CloseHandle(process.Thread);
                    CloseHandle(process.Process);
                }
            }
            finally
            {
                if (environment != IntPtr.Zero)
                {
                    for (int offset = 0; offset < environmentBytes; offset += sizeof(char))
                        Marshal.WriteInt16(environment, offset, 0);
                    Marshal.FreeHGlobal(environment);
                }
                if (listInitialized) DeleteProcThreadAttributeList(startup.AttributeList);
                if (handleList != IntPtr.Zero) Marshal.FreeHGlobal(handleList);
                Marshal.FreeHGlobal(startup.AttributeList);
            }
        }

        private static IntPtr BuildEnvironment(ProcessStartInfo launch, out int sizeInBytes)
        {
            var keys = new List<string>();
            foreach (string key in launch.EnvironmentVariables.Keys) keys.Add(key);
            keys.Sort(StringComparer.OrdinalIgnoreCase);
            var block = new StringBuilder();
            foreach (string key in keys)
                block.Append(key).Append('=').Append(launch.EnvironmentVariables[key]).Append('\0');
            block.Append('\0');
            sizeInBytes = (block.Length + 1) * sizeof(char);
            return Marshal.StringToHGlobalUni(block.ToString());
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct SecurityAttributes
        {
            public int Size;
            public IntPtr SecurityDescriptor;
            [MarshalAs(UnmanagedType.Bool)] public bool InheritHandle;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct StartupInfo
        {
            public int Size;
            public IntPtr Reserved, Desktop, Title;
            public int X, Y, Width, Height, Columns, Rows, FillAttribute;
            public uint Flags;
            public ushort ShowWindow, ReservedBytes;
            public IntPtr ReservedData, StdIn, StdOut, StdErr;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct StartupInfoEx
        {
            public StartupInfo Info;
            public IntPtr AttributeList;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct ProcessInformation
        {
            public IntPtr Process, Thread;
            public int ProcessId, ThreadId;
        }

        [DllImport("kernel32.dll", EntryPoint = "CreateFileW", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern SafeFileHandle CreateFile(string name, uint access, uint share, ref SecurityAttributes security,
            uint creation, uint flags, IntPtr template);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool InitializeProcThreadAttributeList(IntPtr list, int count, uint flags, ref IntPtr size);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool UpdateProcThreadAttribute(IntPtr list, uint flags, IntPtr attribute, IntPtr value,
            IntPtr size, IntPtr previous, IntPtr returnSize);

        [DllImport("kernel32.dll")]
        private static extern void DeleteProcThreadAttributeList(IntPtr list);

        [DllImport("kernel32.dll", EntryPoint = "CreateProcessW", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool CreateProcess(string application, StringBuilder command, IntPtr processSecurity,
            IntPtr threadSecurity, bool inherit, uint flags, IntPtr environment, string directory,
            ref StartupInfoEx startup, out ProcessInformation process);

        [DllImport("kernel32.dll")]
        private static extern bool CloseHandle(IntPtr handle);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
        private static extern int GetApplicationUserModelId(IntPtr process, ref int length, StringBuilder appId);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool QueryFullProcessImageName(IntPtr process, uint flags, StringBuilder image, ref int size);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern uint ResumeThread(IntPtr thread);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool TerminateProcess(IntPtr process, uint exitCode);
    }
}
