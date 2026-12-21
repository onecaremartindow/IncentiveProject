using IncentiveEngine.Domain;
using IncentiveEngine.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace IncentiveEngine.Infrastructure.Services;

public class AuthService(IncentiveDbContext db) : IAuthService
{
    public async Task<AppUserDto?> ValidateCredentialsAsync(
        string username, string password, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(username) || string.IsNullOrEmpty(password))
            return null;

        var user = await db.AppUsers
            .FirstOrDefaultAsync(u => u.Username == username && u.IsActive, ct);

        if (user is null || !PasswordHasher.Verify(password, user.PasswordSalt, user.PasswordHash))
            return null;

        // Resolve the company code for a company-scoped user (nice for display + UI filtering).
        string? companyCode = null;
        if (user.CompanyId is int cid)
            companyCode = await db.Companies.Where(c => c.CompanyId == cid)
                .Select(c => c.Code).FirstOrDefaultAsync(ct);

        // Best-effort last-login stamp; never block login on it.
        try
        {
            user.LastLoginAt = DateTime.UtcNow;
            await db.SaveChangesAsync(ct);
        }
        catch { /* ignore */ }

        return new AppUserDto(user.UserId, user.Username, user.DisplayName,
            user.Role, user.CompanyId, companyCode);
    }
}
