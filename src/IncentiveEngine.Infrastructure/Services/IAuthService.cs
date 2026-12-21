using IncentiveEngine.Domain;

namespace IncentiveEngine.Infrastructure.Services;

public interface IAuthService
{
    // Validates credentials; returns the authenticated user, or null on failure
    // (unknown user, wrong password, or inactive account).
    Task<AppUserDto?> ValidateCredentialsAsync(string username, string password, CancellationToken ct = default);
}
