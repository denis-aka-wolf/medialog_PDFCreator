using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Windows.Forms;

internal static class Program
{
    internal static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase
    };

    [STAThread]
    private static int Main()
    {
        Console.InputEncoding = new UTF8Encoding(false);
        Console.OutputEncoding = new UTF8Encoding(false);
        var protocol = Console.Out;
        Console.SetOut(Console.Error);
        try
        {
            var json = Console.In.ReadToEnd();
            var request = JsonSerializer.Deserialize<RenderRequest>(json, JsonOptions)
                ?? throw new InvalidOperationException("Пустой запрос HighEdit Bridge.");
            var result = HighEditRenderer.Render(request.SourcePath, request.OutputPath,
                request.MedialogDirectory, request.BaseFilesDirectory,
                request.PrintMode, request.PrinterName);
            protocol.Write(JsonSerializer.Serialize(new { ok = true, render = result }, JsonOptions));
            return 0;
        }
        catch (Exception error)
        {
            Console.Error.WriteLine("HighEdit ActiveX Bridge: " + error);
            protocol.Write(JsonSerializer.Serialize(new
            {
                ok = false,
                error = error.Message,
                exception = error.GetType().FullName
            }, JsonOptions));
            return 1;
        }
    }

    private sealed class RenderRequest
    {
        public RenderRequest() { }

        public string SourcePath { get; set; } = "";
        public string OutputPath { get; set; } = "";
        public string? MedialogDirectory { get; set; }
        public string? BaseFilesDirectory { get; set; }
        public int PrintMode { get; set; }
        public string PrinterName { get; set; } = "Microsoft Print to PDF";
    }
}

internal static class HighEditRenderer
{
    private const string HighEditClsid = "{ADB3ECE0-1873-11D0-99B4-00550076453D}";
    private const int WmLoadDocument = 0x484;
    private const int WmLoadRtf = 0x507;
    private const int WmLoadPrintMode1 = 0x483;
    private const int WmLoadPrintMode2 = 0x485;

    public static object Render(string sourcePath, string outputPath,
        string? medialogDirectory, string? baseFilesDirectory,
        int printMode, string printerName)
    {
        var source = Path.GetFullPath(sourcePath);
        var output = Path.GetFullPath(outputPath);
        var printer = string.IsNullOrWhiteSpace(printerName)
            ? "Microsoft Print to PDF"
            : printerName.Trim();

        if (IntPtr.Size != 4)
            throw new PlatformNotSupportedException("HighEdit ActiveX требует 32-разрядный процесс.");
        if (!File.Exists(source))
            throw new FileNotFoundException("Файл HED не найден.", source);
        if (!string.Equals(Path.GetExtension(source), ".hed", StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("HighEdit Bridge принимает только файлы HED.");
        if (string.IsNullOrWhiteSpace(printer))
            throw new ArgumentException("Не задан принтер.");

        Directory.CreateDirectory(Path.GetDirectoryName(output)!);
        if (File.Exists(output)) File.Delete(output);

        // HighEdit ищет штатный файл runtime-лицензии H5OCX32.LIC.
        // Проверяем каталог Medialog, BaseFiles, каталог исходного HED и каталог OCX.
        var registeredOcx = GetRegisteredOcxPath();
        var licenseDirectory = FindLicenseDirectory(Path.GetDirectoryName(source), medialogDirectory,
            baseFilesDirectory, AppContext.BaseDirectory,
            registeredOcx is null ? null : Path.GetDirectoryName(registeredOcx));
        var activationDiagnostics = ProbeActivation();
        var workingDirectory = licenseDirectory ?? ExistingDirectory(medialogDirectory)
            ?? ExistingDirectory(baseFilesDirectory) ?? AppContext.BaseDirectory;
        Directory.SetCurrentDirectory(workingDirectory);

        object? failure = null;
        Exception? error = null;
        var thread = new Thread(() =>
        {
            try
            {
                Application.EnableVisualStyles();
                using var form = new Form
                {
                    FormBorderStyle = FormBorderStyle.None,
                    ShowInTaskbar = false,
                    StartPosition = FormStartPosition.Manual,
                    Location = new System.Drawing.Point(-32000, -32000),
                    Size = new System.Drawing.Size(1100, 1500),
                    Opacity = 0
                };
                using var host = new HighEditHost
                {
                    Location = System.Drawing.Point.Empty,
                    Size = new System.Drawing.Size(1000, 1400),
                    Visible = true
                };
                form.Controls.Add(host);
                form.Shown += (_, _) =>
                {
                    try { failure = RenderOnSta(host, source, output, printMode, printer); }
                    catch (Exception exception) { error = exception; }
                    finally { form.Close(); }
                };
                Application.Run(form);
            }
            catch (Exception exception) { error = exception; }
        });
        thread.IsBackground = true;
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        if (!thread.Join(TimeSpan.FromMinutes(3)))
            throw new TimeoutException("Истекло время ожидания HighEdit ActiveX (180 секунд).");
        if (error is not null)
        {
            var details = JsonSerializer.Serialize(activationDiagnostics, Program.JsonOptions);
            throw new InvalidOperationException(
                "Ошибка активации/работы HighEdit: " + error.Message +
                " Диагностика COM-лицензирования: " + details, error);
        }

        var bytes = File.ReadAllBytes(output);
        if (bytes.Length < 5 || Encoding.ASCII.GetString(bytes, 0, 5) != "%PDF-")
        {
            File.Delete(output);
            throw new InvalidDataException("Принтер не создал корректный PDF-файл.");
        }
        return new
        {
            sourcePath = source,
            workingDirectory,
            licenseFileFound = licenseDirectory is not null,
            licenseFilePath = licenseDirectory is null ? null : Path.Combine(licenseDirectory, "H5OCX32.LIC"),
            activationDiagnostics,
            outputPath = output,
            printerName = printer,
            outputBytes = bytes.Length,
            hostArchitecture = "x86",
            engine = "HighEditPro",
            loadMessage = failure,
            printPipeline = "PrintInsertDoc(HDC, RECT)"
        };
    }

    private static object RenderOnSta(
        HighEditHost host, string source, string output, int printMode, string printer)
    {
        host.CreateControl();
        var control = host.ControlObject
            ?? throw new InvalidOperationException("ActiveX HighEdit не создал COM-объект.");
        var oleWindow = (IOleWindow)control;
        Marshal.ThrowExceptionForHR(oleWindow.GetWindow(out var hwnd));
        if (hwnd == IntPtr.Zero)
            throw new InvalidOperationException("HighEdit не предоставил внутренний HWND.");

        var message = SelectLoadMessage(source, printMode);
        var path = Marshal.StringToHGlobalAnsi(source);
        IntPtr loaded;
        try
        {
            loaded = SendMessageA(hwnd, message, IntPtr.Zero, path);
            if (loaded == IntPtr.Zero && message != WmLoadRtf)
            {
                message = WmLoadRtf;
                loaded = SendMessageA(hwnd, message, IntPtr.Zero, path);
            }
        }
        finally { Marshal.FreeHGlobal(path); }

        var printerAccepted = Invoke(control, "SetInstancePrinter", printer);
        if (printerAccepted is bool accepted && !accepted)
            throw new InvalidOperationException($"HighEdit не принял принтер «{printer}».");
        Invoke(control, "Paginate");

        var hdc = CreateDCW("WINSPOOL", printer, null, IntPtr.Zero);
        if (hdc == IntPtr.Zero) throw Win32Error("Не удалось создать контекст принтера.");
        var started = false;
        try
        {
            var width = GetDeviceCaps(hdc, 8);
            var height = GetDeviceCaps(hdc, 10);
            if (width <= 0 || height <= 0 || width > short.MaxValue || height > short.MaxValue)
                throw new InvalidOperationException($"Недопустимый размер печати {width}x{height}.");

            var info = new DOCINFO
            {
                cbSize = Marshal.SizeOf<DOCINFO>(),
                lpszDocName = Path.GetFileNameWithoutExtension(source),
                lpszOutput = output
            };
            if (StartDocW(hdc, ref info) <= 0) throw Win32Error("StartDoc завершился ошибкой.");
            started = true;
            if (StartPage(hdc) <= 0) throw Win32Error("StartPage завершился ошибкой.");

            Invoke(control, "PrintInsertDoc", hdc.ToInt32(),
                (short)0, (short)0, (short)width, (short)height);

            if (EndPage(hdc) <= 0)
                throw Win32Error("EndPage завершился ошибкой после возврата HighEdit.");
            if (EndDoc(hdc) <= 0) throw Win32Error("EndDoc завершился ошибкой.");
            started = false;
        }
        finally
        {
            if (started) AbortDoc(hdc);
            DeleteDC(hdc);
        }
        return $"0x{message:X}";
    }

    private static string? FindLicenseDirectory(params string?[] candidates)
    {
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var candidate in candidates)
        {
            var directory = ExistingDirectory(candidate);
            while (directory is not null && seen.Add(directory))
            {
                if (File.Exists(Path.Combine(directory, "H5OCX32.LIC"))) return directory;
                var parent = Directory.GetParent(directory);
                directory = parent?.FullName;
            }
        }
        return null;
    }

    private static string? GetRegisteredOcxPath()
    {
        try
        {
            using var classes = Microsoft.Win32.RegistryKey.OpenBaseKey(
                Microsoft.Win32.RegistryHive.LocalMachine,
                Microsoft.Win32.RegistryView.Registry32);
            using var key = classes.OpenSubKey(
                @"SOFTWARE\Classes\CLSID\" + HighEditClsid + @"\InprocServer32");
            var server = key?.GetValue(null) as string;
            return string.IsNullOrWhiteSpace(server) ? null : Path.GetFullPath(server);
        }
        catch { return null; }
    }

    private static object ProbeActivation()
    {
        var clsid = new Guid(HighEditClsid);
        var iid = typeof(IClassFactory2).GUID;
        IClassFactory2? factory = null;
        try
        {
            var hr = CoGetClassObject(ref clsid, 1, IntPtr.Zero, ref iid, out factory);
            if (hr < 0)
                return new { classFactoryAvailable = false, hresult = $"0x{hr:X8}" };
            var info = new LICINFO { cbLicInfo = Marshal.SizeOf<LICINFO>() };
            hr = factory.GetLicInfo(ref info);
            return new
            {
                classFactoryAvailable = true,
                getLicInfoHresult = $"0x{hr:X8}",
                runtimeKeyAvailable = info.fRuntimeKeyAvail,
                licenseVerified = info.fLicVerified,
                registeredOcxPath = GetRegisteredOcxPath(),
                note = "Ключ лицензии не запрашивается и не извлекается."
            };
        }
        catch (Exception exception)
        {
            return new
            {
                classFactoryAvailable = factory is not null,
                probeError = exception.Message,
                registeredOcxPath = GetRegisteredOcxPath()
            };
        }
        finally
        {
            if (factory is not null && Marshal.IsComObject(factory))
                Marshal.ReleaseComObject(factory);
        }
    }

    private static string? ExistingDirectory(string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return null;
        var fullPath = Path.GetFullPath(value);
        return Directory.Exists(fullPath) ? fullPath : null;
    }

    private static int SelectLoadMessage(string path, int printMode)
    {
        if (printMode == 1) return WmLoadPrintMode1;
        if (printMode == 2) return WmLoadPrintMode2;
        if (printMode == 3) return WmLoadRtf;
        using var stream = File.OpenRead(path);
        return stream.ReadByte() == '{' && stream.ReadByte() == '\\'
            ? WmLoadRtf
            : WmLoadDocument;
    }

    private static object? Invoke(object target, string name, params object[] args) =>
        target.GetType().InvokeMember(name,
            BindingFlags.InvokeMethod | BindingFlags.Public | BindingFlags.Instance,
            null, target, args);

    private static Exception Win32Error(string message)
    {
        var code = Marshal.GetLastWin32Error();
        return new InvalidOperationException(
            $"{message} Код {code}: {new System.ComponentModel.Win32Exception(code).Message}");
    }

    private sealed class HighEditHost : AxHost
    {
        public HighEditHost() : base(HighEditClsid) { }
        public object? ControlObject => GetOcx();
    }

    [ComImport, Guid("B196B28F-BAB4-101A-B69C-00AA00341D07"),
     InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IClassFactory2
    {
        [PreserveSig] int CreateInstance(IntPtr outer, ref Guid iid, out IntPtr instance);
        [PreserveSig] int LockServer([MarshalAs(UnmanagedType.Bool)] bool locked);
        [PreserveSig] int GetLicInfo(ref LICINFO info);
        [PreserveSig] int RequestLicKey(int reserved, [MarshalAs(UnmanagedType.BStr)] out string key);
        [PreserveSig] int CreateInstanceLic(IntPtr outer, IntPtr reserved, ref Guid iid,
            [MarshalAs(UnmanagedType.BStr)] string key,
            [MarshalAs(UnmanagedType.Interface)] out object instance);
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct LICINFO
    {
        public int cbLicInfo;
        [MarshalAs(UnmanagedType.Bool)] public bool fRuntimeKeyAvail;
        [MarshalAs(UnmanagedType.Bool)] public bool fLicVerified;
    }

    [DllImport("ole32.dll", PreserveSig = true)]
    private static extern int CoGetClassObject(ref Guid clsid, int context, IntPtr serverInfo,
        ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out IClassFactory2 factory);

    [ComImport, Guid("00000114-0000-0000-C000-000000000046"),
     InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IOleWindow
    {
        [PreserveSig] int GetWindow(out IntPtr window);
        [PreserveSig] int ContextSensitiveHelp([MarshalAs(UnmanagedType.Bool)] bool enterMode);
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct DOCINFO
    {
        public int cbSize;
        [MarshalAs(UnmanagedType.LPWStr)] public string? lpszDocName;
        [MarshalAs(UnmanagedType.LPWStr)] public string? lpszOutput;
        [MarshalAs(UnmanagedType.LPWStr)] public string? lpszDatatype;
        public int fwType;
    }

    [DllImport("user32.dll", EntryPoint = "SendMessageA", ExactSpelling = true, CharSet = CharSet.Ansi)]
    private static extern IntPtr SendMessageA(IntPtr hwnd, int message, IntPtr wParam, IntPtr lParam);
    [DllImport("gdi32.dll", EntryPoint = "CreateDCW", ExactSpelling = true, CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateDCW(string driver, string device, string? output, IntPtr initData);
    [DllImport("gdi32.dll", SetLastError = true)] private static extern int GetDeviceCaps(IntPtr hdc, int index);
    [DllImport("gdi32.dll", EntryPoint = "StartDocW", ExactSpelling = true, CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern int StartDocW(IntPtr hdc, ref DOCINFO info);
    [DllImport("gdi32.dll", SetLastError = true)] private static extern int StartPage(IntPtr hdc);
    [DllImport("gdi32.dll", SetLastError = true)] private static extern int EndPage(IntPtr hdc);
    [DllImport("gdi32.dll", SetLastError = true)] private static extern int EndDoc(IntPtr hdc);
    [DllImport("gdi32.dll", SetLastError = true)] private static extern int AbortDoc(IntPtr hdc);
    [DllImport("gdi32.dll", SetLastError = true)] [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool DeleteDC(IntPtr hdc);
}
