# ClientDataSet DAT: спецификация формата

**Статус:** исследованы заголовок и набор строк одного контрольного файла; бинарная грамматика DAT пока не восстановлена.

## Назначение

DAT используется как бинарное представление набора данных ClientDataSet. Это отдельный формат, не являющийся потоком TPF0.

## Контрольный файл

Контрольный образец: `test/fixtures/sample-dataset.dat.base64`.

Наблюдаемые параметры декодированного файла:

- размер: 1207 байт;
- первые 4 байта: `96 19 E0 BD`;
- следующие 4 байта: `01 00 00 00`;
- следующие 4 байта: `18 00 00 00`;
- следующие 4 байта: `35 00 00 00`.

Эти значения пока записаны как наблюдаемые поля заголовка. Их точная семантика (версия, число полей, размер записи, число записей или иные параметры) не установлена.

В потоке встречаются имена полей и метаданных, в том числе `SHOW`, `FILTER_ID`, `GROUP_ID`, `SUB_ID`, `SGROUP_ID`, `GROUP_TITLE`, `SUB_TITLE`, `TABLE_ALIAS`, `REQUEST`, `FILTER_LIST`, `FILTER_KIND`, `FILTER_SOURCE`, `PRM_NAME`, `REFERENCE`, `TYPE`, `F1`, `F2`, `TABLE_NAME`, `NAME`, `LOOKUP_TABLE`, `ALIAS`, `GLOBAL`, `HIDDEN`, `GLOBAL_ID`, `ORDER`, `DEF_VALUE`, `FTYPE`, `EXPR`, `USE_TIME`, `SPLIT_CTRL`, `YEAR4`, `AGGREGATE`, `REQUIRED`, `CONV`, `DOC_FILE`, `DEF_FILTER_KIND`, `BASE_FILTER`, `USE_IN_JOIN`, `CLASS_ID`, `LEVEL`, `DATA_SUBSET_CODE`. Это строки, найденные в байтовом потоке, а не готовая карта столбцов или их типов.

## Следующие задачи для DAT reader

1. Сопоставить последовательность descriptor-ов с моделью полей набора данных.
2. Установить границы и смысл каждого field descriptor, включая тип, размер, flags и имя.
3. Разобрать record block, NULL bitmap, variable-length values, memo/blob references и индексы.
4. Сравнить чтение нескольких DAT файлов разных размеров и структур.
5. Проверить совместимость с различными версиями формата.

## Fixtures

- `test/fixtures/sample-dataset.dat.base64` — контрольный DAT в текстовой Base64-обёртке.
- Fixture пока не подключён к декодирующему тесту, поскольку DAT reader ещё не написан.
