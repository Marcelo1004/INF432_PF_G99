/*
===============================================================================
Proyecto: INF432 - Proyecto Final - Grupo 99
Script:   sql/ejecutar_todo.sql
Propósito:
    Orquestador maestro SQLCMD que:
      1) Crea de forma idempotente la BD DW_AdventureWorks_G99, los esquemas,
         las tablas de control, Bronce, Plata, Oro, SPs y vistas (incluso en
         una instancia sin DW previo).
      2) Ejecuta la carga completa Bronce -> Plata -> Oro bajo un batch_id en
         ctrl.etl_batch_log.
      3) Imprime las cifras de control (filas, montos, cuadre Plata vs. Oro,
         rechazos, comparativa de 2 corridas seguidas y tamaño de tablas).

Ejecución desde la raíz del repositorio:
    - PowerShell:
        $env:RAW_PATH = "$PWD\data\raw"
        sqlcmd -S localhost -E -C -b -i sql\ejecutar_todo.sql
    - CMD (Símbolo del sistema):
        sqlcmd -S localhost -E -C -b -v RAW_PATH="%CD%\data\raw" -i sql\ejecutar_todo.sql

Ejecución en SSMS:
    Activar "Query -> SQLCMD Mode", definir :setvar RAW_PATH antes de ejecutar
    (o pasar la ruta local de data\raw\) y correr el script completo.
    Ejecutar 2 veces seguidas para comprobar idempotencia (0 duplicados).
===============================================================================
*/

-- 1. Creación idempotente de BD, esquemas, tablas, SPs y vistas (orden exacto)
:r sql/00_base_y_esquemas/01_init_database.sql
:r sql/01_bronze/01_ddl_bronze.sql
:r sql/01_bronze/02_sp_load_bronze.sql
:r sql/02_silver/01_ddl_silver.sql
:r sql/02_silver/02_sp_load_silver.sql
:r sql/03_gold/01_ddl_gold_dimensions.sql
:r sql/03_gold/02_ddl_gold_facts.sql
:r sql/03_gold/03_ddl_gold_ml_tables.sql
:r sql/03_gold/04_sp_load_gold.sql
:r sql/03_gold/05_views_mineria.sql

USE DW_AdventureWorks_G99;
GO

-- 2. Ejecución completa del pipeline ETL Bronce -> Plata -> Oro
DECLARE @batch_id INT;
DECLARE @raw_path NVARCHAR(400) = N'$(RAW_PATH)';

BEGIN TRY
    IF @raw_path IS NULL OR LTRIM(RTRIM(@raw_path)) = N'' OR @raw_path LIKE N'%$' + N'(RAW_PATH)%'
        THROW 50001, N'Variable SQLCMD RAW_PATH no definida. Defina RAW_PATH (ej. PowerShell: $env:RAW_PATH="$PWD\data\raw"; sqlcmd -S localhost -E -C -b -i sql\ejecutar_todo.sql).', 1;

    INSERT INTO ctrl.etl_batch_log (status) VALUES ('RUNNING');
    SET @batch_id = SCOPE_IDENTITY();

    EXEC bronze.sp_load_bronze @batch_id = @batch_id, @raw_path = @raw_path;
    EXEC silver.sp_load_silver @batch_id = @batch_id;
    EXEC gold.sp_load_gold     @batch_id = @batch_id;

    UPDATE ctrl.etl_batch_log
    SET end_time = GETDATE(),
        status   = 'OK'
    WHERE batch_id = @batch_id;

    PRINT '=====================================================';
    PRINT 'CARGA COMPLETA BRONCE -> PLATA -> ORO FINALIZADA OK | Batch ID: ' + CAST(@batch_id AS VARCHAR(20));
    PRINT '=====================================================';
END TRY
BEGIN CATCH
    IF @batch_id IS NOT NULL
    BEGIN
        UPDATE ctrl.etl_batch_log
        SET end_time      = GETDATE(),
            status        = 'ERROR',
            error_message = ERROR_MESSAGE()
        WHERE batch_id = @batch_id;
    END;
    THROW;
END CATCH;
GO

-- ============================================================================
-- 3. REPORTES DE CONTROL, CUADRE DE MONTOS E IDEMPOTENCIA
-- ============================================================================

-- Reporte A: Resumen del último lote ejecutado en ctrl.dwh_load_log
SELECT batch_id, layer_name, table_name, rows_source, rows_loaded, rows_rejected,
       amount_source, amount_loaded, amount_diff, duration_sec, status
FROM ctrl.dwh_load_log
WHERE batch_id = (SELECT MAX(batch_id) FROM ctrl.etl_batch_log)
ORDER BY step_id;
GO

-- Reporte B: Cuadre explícito Plata vs. Oro (filas y montos = 0.0000)
SELECT
    'fact_sales (line_total)' AS tabla_control,
    (SELECT COUNT(*) FROM silver.aw_sales_order_detail) AS filas_plata,
    (SELECT COUNT(*) FROM gold.fact_sales)              AS filas_oro,
    (SELECT COALESCE(SUM(line_total), 0) FROM silver.aw_sales_order_detail) AS monto_plata,
    (SELECT COALESCE(SUM(line_total), 0) FROM gold.fact_sales)              AS monto_oro,
    (SELECT COALESCE(SUM(line_total), 0) FROM gold.fact_sales)
      - (SELECT COALESCE(SUM(line_total), 0) FROM silver.aw_sales_order_detail) AS diferencia_monto
UNION ALL
SELECT
    'fact_purchases (line_total)',
    (SELECT COUNT(*) FROM silver.aw_purchase_order_detail),
    (SELECT COUNT(*) FROM gold.fact_purchases),
    (SELECT COALESCE(SUM(line_total), 0) FROM silver.aw_purchase_order_detail),
    (SELECT COALESCE(SUM(line_total), 0) FROM gold.fact_purchases),
    (SELECT COALESCE(SUM(line_total), 0) FROM gold.fact_purchases)
      - (SELECT COALESCE(SUM(line_total), 0) FROM silver.aw_purchase_order_detail)
UNION ALL
SELECT
    'fact_sales_quotas (sales_quota)',
    (SELECT COUNT(*) FROM silver.aw_sales_person_quota_history),
    (SELECT COUNT(*) FROM gold.fact_sales_quotas),
    (SELECT COALESCE(SUM(sales_quota), 0) FROM silver.aw_sales_person_quota_history),
    (SELECT COALESCE(SUM(sales_quota), 0) FROM gold.fact_sales_quotas),
    (SELECT COALESCE(SUM(sales_quota), 0) FROM gold.fact_sales_quotas)
      - (SELECT COALESCE(SUM(sales_quota), 0) FROM silver.aw_sales_person_quota_history)
UNION ALL
SELECT
    'fact_inventory (inventory_value)',
    (SELECT COUNT(*) FROM silver.aw_product_inventory),
    (SELECT COUNT(*) FROM gold.fact_inventory),
    (SELECT COALESCE(SUM(CAST(i.quantity * COALESCE(p.standard_cost, 0) AS DECIMAL(18,4))), 0)
     FROM silver.aw_product_inventory i LEFT JOIN silver.aw_product p ON i.product_id = p.product_id),
    (SELECT COALESCE(SUM(inventory_value), 0) FROM gold.fact_inventory),
    (SELECT COALESCE(SUM(inventory_value), 0) FROM gold.fact_inventory)
      - (SELECT COALESCE(SUM(CAST(i.quantity * COALESCE(p.standard_cost, 0) AS DECIMAL(18,4))), 0)
         FROM silver.aw_product_inventory i LEFT JOIN silver.aw_product p ON i.product_id = p.product_id);
GO

-- Reporte C: Rechazos registrados en Plata en el último lote
SELECT batch_id, source_table, rule_violated, COUNT(*) AS filas_rechazadas,
       MIN(business_key) AS ejemplo_clave, MIN(raw_payload) AS ejemplo_payload
FROM ctrl.dwh_rejected_rows
WHERE batch_id = (SELECT MAX(batch_id) FROM ctrl.etl_batch_log)
GROUP BY batch_id, source_table, rule_violated
ORDER BY source_table, rule_violated;
GO

-- Reporte D: Comparativa de las últimas 2 corridas (verificación de idempotencia)
SELECT b.batch_id, b.status,
       SUM(CASE WHEN l.layer_name = 'bronze' THEN l.rows_loaded ELSE 0 END) AS filas_bronce,
       SUM(CASE WHEN l.layer_name = 'silver' THEN l.rows_loaded ELSE 0 END) AS filas_plata,
       SUM(CASE WHEN l.layer_name = 'silver' THEN l.rows_rejected ELSE 0 END) AS rechazadas_plata,
       SUM(CASE WHEN l.layer_name = 'gold'   THEN l.rows_loaded ELSE 0 END) AS filas_oro,
       SUM(CASE WHEN l.table_name = 'gold.fact_sales' THEN l.amount_loaded ELSE 0 END) AS monto_fact_sales
FROM ctrl.etl_batch_log b
INNER JOIN ctrl.dwh_load_log l ON b.batch_id = l.batch_id
WHERE b.batch_id IN (SELECT TOP 2 batch_id FROM ctrl.etl_batch_log ORDER BY batch_id DESC)
GROUP BY b.batch_id, b.status
ORDER BY b.batch_id;
GO

-- Reporte E: Tamaño físico y conteo de filas por tabla de las 3 capas (para Informe §4.5)
SELECT
    s.name AS esquema,
    t.name AS tabla,
    p.rows AS filas_actuales,
    CAST(SUM(a.total_pages) * 8.0 AS DECIMAL(12,2))       AS espacio_total_kb,
    CAST(SUM(a.total_pages) * 8.0 / 1024.0 AS DECIMAL(12,3)) AS espacio_total_mb
FROM sys.tables t
INNER JOIN sys.schemas s ON t.schema_id = s.schema_id
INNER JOIN sys.indexes i ON t.object_id = i.object_id AND i.index_id IN (0, 1)
INNER JOIN sys.partitions p ON i.object_id = p.object_id AND i.index_id = p.index_id
INNER JOIN sys.allocation_units a ON p.partition_id = a.container_id
WHERE s.name IN ('ctrl', 'bronze', 'silver', 'gold')
GROUP BY s.name, t.name, p.rows
ORDER BY s.name, p.rows DESC, t.name;
GO
