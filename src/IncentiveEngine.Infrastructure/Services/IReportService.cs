using IncentiveEngine.Domain;

namespace IncentiveEngine.Infrastructure.Services;

public record ReportFile(byte[] Bytes, string FileName, string ContentType);

public interface IReportService
{
    Task<QuarterlyReportDto?> BuildAsync(int runId, CancellationToken ct = default);
    Task<ReportFile?> GenerateExcelAsync(int runId, CancellationToken ct = default);
    Task<ReportFile?> GeneratePdfAsync(int runId, CancellationToken ct = default);
}
