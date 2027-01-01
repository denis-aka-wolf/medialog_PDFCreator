using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

internal static class HighEditActiveXRenderer
{
    private const string HighEditClsid = "{ADB3ECE0-1873-11D0-99B4-00550076453D}";
    private const int WmUserLoadDocument = 0x484;
    private const int WmLoadRtfDocument = 0x507;
    private const int WmLoadPrintMode1 = 0x483;
    private const int WmLoadPrintMode2 = 0x485;

    public static object Render(
        string sourcePath,
        string outputPath,
        int printMode,
        string printerName)
    {
        if (IntPtr.Size != 4)
            throw new PlatformNotSupportedException(
                "HighEdit OCX is 32-разрядным. SQL Bridge должен выполняться как win-x86.");

        var source = Path.GetFullPath(sourcePath);
        var output = Path.GetFullPath(outputPath);
        if (!File.Exists(source))
            throw new FileNotFoundException("Файл HED не найден.", source);
        if (!string.Equals(Path.GetExtension(source), ".hed",
                StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("HighEdit renderer принимает только HED.");
        if (string.IsNullOrWhiteSpace(printerName))
            throw new ArgumentException("Не задано имя принтера PDF.", nameof(printerName));

        Directory.CreateDirectory(Path.GetDirectoryName(output)!);
        if (File.Exists(output))
            File.Delete(output);

        Exception? failure = null;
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
                using var host = new HighEditAxHost
                {
                    Location = System.Drawing.Point.Empty,
                    Size = new System.Drawing.Size(1000, 1400),
                    Visible = true
                };
                form.Controls.Add(host);
                form.Shown += (_, _) =>
                {
                    try
                    {
                        RenderOnSta(host, source, output, printMode, printerName);
                    }
                    catch (Exception error)
                    {
                        failure = error;
                    }
                    finally
                    {
                        form.Close();
                    }
                };
                Application.Run(form);
            }
            catch (Exception error)
            {
                failure = error;
            }
        });
        thread.IsBackground = true;
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        if (!thread.Join(TimeSpan.FromMinutes(3)))
            throw new TimeoutException("Истекло время ожидания HighEdit ActiveX.");
        if (failure is not null)
            throw new InvalidOperationException(
                "HighEdit не смог сформировать PDF: " + failure.Message, failure);

        var pdf = File.ReadAllBytes(output);
        if (pdf.Length < 5 ||
            Encoding.ASCII.GetString(pdf, 0, 5) != "%PDF-")
        {
            File.Delete(output);
            throw new InvalidDataException(
                "Драйвер принтера не создал корректный PDF-файл.");
        }

        return new
        {
            sourcePath = source,
            outputPath = output,
            printerName,
            outputBytes = pdf.Length,
            engine = "HighEditPro",
            hostArchitecture = "x86",
            activation = "success",
            loadMessage = "Medialog WM_USER+0x84/0x507",
            printPipeline = "PrintInsertDoc(HDC, RECT)"
        };
    }

    private static void RenderOnSta(
        HighEditAxHost host,
        string sourcePath,
        string outputPath,
        int printMode,
        string printerName)
    {
        host.CreateControl();
        var control = host.ControlObject;
        if (control is null)
            throw new InvalidOperationException("ActiveX HighEdit не создал COM-объект.");

        var oleWindow = (IOleWindow)control;
        var hr = oleWindow.GetWindow(out var controlWindow);
        Marshal.ThrowExceptionForHR(hr);
        if (controlWindow == IntPtr.Zero)
            throw new InvalidOperationException(
                "ActiveX HighEdit не предоставил внутренний HWND.");

        var message = SelectLoadMessage(sourcePath, printMode);
        var pathPointer = Marshal.StringToHGlobalAnsi(sourcePath);
        try
        {
            var loaded = SendMessageA(controlWindow, message, IntPtr.Zero, pathPointer);
            if (loaded == IntPtr.Zero && message != WmLoadRtfDocument)
                loaded = SendMessageA(
                    controlWindow, WmLoadRtfDocument, IntPtr.Zero, pathPointer);
            if (loaded == IntPtr.Zero)
                throw new InvalidOperationException(
                    $"Medialog/HighEdit отклонил загрузку HED (сообщение 0x{message:X}).");
        }
        finally
        {
            Marshal.FreeHGlobal(pathPointer);
        }

        var printerSet = Invoke(control, "SetInstancePrinter", printerName);
        if (printerSet is bool accepted && !accepted)
            throw new InvalidOperationException(
                $"HighEdit не принял принтер «{printerName}».");

        Invoke(control, "Paginate");

        var hdc = CreateDCW("WINSPOOL", printerName, null, IntPtr.Zero);
        if (hdc == IntPtr.Zero)
            throw LastWin32Error("Не удалось создать контекст PDF-принтера.");

        var documentStarted = false;
        try
        {
            var width = GetDeviceCaps(hdc, 8);  // HORZRES
            var height = GetDeviceCaps(hdc, 10); // VERTRES
            if (width <= 0 || height <= 0 || width > short.MaxValue ||
                height > short.MaxValue)
                throw new InvalidOperationException(
                    $"Недопустимый размер области печати: {width}x{height}.");

            var info = new DOCINFO
            {
                cbSize = Marshal.SizeOf<DOCINFO>(),
                lpszDocName = Path.GetFileNameWithoutExtension(sourcePath),
                lpszOutput = outputPath,
                lpszDatatype = null,
                fwType = 0
            };
            if (StartDocW(hdc, ref info) <= 0)
                throw LastWin32Error("Не удалось начать задание PDF-печати.");
            documentStarted = true;

            if (StartPage(hdc) <= 0)
                throw LastWin32Error("Не удалось открыть первую страницу PDF.");

            Invoke(control, "PrintInsertDoc",
                hdc.ToInt32(), (short)0, (short)0, (short)width, (short)height);

            if (EndPage(hdc) <= 0)
                throw LastWin32Error("HighEdit не оставил открытую последнюю страницу печати.");
            if (EndDoc(hdc) <= 0)
                throw LastWin32Error("Не удалось завершить задание PDF-печати.");
            documentStarted = false;
        }
        finally
        {
            if (documentStarted)
                AbortDoc(hdc);
            DeleteDC(hdc);
        }
    }

    private static int SelectLoadMessage(string path, int printMode)
    {
        if (printMode == 1) return WmLoadPrintMode1;
        if (printMode == 2) return WmLoadPrintMode2;
        if (printMode == 3) return WmLoadRtfDocument;

        using var stream = File.OpenRead(path);
        var first = stream.ReadByte();
        var second = stream.ReadByte();
        return first == '{' && second == '\\'
            ? WmLoadRtfDocument
            : WmUserLoadDocument;
    }

    private static object? Invoke(object target, string name, params object[] arguments) =>
        target.GetType().InvokeMember(
            name,
            BindingFlags.InvokeMethod | BindingFlags.Public | BindingFlags.Instance,
            binder: null,
            target,
            arguments);

    private static Exception LastWin32Error(string message)
    {
        var error = Marshal.GetLastWin32Error();
        return new InvalidOperationException(
            $"{message} Код Win32: {error}. {new System.ComponentModel.Win32Exception(error).Message}");
    }

    private sealed class HighEditAxHost : AxHost
    {
        public HighEditAxHost() : base(HighEditClsid) { }
        public object? ControlObject => GetOcx();
    }

    [ComImport]
    [Guid("00000114-0000-0000-C000-000000000046")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IOleWindow
    {
        [PreserveSig]
        int GetWindow(out IntPtr window);

        [PreserveSig]
        int ContextSensitiveHelp([MarshalAs(UnmanagedType.Bool)] bool enterMode);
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

    [DllImport("user32.dll", EntryPoint = "SendMessageA", ExactSpelling = true, CharSet = CharSet.Ansi, SetLastError = true)]
    private static extern IntPtr SendMessageA(
        IntPtr window, int message, IntPtr wParam, IntPtr lParam);

    [DllImport("gdi32.dll", EntryPoint = "CreateDCW", ExactSpelling = true, CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateDCW(
        string driver, string device, string? output, IntPtr initData);

    [DllImport("gdi32.dll", SetLastError = true)]
    private static extern int GetDeviceCaps(IntPtr hdc, int index);

    [DllImport("gdi32.dll", EntryPoint = "StartDocW", ExactSpelling = true, CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern int StartDocW(IntPtr hdc, ref DOCINFO info);

    [DllImport("gdi32.dll", SetLastError = true)]
    private static extern int StartPage(IntPtr hdc);

    [DllImport("gdi32.dll", SetLastError = true)]
    private static extern int EndPage(IntPtr hdc);

    [DllImport("gdi32.dll", SetLastError = true)]
    private static extern int EndDoc(IntPtr hdc);

    [DllImport("gdi32.dll", SetLastError = true)]
    private static extern int AbortDoc(IntPtr hdc);

    [DllImport("gdi32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool DeleteDC(IntPtr hdc);
}