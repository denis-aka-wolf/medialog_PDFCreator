using System.Text.Json;
using Microsoft.Data.SqlClient;

internal static class Program
{
    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase
    };

    private static async Task<int> Main()
    {
        // SQL Server errors may contain localized Windows text. Keep both redirected
        // output streams deterministic so the Dart UTF-8 decoders never receive OEM bytes.
        Console.InputEncoding = new System.Text.UTF8Encoding(false);
        Console.OutputEncoding = new System.Text.UTF8Encoding(false);

        // stdout is the machine-readable JSON protocol. SqlClient may emit
        // informational TLS compatibility warnings through Console.WriteLine;
        // keep those diagnostics off stdout so they cannot corrupt the response.
        var protocolOutput = Console.Out;
        Console.SetOut(Console.Error);

        var operation = "unknown";
        try
        {
            var input = await Console.In.ReadToEndAsync();
            var request = JsonSerializer.Deserialize<Request>(input, JsonOptions)
                ?? throw new InvalidOperationException("Request payload is empty.");
            operation = request.Operation;
            if (request.Operation == "renderHed")
            {
                var renderResult = HighEditActiveXRenderer.Render(
                    Required(request.SourcePath, "sourcePath"),
                    Required(request.OutputPath, "outputPath"),
                    request.PrintMode,
                    string.IsNullOrWhiteSpace(request.PrinterName)
                        ? "Microsoft Print to PDF"
                        : request.PrinterName.Trim());
                protocolOutput.Write(JsonSerializer.Serialize(
                    new { ok = true, render = renderResult }, JsonOptions));
                return 0;
            }

            if (request.Operation == "inspectTypeLib")
            {
                var inspection = TypeLibraryInspector.Inspect(
                    Required(request.TypeLibraryPath, "typeLibraryPath"));
                protocolOutput.Write(JsonSerializer.Serialize(
                    new { ok = true, inspection }, JsonOptions));
                return 0;
            }

            // Keep compatibility inside this single SqlClient bridge. Managed SNI
            // is an alternate networking implementation of the same provider.
            AppContext.SetSwitch(
                "Switch.Microsoft.Data.SqlClient.UseManagedNetworkingOnWindows",
                request.UseManagedNetworkingOnWindows);
            var builder = new SqlConnectionStringBuilder
            {
                DataSource = Required(request.Server, "server"),
                InitialCatalog = Required(request.Database, "database"),
                ApplicationName = "PDF document renderer",
                ConnectTimeout = 15,
                PersistSecurityInfo = false,
                Encrypt = request.Encrypt,
                TrustServerCertificate = request.TrustServerCertificate
            };

            if (request.IntegratedSecurity)
            {
                builder.IntegratedSecurity = true;
            }
            else
            {
                builder.IntegratedSecurity = false;
                builder.UserID = Required(request.User, "user");
                builder.Password = Required(request.Password, "password");
            }

            await using var connection = new SqlConnection(builder.ConnectionString);
            await connection.OpenAsync();

            if (request.Operation == "test")
            {
                await using var command = connection.CreateCommand();
                command.CommandText = "SELECT DB_NAME()";
                var database = Convert.ToString(await command.ExecuteScalarAsync());
                protocolOutput.Write(JsonSerializer.Serialize(new { ok = true, database }, JsonOptions));
                return 0;
            }

            if (request.Operation == "listTemplates")
            {
                await using var listCommand = connection.CreateCommand();
                listCommand.CommandTimeout = 30;
                listCommand.CommandText = @"
SELECT [TEMPLATE_ID], [Descriptor], [FileName], [Type], [N_ORDER],
       [IS_GROUP], [PRT_MODE], [TABLENAME], [LOC_REQ_ID],
       [MOTCONSU_FLDR_TYPES_ID], [VIRTUAL_DISKS_ID], [TEMPLATE_PARENT_ID]
FROM [TEMPLATE]
WHERE [TEMPLATE_PARENT_ID] = @parentId
ORDER BY [N_ORDER], [TEMPLATE_ID];";
                listCommand.Parameters.Add("@parentId", System.Data.SqlDbType.Int).Value = request.ParentId;
                await using var listReader = await listCommand.ExecuteReaderAsync();
                var templates = new List<Dictionary<string, object?>>();
                while (await listReader.ReadAsync())
                {
                    var item = new Dictionary<string, object?>(StringComparer.OrdinalIgnoreCase);
                    for (var i = 0; i < listReader.FieldCount; i++)
                    {
                        var value = listReader.GetValue(i);
                        item[listReader.GetName(i)] = value is DBNull ? null : value;
                    }
                    templates.Add(item);
                }
                protocolOutput.Write(JsonSerializer.Serialize(new { ok = true, templates }, JsonOptions));
                return 0;
            }

            if (request.Operation != "loadTemplate")
                throw new InvalidOperationException("Unsupported SQL bridge operation.");

            await using var templateCommand = connection.CreateCommand();
            templateCommand.CommandTimeout = 30;
            // The Medialog template editor loads the selected TEMPLATE row as a
            // complete record. Keep all columns so later rendering stages can use
            // context and layout metadata without silently dropping fields.
            templateCommand.CommandText = @"
SELECT *
FROM [TEMPLATE]
WHERE [TEMPLATE_ID] = @templateId;";
            templateCommand.Parameters.Add("@templateId", System.Data.SqlDbType.Int).Value = request.TemplateId;
            await using var reader = await templateCommand.ExecuteReaderAsync();
            if (!await reader.ReadAsync())
                throw new InvalidOperationException($"TEMPLATE_ID={request.TemplateId} was not found.");

            var template = new Dictionary<string, object?>(StringComparer.OrdinalIgnoreCase);
            for (var i = 0; i < reader.FieldCount; i++)
            {
                var value = reader.GetValue(i);
                template[reader.GetName(i)] = value is DBNull ? null : value;
            }
            await reader.DisposeAsync();

            Dictionary<string, object?>? disk = null;
            if (template.TryGetValue("VIRTUAL_DISKS_ID", out var diskId) && diskId is not null)
            {
                await using var diskCommand = connection.CreateCommand();
                diskCommand.CommandTimeout = 30;
                diskCommand.CommandText = @"
SELECT [VIRTUAL_DISKS_ID], [PHYSICAL_PATH]
FROM [VIRTUAL_DISKS]
WHERE [VIRTUAL_DISKS_ID] = @diskId;";
                diskCommand.Parameters.Add("@diskId", System.Data.SqlDbType.Int).Value = Convert.ToInt32(diskId);
                await using var diskReader = await diskCommand.ExecuteReaderAsync();
                if (await diskReader.ReadAsync())
                {
                    var path = diskReader.GetValue(1);
                    disk = new Dictionary<string, object?>
                    {
                        ["VIRTUAL_DISKS_ID"] = diskReader.GetValue(0),
                        ["PHYSICAL_PATH"] = path is DBNull ? null : path
                    };
                }
            }

            protocolOutput.Write(JsonSerializer.Serialize(new { ok = true, template, disk }, JsonOptions));
            return 0;
        }
        catch (SqlException error)
        {
            Console.Error.Write(
                $"SQL operation '{operation}' failed. " +
                $"Number={error.Number}, State={error.State}, Class={error.Class}, " +
                $"ClientConnectionId={error.ClientConnectionId}. " +
                error);
            return 1;
        }
        catch (Exception error)
        {
            Console.Error.Write($"SQL operation '{operation}' failed. {error}");
            return 1;
        }
    }

    private static string Required(string? value, string name) =>
        !string.IsNullOrWhiteSpace(value)
            ? value.Trim()
            : throw new InvalidOperationException($"Required field '{name}' is missing.");

    private sealed class Request
    {
        public string Operation { get; set; } = "";
        public string? Server { get; set; }
        public string? Database { get; set; }
        public string? User { get; set; }
        public string? Password { get; set; }
        public bool IntegratedSecurity { get; set; }
        public bool Encrypt { get; set; }
        public bool TrustServerCertificate { get; set; } = true;
        public bool UseManagedNetworkingOnWindows { get; set; }
        public int TemplateId { get; set; }
        public int ParentId { get; set; }
        public string? TypeLibraryPath { get; set; }
        public string? SourcePath { get; set; }
        public string? OutputPath { get; set; }
        public string? PrinterName { get; set; }
        public int PrintMode { get; set; }
    }
}
