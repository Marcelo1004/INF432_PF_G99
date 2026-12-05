/*
===============================================================================
Proyecto: INF432 - Proyecto Final - Grupo 99
Script:   04_consultas/01_consultas_olap.sql
Propósito:
    6 consultas analíticas OLAP sobre la capa Oro ligadas a las 4 decisiones
    de la matriz (D1-D4), utilizando ROLLUP, CUBE y funciones de ventana (SUM OVER,
    AVG OVER, LAG, DENSE_RANK).
===============================================================================
*/

USE DW_AdventureWorks_G99;
GO

-- ============================================================================
-- CONSULTA 1 (Decisión 1 - Operaciones):
-- Ventas, costo y margen bruto jerárquico por Año y Categoría usando ROLLUP
-- ============================================================================
SELECT
    CASE WHEN GROUPING(dd.year_number) = 1 THEN 'TOTAL GENERAL'
         ELSE CAST(dd.year_number AS VARCHAR(10)) END          AS anio,
    CASE WHEN GROUPING(dp.category_name) = 1 THEN 'SUBTOTAL ANIO'
         ELSE dp.category_name END                             AS categoria,
    COUNT(DISTINCT f.sales_order_id)                           AS total_ordenes,
    SUM(f.order_qty)                                           AS unidades_vendidas,
    CAST(SUM(f.line_total) AS DECIMAL(18,2))                   AS ventas_netas,
    CAST(SUM(f.gross_profit) AS DECIMAL(18,2))                 AS utilidad_bruta,
    CAST(100.0 * SUM(f.gross_profit) / NULLIF(SUM(f.line_total), 0) AS DECIMAL(6,2)) AS margen_bruto_pct
FROM gold.fact_sales f
INNER JOIN gold.dim_date dd    ON f.order_date_key = dd.date_key
INNER JOIN gold.dim_product dp ON f.product_key = dp.product_key
GROUP BY ROLLUP(dd.year_number, dp.category_name)
ORDER BY GROUPING(dd.year_number), dd.year_number, GROUPING(dp.category_name), ventas_netas DESC;
GO

-- ============================================================================
-- CONSULTA 2 (Decisiones D2 y D3 - Comercial / Segmentación y Recompra B2C):
-- Matriz multidimensional Territorio x Canal x Tipo de Cliente usando CUBE
-- ============================================================================
SELECT
    CASE WHEN GROUPING(dt.territory_group) = 1 THEN 'TODOS LOS TERRITORIOS'
         ELSE dt.territory_group END                           AS region_comercial,
    CASE WHEN GROUPING(dch.channel_name) = 1 THEN 'TODOS LOS CANALES'
         ELSE dch.channel_name END                             AS canal,
    CASE WHEN GROUPING(dc.customer_type) = 1 THEN 'TODOS LOS TIPOS'
         ELSE dc.customer_type END                             AS tipo_cliente,
    COUNT(DISTINCT f.customer_key)                             AS clientes_activos,
    COUNT(DISTINCT f.sales_order_id)                           AS total_ordenes,
    CAST(SUM(f.line_total) AS DECIMAL(18,2))                   AS ventas_netas,
    CAST(SUM(f.line_total) / NULLIF(COUNT(DISTINCT f.sales_order_id), 0) AS DECIMAL(18,2)) AS ticket_promedio
FROM gold.fact_sales f
INNER JOIN gold.dim_territory dt ON f.territory_key = dt.territory_key
INNER JOIN gold.dim_channel dch  ON f.channel_key = dch.channel_key
INNER JOIN gold.dim_customer dc  ON f.customer_key = dc.customer_key
GROUP BY CUBE(dt.territory_group, dch.channel_name, dc.customer_type)
ORDER BY GROUPING(dt.territory_group), dt.territory_group,
         GROUPING(dch.channel_name), dch.channel_name,
         GROUPING(dc.customer_type), ventas_netas DESC;
GO

-- ============================================================================
-- CONSULTA 3 (Decisión 1 - Tendencia y Estacionalidad):
-- Ventas mensuales con acumulado anual (YTD), promedio móvil 3M y variación YoY
-- usando funciones de ventana (SUM OVER, AVG OVER, LAG)
-- ============================================================================
WITH ventas_mensuales AS (
    SELECT
        dd.year_number,
        dd.month_number,
        dd.year_month,
        CAST(SUM(f.line_total) AS DECIMAL(18,2)) AS ventas_mes
    FROM gold.fact_sales f
    INNER JOIN gold.dim_date dd ON f.order_date_key = dd.date_key
    GROUP BY dd.year_number, dd.month_number, dd.year_month
)
SELECT
    year_month                                                 AS periodo,
    ventas_mes,
    CAST(SUM(ventas_mes) OVER (
        PARTITION BY year_number
        ORDER BY month_number
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS DECIMAL(18,2))                                        AS acumulado_ytd,
    CAST(AVG(ventas_mes) OVER (
        ORDER BY year_number, month_number
        ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
    ) AS DECIMAL(18,2))                                        AS promedio_movil_3m,
    LAG(ventas_mes, 12) OVER (ORDER BY year_number, month_number) AS ventas_mismo_mes_anio_ant,
    CAST(
        100.0 * (ventas_mes - LAG(ventas_mes, 12) OVER (ORDER BY year_number, month_number))
        / NULLIF(LAG(ventas_mes, 12) OVER (ORDER BY year_number, month_number), 0)
    AS DECIMAL(8,2))                                           AS variacion_yoy_pct
FROM ventas_mensuales
ORDER BY year_number, month_number;
GO

-- ============================================================================
-- CONSULTA 4 (Decisión 2 - Comercial):
-- Top 3 productos más vendidos por país (conformado con Banco Mundial)
-- usando DENSE_RANK y participación porcentual con SUM OVER
-- ============================================================================
WITH ventas_pais_prod AS (
    SELECT
        dt.country_name,
        dt.wb_income_group,
        dp.category_name,
        dp.product_name,
        CAST(SUM(f.line_total) AS DECIMAL(18,2)) AS ventas_producto
    FROM gold.fact_sales f
    INNER JOIN gold.dim_territory dt ON f.territory_key = dt.territory_key
    INNER JOIN gold.dim_product dp   ON f.product_key = dp.product_key
    GROUP BY dt.country_name, dt.wb_income_group, dp.category_name, dp.product_name
),
ranking AS (
    SELECT *,
        DENSE_RANK() OVER (PARTITION BY country_name ORDER BY ventas_producto DESC) AS puesto_pais,
        CAST(100.0 * ventas_producto / NULLIF(SUM(ventas_producto) OVER (PARTITION BY country_name), 0) AS DECIMAL(6,2)) AS participacion_pais_pct
    FROM ventas_pais_prod
)
SELECT country_name, wb_income_group, puesto_pais, category_name, product_name, ventas_producto, participacion_pais_pct
FROM ranking
WHERE puesto_pais <= 3
ORDER BY country_name, puesto_pais;
GO

-- ============================================================================
-- CONSULTA 5 (Decisión 4 - Rentabilidad comercial, promociones y cuotas):
-- Impacto de promociones en el margen bruto histórico (SCD2) y líneas < 15%
-- usando ROLLUP
-- ============================================================================
SELECT
    CASE WHEN GROUPING(dp.category_name) = 1 THEN 'TOTAL GENERAL'
         ELSE dp.category_name END                             AS categoria,
    CASE WHEN GROUPING(dso.offer_type) = 1 THEN 'SUBTOTAL CATEGORIA'
         ELSE dso.offer_type END                               AS tipo_promocion,
    COUNT(*)                                                   AS lineas_vendidas,
    CAST(100.0 * AVG(f.unit_price_discount) AS DECIMAL(6,2))   AS descuento_promedio_pct,
    CAST(SUM(f.line_total) AS DECIMAL(18,2))                   AS ventas_netas,
    CAST(100.0 * SUM(f.gross_profit) / NULLIF(SUM(f.line_total), 0) AS DECIMAL(6,2)) AS margen_bruto_pct,
    SUM(CASE WHEN f.gross_margin_pct < 0.15 THEN 1 ELSE 0 END) AS lineas_bajo_margen,
    CAST(100.0 * SUM(CASE WHEN f.gross_margin_pct < 0.15 THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(6,2)) AS tasa_riesgo_pct
FROM gold.fact_sales f
INNER JOIN gold.dim_product dp        ON f.product_key = dp.product_key
INNER JOIN gold.dim_special_offer dso ON f.special_offer_key = dso.special_offer_key
GROUP BY ROLLUP(dp.category_name, dso.offer_type)
ORDER BY GROUPING(dp.category_name), dp.category_name, GROUPING(dso.offer_type), tasa_riesgo_pct DESC;
GO

-- ============================================================================
-- CONSULTA 6 (Decisión 4 - Control de mermas en planta - Hecho fact_work_orders):
-- Análisis de Pareto de mermas por motivo de desperdicio usando SUM OVER
-- ============================================================================
WITH mermas AS (
    SELECT
        dsr.scrap_reason_name,
        COUNT(*)                           AS ordenes_afectadas,
        SUM(wo.order_qty)                  AS unidades_ordenadas,
        SUM(wo.scrapped_qty)               AS unidades_mermadas,
        CAST(AVG(CAST(wo.lead_time_days AS DECIMAL(10,2))) AS DECIMAL(6,2)) AS lead_time_promedio_dias
    FROM gold.fact_work_orders wo
    INNER JOIN gold.dim_scrap_reason dsr ON wo.scrap_reason_key = dsr.scrap_reason_key
    WHERE wo.scrapped_qty > 0
    GROUP BY dsr.scrap_reason_name
)
SELECT
    scrap_reason_name,
    ordenes_afectadas,
    unidades_mermadas,
    lead_time_promedio_dias,
    CAST(100.0 * unidades_mermadas / SUM(unidades_mermadas) OVER () AS DECIMAL(6,2)) AS pct_merma_total,
    CAST(100.0 * SUM(unidades_mermadas) OVER (
        ORDER BY unidades_mermadas DESC
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) / SUM(unidades_mermadas) OVER () AS DECIMAL(6,2)) AS pareto_acumulado_pct
FROM mermas
ORDER BY unidades_mermadas DESC;
GO
