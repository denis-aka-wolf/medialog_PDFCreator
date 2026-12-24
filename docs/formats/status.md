# Реестр форматов и статус

Статусы относятся к реализации в этом репозитории, а не к объёму обратного исследования в MyMed.

| Формат/сценарий | Вход | Что известно по исходникам | Реализация здесь |
|---|---|---|---|
| Статический запрос | REQ + DAT + R<ID> | TPF0, TDBRequest/TDBCache, ClientDataSet | Частично: cursor, оболочка TDBREQUEST, generic TPF0 reader и CLI inspect; DAT не декодируется |
| RPTGEN | RPT + связанные ресурсы | TRptGen/TRptSource, Formula One pipeline | Не начата |
| FastReport | FR3 | В MyMed обнаружена конфигурация FastReport 4.12, контекст, ADO и PDF exporter | Не начата |
| TEMPLATE письма | RTF/HED + запись TEMPLATE и ресурсы | TLetterFieldParser, worker registry, Expr worker | Не начата |
| Пакетные запросы | batch definition + параметры/контексты | TBatchReportProcessor/TBatchRptGen и отдельные FR batch adapters | Не начата |

## Реализация в текущем репозитории

- `TDbRequestEnvelope` разбирает наблюдавшуюся 20-байтовую оболочку и проверяет длину payload.
- `Tpf0Reader` декодирует класс/имя компонента, свойства, коллекции и Delphi value tags 0–21; ANSI-строки сохраняются без потери исходных байтов.
- `inspect --input` выводит generic JSON dump REQ/R<ID>.
- Настоящие fixtures: `ext_query_org.req`, `ext_query_org.r1`, `ext_query_org.dat` (Base64).
- Подготовлены тесты REQ/R1, включая проверку UTF-16 title. Dart SDK в рабочей среде отсутствует, поэтому тесты не запускались.

## Важные границы

- TEMPLATE писем не смешивать с PR_TEMPLATES лекарственных назначений.
- FastReport и RPTGEN являются разными движками.
- Наличие внутренних Delphi функций не означает, что они доступны как COM API.
- Не считать формульную функцию экспорта PDF подтверждённой, если её наличие не доказано в основном Automedi.
- Не выполнять неизвестный SQL без явной политики безопасности и контекста прав.

## Источники исследования

Исходный репозиторий: denis-aka-wolf/MyMed.

Ключевые файлы:
- Medialog/Automedi.exe_/st_query.pas
- Medialog/Automedi.exe_/Template.pas
- Medialog/Automedi.exe_/BatchClassesPMT.pas
- Medialog/Automedi.exe_/RGen.pas
- Medialog/Automedi.exe_/RepF1.pas
- Medialog/Automedi.exe_/_Unit406.pas
- Medialog/Automedi.exe_/_Unit813.pas
- Medialog/Automedi.exe_/_Unit1856.pas
- BaseFiles/DBKERNEL/STAT/ext_query_org.req
- BaseFiles/DBKERNEL/STAT/ext_query_org.dat
- BaseFiles/DBKERNEL/STAT/ext_query_org.r1

Эти файлы следует проверять по текущей версии MyMed перед реализацией соответствующего декодера.
