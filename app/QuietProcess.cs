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
        private const uint ExtendedStartupInfoPresent = 0x80000;
        private const uint CreateNoWindow = 0x08000000;
        private static readonly IntPtr HandleListAttribute = new IntPtr(0x20002);

        public static Process Start(ProcessStartInfo launch)
        {
            var security = new SecurityAttributes();
            security.Size = Marshal.SizeOf(typeof(SecurityAttributes));
            security.InheritHandle = true;
            using (var sink = CreateFile("NUL", 0xC0000000, 3, ref security, 3, 0, IntPtr.Zero))
            {
                if (sink.IsInvalid) throw new Win32Exception();
                return StartWithSink(launch, sink.DangerousGetHandle());
            }
        }

        private static Process StartWithSink(ProcessStartInfo launch, IntPtr sink)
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
                if (launch.CreateNoWindow) flags |= CreateNoWindow;
                ProcessInformation process;
                if (!CreateProcess(launch.FileName, command, IntPtr.Zero, IntPtr.Zero, true,
                    flags, environment, launch.WorkingDirectory, ref startup, out process))
                    throw new Win32Exception();

                try
                {
                    var tracked = Process.GetProcessById(process.ProcessId);
                    // Cache a managed handle before releasing the original process handle.
                    if (tracked.Handle == IntPtr.Zero) throw new Win32Exception();
                    return tracked;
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
    }
}
