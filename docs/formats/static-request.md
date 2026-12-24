# Спецификация статических запросов

**Статус:** внешний контейнер, generic reader TPF0 и typed TDBRequest mapper реализованы для проверенных форм; DAT доступен только для byte-level probe, полный reader не реализован.

## Файловый комплект

Статический запрос может включать:
- REQ: ресурс с внешней оболочкой TDBREQUEST, внутри которой расположен component stream TPF0 с объектом TDBRequest;
- DAT: бинарный файл ClientDataSet; первичная структура заголовка описана в [спецификации DAT](client-dataset-dat.md);
- R<ID>: дополнительные сериализованные ресурсы. Каждый ресурс следует проверять по сигнатуре и содержимому: он может содержать самостоятельный объект TDBRequest.

Контрольные бинарные образцы находятся в `test/fixtures/`. Файлы нужно читать как бинарные данные. Текстовый просмотр и поиск строк не являются полноценным декодированием.

В проверенных ресурсах REQ/R1 первые 20 байт образуют внешнюю оболочку: 3-байтовый префикс FF 0A 00, 10-байтовая сигнатура TDBREQUEST, нулевой терминатор, 2 непрозрачных байта-маркера и 32-битная little-endian длина payload. По объявленной длине точно совпадает остаток файла. Payload начинается с TPF0. Семантика префикса и двух marker-байтов пока не установлена; парсер сохраняет их как opaque values.

## Модель запроса

Корневой объект TDBRequest содержит секции Select, From, Where, Group, Order и Params, а также настройки компиляции и выполнения.

Для типизированной модели предусмотрены следующие сущности:
- TDBRequest: Select, From, Where, Group, Order, Params, SQL, CompiledSQL, Compiled, AutoJoin, SelectMode, UpdateMode, PacketRecords, ParentPacketRecords, Cached, CacheAlias, Distinct, JoinOptimization, ViewName, ViewTitle, DBVersion, SplitWhereToUnion, AutoCreateLinks, EmptyOnVoidFilter, IgnoreDataSubSets, NoLock, GroupHint, UnionHint, JoinHint и другие свойства.
- TRequestSection: базовая коллекция секций.
- TSelectSection, TFromSection, TWhereSection, TGroupSection, TOrderSection: специализированные коллекции.
- TRequestItem: базовый элемент коллекции с Enabled и Union.
- TPrmRequestItem: элемент параметров с TParams и SetText.
- TSelectItem: Origin, Alias, Size, Title, ExprOrg, IsExpr, DataType, DisplayMode, ConvertCurrency, UseInTempTableResult.
- TFromItem: Updates, Alias, MasterTable, MasterFields, JoinExpr, JoinOperator, IgnoreMask, JoinHint, DataSubSetCode, TableHint.
- TWhereItem: Group, Origin, IsHaving.
- TOrderItem: Desc.
- TGroupItem: Origin.

Это рабочая карта свойств для построения typed mapper-а. Не каждое свойство обязано присутствовать в каждом файле. Неизвестные свойства должны сохраняться, а не отбрасываться.

## SQL-компиляция

Модель запроса разделяет декларативные секции и результирующий SQL:
- компиляция структурированных секций формирует SQL;
- параметры передаются отдельно от текста SQL;
- при пустом SELECT может добавляться `*`;
- пустой FROM является ошибкой;
- поддерживаются ветви FROM, WHERE, GROUP BY, HAVING, ORDER BY и варианты UNION ALL;
- на результат могут влиять AutoJoin, SplitWhereToUnion, SelectMode, UpdateMode, hints, макросы и hooks.

Полная семантика всех режимов и правил компиляции ещё не реализована. Любой SQL compiler должен быть проверен на наборе контрольных запросов и сравнении итогового SQL.

## Требования к importer

Импортёр состоит из отдельных уровней:

1. Binary reader: чтение байтов, контроль границ, кодировок и ошибок. Реализован bounds-checked ByteCursor и парсер внешней оболочки TDBREQUEST.
2. TPF0 reader: generic object/property stream, включая коллекции и типизированные значения. Базовый reader реализован в `lib/src/formats/tpf0_reader.dart`; он возвращает generic tree.
3. Typed TDBRequest mapper: отображение свойств потока в типизированную модель, неизвестные свойства сохраняются. Базовый mapper реализован в `lib/src/formats/tdb_request.dart`.
4. ClientDataSet reader: чтение метаданных полей, типов, записей, NULL и бинарных значений из DAT.
5. Resource resolver: связывание R<ID> с соответствующими полями/ссылками запроса.
6. SQL compiler/runtime: отдельный уровень после того, как импортёр воспроизводимо декодирует контрольные файлы.

Каждый уровень должен иметь golden byte fixtures и тесты на обрезанные/повреждённые потоки. Неизвестный тип свойства должен приводить к диагностике с offset и контекстом, а не к молчаливому пропуску.

## Что пока не доказано

- Полная грамматика всех вариантов TPF0, используемых в REQ и R<ID>; текущий reader покрывает подтверждённые типы значений и коллекций из контрольных fixtures.
- Полная карта классов и свойств TDBRequest.
- Все типы/версии ClientDataSet DAT и типы его полей.
- Полный граф ссылок на ресурсы и все случаи R<ID>.
- Полная семантика параметров и фильтров.
- Полная эквивалентность SQL-компилятора.

## Текущая реализация

- ByteCursor: little-endian uint8/uint16/uint32/int32, чтение диапазонов, seek/skip, null-terminated bytes и контроль границ.
- TDbRequestEnvelope: проверяет внешнюю оболочку, размер payload и сигнатуру TPF0; сохраняет непрозрачные поля заголовка.
- Tpf0Reader: читает заголовок TPF0, класс/имя компонента, свойства и коллекции; поддерживает типизированные значения, включая строки, числа, binary, set и collection.
- - Typed mapper: выделяет Select/From/Where/Group/Order и Params, сохраняя исходные свойства.
- DAT probe: показывает opaque header bytes и printable ASCII runs; не декодирует схему или записи.
- Подготовлены тесты на контрольных REQ/R1/DAT fixtures, включая проверку UTF-16 title и сохранение ANSI bytes.

Тесты пока не запускались, поскольку Dart SDK в рабочей среде отсутствует. Это ещё не полный импортёр: DAT не декодируется, ресурсы R<ID> не разрешаются автоматически, а SQL не компилируется и не выполняется.

## Критерий готовности импортёра

Для контрольного REQ, DAT и R<ID> инструмент должен вывести структурированный dump, совпадающий с ожидаемой моделью объектов, включая классы, имена свойств, типы значений, вложенность и связи ресурсов. Только после этого можно начинать полноценное исполнение запроса.
