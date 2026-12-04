-- =============================================
-- SNOWFLAKE HANDS-ON LAB: SALES ANALYTICS
-- Run each step sequentially 
-- =============================================

-- STEP 1: Set Context
USE ROLE SYSADMIN;

-- STEP 2: Create Virtual Warehouse
CREATE OR REPLACE WAREHOUSE LAB_WH
  WAREHOUSE_SIZE = 'X-SMALL'
  AUTO_SUSPEND = 120
  AUTO_RESUME = TRUE
  COMMENT = 'Lab warehouse for training';

USE WAREHOUSE LAB_WH;

-- STEP 3: Create Database and Schemas
CREATE OR REPLACE DATABASE TRAINING_DB
  DATA_RETENTION_TIME_IN_DAYS = 1
  COMMENT = 'Training database for lab exercises';

CREATE OR REPLACE SCHEMA TRAINING_DB.SALES
  COMMENT = 'Sales analytics schema';

USE SCHEMA TRAINING_DB.SALES;

-- STEP 4: Create Tables
CREATE OR REPLACE TABLE CUSTOMERS (
  customer_id    NUMBER(10,0) PRIMARY KEY,
  first_name     VARCHAR(50) NOT NULL,
  last_name      VARCHAR(50) NOT NULL,
  email          VARCHAR(100),
  city           VARCHAR(50),
  country        VARCHAR(50),
  segment        VARCHAR(30)
);

CREATE OR REPLACE TABLE PRODUCTS (
  product_id     NUMBER(10,0) PRIMARY KEY,
  product_name   VARCHAR(100) NOT NULL,
  category       VARCHAR(50),
  sub_category   VARCHAR(50),
  unit_price     NUMBER(10,2)
);

CREATE OR REPLACE TABLE SALES_ORDERS (
  order_id       NUMBER(10,0) PRIMARY KEY,
  order_date     DATE NOT NULL,
  customer_id    NUMBER(10,0) REFERENCES CUSTOMERS(customer_id),
  product_id     NUMBER(10,0) REFERENCES PRODUCTS(product_id),
  quantity       NUMBER(5,0),
  discount_pct   NUMBER(5,2),
  total_amount   NUMBER(12,2),
  region         VARCHAR(30)
);

-- STEP 5: Insert Sample Data (Customers)
INSERT INTO CUSTOMERS VALUES
  (1,'Rahul','Sharma','rahul@example.com','Mumbai','India','Corporate'),
  (2,'Priya','Patel','priya@example.com','Delhi','India','Consumer'),
  (3,'John','Smith','john@example.com','New York','USA','Corporate'),
  (4,'Emma','Wilson','emma@example.com','London','UK','Consumer'),
  (5,'Zhang','Wei','zhang@example.com','Shanghai','China','Corporate'),
  (6,'Fatima','Ahmed','fatima@example.com','Dubai','UAE','Consumer'),
  (7,'Carlos','Garcia','carlos@example.com','Mexico City','Mexico','Consumer'),
  (8,'Yuki','Tanaka','yuki@example.com','Tokyo','Japan','Corporate');

-- STEP 6: Insert Sample Data (Products)
INSERT INTO PRODUCTS VALUES
  (101,'MacBook Pro 14','Technology','Laptops',199999),
  (102,'iPhone 15 Pro','Technology','Phones',99999),
  (103,'Wireless Mouse','Technology','Accessories',2999),
  (104,'Office Chair','Furniture','Chairs',15000),
  (105,'Standing Desk','Furniture','Desks',45000),
  (106,'Notebook Pack','Office Supplies','Paper',500),
  (107,'USB-C Hub','Technology','Accessories',3500),
  (108,'Monitor 27 inch','Technology','Monitors',35000);

-- STEP 7: Insert Sample Data (Orders)
INSERT INTO SALES_ORDERS VALUES
  (1001,'2025-01-05',1,101,2,5.0,379998.00,'APAC'),
  (1002,'2025-01-08',2,102,1,0.0,99999.00,'APAC'),
  (1003,'2025-01-10',3,104,5,10.0,67500.00,'Americas'),
  (1004,'2025-01-12',4,108,3,0.0,105000.00,'EMEA'),
  (1005,'2025-01-15',5,105,10,15.0,382500.00,'APAC'),
  (1006,'2025-02-01',6,103,20,5.0,57000.00,'EMEA'),
  (1007,'2025-02-05',7,106,100,0.0,50000.00,'Americas'),
  (1008,'2025-02-10',8,107,15,10.0,47250.00,'APAC'),
  (1009,'2025-02-14',1,102,3,5.0,284997.00,'APAC'),
  (1010,'2025-03-01',2,104,2,0.0,30000.00,'APAC'),
  (1011,'2025-03-05',3,101,1,0.0,199999.00,'Americas'),
  (1012,'2025-03-10',4,108,5,10.0,157500.00,'EMEA');

-- STEP 8: Basic Verification Queries
SELECT COUNT(*) AS customer_count FROM CUSTOMERS;
SELECT COUNT(*) AS product_count FROM PRODUCTS;
SELECT COUNT(*) AS order_count FROM SALES_ORDERS;

-- STEP 9: Analytical Queries
-- Q1: Total Revenue by Region
SELECT
  region,
  COUNT(order_id) AS total_orders,
  SUM(total_amount) AS total_revenue,
  AVG(total_amount) AS avg_order_value,
  ROUND(SUM(total_amount) / SUM(SUM(total_amount)) OVER () * 100, 2) AS revenue_pct
FROM SALES_ORDERS
GROUP BY region
ORDER BY total_revenue DESC;

-- Q2: Top Products by Revenue
SELECT
  p.product_name,
  p.category,
  SUM(s.quantity) AS units_sold,
  SUM(s.total_amount) AS total_revenue
FROM SALES_ORDERS s
JOIN PRODUCTS p ON s.product_id = p.product_id
GROUP BY p.product_name, p.category
ORDER BY total_revenue DESC
LIMIT 5;

-- Q3: Monthly Revenue Trend
SELECT
  DATE_TRUNC('MONTH', order_date) AS month,
  SUM(total_amount) AS monthly_revenue,
  LAG(SUM(total_amount)) OVER (ORDER BY DATE_TRUNC('MONTH', order_date)) AS prev_month,
  ROUND((SUM(total_amount) - LAG(SUM(total_amount))
    OVER (ORDER BY DATE_TRUNC('MONTH', order_date)))
    / LAG(SUM(total_amount)) OVER (ORDER BY DATE_TRUNC('MONTH', order_date)) * 100, 2) AS mom_growth_pct
FROM SALES_ORDERS
GROUP BY DATE_TRUNC('MONTH', order_date)
ORDER BY month;

-- Q4: Customer Segment Analysis
SELECT
  c.segment,
  c.country,
  COUNT(DISTINCT s.order_id) AS orders,
  SUM(s.total_amount) AS revenue
FROM SALES_ORDERS s
JOIN CUSTOMERS c ON s.customer_id = c.customer_id
GROUP BY c.segment, c.country
ORDER BY revenue DESC;

-- STEP 10: Demonstrate Time Travel
-- Check current row count
SELECT COUNT(*) AS before_delete FROM SALES_ORDERS;

-- Accidentally delete some records
DELETE FROM SALES_ORDERS WHERE region = 'EMEA';

-- See the damage
SELECT COUNT(*) AS after_delete FROM SALES_ORDERS;

-- Recover using Time Travel (go back 60 seconds)
SELECT COUNT(*) FROM SALES_ORDERS AT (OFFSET => -60);

-- Restore the deleted records
INSERT INTO SALES_ORDERS
  SELECT * FROM SALES_ORDERS AT (OFFSET => -60)
  WHERE region = 'EMEA';

-- Verify restoration
SELECT COUNT(*) AS restored_count FROM SALES_ORDERS;

-- STEP 11: Zero-Copy Clone 
CREATE TABLE SALES_ORDERS_BACKUP CLONE SALES_ORDERS;
SELECT COUNT(*) FROM SALES_ORDERS_BACKUP; -- Instant! Same data.

-- STEP 12: Check Query History
SELECT
  query_text,
  execution_status,
  total_elapsed_time / 1000 AS elapsed_seconds,
  bytes_scanned,
  percentage_scanned_from_cache
FROM TABLE(INFORMATION_SCHEMA.QUERY_HISTORY())
ORDER BY start_time DESC
LIMIT 10;


-- Essential SQL Commands Reference

-- Context Setting
-- USE ROLE SYSADMIN;
-- USE WAREHOUSE MY_WH;
-- USE DATABASE MY_DB;
-- USE SCHEMA MY_SCHEMA;

-- -- Warehouse Management
-- CREATE WAREHOUSE wh SIZE='MEDIUM' AUTO_SUSPEND=300 AUTO_RESUME=TRUE;
-- ALTER WAREHOUSE wh SUSPEND;
-- ALTER WAREHOUSE wh RESUME;
-- ALTER WAREHOUSE wh SET WAREHOUSE_SIZE='LARGE';

-- -- Object Creation
-- CREATE DATABASE my_db DATA_RETENTION_TIME_IN_DAYS=7;
-- CREATE SCHEMA my_db.my_schema;
-- CREATE TABLE my_table (id NUMBER, name VARCHAR(100));
-- CREATE TRANSIENT TABLE my_stage_tbl (data VARIANT);
-- CREATE VIEW my_view AS SELECT ...;
-- CREATE STAGE my_stage FILE_FORMAT=(TYPE='CSV' SKIP_HEADER=1);

-- Data Loading
-- PUT file:///local/path/data.csv @my_stage;
-- COPY INTO my_table FROM @my_stage VALIDATION_MODE='RETURN_ERRORS';
-- COPY INTO my_table FROM @my_stage PURGE=TRUE;

-- Time Travel
-- SELECT * FROM my_table AT (OFFSET => -3600);
-- SELECT * FROM my_table AT (TIMESTAMP => '2025-01-15 10:00:00'::TIMESTAMP);
-- UNDROP TABLE my_table;
-- CREATE TABLE recovery CLONE my_table AT (OFFSET => -7200);

-- -- Security
-- CREATE ROLE my_role;
-- GRANT USAGE ON DATABASE my_db TO ROLE my_role;
-- GRANT USAGE ON SCHEMA my_db.my_schema TO ROLE my_role;
-- GRANT SELECT ON ALL TABLES IN SCHEMA my_db.my_schema TO ROLE my_role;
-- GRANT USAGE ON WAREHOUSE my_wh TO ROLE my_role;
-- CREATE USER myuser PASSWORD='...' DEFAULT_ROLE=my_role;
-- GRANT ROLE my_role TO USER myuser;

-- -- Monitoring
-- SELECT * FROM TABLE(INFORMATION_SCHEMA.QUERY_HISTORY()) ORDER BY start_time DESC LIMIT 20;
-- SELECT * FROM TABLE(INFORMATION_SCHEMA.WAREHOUSE_METERING_HISTORY(DATEADD('days', -7, CURRENT_DATE)));
-- SHOW WAREHOUSES;
-- SHOW DATABASES;
-- SHOW TABLES;
-- SHOW GRANTS TO ROLE my_role;

