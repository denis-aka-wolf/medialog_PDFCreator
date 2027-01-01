# Исследование COM Type Library HighEdit

## Назначение

SQL Bridge получил диагностическую операцию `inspectTypeLib`. Она читает COM Type Library через штатный Windows API `LoadTypeLibEx` и возвращает описания типов и методов: GUID интерфейсов, типы интерфейсов, DISPID, invocation kind, calling convention, VARTYPE результата и параметры с их VARTYPE и флагами.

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
- `methods[].returnType`: символьное представление VARTYPE;
- `methods[].parameters[]`: имя, VARTYPE и PARAMFLAG каждого параметра.

Числовые коды VARTYPE также сохраняются в `returnTypeCode` и `vartypeCode`. Это важно для проверки типов, которые представлены указателями, SAFEARRAY или пользовательскими COM-типами.

## Ограничения

1. Это чтение метаданных TLB, а не проверка работоспособности OCX.
2. Пользовательские типы пока обозначаются как `USERDEFINED`; для окончательного описания таких параметров потребуется пройти ссылки `ITypeInfo` и разрешить их GUID/имена.
3. Вывод не доказывает, что конкретный метод безопасно вызывать без окна или что HighEdit корректно работает в скрытом host.
4. Никаких изменений разрядности Bridge на этом этапе нет. x86 ActiveX control по-прежнему нельзя загрузить непосредственно в x64 процесс.

Следующий этап после получения результата: сопоставить DISPID и точные сигнатуры с вызовами wrapper из Автомеди, затем отдельно проверить лицензионную активацию и создать минимальный STA/WinForms host в существующем Bridge. Второй EXE не добавлять.
