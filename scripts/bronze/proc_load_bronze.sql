/*
===============================================================================
Script    : scripts/bronze/proc_load_bronze.sql
Purpose   : Stored procedure bronze.load_bronze - full refresh of the bronze
            layer from the DataCo CSV using TRUNCATE + BULK INSERT.
Grain     : one bronze row per CSV line (order line item).
Params    : @file_path  NVARCHAR(500)  full path of the CSV AS SEEN BY THE
                        SQL SERVER SERVICE (not your laptop, if remote!).
                        Default: C:\data\DataCoSupplyChainDataset.csv
            @max_errors INT            bad-row tolerance for BULK INSERT (10).
Depends on: init_database.sql, bronze/ddl_bronze.sql
Idempotent: YES (CREATE OR ALTER + TRUNCATE before every load).

Usage
    EXEC bronze.load_bronze;
    EXEC bronze.load_bronze @file_path = N'D:\datasets\DataCoSupplyChainDataset.csv';

Notes
  * FORMAT='CSV' + FIELDQUOTE handles commas inside quoted product names.
  * CODEPAGE='1252' reads the Latin-1/Windows-1252 file correctly.
  * ROWTERMINATOR='0x0a' accepts both LF and CRLF files; a stray CR on the
    last column is removed in the silver layer.
  * Needs the BULKADMIN server role (or ADMINISTER BULK OPERATIONS).
  * Row-level rejects are written to <file_path>.errors (ERRORFILE).
===============================================================================
*/
USE SupplyChainDW;
GO

CREATE OR ALTER PROCEDURE bronze.load_bronze
    @file_path  NVARCHAR(500) = N'C:\data\DataCoSupplyChainDataset.csv',
    @max_errors INT           = 10
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @run_id       UNIQUEIDENTIFIER = NEWID();
    DECLARE @batch_start  DATETIME2(3)     = SYSDATETIME();
    DECLARE @step_start   DATETIME2(3);
    DECLARE @rows         BIGINT;
    DECLARE @sql          NVARCHAR(MAX);
    DECLARE @error_file   NVARCHAR(600)    = @file_path + N'.errors';
    DECLARE @step         NVARCHAR(200);

    BEGIN TRY
        PRINT '================================================';
        PRINT 'Loading BRONZE layer from: ' + @file_path;
        PRINT '================================================';

        INSERT audit.etl_log (run_id, layer, step_name, status, message)
        VALUES (@run_id, N'bronze', N'load_bronze', N'STARTED', @file_path);

        -- ---- Step 1: truncate -------------------------------------------------
        SET @step = N'truncate bronze.dataco_supply_chain';
        SET @step_start = SYSDATETIME();
        TRUNCATE TABLE bronze.dataco_supply_chain;
        PRINT '>> Truncated bronze.dataco_supply_chain';

        -- ---- Step 2: bulk insert (path cannot be a variable -> dynamic SQL) --
        SET @step = N'bulk insert csv';
        SET @step_start = SYSDATETIME();

        -- Remove a leftover error file from a previous run (BULK INSERT fails
        -- if ERRORFILE already exists). xp_cmdshell is NOT required: we simply
        -- use a unique name per run instead.
        SET @error_file = @file_path + N'.' + REPLACE(CONVERT(NVARCHAR(36), @run_id), N'-', N'') + N'.errors';

        SET @sql = N'
            BULK INSERT bronze.v_dataco_supply_chain_load
            FROM ''' + REPLACE(@file_path, N'''', N'''''') + N'''
            WITH (
                FORMAT          = ''CSV'',
                FIELDQUOTE      = ''"'',
                FIELDTERMINATOR = '','',
                ROWTERMINATOR   = ''0x0a'',
                FIRSTROW        = 2,
                CODEPAGE        = ''1252'',
                MAXERRORS       = ' + CAST(@max_errors AS NVARCHAR(10)) + N',
                ERRORFILE       = ''' + REPLACE(@error_file, N'''', N'''''') + N''',
                TABLOCK
            );';
        EXEC sys.sp_executesql @sql;

        -- ---- Step 3: stamp lineage --------------------------------------------
        SET @step = N'stamp dwh_source_file';
        UPDATE bronze.dataco_supply_chain
        SET    dwh_source_file = @file_path;

        SELECT @rows = COUNT_BIG(*) FROM bronze.dataco_supply_chain;

        INSERT audit.etl_log (run_id, layer, step_name, status, rows_affected, duration_sec, message)
        VALUES (@run_id, N'bronze', N'bulk insert csv', N'SUCCESS', @rows,
                DATEDIFF_BIG(MILLISECOND, @step_start, SYSDATETIME()) / 1000.0, @file_path);

        PRINT '>> Rows loaded : ' + CAST(@rows AS NVARCHAR(20));

        -- ---- Step 4: sanity checks -------------------------------------------
        IF @rows = 0
            THROW 50001, 'Bronze load produced 0 rows - check file path/format.', 1;

        DECLARE @blank_grain BIGINT =
            (SELECT COUNT_BIG(*) FROM bronze.dataco_supply_chain
             WHERE NULLIF(LTRIM(RTRIM(order_item_id)), N'') IS NULL);
        IF @blank_grain > 0
            PRINT '!! WARNING: ' + CAST(@blank_grain AS NVARCHAR(20))
                + ' rows have an empty order_item_id (will be rejected in silver).';

        INSERT audit.etl_log (run_id, layer, step_name, status, rows_affected, duration_sec, message)
        VALUES (@run_id, N'bronze', N'load_bronze', N'SUCCESS', @rows,
                DATEDIFF_BIG(MILLISECOND, @batch_start, SYSDATETIME()) / 1000.0, N'batch complete');

        PRINT '>> BRONZE load completed in '
            + CAST(DATEDIFF(SECOND, @batch_start, SYSDATETIME()) AS NVARCHAR(20)) + ' seconds.';
    END TRY
    BEGIN CATCH
        INSERT audit.etl_log (run_id, layer, step_name, status, duration_sec, message)
        VALUES (@run_id, N'bronze', ISNULL(@step, N'load_bronze'), N'FAILED',
                DATEDIFF_BIG(MILLISECOND, @batch_start, SYSDATETIME()) / 1000.0,
                LEFT(CONCAT(N'Error ', ERROR_NUMBER(), N' (line ', ERROR_LINE(), N'): ', ERROR_MESSAGE()), 4000));

        PRINT '!! BRONZE load FAILED at step: ' + ISNULL(@step, N'?');
        PRINT '!! Error ' + CAST(ERROR_NUMBER() AS NVARCHAR(10)) + ': ' + ERROR_MESSAGE();
        THROW;
    END CATCH
END;
GO

PRINT 'proc_load_bronze.sql complete. Run: EXEC bronze.load_bronze @file_path = N''<path>'';';
GO
