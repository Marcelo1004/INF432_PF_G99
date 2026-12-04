/*
===============================================================================
Proyecto: INF432 - Proyecto Final - Grupo 99
Script:   03_gold/04_sp_load_gold.sql
Propósito:
    Procedimiento almacenado gold.sp_load_gold que carga de forma idempotente:
    - Las 13 dimensiones (miembro desconocido -1, SCD Tipo 1 con MERGE y
      SCD Tipo 2 en dim_product; dim_date 2010-2027 con feriados CSV y
      dim_territory conformada con el CSV del Banco Mundial).
    - Las 6 tablas de hechos con lookup SCD2 por fecha del hecho e ISNULL(..., -1).
    Registra cifras de control (filas y montos) en ctrl.dwh_load_log.
===============================================================================
*/

USE DW_AdventureWorks_G99;
GO

CREATE OR ALTER PROCEDURE gold.sp_load_gold
    @batch_id INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @t0      DATETIME2;
    DECLARE @src     INT;
    DECLARE @rows    INT;
    DECLARE @amt_src DECIMAL(18,4);
    DECLARE @amt_ld  DECIMAL(18,4);
    DECLARE @dur     DECIMAL(10,3);
    DECLARE @today   DATE = CAST(GETDATE() AS DATE);

    BEGIN TRY
        PRINT '=====================================================';
        PRINT 'INICIANDO CARGA CAPA ORO | Batch ID: ' + CAST(@batch_id AS VARCHAR(20));
        PRINT '=====================================================';

        -- ====================================================================
        -- A. CARGA DE LAS 13 DIMENSIONES
        -- ====================================================================

        -- --------------------------------------------------------------------
        -- 1. dim_date (generada 2010-2027 + CSV de feriados comerciales)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();

        IF NOT EXISTS (SELECT 1 FROM gold.dim_date WHERE date_key = -1)
        BEGIN
            INSERT INTO gold.dim_date (
                date_key, full_date, year_number, quarter_number, quarter_name,
                month_number, month_name, year_month, week_of_year, week_start_date,
                day_of_month, day_of_week, day_name, is_weekend,
                is_holiday, holiday_name, holiday_type
            )
            VALUES (
                -1, NULL, 1900, 0, 'Unknown',
                0, 'Unknown', '1900-00', 0, NULL,
                0, 0, 'Unknown', 0,
                0, 'Unknown', 'None'
            );
        END;

        DROP TABLE IF EXISTS #tmp_dates;
        CREATE TABLE #tmp_dates (full_date DATE PRIMARY KEY);

        ;WITH date_seq AS (
            SELECT CAST('20100101' AS DATE) AS d
            UNION ALL
            SELECT DATEADD(DAY, 1, d)
            FROM date_seq
            WHERE d < '20271231'
        )
        INSERT INTO #tmp_dates (full_date)
        SELECT d FROM date_seq
        OPTION (MAXRECURSION 0);

        ;WITH holidays_dedup AS (
            SELECT holiday_date,
                   holiday_name,
                   holiday_type,
                   ROW_NUMBER() OVER (
                       PARTITION BY holiday_date
                       ORDER BY CASE WHEN country_code = 'US' THEN 0 ELSE 1 END, holiday_name
                   ) AS rn
            FROM silver.ext_holidays
        ),
        src_dates AS (
            SELECT
                CAST(CONVERT(CHAR(8), t.full_date, 112) AS INT) AS date_key,
                t.full_date,
                YEAR(t.full_date) AS year_number,
                DATEPART(QUARTER, t.full_date) AS quarter_number,
                CONCAT('Q', DATEPART(QUARTER, t.full_date)) AS quarter_name,
                MONTH(t.full_date) AS month_number,
                CASE MONTH(t.full_date)
                    WHEN 1 THEN 'January'  WHEN 2 THEN 'February' WHEN 3 THEN 'March'
                    WHEN 4 THEN 'April'    WHEN 5 THEN 'May'      WHEN 6 THEN 'June'
                    WHEN 7 THEN 'July'     WHEN 8 THEN 'August'   WHEN 9 THEN 'September'
                    WHEN 10 THEN 'October' WHEN 11 THEN 'November' ELSE 'December'
                END AS month_name,
                CONVERT(CHAR(7), t.full_date, 120) AS year_month,
                DATEPART(ISO_WEEK, t.full_date) AS week_of_year,
                -- Lunes de cada semana independiente del idioma/DATEFIRST del servidor
                DATEADD(DAY, -(DATEDIFF(DAY, '19000101', t.full_date) % 7), t.full_date) AS week_start_date,
                DAY(t.full_date) AS day_of_month,
                (DATEDIFF(DAY, '19000101', t.full_date) % 7) + 1 AS day_of_week, -- 1=Lunes..7=Domingo
                CASE (DATEDIFF(DAY, '19000101', t.full_date) % 7) + 1
                    WHEN 1 THEN 'Monday'   WHEN 2 THEN 'Tuesday' WHEN 3 THEN 'Wednesday'
                    WHEN 4 THEN 'Thursday' WHEN 5 THEN 'Friday'  WHEN 6 THEN 'Saturday'
                    ELSE 'Sunday'
                END AS day_name,
                CASE WHEN (DATEDIFF(DAY, '19000101', t.full_date) % 7) IN (5, 6) THEN 1 ELSE 0 END AS is_weekend,
                CASE WHEN h.holiday_date IS NOT NULL THEN 1 ELSE 0 END AS is_holiday,
                COALESCE(h.holiday_name, 'No Holiday') AS holiday_name,
                COALESCE(h.holiday_type, 'None') AS holiday_type
            FROM #tmp_dates t
            LEFT JOIN holidays_dedup h ON h.holiday_date = t.full_date AND h.rn = 1
        )
        MERGE gold.dim_date AS tgt
        USING src_dates AS src
           ON tgt.date_key = src.date_key
        WHEN MATCHED THEN
            UPDATE SET
                tgt.is_holiday   = src.is_holiday,
                tgt.holiday_name = src.holiday_name,
                tgt.holiday_type = src.holiday_type
        WHEN NOT MATCHED THEN
            INSERT (
                date_key, full_date, year_number, quarter_number, quarter_name,
                month_number, month_name, year_month, week_of_year, week_start_date,
                day_of_month, day_of_week, day_name, is_weekend,
                is_holiday, holiday_name, holiday_type
            )
            VALUES (
                src.date_key, src.full_date, src.year_number, src.quarter_number, src.quarter_name,
                src.month_number, src.month_name, src.year_month, src.week_of_year, src.week_start_date,
                src.day_of_month, src.day_of_week, src.day_name, src.is_weekend,
                src.is_holiday, src.holiday_name, src.holiday_type
            );

        SELECT @src = COUNT(*) FROM #tmp_dates;
        SELECT @rows = COUNT(*) FROM gold.dim_date;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.dim_date', @src, @rows, 0, @dur;

        -- --------------------------------------------------------------------
        -- 2. dim_customer (SCD Tipo 1 + anonimizada)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM silver.aw_customer;

        IF NOT EXISTS (SELECT 1 FROM gold.dim_customer WHERE customer_key = -1)
        BEGIN
            SET IDENTITY_INSERT gold.dim_customer ON;
            INSERT INTO gold.dim_customer (customer_key, customer_id, account_number, customer_type, store_name, territory_id)
            VALUES (-1, -1, 'UNKNOWN', 'Unknown', 'Unknown', NULL);
            SET IDENTITY_INSERT gold.dim_customer OFF;
        END;

        ;WITH src_cust AS (
            SELECT c.customer_id,
                   c.account_number,
                   c.customer_type,
                   COALESCE(s.store_name, 'Individual Consumer') AS store_name,
                   c.territory_id
            FROM silver.aw_customer c
            LEFT JOIN silver.aw_store s ON c.store_id = s.business_entity_id
        )
        MERGE gold.dim_customer AS tgt
        USING src_cust AS src
           ON tgt.customer_id = src.customer_id
        WHEN MATCHED AND (
               tgt.account_number <> src.account_number
            OR tgt.customer_type  <> src.customer_type
            OR tgt.store_name     <> src.store_name
            OR ISNULL(tgt.territory_id, -999) <> ISNULL(src.territory_id, -999)
        ) THEN
            UPDATE SET
                tgt.account_number = src.account_number,
                tgt.customer_type  = src.customer_type,
                tgt.store_name     = src.store_name,
                tgt.territory_id   = src.territory_id,
                tgt.dwh_updated_at = GETDATE()
        WHEN NOT MATCHED THEN
            INSERT (customer_id, account_number, customer_type, store_name, territory_id)
            VALUES (src.customer_id, src.account_number, src.customer_type, src.store_name, src.territory_id);

        SELECT @rows = COUNT(*) FROM gold.dim_customer;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.dim_customer', @src, @rows, 0, @dur;

        -- --------------------------------------------------------------------
        -- 3. dim_product (SCD Tipo 2 real con historial de costos y precios)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();

        IF NOT EXISTS (SELECT 1 FROM gold.dim_product WHERE product_key = -1)
        BEGIN
            SET IDENTITY_INSERT gold.dim_product ON;
            INSERT INTO gold.dim_product (
                product_key, product_id, product_number, product_name,
                category_name, subcategory_name, model_name, color,
                product_line, product_class, product_style,
                standard_cost, list_price, safety_stock_level, reorder_point,
                effective_start_date, effective_end_date, is_current
            )
            VALUES (
                -1, -1, 'UNKNOWN', 'Unknown Product',
                'Unknown', 'Unknown', 'Unknown', 'N/A',
                'Not Applicable', 'Not Applicable', 'Not Applicable',
                0, 0, 0, 0,
                '19000101', '99991231', 1
            );
            SET IDENTITY_INSERT gold.dim_product OFF;
        END;

        DROP TABLE IF EXISTS #src_product_versions;
        ;WITH cost_hist_ranked AS (
            SELECT pch.product_id,
                   pch.start_date,
                   pch.end_date,
                   pch.standard_cost,
                   plp.list_price AS hist_list_price,
                   ROW_NUMBER() OVER (PARTITION BY pch.product_id ORDER BY pch.start_date DESC) AS rn_desc
            FROM silver.aw_product_cost_history pch
            LEFT JOIN silver.aw_product_list_price_history plp
                   ON pch.product_id = plp.product_id
                  AND pch.start_date = plp.start_date
        )
        SELECT p.product_id,
               p.product_number,
               p.product_name,
               COALESCE(pc.category_name, 'Uncategorized') AS category_name,
               COALESCE(ps.subcategory_name, 'Uncategorized') AS subcategory_name,
               COALESCE(pm.model_name, 'No Model') AS model_name,
               p.color,
               p.product_line,
               p.product_class,
               p.product_style,
               ch.standard_cost,
               COALESCE(ch.hist_list_price, p.list_price) AS list_price,
               p.safety_stock_level,
               p.reorder_point,
               ch.start_date AS effective_start_date,
               CASE
                   WHEN ch.rn_desc = 1 THEN CAST('99991231' AS DATE)
                   ELSE COALESCE(ch.end_date, CAST('99991231' AS DATE))
               END AS effective_end_date,
               CAST(CASE WHEN ch.rn_desc = 1 THEN 1 ELSE 0 END AS BIT) AS is_current
        INTO #src_product_versions
        FROM silver.aw_product p
        INNER JOIN cost_hist_ranked ch             ON p.product_id = ch.product_id
        LEFT JOIN silver.aw_product_subcategory ps ON p.product_subcategory_id = ps.product_subcategory_id
        LEFT JOIN silver.aw_product_category pc    ON ps.product_category_id = pc.product_category_id
        LEFT JOIN silver.aw_product_model pm       ON p.product_model_id = pm.product_model_id

        UNION ALL

        SELECT p.product_id,
               p.product_number,
               p.product_name,
               COALESCE(pc.category_name, 'Uncategorized') AS category_name,
               COALESCE(ps.subcategory_name, 'Uncategorized') AS subcategory_name,
               COALESCE(pm.model_name, 'No Model') AS model_name,
               p.color,
               p.product_line,
               p.product_class,
               p.product_style,
               p.standard_cost,
               p.list_price,
               p.safety_stock_level,
               p.reorder_point,
               COALESCE(p.sell_start_date, CAST('19000101' AS DATE)) AS effective_start_date,
               CAST('99991231' AS DATE) AS effective_end_date,
               CAST(1 AS BIT) AS is_current
        FROM silver.aw_product p
        LEFT JOIN silver.aw_product_subcategory ps ON p.product_subcategory_id = ps.product_subcategory_id
        LEFT JOIN silver.aw_product_category pc    ON ps.product_category_id = pc.product_category_id
        LEFT JOIN silver.aw_product_model pm       ON p.product_model_id = pm.product_model_id
        WHERE NOT EXISTS (
            SELECT 1 FROM silver.aw_product_cost_history c WHERE c.product_id = p.product_id
        );

        SELECT @src = COUNT(*) FROM #src_product_versions;

        -- Paso SCD2-1: cerrar versión vigente si cambió costo, precio o nombre desde la última corrida
        UPDATE tgt
        SET tgt.effective_end_date = CASE
                                         WHEN tgt.effective_start_date >= @today THEN tgt.effective_start_date
                                         ELSE DATEADD(DAY, -1, @today)
                                     END,
            tgt.is_current         = 0
        FROM gold.dim_product tgt
        INNER JOIN #src_product_versions src
                ON tgt.product_id = src.product_id
               AND src.is_current = 1
        WHERE tgt.is_current = 1
          AND tgt.product_key <> -1
          AND (
                 tgt.standard_cost <> src.standard_cost
              OR tgt.list_price    <> src.list_price
              OR tgt.product_name  <> src.product_name
          );

        -- Paso SCD2-2: refrescar atributos SCD1 y vigencia esperada en versiones existentes
        UPDATE tgt
        SET tgt.product_number     = src.product_number,
            tgt.category_name      = src.category_name,
            tgt.subcategory_name   = src.subcategory_name,
            tgt.model_name         = src.model_name,
            tgt.color              = src.color,
            tgt.product_line       = src.product_line,
            tgt.product_class      = src.product_class,
            tgt.product_style      = src.product_style,
            tgt.safety_stock_level = src.safety_stock_level,
            tgt.reorder_point      = src.reorder_point,
            tgt.effective_end_date = src.effective_end_date,
            tgt.is_current         = src.is_current
        FROM gold.dim_product tgt
        INNER JOIN #src_product_versions src
                ON tgt.product_id = src.product_id
               AND tgt.effective_start_date = src.effective_start_date
        WHERE tgt.product_key <> -1
          AND tgt.standard_cost = src.standard_cost
          AND tgt.list_price    = src.list_price
          AND tgt.product_name  = src.product_name
          AND (
                 tgt.product_number     <> src.product_number
              OR tgt.category_name      <> src.category_name
              OR tgt.subcategory_name   <> src.subcategory_name
              OR tgt.model_name         <> src.model_name
              OR tgt.color              <> src.color
              OR tgt.product_line       <> src.product_line
              OR tgt.product_class      <> src.product_class
              OR tgt.product_style      <> src.product_style
              OR tgt.safety_stock_level <> src.safety_stock_level
              OR tgt.reorder_point      <> src.reorder_point
              OR tgt.effective_end_date <> src.effective_end_date
              OR tgt.is_current         <> src.is_current
          );

        -- Paso SCD2-3: insertar todas las versiones históricas faltantes o nuevas versiones vigentes
        INSERT INTO gold.dim_product (
            product_id, product_number, product_name,
            category_name, subcategory_name, model_name, color,
            product_line, product_class, product_style,
            standard_cost, list_price, safety_stock_level, reorder_point,
            effective_start_date, effective_end_date, is_current
        )
        SELECT src.product_id, src.product_number, src.product_name,
               src.category_name, src.subcategory_name, src.model_name, src.color,
               src.product_line, src.product_class, src.product_style,
               src.standard_cost, src.list_price, src.safety_stock_level, src.reorder_point,
               CASE
                   WHEN src.is_current = 1
                    AND EXISTS (
                        SELECT 1 FROM gold.dim_product prev
                        WHERE prev.product_id = src.product_id
                          AND prev.effective_start_date = src.effective_start_date
                    )
                   THEN @today
                   ELSE src.effective_start_date
               END,
               src.effective_end_date,
               src.is_current
        FROM #src_product_versions src
        WHERE NOT EXISTS (
            SELECT 1
            FROM gold.dim_product tgt
            WHERE tgt.product_id = src.product_id
              AND tgt.effective_start_date = src.effective_start_date
              AND tgt.standard_cost = src.standard_cost
              AND tgt.list_price = src.list_price
              AND tgt.product_name = src.product_name
        )
        AND NOT (
            src.is_current = 1
            AND EXISTS (
                SELECT 1
                FROM gold.dim_product tgt2
                WHERE tgt2.product_id = src.product_id
                  AND tgt2.is_current = 1
                  AND tgt2.standard_cost = src.standard_cost
                  AND tgt2.list_price = src.list_price
                  AND tgt2.product_name = src.product_name
            )
        )
        ORDER BY src.product_id, src.effective_start_date;

        SELECT @rows = COUNT(*) FROM gold.dim_product;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.dim_product', @src, @rows, 0, @dur;

        -- --------------------------------------------------------------------
        -- 4. dim_territory (SCD Tipo 1 + conformada con CSV Banco Mundial)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM silver.aw_sales_territory;

        IF NOT EXISTS (SELECT 1 FROM gold.dim_territory WHERE territory_key = -1)
        BEGIN
            SET IDENTITY_INSERT gold.dim_territory ON;
            INSERT INTO gold.dim_territory (
                territory_key, territory_id, territory_name, country_region_code,
                country_name, territory_group, wb_region, wb_income_group
            )
            VALUES (-1, -1, 'Unknown', 'XX', 'Unknown', 'Unknown', 'Unknown', 'Unknown');
            SET IDENTITY_INSERT gold.dim_territory OFF;
        END;

        ;WITH src_terr AS (
            SELECT t.territory_id,
                   t.territory_name,
                   t.country_region_code,
                   COALESCE(wb.country_name, t.country_region_code) AS country_name,
                   t.territory_group,
                   COALESCE(wb.region, 'Unknown') AS wb_region,
                   COALESCE(wb.income_group, 'Unknown') AS wb_income_group
            FROM silver.aw_sales_territory t
            LEFT JOIN silver.ext_world_bank_countries wb
                   ON t.country_region_code = wb.country_code
        )
        MERGE gold.dim_territory AS tgt
        USING src_terr AS src
           ON tgt.territory_id = src.territory_id
        WHEN MATCHED THEN
            UPDATE SET
                tgt.territory_name      = src.territory_name,
                tgt.country_region_code = src.country_region_code,
                tgt.country_name        = src.country_name,
                tgt.territory_group     = src.territory_group,
                tgt.wb_region           = src.wb_region,
                tgt.wb_income_group     = src.wb_income_group,
                tgt.dwh_updated_at      = GETDATE()
        WHEN NOT MATCHED THEN
            INSERT (territory_id, territory_name, country_region_code, country_name, territory_group, wb_region, wb_income_group)
            VALUES (src.territory_id, src.territory_name, src.country_region_code, src.country_name, src.territory_group, src.wb_region, src.wb_income_group);

        SELECT @rows = COUNT(*) FROM gold.dim_territory;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.dim_territory', @src, @rows, 0, @dur;

        -- --------------------------------------------------------------------
        -- 5. dim_salesperson (SCD Tipo 1 + anonimizada)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM silver.aw_sales_person;

        IF NOT EXISTS (SELECT 1 FROM gold.dim_salesperson WHERE salesperson_key = -1)
        BEGIN
            SET IDENTITY_INSERT gold.dim_salesperson ON;
            INSERT INTO gold.dim_salesperson (
                salesperson_key, business_entity_id, employee_code, job_title,
                gender, marital_status, hire_date, commission_pct, current_flag
            )
            VALUES (-1, -1, 'EMP-0000', 'Online / No Salesperson', 'Unknown', 'Unknown', NULL, 0, 0);
            SET IDENTITY_INSERT gold.dim_salesperson OFF;
        END;

        ;WITH src_sp AS (
            SELECT sp.business_entity_id,
                   COALESCE(e.employee_code, CONCAT('EMP-', sp.business_entity_id)) AS employee_code,
                   COALESCE(e.job_title, 'Sales Representative') AS job_title,
                   COALESCE(e.gender, 'Unknown') AS gender,
                   COALESCE(e.marital_status, 'Unknown') AS marital_status,
                   e.hire_date,
                   sp.commission_pct,
                   COALESCE(e.current_flag, 1) AS current_flag
            FROM silver.aw_sales_person sp
            LEFT JOIN silver.aw_employee e ON sp.business_entity_id = e.business_entity_id
        )
        MERGE gold.dim_salesperson AS tgt
        USING src_sp AS src
           ON tgt.business_entity_id = src.business_entity_id
        WHEN MATCHED THEN
            UPDATE SET
                tgt.employee_code  = src.employee_code,
                tgt.job_title      = src.job_title,
                tgt.gender         = src.gender,
                tgt.marital_status = src.marital_status,
                tgt.hire_date      = src.hire_date,
                tgt.commission_pct = src.commission_pct,
                tgt.current_flag   = src.current_flag,
                tgt.dwh_updated_at = GETDATE()
        WHEN NOT MATCHED THEN
            INSERT (business_entity_id, employee_code, job_title, gender, marital_status, hire_date, commission_pct, current_flag)
            VALUES (src.business_entity_id, src.employee_code, src.job_title, src.gender, src.marital_status, src.hire_date, src.commission_pct, src.current_flag);

        SELECT @rows = COUNT(*) FROM gold.dim_salesperson;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.dim_salesperson', @src, @rows, 0, @dur;

        -- --------------------------------------------------------------------
        -- 6. dim_vendor (SCD Tipo 1)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM silver.aw_vendor;

        IF NOT EXISTS (SELECT 1 FROM gold.dim_vendor WHERE vendor_key = -1)
        BEGIN
            SET IDENTITY_INSERT gold.dim_vendor ON;
            INSERT INTO gold.dim_vendor (vendor_key, business_entity_id, account_number, vendor_name, credit_rating, preferred_vendor_status, active_flag)
            VALUES (-1, -1, 'UNKNOWN', 'Unknown Vendor', 0, 0, 0);
            SET IDENTITY_INSERT gold.dim_vendor OFF;
        END;

        MERGE gold.dim_vendor AS tgt
        USING silver.aw_vendor AS src
           ON tgt.business_entity_id = src.business_entity_id
        WHEN MATCHED THEN
            UPDATE SET
                tgt.account_number          = src.account_number,
                tgt.vendor_name             = src.vendor_name,
                tgt.credit_rating           = src.credit_rating,
                tgt.preferred_vendor_status = src.preferred_vendor_status,
                tgt.active_flag             = src.active_flag,
                tgt.dwh_updated_at          = GETDATE()
        WHEN NOT MATCHED THEN
            INSERT (business_entity_id, account_number, vendor_name, credit_rating, preferred_vendor_status, active_flag)
            VALUES (src.business_entity_id, src.account_number, src.vendor_name, src.credit_rating, src.preferred_vendor_status, src.active_flag);

        SELECT @rows = COUNT(*) FROM gold.dim_vendor;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.dim_vendor', @src, @rows, 0, @dur;

        -- --------------------------------------------------------------------
        -- 7. dim_ship_method (SCD Tipo 1)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM silver.aw_ship_method;

        IF NOT EXISTS (SELECT 1 FROM gold.dim_ship_method WHERE ship_method_key = -1)
        BEGIN
            SET IDENTITY_INSERT gold.dim_ship_method ON;
            INSERT INTO gold.dim_ship_method (ship_method_key, ship_method_id, ship_method_name, ship_base, ship_rate)
            VALUES (-1, -1, 'Unknown', 0, 0);
            SET IDENTITY_INSERT gold.dim_ship_method OFF;
        END;

        MERGE gold.dim_ship_method AS tgt
        USING silver.aw_ship_method AS src
           ON tgt.ship_method_id = src.ship_method_id
        WHEN MATCHED THEN
            UPDATE SET
                tgt.ship_method_name = src.ship_method_name,
                tgt.ship_base        = src.ship_base,
                tgt.ship_rate        = src.ship_rate,
                tgt.dwh_updated_at   = GETDATE()
        WHEN NOT MATCHED THEN
            INSERT (ship_method_id, ship_method_name, ship_base, ship_rate)
            VALUES (src.ship_method_id, src.ship_method_name, src.ship_base, src.ship_rate);

        SELECT @rows = COUNT(*) FROM gold.dim_ship_method;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.dim_ship_method', @src, @rows, 0, @dur;

        -- --------------------------------------------------------------------
        -- 8. dim_special_offer (SCD Tipo 1)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM silver.aw_special_offer;

        IF NOT EXISTS (SELECT 1 FROM gold.dim_special_offer WHERE special_offer_key = -1)
        BEGIN
            SET IDENTITY_INSERT gold.dim_special_offer ON;
            INSERT INTO gold.dim_special_offer (special_offer_key, special_offer_id, offer_description, offer_type, offer_category, discount_pct)
            VALUES (-1, -1, 'Unknown Offer', 'Unknown', 'Unknown', 0);
            SET IDENTITY_INSERT gold.dim_special_offer OFF;
        END;

        MERGE gold.dim_special_offer AS tgt
        USING silver.aw_special_offer AS src
           ON tgt.special_offer_id = src.special_offer_id
        WHEN MATCHED THEN
            UPDATE SET
                tgt.offer_description = src.offer_description,
                tgt.offer_type        = src.offer_type,
                tgt.offer_category    = src.offer_category,
                tgt.discount_pct      = src.discount_pct,
                tgt.dwh_updated_at    = GETDATE()
        WHEN NOT MATCHED THEN
            INSERT (special_offer_id, offer_description, offer_type, offer_category, discount_pct)
            VALUES (src.special_offer_id, src.offer_description, src.offer_type, src.offer_category, src.discount_pct);

        SELECT @rows = COUNT(*) FROM gold.dim_special_offer;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.dim_special_offer', @src, @rows, 0, @dur;

        -- --------------------------------------------------------------------
        -- 9. dim_sales_reason (SCD Tipo 1)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM silver.aw_sales_reason;

        IF NOT EXISTS (SELECT 1 FROM gold.dim_sales_reason WHERE sales_reason_key = -1)
        BEGIN
            SET IDENTITY_INSERT gold.dim_sales_reason ON;
            INSERT INTO gold.dim_sales_reason (sales_reason_key, sales_reason_id, reason_name, reason_type)
            VALUES (-1, -1, 'Not Specified', 'Unknown');
            SET IDENTITY_INSERT gold.dim_sales_reason OFF;
        END;

        MERGE gold.dim_sales_reason AS tgt
        USING silver.aw_sales_reason AS src
           ON tgt.sales_reason_id = src.sales_reason_id
        WHEN MATCHED THEN
            UPDATE SET
                tgt.reason_name    = src.reason_name,
                tgt.reason_type    = src.reason_type,
                tgt.dwh_updated_at = GETDATE()
        WHEN NOT MATCHED THEN
            INSERT (sales_reason_id, reason_name, reason_type)
            VALUES (src.sales_reason_id, src.reason_name, src.reason_type);

        SELECT @rows = COUNT(*) FROM gold.dim_sales_reason;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.dim_sales_reason', @src, @rows, 0, @dur;

        -- --------------------------------------------------------------------
        -- 10. dim_currency (SCD Tipo 1)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM silver.aw_currency;

        IF NOT EXISTS (SELECT 1 FROM gold.dim_currency WHERE currency_key = -1)
        BEGIN
            SET IDENTITY_INSERT gold.dim_currency ON;
            INSERT INTO gold.dim_currency (currency_key, currency_code, currency_name)
            VALUES (-1, 'XXX', 'Unknown Currency');
            SET IDENTITY_INSERT gold.dim_currency OFF;
        END;

        MERGE gold.dim_currency AS tgt
        USING silver.aw_currency AS src
           ON tgt.currency_code = src.currency_code
        WHEN MATCHED THEN
            UPDATE SET
                tgt.currency_name  = src.currency_name,
                tgt.dwh_updated_at = GETDATE()
        WHEN NOT MATCHED THEN
            INSERT (currency_code, currency_name)
            VALUES (src.currency_code, src.currency_name);

        SELECT @rows = COUNT(*) FROM gold.dim_currency;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.dim_currency', @src, @rows, 0, @dur;

        -- --------------------------------------------------------------------
        -- 11. dim_location (SCD Tipo 1)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM silver.aw_location;

        IF NOT EXISTS (SELECT 1 FROM gold.dim_location WHERE location_key = -1)
        BEGIN
            SET IDENTITY_INSERT gold.dim_location ON;
            INSERT INTO gold.dim_location (location_key, location_id, location_name, cost_rate, availability)
            VALUES (-1, -1, 'Unknown Location', 0, 0);
            SET IDENTITY_INSERT gold.dim_location OFF;
        END;

        MERGE gold.dim_location AS tgt
        USING silver.aw_location AS src
           ON tgt.location_id = src.location_id
        WHEN MATCHED THEN
            UPDATE SET
                tgt.location_name  = src.location_name,
                tgt.cost_rate      = src.cost_rate,
                tgt.availability   = src.availability,
                tgt.dwh_updated_at = GETDATE()
        WHEN NOT MATCHED THEN
            INSERT (location_id, location_name, cost_rate, availability)
            VALUES (src.location_id, src.location_name, src.cost_rate, src.availability);

        SELECT @rows = COUNT(*) FROM gold.dim_location;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.dim_location', @src, @rows, 0, @dur;

        -- --------------------------------------------------------------------
        -- 12. dim_scrap_reason (SCD Tipo 1)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM silver.aw_scrap_reason;

        IF NOT EXISTS (SELECT 1 FROM gold.dim_scrap_reason WHERE scrap_reason_key = -1)
        BEGIN
            SET IDENTITY_INSERT gold.dim_scrap_reason ON;
            INSERT INTO gold.dim_scrap_reason (scrap_reason_key, scrap_reason_id, scrap_reason_name)
            VALUES (-1, -1, 'No Scrap / Not Specified');
            SET IDENTITY_INSERT gold.dim_scrap_reason OFF;
        END;

        MERGE gold.dim_scrap_reason AS tgt
        USING silver.aw_scrap_reason AS src
           ON tgt.scrap_reason_id = src.scrap_reason_id
        WHEN MATCHED THEN
            UPDATE SET
                tgt.scrap_reason_name = src.scrap_reason_name,
                tgt.dwh_updated_at    = GETDATE()
        WHEN NOT MATCHED THEN
            INSERT (scrap_reason_id, scrap_reason_name)
            VALUES (src.scrap_reason_id, src.scrap_reason_name);

        SELECT @rows = COUNT(*) FROM gold.dim_scrap_reason;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.dim_scrap_reason', @src, @rows, 0, @dur;

        -- --------------------------------------------------------------------
        -- 13. dim_channel (Online / Reseller)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SET @src = 2;

        IF NOT EXISTS (SELECT 1 FROM gold.dim_channel WHERE channel_key = -1)
        BEGIN
            SET IDENTITY_INSERT gold.dim_channel ON;
            INSERT INTO gold.dim_channel (channel_key, channel_code, channel_name, channel_description)
            VALUES (-1, 'Unknown', 'Unknown Channel', 'Canal no identificado');
            SET IDENTITY_INSERT gold.dim_channel OFF;
        END;

        MERGE gold.dim_channel AS tgt
        USING (
            SELECT 'Online'   AS channel_code, 'Online B2C'   AS channel_name, 'Ventas directas por comercio electrónico' AS channel_description
            UNION ALL
            SELECT 'Reseller' AS channel_code, 'Reseller B2B' AS channel_name, 'Ventas mayoristas a tiendas y distribuidores' AS channel_description
        ) AS src
           ON tgt.channel_code = src.channel_code
        WHEN MATCHED THEN
            UPDATE SET tgt.channel_name = src.channel_name, tgt.channel_description = src.channel_description
        WHEN NOT MATCHED THEN
            INSERT (channel_code, channel_name, channel_description)
            VALUES (src.channel_code, src.channel_name, src.channel_description);

        SELECT @rows = COUNT(*) FROM gold.dim_channel;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.dim_channel', @src, @rows, 0, @dur;

        -- ====================================================================
        -- B. CARGA IDEMPOTENTE DE LAS 6 TABLAS DE HECHOS
        -- ====================================================================

        -- --------------------------------------------------------------------
        -- HECHO 1: fact_sales (Grano: 1 línea de producto por orden de venta)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*), @amt_src = COALESCE(SUM(line_total), 0)
        FROM silver.aw_sales_order_detail;

        TRUNCATE TABLE gold.fact_sales;

        ;WITH primary_reason AS (
            SELECT sales_order_id,
                   sales_reason_id,
                   ROW_NUMBER() OVER (PARTITION BY sales_order_id ORDER BY sales_reason_id ASC) AS rn
            FROM silver.aw_sales_order_header_sales_reason
        )
        INSERT INTO gold.fact_sales (
            sales_order_id, sales_order_detail_id, sales_order_number, order_status,
            order_date_key, due_date_key, ship_date_key,
            customer_key, product_key, territory_key, salesperson_key,
            ship_method_key, special_offer_key, sales_reason_key, currency_key, channel_key,
            order_qty, unit_price, unit_price_discount, line_total,
            standard_cost, total_cost, gross_profit, gross_margin_pct,
            tax_allocated, freight_allocated
        )
        SELECT
            d.sales_order_id,
            d.sales_order_detail_id,
            h.sales_order_number,
            h.status_name,
            ISNULL(dd_ord.date_key, -1),
            ISNULL(dd_due.date_key, -1),
            ISNULL(dd_shp.date_key, -1),
            ISNULL(dc.customer_key, -1),
            ISNULL(dp.product_key, -1),
            ISNULL(dt.territory_key, -1),
            ISNULL(dsp.salesperson_key, -1),
            ISNULL(dsm.ship_method_key, -1),
            ISNULL(dso.special_offer_key, -1),
            ISNULL(dsr.sales_reason_key, -1),
            ISNULL(dcur.currency_key, -1),
            ISNULL(dch.channel_key, -1),
            d.order_qty,
            d.unit_price,
            d.unit_price_discount,
            d.line_total,
            ISNULL(dp.standard_cost, 0),
            CAST(d.order_qty * ISNULL(dp.standard_cost, 0) AS DECIMAL(18,4)),
            CAST(d.line_total - (d.order_qty * ISNULL(dp.standard_cost, 0)) AS DECIMAL(18,4)),
            CAST(
                CASE WHEN d.line_total > 0
                     THEN (d.line_total - (d.order_qty * ISNULL(dp.standard_cost, 0))) / d.line_total
                     ELSE 0
                END AS DECIMAL(10,4)
            ),
            CAST(CASE WHEN h.sub_total > 0 THEN (d.line_total / h.sub_total) * h.tax_amt ELSE 0 END AS DECIMAL(18,4)),
            CAST(CASE WHEN h.sub_total > 0 THEN (d.line_total / h.sub_total) * h.freight ELSE 0 END AS DECIMAL(18,4))
        FROM silver.aw_sales_order_detail d
        INNER JOIN silver.aw_sales_order_header h   ON d.sales_order_id = h.sales_order_id
        LEFT JOIN silver.aw_currency_rate cr        ON h.currency_rate_id = cr.currency_rate_id
        LEFT JOIN primary_reason pr                 ON h.sales_order_id = pr.sales_order_id AND pr.rn = 1
        LEFT JOIN gold.dim_date dd_ord              ON dd_ord.full_date = h.order_date
        LEFT JOIN gold.dim_date dd_due              ON dd_due.full_date = h.due_date
        LEFT JOIN gold.dim_date dd_shp              ON dd_shp.full_date = h.ship_date
        LEFT JOIN gold.dim_customer dc              ON dc.customer_id = h.customer_id
        OUTER APPLY (
            SELECT TOP 1 p_lk.product_key, p_lk.standard_cost
            FROM gold.dim_product p_lk
            WHERE p_lk.product_id = d.product_id
              AND p_lk.product_key <> -1
            ORDER BY
                CASE WHEN h.order_date BETWEEN p_lk.effective_start_date AND p_lk.effective_end_date THEN 0 ELSE 1 END,
                p_lk.is_current DESC,
                p_lk.effective_end_date DESC,
                p_lk.product_key DESC
        ) dp
        LEFT JOIN gold.dim_territory dt             ON dt.territory_id = h.territory_id
        LEFT JOIN gold.dim_salesperson dsp          ON dsp.business_entity_id = h.sales_person_id
        LEFT JOIN gold.dim_ship_method dsm          ON dsm.ship_method_id = h.ship_method_id
        LEFT JOIN gold.dim_special_offer dso        ON dso.special_offer_id = d.special_offer_id
        LEFT JOIN gold.dim_sales_reason dsr         ON dsr.sales_reason_id = pr.sales_reason_id
        LEFT JOIN gold.dim_currency dcur            ON dcur.currency_code = COALESCE(cr.to_currency_code, 'USD')
        LEFT JOIN gold.dim_channel dch              ON dch.channel_code = h.channel_code
        ORDER BY d.sales_order_id, d.sales_order_detail_id;

        SET @rows = @@ROWCOUNT;
        SELECT @amt_ld = COALESCE(SUM(line_total), 0) FROM gold.fact_sales;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.fact_sales', @src, @rows, 0, @dur, 'OK', NULL, @amt_src, @amt_ld;

        -- --------------------------------------------------------------------
        -- HECHO 2: fact_purchases (Grano: 1 línea de compra a proveedor)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*), @amt_src = COALESCE(SUM(line_total), 0)
        FROM silver.aw_purchase_order_detail;

        TRUNCATE TABLE gold.fact_purchases;

        INSERT INTO gold.fact_purchases (
            purchase_order_id, purchase_order_detail_id, order_status,
            order_date_key, due_date_key, product_key, vendor_key, ship_method_key,
            order_qty, unit_price, line_total, received_qty, rejected_qty, stocked_qty
        )
        SELECT
            d.purchase_order_id,
            d.purchase_order_detail_id,
            h.status_name,
            ISNULL(dd_ord.date_key, -1),
            ISNULL(dd_due.date_key, -1),
            ISNULL(dp.product_key, -1),
            ISNULL(dv.vendor_key, -1),
            ISNULL(dsm.ship_method_key, -1),
            d.order_qty,
            d.unit_price,
            d.line_total,
            d.received_qty,
            d.rejected_qty,
            d.stocked_qty
        FROM silver.aw_purchase_order_detail d
        INNER JOIN silver.aw_purchase_order_header h ON d.purchase_order_id = h.purchase_order_id
        LEFT JOIN gold.dim_date dd_ord               ON dd_ord.full_date = h.order_date
        LEFT JOIN gold.dim_date dd_due               ON dd_due.full_date = d.due_date
        OUTER APPLY (
            SELECT TOP 1 p_lk.product_key
            FROM gold.dim_product p_lk
            WHERE p_lk.product_id = d.product_id
              AND p_lk.product_key <> -1
            ORDER BY
                CASE WHEN h.order_date BETWEEN p_lk.effective_start_date AND p_lk.effective_end_date THEN 0 ELSE 1 END,
                p_lk.is_current DESC,
                p_lk.effective_end_date DESC,
                p_lk.product_key DESC
        ) dp
        LEFT JOIN gold.dim_vendor dv                 ON dv.business_entity_id = h.vendor_id
        LEFT JOIN gold.dim_ship_method dsm           ON dsm.ship_method_id = h.ship_method_id
        ORDER BY d.purchase_order_id, d.purchase_order_detail_id;

        SET @rows = @@ROWCOUNT;
        SELECT @amt_ld = COALESCE(SUM(line_total), 0) FROM gold.fact_purchases;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.fact_purchases', @src, @rows, 0, @dur, 'OK', NULL, @amt_src, @amt_ld;

        -- --------------------------------------------------------------------
        -- HECHO 3: fact_work_orders (Grano: 1 orden de fabricación en planta)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM silver.aw_work_order;

        TRUNCATE TABLE gold.fact_work_orders;

        INSERT INTO gold.fact_work_orders (
            work_order_id, start_date_key, end_date_key, due_date_key,
            product_key, scrap_reason_key, order_qty, stocked_qty, scrapped_qty,
            scrap_rate_pct, lead_time_days
        )
        SELECT
            wo.work_order_id,
            ISNULL(dd_st.date_key, -1),
            ISNULL(dd_en.date_key, -1),
            ISNULL(dd_du.date_key, -1),
            ISNULL(dp.product_key, -1),
            ISNULL(dsr.scrap_reason_key, -1),
            wo.order_qty,
            wo.stocked_qty,
            wo.scrapped_qty,
            CAST(CASE WHEN wo.order_qty > 0 THEN CAST(wo.scrapped_qty AS DECIMAL(10,4)) / wo.order_qty ELSE 0 END AS DECIMAL(10,4)),
            CASE WHEN wo.end_date IS NOT NULL THEN DATEDIFF(DAY, wo.start_date, wo.end_date) ELSE NULL END
        FROM silver.aw_work_order wo
        LEFT JOIN gold.dim_date dd_st        ON dd_st.full_date = wo.start_date
        LEFT JOIN gold.dim_date dd_en        ON dd_en.full_date = wo.end_date
        LEFT JOIN gold.dim_date dd_du        ON dd_du.full_date = wo.due_date
        OUTER APPLY (
            SELECT TOP 1 p_lk.product_key
            FROM gold.dim_product p_lk
            WHERE p_lk.product_id = wo.product_id
              AND p_lk.product_key <> -1
            ORDER BY
                CASE WHEN wo.start_date BETWEEN p_lk.effective_start_date AND p_lk.effective_end_date THEN 0 ELSE 1 END,
                p_lk.is_current DESC,
                p_lk.effective_end_date DESC,
                p_lk.product_key DESC
        ) dp
        LEFT JOIN gold.dim_scrap_reason dsr  ON dsr.scrap_reason_id = wo.scrap_reason_id
        ORDER BY wo.work_order_id;

        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.fact_work_orders', @src, @rows, 0, @dur;

        -- --------------------------------------------------------------------
        -- HECHO 4: fact_inventory (Grano: saldo actual por producto y ubicación)
        --          Usa fecha única de corte más reciente (2014-08-12) para todo el saldo.
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*),
               @amt_src = COALESCE(SUM(CAST(i.quantity * COALESCE(p.standard_cost, 0) AS DECIMAL(18,4))), 0)
        FROM silver.aw_product_inventory i
        LEFT JOIN silver.aw_product p ON i.product_id = p.product_id;

        DECLARE @inv_snapshot_key INT;
        SELECT @inv_snapshot_key = ISNULL(dd.date_key, -1)
        FROM (SELECT MAX(CAST(modified_date AS DATE)) AS snap_dt FROM silver.aw_product_inventory) s
        LEFT JOIN gold.dim_date dd ON dd.full_date = s.snap_dt;

        TRUNCATE TABLE gold.fact_inventory;

        INSERT INTO gold.fact_inventory (
            snapshot_date_key, product_key, location_key,
            shelf, bin, quantity, safety_stock_level, reorder_point, inventory_value
        )
        SELECT
            ISNULL(@inv_snapshot_key, -1),
            ISNULL(dp.product_key, -1),
            ISNULL(dl.location_key, -1),
            i.shelf,
            i.bin,
            i.quantity,
            ISNULL(dp.safety_stock_level, 0),
            ISNULL(dp.reorder_point, 0),
            CAST(i.quantity * ISNULL(dp.standard_cost, 0) AS DECIMAL(18,4))
        FROM silver.aw_product_inventory i
        OUTER APPLY (
            SELECT TOP 1 p_lk.product_key, p_lk.standard_cost, p_lk.safety_stock_level, p_lk.reorder_point
            FROM gold.dim_product p_lk
            WHERE p_lk.product_id = i.product_id
              AND p_lk.product_key <> -1
              AND p_lk.is_current = 1
            ORDER BY p_lk.product_key DESC
        ) dp
        LEFT JOIN gold.dim_location dl  ON dl.location_id = i.location_id
        ORDER BY i.product_id, i.location_id;

        SET @rows = @@ROWCOUNT;
        SELECT @amt_ld = COALESCE(SUM(inventory_value), 0) FROM gold.fact_inventory;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.fact_inventory', @src, @rows, 0, @dur, 'OK', NULL, @amt_src, @amt_ld;

        -- --------------------------------------------------------------------
        -- HECHO 5: fact_currency_rates (Grano: cotización diaria de divisas)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM silver.aw_currency_rate;

        TRUNCATE TABLE gold.fact_currency_rates;

        INSERT INTO gold.fact_currency_rates (
            currency_rate_id, rate_date_key, from_currency_key, to_currency_key,
            average_rate, end_of_day_rate
        )
        SELECT
            cr.currency_rate_id,
            ISNULL(dd.date_key, -1),
            ISNULL(df.currency_key, -1),
            ISNULL(dt.currency_key, -1),
            cr.average_rate,
            cr.end_of_day_rate
        FROM silver.aw_currency_rate cr
        LEFT JOIN gold.dim_date dd     ON dd.full_date = cr.currency_rate_date
        LEFT JOIN gold.dim_currency df ON df.currency_code = cr.from_currency_code
        LEFT JOIN gold.dim_currency dt ON dt.currency_code = cr.to_currency_code
        ORDER BY cr.currency_rate_id;

        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.fact_currency_rates', @src, @rows, 0, @dur;

        -- --------------------------------------------------------------------
        -- HECHO 6: fact_sales_quotas (Grano: cuota trimestral por vendedor)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*), @amt_src = COALESCE(SUM(sales_quota), 0)
        FROM silver.aw_sales_person_quota_history;

        TRUNCATE TABLE gold.fact_sales_quotas;

        INSERT INTO gold.fact_sales_quotas (
            quota_date_key, salesperson_key, territory_key, sales_quota
        )
        SELECT
            ISNULL(dd.date_key, -1),
            ISNULL(dsp.salesperson_key, -1),
            ISNULL(dt.territory_key, -1),
            q.sales_quota
        FROM silver.aw_sales_person_quota_history q
        LEFT JOIN silver.aw_sales_person sp  ON q.business_entity_id = sp.business_entity_id
        LEFT JOIN gold.dim_date dd           ON dd.full_date = q.quota_date
        LEFT JOIN gold.dim_salesperson dsp   ON dsp.business_entity_id = q.business_entity_id
        LEFT JOIN gold.dim_territory dt      ON dt.territory_id = sp.territory_id
        ORDER BY q.business_entity_id, q.quota_date;

        SET @rows = @@ROWCOUNT;
        SELECT @amt_ld = COALESCE(SUM(sales_quota), 0) FROM gold.fact_sales_quotas;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'gold.fact_sales_quotas', @src, @rows, 0, @dur, 'OK', NULL, @amt_src, @amt_ld;

        PRINT 'CARGA CAPA ORO COMPLETADA SIN ERRORES.';
    END TRY
    BEGIN CATCH
        DECLARE @err NVARCHAR(MAX) = ERROR_MESSAGE();
        EXEC ctrl.sp_log_step @batch_id, 'gold', 'ERROR_GLOBAL_GOLD', 0, 0, 0, 0, 'ERROR', @err;
        THROW;
    END CATCH
END;
GO
