using System.Security.Claims;

namespace IncentiveEngine.Web.Services;

// Reads the custom claims written at login into convenient accessors.
public static class UserClaims
{
    public const string Admin = "Admin";
    public const string CompanyUser = "CompanyUser";

    public static bool IsAdmin(this ClaimsPrincipal? user) => user?.IsInRole(Admin) ?? false;

    public static string Role(this ClaimsPrincipal? user) =>
        user?.FindFirstValue(ClaimTypes.Role) ?? "";

    public static string DisplayName(this ClaimsPrincipal? user) =>
        user?.FindFirstValue("DisplayName") ?? user?.Identity?.Name ?? "User";

    // Company the user is scoped to. null = admin (all companies).
    public static int? CompanyId(this ClaimsPrincipal? user) =>
        int.TryParse(user?.FindFirstValue("CompanyId"), out var v) ? v : null;

    public static string? CompanyCode(this ClaimsPrincipal? user) =>
        user?.FindFirstValue("CompanyCode");
}
