/*
===============================================================================
Proyecto: INF432 - Proyecto Final - Grupo 99
Script:   03_gold/02_ddl_gold_facts.sql
Propósito:
    Crea de forma idempotente las 6 tablas de hechos del esquema estrella con
    claves foráneas hacia las 13 dimensiones e índices no agrupados para OLAP
    y Power BI.
===============================================================================
*/

USE DW_AdventureWorks_G99;
GO

-- ============================================================================
-- HECHO 1: Ventas (Grano: 1 línea de producto por orden de venta)
-- ============================================================================
IF OBJECT_ID(N'gold.fact_sales', N'U') IS NULL
CREATE TABLE gold.fact_sales (
    sales_fact_key          BIGINT IDENTITY(1,1) PRIMARY KEY,
    -- Dimensiones degeneradas (trazabilidad al documento)
    sales_order_id          INT             NOT NULL,
    sales_order_detail_id   INT             NOT NULL,
    sales_order_number      NVARCHAR(25)    NOT NULL,
    order_status            NVARCHAR(30)    NOT NULL,
    -- Claves foráneas a dimensiones
    order_date_key          INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_date(date_key),
    due_date_key            INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_date(date_key),
    ship_date_key           INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_date(date_key),
    customer_key            INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_customer(customer_key),
    product_key             INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_product(product_key),
    territory_key           INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_territory(territory_key),
    salesperson_key         INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_salesperson(salesperson_key),
    ship_method_key         INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_ship_method(ship_method_key),
    special_offer_key       INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_special_offer(special_offer_key),
    sales_reason_key        INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_sales_reason(sales_reason_key),
    currency_key            INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_currency(currency_key),
    channel_key             INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_channel(channel_key),
    -- Medidas numéricas aditivas y semi-aditivas
    order_qty               INT             NOT NULL,
    unit_price              DECIMAL(18,4)   NOT NULL,
    unit_price_discount     DECIMAL(10,4)   NOT NULL,
    line_total              DECIMAL(18,4)   NOT NULL,
    standard_cost           DECIMAL(18,4)   NOT NULL,
    total_cost              DECIMAL(18,4)   NOT NULL,
    gross_profit            DECIMAL(18,4)   NOT NULL,
    gross_margin_pct        DECIMAL(10,4)   NOT NULL,
    tax_allocated           DECIMAL(18,4)   NOT NULL,
    freight_allocated       DECIMAL(18,4)   NOT NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_sales_order_date' AND object_id = OBJECT_ID(N'gold.fact_sales'))
    CREATE NONCLUSTERED INDEX ix_fact_sales_order_date  ON gold.fact_sales(order_date_key) INCLUDE (line_total, gross_profit, order_qty);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_sales_customer' AND object_id = OBJECT_ID(N'gold.fact_sales'))
    CREATE NONCLUSTERED INDEX ix_fact_sales_customer    ON gold.fact_sales(customer_key);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_sales_product' AND object_id = OBJECT_ID(N'gold.fact_sales'))
    CREATE NONCLUSTERED INDEX ix_fact_sales_product     ON gold.fact_sales(product_key);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_sales_territory' AND object_id = OBJECT_ID(N'gold.fact_sales'))
    CREATE NONCLUSTERED INDEX ix_fact_sales_territory   ON gold.fact_sales(territory_key);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_sales_channel' AND object_id = OBJECT_ID(N'gold.fact_sales'))
    CREATE NONCLUSTERED INDEX ix_fact_sales_channel     ON gold.fact_sales(channel_key);

-- ============================================================================
-- HECHO 2: Compras (Grano: 1 línea de producto por orden de compra a proveedor)
-- ============================================================================
IF OBJECT_ID(N'gold.fact_purchases', N'U') IS NULL
CREATE TABLE gold.fact_purchases (
    purchase_fact_key        BIGINT IDENTITY(1,1) PRIMARY KEY,
    purchase_order_id        INT            NOT NULL,
    purchase_order_detail_id INT            NOT NULL,
    order_status             NVARCHAR(30)   NOT NULL,
    order_date_key           INT            NOT NULL FOREIGN KEY REFERENCES gold.dim_date(date_key),
    due_date_key             INT            NOT NULL FOREIGN KEY REFERENCES gold.dim_date(date_key),
    product_key              INT            NOT NULL FOREIGN KEY REFERENCES gold.dim_product(product_key),
    vendor_key               INT            NOT NULL FOREIGN KEY REFERENCES gold.dim_vendor(vendor_key),
    ship_method_key          INT            NOT NULL FOREIGN KEY REFERENCES gold.dim_ship_method(ship_method_key),
    order_qty                INT            NOT NULL,
    unit_price               DECIMAL(18,4)  NOT NULL,
    line_total               DECIMAL(18,4)  NOT NULL,
    received_qty             DECIMAL(10,2)  NOT NULL,
    rejected_qty             DECIMAL(10,2)  NOT NULL,
    stocked_qty              DECIMAL(10,2)  NOT NULL,
    dwh_load_date            DATETIME2      NOT NULL DEFAULT GETDATE()
);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_purchases_date' AND object_id = OBJECT_ID(N'gold.fact_purchases'))
    CREATE NONCLUSTERED INDEX ix_fact_purchases_date    ON gold.fact_purchases(order_date_key);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_purchases_vendor' AND object_id = OBJECT_ID(N'gold.fact_purchases'))
    CREATE NONCLUSTERED INDEX ix_fact_purchases_vendor  ON gold.fact_purchases(vendor_key);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_purchases_product' AND object_id = OBJECT_ID(N'gold.fact_purchases'))
    CREATE NONCLUSTERED INDEX ix_fact_purchases_product ON gold.fact_purchases(product_key);

-- ============================================================================
-- HECHO 3: Órdenes de Fabricación (Grano: 1 orden de trabajo en planta)
-- ============================================================================
IF OBJECT_ID(N'gold.fact_work_orders', N'U') IS NULL
CREATE TABLE gold.fact_work_orders (
    work_order_fact_key     BIGINT IDENTITY(1,1) PRIMARY KEY,
    work_order_id           INT             NOT NULL,
    start_date_key          INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_date(date_key),
    end_date_key            INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_date(date_key),
    due_date_key            INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_date(date_key),
    product_key             INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_product(product_key),
    scrap_reason_key        INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_scrap_reason(scrap_reason_key),
    order_qty               INT             NOT NULL,
    stocked_qty             INT             NOT NULL,
    scrapped_qty            INT             NOT NULL,
    scrap_rate_pct          DECIMAL(10,4)   NOT NULL,
    lead_time_days          INT             NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_wo_start_date' AND object_id = OBJECT_ID(N'gold.fact_work_orders'))
    CREATE NONCLUSTERED INDEX ix_fact_wo_start_date     ON gold.fact_work_orders(start_date_key);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_wo_product' AND object_id = OBJECT_ID(N'gold.fact_work_orders'))
    CREATE NONCLUSTERED INDEX ix_fact_wo_product        ON gold.fact_work_orders(product_key);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_wo_scrap_reason' AND object_id = OBJECT_ID(N'gold.fact_work_orders'))
    CREATE NONCLUSTERED INDEX ix_fact_wo_scrap_reason   ON gold.fact_work_orders(scrap_reason_key);

-- ============================================================================
-- HECHO 4: Inventario (Grano: saldo actual por producto y ubicación de almacén)
-- ============================================================================
IF OBJECT_ID(N'gold.fact_inventory', N'U') IS NULL
CREATE TABLE gold.fact_inventory (
    inventory_fact_key      BIGINT IDENTITY(1,1) PRIMARY KEY,
    snapshot_date_key       INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_date(date_key),
    product_key             INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_product(product_key),
    location_key            INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_location(location_key),
    shelf                   NVARCHAR(10)    NOT NULL,
    bin                     TINYINT         NOT NULL,
    quantity                INT             NOT NULL,
    safety_stock_level      SMALLINT        NOT NULL,
    reorder_point           SMALLINT        NOT NULL,
    inventory_value         DECIMAL(18,4)   NOT NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_inv_product' AND object_id = OBJECT_ID(N'gold.fact_inventory'))
    CREATE NONCLUSTERED INDEX ix_fact_inv_product       ON gold.fact_inventory(product_key);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_inv_location' AND object_id = OBJECT_ID(N'gold.fact_inventory'))
    CREATE NONCLUSTERED INDEX ix_fact_inv_location      ON gold.fact_inventory(location_key);

-- ============================================================================
-- HECHO 5: Tipos de Cambio (Grano: cotización diaria entre divisa origen y destino)
-- ============================================================================
IF OBJECT_ID(N'gold.fact_currency_rates', N'U') IS NULL
CREATE TABLE gold.fact_currency_rates (
    currency_rate_fact_key  BIGINT IDENTITY(1,1) PRIMARY KEY,
    currency_rate_id        INT             NOT NULL,
    rate_date_key           INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_date(date_key),
    from_currency_key       INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_currency(currency_key),
    to_currency_key         INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_currency(currency_key),
    average_rate            DECIMAL(18,6)   NOT NULL,
    end_of_day_rate         DECIMAL(18,6)   NOT NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_fx_date' AND object_id = OBJECT_ID(N'gold.fact_currency_rates'))
    CREATE NONCLUSTERED INDEX ix_fact_fx_date           ON gold.fact_currency_rates(rate_date_key);

-- ============================================================================
-- HECHO 6: Cuotas Comerciales (Grano: cuota trimestral por vendedor y fecha)
-- ============================================================================
IF OBJECT_ID(N'gold.fact_sales_quotas', N'U') IS NULL
CREATE TABLE gold.fact_sales_quotas (
    sales_quota_fact_key    BIGINT IDENTITY(1,1) PRIMARY KEY,
    quota_date_key          INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_date(date_key),
    salesperson_key         INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_salesperson(salesperson_key),
    territory_key           INT             NOT NULL FOREIGN KEY REFERENCES gold.dim_territory(territory_key),
    sales_quota             DECIMAL(18,4)   NOT NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_quota_date' AND object_id = OBJECT_ID(N'gold.fact_sales_quotas'))
    CREATE NONCLUSTERED INDEX ix_fact_quota_date        ON gold.fact_sales_quotas(quota_date_key);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'ix_fact_quota_salesperson' AND object_id = OBJECT_ID(N'gold.fact_sales_quotas'))
    CREATE NONCLUSTERED INDEX ix_fact_quota_salesperson ON gold.fact_sales_quotas(salesperson_key);
GO
