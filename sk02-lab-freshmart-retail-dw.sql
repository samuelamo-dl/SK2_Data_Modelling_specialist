/* ============================================================================
   SK-02 GUIDED LAB
   FreshMart Retail Analytics Data Warehouse
   PostgreSQL / DataGrip Execution Script

   PURPOSE:
   Build a retail analytics data warehouse from an OLTP source system.

   BUSINESS PROBLEM:
   FreshMart's OLTP database is good for transactions but bad for analytics.
   Reports require many joins, run slowly, affect live POS operations, and do
   not support long-term historical analysis.

   WHAT THIS SCRIPT DOES:
   1. Creates sample OLTP source data
   2. Performs source analysis
   3. Creates a star-schema data warehouse
   4. Loads dimensions and fact table
   5. Implements SCD Type 2 for customers and products
   6. Runs analytical queries
   7. Adds performance optimization
   8. Runs validation checks
   ============================================================================ */


/* ============================================================================
   DELIVERABLE 0: CREATE SAMPLE SOURCE OLTP DATA
   ----------------------------------------------------------------------------
   WHY:
   The lab assumes that FreshMart already has an OLTP PostgreSQL database.
   Since we need runnable data in DataGrip, this section creates a small
   representative OLTP schema.

   SOURCE SCHEMA:
   source_oltp

   NOTE:
   In a real company, this schema would already exist and would come from
   FreshMart's operational point-of-sale / order management system.
   ============================================================================ */

CREATE SCHEMA IF NOT EXISTS source_oltp;

DROP TABLE IF EXISTS source_oltp.promotion_products CASCADE;
DROP TABLE IF EXISTS source_oltp.order_items CASCADE;
DROP TABLE IF EXISTS source_oltp.orders CASCADE;
DROP TABLE IF EXISTS source_oltp.promotions CASCADE;
DROP TABLE IF EXISTS source_oltp.products CASCADE;
DROP TABLE IF EXISTS source_oltp.suppliers CASCADE;
DROP TABLE IF EXISTS source_oltp.brands CASCADE;
DROP TABLE IF EXISTS source_oltp.product_subcats CASCADE;
DROP TABLE IF EXISTS source_oltp.product_categories CASCADE;
DROP TABLE IF EXISTS source_oltp.customer_addresses CASCADE;
DROP TABLE IF EXISTS source_oltp.customers CASCADE;
DROP TABLE IF EXISTS source_oltp.customer_segments CASCADE;
DROP TABLE IF EXISTS source_oltp.stores CASCADE;
DROP TABLE IF EXISTS source_oltp.store_districts CASCADE;
DROP TABLE IF EXISTS source_oltp.store_regions CASCADE;
DROP TABLE IF EXISTS source_oltp.employees CASCADE;


/* -------------------------------
   OLTP geography / store hierarchy
   ------------------------------- */

CREATE TABLE source_oltp.store_regions (
    region_id      INT PRIMARY KEY,
    region_name    VARCHAR(100) NOT NULL
);

CREATE TABLE source_oltp.store_districts (
    district_id    INT PRIMARY KEY,
    district_name  VARCHAR(100) NOT NULL,
    region_id      INT NOT NULL REFERENCES source_oltp.store_regions(region_id)
);

CREATE TABLE source_oltp.employees (
    employee_id    INT PRIMARY KEY,
    first_name     VARCHAR(100),
    last_name      VARCHAR(100)
);

CREATE TABLE source_oltp.stores (
    store_id        INT PRIMARY KEY,
    store_name      VARCHAR(100) NOT NULL,
    store_type      VARCHAR(50),
    district_id     INT REFERENCES source_oltp.store_districts(district_id),
    city            VARCHAR(100),
    state           VARCHAR(50),
    country         CHAR(2),
    postal_code     VARCHAR(10),
    square_footage  INT,
    opening_date    DATE,
    manager_id      INT REFERENCES source_oltp.employees(employee_id)
);


/* -------------------------------
   OLTP customer tables
   ------------------------------- */

CREATE TABLE source_oltp.customer_segments (
    segment_id      INT PRIMARY KEY,
    segment_name    VARCHAR(50) NOT NULL
);

CREATE TABLE source_oltp.customers (
    customer_id        INT PRIMARY KEY,
    first_name         VARCHAR(100),
    last_name          VARCHAR(100),
    email              VARCHAR(255),
    phone              VARCHAR(20),
    segment_id         INT REFERENCES source_oltp.customer_segments(segment_id),
    registration_date  DATE,
    updated_at         TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE source_oltp.customer_addresses (
    address_id    INT PRIMARY KEY,
    customer_id   INT REFERENCES source_oltp.customers(customer_id),
    city          VARCHAR(100),
    state         VARCHAR(50),
    country       CHAR(2),
    postal_code   VARCHAR(10),
    is_primary    BOOLEAN DEFAULT TRUE
);


/* -------------------------------
   OLTP product tables
   ------------------------------- */

CREATE TABLE source_oltp.product_categories (
    category_id    INT PRIMARY KEY,
    category_name  VARCHAR(100) NOT NULL
);

CREATE TABLE source_oltp.product_subcats (
    subcategory_id    INT PRIMARY KEY,
    subcategory_name  VARCHAR(100) NOT NULL,
    category_id       INT REFERENCES source_oltp.product_categories(category_id)
);

CREATE TABLE source_oltp.brands (
    brand_id    INT PRIMARY KEY,
    brand_name  VARCHAR(100) NOT NULL
);

CREATE TABLE source_oltp.suppliers (
    supplier_id    INT PRIMARY KEY,
    supplier_name  VARCHAR(200) NOT NULL
);

CREATE TABLE source_oltp.products (
    product_id      INT PRIMARY KEY,
    product_name    VARCHAR(200) NOT NULL,
    brand_id        INT REFERENCES source_oltp.brands(brand_id),
    subcategory_id  INT REFERENCES source_oltp.product_subcats(subcategory_id),
    supplier_id     INT REFERENCES source_oltp.suppliers(supplier_id),
    unit_cost       DECIMAL(10,2),
    list_price      DECIMAL(10,2),
    weight_kg       DECIMAL(8,3),
    is_active       BOOLEAN DEFAULT TRUE
);


/* -------------------------------
   OLTP promotion and sales tables
   ------------------------------- */

CREATE TABLE source_oltp.promotions (
    promotion_id       INT PRIMARY KEY,
    promotion_name     VARCHAR(200),
    promotion_type     VARCHAR(50),
    discount_percent   DECIMAL(5,2),
    start_date         DATE,
    end_date           DATE,
    is_active          BOOLEAN
);

CREATE TABLE source_oltp.promotion_products (
    promotion_id   INT REFERENCES source_oltp.promotions(promotion_id),
    product_id     INT REFERENCES source_oltp.products(product_id),
    PRIMARY KEY (promotion_id, product_id)
);

CREATE TABLE source_oltp.orders (
    order_id      INT PRIMARY KEY,
    customer_id   INT REFERENCES source_oltp.customers(customer_id),
    store_id      INT REFERENCES source_oltp.stores(store_id),
    order_date    DATE NOT NULL,
    updated_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE source_oltp.order_items (
    order_id         INT REFERENCES source_oltp.orders(order_id),
    line_number      SMALLINT NOT NULL,
    product_id       INT REFERENCES source_oltp.products(product_id),
    quantity         INT NOT NULL,
    unit_price       DECIMAL(10,2) NOT NULL,
    discount_amount  DECIMAL(10,2) DEFAULT 0,
    PRIMARY KEY (order_id, line_number)
);


/* -------------------------------
   Insert sample OLTP data
   ------------------------------- */

INSERT INTO source_oltp.store_regions VALUES
(1, 'North'),
(2, 'South'),
(3, 'East'),
(4, 'West');

INSERT INTO source_oltp.store_districts VALUES
(1, 'North District A', 1),
(2, 'South District A', 2),
(3, 'East District A', 3),
(4, 'West District A', 4);

INSERT INTO source_oltp.employees VALUES
(1, 'Ama', 'Mensah'),
(2, 'Kojo', 'Owusu'),
(3, 'Jane', 'Smith'),
(4, 'John', 'Brown');

INSERT INTO source_oltp.stores VALUES
(101, 'FreshMart Accra Central', 'Supermarket', 1, 'Accra', 'GA', 'GH', '00233', 25000, '2020-01-15', 1),
(102, 'FreshMart Kumasi Mall', 'Supermarket', 2, 'Kumasi', 'AS', 'GH', '00234', 22000, '2021-06-10', 2),
(103, 'FreshMart East Express', 'Express', 3, 'Tema', 'GA', 'GH', '00235', 8000, '2022-03-05', 3),
(104, 'FreshMart West Online', 'Online', 4, 'Takoradi', 'WR', 'GH', '00236', 5000, '2023-09-01', 4);

INSERT INTO source_oltp.customer_segments VALUES
(1, 'Budget'),
(2, 'Standard'),
(3, 'Premium');

INSERT INTO source_oltp.customers VALUES
(1001, 'Samuel', 'Amo', 'samuel@example.com', '0240000001', 2, '2024-01-10', '2025-01-05 10:00:00'),
(1002, 'Akua', 'Boateng', 'akua@example.com', '0240000002', 3, '2024-02-20', '2025-01-05 10:00:00'),
(1003, 'Kwame', 'Asante', 'kwame@example.com', '0240000003', 1, '2024-03-15', '2025-01-05 10:00:00'),
(1004, 'Esi', 'Darko', 'esi@example.com', '0240000004', 2, '2024-04-11', '2025-01-05 10:00:00');

INSERT INTO source_oltp.customer_addresses VALUES
(1, 1001, 'Accra', 'GA', 'GH', '00233', TRUE),
(2, 1002, 'Kumasi', 'AS', 'GH', '00234', TRUE),
(3, 1003, 'Tema', 'GA', 'GH', '00235', TRUE),
(4, 1004, 'Takoradi', 'WR', 'GH', '00236', TRUE);

INSERT INTO source_oltp.product_categories VALUES
(1, 'Groceries'),
(2, 'Beverages'),
(3, 'Household');

INSERT INTO source_oltp.product_subcats VALUES
(10, 'Rice and Grains', 1),
(11, 'Soft Drinks', 2),
(12, 'Cleaning Supplies', 3);

INSERT INTO source_oltp.brands VALUES
(1, 'FreshMart Own Brand'),
(2, 'Golden Foods'),
(3, 'CleanHome');

INSERT INTO source_oltp.suppliers VALUES
(1, 'Accra Wholesale Ltd'),
(2, 'Golden Foods Supplier'),
(3, 'CleanHome Distribution');

INSERT INTO source_oltp.products VALUES
(501, 'Premium Rice 5kg', 2, 10, 2, 35.00, 55.00, 5.000, TRUE),
(502, 'Orange Juice 1L', 1, 11, 1, 8.00, 15.00, 1.000, TRUE),
(503, 'Laundry Detergent 2kg', 3, 12, 3, 20.00, 35.00, 2.000, TRUE),
(504, 'Mineral Water Pack', 1, 11, 1, 12.00, 22.00, 3.000, TRUE);

INSERT INTO source_oltp.promotions VALUES
(201, 'January Grocery Discount', 'Percentage', 10.00, '2025-01-01', '2025-01-31', TRUE),
(202, 'Beverage Weekend Promo', 'Percentage', 15.00, '2025-02-01', '2025-02-28', TRUE);

INSERT INTO source_oltp.promotion_products VALUES
(201, 501),
(202, 502),
(202, 504);

INSERT INTO source_oltp.orders VALUES
(9001, 1001, 101, '2025-01-05', '2025-01-05 12:00:00'),
(9002, 1002, 102, '2025-01-10', '2025-01-10 12:00:00'),
(9003, 1003, 103, '2025-02-03', '2025-02-03 12:00:00'),
(9004, 1004, 104, '2025-02-15', '2025-02-15 12:00:00'),
(9005, 1001, 101, '2024-01-05', '2024-01-05 12:00:00'),
(9006, 1002, 102, '2024-02-10', '2024-02-10 12:00:00');

INSERT INTO source_oltp.order_items VALUES
(9001, 1, 501, 2, 55.00, 11.00),
(9001, 2, 502, 3, 15.00, 0.00),
(9002, 1, 503, 1, 35.00, 0.00),
(9003, 1, 502, 5, 15.00, 11.25),
(9003, 2, 504, 2, 22.00, 6.60),
(9004, 1, 501, 1, 55.00, 5.50),
(9005, 1, 501, 1, 50.00, 0.00),
(9006, 1, 502, 4, 14.00, 0.00);


/* ============================================================================
   DELIVERABLE 1: SOURCE ANALYSIS
   ----------------------------------------------------------------------------
   WHAT WE WANT TO ACHIEVE:
   Understand the OLTP schema and prove why reporting directly on OLTP is hard.

   KEY POINT:
   OLTP is normalized for transactions, not analytics.
   The old reporting query needs many joins across normalized tables.
   ============================================================================ */


/* Check source table row counts */
SELECT 'orders' AS table_name, COUNT(*) AS row_count FROM source_oltp.orders
UNION ALL
SELECT 'order_items', COUNT(*) FROM source_oltp.order_items
UNION ALL
SELECT 'customers', COUNT(*) FROM source_oltp.customers
UNION ALL
SELECT 'customer_addresses', COUNT(*) FROM source_oltp.customer_addresses
UNION ALL
SELECT 'products', COUNT(*) FROM source_oltp.products
UNION ALL
SELECT 'stores', COUNT(*) FROM source_oltp.stores
UNION ALL
SELECT 'promotions', COUNT(*) FROM source_oltp.promotions
UNION ALL
SELECT 'promotion_products', COUNT(*) FROM source_oltp.promotion_products;


/* Inspect table sizes from PostgreSQL statistics */
SELECT
    schemaname,
    relname AS table_name,
    n_live_tup AS estimated_row_count,
    pg_size_pretty(pg_total_relation_size(relid)) AS total_size
FROM pg_stat_user_tables
WHERE schemaname = 'source_oltp'
ORDER BY n_live_tup DESC;


/* Old OLTP-style sales report.
   This query joins many normalized source tables.
   In a large real system, this is the kind of report that becomes slow. */
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT
    s.store_name,
    sr.region_name,
    pc.category_name,
    p.product_name,
    DATE_TRUNC('month', o.order_date) AS sales_month,
    COUNT(DISTINCT o.order_id) AS order_count,
    SUM(oi.quantity) AS units_sold,
    SUM(oi.quantity * oi.unit_price) AS gross_revenue,
    SUM(oi.discount_amount) AS total_discounts,
    SUM(oi.quantity * oi.unit_price - oi.discount_amount) AS net_revenue
FROM source_oltp.orders o
JOIN source_oltp.order_items oi
    ON o.order_id = oi.order_id
JOIN source_oltp.products p
    ON oi.product_id = p.product_id
JOIN source_oltp.product_subcats ps
    ON p.subcategory_id = ps.subcategory_id
JOIN source_oltp.product_categories pc
    ON ps.category_id = pc.category_id
JOIN source_oltp.stores s
    ON o.store_id = s.store_id
JOIN source_oltp.store_districts sd
    ON s.district_id = sd.district_id
JOIN source_oltp.store_regions sr
    ON sd.region_id = sr.region_id
WHERE o.order_date >= CURRENT_DATE - INTERVAL '24 months'
GROUP BY
    s.store_name,
    sr.region_name,
    pc.category_name,
    p.product_name,
    DATE_TRUNC('month', o.order_date)
ORDER BY
    sr.region_name,
    s.store_name,
    sales_month;


/* ============================================================================
   DELIVERABLE 2: DIMENSIONAL MODEL / STAR SCHEMA
   ----------------------------------------------------------------------------
   WHAT WE WANT TO ACHIEVE:
   Build a dedicated analytics schema using a star model.

   STAR SCHEMA:
   - Dimensions describe business entities.
   - Fact table stores measurable business events.

   GRAIN:
   fact_sales = one row per order line item.
   That means one product inside one order at one store on one date.
   ============================================================================ */

CREATE SCHEMA IF NOT EXISTS dw;


/* Drop old warehouse objects so script can be re-run safely */
DROP MATERIALIZED VIEW IF EXISTS dw.mv_daily_store_category_sales;

DROP TABLE IF EXISTS dw.fact_sales_partitioned CASCADE;
DROP TABLE IF EXISTS dw.fact_sales_2023 CASCADE;
DROP TABLE IF EXISTS dw.fact_sales_2024 CASCADE;
DROP TABLE IF EXISTS dw.fact_sales_2025 CASCADE;
DROP TABLE IF EXISTS dw.fact_sales_default CASCADE;

DROP TABLE IF EXISTS dw.fact_sales CASCADE;
DROP TABLE IF EXISTS dw.dim_promotion CASCADE;
DROP TABLE IF EXISTS dw.dim_store CASCADE;
DROP TABLE IF EXISTS dw.dim_product CASCADE;
DROP TABLE IF EXISTS dw.dim_customer CASCADE;
DROP TABLE IF EXISTS dw.dim_date CASCADE;


/* -------------------------------
   Dimension: dim_date
   Purpose:
   Supports time intelligence: day, month, quarter, fiscal calendar,
   weekend flag, holiday flag.
   ------------------------------- */

CREATE TABLE dw.dim_date (
    date_key        INT PRIMARY KEY,
    full_date       DATE NOT NULL UNIQUE,
    day_of_week     SMALLINT NOT NULL,
    day_name        VARCHAR(10) NOT NULL,
    day_of_month    SMALLINT NOT NULL,
    day_of_year     SMALLINT NOT NULL,
    week_of_year    SMALLINT NOT NULL,
    month_number    SMALLINT NOT NULL,
    month_name      VARCHAR(10) NOT NULL,
    month_short     CHAR(3) NOT NULL,
    quarter_number  SMALLINT NOT NULL,
    quarter_name    CHAR(2) NOT NULL,
    year_number     INT NOT NULL,
    year_month      CHAR(7) NOT NULL,
    fiscal_year     INT NOT NULL,
    fiscal_quarter  SMALLINT NOT NULL,
    is_weekend      BOOLEAN NOT NULL,
    is_holiday      BOOLEAN NOT NULL DEFAULT FALSE,
    holiday_name    VARCHAR(50)
);


/* -------------------------------
   Dimension: dim_customer
   SCD Type 2:
   Tracks historical changes to customer segment, address, email, etc.

   Surrogate key:
   customer_key is generated by the warehouse.

   Natural key:
   customer_id comes from the OLTP source system.
   ------------------------------- */

CREATE TABLE dw.dim_customer (
    customer_key        SERIAL PRIMARY KEY,
    customer_id         INT NOT NULL,
    first_name          VARCHAR(100),
    last_name           VARCHAR(100),
    email               VARCHAR(255),
    phone               VARCHAR(20),
    segment             VARCHAR(50),
    city                VARCHAR(100),
    state               VARCHAR(50),
    country             CHAR(2),
    postal_code         VARCHAR(10),
    registration_date   DATE,

    effective_start     DATE NOT NULL,
    effective_end       DATE NOT NULL DEFAULT '9999-12-31',
    is_current          BOOLEAN NOT NULL DEFAULT TRUE,
    source_updated_at   TIMESTAMP
);

CREATE INDEX idx_dim_customer_current
    ON dw.dim_customer(customer_id, is_current);

CREATE INDEX idx_dim_customer_daterange
    ON dw.dim_customer(customer_id, effective_start, effective_end);


/* -------------------------------
   Dimension: dim_product
   SCD Type 2:
   Tracks historical changes to category, cost, price, supplier, etc.
   ------------------------------- */

CREATE TABLE dw.dim_product (
    product_key         SERIAL PRIMARY KEY,
    product_id          INT NOT NULL,
    product_name        VARCHAR(200) NOT NULL,
    brand_name          VARCHAR(100),
    subcategory_name    VARCHAR(100),
    category_name       VARCHAR(100),
    supplier_name       VARCHAR(200),
    unit_cost           DECIMAL(10,2),
    list_price          DECIMAL(10,2),
    weight_kg           DECIMAL(8,3),
    is_active           BOOLEAN NOT NULL DEFAULT TRUE,

    effective_start     DATE NOT NULL,
    effective_end       DATE NOT NULL DEFAULT '9999-12-31',
    is_current          BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE INDEX idx_dim_product_current
    ON dw.dim_product(product_id, is_current);

CREATE INDEX idx_dim_product_daterange
    ON dw.dim_product(product_id, effective_start, effective_end);


/* -------------------------------
   Dimension: dim_store
   SCD Type 1:
   Store changes are overwritten with the latest values.
   ------------------------------- */

CREATE TABLE dw.dim_store (
    store_key       SERIAL PRIMARY KEY,
    store_id        INT NOT NULL UNIQUE,
    store_name      VARCHAR(100) NOT NULL,
    store_type      VARCHAR(50),
    district_name   VARCHAR(100),
    region_name     VARCHAR(100),
    city            VARCHAR(100),
    state           VARCHAR(50),
    country         CHAR(2),
    postal_code     VARCHAR(10),
    square_footage  INT,
    opening_date    DATE,
    manager_name    VARCHAR(200)
);


/* -------------------------------
   Dimension: dim_promotion
   Type 1 style:
   Promotion changes are overwritten.
   ------------------------------- */

CREATE TABLE dw.dim_promotion (
    promotion_key      SERIAL PRIMARY KEY,
    promotion_id       INT NOT NULL UNIQUE,
    promotion_name     VARCHAR(200),
    promotion_type     VARCHAR(50),
    discount_percent   DECIMAL(5,2),
    start_date         DATE,
    end_date           DATE,
    is_active          BOOLEAN
);


/* Placeholder row:
   Instead of NULL promotion keys in fact_sales, sales without a promotion
   will point to promotion_key = -1. */
INSERT INTO dw.dim_promotion (
    promotion_key,
    promotion_id,
    promotion_name,
    promotion_type,
    is_active
)
VALUES (-1, -1, 'No Promotion', 'None', FALSE)
ON CONFLICT (promotion_id) DO NOTHING;


/* -------------------------------
   Fact table: fact_sales

   GRAIN:
   One row per order line item.

   Measures:
   quantity, unit_price, discount, gross_revenue, net_revenue, gross_margin.

   Degenerate dimensions:
   order_id and order_line_number remain in the fact table because they are
   useful identifiers but do not need their own dimension table.
   ------------------------------- */

CREATE TABLE dw.fact_sales (
    sales_key           BIGSERIAL PRIMARY KEY,

    date_key            INT NOT NULL REFERENCES dw.dim_date(date_key),
    customer_key        INT NOT NULL REFERENCES dw.dim_customer(customer_key),
    product_key         INT NOT NULL REFERENCES dw.dim_product(product_key),
    store_key           INT NOT NULL REFERENCES dw.dim_store(store_key),
    promotion_key       INT NOT NULL DEFAULT -1 REFERENCES dw.dim_promotion(promotion_key),

    order_id            INT NOT NULL,
    order_line_number   SMALLINT NOT NULL,

    quantity            INT NOT NULL,
    unit_price          DECIMAL(10,2) NOT NULL,
    unit_cost           DECIMAL(10,2) NOT NULL,
    discount_amount     DECIMAL(10,2) NOT NULL DEFAULT 0,
    gross_revenue       DECIMAL(12,2) NOT NULL,
    net_revenue         DECIMAL(12,2) NOT NULL,
    gross_margin        DECIMAL(12,2) NOT NULL,

    etl_loaded_at       TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_fact_sales_order_line UNIQUE (order_id, order_line_number)
);


/* Indexes:
   These support common analytical query patterns:
   date filtering, store/date grouping, product/date grouping, customer analysis. */

CREATE INDEX idx_fact_date
    ON dw.fact_sales(date_key);

CREATE INDEX idx_fact_store_date
    ON dw.fact_sales(store_key, date_key);

CREATE INDEX idx_fact_product_date
    ON dw.fact_sales(product_key, date_key);

CREATE INDEX idx_fact_customer
    ON dw.fact_sales(customer_key);

CREATE INDEX idx_fact_date_store_cov
    ON dw.fact_sales(date_key, store_key)
    INCLUDE (net_revenue, quantity, gross_margin);


/* ============================================================================
   DELIVERABLE 3: ETL SQL
   ----------------------------------------------------------------------------
   WHAT WE WANT TO ACHIEVE:
   Populate the warehouse tables from the source OLTP schema.

   ETL ORDER:
   1. Load dim_date
   2. Load Type 1 dimensions: dim_store, dim_promotion
   3. Load SCD Type 2 dimensions: dim_customer, dim_product
   4. Load fact_sales using SCD-aware key lookups
   ============================================================================ */


/* -------------------------------
   3.1 Populate dim_date

   Uses GENERATE_SERIES to create one row per day from 2020 to 2030.
   FreshMart fiscal year starts in February.
   ------------------------------- */

INSERT INTO dw.dim_date
SELECT
    TO_CHAR(d, 'YYYYMMDD')::INT AS date_key,
    d::DATE AS full_date,
    EXTRACT(ISODOW FROM d)::SMALLINT AS day_of_week,
    TRIM(TO_CHAR(d, 'Day')) AS day_name,
    EXTRACT(DAY FROM d)::SMALLINT AS day_of_month,
    EXTRACT(DOY FROM d)::SMALLINT AS day_of_year,
    EXTRACT(WEEK FROM d)::SMALLINT AS week_of_year,
    EXTRACT(MONTH FROM d)::SMALLINT AS month_number,
    TRIM(TO_CHAR(d, 'Month')) AS month_name,
    TO_CHAR(d, 'Mon') AS month_short,
    EXTRACT(QUARTER FROM d)::SMALLINT AS quarter_number,
    'Q' || EXTRACT(QUARTER FROM d)::TEXT AS quarter_name,
    EXTRACT(YEAR FROM d)::INT AS year_number,
    TO_CHAR(d, 'YYYY-MM') AS year_month,

    CASE
        WHEN EXTRACT(MONTH FROM d) >= 2
            THEN EXTRACT(YEAR FROM d)::INT
        ELSE EXTRACT(YEAR FROM d)::INT - 1
    END AS fiscal_year,

    CASE
        WHEN EXTRACT(MONTH FROM d) IN (2, 3, 4) THEN 1
        WHEN EXTRACT(MONTH FROM d) IN (5, 6, 7) THEN 2
        WHEN EXTRACT(MONTH FROM d) IN (8, 9, 10) THEN 3
        ELSE 4
    END::SMALLINT AS fiscal_quarter,

    EXTRACT(ISODOW FROM d) IN (6, 7) AS is_weekend,
    FALSE AS is_holiday,
    NULL::VARCHAR(50) AS holiday_name
FROM GENERATE_SERIES(
    '2020-01-01'::DATE,
    '2030-12-31'::DATE,
    '1 day'::INTERVAL
) AS d
ON CONFLICT (date_key) DO NOTHING;


/* Mark simple fixed-date holidays */
UPDATE dw.dim_date
SET is_holiday = TRUE,
    holiday_name = 'New Year''s Day'
WHERE month_number = 1
  AND day_of_month = 1;

UPDATE dw.dim_date
SET is_holiday = TRUE,
    holiday_name = 'Independence Day'
WHERE month_number = 7
  AND day_of_month = 4;

UPDATE dw.dim_date
SET is_holiday = TRUE,
    holiday_name = 'Christmas Day'
WHERE month_number = 12
  AND day_of_month = 25;


/* Verify date dimension */
SELECT
    COUNT(*) AS days_generated,
    MIN(full_date) AS first_date,
    MAX(full_date) AS last_date
FROM dw.dim_date;


/* -------------------------------
   3.2 Load dim_store using Type 1 UPSERT

   Type 1 means:
   If the store already exists, overwrite it with the latest source values.
   ------------------------------- */

INSERT INTO dw.dim_store (
    store_id,
    store_name,
    store_type,
    district_name,
    region_name,
    city,
    state,
    country,
    postal_code,
    square_footage,
    opening_date,
    manager_name
)
SELECT
    s.store_id,
    s.store_name,
    s.store_type,
    sd.district_name,
    sr.region_name,
    s.city,
    s.state,
    s.country,
    s.postal_code,
    s.square_footage,
    s.opening_date,
    CONCAT(e.first_name, ' ', e.last_name) AS manager_name
FROM source_oltp.stores s
JOIN source_oltp.store_districts sd
    ON s.district_id = sd.district_id
JOIN source_oltp.store_regions sr
    ON sd.region_id = sr.region_id
LEFT JOIN source_oltp.employees e
    ON s.manager_id = e.employee_id
ON CONFLICT (store_id) DO UPDATE SET
    store_name = EXCLUDED.store_name,
    store_type = EXCLUDED.store_type,
    district_name = EXCLUDED.district_name,
    region_name = EXCLUDED.region_name,
    city = EXCLUDED.city,
    state = EXCLUDED.state,
    country = EXCLUDED.country,
    postal_code = EXCLUDED.postal_code,
    square_footage = EXCLUDED.square_footage,
    opening_date = EXCLUDED.opening_date,
    manager_name = EXCLUDED.manager_name;


/* Verify store dimension */
SELECT *
FROM dw.dim_store
ORDER BY store_key;


/* -------------------------------
   3.3 Load dim_promotion using Type 1 UPSERT

   Existing promotions are updated.
   New promotions are inserted.
   ------------------------------- */

INSERT INTO dw.dim_promotion (
    promotion_id,
    promotion_name,
    promotion_type,
    discount_percent,
    start_date,
    end_date,
    is_active
)
SELECT
    p.promotion_id,
    p.promotion_name,
    p.promotion_type,
    p.discount_percent,
    p.start_date,
    p.end_date,
    p.is_active
FROM source_oltp.promotions p
ON CONFLICT (promotion_id) DO UPDATE SET
    promotion_name = EXCLUDED.promotion_name,
    promotion_type = EXCLUDED.promotion_type,
    discount_percent = EXCLUDED.discount_percent,
    start_date = EXCLUDED.start_date,
    end_date = EXCLUDED.end_date,
    is_active = EXCLUDED.is_active;


/* Verify promotion dimension */
SELECT *
FROM dw.dim_promotion
ORDER BY promotion_key;


/* -------------------------------
   3.4 Load dim_customer using SCD Type 2

   SCD Type 2 logic:
   1. Stage current source customer data
   2. Close the old current row if tracked attributes changed
   3. Insert a new current row if no current row exists

   Tracked attributes in this script:
   segment, city, state, email.
   ------------------------------- */

DROP TABLE IF EXISTS stg_customer;

CREATE TEMPORARY TABLE stg_customer AS
SELECT
    c.customer_id,
    c.first_name,
    c.last_name,
    c.email,
    c.phone,
    cs.segment_name AS segment,
    ca.city,
    ca.state,
    ca.country,
    ca.postal_code,
    c.registration_date,
    c.updated_at AS source_updated_at
FROM source_oltp.customers c
LEFT JOIN source_oltp.customer_segments cs
    ON c.segment_id = cs.segment_id
LEFT JOIN source_oltp.customer_addresses ca
    ON c.customer_id = ca.customer_id
   AND ca.is_primary = TRUE;


/* Close changed current customer rows */
UPDATE dw.dim_customer dc
SET
    effective_end = CURRENT_DATE - 1,
    is_current = FALSE
FROM stg_customer stg
WHERE dc.customer_id = stg.customer_id
  AND dc.is_current = TRUE
  AND (
       dc.segment IS DISTINCT FROM stg.segment
    OR dc.city IS DISTINCT FROM stg.city
    OR dc.state IS DISTINCT FROM stg.state
    OR dc.email IS DISTINCT FROM stg.email
  );


/* Insert new customers or new changed versions */
INSERT INTO dw.dim_customer (
    customer_id,
    first_name,
    last_name,
    email,
    phone,
    segment,
    city,
    state,
    country,
    postal_code,
    registration_date,
    effective_start,
    effective_end,
    is_current,
    source_updated_at
)
SELECT
    stg.customer_id,
    stg.first_name,
    stg.last_name,
    stg.email,
    stg.phone,
    stg.segment,
    stg.city,
    stg.state,
    stg.country,
    stg.postal_code,
    stg.registration_date,
    '2020-01-01'::DATE AS effective_start,
    '9999-12-31'::DATE AS effective_end,
    TRUE AS is_current,
    stg.source_updated_at
FROM stg_customer stg
WHERE NOT EXISTS (
    SELECT 1
    FROM dw.dim_customer dc
    WHERE dc.customer_id = stg.customer_id
      AND dc.is_current = TRUE
);


/* Verify customer SCD:
   There should be exactly one current row per customer. */
SELECT
    customer_id,
    COUNT(*) AS current_row_count
FROM dw.dim_customer
WHERE is_current = TRUE
GROUP BY customer_id
HAVING COUNT(*) > 1;


/* View customer dimension */
SELECT
    customer_key,
    customer_id,
    first_name,
    last_name,
    segment,
    city,
    effective_start,
    effective_end,
    is_current
FROM dw.dim_customer
ORDER BY customer_id, effective_start;


/* -------------------------------
   3.5 Load dim_product using SCD Type 2

   Tracked attributes:
   product name, brand, subcategory, category, supplier, unit cost,
   list price, weight, active status.
   ------------------------------- */

DROP TABLE IF EXISTS stg_product;

CREATE TEMPORARY TABLE stg_product AS
SELECT
    p.product_id,
    p.product_name,
    b.brand_name,
    ps.subcategory_name,
    pc.category_name,
    sup.supplier_name,
    p.unit_cost,
    p.list_price,
    p.weight_kg,
    p.is_active
FROM source_oltp.products p
LEFT JOIN source_oltp.brands b
    ON p.brand_id = b.brand_id
LEFT JOIN source_oltp.product_subcats ps
    ON p.subcategory_id = ps.subcategory_id
LEFT JOIN source_oltp.product_categories pc
    ON ps.category_id = pc.category_id
LEFT JOIN source_oltp.suppliers sup
    ON p.supplier_id = sup.supplier_id;


/* Close changed current product rows */
UPDATE dw.dim_product dp
SET
    effective_end = CURRENT_DATE - 1,
    is_current = FALSE
FROM stg_product stg
WHERE dp.product_id = stg.product_id
  AND dp.is_current = TRUE
  AND (
       dp.product_name IS DISTINCT FROM stg.product_name
    OR dp.brand_name IS DISTINCT FROM stg.brand_name
    OR dp.subcategory_name IS DISTINCT FROM stg.subcategory_name
    OR dp.category_name IS DISTINCT FROM stg.category_name
    OR dp.supplier_name IS DISTINCT FROM stg.supplier_name
    OR dp.unit_cost IS DISTINCT FROM stg.unit_cost
    OR dp.list_price IS DISTINCT FROM stg.list_price
    OR dp.weight_kg IS DISTINCT FROM stg.weight_kg
    OR dp.is_active IS DISTINCT FROM stg.is_active
  );


/* Insert new products or new changed versions */
INSERT INTO dw.dim_product (
    product_id,
    product_name,
    brand_name,
    subcategory_name,
    category_name,
    supplier_name,
    unit_cost,
    list_price,
    weight_kg,
    is_active,
    effective_start,
    effective_end,
    is_current
)
SELECT
    stg.product_id,
    stg.product_name,
    stg.brand_name,
    stg.subcategory_name,
    stg.category_name,
    stg.supplier_name,
    stg.unit_cost,
    stg.list_price,
    stg.weight_kg,
    stg.is_active,
    '2020-01-01'::DATE AS effective_start,
    '9999-12-31'::DATE AS effective_end,
    TRUE AS is_current
FROM stg_product stg
WHERE NOT EXISTS (
    SELECT 1
    FROM dw.dim_product dp
    WHERE dp.product_id = stg.product_id
      AND dp.is_current = TRUE
);


/* Verify product SCD:
   There should be exactly one current row per product. */
SELECT
    product_id,
    COUNT(*) AS current_row_count
FROM dw.dim_product
WHERE is_current = TRUE
GROUP BY product_id
HAVING COUNT(*) > 1;


/* View product dimension */
SELECT
    product_key,
    product_id,
    product_name,
    category_name,
    unit_cost,
    list_price,
    effective_start,
    effective_end,
    is_current
FROM dw.dim_product
ORDER BY product_id, effective_start;


/* -------------------------------
   3.6 Demonstrate SCD Type 2 customer change

   This proves that SCD Type 2 works:
   - We update customer 1001 from Standard to Premium in OLTP.
   - Then we rerun the SCD load.
   - The old row closes and a new current row is inserted.

   NOTE:
   This demonstration happens before fact loading.
   ------------------------------- */

UPDATE source_oltp.customers
SET segment_id = 3,
    updated_at = CURRENT_TIMESTAMP
WHERE customer_id = 1001;


/* Restage customer data after source change */
DROP TABLE IF EXISTS stg_customer;

CREATE TEMPORARY TABLE stg_customer AS
SELECT
    c.customer_id,
    c.first_name,
    c.last_name,
    c.email,
    c.phone,
    cs.segment_name AS segment,
    ca.city,
    ca.state,
    ca.country,
    ca.postal_code,
    c.registration_date,
    c.updated_at AS source_updated_at
FROM source_oltp.customers c
LEFT JOIN source_oltp.customer_segments cs
    ON c.segment_id = cs.segment_id
LEFT JOIN source_oltp.customer_addresses ca
    ON c.customer_id = ca.customer_id
   AND ca.is_primary = TRUE;


/* Close changed current customer rows */
UPDATE dw.dim_customer dc
SET
    effective_end = CURRENT_DATE - 1,
    is_current = FALSE
FROM stg_customer stg
WHERE dc.customer_id = stg.customer_id
  AND dc.is_current = TRUE
  AND (
       dc.segment IS DISTINCT FROM stg.segment
    OR dc.city IS DISTINCT FROM stg.city
    OR dc.state IS DISTINCT FROM stg.state
    OR dc.email IS DISTINCT FROM stg.email
  );


/* Insert new current customer rows */
INSERT INTO dw.dim_customer (
    customer_id,
    first_name,
    last_name,
    email,
    phone,
    segment,
    city,
    state,
    country,
    postal_code,
    registration_date,
    effective_start,
    effective_end,
    is_current,
    source_updated_at
)
SELECT
    stg.customer_id,
    stg.first_name,
    stg.last_name,
    stg.email,
    stg.phone,
    stg.segment,
    stg.city,
    stg.state,
    stg.country,
    stg.postal_code,
    stg.registration_date,
    CURRENT_DATE AS effective_start,
    '9999-12-31'::DATE AS effective_end,
    TRUE AS is_current,
    stg.source_updated_at
FROM stg_customer stg
WHERE NOT EXISTS (
    SELECT 1
    FROM dw.dim_customer dc
    WHERE dc.customer_id = stg.customer_id
      AND dc.is_current = TRUE
);


/* Prove that customer 1001 now has history */
SELECT
    customer_key,
    customer_id,
    first_name,
    last_name,
    segment,
    effective_start,
    effective_end,
    is_current
FROM dw.dim_customer
WHERE customer_id = 1001
ORDER BY customer_key;


/* IMPORTANT SAMPLE-DATA ADJUSTMENT:
   Since our sample orders are in 2024/2025 and this demonstration creates
   a new SCD row using CURRENT_DATE, we update the current row effective_start
   so fact loading can still resolve sample order dates correctly.

   In a real production warehouse, you would not do this manual adjustment.
   You would load historical dimension versions with their true effective dates.
*/
UPDATE dw.dim_customer
SET effective_start = '2020-01-01'
WHERE is_current = TRUE;

UPDATE dw.dim_product
SET effective_start = '2020-01-01'
WHERE is_current = TRUE;


/* -------------------------------
   3.7 Load fact_sales incrementally

   High-water mark:
   Uses MAX(etl_loaded_at) to load only new/modified records.

   SCD-aware lookup:
   Uses order_date BETWEEN effective_start AND effective_end to find
   the correct customer/product version active at the time of sale.
   ------------------------------- */

DO $$
DECLARE
    v_hwm TIMESTAMP;
BEGIN
    SELECT COALESCE(MAX(etl_loaded_at), '1970-01-01'::TIMESTAMP)
    INTO v_hwm
    FROM dw.fact_sales;

    RAISE NOTICE 'Loading fact_sales from high-water mark: %', v_hwm;

    INSERT INTO dw.fact_sales (
        date_key,
        customer_key,
        product_key,
        store_key,
        promotion_key,
        order_id,
        order_line_number,
        quantity,
        unit_price,
        unit_cost,
        discount_amount,
        gross_revenue,
        net_revenue,
        gross_margin
    )
    SELECT
        TO_CHAR(o.order_date, 'YYYYMMDD')::INT AS date_key,

        dc.customer_key,
        dp.product_key,
        ds.store_key,

        COALESCE(dpr.promotion_key, -1) AS promotion_key,

        o.order_id,
        oi.line_number AS order_line_number,

        oi.quantity,
        oi.unit_price,
        dp.unit_cost,
        COALESCE(oi.discount_amount, 0) AS discount_amount,

        (oi.quantity * oi.unit_price) AS gross_revenue,

        (
            oi.quantity * oi.unit_price
            - COALESCE(oi.discount_amount, 0)
        ) AS net_revenue,

        (
            oi.quantity * oi.unit_price
            - COALESCE(oi.discount_amount, 0)
            - oi.quantity * dp.unit_cost
        ) AS gross_margin

    FROM source_oltp.orders o
    JOIN source_oltp.order_items oi
        ON o.order_id = oi.order_id

    JOIN dw.dim_customer dc
        ON o.customer_id = dc.customer_id
       AND o.order_date BETWEEN dc.effective_start AND dc.effective_end

    JOIN dw.dim_product dp
        ON oi.product_id = dp.product_id
       AND o.order_date BETWEEN dp.effective_start AND dp.effective_end

    JOIN dw.dim_store ds
        ON o.store_id = ds.store_id

    LEFT JOIN source_oltp.promotion_products pp
        ON oi.product_id = pp.product_id

    LEFT JOIN dw.dim_promotion dpr
        ON pp.promotion_id = dpr.promotion_id
       AND o.order_date BETWEEN dpr.start_date AND dpr.end_date

    WHERE o.updated_at > v_hwm

    ON CONFLICT (order_id, order_line_number) DO NOTHING;

    RAISE NOTICE 'Fact load complete.';
END $$;


/* Verify fact load */
SELECT COUNT(*) AS fact_sales_rows
FROM dw.fact_sales;


/* Verify all warehouse row counts */
SELECT 'dim_date' AS table_name, COUNT(*) AS row_count FROM dw.dim_date
UNION ALL
SELECT 'dim_customer', COUNT(*) FROM dw.dim_customer
UNION ALL
SELECT 'dim_product', COUNT(*) FROM dw.dim_product
UNION ALL
SELECT 'dim_store', COUNT(*) FROM dw.dim_store
UNION ALL
SELECT 'dim_promotion', COUNT(*) FROM dw.dim_promotion
UNION ALL
SELECT 'fact_sales', COUNT(*) FROM dw.fact_sales;


/* ============================================================================
   DELIVERABLE 4: ANALYTICAL QUERIES
   ----------------------------------------------------------------------------
   WHAT WE WANT TO ACHIEVE:
   Prove that the warehouse supports simpler and faster analytics.

   REQUIRED ANALYTICAL QUERIES:
   1. Monthly sales by region/category
   2. Year-over-year store growth
   3. Customer cohort retention
   4. Running totals and moving averages
   5. Pareto ABC product classification
   ============================================================================ */


/* -------------------------------
   4.1 Monthly sales by region, store, category, and product

   This replaces the old OLTP query.
   It joins fact_sales to only three dimensions:
   dim_date, dim_store, dim_product.
   ------------------------------- */

SELECT
    ds.region_name,
    ds.store_name,
    dp.category_name,
    dp.product_name,
    dd.year_month AS sales_month,
    COUNT(DISTINCT fs.order_id) AS order_count,
    SUM(fs.quantity) AS units_sold,
    SUM(fs.gross_revenue) AS gross_revenue,
    SUM(fs.discount_amount) AS total_discounts,
    SUM(fs.net_revenue) AS net_revenue
FROM dw.fact_sales fs
JOIN dw.dim_date dd
    ON fs.date_key = dd.date_key
JOIN dw.dim_store ds
    ON fs.store_key = ds.store_key
JOIN dw.dim_product dp
    ON fs.product_key = dp.product_key
WHERE dd.year_number = 2025
GROUP BY
    ds.region_name,
    ds.store_name,
    dp.category_name,
    dp.product_name,
    dd.year_month
ORDER BY
    ds.region_name,
    ds.store_name,
    dd.year_month;


/* -------------------------------
   4.2 Year-over-year revenue growth by store

   Compares 2025 monthly revenue against the same month in 2024.
   ------------------------------- */

WITH monthly_revenue AS (
    SELECT
        ds.store_name,
        ds.region_name,
        dd.year_number,
        dd.month_number,
        SUM(fs.net_revenue) AS revenue
    FROM dw.fact_sales fs
    JOIN dw.dim_date dd
        ON fs.date_key = dd.date_key
    JOIN dw.dim_store ds
        ON fs.store_key = ds.store_key
    WHERE dd.year_number IN (2024, 2025)
    GROUP BY
        ds.store_name,
        ds.region_name,
        dd.year_number,
        dd.month_number
)
SELECT
    cy.store_name,
    cy.region_name,
    cy.month_number,
    cy.revenue AS current_year_revenue,
    py.revenue AS previous_year_revenue,
    ROUND(
        (cy.revenue - COALESCE(py.revenue, 0))
        / NULLIF(py.revenue, 0) * 100,
        2
    ) AS yoy_growth_pct
FROM monthly_revenue cy
LEFT JOIN monthly_revenue py
    ON cy.store_name = py.store_name
   AND cy.month_number = py.month_number
   AND py.year_number = cy.year_number - 1
WHERE cy.year_number = 2025
ORDER BY
    cy.region_name,
    cy.store_name,
    cy.month_number;


/* -------------------------------
   4.3 Customer cohort retention

   Groups customers by registration month and checks later activity.
   ------------------------------- */

WITH customer_cohorts AS (
    SELECT
        dc.customer_key,
        DATE_TRUNC('month', dc.registration_date)::DATE AS cohort_month
    FROM dw.dim_customer dc
    WHERE dc.is_current = TRUE
),
active_by_month AS (
    SELECT DISTINCT
        fs.customer_key,
        DATE_TRUNC('month', dd.full_date)::DATE AS activity_month
    FROM dw.fact_sales fs
    JOIN dw.dim_date dd
        ON fs.date_key = dd.date_key
),
cohort_data AS (
    SELECT
        cc.cohort_month,
        (
            (EXTRACT(YEAR FROM ab.activity_month) * 12 + EXTRACT(MONTH FROM ab.activity_month))
            -
            (EXTRACT(YEAR FROM cc.cohort_month) * 12 + EXTRACT(MONTH FROM cc.cohort_month))
        )::INT AS period_number,
        COUNT(DISTINCT cc.customer_key) AS active_customers
    FROM customer_cohorts cc
    JOIN active_by_month ab
        ON cc.customer_key = ab.customer_key
    GROUP BY
        cc.cohort_month,
        period_number
)
SELECT
    cohort_month,
    period_number,
    active_customers,
    ROUND(
        active_customers * 100.0
        / FIRST_VALUE(active_customers) OVER (
            PARTITION BY cohort_month
            ORDER BY period_number
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ),
        1
    ) AS retention_pct
FROM cohort_data
WHERE period_number BETWEEN 0 AND 12
ORDER BY
    cohort_month,
    period_number;


/* -------------------------------
   4.4 Running totals and moving averages

   Shows daily revenue, cumulative YTD revenue, 7-day average,
   and 30-day average.
   ------------------------------- */

SELECT
    dd.full_date,
    dd.day_name,
    SUM(fs.net_revenue) AS daily_revenue,

    SUM(SUM(fs.net_revenue)) OVER (
        PARTITION BY dd.year_number
        ORDER BY dd.full_date
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS cumulative_ytd,

    ROUND(
        AVG(SUM(fs.net_revenue)) OVER (
            ORDER BY dd.full_date
            ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
        ),
        2
    ) AS rolling_7day_avg,

    ROUND(
        AVG(SUM(fs.net_revenue)) OVER (
            ORDER BY dd.full_date
            ROWS BETWEEN 29 PRECEDING AND CURRENT ROW
        ),
        2
    ) AS rolling_30day_avg

FROM dw.fact_sales fs
JOIN dw.dim_date dd
    ON fs.date_key = dd.date_key
WHERE dd.year_number = 2025
GROUP BY
    dd.full_date,
    dd.day_name,
    dd.year_number
ORDER BY
    dd.full_date;


/* -------------------------------
   4.5 Pareto ABC product classification

   Business question:
   Which products generate most of the revenue?

   ABC logic:
   A = products contributing to top 80% of revenue
   B = next 15%
   C = remaining 5%
   ------------------------------- */

WITH product_revenue AS (
    SELECT
        dp.product_name,
        dp.category_name,
        SUM(fs.net_revenue) AS total_revenue
    FROM dw.fact_sales fs
    JOIN dw.dim_product dp
        ON fs.product_key = dp.product_key
    JOIN dw.dim_date dd
        ON fs.date_key = dd.date_key
    WHERE dd.year_number = 2025
      AND dp.is_current = TRUE
    GROUP BY
        dp.product_name,
        dp.category_name
),
ranked AS (
    SELECT
        product_name,
        category_name,
        total_revenue,
        SUM(total_revenue) OVER (
            ORDER BY total_revenue DESC
        ) AS cumulative_revenue,
        SUM(total_revenue) OVER () AS grand_total,
        ROW_NUMBER() OVER (
            ORDER BY total_revenue DESC
        ) AS product_rank,
        COUNT(*) OVER () AS total_products
    FROM product_revenue
)
SELECT
    product_rank,
    product_name,
    category_name,
    ROUND(total_revenue, 2) AS revenue,
    ROUND(cumulative_revenue / grand_total * 100, 1) AS cumulative_pct,
    CASE
        WHEN cumulative_revenue / grand_total <= 0.80 THEN 'A - Top 80%'
        WHEN cumulative_revenue / grand_total <= 0.95 THEN 'B - Next 15%'
        ELSE 'C - Bottom 5%'
    END AS abc_class,
    ROUND(product_rank * 100.0 / total_products, 1) AS product_percentile
FROM ranked
ORDER BY product_rank
LIMIT 100;


/* ============================================================================
   DELIVERABLE 5: PERFORMANCE OPTIMIZATION
   ----------------------------------------------------------------------------
   WHAT WE WANT TO ACHIEVE:
   Improve analytical query performance using:
   1. EXPLAIN ANALYZE
   2. Statistics
   3. Indexes
   4. Materialized view
   5. Partitioning strategy
   ============================================================================ */


/* -------------------------------
   5.1 Baseline warehouse query plan

   EXPLAIN ANALYZE shows how PostgreSQL executes the query.
   ------------------------------- */

EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT
    ds.region_name,
    SUM(fs.net_revenue) AS revenue
FROM dw.fact_sales fs
JOIN dw.dim_store ds
    ON fs.store_key = ds.store_key
JOIN dw.dim_date dd
    ON fs.date_key = dd.date_key
WHERE dd.year_number = 2025
GROUP BY ds.region_name;


/* -------------------------------
   5.2 Update PostgreSQL statistics

   ANALYZE helps the query planner choose better plans.
   ------------------------------- */

ANALYZE dw.fact_sales;
ANALYZE dw.dim_date;
ANALYZE dw.dim_store;
ANALYZE dw.dim_product;
ANALYZE dw.dim_customer;


/* -------------------------------
   5.3 Covering index

   This supports common dashboard queries filtering by date/store
   and reading revenue, quantity, margin.
   ------------------------------- */

CREATE INDEX IF NOT EXISTS idx_fact_date_store_covering
    ON dw.fact_sales(date_key, store_key)
    INCLUDE (net_revenue, quantity, gross_margin);


/* Re-check query plan after statistics/indexes */
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT
    ds.region_name,
    SUM(fs.net_revenue) AS revenue
FROM dw.fact_sales fs
JOIN dw.dim_store ds
    ON fs.store_key = ds.store_key
JOIN dw.dim_date dd
    ON fs.date_key = dd.date_key
WHERE dd.year_number = 2025
GROUP BY ds.region_name;


/* -------------------------------
   5.4 Materialized view

   Purpose:
   Pre-aggregate daily store category sales for BI dashboards.

   Benefit:
   Dashboard queries can scan the smaller materialized view instead of
   recalculating from fact_sales every time.
   ------------------------------- */

DROP MATERIALIZED VIEW IF EXISTS dw.mv_daily_store_category_sales;

CREATE MATERIALIZED VIEW dw.mv_daily_store_category_sales AS
SELECT
    fs.date_key,
    dd.year_month,
    dd.year_number,
    dd.month_number,
    dd.fiscal_year,
    dd.fiscal_quarter,
    ds.store_key,
    ds.store_name,
    ds.region_name,
    ds.district_name,
    dp.category_name,
    COUNT(*) AS line_item_count,
    COUNT(DISTINCT fs.order_id) AS order_count,
    SUM(fs.quantity) AS total_units,
    SUM(fs.gross_revenue) AS gross_revenue,
    SUM(fs.net_revenue) AS net_revenue,
    SUM(fs.gross_margin) AS gross_margin,
    SUM(fs.discount_amount) AS total_discounts
FROM dw.fact_sales fs
JOIN dw.dim_date dd
    ON fs.date_key = dd.date_key
JOIN dw.dim_store ds
    ON fs.store_key = ds.store_key
JOIN dw.dim_product dp
    ON fs.product_key = dp.product_key
GROUP BY
    fs.date_key,
    dd.year_month,
    dd.year_number,
    dd.month_number,
    dd.fiscal_year,
    dd.fiscal_quarter,
    ds.store_key,
    ds.store_name,
    ds.region_name,
    ds.district_name,
    dp.category_name;


/* Unique index enables concurrent refresh */
CREATE UNIQUE INDEX idx_mv_daily_sales
    ON dw.mv_daily_store_category_sales(date_key, store_key, category_name);


/* Query the materialized view */
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    region_name,
    SUM(net_revenue) AS revenue
FROM dw.mv_daily_store_category_sales
WHERE year_number = 2025
GROUP BY region_name;


/* -------------------------------
   5.5 Partitioning strategy

   Purpose:
   Create a partitioned copy of fact_sales by date_key/year.

   Benefit:
   Queries filtered by year can scan only the relevant year partition.
   ------------------------------- */

DROP TABLE IF EXISTS dw.fact_sales_partitioned CASCADE;

CREATE TABLE dw.fact_sales_partitioned (
    LIKE dw.fact_sales INCLUDING ALL
) PARTITION BY RANGE (date_key);


/* Yearly partitions */
CREATE TABLE dw.fact_sales_2023
    PARTITION OF dw.fact_sales_partitioned
    FOR VALUES FROM (20230101) TO (20240101);

CREATE TABLE dw.fact_sales_2024
    PARTITION OF dw.fact_sales_partitioned
    FOR VALUES FROM (20240101) TO (20250101);

CREATE TABLE dw.fact_sales_2025
    PARTITION OF dw.fact_sales_partitioned
    FOR VALUES FROM (20250101) TO (20260101);

CREATE TABLE dw.fact_sales_default
    PARTITION OF dw.fact_sales_partitioned
    DEFAULT;


/* Copy existing fact data into partitioned table */
INSERT INTO dw.fact_sales_partitioned
SELECT *
FROM dw.fact_sales
ON CONFLICT DO NOTHING;


/* Verify partition pruning */
EXPLAIN
SELECT COUNT(*)
FROM dw.fact_sales_partitioned
WHERE date_key BETWEEN 20250101 AND 20251231;


/* ============================================================================
   DELIVERABLE 6: FINAL VALIDATION CHECKS
   ----------------------------------------------------------------------------
   WHAT WE WANT TO ACHIEVE:
   Prove that all required warehouse pieces exist and are working.

   CHECKS:
   1. Row counts
   2. Fact table foreign keys
   3. SCD current row uniqueness
   4. Fact table grain uniqueness
   ============================================================================ */


/* 6.1 Final row counts */
SELECT 'dim_date' AS table_name, COUNT(*) AS row_count FROM dw.dim_date
UNION ALL
SELECT 'dim_customer', COUNT(*) FROM dw.dim_customer
UNION ALL
SELECT 'dim_product', COUNT(*) FROM dw.dim_product
UNION ALL
SELECT 'dim_store', COUNT(*) FROM dw.dim_store
UNION ALL
SELECT 'dim_promotion', COUNT(*) FROM dw.dim_promotion
UNION ALL
SELECT 'fact_sales', COUNT(*) FROM dw.fact_sales
UNION ALL
SELECT 'mv_daily_store_category_sales', COUNT(*) FROM dw.mv_daily_store_category_sales
UNION ALL
SELECT 'fact_sales_partitioned', COUNT(*) FROM dw.fact_sales_partitioned;


/* 6.2 Check missing dimension keys from fact_sales.
   All results should be 0. */

SELECT COUNT(*) AS missing_date_keys
FROM dw.fact_sales fs
LEFT JOIN dw.dim_date dd
    ON fs.date_key = dd.date_key
WHERE dd.date_key IS NULL;

SELECT COUNT(*) AS missing_customer_keys
FROM dw.fact_sales fs
LEFT JOIN dw.dim_customer dc
    ON fs.customer_key = dc.customer_key
WHERE dc.customer_key IS NULL;

SELECT COUNT(*) AS missing_product_keys
FROM dw.fact_sales fs
LEFT JOIN dw.dim_product dp
    ON fs.product_key = dp.product_key
WHERE dp.product_key IS NULL;

SELECT COUNT(*) AS missing_store_keys
FROM dw.fact_sales fs
LEFT JOIN dw.dim_store ds
    ON fs.store_key = ds.store_key
WHERE ds.store_key IS NULL;

SELECT COUNT(*) AS missing_promotion_keys
FROM dw.fact_sales fs
LEFT JOIN dw.dim_promotion dpr
    ON fs.promotion_key = dpr.promotion_key
WHERE dpr.promotion_key IS NULL;


/* 6.3 Check SCD Type 2 current row uniqueness.
   These should return 0 rows. */

SELECT
    customer_id,
    COUNT(*) AS current_count
FROM dw.dim_customer
WHERE is_current = TRUE
GROUP BY customer_id
HAVING COUNT(*) > 1;

SELECT
    product_id,
    COUNT(*) AS current_count
FROM dw.dim_product
WHERE is_current = TRUE
GROUP BY product_id
HAVING COUNT(*) > 1;


/* 6.4 Check fact table grain.
   The grain is one row per order line item.
   This should return 0 rows. */

SELECT
    order_id,
    order_line_number,
    COUNT(*) AS row_count
FROM dw.fact_sales
GROUP BY
    order_id,
    order_line_number
HAVING COUNT(*) > 1;


/* ============================================================================
   END OF SCRIPT
   ============================================================================ */