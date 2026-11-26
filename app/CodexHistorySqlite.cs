using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

[assembly: DefaultDllImportSearchPaths(DllImportSearchPath.System32)]

namespace CodexProfileLauncher
{
    public static class CodexHistorySqlite
    {
        private const int OpenReadOnly = 1;
        private const int Row = 100;
        private const int Done = 101;

        public static string[][] Query(string path, string sql, string parameter)
        {
            IntPtr database = IntPtr.Zero;
            IntPtr statement = IntPtr.Zero;
            try
            {
                Check(sqlite3_open_v2(Utf8(path), out database, OpenReadOnly, IntPtr.Zero));
                Check(sqlite3_busy_timeout(database, 1800));
                Check(sqlite3_prepare_v2(database, Utf8(sql), -1, out statement, IntPtr.Zero));
                if (sqlite3_stmt_readonly(statement) == 0)
                    throw new InvalidOperationException("O catálogo só aceita consultas de leitura.");

                if (sqlite3_bind_parameter_count(statement) > 0)
                {
                    byte[] value = Utf8(parameter);
                    Check(sqlite3_bind_text(statement, 1, value, value.Length - 1, new IntPtr(-1)));
                }

                var rows = new List<string[]>();
                int columns = sqlite3_column_count(statement);
                int result;
                while ((result = sqlite3_step(statement)) == Row)
                {
                    var values = new string[columns];
                    for (int column = 0; column < columns; column++)
                    {
                        IntPtr text = sqlite3_column_text(statement, column);
                        if (text == IntPtr.Zero) continue;
                        var bytes = new byte[sqlite3_column_bytes(statement, column)];
                        Marshal.Copy(text, bytes, 0, bytes.Length);
                        values[column] = Encoding.UTF8.GetString(bytes);
                    }
                    rows.Add(values);
                }
                if (result != Done) Check(result);
                return rows.ToArray();
            }
            finally
            {
                if (statement != IntPtr.Zero) sqlite3_finalize(statement);
                if (database != IntPtr.Zero) sqlite3_close(database);
            }
        }

        private static byte[] Utf8(string value) { return Encoding.UTF8.GetBytes(value + '\0'); }

        private static void Check(int result)
        {
            if (result != 0) throw new InvalidOperationException("Não foi possível ler o histórico do Codex. SQLite " + result + ".");
        }

        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_open_v2(byte[] path, out IntPtr database, int flags, IntPtr vfs);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_busy_timeout(IntPtr database, int milliseconds);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_prepare_v2(IntPtr database, byte[] sql, int size, out IntPtr statement, IntPtr tail);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_stmt_readonly(IntPtr statement);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_bind_parameter_count(IntPtr statement);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_bind_text(IntPtr statement, int index, byte[] value, int size, IntPtr destructor);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_column_count(IntPtr statement);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern IntPtr sqlite3_column_text(IntPtr statement, int column);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_column_bytes(IntPtr statement, int column);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_step(IntPtr statement);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_finalize(IntPtr statement);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_close(IntPtr database);
    }
}
