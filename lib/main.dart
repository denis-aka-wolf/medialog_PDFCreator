import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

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
      final result = await TemplateRenderService(
        configDirectory: options.configDirectory ?? preferences.getString('install_directory'),
        dbAccessFile: options.dbAccessFile ?? preferences.getString('dbaccess_file'),
      ).render(source: options.source!, outputPath: options.outputPath!);
      await writeLog('SUCCESS: PDF_CREATED=${result.outputPath}; pages=${result.pageCount}');
      try {
        stdout.writeln('PDF_CREATED=${result.outputPath}');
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
  const StartupOptions({this.source, this.outputPath, this.configDirectory, this.dbAccessFile});

  final DocumentSourceRef? source;
  final String? outputPath;
  final String? configDirectory;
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
  bool _busy = false;
  String? _installDirectory;
  String? _dbAccessFile;
  String _configStatus = 'Проверка конфигурации…';
  bool _configBusy = false;
  String _status = 'Ожидание файла';
  String? _error;
  Map<String, String> _details = {};
  List<DatPrintableRun> _runs = [];

  @override
  void initState() {
    super.initState();
    _initializeConfiguration();
  }

  Future<void> _initializeConfiguration() async {
    setState(() => _configBusy = true);
    try {
      final preferences = await SharedPreferences.getInstance();
      final savedInstall = preferences.getString('install_directory');
      final savedDbAccess = preferences.getString('dbaccess_file');
      String? install;
      if (widget.startupOptions.configDirectory?.isNotEmpty == true &&
          await File(p.join(widget.startupOptions.configDirectory!, 'AUTOMEDI.VER')).exists()) {
        install = widget.startupOptions.configDirectory;
      } else if (savedInstall != null &&
          await File(p.join(savedInstall, 'AUTOMEDI.VER')).exists()) {
        install = savedInstall;
      } else {
        final current = Directory.current.path;
        for (final candidate in [current, p.dirname(current)]) {
          if (await File(p.join(candidate, 'AUTOMEDI.VER')).exists()) {
            install = candidate;
            break;
          }
        }
      }
      String? dbAccess = savedDbAccess;
      if (dbAccess == null || !await File(dbAccess).exists()) {
        for (final root in [if (install != null) install, Directory.current.path, p.dirname(Directory.current.path)]) {
          final candidate = p.join(root, 'dbaccess.ini');
          if (await File(candidate).exists()) { dbAccess = candidate; break; }
        }
      }
      if (install != null) await preferences.setString('install_directory', install);
      if (dbAccess != null) await preferences.setString('dbaccess_file', dbAccess);
      if (!mounted) return;
      setState(() { _installDirectory = install; _dbAccessFile = dbAccess; _configStatus = _configurationSummary(); });
      if (install == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _promptForInstallDirectory(); });
      }
    } catch (error) {
      if (mounted) setState(() => _configStatus = 'Ошибка проверки: $error');
    } finally {
      if (mounted) setState(() => _configBusy = false);
    }
  }

  String _configurationSummary() {
    if (_installDirectory == null) return 'Каталог приложения не выбран';
    if (_dbAccessFile == null) return 'AUTOMEDI.VER найден, dbaccess.ini не подключён';
    return 'Оба файла выбраны';
  }

  Future<void> _promptForInstallDirectory() async {
    final choose = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Не найден AUTOMEDI.VER'),
      content: const Text('Выберите каталог, в котором находится AUTOMEDI.VER. Этот путь можно будет изменить в настройках в любой момент.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Позже')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Выбрать каталог')),
      ],
    ));
    if (choose == true) await _chooseInstallDirectory();
  }

  Future<void> _chooseInstallDirectory() async {
    final selected = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Выберите каталог с AUTOMEDI.VER',
      initialDirectory: _installDirectory ?? Directory.current.path,
    );
    if (selected == null) return;
    if (!await File(p.join(selected, 'AUTOMEDI.VER')).exists()) {
      if (mounted) setState(() => _configStatus = 'В выбранном каталоге нет AUTOMEDI.VER');
      return;
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('install_directory', selected);
    var dbAccess = _dbAccessFile;
    if (dbAccess == null || !await File(dbAccess).exists()) {
      for (final root in [selected, p.dirname(selected)]) {
        final candidate = p.join(root, 'dbaccess.ini');
        if (await File(candidate).exists()) { dbAccess = candidate; break; }
      }
      if (dbAccess != null) await preferences.setString('dbaccess_file', dbAccess);
    }
    if (mounted) setState(() { _installDirectory = selected; _dbAccessFile = dbAccess; _configStatus = _configurationSummary(); });
  }

  Future<void> _chooseDbAccessFile() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Подключить внешний dbaccess.ini', type: FileType.custom,
      allowedExtensions: ['ini'],
      initialDirectory: _dbAccessFile == null ? _installDirectory : p.dirname(_dbAccessFile!),
      withData: false,
    );
    final selected = result?.files.single.path;
    if (selected == null) return;
    if (p.basename(selected).toLowerCase() != 'dbaccess.ini') {
      if (mounted) setState(() => _configStatus = 'Выберите именно файл dbaccess.ini');
      return;
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('dbaccess_file', selected);
    if (mounted) setState(() { _dbAccessFile = selected; _configStatus = _configurationSummary(); });
  }

  Future<void> _disconnectDbAccessFile() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove('dbaccess_file');
    if (mounted) setState(() { _dbAccessFile = null; _configStatus = _configurationSummary(); });
  }

  @override
  void dispose() {
    _pathController.dispose();
    super.dispose();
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
        const SizedBox(height: 22),
        Text('Входной файл', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        const Text('Укажи путь к локальному файлу REQ или DAT. Анализ выполняется на этом компьютере.'),
        const SizedBox(height: 20),
        TextField(
          controller: _pathController,
          enabled: !_busy,
          decoration: const InputDecoration(
            labelText: 'Путь к файлу',
            hintText: r'C:\Data\query.req',
            prefixIcon: Icon(Icons.folder_open_outlined),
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
        const _CapabilityRow(label: 'TEMPLATE / SQL lookup', state: 'Код добавлен, не проверено', good: false),
        const _CapabilityRow(label: 'RTF to PDF', state: 'Требует Microsoft Word, не проверено', good: false),
        const _CapabilityRow(label: 'HED / dynamic fields', state: 'Ещё не поддерживается', good: false),
      ]),
    ),
  );

  Widget _configurationCard() => Container(
    width: double.infinity, padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: const Color(0xFFF5F7FA), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE0E6EE))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [const Icon(Icons.settings_ethernet, size: 20), const SizedBox(width: 8), Expanded(child: Text('Подключение к базе', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))), if (_configBusy) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))]),
      const SizedBox(height: 6), Text(_configStatus, style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
      const SizedBox(height: 12), const Text('Каталог с AUTOMEDI.VER', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
      const SizedBox(height: 3), SelectableText(_installDirectory ?? 'Не выбран', style: const TextStyle(fontSize: 12)),
      Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: _configBusy ? null : _chooseInstallDirectory, icon: const Icon(Icons.folder_open, size: 18), label: Text(_installDirectory == null ? 'Выбрать каталог' : 'Изменить каталог'))),
      const Divider(height: 16), const Text('Файл подключения dbaccess.ini', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
      const SizedBox(height: 3), SelectableText(_dbAccessFile ?? 'Не подключён', style: const TextStyle(fontSize: 12)),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        if (_dbAccessFile != null) TextButton(onPressed: _disconnectDbAccessFile, child: const Text('Отключить')),
        TextButton.icon(onPressed: _configBusy ? null : _chooseDbAccessFile, icon: const Icon(Icons.attach_file, size: 18), label: Text(_dbAccessFile == null ? 'Подключить файл' : 'Заменить файл')),
      ]),
      const Text('Оба пути сохраняются на этом компьютере. Пароль не отображается в интерфейсе.', style: TextStyle(color: Colors.blueGrey, fontSize: 11)),
    ]),
  );

  Widget _results() => Card(
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Результат анализа', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
          if (_details.isNotEmpty) IconButton(
            tooltip: 'Очистить результат',
            onPressed: () => setState(() { _details = {}; _runs = []; _error = null; _status = 'Ожидание файла'; }),
            icon: const Icon(Icons.close),
          ),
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
    const Expanded(child: Text('Добавлен базовый путь статических RTF-шаблонов. Его совместимость ещё не проверена на реальной базе; HED и вычисляемые поля не поддерживаются.', style: TextStyle(color: Colors.blueGrey, fontSize: 12))),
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
