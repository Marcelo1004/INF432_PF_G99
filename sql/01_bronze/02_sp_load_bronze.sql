/*
===============================================================================
Proyecto: INF432 - Proyecto Final - Grupo 99
Script:   01_bronze/02_sp_load_bronze.sql
Propósito:
    Procedimiento almacenado bronze.sp_load_bronze para carga completa e
    idempotente de AdventureWorks2019 OLTP y los archivos CSV externos.
Parámetros:
    @batch_id : ID del lote registrado en ctrl.etl_batch_log
    @raw_path : Ruta de la carpeta data\raw\ (sin valor absoluto hardcodeado)
===============================================================================
*/

USE DW_AdventureWorks_G99;
GO

CREATE OR ALTER PROCEDURE bronze.sp_load_bronze
    @batch_id   INT,
    @raw_path   NVARCHAR(400)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @t0     DATETIME2;
    DECLARE @rows   INT;
    DECLARE @amt    DECIMAL(18,4);
    DECLARE @dur    DECIMAL(10,3);
    DECLARE @sql    NVARCHAR(MAX);
    DECLARE @path_clean NVARCHAR(400);

    BEGIN TRY
        IF @raw_path IS NULL OR LTRIM(RTRIM(@raw_path)) = N'' OR @raw_path LIKE N'%$' + N'(RAW_PATH)%'
            THROW 50001, N'Debe especificar @raw_path apuntando a la carpeta data\raw\ (ej. sqlcmd -v RAW_PATH="...\data\raw\").', 1;

        SET @path_clean = LTRIM(RTRIM(@raw_path));
        IF RIGHT(@path_clean, 1) NOT IN (N'\', N'/')
            SET @path_clean = @path_clean + N'\';
        SET @path_clean = REPLACE(@path_clean, N'''', N'''''');

        PRINT '=====================================================';
        PRINT 'INICIANDO CARGA CAPA BRONCE | Batch ID: ' + CAST(@batch_id AS VARCHAR(20));
        PRINT '=====================================================';

        -- 1. SalesOrderHeader
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_sales_order_header;
        INSERT INTO bronze.aw_sales_order_header (
            sales_order_id, revision_number, order_date, due_date, ship_date, status,
            online_order_flag, sales_order_number, purchase_order_number, account_number,
            customer_id, sales_person_id, territory_id, bill_to_address_id, ship_to_address_id,
            ship_method_id, currency_rate_id, sub_total, tax_amt, freight, total_due, modified_date
        )
        SELECT SalesOrderID, RevisionNumber, OrderDate, DueDate, ShipDate, Status,
               OnlineOrderFlag, SalesOrderNumber, PurchaseOrderNumber, AccountNumber,
               CustomerID, SalesPersonID, TerritoryID, BillToAddressID, ShipToAddressID,
               ShipMethodID, CurrencyRateID, SubTotal, TaxAmt, Freight, TotalDue, ModifiedDate
        FROM AdventureWorks2019.Sales.SalesOrderHeader;
        SET @rows = @@ROWCOUNT;
        SELECT @amt = COALESCE(SUM(CAST(total_due AS DECIMAL(18,4))), 0) FROM bronze.aw_sales_order_header;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_sales_order_header', @rows, @rows, 0, @dur, 'OK', NULL, @amt, @amt;

        -- 2. SalesOrderDetail
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_sales_order_detail;
        INSERT INTO bronze.aw_sales_order_detail (
            sales_order_id, sales_order_detail_id, carrier_tracking_number, order_qty,
            product_id, special_offer_id, unit_price, unit_price_discount, line_total, modified_date
        )
        SELECT SalesOrderID, SalesOrderDetailID, CarrierTrackingNumber, OrderQty,
               ProductID, SpecialOfferID, UnitPrice, UnitPriceDiscount, LineTotal, ModifiedDate
        FROM AdventureWorks2019.Sales.SalesOrderDetail;
        SET @rows = @@ROWCOUNT;
        SELECT @amt = COALESCE(SUM(CAST(line_total AS DECIMAL(18,4))), 0) FROM bronze.aw_sales_order_detail;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_sales_order_detail', @rows, @rows, 0, @dur, 'OK', NULL, @amt, @amt;

        -- 3. PurchaseOrderHeader
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_purchase_order_header;
        INSERT INTO bronze.aw_purchase_order_header (
            purchase_order_id, revision_number, status, employee_id, vendor_id, ship_method_id,
            order_date, ship_date, sub_total, tax_amt, freight, total_due, modified_date
        )
        SELECT PurchaseOrderID, RevisionNumber, Status, EmployeeID, VendorID, ShipMethodID,
               OrderDate, ShipDate, SubTotal, TaxAmt, Freight, TotalDue, ModifiedDate
        FROM AdventureWorks2019.Purchasing.PurchaseOrderHeader;
        SET @rows = @@ROWCOUNT;
        SELECT @amt = COALESCE(SUM(CAST(total_due AS DECIMAL(18,4))), 0) FROM bronze.aw_purchase_order_header;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_purchase_order_header', @rows, @rows, 0, @dur, 'OK', NULL, @amt, @amt;

        -- 4. PurchaseOrderDetail
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_purchase_order_detail;
        INSERT INTO bronze.aw_purchase_order_detail (
            purchase_order_id, purchase_order_detail_id, due_date, order_qty, product_id,
            unit_price, line_total, received_qty, rejected_qty, stocked_qty, modified_date
        )
        SELECT PurchaseOrderID, PurchaseOrderDetailID, DueDate, OrderQty, ProductID,
               UnitPrice, LineTotal, ReceivedQty, RejectedQty, StockedQty, ModifiedDate
        FROM AdventureWorks2019.Purchasing.PurchaseOrderDetail;
        SET @rows = @@ROWCOUNT;
        SELECT @amt = COALESCE(SUM(CAST(line_total AS DECIMAL(18,4))), 0) FROM bronze.aw_purchase_order_detail;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_purchase_order_detail', @rows, @rows, 0, @dur, 'OK', NULL, @amt, @amt;

        -- 5. WorkOrder
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_work_order;
        INSERT INTO bronze.aw_work_order (
            work_order_id, product_id, order_qty, stocked_qty, scrapped_qty,
            start_date, end_date, due_date, scrap_reason_id, modified_date
        )
        SELECT WorkOrderID, ProductID, OrderQty, StockedQty, ScrappedQty,
               StartDate, EndDate, DueDate, ScrapReasonID, ModifiedDate
        FROM AdventureWorks2019.Production.WorkOrder;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_work_order', @rows, @rows, 0, @dur;

        -- 6. ProductInventory
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_product_inventory;
        INSERT INTO bronze.aw_product_inventory (
            product_id, location_id, shelf, bin, quantity, modified_date
        )
        SELECT ProductID, LocationID, Shelf, Bin, Quantity, ModifiedDate
        FROM AdventureWorks2019.Production.ProductInventory;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_product_inventory', @rows, @rows, 0, @dur;

        -- 7. CurrencyRate
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_currency_rate;
        INSERT INTO bronze.aw_currency_rate (
            currency_rate_id, currency_rate_date, from_currency_code, to_currency_code,
            average_rate, end_of_day_rate, modified_date
        )
        SELECT CurrencyRateID, CurrencyRateDate, FromCurrencyCode, ToCurrencyCode,
               AverageRate, EndOfDayRate, ModifiedDate
        FROM AdventureWorks2019.Sales.CurrencyRate;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_currency_rate', @rows, @rows, 0, @dur;

        -- 8. SalesPersonQuotaHistory
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_sales_person_quota_history;
        INSERT INTO bronze.aw_sales_person_quota_history (
            business_entity_id, quota_date, sales_quota, modified_date
        )
        SELECT BusinessEntityID, QuotaDate, SalesQuota, ModifiedDate
        FROM AdventureWorks2019.Sales.SalesPersonQuotaHistory;
        SET @rows = @@ROWCOUNT;
        SELECT @amt = COALESCE(SUM(CAST(sales_quota AS DECIMAL(18,4))), 0) FROM bronze.aw_sales_person_quota_history;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_sales_person_quota_history', @rows, @rows, 0, @dur, 'OK', NULL, @amt, @amt;

        -- 9. Customer
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_customer;
        INSERT INTO bronze.aw_customer (
            customer_id, person_id, store_id, territory_id, account_number, modified_date
        )
        SELECT CustomerID, PersonID, StoreID, TerritoryID, AccountNumber, ModifiedDate
        FROM AdventureWorks2019.Sales.Customer;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_customer', @rows, @rows, 0, @dur;

        -- 10. Store
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_store;
        INSERT INTO bronze.aw_store (
            business_entity_id, store_name, sales_person_id, modified_date
        )
        SELECT BusinessEntityID, Name, SalesPersonID, ModifiedDate
        FROM AdventureWorks2019.Sales.Store;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_store', @rows, @rows, 0, @dur;

        -- 11. Product
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_product;
        INSERT INTO bronze.aw_product (
            product_id, product_name, product_number, make_flag, finished_goods_flag,
            color, safety_stock_level, reorder_point, standard_cost, list_price,
            product_size, product_line, product_class, product_style,
            product_subcategory_id, product_model_id, sell_start_date, sell_end_date,
            discontinued_date, modified_date
        )
        SELECT ProductID, Name, ProductNumber, MakeFlag, FinishedGoodsFlag,
               Color, SafetyStockLevel, ReorderPoint, StandardCost, ListPrice,
               Size, ProductLine, Class, Style,
               ProductSubcategoryID, ProductModelID, SellStartDate, SellEndDate,
               DiscontinuedDate, ModifiedDate
        FROM AdventureWorks2019.Production.Product;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_product', @rows, @rows, 0, @dur;

        -- 12. ProductSubcategory
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_product_subcategory;
        INSERT INTO bronze.aw_product_subcategory (
            product_subcategory_id, product_category_id, subcategory_name, modified_date
        )
        SELECT ProductSubcategoryID, ProductCategoryID, Name, ModifiedDate
        FROM AdventureWorks2019.Production.ProductSubcategory;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_product_subcategory', @rows, @rows, 0, @dur;

        -- 13. ProductCategory
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_product_category;
        INSERT INTO bronze.aw_product_category (
            product_category_id, category_name, modified_date
        )
        SELECT ProductCategoryID, Name, ModifiedDate
        FROM AdventureWorks2019.Production.ProductCategory;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_product_category', @rows, @rows, 0, @dur;

        -- 14. ProductModel
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_product_model;
        INSERT INTO bronze.aw_product_model (
            product_model_id, model_name, modified_date
        )
        SELECT ProductModelID, Name, ModifiedDate
        FROM AdventureWorks2019.Production.ProductModel;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_product_model', @rows, @rows, 0, @dur;

        -- 15. SalesTerritory
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_sales_territory;
        INSERT INTO bronze.aw_sales_territory (
            territory_id, territory_name, country_region_code, territory_group,
            sales_ytd, sales_last_year, modified_date
        )
        SELECT TerritoryID, Name, CountryRegionCode, [Group],
               SalesYTD, SalesLastYear, ModifiedDate
        FROM AdventureWorks2019.Sales.SalesTerritory;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_sales_territory', @rows, @rows, 0, @dur;

        -- 16. SalesPerson
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_sales_person;
        INSERT INTO bronze.aw_sales_person (
            business_entity_id, territory_id, sales_quota, bonus,
            commission_pct, sales_ytd, sales_last_year, modified_date
        )
        SELECT BusinessEntityID, TerritoryID, SalesQuota, Bonus,
               CommissionPct, SalesYTD, SalesLastYear, ModifiedDate
        FROM AdventureWorks2019.Sales.SalesPerson;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_sales_person', @rows, @rows, 0, @dur;

        -- 17. Employee (sin PII: omite NationalIDNumber y LoginID)
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_employee;
        INSERT INTO bronze.aw_employee (
            business_entity_id, job_title, birth_date, marital_status,
            gender, hire_date, salaried_flag, current_flag, modified_date
        )
        SELECT BusinessEntityID, JobTitle, BirthDate, MaritalStatus,
               Gender, HireDate, SalariedFlag, CurrentFlag, ModifiedDate
        FROM AdventureWorks2019.HumanResources.Employee;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_employee', @rows, @rows, 0, @dur;

        -- 18. Vendor
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_vendor;
        INSERT INTO bronze.aw_vendor (
            business_entity_id, account_number, vendor_name, credit_rating,
            preferred_vendor_status, active_flag, modified_date
        )
        SELECT BusinessEntityID, AccountNumber, Name, CreditRating,
               PreferredVendorStatus, ActiveFlag, ModifiedDate
        FROM AdventureWorks2019.Purchasing.Vendor;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_vendor', @rows, @rows, 0, @dur;

        -- 19. ShipMethod
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_ship_method;
        INSERT INTO bronze.aw_ship_method (
            ship_method_id, ship_method_name, ship_base, ship_rate, modified_date
        )
        SELECT ShipMethodID, Name, ShipBase, ShipRate, ModifiedDate
        FROM AdventureWorks2019.Purchasing.ShipMethod;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_ship_method', @rows, @rows, 0, @dur;

        -- 20. SpecialOffer
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_special_offer;
        INSERT INTO bronze.aw_special_offer (
            special_offer_id, offer_description, discount_pct, offer_type,
            offer_category, start_date, end_date, min_qty, max_qty, modified_date
        )
        SELECT SpecialOfferID, Description, DiscountPct, Type,
               Category, StartDate, EndDate, MinQty, MaxQty, ModifiedDate
        FROM AdventureWorks2019.Sales.SpecialOffer;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_special_offer', @rows, @rows, 0, @dur;

        -- 21. SalesReason
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_sales_reason;
        INSERT INTO bronze.aw_sales_reason (
            sales_reason_id, reason_name, reason_type, modified_date
        )
        SELECT SalesReasonID, Name, ReasonType, ModifiedDate
        FROM AdventureWorks2019.Sales.SalesReason;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_sales_reason', @rows, @rows, 0, @dur;

        -- 22. SalesOrderHeaderSalesReason
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_sales_order_header_sales_reason;
        INSERT INTO bronze.aw_sales_order_header_sales_reason (
            sales_order_id, sales_reason_id, modified_date
        )
        SELECT SalesOrderID, SalesReasonID, ModifiedDate
        FROM AdventureWorks2019.Sales.SalesOrderHeaderSalesReason;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_sales_order_header_sales_reason', @rows, @rows, 0, @dur;

        -- 23. Currency
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_currency;
        INSERT INTO bronze.aw_currency (
            currency_code, currency_name, modified_date
        )
        SELECT CurrencyCode, Name, ModifiedDate
        FROM AdventureWorks2019.Sales.Currency;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_currency', @rows, @rows, 0, @dur;

        -- 24. Location
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_location;
        INSERT INTO bronze.aw_location (
            location_id, location_name, cost_rate, availability, modified_date
        )
        SELECT LocationID, Name, CostRate, Availability, ModifiedDate
        FROM AdventureWorks2019.Production.Location;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_location', @rows, @rows, 0, @dur;

        -- 25. ScrapReason
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_scrap_reason;
        INSERT INTO bronze.aw_scrap_reason (
            scrap_reason_id, scrap_reason_name, modified_date
        )
        SELECT ScrapReasonID, Name, ModifiedDate
        FROM AdventureWorks2019.Production.ScrapReason;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_scrap_reason', @rows, @rows, 0, @dur;

        -- 26. ProductCostHistory (historial real de costos para SCD Tipo 2)
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_product_cost_history;
        INSERT INTO bronze.aw_product_cost_history (
            product_id, start_date, end_date, standard_cost, modified_date
        )
        SELECT ProductID, StartDate, EndDate, StandardCost, ModifiedDate
        FROM AdventureWorks2019.Production.ProductCostHistory;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_product_cost_history', @rows, @rows, 0, @dur;

        -- 27. ProductListPriceHistory (historial real de precios de lista para SCD Tipo 2)
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.aw_product_list_price_history;
        INSERT INTO bronze.aw_product_list_price_history (
            product_id, start_date, end_date, list_price, modified_date
        )
        SELECT ProductID, StartDate, EndDate, ListPrice, ModifiedDate
        FROM AdventureWorks2019.Production.ProductListPriceHistory;
        SET @rows = @@ROWCOUNT;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.aw_product_list_price_history', @rows, @rows, 0, @dur;

        -- 28. CSV Externo: Feriados Comerciales
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.ext_holidays;
        SET @sql = N'BULK INSERT bronze.ext_holidays FROM ''' + @path_clean + N'holidays_2011_2016.csv'' '
                 + N'WITH (FORMAT = ''CSV'', FIRSTROW = 2, FIELDTERMINATOR = '','', CODEPAGE = ''65001'', TABLOCK);';
        EXEC sp_executesql @sql;
        SELECT @rows = COUNT(*) FROM bronze.ext_holidays;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.ext_holidays', @rows, @rows, 0, @dur;

        -- 29. CSV Externo: Países Banco Mundial
        SET @t0 = SYSDATETIME();
        TRUNCATE TABLE bronze.ext_world_bank_countries;
        SET @sql = N'BULK INSERT bronze.ext_world_bank_countries FROM ''' + @path_clean + N'world_bank_countries.csv'' '
                 + N'WITH (FORMAT = ''CSV'', FIRSTROW = 2, FIELDTERMINATOR = '','', CODEPAGE = ''65001'', TABLOCK);';
        EXEC sp_executesql @sql;
        SELECT @rows = COUNT(*) FROM bronze.ext_world_bank_countries;
        SET @dur = DATEDIFF(MILLISECOND, @t0, SYSDATETIME()) / 1000.0;
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'bronze.ext_world_bank_countries', @rows, @rows, 0, @dur;

        PRINT 'CARGA CAPA BRONCE COMPLETADA SIN ERRORES.';
    END TRY
    BEGIN CATCH
        DECLARE @err NVARCHAR(MAX) = ERROR_MESSAGE();
        EXEC ctrl.sp_log_step @batch_id, 'bronze', 'ERROR_GLOBAL_BRONZE', 0, 0, 0, 0, 'ERROR', @err;
        THROW;
    END CATCH
END;
GO
