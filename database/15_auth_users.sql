/*====================================================================================
  15_auth_users.sql  -  Application login accounts + role-based company access
  ------------------------------------------------------------------------------------
  auth.AppUser : the login store for the Blazor web app.
      Role      = 'Admin'       -> access to BOTH companies (CompanyId is NULL)
                  'CompanyUser' -> access limited to the single assigned CompanyId
      Passwords : PBKDF2 (SHA-256, 100,000 iterations, 16-byte salt, 32-byte key),
                  stored as base64 PasswordSalt + PasswordHash. Verified in
                  IncentiveEngine.Infrastructure.Services.PasswordHasher.

  Seeded demo accounts (change the passwords after first login):
      admin    / Admin@123   -> Admin,       both MDL & MDM
      mdl_user / Mdl@123     -> CompanyUser,  MDL only
      mdm_user / Mdm@123     -> CompanyUser,  MDM only
====================================================================================*/
USE IncentiveEngine;
GO

IF SCHEMA_ID('auth') IS NULL EXEC('CREATE SCHEMA auth');
GO

IF OBJECT_ID('auth.AppUser') IS NULL
BEGIN
    CREATE TABLE auth.AppUser
    (
        UserId        INT IDENTITY(1,1) CONSTRAINT PK_AppUser PRIMARY KEY,
        Username      NVARCHAR(100) NOT NULL CONSTRAINT UQ_AppUser_Username UNIQUE,
        DisplayName   NVARCHAR(200) NOT NULL,
        PasswordHash  NVARCHAR(400) NOT NULL,
        PasswordSalt  NVARCHAR(400) NOT NULL,
        Role          VARCHAR(20)   NOT NULL CONSTRAINT CK_AppUser_Role CHECK (Role IN ('Admin','CompanyUser')),
        CompanyId     INT NULL CONSTRAINT FK_AppUser_Company REFERENCES cfg.Company(CompanyId),
        IsActive      BIT NOT NULL CONSTRAINT DF_AppUser_Active DEFAULT(1),
        CreatedAt     DATETIME2(0)  NOT NULL CONSTRAINT DF_AppUser_Created DEFAULT(SYSUTCDATETIME()),
        LastLoginAt   DATETIME2(0)  NULL,
        -- Admins span all companies (CompanyId NULL); company users must name a company.
        CONSTRAINT CK_AppUser_Scope CHECK
            ((Role = 'Admin' AND CompanyId IS NULL) OR (Role = 'CompanyUser' AND CompanyId IS NOT NULL))
    );
END
GO

/*----------------------------------------------------- Seed demo accounts -------*/
-- Resolve company ids by code so the seed is independent of identity values.
DECLARE @mdl INT = (SELECT CompanyId FROM cfg.Company WHERE Code = 'MDL');
DECLARE @mdm INT = (SELECT CompanyId FROM cfg.Company WHERE Code = 'MDM');

MERGE auth.AppUser AS t
USING (VALUES
    ('admin',    N'System Administrator', 'Admin',       CAST(NULL AS INT),
        'pyxq6bWujsake283pR2Z36lZHRq032WrGdsI5zptM34=', 'fxB4INaeoIx976xFlpwOWA=='),
    ('mdl_user', N'MDL Incentive User',   'CompanyUser', @mdl,
        'HanYTD1N1sevfGYXzMNwu6PCJTaKR2fk8ryJNcloNoE=', '0XwW75VdlpxRL3NH1526rg=='),
    ('mdm_user', N'MDM Incentive User',   'CompanyUser', @mdm,
        'lpdJuy70v43Z1A61/9irGcb5dIRD8dm5wTthcnO2AB0=', 'bKZ0USGrZYRR0S2E3zZLvQ==')
) AS s (Username, DisplayName, Role, CompanyId, PasswordHash, PasswordSalt)
ON t.Username = s.Username
WHEN NOT MATCHED BY TARGET THEN
    INSERT (Username, DisplayName, Role, CompanyId, PasswordHash, PasswordSalt)
    VALUES (s.Username, s.DisplayName, s.Role, s.CompanyId, s.PasswordHash, s.PasswordSalt);
GO

DECLARE @cnt INT = (SELECT COUNT(*) FROM auth.AppUser);
PRINT 'auth.AppUser ready. Users: ' + CAST(@cnt AS VARCHAR(10));
GO
