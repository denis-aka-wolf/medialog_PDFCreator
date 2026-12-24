# Статические запросы Медиалога: спецификация импорта

**Статус:** внешний контейнер и базовый generic reader TPF0 реализованы; mapper и DAT reader ещё не реализованы.

## Файловый комплект

Статический запрос может включать:
- REQ: ресурс с внешней оболочкой TDBREQUEST, внутри которой расположен Delphi component stream TPF0 с объектом TDBRequest;
- DAT: бинарный файл TClientDataSet; штатные вызовы LoadFromFile/SaveToFile подтверждены в `st_query.pas`, первичный анализ вынесен в [`client-dataset-dat.md`](client-dataset-dat.md);
- R<ID>: дополнительные сериализованные ресурсы. Нельзя считать каждый такой ресурс простым строковым параметром: проверенный R1 также содержит TDBRequest.

В дереве исходного проекта MyMed есть контрольный набор:
- BaseFiles/DBKERNEL/STAT/ext_query_org.req
- BaseFiles/DBKERNEL/STAT/ext_query_org.dat
- BaseFiles/DBKERNEL/STAT/ext_query_org.r1

Файлы нужно читать как бинарные данные. Текстовый просмотр и поиск строк не являются полноценным декодированием. В двух проверенных ресурсах REQ/R1 первые 20 байт образуют внешнюю оболочку: 3-байтовый префикс FF 0A 00, 10-байтовая сигнатура TDBREQUEST, нулевой терминатор, 2 непрозрачных байта-маркера и 32-битная little-endian длина payload. По объявленной длине точно совпадает остаток файла. Payload начинается с TPF0. Семантика префикса и двух marker-байтов пока не установлена; парсер сохраняет их как opaque values.

## Подтверждённая сторона Automedi

В Medialog/Automedi.exe_/st_query.pas форма TfStatQuery содержит опубликованные компоненты Request:TDBRequest и Cache:TDBCache, а также наборы данных для таблиц, полей, SELECT, UNION и фильтров.

В обработчике генерации SQL прослеживается путь через внутренние процедуры компиляции к TDBRequest.CompiledSQL и TDBCache. Запуск отчёта является отдельным маршрутом и передаёт управление в TRptGen/TRptSource и Formula One. Следовательно, запрос и механизм визуализации отчёта должны быть независимыми подсистемами.

В декомпиляции загрузки дополнительных ресурсов прослеживается разрешение связанного ID и загрузка R<ID>. Для DAT обнаружена загрузка через TCustomClientDataSet.LoadFromFile. При переносе необходимо проверить точные вызовы и структуру конкретного fixture, а не обобщать поведение по одному адресу.

## Модель компонентов из request.pas

По декларациям Automedi в request.pas подтверждены следующие типы:

- TDBRequest: Select, From, Where, Group, Order, Params, SQL, CompiledSQL, Compiled, AutoJoin, SelectMode, UpdateMode, PacketRecords, ParentPacketRecords, Cached, CacheAlias, Distinct, JoinOptimization, ViewName, ViewTitle, DBVersion, SplitWhereToUnion, AutoCreateLinks, EmptyOnVoidFilter, IgnoreDataSubSets, NoLock, GroupHint, UnionHint, JoinHint и другие поля, часть которых пока обозначена только смещениями.
- TRequestSection: коллекционная база секций.
- TSelectSection, TFromSection, TWhereSection, TGroupSection, TOrderSection: специализированные коллекции.
- TRequestItem: базовый элемент коллекции с Enabled и Union; поля fC/f10/f1C пока не интерпретированы.
- TPrmRequestItem: наследник с TParams и переопределённым SetText.
- TSelectItem: Origin, Alias, Size, Title, ExprOrg, IsExpr, DataType, DisplayMode, ConvertCurrency, UseInTempTableResult.
- TFromItem: Updates, Alias, MasterTable, MasterFields, JoinExpr, JoinOperator, IgnoreMask, JoinHint, DataSubSetCode, TableHint.
- TWhereItem: Group, Origin, IsHaving.
- TOrderItem: Desc.
- TGroupItem: Origin.

Это инвентарь полей классов по декомпилированным объявлениям, а не утверждение, что каждое поле сериализуется в каждом REQ. Для точного mapper-а нужно отдельно сопоставить опубликованные свойства с реальными потоками TPF0.

## SQL-компиляция

В MyMed имеется отдельное исследование TDBRequest compiler: docs/reverse-engineering/41-request-sql-compiler.md. В нём зафиксировано:
- TDBRequest.SetCompiled запускает компиляцию структурированных секций;
- результат переносится в TLightQuery.SQL, а параметры переносятся отдельно в TLightQuery.Params;
- при пустом SELECT может добавляться *;
- пустой FROM является ошибкой;
- компилятор обрабатывает ветви FROM, WHERE, GROUP BY, HAVING, ORDER BY и может объединять варианты через UNION ALL;
- на результат влияют AutoJoin, SplitWhereToUnion, SelectMode, UpdateMode, hints, макросы и hooks.

Это не означает, что весь compiler уже перенесён в Dart. Реализация должна быть проверена на сохранённых запросах и итоговом SQL, полученном штатным Медиалогом.

## Требования к Dart importer

Импортёр должен состоять из отдельных уровней:

1. Binary reader: чтение байтов, контроль границ, кодировок и ошибок. В этом репозитории уже добавлен bounds-checked ByteCursor и начальный парсер наблюдавшейся оболочки TDBREQUEST.
2. Delphi TPF0 reader: generic object/property stream, включая коллекции и типизированные значения. Базовый reader реализован в `lib/src/formats/tpf0_reader.dart`; он возвращает generic tree, не создавая классы Automedi.
3. Typed TDBRequest mapper: отображение свойств потока в типизированную модель, неизвестные свойства сохраняются.
4. ClientDataSet reader: чтение метаданных полей, типов, записей, NULL и бинарных значений из DAT.
5. Resource resolver: связывание R<ID> с соответствующими полями/ссылками запроса.
6. SQL compiler/runtime: отдельная задача после того, как импортёр воспроизводимо декодирует fixture.

Каждый уровень должен иметь golden byte fixtures и тесты на обрезанные/повреждённые потоки. Неизвестный тип свойства должен приводить к диагностике с offset и контекстом, а не к молчаливому пропуску.

## Что пока не доказано

- Полная грамматика всех вариантов TPF0, используемых в REQ и R<ID>; текущий reader покрывает подтверждённые типы значений и коллекций из контрольного fixture.
- Полная карта классов и опубликованных свойств TDBRequest.
- Все типы/версии ClientDataSet DAT и их типы полей.
- Полный граф ссылок на ресурсы и все случаи R<ID>.
- Полная семантика всех параметров и фильтров.
- Полная эквивалентность SQL-компилятора в Dart.

## Реализовано в этом репозитории

- ByteCursor: little-endian uint8/uint16/uint32/int32, чтение диапазонов, seek/skip, null-terminated bytes и контроль границ.
- TDbRequestEnvelope: проверяет наблюдавшуюся внешнюю оболочку, размер payload и сигнатуру TPF0; сохраняет непрозрачные поля заголовка.\n- Tpf0Reader: читает заголовок TPF0, класс/имя компонента, свойства и коллекции; поддерживает Delphi value tags 0–21, включая ANSI/UTF-8/UTF-16 строки, числовые типы, binary, set и collection. ANSI-строки сохраняются как исходные байты, поскольку code page конкретной установки ещё не установлена; Extended сохраняется как raw bytes.\n- Добавлен настоящий публичный fixture `ext_query_org.req` в Base64 и тест ожидаемой структуры: 8 SELECT, 3 FROM, 2 WHERE, свойства и значения элементов; для R1 проверяется также UTF-16 title.

TPF0 reader покрывает наблюдавшийся формат; для настоящих REQ и R1 fixtures подготовлены тесты ожидаемых полей и количества элементов. Тесты пока не запускались, поскольку Dart SDK в рабочей среде отсутствует. Это ещё не полный импортёр: неизвестные application-level поля не сопоставлены с типами Automedi, DAT не декодируется, а корректность Dart-тестов не подтверждена запуском, поскольку Dart SDK в среде отсутствует.

## Первый критерий готовности импортёра

Для ext_query_org.req, ext_query_org.dat и ext_query_org.r1 Dart tool должен вывести структурированный dump, совпадающий с наблюдаемой структурой объектов Delphi, включая классы, имена свойств, типы значений, вложенность и связи ресурсов. Только после этого можно начинать полноценное исполнение запроса.
