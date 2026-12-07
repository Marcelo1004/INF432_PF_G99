# INF432 · Proyecto Final — Sistema de Soporte a la Toma de Decisiones (Grupo 99)

**Universidad Autónoma «Gabriel René Moreno» (UAGRM)**  
**Facultad de Ingeniería en Ciencias de la Computación y Telecomunicaciones (FICCT)**  
**Materia:** INF432 – Sistemas para el Soporte a la Toma de Decisiones · **Gestión:** II/2026

---

## 1. Integrantes y Contexto Organizacional

| N.º | Integrante | Registro | Rol principal |
| :-: | :--- | :--- | :--- |
| 1 | Alcoba Banzer Marcelo | 220153167 | Ingeniería de datos SQL (Bronce, Plata, Oro y ETL) |
| 2 | Claure Pinto Cristian | 221044231 | Minería de datos en Python (Prophet, SARIMAX, k-means, Árbol) |
| 3 | Saucedo Lino Omar Aly | 217047882 | Inteligencia de negocios (Power BI, DAX) y documentación |

- **Rubro y escenario organizacional:** Manufactura y comercialización multicanal de bicicletas, componentes, indumentaria y accesorios (*Adventure Works Cycles*, operando ventas directas **Online B2C** y mayoristas **Reseller B2B** en Norteamérica, Europa y Pacífico).
- **Nombre del repositorio y base de datos:** `INF432_PF_G99` / `DW_AdventureWorks_G99`.

---

## 2. Matriz de Decisiones y Trazabilidad Analítica

| ID | Decisión de negocio | Pregunta analítica | Decisor | Frecuencia | KPI de negocio y fórmula | Tablas / Vistas en Capa Oro | Algoritmo Python / OLAP | Página Power BI |
| :-: | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **D1** | Planificar compras, reposición de inventario y metas mensuales del canal Online B2C | ¿Cuánto venderá el canal Online B2C en los próximos 6 meses y qué nivel de stock e importaciones se requiere? | Gerente de Operaciones / Compras | Mensual | **Cumplimiento de meta mensual Online:** $\frac{\text{Ventas Reales Online}}{\text{Meta / Pronóstico}} \times 100$ y **Cobertura sobre punto de reorden:** $\frac{\text{Stock Actual}}{\text{Punto Reorden}}$ *(MAPE y RMSE monitorean el modelo)* | `fact_sales`, `fact_purchases`, `fact_inventory`, `fact_currency_rates`, `gold.vw_ml_monthly_sales` → `gold.ml_sales_forecast` | **Prophet** vs. **SARIMAX** vs. *Naive* + OLAP Q1, Q3 | **Pág. 1** (Resumen), **Pág. 2** (Tiempo/Producto), **Pág. 4** (Pronóstico D1) |
| **D2** | Priorizar campañas de retención, fidelización y expansión geográfica por segmento RFM | ¿Qué segmentos de clientes B2B/B2C concentran los ingresos y en qué países/niveles de ingreso focalizar campañas? | Gerente Comercial / Marketing | Trimestral | **Participación de ventas por clúster RFM:** $\frac{\sum \text{Ventas}_{\text{clúster}}}{\sum \text{Ventas}_{\text{total}}} \times 100$ | `fact_sales`, `dim_customer`, `dim_territory`, `gold.vw_ml_customer_rfm` → `gold.ml_customer_segments` | **Agrupamiento k-means** ($k = 5$) + OLAP Q2, Q4 | **Pág. 3** (Clientes y Geografía), **Pág. 5** (Segmentos y Recompra) |
| **D3** | Focalizar campañas de activación temprana tras la primera compra en clientes Online B2C | ¿Qué clientes Online B2C volverán a comprar dentro de los **180 días** posteriores a su primer pedido? | Gerente Comercial / CRM | Mensual / Post-compra | **Tasa de recompra B2C a 180 días:** $\frac{\text{Clientes B2C con recompra }\le 180\text{ d}}{\text{Total clientes cohorte}} \times 100$ | `fact_sales`, `gold.vw_ml_b2c_repeat_purchase` → `gold.ml_customer_repeat_propensity` (ventana fija 180d + `dataset_split`) | **Árbol de Decisión** (`DecisionTreeClassifier`) + OLAP Q2 | **Pág. 3** (Clientes), **Pág. 5** (Segmentos y Recompra D2/D3) |
| **D4** | Controlar mermas en planta, impacto de promociones sobre margen histórico y cuotas Reseller B2B | ¿Qué motivos de merma concentran el desperdicio fabril, qué promociones erosionan el margen y qué vendedores cumplen su cuota? | Gerente de Planta / Finanzas | Semanal / Trimestral | **Tasa de merma en planta:** $\frac{\text{Unidades Mermadas}}{\text{Unidades Ordenadas}} \times 100$ · **Cumplimiento Cuota B2B:** $\frac{\text{Ventas Reseller}}{\text{Cuota Asignada}} \times 100$ | `fact_work_orders`, `fact_sales_quotas`, `fact_sales` (margen histórico SCD2) | **Consultas OLAP Q5 & Q6** (Pareto `SUM OVER` y `ROLLUP` promociones) | **Pág. 1** (Cuotas B2B), **Pág. 2** (Margen e Inventario/Mermas D4) |

---

## 3. Fuentes de Datos, Licencias y Enlaces Externos

El Data Warehouse integra **3 fuentes heterogéneas** (ninguna pertenece a Data Warehouses preconstruidos como `AdventureWorksDW` ni a datasets de ejemplo de clase) y excluye estrictamente datos personales identificables (PII):

1. **Base operacional `AdventureWorks2019` OLTP (27 tablas transaccionales, maestras e históricas):**
   - **Origen y licencia:** Microsoft SQL Server Samples (`AdventureWorks2019`), licencia **MIT**.
   - **Nota sobre alcance del proyecto (Anexo A):** Se utiliza la base transaccional OLTP (`AdventureWorks2019`) diseñando íntegramente el esquema Medallón y el DW en `DW_AdventureWorks_G99`, sin utilizar el Data Warehouse preconstruido `AdventureWorksDW` ni datasets de ejemplo de clase.
   - **SCD Tipo 2 histórico:** Incluye `Production.ProductCostHistory` y `Production.ProductListPriceHistory` (395 registros cada una, 77 productos multiversión) para versionar `gold.dim_product` con costos y márgenes históricos exactos de 2011–2014.
   - **Nota de tamaño (>50 MB):** El respaldo `AdventureWorks2019.bak` pesa **199,12 MB** (supera el límite de 50 MB recomendado para el repositorio y el bloqueo de 100 MB de GitHub), por lo que **no se versiona en Git**.
   - **Enlace de descarga oficial:** <https://github.com/Microsoft/sql-server-samples/releases/tag/adventureworks>
   - **Privacidad:** `bronze.sp_load_bronze` omite columnas PII (`NationalIDNumber`, `LoginID`, nombres/correos/teléfonos de `Person.Person`), anonimizando vendedores como `EMP-XXXX`.
2. **Calendario de feriados comerciales (`data/raw/holidays_2011_2016.csv` — 46 registros, 1,7 KB):**
   - **Origen y licencia:** Feriados federales de EE. UU. (U.S. Office of Personnel Management — OPM), *Black Friday* comercial y *Canada Day* (2011–2016), dominio público.
   - **Uso:** Conforma `gold.dim_date` (`is_holiday`, `holiday_name`, `holiday_type`) y alimenta el componente de feriados de Prophet.
3. **Clasificación económica de países del Banco Mundial (`data/raw/world_bank_countries.csv` — 15 registros, 0,8 KB):**
   - **Origen y licencia:** Extracto de *World Bank Country and Lending Groups* (World Bank Open Data, **clasificación fiscal FY2014**, publicada en julio de 2013 y coherente con el cierre del período transaccional 2011–2014, licencia **CC BY 4.0**: <https://datahelpdesk.worldbank.org/knowledgebase/articles/906519>), donde Chile figura como *High income* y Argentina como *Upper middle income*.
   - **Uso:** Conforma `gold.dim_territory` (`wb_region`, `wb_income_group`). Contiene intencionalmente un registro duplicado sin normalizar (`'us '` en minúsculas con espacio) que es detectado y enviado a cuarentena en `ctrl.dwh_rejected_rows` durante la carga a Plata.

---

## 4. Estructura del Repositorio

```text
INF432_PF_G99/
├── README.md
├── .gitignore
├── data/
│   ├── raw/
│   │   ├── holidays_2011_2016.csv
│   │   └── world_bank_countries.csv
│   └── processed/
├── sql/
│   ├── 00_base_y_esquemas/
│   │   └── 01_init_database.sql
│   ├── 01_bronze/
│   │   ├── 01_ddl_bronze.sql
│   │   └── 02_sp_load_bronze.sql
│   ├── 02_silver/
│   │   ├── 01_ddl_silver.sql
│   │   └── 02_sp_load_silver.sql
│   ├── 03_gold/
│   │   ├── 01_ddl_gold_dimensions.sql
│   │   ├── 02_ddl_gold_facts.sql
│   │   ├── 03_ddl_gold_ml_tables.sql
│   │   ├── 04_sp_load_gold.sql
│   │   └── 05_views_mineria.sql
│   ├── 04_consultas/
│   │   └── 01_consultas_olap.sql
│   └── ejecutar_todo.sql
├── mineria/
│   ├── requirements.txt
│   ├── db_config.py
│   ├── 01_prophet.ipynb
│   ├── 02_arima_y_comparacion.ipynb
│   ├── 03_kmeans.ipynb
│   └── 04_arbol_decision.ipynb
├── powerbi/
│   ├── INF432_PF_G99_Informes.pbix
│   └── INF432_PF_G99_Informes.pdf
└── docs/
    ├── INF432_PF_G99_Informe.docx / .pdf
    ├── INF432_PF_G99_Bitacora_ETL.pdf
    └── INF432_PF_G99_Diapositivas.pptx / .pdf
```

---

## 5. Pasos para Reconstruir el Sistema Desde Cero

### Requisitos previos
- **SQL Server 2017 o superior** (requisito obligatorio para `BULK INSERT ... WITH (FORMAT = 'CSV')`, instancia local `localhost` con autenticación Windows) + `sqlcmd` (ODBC Driver 17/18).
- Base fuente **`AdventureWorks2019`** restaurada desde `AdventureWorks2019.bak` (ver enlace en la sección 3).
- **Python 3.12** (64-bit) y **Power BI Desktop**.
- **Permiso de lectura de SQL Server sobre `data\raw\`:** la cuenta de servicio de SQL Server (`NT Service\MSSQLSERVER`) debe poder leer los CSV del repositorio (evitar ubicaciones bloqueadas; en este entorno local ya fue validado directamente con `sys.dm_os_file_exists`).

### Paso A — Construir las 3 capas del Data Warehouse y verificar idempotencia
Abra PowerShell en la **raíz del repositorio** (`INF432_PF_G99/`) y ejecute **dos veces seguidas** el orquestador maestro `sql/ejecutar_todo.sql` (crea la BD `DW_AdventureWorks_G99` si no existe, esquemas, tablas, procedimientos, vistas y corre Bronce → Plata → Oro):

```powershell
$env:RAW_PATH = "$PWD\data\raw"
sqlcmd -S localhost -E -C -b -i sql\ejecutar_todo.sql
# Segunda ejecución consecutiva para comprobar idempotencia (Batch ID 2):
sqlcmd -S localhost -E -C -b -i sql\ejecutar_todo.sql
```

*(En CMD: `sqlcmd -S localhost -E -C -b -v RAW_PATH="%CD%\data\raw" -i sql\ejecutar_todo.sql`).*

Luego ejecute las 6 consultas OLAP sobre la capa Oro:

```powershell
sqlcmd -S localhost -E -C -b -i sql\04_consultas\01_consultas_olap.sql
```

#### Cifras de control verificadas (Batch 1 y Batch 2 idénticos)
- **Total filas Bronce (29 tablas):** `303.273`
- **Total filas Plata (29 tablas):** `303.272` (**1 fila rechazada:** `bronze.ext_world_bank_countries`, código duplicado `'us '` registrado en `ctrl.dwh_rejected_rows`)
- **Total filas Oro (13 dimensiones + 6 hechos):** `244.829` (`gold.dim_product` contiene `606` versiones reales SCD Tipo 2 sobre `504` productos —`607` filas incluyendo el miembro desconocido `-1`—, con `77` productos multiversión; costo histórico total `$97.288.600,80` y margen bruto histórico `11,43 %`).
- **Cuadre financiero Plata vs. Oro (`diferencia_monto = 0.0000`):**
  - `gold.fact_sales`: `121.317` filas · `$109.846.381,4250` · diferencia `0,0000` (carga ordenada determinista `ORDER BY sales_order_id, sales_order_detail_id`)
  - `gold.fact_purchases`: `8.845` filas · `$63.791.994,8380` · diferencia `0,0000`
  - `gold.fact_sales_quotas`: `163` filas · `$95.714.000,0000` · diferencia `0,0000`
  - `gold.fact_inventory`: `1.069` filas (corte único `2014-08-12`, `0` fechas desconocidas) · `$20.092.679,1712` · diferencia `0,0000`

### Paso B — Configurar Python y ejecutar los 4 notebooks de Minería
Cree un entorno virtual local `.venv` en la raíz del repositorio (ya ignorado automáticamente por `.gitignore` para no subirlo a GitHub), instale las dependencias y ejecute los 4 notebooks en orden:

```powershell
python -m venv .venv
.venv\Scripts\python.exe -m pip install -r mineria\requirements.txt

# Opcional si su servidor/base no es localhost / DW_AdventureWorks_G99:
# $env:DWH_SQL_SERVER = "localhost"
# $env:DWH_SQL_DATABASE = "DW_AdventureWorks_G99"

$nbconvert = ".venv\Scripts\jupyter-nbconvert.exe"
& $nbconvert --to notebook --execute --inplace mineria\01_prophet.ipynb
& $nbconvert --to notebook --execute --inplace mineria\02_arima_y_comparacion.ipynb
& $nbconvert --to notebook --execute --inplace mineria\03_kmeans.ipynb
& $nbconvert --to notebook --execute --inplace mineria\04_arbol_decision.ipynb
```

#### Resultados reales verificados en Capa Oro (`gold.ml_*`)
- **`01_prophet.ipynb` (D1 — Online B2C, 36 meses `2011-06` a `2014-05`, train 30 / test 6):**  
  `MAE = $303.967,26` · `RMSE = $425.505,08` · **`MAPE = 17,52 %`** · Validación cruzada (`5` cortes): `MAPE promedio = 50,58 %` (explicado por la expansión estructural del catálogo Online a mediados de 2013) · Intervalos 95 % positivos. Modelo ganador para D1 por menor MAPE en prueba.
- **`02_arima_y_comparacion.ipynb` (D1 — `SARIMAX(2, 1, 0)x(1, 0, 0, 12)` sobre $\ln(y)$):**  
  Residuos ruido blanco (Ljung-Box $p = 0{,}9449$ en lag 6, $p = 0{,}5755$ en lag 10, $p = 0{,}6626$ en lag 12; Jarque-Bera $p = 0{,}06$; Heterocedasticidad $p = 0{,}57$) · `MAE = $391.382,32` · `RMSE = $403.760,88` (levemente mejor en RMSE) · **`MAPE = 25,27 %`** vs. *Naive Estacional* (`MAPE = 68,10 %`).
- **`03_kmeans.ipynb` (D2 — RFM `19.119` clientes):**  
  Óptimo por máxima silueta: **$k = 5$**, `Silhouette Score = 0,3960`, guardado en `gold.ml_customer_segments`.
- **`04_arbol_decision.ipynb` (D3 — Propensión de recompra B2C a 180 días, `18.484` clientes Online):**  
  Ventana fija de observación de **180 días** desde la primera compra (`is_repeat_180d`) sobre toda la cohorte madura `2011–2013` (`12.466` clientes, tasa base uniforme `10,73 %`, 80/20 estratificado con `class_weight="balanced"` y `StratifiedKFold(5)` → `max_depth = 5`), más puntuación en `scoring_2014` (`6.018` clientes, trazables con `dataset_split`). Métricas en prueba (`2.494` clientes): `Accuracy = 0,8212` · `Precision = 0,3622` (`3,4x` sobre la tasa base) · **`Recall = 0,8731`** · `F1 = 0,5120` · **`ROC-AUC = 0,8975`**, guardado en `gold.ml_customer_repeat_propensity` (`High: 3.583`, `Medium: 1.987`, `Low: 12.914`).

### Paso C — Actualizar Power BI, documentación y entrega en Git
1. Abra `powerbi/INF432_PF_G99_Informes.pbix` en **Power BI Desktop** apuntando a `DW_AdventureWorks_G99` (capa `gold`, con `dim_date` filtrada a `date_key <> -1` para cálculos de inteligencia de tiempo y relación 1:1 en `customer_key` hacia `gold.ml_customer_segments` y `gold.ml_customer_repeat_propensity`) y presione **Actualizar** (*Refresh*).
2. El tablero cubre **5 páginas analíticas** vinculadas a las decisiones `D1`–`D4` (incluyendo pronóstico `gold.ml_sales_forecast` con errores por `model_name`, cuotas Reseller B2B filtradas a `channel_code = "Reseller"`, mermas fabriles de `fact_work_orders`, segmentación RFM y propensión de recompra a 180 días) y se exporta completo a `powerbi/INF432_PF_G99_Informes.pdf`.
3. Consulte en `docs/` la documentación final (Informe técnico en `.docx`/`.pdf`, Bitácora ETL en `.pdf` y Diapositivas en `.pptx`/`.pdf`).
4. Registre los commits del equipo y cree la etiqueta de cierre:
   ```powershell
   git tag -a entrega-final -m "Entrega final Proyecto INF432 - Grupo 99"
   git push origin main --tags
   ```
