import 'dart:convert';
import 'dart:io';

class RtfPdfConverter {
  const RtfPdfConverter();

  /// Uses the installed Microsoft Word automation runtime to convert an RTF
  /// document without creating an intermediate document file.
  Future<void> convert({
    required String inputPath,
    required String outputPath,
  }) async {
    if (!Platform.isWindows) {
      throw const RtfConversionException(
        'RTF-to-PDF conversion currently requires Windows.',
      );
    }
    final process = await Process.start(
      'powershell.exe',
      const [
        '-NoLogo',
        '-NoProfile',
        '-NonInteractive',
        '-WindowStyle',
        'Hidden',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        _script,
      ],
      runInShell: false,
    );
    final stdoutFuture = process.stdout.transform(utf8.decoder).join();
    final stderrFuture = process.stderr.transform(utf8.decoder).join();
    process.stdin.write(jsonEncode({
      'inputPath': inputPath,
      'outputPath': outputPath,
    }));
    await process.stdin.close();

    final exit = await process.exitCode.timeout(
      const Duration(seconds: 120),
      onTimeout: () {
        process.kill();
        throw const RtfConversionException(
          'RTF-to-PDF conversion timed out after 120 seconds.',
        );
      },
    );
    final stdout = await stdoutFuture;
    final stderr = await stderrFuture;
    if (exit != 0) {
      final message = stderr.trim().isEmpty
          ? stdout.trim()
          : stderr.trim();
      throw RtfConversionException(
        message.isEmpty
            ? 'Microsoft Word could not convert the RTF file.'
            : message,
      );
    }

    final file = File(outputPath);
    if (!await file.exists()) {
      throw const RtfConversionException(
        'The converter returned success but did not create a PDF file.',
      );
    }
    final bytes = await file.openRead(0, 5).fold<List<int>>(
      <int>[],
      (all, part) => all..addAll(part),
    );
    if (String.fromCharCodes(bytes) != '%PDF-') {
      throw const RtfConversionException(
        'The output file does not have a valid PDF signature.',
      );
    }
  }
}

class RtfConversionException implements Exception {
  const RtfConversionException(this.message);
  final String message;

  @override
  String toString() => message;
}

const String _script = r'''
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$utf8 = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false
[Console]::InputEncoding = $utf8
[Console]::OutputEncoding = $utf8
$payload = ConvertFrom-Json -InputObject ([Console]::In.ReadToEnd())
$inputPath = [System.IO.Path]::GetFullPath([string]$payload.inputPath)
$outputPath = [System.IO.Path]::GetFullPath([string]$payload.outputPath)
if (-not (Test-Path -LiteralPath $inputPath -PathType Leaf)) {
  throw 'The RTF template file does not exist.'
}
if (Test-Path -LiteralPath $outputPath) { Remove-Item -LiteralPath $outputPath -Force }
$outDir = [System.IO.Path]::GetDirectoryName($outputPath)
if (-not (Test-Path -LiteralPath $outDir)) {
  [void](New-Item -ItemType Directory -Force -Path $outDir)
}
$word = $null
$document = $null
try {
  $word = New-Object -ComObject Word.Application
  $word.Visible = $false
  $word.DisplayAlerts = 0
  $document = $word.Documents.Open($inputPath, $false, $true)
  $document.ExportAsFixedFormat($outputPath, 17)
  $document.Close(0)
  [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($document)
  $document = $null
} catch {
  throw ('Microsoft Word RTF conversion failed: ' + $_.Exception.Message)
} finally {
  if ($null -ne $document) {
    try { $document.Close(0) } catch {}
    try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($document) } catch {}
  }
  if ($null -ne $word) {
    try { $word.Quit() } catch {}
    try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($word) } catch {}
  }
}
if (-not (Test-Path -LiteralPath $outputPath -PathType Leaf)) {
  throw 'Word did not create the requested PDF file.'
}
''';
