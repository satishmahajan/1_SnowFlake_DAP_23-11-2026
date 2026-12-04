-------------------------------------------------------------
-- SQL Examples — Creating Objects

-- Assigning the role for the account 
USE ROLE ACCOUNTADMIN;
-- Assigning the warehouse to the account 
USE WAREHOUSE COMPUTE_WH;

-- Step 1: Create a Database
CREATE DATABASE SALES_DB
  DATA_RETENTION_TIME_IN_DAYS = 7
  COMMENT = 'Sales domain database';

-- Show databases
SHOW DATABASES LIKE 'SALES_DB';

-- Step 2: Create Schemas
CREATE SCHEMA SALES_DB.RAW        COMMENT = 'Raw ingested data';
CREATE SCHEMA SALES_DB.STAGING    COMMENT = 'Cleaned/transformed data';
CREATE SCHEMA SALES_DB.REPORTING  COMMENT = 'Business-ready analytics';

-- Show schemas
SHOW SCHEMAS IN DATABASE SALES_DB;

-- Step 3: Create a Permanent Table
CREATE OR REPLACE TABLE SALES_DB.REPORTING.SALES_FACT (
  sale_id        NUMBER AUTOINCREMENT PRIMARY KEY,
  sale_date      DATE NOT NULL,
  customer_id    NUMBER NOT NULL,
  product_id     NUMBER NOT NULL,
  region         VARCHAR(50),
  quantity       NUMBER(10,0),
  unit_price     NUMBER(10,2),
  total_amount   NUMBER(12,2),
  created_at     TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- Describe table structure
DESC TABLE SALES_DB.REPORTING.SALES_FACT;

-- Show tables
SHOW TABLES IN SCHEMA SALES_DB.REPORTING;

-- Step 4: Create a Transient Table (for staging)
CREATE OR REPLACE TRANSIENT TABLE SALES_DB.STAGING.SALES_STAGE (
  raw_data VARIANT
);

-- Describe transient table
DESC TABLE SALES_DB.STAGING.SALES_STAGE;

-- Show tables in staging schema
SHOW TABLES IN SCHEMA SALES_DB.STAGING;

-- Step 5: Create an Internal Stage
CREATE OR REPLACE STAGE SALES_DB.RAW.my_stage
  FILE_FORMAT = (
    TYPE = 'CSV'
    FIELD_DELIMITER = ','
    SKIP_HEADER = 1
  );

-- Show stages
SHOW STAGES IN SCHEMA SALES_DB.RAW;

-- Step 6: Create a File Format
CREATE OR REPLACE FILE FORMAT SALES_DB.RAW.csv_format
  TYPE = 'CSV'
  FIELD_DELIMITER = ','
  SKIP_HEADER = 1
  NULL_IF = ('NULL', 'null', '')
  EMPTY_FIELD_AS_NULL = TRUE;

-- Show file formats
SHOW FILE FORMATS IN SCHEMA SALES_DB.RAW;

-- Step 7: Create a View
CREATE OR REPLACE VIEW SALES_DB.REPORTING.MONTHLY_REVENUE AS
  SELECT
    DATE_TRUNC('MONTH', sale_date) AS month,
    region,
    SUM(total_amount) AS revenue
  FROM SALES_DB.REPORTING.SALES_FACT
  GROUP BY 1, 2;

-- Show views
SHOW VIEWS IN SCHEMA SALES_DB.REPORTING;
-- Describe view
DESC VIEW SALES_DB.REPORTING.MONTHLY_REVENUE;

-- Step 8: Create a Sequence
CREATE OR REPLACE SEQUENCE SALES_DB.RAW.customer_seq
  START = 1 INCREMENT = 1;

-- Show sequences
SHOW SEQUENCES IN SCHEMA SALES_DB.RAW;

-- Generate sample sequence values
SELECT SALES_DB.RAW.customer_seq.NEXTVAL AS next_sequence_value;

-- Insert Sample Data to View Results
---------------------------------------------------
INSERT INTO SALES_DB.REPORTING.SALES_FACT
(
  sale_date,
  customer_id,
  product_id,
  region,
  quantity,
  unit_price,
  total_amount
)
VALUES
('2026-05-01', 1, 101, 'North', 2, 500, 1000),
('2026-05-02', 2, 102, 'South', 1, 700, 700),
('2026-05-10', 3, 103, 'East', 5, 200, 1000);

-- Query table data
SELECT * 
FROM SALES_DB.REPORTING.SALES_FACT;

-- Query view output
SELECT * 
FROM SALES_DB.REPORTING.MONTHLY_REVENUE;

----------------------------------------------------------------------------------------------------

-- Auto Suspend & Auto Resume

-- Create a warehouse with auto-suspend and auto-resume
CREATE OR REPLACE WAREHOUSE ANALYTICS_WH
  WAREHOUSE_SIZE = 'MEDIUM'
  AUTO_SUSPEND = 300           -- Suspend after 5 minutes of inactivity
  AUTO_RESUME = TRUE           -- Resume automatically on query submission
  MIN_CLUSTER_COUNT = 1        -- For multi-cluster: min clusters
  MAX_CLUSTER_COUNT = 3        -- For multi-cluster: max clusters
  SCALING_POLICY = 'STANDARD'  -- STANDARD or ECONOMY
  COMMENT = 'Analytics team warehouse';

-- Manually start/stop a warehouse
ALTER WAREHOUSE ANALYTICS_WH RESUME;
ALTER WAREHOUSE ANALYTICS_WH SUSPEND;

-- Resize a warehouse (takes effect immediately)
ALTER WAREHOUSE ANALYTICS_WH SET WAREHOUSE_SIZE = 'LARGE';

