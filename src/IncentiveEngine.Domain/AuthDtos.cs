namespace IncentiveEngine.Domain;

// ---- Authentication / authorization DTOs ----

public record LoginRequest(string Username, string Password);

// The authenticated principal the API returns on a successful login. Role is
// "Admin" (both companies, CompanyId null) or "CompanyUser" (single company).
public record AppUserDto(
    int UserId, string Username, string DisplayName,
    string Role, int? CompanyId, string? CompanyCode);
