/*
===============================================================================
Proyecto: INF432 - Proyecto Final - Grupo 99
Script:   02_silver/01_ddl_silver.sql
Propósito:
    Crea de forma idempotente las 29 tablas limpias, tipadas y estandarizadas
    de la capa Plata. Incluye llaves primarias, tipos estrictos (DATE, DECIMAL)
    y columnas derivadas/normalizadas listas para alimentar el modelo estrella.
===============================================================================
*/

USE DW_AdventureWorks_G99;
GO

-- ============================================================================
-- TABLAS TRANSACCIONALES LIMPIAS
-- ============================================================================

IF OBJECT_ID(N'silver.aw_sales_order_header', N'U') IS NULL
CREATE TABLE silver.aw_sales_order_header (
    sales_order_id          INT             PRIMARY KEY,
    revision_number         TINYINT         NOT NULL,
    order_date              DATE            NOT NULL,
    due_date                DATE            NULL,
    ship_date               DATE            NULL,
    status_code             TINYINT         NOT NULL,
    status_name             NVARCHAR(30)    NOT NULL,
    online_order_flag       BIT             NOT NULL,
    channel_code            NVARCHAR(20)    NOT NULL, -- Online / Reseller
    sales_order_number      NVARCHAR(25)    NOT NULL,
    purchase_order_number   NVARCHAR(25)    NULL,
    account_number          NVARCHAR(15)    NULL,
    customer_id             INT             NOT NULL,
    sales_person_id         INT             NULL,
    territory_id            INT             NULL,
    ship_method_id          INT             NULL,
    currency_rate_id        INT             NULL,
    sub_total               DECIMAL(18,4)   NOT NULL,
    tax_amt                 DECIMAL(18,4)   NOT NULL,
    freight                 DECIMAL(18,4)   NOT NULL,
    total_due               DECIMAL(18,4)   NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_sales_order_detail', N'U') IS NULL
CREATE TABLE silver.aw_sales_order_detail (
    sales_order_id          INT             NOT NULL,
    sales_order_detail_id   INT             NOT NULL,
    carrier_tracking_number NVARCHAR(25)    NULL,
    order_qty               INT             NOT NULL,
    product_id              INT             NOT NULL,
    special_offer_id        INT             NOT NULL,
    unit_price              DECIMAL(18,4)   NOT NULL,
    unit_price_discount     DECIMAL(10,4)   NOT NULL,
    line_total              DECIMAL(18,4)   NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE(),
    CONSTRAINT pk_silver_sales_order_detail PRIMARY KEY (sales_order_id, sales_order_detail_id)
);

IF OBJECT_ID(N'silver.aw_purchase_order_header', N'U') IS NULL
CREATE TABLE silver.aw_purchase_order_header (
    purchase_order_id       INT             PRIMARY KEY,
    revision_number         TINYINT         NOT NULL,
    status_code             TINYINT         NOT NULL,
    status_name             NVARCHAR(30)    NOT NULL,
    employee_id             INT             NOT NULL,
    vendor_id               INT             NOT NULL,
    ship_method_id          INT             NOT NULL,
    order_date              DATE            NOT NULL,
    ship_date               DATE            NULL,
    sub_total               DECIMAL(18,4)   NOT NULL,
    tax_amt                 DECIMAL(18,4)   NOT NULL,
    freight                 DECIMAL(18,4)   NOT NULL,
    total_due               DECIMAL(18,4)   NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_purchase_order_detail', N'U') IS NULL
CREATE TABLE silver.aw_purchase_order_detail (
    purchase_order_id        INT            NOT NULL,
    purchase_order_detail_id INT            NOT NULL,
    due_date                 DATE           NOT NULL,
    order_qty                INT            NOT NULL,
    product_id               INT            NOT NULL,
    unit_price               DECIMAL(18,4)  NOT NULL,
    line_total               DECIMAL(18,4)  NOT NULL,
    received_qty             DECIMAL(10,2)  NOT NULL,
    rejected_qty             DECIMAL(10,2)  NOT NULL,
    stocked_qty              DECIMAL(10,2)  NOT NULL,
    modified_date            DATETIME2      NULL,
    dwh_load_date            DATETIME2      NOT NULL DEFAULT GETDATE(),
    CONSTRAINT pk_silver_purchase_order_detail PRIMARY KEY (purchase_order_id, purchase_order_detail_id)
);

IF OBJECT_ID(N'silver.aw_work_order', N'U') IS NULL
CREATE TABLE silver.aw_work_order (
    work_order_id           INT             PRIMARY KEY,
    product_id              INT             NOT NULL,
    order_qty               INT             NOT NULL,
    stocked_qty             INT             NOT NULL,
    scrapped_qty            INT             NOT NULL,
    start_date              DATE            NOT NULL,
    end_date                DATE            NULL,
    due_date                DATE            NOT NULL,
    scrap_reason_id         SMALLINT        NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_product_inventory', N'U') IS NULL
CREATE TABLE silver.aw_product_inventory (
    product_id              INT             NOT NULL,
    location_id             SMALLINT        NOT NULL,
    shelf                   NVARCHAR(10)    NOT NULL,
    bin                     TINYINT         NOT NULL,
    quantity                INT             NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE(),
    CONSTRAINT pk_silver_product_inventory PRIMARY KEY (product_id, location_id)
);

IF OBJECT_ID(N'silver.aw_currency_rate', N'U') IS NULL
CREATE TABLE silver.aw_currency_rate (
    currency_rate_id        INT             PRIMARY KEY,
    currency_rate_date      DATE            NOT NULL,
    from_currency_code      CHAR(3)         NOT NULL,
    to_currency_code        CHAR(3)         NOT NULL,
    average_rate            DECIMAL(18,6)   NOT NULL,
    end_of_day_rate         DECIMAL(18,6)   NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_sales_person_quota_history', N'U') IS NULL
CREATE TABLE silver.aw_sales_person_quota_history (
    business_entity_id      INT             NOT NULL,
    quota_date              DATE            NOT NULL,
    sales_quota             DECIMAL(18,4)   NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE(),
    CONSTRAINT pk_silver_quota_history PRIMARY KEY (business_entity_id, quota_date)
);

-- ============================================================================
-- TABLAS MAESTRAS LIMPIAS
-- ============================================================================

IF OBJECT_ID(N'silver.aw_customer', N'U') IS NULL
CREATE TABLE silver.aw_customer (
    customer_id             INT             PRIMARY KEY,
    person_id               INT             NULL,
    store_id                INT             NULL,
    territory_id            INT             NULL,
    account_number          NVARCHAR(15)    NOT NULL,
    customer_type           NVARCHAR(20)    NOT NULL, -- B2B / B2C
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_store', N'U') IS NULL
CREATE TABLE silver.aw_store (
    business_entity_id      INT             PRIMARY KEY,
    store_name              NVARCHAR(100)   NOT NULL,
    sales_person_id         INT             NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_product', N'U') IS NULL
CREATE TABLE silver.aw_product (
    product_id              INT             PRIMARY KEY,
    product_name            NVARCHAR(100)   NOT NULL,
    product_number          NVARCHAR(25)    NOT NULL,
    make_flag               BIT             NOT NULL,
    finished_goods_flag     BIT             NOT NULL,
    color                   NVARCHAR(30)    NOT NULL,
    safety_stock_level      SMALLINT        NOT NULL,
    reorder_point           SMALLINT        NOT NULL,
    standard_cost           DECIMAL(18,4)   NOT NULL,
    list_price              DECIMAL(18,4)   NOT NULL,
    product_size            NVARCHAR(20)    NOT NULL,
    product_line            NVARCHAR(30)    NOT NULL,
    product_class           NVARCHAR(30)    NOT NULL,
    product_style           NVARCHAR(30)    NOT NULL,
    product_subcategory_id  INT             NULL,
    product_model_id        INT             NULL,
    sell_start_date         DATE            NULL,
    sell_end_date           DATE            NULL,
    discontinued_date       DATE            NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_product_subcategory', N'U') IS NULL
CREATE TABLE silver.aw_product_subcategory (
    product_subcategory_id  INT             PRIMARY KEY,
    product_category_id     INT             NOT NULL,
    subcategory_name        NVARCHAR(50)    NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_product_category', N'U') IS NULL
CREATE TABLE silver.aw_product_category (
    product_category_id     INT             PRIMARY KEY,
    category_name           NVARCHAR(50)    NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_product_model', N'U') IS NULL
CREATE TABLE silver.aw_product_model (
    product_model_id        INT             PRIMARY KEY,
    model_name              NVARCHAR(50)    NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_sales_territory', N'U') IS NULL
CREATE TABLE silver.aw_sales_territory (
    territory_id            INT             PRIMARY KEY,
    territory_name          NVARCHAR(50)    NOT NULL,
    country_region_code     CHAR(2)         NOT NULL,
    territory_group         NVARCHAR(50)    NOT NULL,
    sales_ytd               DECIMAL(18,4)   NOT NULL,
    sales_last_year         DECIMAL(18,4)   NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_sales_person', N'U') IS NULL
CREATE TABLE silver.aw_sales_person (
    business_entity_id      INT             PRIMARY KEY,
    territory_id            INT             NULL,
    sales_quota             DECIMAL(18,4)   NOT NULL,
    bonus                   DECIMAL(18,4)   NOT NULL,
    commission_pct          DECIMAL(10,4)   NOT NULL,
    sales_ytd               DECIMAL(18,4)   NOT NULL,
    sales_last_year         DECIMAL(18,4)   NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_employee', N'U') IS NULL
CREATE TABLE silver.aw_employee (
    business_entity_id      INT             PRIMARY KEY,
    employee_code           NVARCHAR(20)    NOT NULL, -- Código anónimo EMP-0001
    job_title               NVARCHAR(50)    NOT NULL,
    birth_date              DATE            NULL,
    marital_status          NVARCHAR(20)    NOT NULL,
    gender                  NVARCHAR(20)    NOT NULL,
    hire_date               DATE            NOT NULL,
    salaried_flag           BIT             NOT NULL,
    current_flag            BIT             NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_vendor', N'U') IS NULL
CREATE TABLE silver.aw_vendor (
    business_entity_id      INT             PRIMARY KEY,
    account_number          NVARCHAR(15)    NOT NULL,
    vendor_name             NVARCHAR(50)    NOT NULL,
    credit_rating           TINYINT         NOT NULL,
    preferred_vendor_status BIT             NOT NULL,
    active_flag             BIT             NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_ship_method', N'U') IS NULL
CREATE TABLE silver.aw_ship_method (
    ship_method_id          INT             PRIMARY KEY,
    ship_method_name        NVARCHAR(50)    NOT NULL,
    ship_base               DECIMAL(18,4)   NOT NULL,
    ship_rate               DECIMAL(18,4)   NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_special_offer', N'U') IS NULL
CREATE TABLE silver.aw_special_offer (
    special_offer_id        INT             PRIMARY KEY,
    offer_description       NVARCHAR(255)   NOT NULL,
    discount_pct            DECIMAL(10,4)   NOT NULL,
    offer_type              NVARCHAR(50)    NOT NULL,
    offer_category          NVARCHAR(50)    NOT NULL,
    start_date              DATE            NOT NULL,
    end_date                DATE            NOT NULL,
    min_qty                 INT             NOT NULL,
    max_qty                 INT             NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_sales_reason', N'U') IS NULL
CREATE TABLE silver.aw_sales_reason (
    sales_reason_id         INT             PRIMARY KEY,
    reason_name             NVARCHAR(50)    NOT NULL,
    reason_type             NVARCHAR(50)    NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_sales_order_header_sales_reason', N'U') IS NULL
CREATE TABLE silver.aw_sales_order_header_sales_reason (
    sales_order_id          INT             NOT NULL,
    sales_reason_id         INT             NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE(),
    CONSTRAINT pk_silver_soh_reason PRIMARY KEY (sales_order_id, sales_reason_id)
);

IF OBJECT_ID(N'silver.aw_currency', N'U') IS NULL
CREATE TABLE silver.aw_currency (
    currency_code           CHAR(3)         PRIMARY KEY,
    currency_name           NVARCHAR(50)    NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_location', N'U') IS NULL
CREATE TABLE silver.aw_location (
    location_id             SMALLINT        PRIMARY KEY,
    location_name           NVARCHAR(50)    NOT NULL,
    cost_rate               DECIMAL(18,4)   NOT NULL,
    availability            DECIMAL(10,2)   NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_scrap_reason', N'U') IS NULL
CREATE TABLE silver.aw_scrap_reason (
    scrap_reason_id         SMALLINT        PRIMARY KEY,
    scrap_reason_name       NVARCHAR(50)    NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);

IF OBJECT_ID(N'silver.aw_product_cost_history', N'U') IS NULL
CREATE TABLE silver.aw_product_cost_history (
    product_id              INT             NOT NULL,
    start_date              DATE            NOT NULL,
    end_date                DATE            NULL,
    standard_cost           DECIMAL(18,4)   NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE(),
    CONSTRAINT pk_silver_product_cost_history PRIMARY KEY (product_id, start_date)
);

IF OBJECT_ID(N'silver.aw_product_list_price_history', N'U') IS NULL
CREATE TABLE silver.aw_product_list_price_history (
    product_id              INT             NOT NULL,
    start_date              DATE            NOT NULL,
    end_date                DATE            NULL,
    list_price              DECIMAL(18,4)   NOT NULL,
    modified_date           DATETIME2       NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE(),
    CONSTRAINT pk_silver_product_list_price_history PRIMARY KEY (product_id, start_date)
);

-- ============================================================================
-- FUENTES EXTERNAS LIMPIAS Y TIPADAS (CSV)
-- ============================================================================

IF OBJECT_ID(N'silver.ext_holidays', N'U') IS NULL
CREATE TABLE silver.ext_holidays (
    holiday_date            DATE            NOT NULL,
    country_code            CHAR(2)         NOT NULL,
    holiday_name            NVARCHAR(100)   NOT NULL,
    holiday_type            NVARCHAR(50)    NOT NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE(),
    CONSTRAINT pk_silver_ext_holidays PRIMARY KEY (holiday_date, country_code)
);

IF OBJECT_ID(N'silver.ext_world_bank_countries', N'U') IS NULL
CREATE TABLE silver.ext_world_bank_countries (
    country_code            CHAR(2)         PRIMARY KEY,
    country_name            NVARCHAR(100)   NOT NULL,
    region                  NVARCHAR(100)   NOT NULL,
    income_group            NVARCHAR(100)   NOT NULL,
    dwh_load_date           DATETIME2       NOT NULL DEFAULT GETDATE()
);
GO
