-- ============================================================================
-- setup_snowflake_raw_data.sql
--
-- Stands in for the Airbyte ingestion layer. Run this ONCE in a Snowsight
-- worksheet (role ACCOUNTADMIN) to build the infrastructure and land the raw
-- tables that dbt reads as sources. Everything downstream of RAW is dbt's job.
--
-- Safe to re-run: tables are CREATE OR REPLACE, so each run resets RAW to a
-- known state. That also means it DROPS existing rows -- never point this at a
-- schema holding real data.
--
-- Data volume: ~365 calendar days, 40 customers, 30 products, ~2,005 orders and
-- ~4,000 order lines. Dimensions are written out literally so they stay
-- readable and reviewable; the high-volume fact tables are generated, which
-- guarantees referential integrity by construction rather than by proofreading.
--
-- Section 6 then plants a catalogued set of data-quality defects on top, so the
-- dbt test suite has real problems to catch. Comment that section out for a
-- clean warehouse.
--
-- ID ranges, kept disjoint so every row's origin is obvious at a glance:
--   orders      5001-5005 fixtures | 6001-8000 generated | 90001+ defects
--   orderitems  1-7      fixtures | 101-4100  generated | 90001+ defects
--   customers   1001-1040 real    | 9001-9006 defects
--   products    101-130   real    | 901-904   defects
-- ============================================================================


-- ============================================================================
-- 1. ENVIRONMENT & INFRASTRUCTURE SETUP
-- ============================================================================

-- XSMALL is plenty for this data volume. AUTO_SUSPEND=60 parks the warehouse
-- after a minute idle so a forgotten session doesn't burn credits.
CREATE WAREHOUSE IF NOT EXISTS DBT_WH
    WITH WAREHOUSE_SIZE = 'XSMALL'
    AUTO_SUSPEND = 60
    AUTO_RESUME = TRUE;

CREATE DATABASE IF NOT EXISTS RETAIL_DB;

-- Two schemas, deliberately separated:
--   RAW -- landing zone owned by ingestion. dbt only ever reads from here.
--   DEV -- dbt's build target, matching SNOWFLAKE_SCHEMA in .env. dbt owns it.
CREATE SCHEMA IF NOT EXISTS RETAIL_DB.RAW;
CREATE SCHEMA IF NOT EXISTS RETAIL_DB.DEV;

-- Set session context so the unqualified statements below resolve correctly.
USE WAREHOUSE DBT_WH;
USE DATABASE RETAIL_DB;
USE SCHEMA RAW;


-- ============================================================================
-- 2. CREATE RAW TABLES
--
-- Seven tables mirroring the operational source system, in dependency order:
-- parents (stores, suppliers) before children (products, orders, orderitems).
--
-- NOTE: Snowflake accepts PRIMARY KEY / foreign keys but does NOT enforce them
-- -- they are metadata for query planning and lineage tools only. Nothing stops
-- a duplicate or orphan row from landing here. Enforcement is dbt's `unique`,
-- `not_null`, and `relationships` tests, which is precisely why those tests
-- carry real weight in this project rather than being ceremony.
-- ============================================================================

-- Physical and online sales locations. Grain: one row per store.
CREATE OR REPLACE TABLE RETAIL_DB.RAW.STORES (
    store_id        INT PRIMARY KEY,
    store_name      VARCHAR(100),
    city            VARCHAR(50),
    country         VARCHAR(50),
    created_at      TIMESTAMP_NTZ
);

-- Vendors supplying the product catalogue. Grain: one row per supplier.
CREATE OR REPLACE TABLE RETAIL_DB.RAW.SUPPLIERS (
    supplier_id     INT PRIMARY KEY,
    supplier_name   VARCHAR(100),
    contact_email   VARCHAR(100),
    country         VARCHAR(50)
);

-- Product catalogue. Grain: one row per product.
-- unit_price is the CURRENT list price and drifts over time; the price actually
-- charged is captured per line in ORDERITEMS. Revenue models must use the
-- ORDERITEMS value, not this one, or historical orders get repriced.
CREATE OR REPLACE TABLE RETAIL_DB.RAW.PRODUCTS (
    product_id      INT PRIMARY KEY,
    product_name    VARCHAR(100),
    category        VARCHAR(50),
    unit_price      NUMBER(10,2),
    supplier_id     INT,             -- -> SUPPLIERS.supplier_id
    created_at      TIMESTAMP_NTZ
);

-- Customer master. Grain: one row per customer.
-- first_name/last_name arrive split and get concatenated in staging.
CREATE OR REPLACE TABLE RETAIL_DB.RAW.CUSTOMERS (
    customer_id     INT PRIMARY KEY,
    first_name      VARCHAR(50),
    last_name       VARCHAR(50),
    email           VARCHAR(100),
    phone           VARCHAR(30),
    signup_date     DATE
);

-- Calendar dimension. Grain: one row per day.
-- Pre-built rather than generated per-model so date attributes stay consistent
-- across every model that joins to it.
CREATE OR REPLACE TABLE RETAIL_DB.RAW.DATES (
    date_key        DATE PRIMARY KEY,
    year            INT,
    quarter         INT,
    month           INT,
    day_of_week     VARCHAR(20),
    is_weekend      BOOLEAN
);

-- Order headers. Grain: one row per order.
-- Financial totals live in ORDERITEMS, not here -- fct_orders aggregates them
-- up to this grain.
CREATE OR REPLACE TABLE RETAIL_DB.RAW.ORDERS (
    order_id        INT PRIMARY KEY,
    customer_id     INT,             -- -> CUSTOMERS.customer_id
    store_id        INT,             -- -> STORES.store_id
    order_date      TIMESTAMP_NTZ,
    status          VARCHAR(30)      -- COMPLETED | SHIPPED | PENDING | CANCELLED
);

-- Order line items. Grain: one row per product per order -- the finest grain in
-- the warehouse and the source of every revenue figure.
--
-- unit_price is the price AT TIME OF SALE (frozen, unlike PRODUCTS.unit_price).
-- discount is a FLAT CURRENCY AMOUNT off the line total, NOT a percentage:
--     net_revenue = (quantity * unit_price) - discount
-- Getting this backwards is the easiest way to produce wrong revenue numbers,
-- so the fixture rows below are annotated with their expected net values.
CREATE OR REPLACE TABLE RETAIL_DB.RAW.ORDERITEMS (
    item_id         INT PRIMARY KEY,
    order_id        INT,             -- -> ORDERS.order_id
    product_id      INT,             -- -> PRODUCTS.product_id
    quantity        INT,
    unit_price      NUMBER(10,2),
    discount        NUMBER(5,2)
);


-- ============================================================================
-- 3. SEED DIMENSION DATA
--
-- Written out literally: small enough to read, and the exact values matter for
-- reasoning about joins and groupings.
-- ============================================================================

-- Stores: seven physical across four countries plus one online channel, so
-- store-level and country-level rollups both have several groups to compare.
INSERT INTO RETAIL_DB.RAW.STORES VALUES
(1, 'Kigali Flagship Store',   'Kigali',   'Rwanda',   '2024-01-01 08:00:00'),
(2, 'Nairobi Express',         'Nairobi',  'Kenya',    '2024-02-15 08:00:00'),
(3, 'Online E-Commerce Shop',  'Cloud',    'Global',   '2024-01-01 00:00:00'),
(4, 'Kampala Central',         'Kampala',  'Uganda',   '2024-03-01 08:00:00'),
(5, 'Dar es Salaam Outlet',    'Dar es Salaam', 'Tanzania', '2024-04-10 08:00:00'),
(6, 'Musanze Branch',          'Musanze',  'Rwanda',   '2024-06-01 08:00:00'),
(7, 'Mombasa Beachfront',      'Mombasa',  'Kenya',    '2024-07-15 08:00:00'),
(8, 'Huye Campus Store',       'Huye',     'Rwanda',   '2024-09-01 08:00:00');

-- Suppliers: eight vendors across three continents. IDs step by 10 to keep them
-- visually distinct from product and customer IDs when scanning query output.
INSERT INTO RETAIL_DB.RAW.SUPPLIERS VALUES
(10, 'TechSupply Global',   'sales@techsupply.com',    'Germany'),
(20, 'AfriFashion Hub',     'info@afrifashion.rw',     'Rwanda'),
(30, 'HomeGoods Inc',       'contact@homegoods.com',   'Kenya'),
(40, 'SportsGear Direct',   'orders@sportsgear.com',   'China'),
(50, 'BeautyLine Cosmetics','hello@beautyline.fr',     'France'),
(60, 'FreshMart Wholesale', 'supply@freshmart.co.ke',  'Kenya'),
(70, 'ToyWorld Imports',    'sales@toyworld.com',      'Vietnam'),
(80, 'OfficePro Supplies',  'b2b@officepro.rw',        'Rwanda');

-- Products: 30 SKUs (IDs 101-130) across 8 categories, spanning $4.50 to
-- $1,250.00. The wide price range keeps revenue aggregations visibly different
-- instead of clustering around one value. Each supplier owns 3-4 products,
-- exercising the many-to-one join in dim_products.
INSERT INTO RETAIL_DB.RAW.PRODUCTS VALUES
-- Electronics (supplier 10)
(101, 'Wireless Bluetooth Earbuds',   'Electronics', 49.99,   10, '2024-01-10 10:00:00'),
(102, '4K Ultra HD Monitor',          'Electronics', 320.00,  10, '2024-01-20 14:00:00'),
(103, 'Mechanical Keyboard RGB',      'Electronics', 89.99,   10, '2024-02-05 10:00:00'),
(104, 'Laptop Pro 15 inch',           'Electronics', 1250.00, 10, '2024-02-20 10:00:00'),
-- Apparel (supplier 20)
(105, 'Handcrafted Cotton Shirt',     'Apparel',     25.50,   20, '2024-01-15 09:15:00'),
(106, 'Kitenge Print Dress',          'Apparel',     45.00,   20, '2024-03-01 09:00:00'),
(107, 'Denim Jacket Classic',         'Apparel',     78.00,   20, '2024-03-15 09:00:00'),
(108, 'Running Socks 3-Pack',         'Apparel',     12.99,   20, '2024-04-01 09:00:00'),
-- Home & Furniture (supplier 30)
(109, 'Ergonomic Office Chair',       'Furniture',   180.00,  30, '2024-01-12 11:30:00'),
(110, 'Stainless Steel Water Bottle', 'Home',        15.00,   30, '2024-02-01 08:45:00'),
(111, 'Ceramic Dinner Set 12pc',      'Home',        65.00,   30, '2024-03-10 08:45:00'),
(112, 'Standing Desk Adjustable',     'Furniture',   420.00,  30, '2024-04-05 08:45:00'),
-- Sports (supplier 40)
(113, 'Yoga Mat Premium',             'Sports',      35.00,   40, '2024-02-10 12:00:00'),
(114, 'Adjustable Dumbbell Set',      'Sports',      210.00,  40, '2024-03-20 12:00:00'),
(115, 'Football Match Grade',         'Sports',      28.50,   40, '2024-04-15 12:00:00'),
(116, 'Cycling Helmet Aero',          'Sports',      95.00,   40, '2024-05-01 12:00:00'),
-- Beauty (supplier 50)
(117, 'Shea Butter Moisturiser',      'Beauty',      18.75,   50, '2024-02-15 13:00:00'),
(118, 'Vitamin C Face Serum',         'Beauty',      42.00,   50, '2024-03-25 13:00:00'),
(119, 'Hair Dryer Ionic',             'Beauty',      68.00,   50, '2024-04-20 13:00:00'),
-- Grocery (supplier 60)
(120, 'Arabica Coffee Beans 1kg',     'Grocery',     22.00,   60, '2024-01-25 07:00:00'),
(121, 'Organic Green Tea 100 bags',   'Grocery',     14.50,   60, '2024-02-25 07:00:00'),
(122, 'Raw Forest Honey 500g',        'Grocery',     19.99,   60, '2024-03-30 07:00:00'),
(123, 'Dark Chocolate Bar 70%',       'Grocery',     4.50,    60, '2024-05-10 07:00:00'),
-- Toys (supplier 70)
(124, 'Wooden Building Blocks',       'Toys',        32.00,   70, '2024-03-05 15:00:00'),
(125, 'Remote Control Car',           'Toys',        55.00,   70, '2024-04-25 15:00:00'),
(126, 'Puzzle 1000 Pieces',           'Toys',        24.00,   70, '2024-05-20 15:00:00'),
-- Office (supplier 80)
(127, 'A4 Notebook 200 pages',        'Office',      6.50,    80, '2024-01-30 16:00:00'),
(128, 'Gel Pen Set 12 colours',       'Office',      9.99,    80, '2024-02-28 16:00:00'),
(129, 'Desk Organiser Bamboo',        'Office',      38.00,   80, '2024-04-30 16:00:00'),
(130, 'Whiteboard 90x60cm',           'Office',      75.00,   80, '2024-06-01 16:00:00');

-- Customers: 40 across four countries (IDs 1001-1040). All signup_date values
-- fall in 2024-2025, strictly before every order date below, so customer-tenure
-- and days-to-first-order calculations return sensible positive values.
INSERT INTO RETAIL_DB.RAW.CUSTOMERS VALUES
(1001, 'Jean',    'Mugisha',   'jean.m@example.rw',      '+250788111222', '2024-01-10'),
(1002, 'Sarah',   'Achieng',   's.achieng@example.ke',   '+254711333444', '2024-01-15'),
(1003, 'David',   'Kamanzi',   'dkamanzi@example.rw',    '+250788555666', '2024-02-01'),
(1004, 'Amina',   'Hassan',    'amina.h@example.ke',     '+254722777888', '2024-02-10'),
(1005, 'Peter',   'Otieno',    'p.otieno@example.ke',    '+254733111222', '2024-02-20'),
(1006, 'Claudine','Uwase',     'c.uwase@example.rw',     '+250788999000', '2024-03-01'),
(1007, 'Moses',   'Wanjala',   'm.wanjala@example.ug',   '+256770111222', '2024-03-12'),
(1008, 'Grace',   'Nakato',    'g.nakato@example.ug',    '+256770333444', '2024-03-22'),
(1009, 'Eric',    'Habimana',  'e.habimana@example.rw',  '+250788222333', '2024-04-02'),
(1010, 'Fatuma',  'Juma',      'f.juma@example.tz',      '+255754111222', '2024-04-14'),
(1011, 'John',    'Mwangi',    'j.mwangi@example.ke',    '+254744555666', '2024-04-25'),
(1012, 'Alice',   'Ingabire',  'a.ingabire@example.rw',  '+250788444555', '2024-05-05'),
(1013, 'Samuel',  'Kiprop',    's.kiprop@example.ke',    '+254755777888', '2024-05-16'),
(1014, 'Diane',   'Mukamana',  'd.mukamana@example.rw',  '+250788666777', '2024-05-28'),
(1015, 'Joseph',  'Ssemakula', 'j.ssema@example.ug',     '+256770555666', '2024-06-07'),
(1016, 'Neema',   'Mwakasege', 'n.mwaka@example.tz',     '+255754333444', '2024-06-18'),
(1017, 'Patrick', 'Nsengimana','p.nseng@example.rw',     '+250788888999', '2024-06-29'),
(1018, 'Mary',    'Wambui',    'm.wambui@example.ke',    '+254766111222', '2024-07-09'),
(1019, 'Kevin',   'Byaruhanga','k.byaru@example.ug',     '+256770777888', '2024-07-20'),
(1020, 'Josiane', 'Umutoni',   'j.umutoni@example.rw',   '+250788000111', '2024-07-31'),
(1021, 'Brian',   'Omondi',    'b.omondi@example.ke',    '+254777333444', '2024-08-11'),
(1022, 'Esther',  'Nyirahabi', 'e.nyira@example.rw',     '+250789111222', '2024-08-22'),
(1023, 'Daniel',  'Mtenga',    'd.mtenga@example.tz',    '+255754555666', '2024-09-02'),
(1024, 'Christine','Akello',   'c.akello@example.ug',    '+256770999000', '2024-09-13'),
(1025, 'Emmanuel','Rutayisire','e.rutay@example.rw',     '+250789333444', '2024-09-24'),
(1026, 'Lucy',    'Chebet',    'l.chebet@example.ke',    '+254788111222', '2024-10-05'),
(1027, 'Frank',   'Niyonzima', 'f.niyon@example.rw',     '+250789555666', '2024-10-16'),
(1028, 'Rehema',  'Salim',     'r.salim@example.tz',     '+255754777888', '2024-10-27'),
(1029, 'Andrew',  'Kagwe',     'a.kagwe@example.ke',     '+254799333444', '2024-11-07'),
(1030, 'Solange', 'Mukeshimana','s.mukesh@example.rw',   '+250789777888', '2024-11-18'),
(1031, 'Robert',  'Tumusiime', 'r.tumus@example.ug',     '+256771111222', '2024-11-29'),
(1032, 'Janet',   'Kilonzo',   'j.kilonzo@example.ke',   '+254700111222', '2024-12-10'),
(1033, 'Olivier', 'Bizimana',  'o.bizim@example.rw',     '+250789999000', '2024-12-21'),
(1034, 'Zawadi',  'Mrema',     'z.mrema@example.tz',     '+255755111222', '2025-01-05'),
(1035, 'Stephen', 'Ochieng',   's.ochieng@example.ke',   '+254701333444', '2025-01-16'),
(1036, 'Yvonne',  'Kayitesi',  'y.kayitesi@example.rw',  '+250780111222', '2025-01-27'),
(1037, 'Martin',  'Opio',      'm.opio@example.ug',      '+256771333444', '2025-02-07'),
(1038, 'Beatrice','Nyandwi',   'b.nyandwi@example.rw',   '+250780333444', '2025-02-18'),
(1039, 'Charles', 'Mutiso',    'c.mutiso@example.ke',    '+254702555666', '2025-03-01'),
(1040, 'Angel',   'Uwimana',   'a.uwimana@example.rw',   '+250780555666', '2025-03-12');

-- Dates: full 2026 calendar (365 rows), generated rather than typed so the
-- weekday and weekend flags are computed by Snowflake and cannot drift from the
-- real calendar. GENERATOR emits N empty rows; ROW_NUMBER turns them into a
-- stable 1..365 counter that DATEADD walks forward from Jan 1.
--
-- day_of_week is mapped from DAYNAME rather than DAYOFWEEK because DAYOFWEEK's
-- numbering shifts with the WEEK_START session parameter, whereas DAYNAME's
-- three-letter output is stable regardless of session settings.
INSERT INTO RETAIL_DB.RAW.DATES
SELECT
    d                                        AS date_key,
    YEAR(d)                                  AS year,
    QUARTER(d)                               AS quarter,
    MONTH(d)                                 AS month,
    CASE DAYNAME(d)
        WHEN 'Mon' THEN 'Monday'
        WHEN 'Tue' THEN 'Tuesday'
        WHEN 'Wed' THEN 'Wednesday'
        WHEN 'Thu' THEN 'Thursday'
        WHEN 'Fri' THEN 'Friday'
        WHEN 'Sat' THEN 'Saturday'
        WHEN 'Sun' THEN 'Sunday'
    END                                      AS day_of_week,
    DAYNAME(d) IN ('Sat', 'Sun')             AS is_weekend
FROM (
    SELECT DATEADD(day, ROW_NUMBER() OVER (ORDER BY SEQ4()) - 1, '2026-01-01'::DATE) AS d
    FROM TABLE(GENERATOR(ROWCOUNT => 365))
);


-- ============================================================================
-- 4. SEED FACT DATA -- FIXTURES
--
-- Five hand-written orders with known, hand-checkable totals. Keep these: when
-- a revenue model looks wrong, these are the rows you can verify with a
-- calculator instead of re-deriving 4,000 generated lines.
-- ============================================================================

-- All four statuses represented. Customer 1001 orders twice (5001, 5004), which
-- is what makes repeat-customer metrics in dim_customers non-trivial. Order 5005
-- is CANCELLED but still HAS line items below -- revenue models must exclude it,
-- and it is the row that catches a missing status filter.
INSERT INTO RETAIL_DB.RAW.ORDERS VALUES
(5001, 1001, 1, '2026-08-01 10:15:00', 'COMPLETED'),
(5002, 1002, 3, '2026-08-01 14:30:00', 'COMPLETED'),
(5003, 1003, 2, '2026-08-03 09:00:00', 'SHIPPED'),
(5004, 1001, 3, '2026-08-04 16:45:00', 'PENDING'),
(5005, 1004, 1, '2026-08-05 11:20:00', 'CANCELLED');

-- Orders 5001 and 5003 carry two lines each, so aggregation to order grain is a
-- real fan-in rather than a pass-through.
-- Net = (quantity * unit_price) - discount:
INSERT INTO RETAIL_DB.RAW.ORDERITEMS VALUES
(1, 5001, 101, 2, 49.99,  5.00),  -- 2 Earbuds:      99.98 -  5.00 =  94.98
(2, 5001, 110, 1, 15.00,  0.00),  -- 1 Water Bottle: 15.00 -  0.00 =  15.00
(3, 5002, 102, 1, 320.00, 20.00), -- 1 Monitor:     320.00 - 20.00 = 300.00
(4, 5003, 109, 1, 180.00, 0.00),  -- 1 Chair:       180.00 -  0.00 = 180.00
(5, 5003, 105, 3, 25.50,  2.50),  -- 3 Shirts:       76.50 -  2.50 =  74.00
(6, 5004, 101, 1, 49.99,  0.00),  -- 1 Earbuds:      49.99 -  0.00 =  49.99
(7, 5005, 110, 2, 15.00,  0.00);  -- CANCELLED order -- must NOT count as revenue

-- Expected fixture totals at order grain:
--   5001 COMPLETED = 109.98   5002 COMPLETED = 300.00
--   5003 SHIPPED   = 254.00   5004 PENDING   =  49.99
--   5005 CANCELLED =  30.00 (excluded from revenue)
-- Recognised fixture revenue (COMPLETED + SHIPPED) = 663.98


-- ============================================================================
-- 5. SEED FACT DATA -- BULK VOLUME
--
-- 2,000 generated orders (IDs 6000+) spread across all of 2026, plus their line
-- items. Generated rather than typed for two reasons: volume, and referential
-- integrity -- every foreign key here is produced by MOD() into a known ID
-- range, or by joining the parent table directly, so orphan rows are impossible
-- by construction.
--
-- Each column is derived from HASH(n, '<salt>') rather than from MOD(n, k)
-- directly. This matters: plain MOD banding correlates the columns whenever the
-- moduli share a factor -- deriving status from MOD(n,10) and product from
-- MOD(n,30) makes status a partial predictor of price, which showed up as
-- cancelled orders carrying 2x the revenue of shipped ones and as entire
-- statuses that could never receive a discount. Salting the hash per column
-- makes the attributes independent. HASH is deterministic (unlike RANDOM), so
-- re-running the script reproduces the same data and model outputs stay
-- comparable between runs.
-- ============================================================================

-- Orders. Status mix is roughly 60% COMPLETED / 20% SHIPPED / 10% PENDING /
-- 10% CANCELLED, so the cancelled-order exclusion carries meaningful weight in
-- totals rather than rounding to nothing.
INSERT INTO RETAIL_DB.RAW.ORDERS
SELECT
    6000 + n                                            AS order_id,
    1001 + MOD(ABS(HASH(n, 'customer')), 40)            AS customer_id,  -- 1001-1040
    1 + MOD(ABS(HASH(n, 'store')), 8)                   AS store_id,     -- 1-8
    DATEADD(
        second, MOD(ABS(HASH(n, 'time')), 86400),
        DATEADD(day, MOD(ABS(HASH(n, 'date')), 365), '2026-01-01'::TIMESTAMP_NTZ)
    )                                                   AS order_date,   -- across 2026
    CASE MOD(ABS(HASH(n, 'status')), 10)
        WHEN 0 THEN 'CANCELLED'
        WHEN 1 THEN 'PENDING'
        WHEN 2 THEN 'SHIPPED'
        WHEN 3 THEN 'SHIPPED'
        ELSE 'COMPLETED'
    END                                                 AS status
FROM (
    SELECT ROW_NUMBER() OVER (ORDER BY SEQ4()) AS n
    FROM TABLE(GENERATOR(ROWCOUNT => 2000))
);

-- Order items: 1-3 lines per order via a non-equi join against a 3-row line
-- template. unit_price is taken from the PRODUCTS join, so line prices always
-- match a real catalogue price. Roughly 1 line in 5 carries a 10% discount,
-- leaving the majority at zero -- discount logic needs both branches exercised,
-- and uniformly discounted data would hide a broken subtraction.
--
-- Line-level attributes hash on (n, ln) so the second line of an order is
-- independent of the first, rather than a fixed offset from it.
INSERT INTO RETAIL_DB.RAW.ORDERITEMS
WITH bulk_orders AS (
    SELECT order_id, ROW_NUMBER() OVER (ORDER BY order_id) AS n
    FROM RETAIL_DB.RAW.ORDERS
    WHERE order_id >= 6000
),
line_template AS (
    SELECT 1 AS ln UNION ALL SELECT 2 UNION ALL SELECT 3
),
order_lines AS (
    SELECT
        o.order_id,
        o.n,
        l.ln,
        101 + MOD(ABS(HASH(o.n, l.ln, 'product')), 30) AS product_id,  -- 101-130
        1 + MOD(ABS(HASH(o.n, l.ln, 'quantity')), 5)   AS quantity      -- 1-5
    FROM bulk_orders o
    JOIN line_template l
      ON l.ln <= 1 + MOD(ABS(HASH(o.n, 'linecount')), 3)                -- 1, 2 or 3 lines
)
SELECT
    100 + ROW_NUMBER() OVER (ORDER BY ol.order_id, ol.ln)  AS item_id,  -- 101+, clear of fixtures
    ol.order_id,
    ol.product_id,
    ol.quantity,
    p.unit_price,
    CASE WHEN MOD(ABS(HASH(ol.n, ol.ln, 'discount')), 5) = 0
         THEN ROUND(p.unit_price * 0.10, 2)
         ELSE 0.00
    END                                                    AS discount
FROM order_lines ol
JOIN RETAIL_DB.RAW.PRODUCTS p ON p.product_id = ol.product_id;


-- ============================================================================
-- 6. SEED DELIBERATE DATA-QUALITY DEFECTS
--
-- Real ingestion is messy: CDC re-loads that double-write a key, optional
-- columns that arrive empty, referential drift when a parent delete lands
-- before its children, and free-text status fields typed by humans. This
-- section plants a catalogued set of those defects so the dbt test suite has
-- genuine problems to catch -- a suite that only ever runs green against clean
-- data proves nothing about the pipeline.
--
-- Every defect row sits in a reserved ID range (see header) so it can be found,
-- counted, or deleted without touching the good data. To load a clean
-- warehouse, comment out this entire section and re-run; nothing depends on
-- these rows existing.
--
-- HOW TO USE THESE IN dbt
--   Source-level tests (on RAW) should be `severity: warn` -- they report the
--   defects without failing the build, because RAW is expected to be dirty.
--   Model-level tests on your staging models should be `severity: error` and
--   will pass only once staging actually filters or repairs each defect below.
--   That split is the point: it proves staging is doing work, rather than
--   asserting the source was clean all along.
--
--   Section 7d lists every planted defect alongside the test that catches it.
-- ============================================================================

-- CUSTOMERS: PK collision, missing required fields, unnormalised text.
INSERT INTO RETAIL_DB.RAW.CUSTOMERS VALUES
-- Same customer_id written twice with differing detail -- an un-deduplicated
-- CDC re-load. Staging must pick a winner (latest signup_date wins, typically).
(9001, 'Ghost',    'Record',  'ghost.v1@example.rw',  '+250788000001', '2025-04-01'),
(9001, 'Ghost',    'Record',  'ghost.v2@example.rw',  '+250788000001', '2025-04-02'),
(9002, 'Nameless', 'Contact',  NULL,                  '+250788000002', '2025-04-03'), -- no email
(9003, 'Halfa',     NULL,      'halfa@example.rw',    '+250788000003', '2025-04-04'), -- no surname
(9006, 'Undated',  'Signup',  'undated@example.rw',   '+250788000006', NULL),         -- no signup date
(9004, 'Bad',      'Email',   'not-an-email',         '+250788000004', '2025-04-05'), -- fails format check
(9005, 'Messy',    'Casing',  '  MESSY.CASING@EXAMPLE.RW  ', '+250788000005', '2025-04-06'); -- needs TRIM+LOWER

-- PRODUCTS: invalid prices, missing category, phantom supplier.
INSERT INTO RETAIL_DB.RAW.PRODUCTS VALUES
(901, 'Negative Price Widget', 'Electronics', -15.00,  10, '2025-01-01 00:00:00'), -- price < 0
(902, 'Free Sample Item',      'Home',          0.00,  30, '2025-01-02 00:00:00'), -- price = 0
(903, 'Uncategorised Item',     NULL,          29.99,  20, '2025-01-03 00:00:00'), -- no category
(904, 'Phantom Supplier Item', 'Toys',         45.00, 999, '2025-01-04 00:00:00'); -- supplier 999 absent

-- ORDERS: broken references, status drift, impossible dates.
INSERT INTO RETAIL_DB.RAW.ORDERS VALUES
(90001, 9999, 1,     '2026-05-10 10:00:00', 'COMPLETED'), -- customer 9999 absent
(90002, 1005, 99,    '2026-05-11 10:00:00', 'COMPLETED'), -- store 99 absent
(90003, 1006, 2,     '2026-05-12 10:00:00', 'compleTED'), -- casing drift on status
(90004, 1007, 3,     '2026-05-13 10:00:00', 'UNKNOWN'),   -- not an accepted value
(90005, 1008, 4,     '2026-05-14 10:00:00', NULL),        -- missing status
(90006, NULL, 5,     '2026-05-15 10:00:00', 'COMPLETED'), -- missing customer
(90007, 1009, 6,     '2027-03-15 10:00:00', 'COMPLETED'), -- date outside the DATES calendar
(90008, 1040, 7,     '2024-01-01 10:00:00', 'COMPLETED'); -- predates customer 1040 signup (2025-03-12)

-- ORDERITEMS: orphans, invalid quantities and prices, over-discounting.
INSERT INTO RETAIL_DB.RAW.ORDERITEMS VALUES
(90001, 79999, 101,   1,   49.99,  0.00),  -- order 79999 absent
(90002, 90003, 999,   1,   49.99,  0.00),  -- product 999 absent
(90003, 90003, 101,  -2,   49.99,  0.00),  -- negative quantity
(90004, 90004, 102,   0,  320.00,  0.00),  -- zero quantity
(90005, 90004, 103, NULL,  89.99,  0.00),  -- missing quantity
(90006, 90005, 104,   1,  -99.00,  0.00),  -- negative price
(90007, 90005, 110,   1,   15.00, 99.99),  -- discount exceeds line total -> net -84.99
(90008, 90006, NULL,  1,   25.50,  0.00),  -- missing product reference
(90009, 90006, 105,   2,   25.50,  0.00),  -- duplicate item_id (1 of 2)
(90009, 90006, 105,   2,   25.50,  0.00),  -- duplicate item_id (2 of 2)
(90010, 90007, 106,   1,   45.00,  0.00);  -- belongs to the out-of-calendar order


-- ============================================================================
-- 7. VERIFICATION
--
-- Run these after loading. The expected values below ASSUME section 6 ran; if
-- you commented it out, every planted count becomes 0 and every integrity check
-- returns clean.
-- ============================================================================

-- 7a. Row counts. Dimension counts are fixed; ORDERITEMS varies slightly with
-- the hash-driven 1-3 lines per order, so it is reported as approximate.
SELECT 'STORES'     AS tbl, COUNT(*) AS row_count, '8'          AS expected FROM RETAIL_DB.RAW.STORES
UNION ALL
SELECT 'SUPPLIERS',  COUNT(*), '8'                  FROM RETAIL_DB.RAW.SUPPLIERS
UNION ALL
SELECT 'PRODUCTS',   COUNT(*), '34 (30 + 4 bad)'    FROM RETAIL_DB.RAW.PRODUCTS
UNION ALL
SELECT 'CUSTOMERS',  COUNT(*), '47 (40 + 7 bad)'    FROM RETAIL_DB.RAW.CUSTOMERS
UNION ALL
SELECT 'DATES',      COUNT(*), '365'                FROM RETAIL_DB.RAW.DATES
UNION ALL
SELECT 'ORDERS',     COUNT(*), '2013 (2005 + 8 bad)' FROM RETAIL_DB.RAW.ORDERS
UNION ALL
SELECT 'ORDERITEMS', COUNT(*), '~4000 (+11 bad)'    FROM RETAIL_DB.RAW.ORDERITEMS
ORDER BY tbl;

-- 7b. Referential integrity. Snowflake does not enforce the foreign keys
-- declared above, so check them explicitly. Counts should match `planted`
-- exactly -- a HIGHER number means the generated data broke, which is a real
-- bug rather than a planted one.
SELECT 'orderitems -> orders'   AS check_name, COUNT(*) AS orphans, 1 AS planted
FROM RETAIL_DB.RAW.ORDERITEMS oi
LEFT JOIN RETAIL_DB.RAW.ORDERS o ON o.order_id = oi.order_id
WHERE o.order_id IS NULL
UNION ALL
SELECT 'orderitems -> products', COUNT(*), 2   -- product 999, plus one NULL product_id
FROM RETAIL_DB.RAW.ORDERITEMS oi
LEFT JOIN RETAIL_DB.RAW.PRODUCTS p ON p.product_id = oi.product_id
WHERE p.product_id IS NULL
UNION ALL
SELECT 'orders -> customers', COUNT(*), 2      -- customer 9999, plus one NULL customer_id
FROM RETAIL_DB.RAW.ORDERS o
LEFT JOIN RETAIL_DB.RAW.CUSTOMERS c ON c.customer_id = o.customer_id
WHERE c.customer_id IS NULL
UNION ALL
SELECT 'orders -> stores', COUNT(*), 1
FROM RETAIL_DB.RAW.ORDERS o
LEFT JOIN RETAIL_DB.RAW.STORES s ON s.store_id = o.store_id
WHERE s.store_id IS NULL
UNION ALL
SELECT 'orders -> dates', COUNT(*), 2          -- the 2027 order and the 2024 order
FROM RETAIL_DB.RAW.ORDERS o
LEFT JOIN RETAIL_DB.RAW.DATES d ON d.date_key = o.order_date::DATE
WHERE d.date_key IS NULL
UNION ALL
SELECT 'products -> suppliers', COUNT(*), 1
FROM RETAIL_DB.RAW.PRODUCTS p
LEFT JOIN RETAIL_DB.RAW.SUPPLIERS s ON s.supplier_id = p.supplier_id
WHERE s.supplier_id IS NULL;

-- 7c. Primary key uniqueness, likewise unenforced. Counts are of DUPLICATED KEY
-- VALUES, not of excess rows.
SELECT 'orders.order_id'      AS check_name, COUNT(*) AS dup_keys, 0 AS planted FROM (
    SELECT order_id FROM RETAIL_DB.RAW.ORDERS GROUP BY order_id HAVING COUNT(*) > 1)
UNION ALL
SELECT 'orderitems.item_id',   COUNT(*), 1 FROM (
    SELECT item_id FROM RETAIL_DB.RAW.ORDERITEMS GROUP BY item_id HAVING COUNT(*) > 1)
UNION ALL
SELECT 'customers.customer_id', COUNT(*), 1 FROM (
    SELECT customer_id FROM RETAIL_DB.RAW.CUSTOMERS GROUP BY customer_id HAVING COUNT(*) > 1)
UNION ALL
SELECT 'products.product_id',  COUNT(*), 0 FROM (
    SELECT product_id FROM RETAIL_DB.RAW.PRODUCTS GROUP BY product_id HAVING COUNT(*) > 1)
UNION ALL
SELECT 'dates.date_key',       COUNT(*), 0 FROM (
    SELECT date_key FROM RETAIL_DB.RAW.DATES GROUP BY date_key HAVING COUNT(*) > 1);

-- 7d. DEFECT CATALOGUE -- the reference for building the test suite.
-- Each row names the dbt test that should flag it and how many rows it hits.
-- `found` must equal `planted`; if it exceeds it, the clean data has a real
-- problem worth investigating before you write any models.
SELECT 'not_null(customers.email)'          AS dbt_test, COUNT(*) AS found, 1 AS planted FROM RETAIL_DB.RAW.CUSTOMERS WHERE email IS NULL
UNION ALL SELECT 'not_null(customers.last_name)',  COUNT(*), 1 FROM RETAIL_DB.RAW.CUSTOMERS  WHERE last_name IS NULL
UNION ALL SELECT 'not_null(customers.signup_date)',COUNT(*), 1 FROM RETAIL_DB.RAW.CUSTOMERS  WHERE signup_date IS NULL
UNION ALL SELECT 'custom: valid email format',     COUNT(*), 2 FROM RETAIL_DB.RAW.CUSTOMERS  WHERE email IS NOT NULL AND NOT email RLIKE '^[^@ ]+@[^@ ]+\\.[^@ ]+$'
UNION ALL SELECT 'custom: email needs TRIM/LOWER', COUNT(*), 1 FROM RETAIL_DB.RAW.CUSTOMERS  WHERE email IS NOT NULL AND email <> TRIM(LOWER(email))
UNION ALL SELECT 'not_null(products.category)',    COUNT(*), 1 FROM RETAIL_DB.RAW.PRODUCTS   WHERE category IS NULL
UNION ALL SELECT 'custom: products.unit_price > 0',COUNT(*), 2 FROM RETAIL_DB.RAW.PRODUCTS   WHERE unit_price <= 0
UNION ALL SELECT 'not_null(orders.status)',        COUNT(*), 1 FROM RETAIL_DB.RAW.ORDERS     WHERE status IS NULL
UNION ALL SELECT 'accepted_values(orders.status)', COUNT(*), 2 FROM RETAIL_DB.RAW.ORDERS     WHERE status IS NOT NULL AND status NOT IN ('COMPLETED','SHIPPED','PENDING','CANCELLED')
UNION ALL SELECT 'not_null(orders.customer_id)',   COUNT(*), 1 FROM RETAIL_DB.RAW.ORDERS     WHERE customer_id IS NULL
UNION ALL SELECT 'custom: order after signup',     COUNT(*), 1
    FROM RETAIL_DB.RAW.ORDERS o JOIN RETAIL_DB.RAW.CUSTOMERS c ON c.customer_id = o.customer_id
    WHERE o.order_date::DATE < c.signup_date
UNION ALL SELECT 'not_null(orderitems.product_id)',COUNT(*), 1 FROM RETAIL_DB.RAW.ORDERITEMS WHERE product_id IS NULL
UNION ALL SELECT 'not_null(orderitems.quantity)',  COUNT(*), 1 FROM RETAIL_DB.RAW.ORDERITEMS WHERE quantity IS NULL
UNION ALL SELECT 'custom: quantity > 0',           COUNT(*), 2 FROM RETAIL_DB.RAW.ORDERITEMS WHERE quantity <= 0
UNION ALL SELECT 'custom: unit_price > 0',         COUNT(*), 1 FROM RETAIL_DB.RAW.ORDERITEMS WHERE unit_price <= 0
UNION ALL SELECT 'custom: net revenue >= 0',       COUNT(*), 3 FROM RETAIL_DB.RAW.ORDERITEMS WHERE quantity * unit_price - discount < 0
ORDER BY dbt_test;

-- 7e. Revenue by status, EXCLUDING the planted defects -- the clean baseline
-- your fct_orders totals must reproduce once staging has filtered the bad rows.
-- CANCELLED is listed on purpose: it shows the amount models are expected to
-- exclude from revenue, so a missing filter is distinguishable from a bad join.
SELECT
    o.status,
    COUNT(DISTINCT o.order_id)                               AS orders,
    COUNT(oi.item_id)                                        AS line_items,
    ROUND(SUM(oi.quantity * oi.unit_price), 2)               AS gross_revenue,
    ROUND(SUM(oi.discount), 2)                               AS total_discount,
    ROUND(SUM(oi.quantity * oi.unit_price - oi.discount), 2) AS net_revenue
FROM RETAIL_DB.RAW.ORDERS o
JOIN RETAIL_DB.RAW.ORDERITEMS oi ON oi.order_id = o.order_id
WHERE o.order_id < 90000          -- drop planted defect orders
  AND oi.item_id  < 90000         -- drop planted defect lines
GROUP BY o.status
ORDER BY net_revenue DESC;
