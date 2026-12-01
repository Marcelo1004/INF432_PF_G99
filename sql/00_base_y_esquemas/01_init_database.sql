/*
===============================================================================
Proyecto: INF432 - Proyecto Final - Grupo 99
Script:   00_base_y_esquemas/01_init_database.sql
Propósito:
    Crea de forma idempotente la base de datos DW_AdventureWorks_G99, los cuatro
    esquemas (ctrl, bronze, silver, gold) y las tablas de control/bitácora ETL:
    - ctrl.etl_batch_log
    - ctrl.dwh_load_log (filas y montos de cada carga)
    - ctrl.dwh_rejected_rows (filas rechazadas por reglas de calidad)
NOTA:
    Si desea reiniciar completamente desde cero de forma manual, ejecute primero:
    -- ALTER DATABASE DW_AdventureWorks_G99 SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE DW_AdventureWorks_G99;
===============================================================================
*/

USE master;
GO

IF DB_ID(N'DW_AdventureWorks_G99') IS NULL
BEGIN
    CREATE DATABASE DW_AdventureWorks_G99;
END;
GO

USE DW_AdventureWorks_G99;
GO

-- Esquemas de arquitectura medallón + control ETL
IF SCHEMA_ID(N'ctrl') IS NULL EXEC(N'CREATE SCHEMA ctrl');
GO
IF SCHEMA_ID(N'bronze') IS NULL EXEC(N'CREATE SCHEMA bronze');
GO
IF SCHEMA_ID(N'silver') IS NULL EXEC(N'CREATE SCHEMA silver');
GO
IF SCHEMA_ID(N'gold') IS NULL EXEC(N'CREATE SCHEMA gold');
GO

-- 1. Registro de lotes (cada corrida completa del DW)
IF OBJECT_ID(N'ctrl.etl_batch_log', N'U') IS NULL
BEGIN
    CREATE TABLE ctrl.etl_batch_log (
        batch_id        INT IDENTITY(1,1) PRIMARY KEY,
        start_time      DATETIME2       NOT NULL DEFAULT GETDATE(),
        end_time        DATETIME2       NULL,
        status          VARCHAR(20)     NOT NULL DEFAULT 'RUNNING',
        executed_by     NVARCHAR(128)   NOT NULL DEFAULT SUSER_SNAME(),
        error_message   NVARCHAR(MAX)   NULL
    );
END;
GO

-- 2. Cifras de control por tabla y por capa (filas y montos)
IF OBJECT_ID(N'ctrl.dwh_load_log', N'U') IS NULL
BEGIN
    CREATE TABLE ctrl.dwh_load_log (
        step_id         INT IDENTITY(1,1) PRIMARY KEY,
        batch_id        INT             NOT NULL FOREIGN KEY REFERENCES ctrl.etl_batch_log(batch_id),
        layer_name      VARCHAR(20)     NOT NULL, -- bronze, silver, gold
        table_name      NVARCHAR(128)   NOT NULL,
        rows_source     INT             NULL,
        rows_loaded     INT             NOT NULL DEFAULT 0,
        rows_rejected   INT             NOT NULL DEFAULT 0,
        amount_source   DECIMAL(18,4)   NULL,
        amount_loaded   DECIMAL(18,4)   NULL,
        amount_diff     DECIMAL(18,4)   NULL,
        duration_sec    DECIMAL(10,3)   NOT NULL DEFAULT 0,
        status          VARCHAR(20)     NOT NULL DEFAULT 'OK',
        logged_at       DATETIME2       NOT NULL DEFAULT GETDATE(),
        error_message   NVARCHAR(MAX)   NULL
    );
END;
GO

-- 3. Registro de filas rechazadas por reglas de calidad en Plata
IF OBJECT_ID(N'ctrl.dwh_rejected_rows', N'U') IS NULL
BEGIN
    CREATE TABLE ctrl.dwh_rejected_rows (
        reject_id       INT IDENTITY(1,1) PRIMARY KEY,
        batch_id        INT             NOT NULL FOREIGN KEY REFERENCES ctrl.etl_batch_log(batch_id),
        source_table    NVARCHAR(128)   NOT NULL,
        business_key    NVARCHAR(128)   NULL,
        rule_violated   NVARCHAR(255)   NOT NULL,
        raw_payload     NVARCHAR(MAX)   NULL,
        rejected_at     DATETIME2       NOT NULL DEFAULT GETDATE()
    );
END;
GO

-- Procedimiento auxiliar para registrar cada paso de carga (filas y montos)
CREATE OR ALTER PROCEDURE ctrl.sp_log_step
    @batch_id       INT,
    @layer_name     VARCHAR(20),
    @table_name     NVARCHAR(128),
    @rows_source    INT = NULL,
    @rows_loaded    INT = 0,
    @rows_rejected  INT = 0,
    @duration_sec   DECIMAL(10,3) = 0,
    @status         VARCHAR(20) = 'OK',
    @error_message  NVARCHAR(MAX) = NULL,
    @amount_source  DECIMAL(18,4) = NULL,
    @amount_loaded  DECIMAL(18,4) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @amount_diff DECIMAL(18,4) = NULL;
    IF @amount_source IS NOT NULL AND @amount_loaded IS NOT NULL
        SET @amount_diff = @amount_loaded - @amount_source;

    INSERT INTO ctrl.dwh_load_log (
        batch_id, layer_name, table_name, rows_source,
        rows_loaded, rows_rejected, amount_source, amount_loaded, amount_diff,
        duration_sec, status, error_message
    )
    VALUES (
        @batch_id, @layer_name, @table_name, @rows_source,
        @rows_loaded, @rows_rejected, @amount_source, @amount_loaded, @amount_diff,
        @duration_sec, @status, @error_message
    );
END;
GO
