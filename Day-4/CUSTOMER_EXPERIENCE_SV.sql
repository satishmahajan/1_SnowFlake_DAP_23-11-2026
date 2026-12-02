USE DATABASE AI_SOLUTION_DESIGN_LAB;
USE SCHEMA LAB;

CREATE OR REPLACE SEMANTIC VIEW CUSTOMER_EXPERIENCE_SV

TABLES (

    feedback AS CUSTOMER_FEEDBACK
        PRIMARY KEY (FEEDBACK_ID)
        WITH SYNONYMS = ('customer feedback', 'complaints', 'reviews', 'tickets')
        COMMENT = 'One row per feedback submission from a customer, with date, depot and free-text comment',

    customers AS CUSTOMERS
        PRIMARY KEY (CUSTOMER_ID)
        WITH SYNONYMS = ('clients', 'buyers', 'accounts')
        COMMENT = 'Customer master data including name, region and segment'

)

RELATIONSHIPS (

    feedback_to_customers AS
        feedback (CUSTOMER_ID) REFERENCES customers (CUSTOMER_ID)

)

DIMENSIONS (

    customers.CUSTOMER_NAME AS customers.CUSTOMER_NAME
        WITH SYNONYMS = ('customer', 'client name', 'account name')
        COMMENT = 'Name of the customer who gave the feedback',

    customers.REGION AS customers.REGION
        WITH SYNONYMS = ('area', 'territory', 'zone')
        COMMENT = 'Geographic region of the customer (e.g. North, South, East)',

    customers.SEGMENT AS customers.SEGMENT
        WITH SYNONYMS = ('customer type', 'customer segment')
        COMMENT = 'Business segment the customer belongs to',

    feedback.DEPOT_CODE AS feedback.DEPOT_CODE
        WITH SYNONYMS = ('depot', 'warehouse', 'site', 'distribution centre')
        COMMENT = 'Code of the depot that served the customer (e.g. DEP-NORTH-1)',

    feedback.FEEDBACK_DATE AS feedback.FEEDBACK_DATE
        WITH SYNONYMS = ('date', 'complaint date', 'submission date')
        COMMENT = 'Date the feedback was submitted; use for daily, monthly or yearly trends',

    feedback.FEEDBACK_TEXT AS feedback.FEEDBACK_TEXT
        WITH SYNONYMS = ('complaints', 'issues', 'customer comments')
        COMMENT = 'Free-text comment from the customer, e.g. late delivery, damaged goods, invoice errors or positive remarks'

)

METRICS (

    feedback.FEEDBACK_COUNT AS COUNT(feedback.FEEDBACK_ID)
        WITH SYNONYMS = ('number of feedback', 'complaint count', 'total complaints', 'feedback volume')
        COMMENT = 'Total number of feedback submissions',

    feedback.UNIQUE_CUSTOMERS AS COUNT(DISTINCT feedback.CUSTOMER_ID)
        WITH SYNONYMS = ('customers with feedback', 'distinct customers', 'number of customers complaining')
        COMMENT = 'Number of distinct customers who submitted at least one feedback'
)

COMMENT = 'Customer experience model joining feedback and customers. Use for feedback volume and themes by customer, region, segment, depot and date.';

------------------------------------------------------------------------------------------

-- Questions can be ans

--How many feedback records were received?
--Show feedback count by region.
--Show feedback count by customer segment.
--Which depot received the highest number of feedback submissions?
--How many unique customers submitted feedback?


drop semantic view CUSTOMER_EXPERIENCE_SV;
