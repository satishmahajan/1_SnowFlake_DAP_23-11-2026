USE DATABASE AI_SOLUTION_DESIGN_LAB;
USE SCHEMA LAB;

CREATE OR REPLACE SEMANTIC VIEW SALES_ANALYTICS_SV

    TABLES (
        sales_orders AS SALES_ORDERS PRIMARY KEY (ORDER_ID),
        customers    AS CUSTOMERS    PRIMARY KEY (CUSTOMER_ID),
        products     AS PRODUCTS     PRIMARY KEY (PRODUCT_ID)
    )

    RELATIONSHIPS (
        orders_to_customers AS sales_orders (CUSTOMER_ID) REFERENCES customers,
        orders_to_products  AS sales_orders (PRODUCT_ID)  REFERENCES products
    )

    FACTS (
        sales_orders.GROSS_AMOUNT    AS GROSS_AMOUNT,
        sales_orders.DISCOUNT_AMOUNT AS DISCOUNT_AMOUNT,
        sales_orders.RETURN_AMOUNT   AS RETURN_AMOUNT
    )

    DIMENSIONS (
        customers.REGION          AS REGION         COMMENT = 'Customer Region',
        customers.SEGMENT         AS SEGMENT        COMMENT = 'Customer Segment',
        products.CATEGORY         AS CATEGORY       COMMENT = 'Product Category',
        products.PRODUCT_NAME     AS PRODUCT_NAME   COMMENT = 'Product Name',
        sales_orders.ORDER_STATUS AS ORDER_STATUS   COMMENT = 'Order Status',
        sales_orders.ORDER_DATE   AS ORDER_DATE     COMMENT = 'Order Date'
    )

    METRICS (
        sales_orders.GROSS_SALES    AS SUM(sales_orders.GROSS_AMOUNT)    COMMENT = 'Total Gross Sales',
        sales_orders.TOTAL_DISCOUNT AS SUM(sales_orders.DISCOUNT_AMOUNT) COMMENT = 'Total Discount',
        sales_orders.TOTAL_RETURNS  AS SUM(sales_orders.RETURN_AMOUNT)   COMMENT = 'Total Returns',
        sales_orders.NET_SALES      AS SUM(sales_orders.GROSS_AMOUNT - sales_orders.DISCOUNT_AMOUNT - sales_orders.RETURN_AMOUNT) COMMENT = 'Net Sales',
        sales_orders.ORDER_COUNT    AS COUNT(sales_orders.ORDER_ID)      COMMENT = 'Number of Orders'
    );


--------------------------------------------------------------------------------------------------------------------------------------------------------------------------

- Sample questions

Sales performance

	1) What are total gross sales and net sales overall?
	2)Which region has the highest net sales?
	3)How do net sales compare across customer segments?
	4)Which product category brings in the most revenue?
	5)What are the top 5 products by net sales?

Discounts and returns 

	6)How much discount have we given by region? 
	7)Which product category has the highest returns? 
	8)What is the gap between gross and net sales for each segment?
	9)Which products have the most returns?

Orders 

	10)How many orders are there by status (e.g., completed, returned, cancelled)? 
	11)How many orders came from each region? 
	12)What is the order count and net sales for each category in each region?

Trends over time 

	13) What were net sales by month? 
	14) How many orders were placed each day or week? 
	15) How has the discount amount changed over time?

Combined questions
 
	16) Which segment and category pair has the highest net sales? 
	17) What were net sales by region for completed orders only? 
	18) Which products sell best in the North region?

---------------------------------------------------------------------------------------------------------------------------------------------------------------------------




