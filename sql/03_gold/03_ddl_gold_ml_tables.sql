/*
===============================================================================
Proyecto: INF432 - Proyecto Final - Grupo 99
Script:   03_gold/03_ddl_gold_ml_tables.sql
Propósito:
    Crea de forma idempotente las 3 tablas de resultados de minería en Oro
    que serán pobladas desde Python y consumidas por Power BI:
    - gold.ml_sales_forecast              : Prophet vs SARIMAX vs Baseline (D1)
    - gold.ml_customer_segments           : Clústeres RFM de k-means (D2)
    - gold.ml_customer_repeat_propensity  : Propensión de recompra B2C (D3)
===============================================================================
*/

USE DW_AdventureWorks_G99;
GO

-- 1. Pronósticos de ventas mensuales (Prophet, ARIMA/SARIMAX y Naive Baseline)
IF OBJECT_ID(N'gold.ml_sales_forecast', N'U') IS NULL
CREATE TABLE gold.ml_sales_forecast (
    forecast_id         INT IDENTITY(1,1) PRIMARY KEY,
    period_start_date   DATE            NOT NULL,
    date_key            INT             NOT NULL,
    model_name          NVARCHAR(30)    NOT NULL, -- Prophet / ARIMA / Naive_Baseline
    dataset_split       NVARCHAR(20)    NOT NULL, -- test / future
    y_actual            DECIMAL(18,4)   NULL,
    yhat                DECIMAL(18,4)   NOT NULL,
    yhat_lower          DECIMAL(18,4)   NULL,
    yhat_upper          DECIMAL(18,4)   NULL,
    model_mae           DECIMAL(18,4)   NULL,
    model_rmse          DECIMAL(18,4)   NULL,
    model_mape          DECIMAL(10,4)   NULL,
    cv_mape             DECIMAL(10,4)   NULL,
    trained_at          DATETIME2       NOT NULL DEFAULT GETDATE()
);

-- 2. Segmentación de clientes RFM (k-means)
IF OBJECT_ID(N'gold.ml_customer_segments', N'U') IS NULL
CREATE TABLE gold.ml_customer_segments (
    customer_key        INT             PRIMARY KEY,
    customer_id         INT             NOT NULL,
    account_number      NVARCHAR(15)    NOT NULL,
    customer_type       NVARCHAR(20)    NOT NULL,
    recency_days        INT             NOT NULL,
    frequency_orders    INT             NOT NULL,
    monetary_total      DECIMAL(18,4)   NOT NULL,
    avg_ticket          DECIMAL(18,4)   NOT NULL,
    cluster_id          INT             NOT NULL,
    cluster_label       NVARCHAR(50)    NOT NULL,
    silhouette_score    DECIMAL(10,4)   NULL,
    trained_at          DATETIME2       NOT NULL DEFAULT GETDATE()
);

-- 3. Propensión de recompra de clientes Online B2C (Árbol de Decisión - D3)
DROP TABLE IF EXISTS gold.ml_order_margin_risk;

IF OBJECT_ID(N'gold.ml_customer_repeat_propensity', N'U') IS NULL
CREATE TABLE gold.ml_customer_repeat_propensity (
    customer_key           INT            PRIMARY KEY,
    customer_id            INT            NOT NULL,
    account_number         NVARCHAR(15)   NOT NULL,
    first_order_date_key   INT            NOT NULL,
    territory_key          INT            NOT NULL,
    dataset_split          NVARCHAR(20)   NOT NULL, -- train / test / scoring_2014
    first_order_amount     DECIMAL(18,4)  NOT NULL,
    bought_bikes           BIT            NOT NULL,
    actual_repeat_buyer    BIT            NULL,     -- Ventana fija 180d (NULL en scoring_2014)
    predicted_repeat_buyer BIT            NOT NULL, -- Predicción de recompra en <= 180 días
    repeat_probability     DECIMAL(10,4)  NOT NULL, -- Probabilidad estimada de recompra a 180 días
    propensity_segment     NVARCHAR(20)   NOT NULL, -- High / Medium / Low
    model_accuracy         DECIMAL(10,4)  NULL,
    model_f1               DECIMAL(10,4)  NULL,
    model_roc_auc          DECIMAL(10,4)  NULL,
    trained_at             DATETIME2      NOT NULL DEFAULT GETDATE()
);
GO
