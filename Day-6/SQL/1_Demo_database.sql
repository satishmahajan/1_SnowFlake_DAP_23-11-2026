use warehouse compute_wh;

CREATE OR REPLACE DATABASE DEMO_DATABASE;
CREATE OR REPLACE SCHEMA DEMO_SCHEMA;

--creating tsv ff
create or replace file format clustering_csv
type='csv'
compression='none',
DATE_FORMAT = 'DD-MM-YYYY'
field_delimiter=','
field_optionally_enclosed_by='\042' -- double quotes ASCII value
skip_header=1;

-- CREATING SALES TABLE
CREATE table if not exists DEMO_SCHEMA.SALES (
    Date DATE,
    Region STRING,
    ProductID INT,
    SalesAmount FLOAT,
    CustomerID INT
);
drop table DEMO_SCHEMA.SALES

COPY INTO DEMO_SCHEMA.SALES
FROM @DEMO_DB_CSV_STAGE/sales_data.csv
FILE_FORMAT = clustering_csv
ON_ERROR = 'CONTINUE';


-- CREATING INVENTORY TABLE
CREATE table if not exists DEMO_SCHEMA.INVENTORY (
    Date DATE,
    ProductID INT,
    StockQuantity INT
);

COPY INTO DEMO_SCHEMA.INVENTORY
FROM @DEMO_DB_CSV_STAGE/inventory_data.csv
FILE_FORMAT = clustering_csv
ON_ERROR = 'CONTINUE';

-- -- CREATING PRODUCTS TABLE
CREATE table if not exists DEMO_SCHEMA.PRODUCTS (
    ProductID INT,
    ProductName STRING,
    Category STRING,
    Price FLOAT
);

COPY INTO DEMO_SCHEMA.PRODUCTS
FROM @DEMO_DB_CSV_STAGE/products_data.csv
FILE_FORMAT = clustering_csv
ON_ERROR = 'CONTINUE';

-- CREATING SHIPMENTS TABLE
CREATE table if not exists DEMO_SCHEMA.SHIPMENTS (
    ShipmentID STRING,
    OrderID INT,
    ShipDate DATE,
    OriginRegion STRING,
    DestinationRegion STRING,
    Carrier STRING,
    ShipmentWeight FLOAT,
    Status STRING
);
COPY INTO DEMO_SCHEMA.SHIPMENTS
FROM @DEMO_DB_CSV_STAGE/shipments_data.csv
FILE_FORMAT = clustering_csv
ON_ERROR = 'CONTINUE';


--CREATING CUSTOMERS TABLE
CREATE table if not exists DEMO_SCHEMA.CUSTOMERS (
    CustomerID INT PRIMARY KEY,
    Name VARCHAR(255),
    Region VARCHAR(50),
    AgeGroup VARCHAR(20)
);

COPY INTO DEMO_SCHEMA.CUSTOMERS
FROM @DEMO_DB_CSV_STAGE/customers_data.csv
FILE_FORMAT = clustering_csv
ON_ERROR = 'CONTINUE';


-- CREATING TRANSACTIONS TABLE
CREATE table if not exists DEMO_SCHEMA.TRANSACTIONS (
    TransactionID STRING,
    CustomerID STRING,
    TransactionDate DATE,
    TransactionAmount FLOAT,
    PaymentMethod STRING,
    TransactionStatus STRING
);
COPY INTO DEMO_SCHEMA.TRANSACTIONS
FROM @DEMO_DB_CSV_STAGE/transactions_data.csv
FILE_FORMAT = clustering_csv
ON_ERROR = 'CONTINUE';


