USE SupplyChainDW;
GO

/*
===============================================================================
Script    : scripts/init_database.sql
Purpose   : Creates the SupplyChainDW database and the Medallion schemas
            (bronze, silver, gold) plus an audit schema holding the shared
            ETL run log.
Target    : SQL Server 2016 SP1+ / Azure SQL (T-SQL)
Grain     : n/a (infrastructure)
Params    : none
Depends on: nothing. Run this FIRST.
Idempotent: YES. Existing objects are never dropped; re-running is a no-op.
            To rebuild from scratch, run the optional RESET block below.

Schemas
  bronze : raw, 1:1 copy of the CSV (all text) + audit columns
  silver : cleansed, typed, de-duplicated, PII-protected
  gold   : business-ready star schema (views)
  audit  : ETL run log (audit.etl_log)
===============================================================================
*/

-------------------------------------------------------------------------------
-- OPTIONAL RESET (destructive!). Uncomment ONLY if you want a clean rebuild.
-------------------------------------------------------------------------------
-- USE master;
-- IF DB_ID(N'SupplyChainDW') IS NOT NULL
-- BEGIN
--     ALTER DATABASE SupplyChainDW SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
--     DROP DATABASE SupplyChainDW;
-- END;
-- GO

USE master;
GO

IF DB_ID(N'SupplyChainDW') IS NULL
BEGIN
    CREATE DATABASE SupplyChainDW;
    PRINT 'Database SupplyChainDW created.';
END
ELSE
    PRINT 'Database SupplyChainDW already exists - skipped.';
GO

USE SupplyChainDW;
GO

IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'bronze') EXEC (N'CREATE SCHEMA bronze');
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'silver') EXEC (N'CREATE SCHEMA silver');
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'gold')   EXEC (N'CREATE SCHEMA gold');
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'audit')  EXEC (N'CREATE SCHEMA audit');
GO

-------------------------------------------------------------------------------
-- Shared ETL run log (one row per procedure step)
-------------------------------------------------------------------------------
IF OBJECT_ID(N'audit.etl_log', N'U') IS NULL
BEGIN
    CREATE TABLE audit.etl_log
    (
        log_id          INT IDENTITY(1,1) CONSTRAINT pk_etl_log PRIMARY KEY,
        run_id          UNIQUEIDENTIFIER  NOT NULL,
        layer           NVARCHAR(20)      NOT NULL,   -- bronze / silver
        step_name       NVARCHAR(200)     NOT NULL,
        status          NVARCHAR(20)      NOT NULL,   -- STARTED / SUCCESS / FAILED / INFO
        rows_affected   BIGINT            NULL,
        duration_sec    DECIMAL(12,3)     NULL,
        message         NVARCHAR(4000)    NULL,
        logged_at       DATETIME2(0)      NOT NULL CONSTRAINT df_etl_log_logged_at DEFAULT SYSDATETIME()
    );
END;
GO

PRINT 'init_database.sql complete: schemas bronze, silver, gold, audit are ready.';
GO
