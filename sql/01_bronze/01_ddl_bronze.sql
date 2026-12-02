/*
===============================================================================
Proyecto: INF432 - Proyecto Final - Grupo 99
Script:   01_bronze/01_ddl_bronze.sql
Propósito:
    Crea de forma idempotente las 29 tablas crudas de la capa Bronce:
    - 27 tablas operacionales e históricas de AdventureWorks2019 (sin datos PII).
    - 2 tablas externas para ingesta de archivos CSV (feriados y Banco Mundial).
===============================================================================
*/

USE DW_AdventureWorks_G99;
GO

-- ============================================================================
-- FUENTE 1: AdventureWorks2019 OLTP (27 tablas transaccionales, maestras e históricas)
-- ============================================================================

IF OBJECT_ID(N'bronze.aw_sales_order_header', N'U') IS NULL
CREATE TABLE bronze.aw_sales_order_header (
    sales_order_id          INT,
    revision_number         TINYINT,
    order_date              DATETIME,
    due_date                DATETIME,
    ship_date               DATETIME,
    status                  TINYINT,
    online_order_flag       BIT,
    sales_order_number      NVARCHAR(25),
    purchase_order_number   NVARCHAR(25),
    account_number          NVARCHAR(15),
    customer_id             INT,
    sales_person_id         INT,
    territory_id            INT,
    bill_to_address_id      INT,
    ship_to_address_id      INT,
    ship_method_id          INT,
    currency_rate_id        INT,
    sub_total               MONEY,
    tax_amt                 MONEY,
    freight                 MONEY,
    total_due               MONEY,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_sales_order_detail', N'U') IS NULL
CREATE TABLE bronze.aw_sales_order_detail (
    sales_order_id          INT,
    sales_order_detail_id   INT,
    carrier_tracking_number NVARCHAR(25),
    order_qty               SMALLINT,
    product_id              INT,
    special_offer_id        INT,
    unit_price              MONEY,
    unit_price_discount     MONEY,
    line_total              NUMERIC(38,6),
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_purchase_order_header', N'U') IS NULL
CREATE TABLE bronze.aw_purchase_order_header (
    purchase_order_id       INT,
    revision_number         TINYINT,
    status                  TINYINT,
    employee_id             INT,
    vendor_id               INT,
    ship_method_id          INT,
    order_date              DATETIME,
    ship_date               DATETIME,
    sub_total               MONEY,
    tax_amt                 MONEY,
    freight                 MONEY,
    total_due               MONEY,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_purchase_order_detail', N'U') IS NULL
CREATE TABLE bronze.aw_purchase_order_detail (
    purchase_order_id        INT,
    purchase_order_detail_id INT,
    due_date                 DATETIME,
    order_qty                SMALLINT,
    product_id               INT,
    unit_price               MONEY,
    line_total               MONEY,
    received_qty             DECIMAL(8,2),
    rejected_qty             DECIMAL(8,2),
    stocked_qty              DECIMAL(9,2),
    modified_date            DATETIME,
    dwh_load_date            DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_work_order', N'U') IS NULL
CREATE TABLE bronze.aw_work_order (
    work_order_id           INT,
    product_id              INT,
    order_qty               INT,
    stocked_qty             INT,
    scrapped_qty            SMALLINT,
    start_date              DATETIME,
    end_date                DATETIME,
    due_date                DATETIME,
    scrap_reason_id         SMALLINT,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_product_inventory', N'U') IS NULL
CREATE TABLE bronze.aw_product_inventory (
    product_id              INT,
    location_id             SMALLINT,
    shelf                   NVARCHAR(10),
    bin                     TINYINT,
    quantity                SMALLINT,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_currency_rate', N'U') IS NULL
CREATE TABLE bronze.aw_currency_rate (
    currency_rate_id        INT,
    currency_rate_date      DATETIME,
    from_currency_code      NCHAR(3),
    to_currency_code        NCHAR(3),
    average_rate            MONEY,
    end_of_day_rate         MONEY,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_sales_person_quota_history', N'U') IS NULL
CREATE TABLE bronze.aw_sales_person_quota_history (
    business_entity_id      INT,
    quota_date              DATETIME,
    sales_quota             MONEY,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_customer', N'U') IS NULL
CREATE TABLE bronze.aw_customer (
    customer_id             INT,
    person_id               INT,
    store_id                INT,
    territory_id            INT,
    account_number          VARCHAR(10),
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_store', N'U') IS NULL
CREATE TABLE bronze.aw_store (
    business_entity_id      INT,
    store_name              NVARCHAR(50),
    sales_person_id         INT,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_product', N'U') IS NULL
CREATE TABLE bronze.aw_product (
    product_id              INT,
    product_name            NVARCHAR(50),
    product_number          NVARCHAR(25),
    make_flag               BIT,
    finished_goods_flag     BIT,
    color                   NVARCHAR(15),
    safety_stock_level      SMALLINT,
    reorder_point           SMALLINT,
    standard_cost           MONEY,
    list_price              MONEY,
    product_size            NVARCHAR(5),
    product_line            NCHAR(2),
    product_class           NCHAR(2),
    product_style           NCHAR(2),
    product_subcategory_id  INT,
    product_model_id        INT,
    sell_start_date         DATETIME,
    sell_end_date           DATETIME,
    discontinued_date       DATETIME,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_product_subcategory', N'U') IS NULL
CREATE TABLE bronze.aw_product_subcategory (
    product_subcategory_id  INT,
    product_category_id     INT,
    subcategory_name        NVARCHAR(50),
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_product_category', N'U') IS NULL
CREATE TABLE bronze.aw_product_category (
    product_category_id     INT,
    category_name           NVARCHAR(50),
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_product_model', N'U') IS NULL
CREATE TABLE bronze.aw_product_model (
    product_model_id        INT,
    model_name              NVARCHAR(50),
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_sales_territory', N'U') IS NULL
CREATE TABLE bronze.aw_sales_territory (
    territory_id            INT,
    territory_name          NVARCHAR(50),
    country_region_code     NVARCHAR(3),
    territory_group         NVARCHAR(50),
    sales_ytd               MONEY,
    sales_last_year         MONEY,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_sales_person', N'U') IS NULL
CREATE TABLE bronze.aw_sales_person (
    business_entity_id      INT,
    territory_id            INT,
    sales_quota             MONEY,
    bonus                   MONEY,
    commission_pct          SMALLMONEY,
    sales_ytd               MONEY,
    sales_last_year         MONEY,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_employee', N'U') IS NULL
CREATE TABLE bronze.aw_employee (
    business_entity_id      INT,
    job_title               NVARCHAR(50),
    birth_date              DATE,
    marital_status          NCHAR(1),
    gender                  NCHAR(1),
    hire_date               DATE,
    salaried_flag           BIT,
    current_flag            BIT,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_vendor', N'U') IS NULL
CREATE TABLE bronze.aw_vendor (
    business_entity_id      INT,
    account_number          NVARCHAR(15),
    vendor_name             NVARCHAR(50),
    credit_rating           TINYINT,
    preferred_vendor_status BIT,
    active_flag             BIT,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_ship_method', N'U') IS NULL
CREATE TABLE bronze.aw_ship_method (
    ship_method_id          INT,
    ship_method_name        NVARCHAR(50),
    ship_base               MONEY,
    ship_rate               MONEY,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_special_offer', N'U') IS NULL
CREATE TABLE bronze.aw_special_offer (
    special_offer_id        INT,
    offer_description       NVARCHAR(255),
    discount_pct            SMALLMONEY,
    offer_type              NVARCHAR(50),
    offer_category          NVARCHAR(50),
    start_date              DATETIME,
    end_date                DATETIME,
    min_qty                 INT,
    max_qty                 INT,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_sales_reason', N'U') IS NULL
CREATE TABLE bronze.aw_sales_reason (
    sales_reason_id         INT,
    reason_name             NVARCHAR(50),
    reason_type             NVARCHAR(50),
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_sales_order_header_sales_reason', N'U') IS NULL
CREATE TABLE bronze.aw_sales_order_header_sales_reason (
    sales_order_id          INT,
    sales_reason_id         INT,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_currency', N'U') IS NULL
CREATE TABLE bronze.aw_currency (
    currency_code           NCHAR(3),
    currency_name           NVARCHAR(50),
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_location', N'U') IS NULL
CREATE TABLE bronze.aw_location (
    location_id             SMALLINT,
    location_name           NVARCHAR(50),
    cost_rate               SMALLMONEY,
    availability            DECIMAL(8,2),
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_scrap_reason', N'U') IS NULL
CREATE TABLE bronze.aw_scrap_reason (
    scrap_reason_id         SMALLINT,
    scrap_reason_name       NVARCHAR(50),
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_product_cost_history', N'U') IS NULL
CREATE TABLE bronze.aw_product_cost_history (
    product_id              INT,
    start_date              DATETIME,
    end_date                DATETIME,
    standard_cost           MONEY,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

IF OBJECT_ID(N'bronze.aw_product_list_price_history', N'U') IS NULL
CREATE TABLE bronze.aw_product_list_price_history (
    product_id              INT,
    start_date              DATETIME,
    end_date                DATETIME,
    list_price              MONEY,
    modified_date           DATETIME,
    dwh_load_date           DATETIME2 DEFAULT GETDATE()
);

-- ============================================================================
-- FUENTES 2 y 3: Archivos CSV externos (NVARCHAR crudo, columnas exactas del CSV)
-- ============================================================================

IF OBJECT_ID(N'bronze.ext_holidays', N'U') IS NULL
CREATE TABLE bronze.ext_holidays (
    holiday_date            NVARCHAR(50),
    country_code            NVARCHAR(20),
    holiday_name            NVARCHAR(100),
    holiday_type            NVARCHAR(50)
);

IF OBJECT_ID(N'bronze.ext_world_bank_countries', N'U') IS NULL
CREATE TABLE bronze.ext_world_bank_countries (
    country_code            NVARCHAR(20),
    country_name            NVARCHAR(100),
    region                  NVARCHAR(100),
    income_group            NVARCHAR(100)
);
GO
