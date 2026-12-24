# ClientDataSet DAT: исследование формата

**Статус:** установлен штатный механизм чтения/записи и исследован заголовок одного реального файла; бинарная грамматика DAT пока не восстановлена.

## Подтверждённое использование в Automedi

В `Medialog/Automedi.exe_/st_query.pas` обнаружены прямые вызовы:

- `TCustomClientDataSet.SaveToFile` для `TfStatQuery.TFilters` (поле формы по смещению `+0x514)); путь строится через helper `007ECCAC` с расширением `.dat`.
- `TCustomClientDataSet.LoadFromFile` для временного `TClientDataSet`, создаваемого в `sub_007ECF24`; путь строится тем же helper и расширением `.dat`.
- Есть ещё отдельный путь загрузки `.dat` в другой `TClientDataSet` в районе `sub_007ED4xx`.

Таким образом, DAT в комплекте статического запроса связан с сериализацией Borland/Delphi `TClientDataSet`, а не с TPF0. Вызов SaveToFile/LoadFromFile подтверждён исходным листингом. Полный алгоритм формата находится в реализации MIDAS/ClientDataSet runtime, а не в пользовательском коде `st_query.pas`.

## Контрольный файл

Публичный fixture: `BaseFiles/DBKERNEL/STAT/ext_query_org.dat`.

Наблюдаемые параметры:

- размер: 1207 байт;
- первые 4 байта: `96 19 E0 BD`;
- следующие 4 байта: `01 00 00 00`;
- следующие 4 байта: `18 00 00 00`;
- следующие 4 байта: `35 00 00 00`.

Эти значения пока записаны как наблюдаемые поля заголовка. Их точная семантика (версия, число полей, размер записи, число записей или иные параметры) не объявляется установленной без сопоставления с документацией/реализацией соответствующей версии MIDAS или дополнительными файлами.

В потоке встречаются имена полей и метаданных, в том числе `SHOW`, `FILTER_ID`, `GROUP_ID`, `SUB_ID`, `SGROUP_ID`, `GROUP_TITLE`, `SUB_TITLE`, `TABLE_ALIAS`, `REQUEST`, `FILTER_LIST`, `FILTER_KIND`, `FILTER_SOURCE`, `PRM_NAME`, `REFERENCE`, `TYPE`, `F1`, `F2`, `TABLE_NAME`, `NAME`, `LOOKUP_TABLE`, `ALIAS`, `GLOBAL`, `HIDDEN`, `GLOBAL_ID`, `ORDER`, `DEF_VALUE`, `FTYPE`, `EXPR`, `USE_TIME`, `SPLIT_CTRL`, `YEAR4`, `AGGREGATE`, `REQUIRED`, `CONV`, `DOC_FILE`, `DEF_FILTER_KIND`, `BASE_FILTER`, `USE_IN_JOIN`, `CLASS_ID`, `LEVEL`, `DATA_SUBSET_CODE`. Это строки, найденные в байтовом потоке, а не ещё готовая карта столбцов или их типов.

## Следующие задачи для DAT reader

1. Сопоставить последовательность descriptor-ов в файле с опубликованными persistent fields из DFM/класса формы.
2. Установить границы и смысл каждого field descriptor, включая тип, размер, flags и имя.
3. Разобрать record block, NULL bitmap, variable-length values, memo/blob references и индексы.
4. Сравнить чтение с реальным `TClientDataSet.LoadFromFile` в Automedi, используя несколько DAT файлов разных размеров и структур.
5. Не считать текущий файл репрезентативным для всех версий DAT: проверить набор из `BaseFiles/DBKERNEL/STAT`.

## Fixtures в Dart-проекте

- `test/fixtures/ext_query_org.dat.base64` — исходный публичный DAT в текстовой Base64-обёртке для переносимого хранения.
- Этот fixture пока не подключён к декодирующему тесту, поскольку DAT reader ещё не написан.
