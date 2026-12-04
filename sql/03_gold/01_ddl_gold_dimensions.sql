/*
===============================================================================
Proyecto: INF432 - Proyecto Final - Grupo 99
Script:   03_gold/01_ddl_gold_dimensions.sql
Propósito:
    Crea de forma idempotente las 13 dimensiones del modelo estrella en gold.
    - Todas usan claves sustitutas (*_key) y admiten miembro desconocido (-1).
    - dim_date (2010-2027) se conforma con el CSV de feriados comerciales.
    - dim_territory se conforma con el CSV del Banco Mundial.
    - dim_product implementa SCD Tipo 2 (historial de costo, precio y nombre).
===============================================================================
*/

USE DW_AdventureWorks_G99;
GO

-- 1. Dimensión de Fechas (generada 2010-2027 + feriados CSV)
IF OBJECT_ID(N'gold.dim_date', N'U') IS NULL
CREATE TABLE gold.dim_date (
    date_key            INT             PRIMARY KEY, -- YYYYMMDD o -1 (Desconocido)
    full_date           DATE            NULL,
    year_number         SMALLINT        NOT NULL,
    quarter_number      TINYINT         NOT NULL,
    quarter_name        VARCHAR(10)     NOT NULL,    -- Q1..Q4
    month_number        TINYINT         NOT NULL,
    month_name          NVARCHAR(20)    NOT NULL,
    year_month          CHAR(7)         NOT NULL,    -- YYYY-MM
    week_of_year        TINYINT         NOT NULL,
    week_start_date     DATE            NULL,        -- Lunes de cada semana
    day_of_month        TINYINT         NOT NULL,
    day_of_week         TINYINT         NOT NULL,
    day_name            NVARCHAR(20)    NOT NULL,
    is_weekend          BIT             NOT NULL,
    is_holiday          BIT             NOT NULL DEFAULT 0,
    holiday_name        NVARCHAR(100)   NOT NULL DEFAULT 'No Holiday',
    holiday_type        NVARCHAR(50)    NOT NULL DEFAULT 'None'
);

-- 2. Dimensión Cliente (anonimizada, sin PII) - SCD Tipo 1
IF OBJECT_ID(N'gold.dim_customer', N'U') IS NULL
CREATE TABLE gold.dim_customer (
    customer_key        INT IDENTITY(1,1) PRIMARY KEY,
    customer_id         INT             NOT NULL UNIQUE,
    account_number      NVARCHAR(15)    NOT NULL,
    customer_type       NVARCHAR(20)    NOT NULL,    -- B2B / B2C
    store_name          NVARCHAR(100)   NOT NULL,    -- Nombre de tienda (B2B) o 'Individual Consumer'
    territory_id        INT             NULL,
    dwh_updated_at      DATETIME2       NOT NULL DEFAULT GETDATE()
);

-- 3. Dimensión Producto (con categoría, subcategoría y modelo) - SCD Tipo 2
IF OBJECT_ID(N'gold.dim_product', N'U') IS NULL
CREATE TABLE gold.dim_product (
    product_key          INT IDENTITY(1,1) PRIMARY KEY,
    product_id           INT            NOT NULL,    -- No UNIQUE porque SCD2 guarda versiones históricas
    product_number       NVARCHAR(25)   NOT NULL,
    product_name         NVARCHAR(100)  NOT NULL,
    category_name        NVARCHAR(50)   NOT NULL,
    subcategory_name     NVARCHAR(50)   NOT NULL,
    model_name           NVARCHAR(50)   NOT NULL,
    color                NVARCHAR(30)   NOT NULL,
    product_line         NVARCHAR(30)   NOT NULL,
    product_class        NVARCHAR(30)   NOT NULL,
    product_style        NVARCHAR(30)   NOT NULL,
    standard_cost        DECIMAL(18,4)  NOT NULL,
    list_price           DECIMAL(18,4)  NOT NULL,
    safety_stock_level   SMALLINT       NOT NULL,
    reorder_point        SMALLINT       NOT NULL,
    effective_start_date DATE           NOT NULL,
    effective_end_date   DATE           NOT NULL,
    is_current           BIT            NOT NULL
);

-- 4. Dimensión Territorio (conformada con CSV del Banco Mundial) - SCD Tipo 1
IF OBJECT_ID(N'gold.dim_territory', N'U') IS NULL
CREATE TABLE gold.dim_territory (
    territory_key        INT IDENTITY(1,1) PRIMARY KEY,
    territory_id         INT            NOT NULL UNIQUE,
    territory_name       NVARCHAR(50)   NOT NULL,
    country_region_code  CHAR(2)        NOT NULL,
    country_name         NVARCHAR(100)  NOT NULL,
    territory_group      NVARCHAR(50)   NOT NULL,
    wb_region            NVARCHAR(100)  NOT NULL,
    wb_income_group      NVARCHAR(100)  NOT NULL,
    dwh_updated_at       DATETIME2      NOT NULL DEFAULT GETDATE()
);

-- 5. Dimensión Vendedor (anonimizada: solo código EMP-XXXX) - SCD Tipo 1
IF OBJECT_ID(N'gold.dim_salesperson', N'U') IS NULL
CREATE TABLE gold.dim_salesperson (
    salesperson_key      INT IDENTITY(1,1) PRIMARY KEY,
    business_entity_id   INT            NOT NULL UNIQUE,
    employee_code        NVARCHAR(20)   NOT NULL,
    job_title            NVARCHAR(50)   NOT NULL,
    gender               NVARCHAR(20)   NOT NULL,
    marital_status       NVARCHAR(20)   NOT NULL,
    hire_date            DATE           NULL,
    commission_pct       DECIMAL(10,4)  NOT NULL,
    current_flag         BIT            NOT NULL,
    dwh_updated_at       DATETIME2      NOT NULL DEFAULT GETDATE()
);

-- 6. Dimensión Proveedor - SCD Tipo 1
IF OBJECT_ID(N'gold.dim_vendor', N'U') IS NULL
CREATE TABLE gold.dim_vendor (
    vendor_key              INT IDENTITY(1,1) PRIMARY KEY,
    business_entity_id      INT          NOT NULL UNIQUE,
    account_number          NVARCHAR(15) NOT NULL,
    vendor_name             NVARCHAR(50) NOT NULL,
    credit_rating           TINYINT      NOT NULL,
    preferred_vendor_status BIT          NOT NULL,
    active_flag             BIT          NOT NULL,
    dwh_updated_at          DATETIME2    NOT NULL DEFAULT GETDATE()
);

-- 7. Dimensión Método de Envío - SCD Tipo 1
IF OBJECT_ID(N'gold.dim_ship_method', N'U') IS NULL
CREATE TABLE gold.dim_ship_method (
    ship_method_key      INT IDENTITY(1,1) PRIMARY KEY,
    ship_method_id       INT            NOT NULL UNIQUE,
    ship_method_name     NVARCHAR(50)   NOT NULL,
    ship_base            DECIMAL(18,4)  NOT NULL,
    ship_rate            DECIMAL(18,4)  NOT NULL,
    dwh_updated_at       DATETIME2      NOT NULL DEFAULT GETDATE()
);

-- 8. Dimensión Oferta / Promoción Especial - SCD Tipo 1
IF OBJECT_ID(N'gold.dim_special_offer', N'U') IS NULL
CREATE TABLE gold.dim_special_offer (
    special_offer_key    INT IDENTITY(1,1) PRIMARY KEY,
    special_offer_id     INT            NOT NULL UNIQUE,
    offer_description    NVARCHAR(255)  NOT NULL,
    offer_type           NVARCHAR(50)   NOT NULL,
    offer_category       NVARCHAR(50)   NOT NULL,
    discount_pct         DECIMAL(10,4)  NOT NULL,
    dwh_updated_at       DATETIME2      NOT NULL DEFAULT GETDATE()
);

-- 9. Dimensión Motivo de Venta - SCD Tipo 1
IF OBJECT_ID(N'gold.dim_sales_reason', N'U') IS NULL
CREATE TABLE gold.dim_sales_reason (
    sales_reason_key     INT IDENTITY(1,1) PRIMARY KEY,
    sales_reason_id      INT            NOT NULL UNIQUE,
    reason_name          NVARCHAR(50)   NOT NULL,
    reason_type          NVARCHAR(50)   NOT NULL,
    dwh_updated_at       DATETIME2      NOT NULL DEFAULT GETDATE()
);

-- 10. Dimensión Divisa - SCD Tipo 1
IF OBJECT_ID(N'gold.dim_currency', N'U') IS NULL
CREATE TABLE gold.dim_currency (
    currency_key         INT IDENTITY(1,1) PRIMARY KEY,
    currency_code        CHAR(3)        NOT NULL UNIQUE,
    currency_name        NVARCHAR(50)   NOT NULL,
    dwh_updated_at       DATETIME2      NOT NULL DEFAULT GETDATE()
);

-- 11. Dimensión Ubicación de Planta / Almacén - SCD Tipo 1
IF OBJECT_ID(N'gold.dim_location', N'U') IS NULL
CREATE TABLE gold.dim_location (
    location_key         INT IDENTITY(1,1) PRIMARY KEY,
    location_id          SMALLINT       NOT NULL UNIQUE,
    location_name        NVARCHAR(50)   NOT NULL,
    cost_rate            DECIMAL(18,4)  NOT NULL,
    availability         DECIMAL(10,2)  NOT NULL,
    dwh_updated_at       DATETIME2      NOT NULL DEFAULT GETDATE()
);

-- 12. Dimensión Motivo de Merma / Desperdicio en Producción - SCD Tipo 1
IF OBJECT_ID(N'gold.dim_scrap_reason', N'U') IS NULL
CREATE TABLE gold.dim_scrap_reason (
    scrap_reason_key     INT IDENTITY(1,1) PRIMARY KEY,
    scrap_reason_id      SMALLINT       NOT NULL UNIQUE,
    scrap_reason_name    NVARCHAR(50)   NOT NULL,
    dwh_updated_at       DATETIME2      NOT NULL DEFAULT GETDATE()
);

-- 13. Dimensión Canal de Venta - SCD Tipo 1
IF OBJECT_ID(N'gold.dim_channel', N'U') IS NULL
CREATE TABLE gold.dim_channel (
    channel_key          INT IDENTITY(1,1) PRIMARY KEY,
    channel_code         NVARCHAR(20)   NOT NULL UNIQUE, -- Online / Reseller
    channel_name         NVARCHAR(50)   NOT NULL,
    channel_description  NVARCHAR(150)  NOT NULL
);
GO
