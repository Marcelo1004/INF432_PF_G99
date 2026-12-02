/*
===============================================================================
Proyecto: INF432 - Proyecto Final - Grupo 99
Script:   02_silver/02_sp_load_silver.sql
Propósito:
    Procedimiento almacenado silver.sp_load_silver que transforma, limpia,
    tipa, estandariza y deduplica las 29 tablas desde Bronce hacia Plata.
    Registra TODAS las filas inválidas o duplicadas en ctrl.dwh_rejected_rows
    y cifras de control exactas (filas y montos) en ctrl.dwh_load_log.
===============================================================================
*/

USE DW_AdventureWorks_G99;
GO

CREATE OR ALTER PROCEDURE silver.sp_load_silver
    @batch_id INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @t0      DATETIME2;
    DECLARE @src     INT;
    DECLARE @rows    INT;
    DECLARE @rej     INT;
    DECLARE @amt_src DECIMAL(18,4);
    DECLARE @amt_ld  DECIMAL(18,4);
    DECLARE @dur     DECIMAL(10,3);

    BEGIN TRY
        PRINT '=====================================================';
        PRINT 'INICIANDO CARGA CAPA PLATA | Batch ID: ' + CAST(@batch_id AS VARCHAR(20));
        PRINT '=====================================================';

        -- --------------------------------------------------------------------
        -- 1. SalesOrderHeader
        -- Reglas: sales_order_id/order_date/customer_id no nulos, total_due >= 0,
        --         sin duplicados por sales_order_id (conserva última modified_date).
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*),
               @amt_src = COALESCE(SUM(CAST(total_due AS DECIMAL(18,4))), 0)
        FROM bronze.aw_sales_order_header;

        ;WITH cte AS (
            SELECT *,
                   ROW_NUMBER() OVER (PARTITION BY sales_order_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_sales_order_header
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_sales_order_header', CAST(sales_order_id AS NVARCHAR(50)),
               CASE
                   WHEN sales_order_id IS NULL OR order_date IS NULL OR customer_id IS NULL THEN 'NULL_REQUIRED_KEY'
                   WHEN total_due < 0 OR sub_total < 0 THEN 'NEGATIVE_AMOUNT'
                   WHEN rn > 1 THEN 'DUPLICATE_BUSINESS_KEY'
               END,
               CONCAT('order=', sales_order_number, ';total=', total_due)
        FROM cte
        WHERE sales_order_id IS NULL OR order_date IS NULL OR customer_id IS NULL
           OR total_due < 0 OR sub_total < 0 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_sales_order_header;
        ;WITH cte AS (
            SELECT *,
                   ROW_NUMBER() OVER (PARTITION BY sales_order_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_sales_order_header
        )
        INSERT INTO silver.aw_sales_order_header (
            sales_order_id, revision_number, order_date, due_date, ship_date,
            status_code, status_name, online_order_flag, channel_code,
            sales_order_number, purchase_order_number, account_number,
            customer_id, sales_person_id, territory_id, ship_method_id, currency_rate_id,
            sub_total, tax_amt, freight, total_due, modified_date
        )
        SELECT sales_order_id, revision_number, CAST(order_date AS DATE), CAST(due_date AS DATE), CAST(ship_date AS DATE),
               status,
               CASE status
                   WHEN 1 THEN 'In Process'
                   WHEN 2 THEN 'Approved'
                   WHEN 3 THEN 'Backordered'
                   WHEN 4 THEN 'Rejected'
                   WHEN 5 THEN 'Shipped'
                   WHEN 6 THEN 'Cancelled'
                   ELSE 'Unknown'
               END,
               online_order_flag,
               CASE WHEN online_order_flag = 1 THEN 'Online' ELSE 'Reseller' END,
               TRIM(sales_order_number), TRIM(purchase_order_number), TRIM(account_number),
               customer_id, sales_person_id, territory_id, ship_method_id, currency_rate_id,
               CAST(sub_total AS DECIMAL(18,4)), CAST(tax_amt AS DECIMAL(18,4)),
               CAST(freight AS DECIMAL(18,4)), CAST(total_due AS DECIMAL(18,4)), modified_date
        FROM cte
        WHERE sales_order_id IS NOT NULL AND order_date IS NOT NULL AND customer_id IS NOT NULL
          AND total_due >= 0 AND sub_total >= 0 AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SELECT @amt_ld = COALESCE(SUM(total_due), 0) FROM silver.aw_sales_order_header;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_sales_order_header', @src, @rows, @rej, @dur, 'OK', NULL, @amt_src, @amt_ld;

        -- --------------------------------------------------------------------
        -- 2. SalesOrderDetail
        -- Reglas: order_qty > 0, unit_price >= 0, line_total > 0, descuento [0,1]
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*),
               @amt_src = COALESCE(SUM(CAST(line_total AS DECIMAL(18,4))), 0)
        FROM bronze.aw_sales_order_detail;

        ;WITH cte AS (
            SELECT *,
                   ROW_NUMBER() OVER (PARTITION BY sales_order_id, sales_order_detail_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_sales_order_detail
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_sales_order_detail',
               CONCAT(sales_order_id, '-', sales_order_detail_id),
               CASE
                   WHEN sales_order_id IS NULL OR sales_order_detail_id IS NULL OR product_id IS NULL THEN 'NULL_REQUIRED_KEY'
                   WHEN order_qty <= 0 OR unit_price < 0 OR line_total <= 0 THEN 'INVALID_QTY_OR_AMOUNT'
                   WHEN unit_price_discount < 0 OR unit_price_discount > 1 THEN 'INVALID_DISCOUNT'
                   WHEN rn > 1 THEN 'DUPLICATE_BUSINESS_KEY'
               END,
               CONCAT('qty=', order_qty, ';price=', unit_price, ';total=', line_total)
        FROM cte
        WHERE sales_order_id IS NULL OR sales_order_detail_id IS NULL OR product_id IS NULL
           OR order_qty <= 0 OR unit_price < 0 OR line_total <= 0
           OR unit_price_discount < 0 OR unit_price_discount > 1 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_sales_order_detail;
        ;WITH cte AS (
            SELECT *,
                   ROW_NUMBER() OVER (PARTITION BY sales_order_id, sales_order_detail_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_sales_order_detail
        )
        INSERT INTO silver.aw_sales_order_detail (
            sales_order_id, sales_order_detail_id, carrier_tracking_number, order_qty,
            product_id, special_offer_id, unit_price, unit_price_discount, line_total, modified_date
        )
        SELECT sales_order_id, sales_order_detail_id, TRIM(carrier_tracking_number), order_qty,
               product_id, special_offer_id, CAST(unit_price AS DECIMAL(18,4)),
               CAST(unit_price_discount AS DECIMAL(10,4)), CAST(line_total AS DECIMAL(18,4)), modified_date
        FROM cte
        WHERE sales_order_id IS NOT NULL AND sales_order_detail_id IS NOT NULL AND product_id IS NOT NULL
          AND order_qty > 0 AND unit_price >= 0 AND line_total > 0
          AND unit_price_discount >= 0 AND unit_price_discount <= 1 AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SELECT @amt_ld = COALESCE(SUM(line_total), 0) FROM silver.aw_sales_order_detail;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_sales_order_detail', @src, @rows, @rej, @dur, 'OK', NULL, @amt_src, @amt_ld;

        -- --------------------------------------------------------------------
        -- 3. PurchaseOrderHeader
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*),
               @amt_src = COALESCE(SUM(CAST(total_due AS DECIMAL(18,4))), 0)
        FROM bronze.aw_purchase_order_header;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY purchase_order_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_purchase_order_header
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_purchase_order_header', CAST(purchase_order_id AS NVARCHAR(50)),
               CASE WHEN purchase_order_id IS NULL OR order_date IS NULL THEN 'NULL_REQUIRED_KEY'
                    WHEN total_due < 0 THEN 'NEGATIVE_AMOUNT'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               CONCAT('vendor=', vendor_id, ';total=', total_due)
        FROM cte
        WHERE purchase_order_id IS NULL OR order_date IS NULL OR total_due < 0 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_purchase_order_header;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY purchase_order_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_purchase_order_header
        )
        INSERT INTO silver.aw_purchase_order_header (
            purchase_order_id, revision_number, status_code, status_name, employee_id, vendor_id,
            ship_method_id, order_date, ship_date, sub_total, tax_amt, freight, total_due, modified_date
        )
        SELECT purchase_order_id, revision_number, status,
               CASE status WHEN 1 THEN 'Pending' WHEN 2 THEN 'Approved' WHEN 3 THEN 'Rejected' WHEN 4 THEN 'Complete' ELSE 'Unknown' END,
               employee_id, vendor_id, ship_method_id, CAST(order_date AS DATE), CAST(ship_date AS DATE),
               CAST(sub_total AS DECIMAL(18,4)), CAST(tax_amt AS DECIMAL(18,4)),
               CAST(freight AS DECIMAL(18,4)), CAST(total_due AS DECIMAL(18,4)), modified_date
        FROM cte
        WHERE purchase_order_id IS NOT NULL AND order_date IS NOT NULL AND total_due >= 0 AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SELECT @amt_ld = COALESCE(SUM(total_due), 0) FROM silver.aw_purchase_order_header;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_purchase_order_header', @src, @rows, @rej, @dur, 'OK', NULL, @amt_src, @amt_ld;

        -- --------------------------------------------------------------------
        -- 4. PurchaseOrderDetail
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*),
               @amt_src = COALESCE(SUM(CAST(line_total AS DECIMAL(18,4))), 0)
        FROM bronze.aw_purchase_order_detail;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY purchase_order_id, purchase_order_detail_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_purchase_order_detail
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_purchase_order_detail', CONCAT(purchase_order_id, '-', purchase_order_detail_id),
               CASE WHEN purchase_order_id IS NULL OR purchase_order_detail_id IS NULL OR due_date IS NULL OR product_id IS NULL THEN 'NULL_REQUIRED_KEY'
                    WHEN order_qty <= 0 OR unit_price < 0 OR line_total < 0 THEN 'INVALID_QTY_OR_AMOUNT'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               CONCAT('qty=', order_qty, ';price=', unit_price)
        FROM cte
        WHERE purchase_order_id IS NULL OR purchase_order_detail_id IS NULL OR due_date IS NULL OR product_id IS NULL
           OR order_qty <= 0 OR unit_price < 0 OR line_total < 0 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_purchase_order_detail;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY purchase_order_id, purchase_order_detail_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_purchase_order_detail
        )
        INSERT INTO silver.aw_purchase_order_detail (
            purchase_order_id, purchase_order_detail_id, due_date, order_qty, product_id,
            unit_price, line_total, received_qty, rejected_qty, stocked_qty, modified_date
        )
        SELECT purchase_order_id, purchase_order_detail_id, CAST(due_date AS DATE), order_qty, product_id,
               CAST(unit_price AS DECIMAL(18,4)), CAST(line_total AS DECIMAL(18,4)),
               CAST(received_qty AS DECIMAL(10,2)), CAST(rejected_qty AS DECIMAL(10,2)),
               CAST(stocked_qty AS DECIMAL(10,2)), modified_date
        FROM cte
        WHERE purchase_order_id IS NOT NULL AND purchase_order_detail_id IS NOT NULL AND due_date IS NOT NULL AND product_id IS NOT NULL
          AND order_qty > 0 AND unit_price >= 0 AND line_total >= 0 AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SELECT @amt_ld = COALESCE(SUM(line_total), 0) FROM silver.aw_purchase_order_detail;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_purchase_order_detail', @src, @rows, @rej, @dur, 'OK', NULL, @amt_src, @amt_ld;

        -- --------------------------------------------------------------------
        -- 5. WorkOrder
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_work_order;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY work_order_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_work_order
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_work_order', CAST(work_order_id AS NVARCHAR(50)),
               CASE WHEN work_order_id IS NULL OR product_id IS NULL OR start_date IS NULL OR due_date IS NULL THEN 'NULL_REQUIRED_KEY'
                    WHEN order_qty <= 0 OR scrapped_qty < 0 THEN 'INVALID_PRODUCTION_QTY'
                    WHEN end_date IS NOT NULL AND end_date < start_date THEN 'END_BEFORE_START_DATE'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               CONCAT('order_qty=', order_qty, ';scrap=', scrapped_qty)
        FROM cte
        WHERE work_order_id IS NULL OR product_id IS NULL OR start_date IS NULL OR due_date IS NULL
           OR order_qty <= 0 OR scrapped_qty < 0 OR (end_date IS NOT NULL AND end_date < start_date) OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_work_order;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY work_order_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_work_order
        )
        INSERT INTO silver.aw_work_order (
            work_order_id, product_id, order_qty, stocked_qty, scrapped_qty,
            start_date, end_date, due_date, scrap_reason_id, modified_date
        )
        SELECT work_order_id, product_id, order_qty, stocked_qty, scrapped_qty,
               CAST(start_date AS DATE), CAST(end_date AS DATE), CAST(due_date AS DATE),
               scrap_reason_id, modified_date
        FROM cte
        WHERE work_order_id IS NOT NULL AND product_id IS NOT NULL AND start_date IS NOT NULL AND due_date IS NOT NULL
          AND order_qty > 0 AND scrapped_qty >= 0 AND (end_date IS NULL OR end_date >= start_date) AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_work_order', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 6. ProductInventory
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_product_inventory;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY product_id, location_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_product_inventory
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_product_inventory', CONCAT(product_id, '-', location_id),
               CASE WHEN product_id IS NULL OR location_id IS NULL THEN 'NULL_REQUIRED_KEY'
                    WHEN quantity < 0 THEN 'NEGATIVE_INVENTORY'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               CONCAT('qty=', quantity)
        FROM cte
        WHERE product_id IS NULL OR location_id IS NULL OR quantity < 0 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_product_inventory;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY product_id, location_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_product_inventory
        )
        INSERT INTO silver.aw_product_inventory (product_id, location_id, shelf, bin, quantity, modified_date)
        SELECT product_id, location_id, UPPER(TRIM(COALESCE(shelf, 'N/A'))), bin, quantity, modified_date
        FROM cte
        WHERE product_id IS NOT NULL AND location_id IS NOT NULL AND quantity >= 0 AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_product_inventory', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 7. CurrencyRate
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_currency_rate;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY currency_rate_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_currency_rate
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_currency_rate', CAST(currency_rate_id AS NVARCHAR(50)),
               CASE WHEN currency_rate_id IS NULL OR currency_rate_date IS NULL THEN 'NULL_REQUIRED_KEY'
                    WHEN average_rate <= 0 OR end_of_day_rate <= 0 THEN 'NON_POSITIVE_RATE'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               CONCAT(from_currency_code, '->', to_currency_code, ':', average_rate)
        FROM cte
        WHERE currency_rate_id IS NULL OR currency_rate_date IS NULL OR average_rate <= 0 OR end_of_day_rate <= 0 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_currency_rate;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY currency_rate_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_currency_rate
        )
        INSERT INTO silver.aw_currency_rate (
            currency_rate_id, currency_rate_date, from_currency_code, to_currency_code,
            average_rate, end_of_day_rate, modified_date
        )
        SELECT currency_rate_id, CAST(currency_rate_date AS DATE),
               UPPER(TRIM(from_currency_code)), UPPER(TRIM(to_currency_code)),
               CAST(average_rate AS DECIMAL(18,6)), CAST(end_of_day_rate AS DECIMAL(18,6)), modified_date
        FROM cte
        WHERE currency_rate_id IS NOT NULL AND currency_rate_date IS NOT NULL
          AND average_rate > 0 AND end_of_day_rate > 0 AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_currency_rate', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 8. SalesPersonQuotaHistory
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*),
               @amt_src = COALESCE(SUM(CAST(sales_quota AS DECIMAL(18,4))), 0)
        FROM bronze.aw_sales_person_quota_history;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY business_entity_id, CAST(quota_date AS DATE) ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_sales_person_quota_history
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_sales_person_quota_history', CONCAT(business_entity_id, '-', CAST(quota_date AS DATE)),
               CASE WHEN business_entity_id IS NULL OR quota_date IS NULL THEN 'NULL_REQUIRED_KEY'
                    WHEN sales_quota <= 0 THEN 'NON_POSITIVE_QUOTA'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               CONCAT('quota=', sales_quota)
        FROM cte
        WHERE business_entity_id IS NULL OR quota_date IS NULL OR sales_quota <= 0 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_sales_person_quota_history;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY business_entity_id, CAST(quota_date AS DATE) ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_sales_person_quota_history
        )
        INSERT INTO silver.aw_sales_person_quota_history (business_entity_id, quota_date, sales_quota, modified_date)
        SELECT business_entity_id, CAST(quota_date AS DATE), CAST(sales_quota AS DECIMAL(18,4)), modified_date
        FROM cte
        WHERE business_entity_id IS NOT NULL AND quota_date IS NOT NULL AND sales_quota > 0 AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SELECT @amt_ld = COALESCE(SUM(sales_quota), 0) FROM silver.aw_sales_person_quota_history;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_sales_person_quota_history', @src, @rows, @rej, @dur, 'OK', NULL, @amt_src, @amt_ld;

        -- --------------------------------------------------------------------
        -- 9. Customer (clasifica B2B vs B2C, anonimizado por account_number)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_customer;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_customer
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_customer', CAST(customer_id AS NVARCHAR(50)), 'DUPLICATE_OR_NULL_KEY', account_number
        FROM cte WHERE customer_id IS NULL OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_customer;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_customer
        )
        INSERT INTO silver.aw_customer (customer_id, person_id, store_id, territory_id, account_number, customer_type, modified_date)
        SELECT customer_id, person_id, store_id, territory_id, UPPER(TRIM(account_number)),
               CASE WHEN store_id IS NOT NULL THEN 'B2B' ELSE 'B2C' END,
               modified_date
        FROM cte
        WHERE customer_id IS NOT NULL AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_customer', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 10. Store
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_store;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY business_entity_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_store
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_store', CAST(business_entity_id AS NVARCHAR(50)),
               CASE WHEN business_entity_id IS NULL OR store_name IS NULL THEN 'NULL_REQUIRED_KEY'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               store_name
        FROM cte
        WHERE business_entity_id IS NULL OR store_name IS NULL OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_store;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY business_entity_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_store
        )
        INSERT INTO silver.aw_store (business_entity_id, store_name, sales_person_id, modified_date)
        SELECT business_entity_id, TRIM(store_name), sales_person_id, modified_date
        FROM cte WHERE business_entity_id IS NOT NULL AND store_name IS NOT NULL AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_store', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 11. Product (estandariza línea, clase, estilo, color y costos >= 0)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_product;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_product
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_product', CAST(product_id AS NVARCHAR(50)),
               CASE WHEN product_id IS NULL THEN 'NULL_REQUIRED_KEY'
                    WHEN standard_cost < 0 OR list_price < 0 THEN 'NEGATIVE_COST_OR_PRICE'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               CONCAT(product_number, ';cost=', standard_cost, ';price=', list_price)
        FROM cte
        WHERE product_id IS NULL OR standard_cost < 0 OR list_price < 0 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_product;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_product
        )
        INSERT INTO silver.aw_product (
            product_id, product_name, product_number, make_flag, finished_goods_flag,
            color, safety_stock_level, reorder_point, standard_cost, list_price,
            product_size, product_line, product_class, product_style,
            product_subcategory_id, product_model_id, sell_start_date, sell_end_date,
            discontinued_date, modified_date
        )
        SELECT product_id, TRIM(product_name), UPPER(TRIM(product_number)), make_flag, finished_goods_flag,
               COALESCE(NULLIF(TRIM(color), ''), 'N/A'),
               safety_stock_level, reorder_point,
               CAST(standard_cost AS DECIMAL(18,4)), CAST(list_price AS DECIMAL(18,4)),
               COALESCE(NULLIF(TRIM(product_size), ''), 'N/A'),
               CASE UPPER(TRIM(COALESCE(product_line, '')))
                   WHEN 'R' THEN 'Road'
                   WHEN 'M' THEN 'Mountain'
                   WHEN 'T' THEN 'Touring'
                   WHEN 'S' THEN 'Standard'
                   ELSE 'Not Applicable'
               END,
               CASE UPPER(TRIM(COALESCE(product_class, '')))
                   WHEN 'H' THEN 'High'
                   WHEN 'M' THEN 'Medium'
                   WHEN 'L' THEN 'Low'
                   ELSE 'Not Applicable'
               END,
               CASE UPPER(TRIM(COALESCE(product_style, '')))
                   WHEN 'W' THEN 'Womens'
                   WHEN 'M' THEN 'Mens'
                   WHEN 'U' THEN 'Universal'
                   ELSE 'Not Applicable'
               END,
               product_subcategory_id, product_model_id,
               CAST(sell_start_date AS DATE), CAST(sell_end_date AS DATE), CAST(discontinued_date AS DATE),
               modified_date
        FROM cte
        WHERE product_id IS NOT NULL AND standard_cost >= 0 AND list_price >= 0 AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_product', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 12. ProductSubcategory
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_product_subcategory;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY product_subcategory_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_product_subcategory
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_product_subcategory', CAST(product_subcategory_id AS NVARCHAR(50)),
               CASE WHEN product_subcategory_id IS NULL OR product_category_id IS NULL THEN 'NULL_REQUIRED_KEY'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               subcategory_name
        FROM cte
        WHERE product_subcategory_id IS NULL OR product_category_id IS NULL OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_product_subcategory;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY product_subcategory_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_product_subcategory
        )
        INSERT INTO silver.aw_product_subcategory (product_subcategory_id, product_category_id, subcategory_name, modified_date)
        SELECT product_subcategory_id, product_category_id, TRIM(subcategory_name), modified_date
        FROM cte
        WHERE product_subcategory_id IS NOT NULL AND product_category_id IS NOT NULL AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_product_subcategory', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 13. ProductCategory
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_product_category;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY product_category_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_product_category
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_product_category', CAST(product_category_id AS NVARCHAR(50)),
               CASE WHEN product_category_id IS NULL THEN 'NULL_REQUIRED_KEY' ELSE 'DUPLICATE_BUSINESS_KEY' END,
               category_name
        FROM cte
        WHERE product_category_id IS NULL OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_product_category;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY product_category_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_product_category
        )
        INSERT INTO silver.aw_product_category (product_category_id, category_name, modified_date)
        SELECT product_category_id, TRIM(category_name), modified_date
        FROM cte
        WHERE product_category_id IS NOT NULL AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_product_category', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 14. ProductModel
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_product_model;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY product_model_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_product_model
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_product_model', CAST(product_model_id AS NVARCHAR(50)),
               CASE WHEN product_model_id IS NULL THEN 'NULL_REQUIRED_KEY' ELSE 'DUPLICATE_BUSINESS_KEY' END,
               model_name
        FROM cte
        WHERE product_model_id IS NULL OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_product_model;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY product_model_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_product_model
        )
        INSERT INTO silver.aw_product_model (product_model_id, model_name, modified_date)
        SELECT product_model_id, TRIM(model_name), modified_date
        FROM cte
        WHERE product_model_id IS NOT NULL AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_product_model', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 15. SalesTerritory (normaliza country_region_code a ISO-2 en mayúsculas)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_sales_territory;

        ;WITH cte AS (
            SELECT *,
                   UPPER(TRIM(country_region_code)) AS cc_norm,
                   ROW_NUMBER() OVER (PARTITION BY territory_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_sales_territory
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_sales_territory', CAST(territory_id AS NVARCHAR(50)),
               CASE WHEN territory_id IS NULL THEN 'NULL_REQUIRED_KEY'
                    WHEN cc_norm IS NULL OR LEN(cc_norm) <> 2 THEN 'INVALID_COUNTRY_CODE'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               CONCAT(territory_name, ';country=', country_region_code)
        FROM cte
        WHERE territory_id IS NULL OR cc_norm IS NULL OR LEN(cc_norm) <> 2 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_sales_territory;
        ;WITH cte AS (
            SELECT *,
                   UPPER(TRIM(country_region_code)) AS cc_norm,
                   ROW_NUMBER() OVER (PARTITION BY territory_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_sales_territory
        )
        INSERT INTO silver.aw_sales_territory (
            territory_id, territory_name, country_region_code, territory_group,
            sales_ytd, sales_last_year, modified_date
        )
        SELECT territory_id, TRIM(territory_name), cc_norm, TRIM(territory_group),
               CAST(sales_ytd AS DECIMAL(18,4)), CAST(sales_last_year AS DECIMAL(18,4)), modified_date
        FROM cte
        WHERE territory_id IS NOT NULL AND cc_norm IS NOT NULL AND LEN(cc_norm) = 2 AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_sales_territory', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 16. SalesPerson
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_sales_person;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY business_entity_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_sales_person
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_sales_person', CAST(business_entity_id AS NVARCHAR(50)),
               CASE WHEN business_entity_id IS NULL THEN 'NULL_REQUIRED_KEY'
                    WHEN commission_pct < 0 THEN 'NEGATIVE_COMMISSION'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               CONCAT('quota=', sales_quota, ';comm=', commission_pct)
        FROM cte
        WHERE business_entity_id IS NULL OR commission_pct < 0 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_sales_person;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY business_entity_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_sales_person
        )
        INSERT INTO silver.aw_sales_person (
            business_entity_id, territory_id, sales_quota, bonus,
            commission_pct, sales_ytd, sales_last_year, modified_date
        )
        SELECT business_entity_id, territory_id,
               CAST(COALESCE(sales_quota, 0) AS DECIMAL(18,4)),
               CAST(COALESCE(bonus, 0) AS DECIMAL(18,4)),
               CAST(COALESCE(commission_pct, 0) AS DECIMAL(10,4)),
               CAST(sales_ytd AS DECIMAL(18,4)), CAST(sales_last_year AS DECIMAL(18,4)), modified_date
        FROM cte
        WHERE business_entity_id IS NOT NULL AND (commission_pct IS NULL OR commission_pct >= 0) AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_sales_person', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 17. Employee (estandariza género, estado civil y genera código anónimo)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_employee;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY business_entity_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_employee
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_employee', CAST(business_entity_id AS NVARCHAR(50)),
               CASE WHEN business_entity_id IS NULL OR hire_date IS NULL THEN 'NULL_REQUIRED_KEY'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               job_title
        FROM cte
        WHERE business_entity_id IS NULL OR hire_date IS NULL OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_employee;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY business_entity_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_employee
        )
        INSERT INTO silver.aw_employee (
            business_entity_id, employee_code, job_title, birth_date,
            marital_status, gender, hire_date, salaried_flag, current_flag, modified_date
        )
        SELECT business_entity_id,
               CONCAT('EMP-', RIGHT('0000' + CAST(business_entity_id AS VARCHAR(10)), 4)),
               TRIM(job_title),
               CASE WHEN birth_date > CAST(GETDATE() AS DATE) THEN NULL ELSE birth_date END,
               CASE UPPER(TRIM(marital_status)) WHEN 'M' THEN 'Married' WHEN 'S' THEN 'Single' ELSE 'Unknown' END,
               CASE UPPER(TRIM(gender)) WHEN 'M' THEN 'Male' WHEN 'F' THEN 'Female' ELSE 'Unknown' END,
               hire_date, salaried_flag, current_flag, modified_date
        FROM cte
        WHERE business_entity_id IS NOT NULL AND hire_date IS NOT NULL AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_employee', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 18. Vendor
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_vendor;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY business_entity_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_vendor
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_vendor', CAST(business_entity_id AS NVARCHAR(50)),
               CASE WHEN business_entity_id IS NULL THEN 'NULL_REQUIRED_KEY' ELSE 'DUPLICATE_BUSINESS_KEY' END,
               CONCAT(account_number, ';', vendor_name)
        FROM cte
        WHERE business_entity_id IS NULL OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_vendor;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY business_entity_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_vendor
        )
        INSERT INTO silver.aw_vendor (
            business_entity_id, account_number, vendor_name, credit_rating,
            preferred_vendor_status, active_flag, modified_date
        )
        SELECT business_entity_id, UPPER(TRIM(account_number)), TRIM(vendor_name), credit_rating,
               preferred_vendor_status, active_flag, modified_date
        FROM cte
        WHERE business_entity_id IS NOT NULL AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_vendor', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 19. ShipMethod
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_ship_method;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY ship_method_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_ship_method
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_ship_method', CAST(ship_method_id AS NVARCHAR(50)),
               CASE WHEN ship_method_id IS NULL THEN 'NULL_REQUIRED_KEY'
                    WHEN ship_base < 0 OR ship_rate < 0 THEN 'NEGATIVE_RATE'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               ship_method_name
        FROM cte
        WHERE ship_method_id IS NULL OR ship_base < 0 OR ship_rate < 0 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_ship_method;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY ship_method_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_ship_method
        )
        INSERT INTO silver.aw_ship_method (ship_method_id, ship_method_name, ship_base, ship_rate, modified_date)
        SELECT ship_method_id, TRIM(ship_method_name),
               CAST(ship_base AS DECIMAL(18,4)), CAST(ship_rate AS DECIMAL(18,4)), modified_date
        FROM cte
        WHERE ship_method_id IS NOT NULL AND ship_base >= 0 AND ship_rate >= 0 AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_ship_method', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 20. SpecialOffer
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_special_offer;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY special_offer_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_special_offer
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_special_offer', CAST(special_offer_id AS NVARCHAR(50)),
               CASE WHEN special_offer_id IS NULL OR start_date IS NULL OR end_date IS NULL THEN 'NULL_REQUIRED_KEY'
                    WHEN discount_pct < 0 OR discount_pct > 1 THEN 'INVALID_DISCOUNT'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               CONCAT(offer_type, ';disc=', discount_pct)
        FROM cte
        WHERE special_offer_id IS NULL OR start_date IS NULL OR end_date IS NULL
           OR discount_pct < 0 OR discount_pct > 1 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_special_offer;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY special_offer_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_special_offer
        )
        INSERT INTO silver.aw_special_offer (
            special_offer_id, offer_description, discount_pct, offer_type, offer_category,
            start_date, end_date, min_qty, max_qty, modified_date
        )
        SELECT special_offer_id, TRIM(offer_description), CAST(discount_pct AS DECIMAL(10,4)),
               TRIM(offer_type), TRIM(offer_category),
               CAST(start_date AS DATE), CAST(end_date AS DATE), min_qty, max_qty, modified_date
        FROM cte
        WHERE special_offer_id IS NOT NULL AND start_date IS NOT NULL AND end_date IS NOT NULL
          AND discount_pct >= 0 AND discount_pct <= 1 AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_special_offer', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 21. SalesReason
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_sales_reason;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY sales_reason_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_sales_reason
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_sales_reason', CAST(sales_reason_id AS NVARCHAR(50)),
               CASE WHEN sales_reason_id IS NULL THEN 'NULL_REQUIRED_KEY' ELSE 'DUPLICATE_BUSINESS_KEY' END,
               reason_name
        FROM cte
        WHERE sales_reason_id IS NULL OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_sales_reason;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY sales_reason_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_sales_reason
        )
        INSERT INTO silver.aw_sales_reason (sales_reason_id, reason_name, reason_type, modified_date)
        SELECT sales_reason_id, TRIM(reason_name), TRIM(reason_type), modified_date
        FROM cte
        WHERE sales_reason_id IS NOT NULL AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_sales_reason', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 22. SalesOrderHeaderSalesReason
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_sales_order_header_sales_reason;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY sales_order_id, sales_reason_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_sales_order_header_sales_reason
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_sales_order_header_sales_reason', CONCAT(sales_order_id, '-', sales_reason_id),
               CASE WHEN sales_order_id IS NULL OR sales_reason_id IS NULL THEN 'NULL_REQUIRED_KEY'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               CONCAT('order=', sales_order_id, ';reason=', sales_reason_id)
        FROM cte
        WHERE sales_order_id IS NULL OR sales_reason_id IS NULL OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_sales_order_header_sales_reason;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY sales_order_id, sales_reason_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_sales_order_header_sales_reason
        )
        INSERT INTO silver.aw_sales_order_header_sales_reason (sales_order_id, sales_reason_id, modified_date)
        SELECT sales_order_id, sales_reason_id, modified_date
        FROM cte
        WHERE sales_order_id IS NOT NULL AND sales_reason_id IS NOT NULL AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_sales_order_header_sales_reason', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 23. Currency
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_currency;

        ;WITH cte AS (
            SELECT *,
                   UPPER(TRIM(currency_code)) AS cur_norm,
                   ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(currency_code)) ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_currency
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_currency', currency_code,
               CASE WHEN cur_norm IS NULL OR LEN(cur_norm) <> 3 THEN 'INVALID_CURRENCY_CODE'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               currency_name
        FROM cte
        WHERE cur_norm IS NULL OR LEN(cur_norm) <> 3 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_currency;
        ;WITH cte AS (
            SELECT *,
                   UPPER(TRIM(currency_code)) AS cur_norm,
                   ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(currency_code)) ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_currency
        )
        INSERT INTO silver.aw_currency (currency_code, currency_name, modified_date)
        SELECT cur_norm, TRIM(currency_name), modified_date
        FROM cte
        WHERE cur_norm IS NOT NULL AND LEN(cur_norm) = 3 AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_currency', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 24. Location
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_location;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY location_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_location
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_location', CAST(location_id AS NVARCHAR(50)),
               CASE WHEN location_id IS NULL THEN 'NULL_REQUIRED_KEY'
                    WHEN cost_rate < 0 OR availability < 0 THEN 'NEGATIVE_RATE_OR_AVAILABILITY'
                    ELSE 'DUPLICATE_BUSINESS_KEY' END,
               location_name
        FROM cte
        WHERE location_id IS NULL OR cost_rate < 0 OR availability < 0 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_location;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY location_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_location
        )
        INSERT INTO silver.aw_location (location_id, location_name, cost_rate, availability, modified_date)
        SELECT location_id, TRIM(location_name), CAST(cost_rate AS DECIMAL(18,4)),
               CAST(availability AS DECIMAL(10,2)), modified_date
        FROM cte
        WHERE location_id IS NOT NULL AND cost_rate >= 0 AND availability >= 0 AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_location', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 25. ScrapReason
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_scrap_reason;

        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY scrap_reason_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_scrap_reason
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_scrap_reason', CAST(scrap_reason_id AS NVARCHAR(50)),
               CASE WHEN scrap_reason_id IS NULL THEN 'NULL_REQUIRED_KEY' ELSE 'DUPLICATE_BUSINESS_KEY' END,
               scrap_reason_name
        FROM cte
        WHERE scrap_reason_id IS NULL OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_scrap_reason;
        ;WITH cte AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY scrap_reason_id ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_scrap_reason
        )
        INSERT INTO silver.aw_scrap_reason (scrap_reason_id, scrap_reason_name, modified_date)
        SELECT scrap_reason_id, TRIM(scrap_reason_name), modified_date
        FROM cte
        WHERE scrap_reason_id IS NOT NULL AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_scrap_reason', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 26. ProductCostHistory (historial real de costos SCD2)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_product_cost_history;

        ;WITH cte AS (
            SELECT *,
                   ROW_NUMBER() OVER (PARTITION BY product_id, CAST(start_date AS DATE) ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_product_cost_history
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_product_cost_history',
               CONCAT(product_id, '-', CONVERT(VARCHAR(10), CAST(start_date AS DATE), 23)),
               CASE
                   WHEN product_id IS NULL OR start_date IS NULL THEN 'NULL_REQUIRED_KEY'
                   WHEN standard_cost < 0 THEN 'NEGATIVE_COST'
                   WHEN end_date IS NOT NULL AND CAST(end_date AS DATE) < CAST(start_date AS DATE) THEN 'END_BEFORE_START_DATE'
                   ELSE 'DUPLICATE_BUSINESS_KEY'
               END,
               CONCAT('cost=', standard_cost)
        FROM cte
        WHERE product_id IS NULL OR start_date IS NULL OR standard_cost < 0
           OR (end_date IS NOT NULL AND CAST(end_date AS DATE) < CAST(start_date AS DATE)) OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_product_cost_history;
        ;WITH cte AS (
            SELECT *,
                   ROW_NUMBER() OVER (PARTITION BY product_id, CAST(start_date AS DATE) ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_product_cost_history
        )
        INSERT INTO silver.aw_product_cost_history (product_id, start_date, end_date, standard_cost, modified_date)
        SELECT product_id, CAST(start_date AS DATE), CAST(end_date AS DATE),
               CAST(standard_cost AS DECIMAL(18,4)), modified_date
        FROM cte
        WHERE product_id IS NOT NULL AND start_date IS NOT NULL AND standard_cost >= 0
          AND (end_date IS NULL OR CAST(end_date AS DATE) >= CAST(start_date AS DATE)) AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_product_cost_history', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 27. ProductListPriceHistory (historial real de precios SCD2)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.aw_product_list_price_history;

        ;WITH cte AS (
            SELECT *,
                   ROW_NUMBER() OVER (PARTITION BY product_id, CAST(start_date AS DATE) ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_product_list_price_history
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.aw_product_list_price_history',
               CONCAT(product_id, '-', CONVERT(VARCHAR(10), CAST(start_date AS DATE), 23)),
               CASE
                   WHEN product_id IS NULL OR start_date IS NULL THEN 'NULL_REQUIRED_KEY'
                   WHEN list_price < 0 THEN 'NEGATIVE_PRICE'
                   WHEN end_date IS NOT NULL AND CAST(end_date AS DATE) < CAST(start_date AS DATE) THEN 'END_BEFORE_START_DATE'
                   ELSE 'DUPLICATE_BUSINESS_KEY'
               END,
               CONCAT('price=', list_price)
        FROM cte
        WHERE product_id IS NULL OR start_date IS NULL OR list_price < 0
           OR (end_date IS NOT NULL AND CAST(end_date AS DATE) < CAST(start_date AS DATE)) OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.aw_product_list_price_history;
        ;WITH cte AS (
            SELECT *,
                   ROW_NUMBER() OVER (PARTITION BY product_id, CAST(start_date AS DATE) ORDER BY modified_date DESC) AS rn
            FROM bronze.aw_product_list_price_history
        )
        INSERT INTO silver.aw_product_list_price_history (product_id, start_date, end_date, list_price, modified_date)
        SELECT product_id, CAST(start_date AS DATE), CAST(end_date AS DATE),
               CAST(list_price AS DECIMAL(18,4)), modified_date
        FROM cte
        WHERE product_id IS NOT NULL AND start_date IS NOT NULL AND list_price >= 0
          AND (end_date IS NULL OR CAST(end_date AS DATE) >= CAST(start_date AS DATE)) AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.aw_product_list_price_history', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 28. CSV Externo: Feriados Comerciales (tipado ISO 23 a DATE y deduplicación)
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.ext_holidays;

        ;WITH cte AS (
            SELECT COALESCE(TRY_CONVERT(DATE, TRIM(holiday_date), 23), TRY_CAST(TRIM(holiday_date) AS DATE)) AS dt,
                   UPPER(TRIM(country_code)) AS cc,
                   TRIM(holiday_name) AS hn,
                   TRIM(holiday_type) AS ht,
                   holiday_date AS raw_dt,
                   ROW_NUMBER() OVER (
                       PARTITION BY COALESCE(TRY_CONVERT(DATE, TRIM(holiday_date), 23), TRY_CAST(TRIM(holiday_date) AS DATE)), UPPER(TRIM(country_code))
                       ORDER BY TRIM(holiday_name)
                   ) AS rn
            FROM bronze.ext_holidays
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.ext_holidays', CONCAT(raw_dt, '-', cc),
               CASE WHEN dt IS NULL THEN 'INVALID_DATE_FORMAT'
                    WHEN LEN(cc) <> 2 THEN 'INVALID_COUNTRY_CODE'
                    ELSE 'DUPLICATE_HOLIDAY' END,
               CONCAT(raw_dt, ',', cc, ',', hn)
        FROM cte
        WHERE dt IS NULL OR LEN(cc) <> 2 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.ext_holidays;
        ;WITH cte AS (
            SELECT COALESCE(TRY_CONVERT(DATE, TRIM(holiday_date), 23), TRY_CAST(TRIM(holiday_date) AS DATE)) AS dt,
                   UPPER(TRIM(country_code)) AS cc,
                   TRIM(holiday_name) AS hn,
                   COALESCE(NULLIF(TRIM(holiday_type), ''), 'Public') AS ht,
                   ROW_NUMBER() OVER (
                       PARTITION BY COALESCE(TRY_CONVERT(DATE, TRIM(holiday_date), 23), TRY_CAST(TRIM(holiday_date) AS DATE)), UPPER(TRIM(country_code))
                       ORDER BY TRIM(holiday_name)
                   ) AS rn
            FROM bronze.ext_holidays
        )
        INSERT INTO silver.ext_holidays (holiday_date, country_code, holiday_name, holiday_type)
        SELECT dt, cc, hn, ht
        FROM cte
        WHERE dt IS NOT NULL AND LEN(cc) = 2 AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.ext_holidays', @src, @rows, @rej, @dur;

        -- --------------------------------------------------------------------
        -- 29. CSV Externo: Países Banco Mundial (TRIM, UPPER y deduplicación)
        --     Detecta y envía a cuarentena el duplicado 'us ' del archivo crudo.
        -- --------------------------------------------------------------------
        SET @t0 = SYSDATETIME();
        SELECT @src = COUNT(*) FROM bronze.ext_world_bank_countries;

        ;WITH cte AS (
            SELECT UPPER(TRIM(country_code)) AS cc,
                   TRIM(country_name) AS cn,
                   TRIM(region) AS rg,
                   TRIM(income_group) AS ig,
                   country_code AS raw_cc,
                   ROW_NUMBER() OVER (
                       PARTITION BY UPPER(TRIM(country_code))
                       ORDER BY CASE WHEN country_code = UPPER(TRIM(country_code)) THEN 0 ELSE 1 END, TRIM(country_name)
                   ) AS rn
            FROM bronze.ext_world_bank_countries
        )
        INSERT INTO ctrl.dwh_rejected_rows (batch_id, source_table, business_key, rule_violated, raw_payload)
        SELECT @batch_id, 'bronze.ext_world_bank_countries', raw_cc,
               CASE WHEN cc IS NULL OR LEN(cc) <> 2 THEN 'INVALID_COUNTRY_CODE'
                    ELSE 'DUPLICATE_COUNTRY_CODE' END,
               CONCAT('raw_code=[', raw_cc, '];name=', cn, ';region=', rg)
        FROM cte
        WHERE cc IS NULL OR LEN(cc) <> 2 OR rn > 1;
        SET @rej = @@ROWCOUNT;

        TRUNCATE TABLE silver.ext_world_bank_countries;
        ;WITH cte AS (
            SELECT UPPER(TRIM(country_code)) AS cc,
                   TRIM(country_name) AS cn,
                   COALESCE(NULLIF(TRIM(region), ''), 'Unknown') AS rg,
                   COALESCE(NULLIF(TRIM(income_group), ''), 'Unknown') AS ig,
                   ROW_NUMBER() OVER (
                       PARTITION BY UPPER(TRIM(country_code))
                       ORDER BY CASE WHEN country_code = UPPER(TRIM(country_code)) THEN 0 ELSE 1 END, TRIM(country_name)
                   ) AS rn
            FROM bronze.ext_world_bank_countries
        )
        INSERT INTO silver.ext_world_bank_countries (country_code, country_name, region, income_group)
        SELECT cc, cn, rg, ig
        FROM cte
        WHERE cc IS NOT NULL AND LEN(cc) = 2 AND rn = 1;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'silver.ext_world_bank_countries', @src, @rows, @rej, @dur;

        PRINT 'CARGA CAPA PLATA COMPLETADA SIN ERRORES.';
    END TRY
    BEGIN CATCH
        DECLARE @err NVARCHAR(MAX) = ERROR_MESSAGE();
        EXEC ctrl.sp_log_step @batch_id, 'silver', 'ERROR_GLOBAL_SILVER', 0, 0, 0, 0, 'ERROR', @err;
        THROW;
    END CATCH
END;
GO
