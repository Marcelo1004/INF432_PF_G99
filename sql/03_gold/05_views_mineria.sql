/*
===============================================================================
Proyecto: INF432 - Proyecto Final - Grupo 99
Script:   03_gold/05_views_mineria.sql
Propósito:
    Crea las vistas analíticas en la capa Oro que alimentan directamente los
    4 notebooks de minería de datos en Python:
    1. gold.vw_ml_monthly_sales -> Prophet y SARIMAX (36 meses completos Online B2C)
    2. gold.vw_ml_weekly_sales  -> Referencia semanal (160 semanas completas)
    3. gold.vw_ml_customer_rfm  -> k-means (segmentación RFM de clientes)
    4. gold.vw_ml_b2c_repeat_purchase -> Árbol de decisión (recompra B2C, D3)
===============================================================================
*/

USE DW_AdventureWorks_G99;
GO

-- 1. Serie mensual de ventas Online B2C para Prophet y SARIMAX (Decisión 1)
--    Rango exacto 2011-06-01 a 2014-05-31 = 36 meses completos (cumple >= 36 períodos)
--    y evita la facturación por lotes irregulares del canal Reseller y los meses truncados.
CREATE OR ALTER VIEW gold.vw_ml_monthly_sales AS
SELECT
    DATEFROMPARTS(dd.year_number, dd.month_number, 1)              AS month_start_date,
    (dd.year_number * 10000) + (dd.month_number * 100) + 1         AS date_key,
    dd.year_month,
    SUM(f.line_total)                                              AS total_sales,
    SUM(f.gross_profit)                                            AS total_profit,
    SUM(f.order_qty)                                               AS total_qty,
    COUNT(DISTINCT f.sales_order_id)                               AS order_count,
    COUNT(DISTINCT CASE WHEN dd.is_holiday = 1 THEN dd.date_key END) AS holiday_days
FROM gold.fact_sales f
INNER JOIN gold.dim_date dd     ON f.order_date_key = dd.date_key
INNER JOIN gold.dim_channel dch ON f.channel_key = dch.channel_key
WHERE dd.full_date BETWEEN '20110601' AND '20140531'
  AND dch.channel_code = 'Online'
GROUP BY dd.year_number, dd.month_number, dd.year_month;
GO

-- 2. Serie semanal completa de ventas totales (160 semanas completas)
CREATE OR ALTER VIEW gold.vw_ml_weekly_sales AS
SELECT
    dd.week_start_date,
    CAST(CONVERT(CHAR(8), dd.week_start_date, 112) AS INT) AS date_key,
    SUM(f.line_total)                                      AS total_sales,
    SUM(f.gross_profit)                                    AS total_profit,
    SUM(f.order_qty)                                       AS total_qty,
    COUNT(DISTINCT f.sales_order_id)                       AS order_count,
    COUNT(DISTINCT CASE WHEN dd.is_holiday = 1 THEN dd.date_key END) AS holiday_days
FROM gold.fact_sales f
INNER JOIN gold.dim_date dd ON f.order_date_key = dd.date_key
WHERE dd.full_date BETWEEN '20110606' AND '20140629'
GROUP BY dd.week_start_date;
GO

-- 3. Perfil RFM por cliente para k-means (Decisión 2)
CREATE OR ALTER VIEW gold.vw_ml_customer_rfm AS
WITH max_dt AS (
    SELECT MAX(dd.full_date) AS ref_date
    FROM gold.fact_sales f
    INNER JOIN gold.dim_date dd ON f.order_date_key = dd.date_key
)
SELECT
    dc.customer_key,
    dc.customer_id,
    dc.account_number,
    dc.customer_type,
    DATEDIFF(DAY, MAX(dd.full_date), MAX(m.ref_date))      AS recency_days,
    COUNT(DISTINCT f.sales_order_id)                       AS frequency_orders,
    SUM(f.line_total)                                      AS monetary_total,
    CAST(SUM(f.line_total) / NULLIF(COUNT(DISTINCT f.sales_order_id), 0) AS DECIMAL(18,4)) AS avg_ticket,
    SUM(f.order_qty)                                       AS total_qty,
    AVG(f.unit_price_discount)                             AS avg_discount_pct
FROM gold.fact_sales f
INNER JOIN gold.dim_customer dc ON f.customer_key = dc.customer_key
INNER JOIN gold.dim_date dd     ON f.order_date_key = dd.date_key
CROSS JOIN max_dt m
WHERE dc.customer_key <> -1
GROUP BY dc.customer_key, dc.customer_id, dc.account_number, dc.customer_type;
GO

-- 4. Dataset de primera compra Online B2C para Árbol de Decisión (Decisión 3)
--    Ventana fija de observación de 180 días desde la primera compra (is_repeat_180d),
--    garantizando horizonte idéntico para toda la cohorte 2011-05-31 a 2013-12-31
--    (datos observados hasta 2014-06-30). Predictores estrictos del primer pedido.
DROP VIEW IF EXISTS gold.vw_ml_order_margin;
GO

CREATE OR ALTER VIEW gold.vw_ml_b2c_repeat_purchase AS
WITH cust_orders AS (
    SELECT
        f.customer_key,
        dc.customer_id,
        dc.account_number,
        f.sales_order_id,
        MIN(dd.full_date)                                       AS order_date,
        MIN(dd.date_key)                                        AS order_date_key,
        MIN(dd.quarter_number)                                  AS order_quarter,
        MAX(CAST(dd.is_weekend AS INT))                         AS is_weekend,
        MAX(CAST(dd.is_holiday AS INT))                         AS is_holiday,
        MIN(f.territory_key)                                    AS territory_key,
        MIN(dt.territory_group)                                 AS territory_group,
        MIN(dt.country_region_code)                             AS country_code,
        MIN(dt.wb_income_group)                                 AS wb_income_group,
        MIN(dsr.reason_type)                                    AS sales_reason_type,
        CAST(SUM(f.line_total) AS DECIMAL(18,4))                AS first_order_amount,
        SUM(f.order_qty)                                        AS first_order_qty,
        COUNT(*)                                                AS first_order_lines,
        CAST(AVG(f.unit_price) AS DECIMAL(18,4))                AS first_avg_unit_price,
        CAST(MAX(f.unit_price) AS DECIMAL(18,4))                AS first_max_unit_price,
        CAST(MAX(f.unit_price_discount) AS DECIMAL(10,4))       AS first_max_discount,
        MAX(CASE WHEN dp.category_name = 'Bikes' THEN 1 ELSE 0 END)       AS bought_bikes,
        MAX(CASE WHEN dp.category_name = 'Accessories' THEN 1 ELSE 0 END) AS bought_accessories,
        MAX(CASE WHEN dp.category_name = 'Clothing' THEN 1 ELSE 0 END)    AS bought_clothing,
        COALESCE(MIN(CASE WHEN dp.category_name = 'Bikes' THEN dp.subcategory_name END), 'No Bike') AS bike_subcategory,
        COALESCE(MIN(CASE WHEN dp.category_name = 'Bikes' THEN dp.product_line END), 'No Bike')     AS bike_product_line
    FROM gold.fact_sales f
    INNER JOIN gold.dim_channel dch       ON f.channel_key = dch.channel_key
    INNER JOIN gold.dim_customer dc       ON f.customer_key = dc.customer_key
    INNER JOIN gold.dim_date dd           ON f.order_date_key = dd.date_key
    INNER JOIN gold.dim_product dp        ON f.product_key = dp.product_key
    INNER JOIN gold.dim_territory dt      ON f.territory_key = dt.territory_key
    INNER JOIN gold.dim_sales_reason dsr  ON f.sales_reason_key = dsr.sales_reason_key
    WHERE dch.channel_code = 'Online'
      AND dc.customer_key <> -1
    GROUP BY f.customer_key, dc.customer_id, dc.account_number, f.sales_order_id
),
ranked AS (
    SELECT
        *,
        ROW_NUMBER() OVER (PARTITION BY customer_key ORDER BY order_date, sales_order_id) AS ord_rn,
        LEAD(order_date) OVER (PARTITION BY customer_key ORDER BY order_date, sales_order_id) AS second_order_date,
        COUNT(*) OVER (PARTITION BY customer_key) AS total_orders
    FROM cust_orders
)
SELECT
    customer_key,
    customer_id,
    account_number,
    sales_order_id AS first_order_id,
    order_date     AS first_order_date,
    order_date_key AS first_order_date_key,
    territory_key,
    CASE WHEN order_date <= '20131231' THEN 'cohort_2011_2013' ELSE 'scoring_2014' END AS cohort_flag,
    first_order_amount,
    first_order_qty,
    first_order_lines,
    first_avg_unit_price,
    first_max_unit_price,
    first_max_discount,
    bought_bikes,
    bought_accessories,
    bought_clothing,
    bike_subcategory,
    bike_product_line,
    order_quarter,
    is_weekend,
    is_holiday,
    territory_group,
    country_code,
    wb_income_group,
    sales_reason_type,
    total_orders,
    DATEDIFF(DAY, order_date, second_order_date) AS days_to_second_order,
    CASE
        WHEN second_order_date IS NOT NULL AND DATEDIFF(DAY, order_date, second_order_date) <= 180
        THEN 1 ELSE 0
    END AS is_repeat_180d,
    CASE WHEN total_orders >= 2 THEN 1 ELSE 0 END AS is_repeat_buyer
FROM ranked
WHERE ord_rn = 1;
GO
