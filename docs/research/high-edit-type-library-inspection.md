# Исследование COM Type Library HighEdit

## Назначение

SQL Bridge содержит диагностическую операцию `inspectTypeLib`. Она читает COM Type Library через штатный Windows API `LoadTypeLibEx` и возвращает описания типов, методов и переменных: GUID интерфейсов, DISPID, invocation kind, calling convention, тип результата, параметры, свойства и константные/переменные члены с их флагами.

Операция не загружает ActiveX control, не регистрирует OCX и не подключается к SQL Server. Поэтому её можно выполнить в текущем x64 Bridge без попытки загрузить x86 `H5OCX32.OCX` в процесс.

## Запуск в Windows

Положить `H5OCX32.TLB` в доступный каталог. Из каталога с опубликованным `PdfCreator.SqlBridge.exe` выполнить:

```powershell
$request = @{
    operation = 'inspectTypeLib'
    typeLibraryPath = 'C:\MyMed\h5ocx32.ocx\H5OCX32.TLB'
} | ConvertTo-Json -Compress

$request | & '.\PdfCreator.SqlBridge.exe'
```

Путь в примере заменить на фактическое расположение файла. Операция не требует полей подключения к SQL.

## Формат результата

Успешный ответ имеет поля:

- `ok`: признак успеха;
- `inspection.libraryName`: имя библиотеки;
- `inspection.types[]`: типы из TLB;
- `types[].guid`: GUID описанного типа;
- `types[].kind`: TKIND (например, interface или dispinterface);
- `types[].methods[]`: методы и свойства;
- `methods[].dispid`: DISPID;
- `methods[].invokeKind`: INVOKE_FUNC, INVOKE_PROPERTYGET и т. п.;
- `methods[].returnType`: символьное представление типа результата;
- `methods[].parameters[]`: имя, тип и PARAMFLAG каждого параметра.

Числовые коды VARTYPE сохраняются в `returnTypeCode` и `vartypeCode`. Для указателей и SAFEARRAY инспектор рекурсивно раскрывает вложенный `TYPEDESC`. Для `VT_USERDEFINED` он получает связанный `ITypeInfo` и выводит имя, TKIND и GUID. Для alias дополнительно раскрывается базовый тип. Для `VT_CARRAY` выводятся тип элемента, число измерений и нижние/верхние границы. Список `types[].variables[]` содержит имена, DISPID, `VARKIND`, тип и флаги членов интерфейса.

## Ограничения

1. Это чтение метаданных TLB, а не проверка работоспособности OCX.
2. Для `VT_CARRAY` читаются статический тип элемента и границы измерений; число измерений ограничено защитным пределом. Значения констант `VAR_CONST` не интерпретируются.
3. Разрешение пользовательского типа зависит от доступности связанного `ITypeInfo`; если ссылка не разрешается, инспектор сохраняет HRESULT ошибки в строке `USERDEFINED<unresolved:...>`.
4. Вывод не доказывает, что конкретный метод безопасно вызывать без окна или что HighEdit корректно работает в скрытом host.
5. Никаких изменений разрядности основного Bridge на этом этапе нет. x86 ActiveX control по-прежнему нельзя загрузить непосредственно в x64 процесс.

## Следующий этап

После запуска обновлённого инспектора на Windows нужно сохранить новый JSON и сопоставить раскрытые типы параметров с вызовами wrapper из Автомеди. Отдельно требуется проверить лицензионную активацию и создать минимальный STA/WinForms host в существующем Bridge. Второй EXE не добавлять.
