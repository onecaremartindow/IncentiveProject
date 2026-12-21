using System.Security.Cryptography;

namespace IncentiveEngine.Infrastructure.Services;

// PBKDF2 (SHA-256) password hashing. Must match the parameters used to seed
// database/15_auth_users.sql: 100,000 iterations, 16-byte salt, 32-byte key.
public static class PasswordHasher
{
    private const int Iterations = 100_000;
    private const int SaltSize = 16;
    private const int KeySize = 32;
    private static readonly HashAlgorithmName Algo = HashAlgorithmName.SHA256;

    // Returns (saltBase64, hashBase64) for storing a new/changed password.
    public static (string Salt, string Hash) Hash(string password)
    {
        var salt = RandomNumberGenerator.GetBytes(SaltSize);
        var key = Rfc2898DeriveBytes.Pbkdf2(password, salt, Iterations, Algo, KeySize);
        return (Convert.ToBase64String(salt), Convert.ToBase64String(key));
    }

    // Constant-time verification of a candidate password against stored base64 salt+hash.
    public static bool Verify(string password, string saltBase64, string hashBase64)
    {
        try
        {
            var salt = Convert.FromBase64String(saltBase64);
            var expected = Convert.FromBase64String(hashBase64);
            var actual = Rfc2898DeriveBytes.Pbkdf2(password, salt, Iterations, Algo, expected.Length);
            return CryptographicOperations.FixedTimeEquals(actual, expected);
        }
        catch (FormatException)
        {
            return false;
        }
    }
}
