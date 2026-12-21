namespace IncentiveEngine.Domain;

// Result of importing a policy workbook (download/upload round-trip).
public record PolicyImportResultDto(
    bool Success,
    string Mode,                 // "Created" | "Overwritten"
    int? PolicyVersionId,
    string CompanyCode,
    string PolicyCode,
    int VersionNo,
    int Components,
    int SlabSets,
    int Slabs,
    int Rules,
    int Scales,
    int ScalePoints,
    int Multipliers,
    int FocusedBrandQualifiers,
    string Message,
    IReadOnlyList<string> Warnings);
