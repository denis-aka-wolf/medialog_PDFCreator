import 'dart:io';

import 'package:flutter/services.dart';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:printing/printing.dart';

import 'package:material_ui/material_ui.dart';
import 'package:medialog_pdf_creator/medialog_pdf_creator.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final renderRequested = args.isNotEmpty && args.first.toLowerCase() == 'render';
  final normalizedArgs = renderRequested ? args.skip(1).toList() : args;
  final options = StartupOptions.parse(normalizedArgs);
  final hasRenderOptions = normalizedArgs.any(
    (argument) => argument == '--source-type' ||
        argument.startsWith('--source-type=') ||
        argument == '--source-id' ||
        argument.startsWith('--source-id=') ||
        argument == '--output' ||
        argument.startsWith('--output='),
  );

  if (renderRequested || hasRenderOptions) {
    final logPath = options.outputPath?.trim().isNotEmpty == true
        ? '${options.outputPath}.log'
        : '${Directory.current.path}${Platform.pathSeparator}medialog_pdf_creator.log';
    final logFile = File(logPath);
    Future<void> writeLog(String message) async {
      final line = '[${DateTime.now().toIso8601String()}] $message';
      try {
        await logFile.parent.create(recursive: true);
        await logFile.writeAsString('$line\n', mode: FileMode.append, flush: true);
      } on Object {
        // Fall back to the process streams below when the log path is unavailable.
      }
      try {
        stderr.writeln(line);
        await stderr.flush();
      } on Object {
        // GUI-subsystem processes may not have usable standard handles.
      }
    }

    try {
      await writeLog('Render command started. Arguments: ${args.join(' ')}');
      if (options.source == null) {
        throw const FormatException('Missing or invalid --source-type/--source-id. Example: render --source-type TEMPLATE --source-id 7593 --output C:\\Temp\\document.pdf');
      }
      if (options.outputPath?.trim().isNotEmpty != true) {
        throw const FormatException('Missing required --output <file.pdf>.');
      }
      final preferences = await SharedPreferences.getInstance();
      const connectionService = DatabaseConnectionService();
      final savedPassword = await connectionService.unprotectPassword(
        preferences.getString('db_password_protected') ?? '',
      );
      final result = await TemplateRenderService(
        configDirectory: options.configDirectory ?? preferences.getString('install_directory'),
        medialogDirectory: options.medialogDirectory ?? preferences.getString('medialog_directory'),
        baseFilesDirectory: options.baseFilesDirectory ?? preferences.getString('basefiles_directory'),
        dbAccessFile: options.dbAccessFile ?? preferences.getString('dbaccess_file'),
        connectionUser: preferences.getString('db_user'),
        connectionPassword: savedPassword,
        integratedSecurity: preferences.getBool('db_integrated_security') ?? false,
      ).render(source: options.source!, outputPath: options.outputPath!);
      for (final diagnostic in result.diagnostics) {
        await writeLog(diagnostic.toString());
      }
      await writeLog('SUCCESS: PDF_CREATED=${result.outputPath}; pages=${result.pageCount}');
      try {
        stdout.writeln('PDF_CREATED=${result.outputPath}');
        for (final diagnostic in result.diagnostics) {
          stdout.writeln('PDF_WARNING=${diagnostic.code}: ${diagnostic.message}');
        }
        await stdout.flush();
      } on Object {
        // GUI-subsystem processes may not have usable standard handles.
      }
      exit(0);
    } on Object catch (error, stackTrace) {
      await writeLog('ERROR: $error\n$stackTrace');
      exit(1);
    }
  }
  runApp(MedialogPdfCreatorApp(startupOptions: options));
}

class StartupOptions {
  const StartupOptions({this.source, this.outputPath, this.configDirectory, this.medialogDirectory, this.baseFilesDirectory, this.dbAccessFile});

  final DocumentSourceRef? source;
  final String? outputPath;
  final String? configDirectory;
  final String? medialogDirectory;
  final String? baseFilesDirectory;
  final String? dbAccessFile;

  factory StartupOptions.parse(List<String> args) {
    final values = <String, String>{};
    for (var i = 0; i < args.length; i++) {
      final argument = args[i];
      if (!argument.startsWith('--')) continue;
      final separator = argument.indexOf('=');
      if (separator > 2) {
        values[argument.substring(2, separator)] =
            argument.substring(separator + 1);
      } else if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
        values[argument.substring(2)] = args[++i];
      }
    }

    final sourceType = values['source-type'];
    final sourceId = int.tryParse(values['source-id'] ?? '');
    final source = sourceType == null && sourceId == null
        ? null
        : DocumentSourceRef.fromJson(<String, Object?>{
            'type': sourceType,
            'id': sourceId,
          });

    return StartupOptions(
      source: source,
      outputPath: values['output'],
      configDirectory: values['config-dir'],
      medialogDirectory: values['medialog-dir'],
      baseFilesDirectory: values['basefiles-dir'],
      dbAccessFile: values['dbaccess-config'],
    );
  }
}

class MedialogPdfCreatorApp extends StatelessWidget {
  const MedialogPdfCreatorApp({super.key, required this.startupOptions});

  final StartupOptions startupOptions;

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF3767A5);
    return MaterialApp(
      title: 'Medialog PDF Creator',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.light),
        scaffoldBackgroundColor: const Color(0xFFF4F6F9),
        cardTheme: CardThemeData(
          elevation: 0,
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFDCE2EA))),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFDCE2EA))),
        ),
      ),
      home: HomePage(startupOptions: startupOptions),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.startupOptions});

  final StartupOptions startupOptions;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _pathController = TextEditingController();
  final _serverController = TextEditingController();
  final _databaseController = TextEditingController();
  final _userController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _showPassword = false;
  bool _integratedSecurity = false;
  bool _encryptConnection = false;
  bool _trustServerCertificate = true;
  bool _allowLegacyTlsLogin = false;
  bool _connectionBusy = false;
  String _connectionStatus = 'Параметры подключения не проверены';
  bool _busy = false;
  String? _installDirectory;
  String? _medialogDirectory;
  String _configStatus = 'Проверка конфигурации…';
  bool _configBusy = false;
  String _status = 'Ожидание файла';
  String? _error;
  Map<String, String> _details = {};
  List<DatPrintableRun> _runs = [];
  List<TemplateCatalogItem> _templateItems = [];
  final List<int> _templateParentStack = [0];
  bool _catalogBusy = false;
  String _catalogStatus = 'Каталог макетов ещё не загружен';
  TemplateSourceRecord? _openedTemplate;
  String? _templateOpenError;
  bool _previewBusy = false;

  @override
  void initState() {
    super.initState();
    _initializeConfiguration();
  }

  Future<void> _initializeConfiguration() async {
    setState(() => _configBusy = true);
    try {
      final preferences = await SharedPreferences.getInstance();
      final config = await MedialogInstallConfig.discover(
        explicitMedialogDirectory: widget.startupOptions.medialogDirectory ??
            preferences.getString('medialog_directory'),
        explicitBaseFilesDirectory: widget.startupOptions.baseFilesDirectory ??
            widget.startupOptions.configDirectory ??
            preferences.getString('basefiles_directory') ??
            preferences.getString('install_directory'),
        allowMissingConnectionSettings: true,
      );
      _serverController.text = config.server;
      _databaseController.text = config.database;
      _userController.text = preferences.getString('db_user') ?? '';
      _integratedSecurity = preferences.getBool('db_integrated_security') ?? false;
      _encryptConnection = preferences.getBool('db_encrypt') ?? false;
      _trustServerCertificate = preferences.getBool('db_trust_server_certificate') ?? true;
      _allowLegacyTlsLogin = preferences.getBool('db_allow_legacy_tls_login') ?? false;
      try {
        _passwordController.text = await (const DatabaseConnectionService()).unprotectPassword(
          preferences.getString('db_password_protected') ?? '',
        );
      } catch (_) {
        _passwordController.clear();
        _connectionStatus = 'Сохранённый пароль нельзя расшифровать под этой учётной записью Windows. Введи пароль заново.';
      }
      await preferences.setString('basefiles_directory', config.baseFilesDirectory!);
      await preferences.setString('install_directory', config.baseFilesDirectory!);
      if (config.medialogDirectory != null) {
        await preferences.setString('medialog_directory', config.medialogDirectory!);
      }
      if (!mounted) return;
      setState(() {
        _installDirectory = config.baseFilesDirectory;
        _medialogDirectory = config.medialogDirectory;
        _configStatus = _configurationSummary();
        if (config.server.isEmpty || config.database.isEmpty) {
          _connectionStatus = 'Не удалось прочитать ServerName/DatabaseName из AUTOMEDI.VER [DBKERNEL]. Проверь файл и каталог BaseFiles.';
        }
      });
    } catch (error) {
      if (mounted) {
        setState(() => _configStatus = 'Конфигурация не определена: $error');
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _promptForInstallDirectory();
        });
      }
    } finally {
      if (mounted) setState(() => _configBusy = false);
    }
  }

  String _configurationSummary() {
    final medialog = _medialogDirectory == null ? 'Medialog не выбран' : 'AUTOMEDI.INI найден';
    final baseFiles = _installDirectory == null ? 'BaseFiles не выбран' : 'AUTOMEDI.VER найден';
    return '$medialog; $baseFiles';
  }

  Future<void> _promptForInstallDirectory() async {
    if (_installDirectory == null) await _chooseInstallDirectory();
    if (_medialogDirectory == null) await _chooseMedialogDirectory();
  }

  Future<void> _chooseInstallDirectory() async {
    final selected = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Выберите каталог BaseFiles с AUTOMEDI.VER',
      initialDirectory: _installDirectory ?? Directory.current.path,
    );
    if (selected == null) return;
    if (!await File(p.join(selected, 'AUTOMEDI.VER')).exists()) {
      if (mounted) setState(() => _configStatus = 'В выбранном каталоге нет AUTOMEDI.VER');
      return;
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('basefiles_directory', selected);
    await preferences.setString('install_directory', selected);
    if (mounted) {
      setState(() {
        _installDirectory = selected;
        _configStatus = _configurationSummary();
      });
    }
    if (_medialogDirectory != null) await _initializeConfiguration();
  }

  Future<void> _chooseMedialogDirectory() async {
    final selected = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Выберите каталог Medialog с AUTOMEDI.INI',
      initialDirectory: _medialogDirectory ?? Directory.current.path,
    );
    if (selected == null) return;
    if (!await File(p.join(selected, 'AUTOMEDI.INI')).exists()) {
      if (mounted) setState(() => _configStatus = 'В выбранном каталоге нет AUTOMEDI.INI');
      return;
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('medialog_directory', selected);
    if (mounted) {
      setState(() {
        _medialogDirectory = selected;
        _configStatus = _configurationSummary();
      });
    }
    if (_installDirectory != null) await _initializeConfiguration();
  }

  Future<void> _saveConnectionSettings({bool propagateError = false}) async {
    final server = _serverController.text.trim();
    final database = _databaseController.text.trim();
    final user = _userController.text.trim();
    if (server.isEmpty || database.isEmpty) {
      setState(() => _connectionStatus = 'Укажи сервер и имя базы данных.');
      return;
    }
    if (!_integratedSecurity && user.isEmpty) {
      setState(() => _connectionStatus = 'Укажи логин SQL Server.');
      return;
    }
    if (!_integratedSecurity && _passwordController.text.isEmpty) {
      setState(() => _connectionStatus = 'Укажи пароль SQL Server.');
      return;
    }
    try {
      final protected = _integratedSecurity
          ? ''
          : await (const DatabaseConnectionService()).protectPassword(_passwordController.text);
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString('db_user', user);
      await preferences.setString('db_password_protected', protected);
      await preferences.setBool('db_integrated_security', _integratedSecurity);
      await preferences.setBool('db_encrypt', _encryptConnection);
      await preferences.setBool('db_trust_server_certificate', _trustServerCertificate);
      await preferences.setBool('db_allow_legacy_tls_login', _allowLegacyTlsLogin);
      if (mounted) setState(() => _connectionStatus = 'Настройки сохранены. Пароль защищён средствами Windows DPAPI.');
    } catch (error) {
      if (mounted) setState(() => _connectionStatus = 'Не удалось сохранить настройки: $error');
      if (propagateError) rethrow;
    }
  }

  Future<MedialogInstallConfig> _currentInstallConfig() async {
    return MedialogInstallConfig.discover(
      explicitMedialogDirectory: _medialogDirectory,
      explicitBaseFilesDirectory: _installDirectory,
      overrideUser: _userController.text.trim(),
      overridePassword: _passwordController.text,
      overrideIntegratedSecurity: _integratedSecurity,
    );
  }

  Future<void> _loadTemplateCatalog({int? parentId}) async {
    if (_catalogBusy) return;
    setState(() {
      _catalogBusy = true;
      _catalogStatus = 'Загрузка макетов из таблицы TEMPLATE…';
      _templateOpenError = null;
    });
    try {
      final config = await _currentInstallConfig();
      final items = await const TemplateCatalogLoader().load(
        config: config,
        parentId: parentId ?? _templateParentStack.last,
      );
      if (!mounted) return;
      setState(() {
        _templateItems = items;
        _catalogStatus = items.isEmpty
            ? 'В этом разделе макетов нет.'
            : 'Загружено записей: ${items.length}';
        _openedTemplate = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _catalogItemsClear();
        _catalogStatus = 'Не удалось загрузить каталог';
        _templateOpenError = error.toString();
      });
    } finally {
      if (mounted) setState(() => _catalogBusy = false);
    }
  }

  void _catalogItemsClear() {
    _templateItems = [];
  }

  Future<void> _enterTemplateGroup(TemplateCatalogItem item) async {
    if (!item.isGroup) {
      await _openTemplate(item);
      return;
    }
    setState(() {
      _templateParentStack.add(item.id);
      _openedTemplate = null;
    });
    await _loadTemplateCatalog(parentId: item.id);
  }

  Future<void> _goToTemplateCatalogRoot() async {
    setState(() {
      _templateParentStack
        ..clear()
        ..add(0);
      _openedTemplate = null;
    });
    await _loadTemplateCatalog(parentId: 0);
  }

  Future<void> _goToTemplateCatalogParent() async {
    if (_templateParentStack.length <= 1) return;
    setState(() {
      _templateParentStack.removeLast();
      _openedTemplate = null;
    });
    await _loadTemplateCatalog(parentId: _templateParentStack.last);
  }

  Future<void> _prepareTemplatePreview() async {
    final template = _openedTemplate;
    if (template == null || _previewBusy) return;
    final isRtf = template.filePath.toLowerCase().endsWith('.rtf');
    final isHed = template.filePath.toLowerCase().endsWith('.hed');
    if (!isRtf && !isHed) {
      setState(() {
        _templateOpenError = 'Для этого расширения предпросмотр пока не реализован: ${template.filePath}';
      });
      return;
    }

    setState(() {
      _previewBusy = true;
      _templateOpenError = null;
    });
    Directory? temporaryDirectory;
    try {
      temporaryDirectory = await Directory.systemTemp.createTemp('pdfcreator-preview-');
      final pdfPath = '${temporaryDirectory.path}${Platform.pathSeparator}preview.pdf';
      if (isRtf) {
        await const RtfPdfConverter().convert(
          inputPath: template.filePath,
          outputPath: pdfPath,
        );
      } else {
        final config = await _currentInstallConfig();
        await TemplateRenderService(
          medialogDirectory: config.medialogDirectory,
          baseFilesDirectory: config.baseFilesDirectory,
          dbAccessFile: config.dbAccessFile,
          connectionServer: config.server,
          connectionDatabase: config.database,
          connectionUser: config.user,
          connectionPassword: config.password,
          integratedSecurity: config.integratedSecurity,
        ).render(
          source: DocumentSourceRef.template(template.id),
          outputPath: pdfPath,
        );
      }
      final bytes = await File(pdfPath).readAsBytes();
      if (bytes.length < 5 ||
          String.fromCharCodes(bytes.take(5)) != '%PDF-') {
        throw const FormatException('Word создал файл с неверной сигнатурой PDF.');
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => Dialog(
          child: SizedBox(
            width: 1000,
            height: 760,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 8, 8),
                child: Row(children: [
                  const Expanded(child: Text(
                    'Предпросмотр макета',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  )),
                  FilledButton.tonalIcon(
                    onPressed: () => _savePreviewPdf(bytes, template.id),
                    icon: const Icon(Icons.save_alt_outlined),
                    label: const Text('Сохранить PDF'),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Закрыть',
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ]),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    isRtf
                        ? 'RTF преобразован установленным Microsoft Word. Динамические поля и контекстные данные не вычисляются.'
                        : 'Предпросмотр HED через штатный HighEdit ActiveX. Вычисляемые поля Medialog и отдельные HEAD/FOOT пока не поддерживаются.',
                    style: TextStyle(fontSize: 12, color: Colors.blueGrey),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(child: PdfPreview(
                build: (_) async => Uint8List.fromList(bytes),
                allowPrinting: false,
                allowSharing: false,
                canChangePageFormat: false,
                canChangeOrientation: false,
                pdfFileName: 'template-${template.id}-preview.pdf',
              )),
            ]),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _templateOpenError = 'Не удалось подготовить предпросмотр: $error');
      }
    } finally {
      if (temporaryDirectory != null) {
        try {
          if (await temporaryDirectory.exists()) {
            await temporaryDirectory.delete(recursive: true);
          }
        } catch (_) {}
      }
      if (mounted) setState(() => _previewBusy = false);
    }
  }

  Future<void> _savePreviewPdf(Uint8List bytes, int templateId) async {
    try {
      final selectedPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Сохранить PDF макета',
        fileName: 'template-$templateId.pdf',
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      if (selectedPath == null || selectedPath.trim().isEmpty) return;
      final outputPath = selectedPath.toLowerCase().endsWith('.pdf')
          ? selectedPath
          : '$selectedPath.pdf';
      final output = File(outputPath);
      await output.parent.create(recursive: true);
      await output.writeAsBytes(bytes, flush: true);
      final check = await output.openRead(0, 5).fold<List<int>>(
        <int>[],
        (all, part) => all..addAll(part),
      );
      if (String.fromCharCodes(check) != '%PDF-') {
        throw const FormatException('Сохранённый файл не прошёл проверку сигнатуры PDF.');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('PDF сохранён: ${output.absolute.path}')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Не удалось сохранить PDF: $error'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Future<void> _openTemplate(TemplateCatalogItem item) async {
    setState(() {
      _catalogBusy = true;
      _templateOpenError = null;
      _catalogStatus = 'Загрузка записи TEMPLATE_ID=${item.id} и поиск файла…';
    });
    try {
      final config = await _currentInstallConfig();
      final template = await const TemplateSourceLoader().load(
        templateId: item.id,
        config: config,
      );
      if (!mounted) return;
      setState(() {
        _openedTemplate = template;
        _catalogStatus = 'Макет выбран: ${item.descriptor.isEmpty ? item.fileName : item.descriptor}';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _openedTemplate = null;
        _templateOpenError = error.toString();
        _catalogStatus = 'Не удалось открыть выбранный макет';
      });
    } finally {
      if (mounted) setState(() => _catalogBusy = false);
    }
  }

  Future<void> _testDatabaseConnection() async {
    setState(() { _connectionBusy = true; _connectionStatus = 'Проверка подключения к SQL Server…'; });
    try {
      await (const DatabaseConnectionService()).testConnection(
        server: _serverController.text,
        database: _databaseController.text,
        integratedSecurity: _integratedSecurity,
        user: _userController.text,
        password: _passwordController.text,
        encrypt: _encryptConnection,
        trustServerCertificate: _trustServerCertificate,
        useManagedNetworkingOnWindows: _allowLegacyTlsLogin,
      );
      await _saveConnectionSettings(propagateError: true);
      if (mounted) setState(() => _connectionStatus = 'Подключение успешно. Сервер: ${_serverController.text.trim()}, база: ${_databaseController.text.trim()}.');
    } catch (error) {
      if (mounted) setState(() => _connectionStatus = 'Ошибка подключения: $error');
    } finally {
      if (mounted) setState(() => _connectionBusy = false);
    }
  }

  @override
  void dispose() {
    _pathController.dispose();
    _serverController.dispose();
    _databaseController.dispose();
    _userController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _chooseInputFile() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Выберите файл REQ или DAT',
      type: FileType.custom,
      allowedExtensions: const ['req', 'dat', 'r1'],
      allowMultiple: false,
      withData: false,
    );
    if (result == null || result.files.isEmpty) return;
    final selectedPath = result.files.single.path;
    if (selectedPath == null || selectedPath.isEmpty) {
      if (mounted) {
        setState(() => _error = 'Не удалось получить путь к выбранному файлу.');
      }
      return;
    }
    setState(() {
      _pathController.text = selectedPath;
      _error = null;
      _details = {};
      _runs = [];
      _status = 'Файл выбран. Выбери тип исследования.';
    });
  }

  String _buildResultText() {
    final output = StringBuffer()..writeln(_status);
    for (final entry in _details.entries) {
      output.writeln('${entry.key}: ${entry.value}');
    }
    if (_error != null) output.writeln('Ошибка: $_error');
    if (_runs.isNotEmpty) {
      output.writeln();
      output.writeln('Найденные текстовые фрагменты:');
      for (final run in _runs) {
        output.writeln('0x${run.offset.toRadixString(16)}: ${run.value}');
      }
    }
    return output.toString().trim();
  }

  Future<void> _copyResult() async {
    final text = _buildResultText();
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Результат анализа скопирован')),
    );
  }

  Future<void> _inspectRequest() async {
    await _runInspection(() async {
      final file = File(_pathController.text.trim());
      final bytes = await file.readAsBytes();
      final request = const TDbRequestReader().read(bytes, sourceName: file.path);
      return (
        title: 'Статический запрос разобран',
        details: <String, String>{
          'Файл': file.path,
          'Размер': '${bytes.length} байт',
          'Класс': request.className,
          'Компонент': request.componentName.isEmpty ? '(без имени)' : request.componentName,
          'Select': '${request.select.length} элементов',
          'From': '${request.from.length} элементов',
          'Where': '${request.where.length} элементов',
          'Group': '${request.group.length} элементов',
          'Order': '${request.order.length} элементов',
          'Compiled': request.compiled?.toString() ?? 'не задано',
          'SQL': request.sql?.isNotEmpty == true ? request.sql! : 'не задан',
          'CompiledSQL': request.compiledSql?.isNotEmpty == true ? request.compiledSql! : 'не задан',
        },
        runs: <DatPrintableRun>[],
      );
    });
  }

  Future<void> _inspectDat() async {
    await _runInspection(() async {
      final file = File(_pathController.text.trim());
      final bytes = await file.readAsBytes();
      final result = const ClientDataSetDatProbe().inspect(bytes, sourceName: file.path);
      return (
        title: 'Предварительное исследование DAT завершено',
        details: <String, String>{
          'Файл': file.path,
          'Размер': '${result.fileLength} байт',
          'Заголовок (16 байт)': result.headerHex,
          'Найдено строк': '${result.printableRuns.length}',
          'Статус': 'Пробный анализ. Записи ClientDataSet пока не декодируются.',
        },
        runs: result.printableRuns,
      );
    });
  }

  Future<void> _runInspection(Future<({String title, Map<String, String> details, List<DatPrintableRun> runs})> Function() action) async {
    if (_pathController.text.trim().isEmpty) {
      setState(() => _error = 'Укажи полный путь к файлу.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _runs = [];
      _details = {};
      _status = 'Чтение и анализ файла…';
    });
    try {
      final result = await action();
      if (!mounted) return;
      setState(() {
        _status = result.title;
        _details = result.details;
        _runs = result.runs;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _status = 'Не удалось обработать файл';
        _error = error.toString();
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _header(),
                  const SizedBox(height: 28),
                  Expanded(
                    child: LayoutBuilder(builder: (context, constraints) {
                      final compact = constraints.maxWidth < 760;
                      final left = _workspace();
                      final right = _results();
                      if (compact) {
                        return ListView(children: [left, const SizedBox(height: 18), SizedBox(height: 650, child: right)]);
                      }
                      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(flex: 5, child: SingleChildScrollView(child: left)),
                        const SizedBox(width: 20),
                        Expanded(flex: 6, child: right),
                      ]);
                    }),
                  ),
                  const SizedBox(height: 16),
                  _footer(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() => Row(children: [
    Container(
      width: 48, height: 48,
      decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, borderRadius: BorderRadius.circular(14)),
      child: const Icon(Icons.picture_as_pdf_rounded, color: Colors.white, size: 26),
    ),
    const SizedBox(width: 14),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Medialog PDF Creator', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
      Text('Подготовка данных и диагностика документов', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.blueGrey)),
    ])),
    const _StatusPill(label: 'Developer Preview'),
  ]);

  Widget _workspace() => Card(
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (widget.startupOptions.source != null || widget.startupOptions.outputPath != null) ...[
          Text('Задание запуска', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text('Источник: ${widget.startupOptions.source ?? 'не задан'}'),
          Text('Выходной PDF: ${widget.startupOptions.outputPath ?? 'не задан'}'),
          const SizedBox(height: 12),
          const Text('При передаче источника и выходного пути приложение выполняет генерацию в фоновом режиме.', style: TextStyle(color: Colors.blueGrey)),
          const Divider(height: 28),
        ],
        _configurationCard(),
        const SizedBox(height: 18),
        _templateCatalogCard(),
        const SizedBox(height: 22),
        Text('Входной файл', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        const Text('Укажи путь к локальному файлу REQ или DAT. Анализ выполняется на этом компьютере.'),
        const SizedBox(height: 20),
        TextField(
          controller: _pathController,
          enabled: !_busy,
          decoration: InputDecoration(
            labelText: 'Путь к файлу',
            hintText: r'C:\Data\query.req',
            prefixIcon: const Icon(Icons.insert_drive_file_outlined),
            suffixIcon: IconButton(
              tooltip: 'Выбрать файл',
              onPressed: _busy ? null : _chooseInputFile,
              icon: const Icon(Icons.folder_open_outlined),
            ),
          ),
          onSubmitted: (_) => _inspectRequest(),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _busy ? null : _inspectRequest,
            icon: const Icon(Icons.account_tree_outlined),
            label: const Text('Исследовать REQ'),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _busy ? null : _inspectDat,
            icon: const Icon(Icons.dataset_outlined),
            label: const Text('Исследовать DAT'),
          ),
        ),
        if (_busy) ...[
          const SizedBox(height: 18),
          const LinearProgressIndicator(),
        ],
        const SizedBox(height: 22),
        const Divider(),
        const SizedBox(height: 12),
        Text('Возможности текущей сборки', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 12),
        const _CapabilityRow(label: 'REQ / TDBREQUEST', state: 'Базовый разбор', good: true),
        const _CapabilityRow(label: 'TPF0 component stream', state: 'Базовый разбор', good: true),
        const _CapabilityRow(label: 'DAT / ClientDataSet', state: 'Только byte probe', good: false),
        const _CapabilityRow(label: 'TEMPLATE / каталог и выбор', state: 'Реализовано, нужна проверка на базе', good: false),
        const _CapabilityRow(label: 'RTF / визуальный предпросмотр', state: 'Через Word, нужна проверка', good: false),
        const _CapabilityRow(label: 'HED / вывод через HighEdit', state: 'Через ActiveX Bridge, проверяется', good: false),
      ]),
    ),
  );

  Widget _templateCatalogCard() => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xFFF5F7FA),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFE0E6EE)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Icon(Icons.description_outlined, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(
            'Макеты из базы данных',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          )),
          if (_catalogBusy)
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        const SizedBox(height: 6),
        Text(_catalogStatus, style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 4, children: [
          FilledButton.tonalIcon(
            onPressed: _catalogBusy ? null : _goToTemplateCatalogRoot,
            icon: const Icon(Icons.cloud_download_outlined),
            label: const Text('Загрузить из базы'),
          ),
          OutlinedButton.icon(
            onPressed: _catalogBusy || _templateParentStack.length <= 1
                ? null : _goToTemplateCatalogParent,
            icon: const Icon(Icons.arrow_upward),
            label: const Text('Назад'),
          ),
        ]),
        if (_templateItems.isNotEmpty) ...[
          const Divider(height: 20),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 300),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: _templateItems.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final item = _templateItems[index];
                final title = item.descriptor.isNotEmpty
                    ? item.descriptor
                    : (item.fileName.isNotEmpty ? item.fileName : 'Без названия');
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    item.isGroup ? Icons.folder_outlined : Icons.description_outlined,
                    color: item.isGroup ? Colors.amber.shade800 : Theme.of(context).colorScheme.primary,
                  ),
                  title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text('ID: ${item.id} · ${item.fileName.isEmpty ? 'имя файла не задано' : item.fileName}'),
                  trailing: Icon(item.isGroup ? Icons.chevron_right : Icons.visibility_outlined),
                  onTap: _catalogBusy ? null : () => _enterTemplateGroup(item),
                );
              },
            ),
          ),
        ],
        if (_openedTemplate != null) ...[
          const Divider(height: 20),
          Text('Выбранный макет', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          SelectableText('TEMPLATE_ID: ${_openedTemplate!.id}'),
          SelectableText('Описание: ${_openedTemplate!.descriptor}'),
          SelectableText('Файл: ${_openedTemplate!.fileName}'),
          SelectableText('Путь: ${_openedTemplate!.filePath}'),
          SelectableText('Таблица контекста: ${_openedTemplate!.tableName.isEmpty ? 'не задана' : _openedTemplate!.tableName}'),
          SelectableText('Локальный запрос: ${_openedTemplate!.localRequestId ?? 0}'),
          SelectableText('Тип папки: ${_openedTemplate!.folderTypeId ?? 0}'),
          SelectableText('HEAD/FOOT: ${_openedTemplate!.headFootId ?? 0}'),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _previewBusy ? null : _prepareTemplatePreview,
              icon: _previewBusy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.preview_outlined),
              label: Text(_previewBusy ? 'Подготовка предпросмотра…' : 'Открыть визуальный предпросмотр'),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _openedTemplate!.filePath.toLowerCase().endsWith('.hed')
                ? 'HED передаётся штатному HighEdit ActiveX через отдельный 32-разрядный процесс. Вычисляемые поля Medialog и отдельные HEAD/FOOT пока не поддерживаются.'
                : 'Для RTF доступен визуальный предпросмотр через Microsoft Word. Динамические поля и данные пациента не вычисляются.',
            style: const TextStyle(color: Colors.blueGrey, fontSize: 12),
          ),
        ],
        if (_templateOpenError != null) ...[
          const SizedBox(height: 8),
          SelectableText(_templateOpenError!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12)),
        ],
      ],
    ),
  );

  Widget _configurationCard() => Container(
    width: double.infinity, padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: const Color(0xFFF5F7FA), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE0E6EE))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [const Icon(Icons.folder_open, size: 20), const SizedBox(width: 8), Expanded(child: Text('Каталог конфигурации', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))), if (_configBusy) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))]),
      const SizedBox(height: 6), Text(_configStatus, style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
      const SizedBox(height: 12), const Text('Каталог с AUTOMEDI.VER', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
      const SizedBox(height: 3), const Text('Medialog / AUTOMEDI.INI', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      SelectableText(_medialogDirectory ?? 'Не выбран', style: const TextStyle(fontSize: 12)),
      Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: _configBusy ? null : _chooseMedialogDirectory, icon: const Icon(Icons.folder_open, size: 18), label: Text(_medialogDirectory == null ? 'Выбрать Medialog' : 'Изменить Medialog'))),
      const SizedBox(height: 3), const Text('BaseFiles / AUTOMEDI.VER', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      SelectableText(_installDirectory ?? 'Не выбран', style: const TextStyle(fontSize: 12)),
      Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: _configBusy ? null : _chooseInstallDirectory, icon: const Icon(Icons.folder_open, size: 18), label: Text(_installDirectory == null ? 'Выбрать BaseFiles' : 'Изменить BaseFiles'))),
      const Divider(height: 28),
      Text('Подключение к базе данных', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      const Text('Сервер и база загружаются из AUTOMEDI.VER. Логин и пароль задаются здесь.', style: TextStyle(color: Colors.blueGrey, fontSize: 11)),
      const SizedBox(height: 12),
      TextField(controller: _serverController, readOnly: true, decoration: const InputDecoration(labelText: 'SQL Server из AUTOMEDI.VER', hintText: r'SERVER\\INSTANCE')),
      const SizedBox(height: 10),
      TextField(controller: _databaseController, readOnly: true, decoration: const InputDecoration(labelText: 'Имя базы данных из AUTOMEDI.VER')),
      const SizedBox(height: 8),
      SwitchListTile.adaptive(contentPadding: EdgeInsets.zero, title: const Text('Windows-аутентификация'), value: _integratedSecurity, onChanged: (value) => setState(() => _integratedSecurity = value)),
      if (!_integratedSecurity) ...[
        const SizedBox(height: 6),
        TextField(controller: _userController, decoration: const InputDecoration(labelText: 'Логин SQL Server', prefixIcon: Icon(Icons.person_outline))),
        const SizedBox(height: 10),
        TextField(controller: _passwordController, obscureText: !_showPassword, decoration: InputDecoration(labelText: 'Пароль SQL Server', prefixIcon: const Icon(Icons.lock_outline), suffixIcon: IconButton(tooltip: _showPassword ? 'Скрыть пароль' : 'Показать пароль', onPressed: () => setState(() => _showPassword = !_showPassword), icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility)))),
      ],
      const Divider(height: 24),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: _allowLegacyTlsLogin,
        onChanged: (value) => setState(() => _allowLegacyTlsLogin = value ?? false),
        title: const Text('Совместимость со старым SQL Server'),
        subtitle: const Text('Включает Managed SNI внутри того же Microsoft.Data.SqlClient и SQL Bridge. Может помочь при сбоях сетевого TLS на Windows; не включает TLS 1.0, если он запрещён политикой Windows.'),
        controlAffinity: ListTileControlAffinity.leading,
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: _encryptConnection,
        onChanged: (value) => setState(() => _encryptConnection = value ?? false),
        title: const Text('Шифровать соединение'),
        subtitle: const Text('Encrypt. Включает шифрование канала SQL Server.'),
        controlAffinity: ListTileControlAffinity.leading,
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: _trustServerCertificate,
        onChanged: (value) => setState(() => _trustServerCertificate = value ?? false),
        title: const Text('Доверять сертификату сервера'),
        subtitle: const Text('TrustServerCertificate. Пропускает проверку цепочки сертификата. Используй только для доверенного сервера.'),
        controlAffinity: ListTileControlAffinity.leading,
      ),
      const SizedBox(height: 8),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: SelectableText(
              _connectionStatus,
              style: TextStyle(
                fontSize: 12,
                color: _connectionStatus.startsWith('Ошибка')
                    ? Theme.of(context).colorScheme.error
                    : Colors.blueGrey,
              ),
            ),
          ),
          if (_connectionStatus.startsWith('Ошибка'))
            IconButton(
              tooltip: 'Копировать текст ошибки',
              visualDensity: VisualDensity.compact,
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _connectionStatus));
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Текст ошибки скопирован')),
                );
              },
              icon: const Icon(Icons.copy_outlined, size: 18),
            ),
        ],
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: OutlinedButton.icon(onPressed: _connectionBusy ? null : _saveConnectionSettings, icon: const Icon(Icons.save_outlined), label: const Text('Сохранить'))),
        const SizedBox(width: 8),
        Expanded(child: FilledButton.icon(onPressed: _connectionBusy ? null : _testDatabaseConnection, icon: _connectionBusy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.wifi_tethering), label: const Text('Проверить'))),
      ]),
      const SizedBox(height: 6),
      const Text('Пароль хранится в зашифрованном виде средствами Windows DPAPI и доступен только текущей учётной записи Windows.', style: TextStyle(color: Colors.blueGrey, fontSize: 10)),
    ]),
  );

  Widget _results() => Card(
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Результат анализа', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
          if (_details.isNotEmpty || _error != null) ...[
            IconButton(
              tooltip: 'Копировать весь результат',
              onPressed: _copyResult,
              icon: const Icon(Icons.copy_all_outlined),
            ),
            IconButton(
              tooltip: 'Очистить результат',
              onPressed: () => setState(() { _details = {}; _runs = []; _error = null; _status = 'Ожидание файла'; }),
              icon: const Icon(Icons.close),
            ),
          ],
        ]),
        const SizedBox(height: 8),
        Text(_status, style: TextStyle(color: _error == null ? Colors.blueGrey : Theme.of(context).colorScheme.error)),
        const SizedBox(height: 18),
        if (_error != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Theme.of(context).colorScheme.errorContainer, borderRadius: BorderRadius.circular(12)),
            child: SelectableText(_error!, style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
          )
        else if (_details.isEmpty)
          Expanded(child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.description_outlined, size: 54, color: Colors.blueGrey.shade200),
            const SizedBox(height: 12),
            const Text('Здесь появится структура выбранного файла'),
            const SizedBox(height: 4),
            const Text('Результаты можно выделять и копировать.', style: TextStyle(color: Colors.blueGrey)),
          ])))
        else
          Expanded(child: ListView(children: [
            ..._details.entries.map((entry) => _detailRow(entry.key, entry.value)),
            if (_runs.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text('Найденные текстовые фрагменты', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              ..._runs.map((run) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 76, child: Text('0x${run.offset.toRadixString(16)}', style: const TextStyle(fontFamily: 'monospace', color: Colors.blueGrey))),
                  Expanded(child: SelectableText(run.value, style: const TextStyle(fontFamily: 'monospace'))),
                ]),
              )),
            ],
          ])),
      ]),
    ),
  );

  Widget _detailRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 142, child: Text(label, style: const TextStyle(color: Colors.blueGrey))),
      Expanded(child: SelectableText(value, style: const TextStyle(fontWeight: FontWeight.w500))),
    ]),
  );

  Widget _footer() => Row(children: [
    const Icon(Icons.info_outline, size: 16, color: Colors.blueGrey),
    const SizedBox(width: 8),
    const Expanded(child: Text('Добавлен каталог TEMPLATE, предпросмотр RTF и вывод HED через штатный HighEdit ActiveX. Динамические поля пока не поддерживаются.', style: TextStyle(color: Colors.blueGrey, fontSize: 12))),
    Text('v0.1.0', style: TextStyle(color: Colors.blueGrey.shade500, fontSize: 12)),
  ]);
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(color: const Color(0xFFE8EFF8), borderRadius: BorderRadius.circular(30)),
    child: Text(label, style: const TextStyle(color: Color(0xFF315D91), fontSize: 12, fontWeight: FontWeight.w600)),
  );
}

class _CapabilityRow extends StatelessWidget {
  const _CapabilityRow({required this.label, required this.state, required this.good});
  final String label;
  final String state;
  final bool good;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(children: [
      Icon(good ? Icons.check_circle_outline : Icons.pending_outlined, size: 18, color: good ? Colors.green.shade700 : Colors.orange.shade700),
      const SizedBox(width: 9),
      Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
      Text(state, style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade600)),
    ]),
  );
}
