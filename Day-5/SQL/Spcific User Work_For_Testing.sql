-- Understanding inheritance with a concrete example:
USE ROLE accountadmin ;

-- Step 1: Create roles

CREATE ROLE READER_ROLE;   -- Can SELECT on reporting tables
CREATE ROLE ANALYST_ROLE;  -- Can also write to staging
CREATE ROLE SENIOR_ANALYST_ROLE; -- Can do everything ANALYST_ROLE does + more

SHOW ROLES; 

-- Step 2: Grant privileges to READER_ROLE
GRANT USAGE ON DATABASE SALES_DB TO ROLE READER_ROLE;
GRANT USAGE ON SCHEMA SALES_DB.REPORTING TO ROLE READER_ROLE;
GRANT SELECT ON ALL TABLES IN SCHEMA SALES_DB.REPORTING TO ROLE READER_ROLE;


-- Step 3: Grant READER_ROLE to ANALYST_ROLE (inheritance!)
GRANT ROLE READER_ROLE TO ROLE ANALYST_ROLE;
-- ANALYST_ROLE now has all READER_ROLE privileges PLUS any additional grants

-- Step 4: Grant ANALYST_ROLE to SENIOR_ANALYST_ROLE (chain!)
GRANT ROLE ANALYST_ROLE TO ROLE SENIOR_ANALYST_ROLE;
-- SENIOR_ANALYST_ROLE now inherits from ANALYST_ROLE AND READER_ROLE

-- Step 5: ALWAYS grant custom roles to SYSADMIN for visibility
GRANT ROLE READER_ROLE TO ROLE SYSADMIN; --- No need to assign 
GRANT ROLE ANALYST_ROLE TO ROLE SYSADMIN; -- no need to assign


GRANT ROLE SENIOR_ANALYST_ROLE TO ROLE SYSADMIN;

SHOW GRANTS OF ROLE ANALYST_ROLE;
SHOW GRANTS OF ROLE SENIOR_ANALYST_ROLE;
SHOW GRANTS OF ROLE READER_ROLE;


USE ROLE useradmin;

-- Snowflake role inheritance is not magic. It’s just role-to-role grants.
-- If Role A is granted to Role B, B gets everything A has—plus its own privileges.

-- =============================================
-- USER MANAGEMENT COMPLETE REFERENCE
-- =============================================

drop user Jay_kumar;
-- Create a regular analyst user
CREATE USER jay_kumar
  PASSWORD              = 'Temp@2025!'
  LOGIN_NAME            = 'jay.kumar@company.com'
  DISPLAY_NAME          = 'Jay Kumar'
  FIRST_NAME            = 'Jay'
  LAST_NAME             = 'Kumar'
  EMAIL                 = 'jay.kumar@company.com'
  DEFAULT_ROLE          = SENIOR_ANALYST_ROLE
  DEFAULT_WAREHOUSE     = COMPUTE_WH
  DEFAULT_NAMESPACE     = SALES_DB.REPORTING
  MUST_CHANGE_PASSWORD  = TRUE   -- Force password change on first login
  COMMENT               = 'Senior Data Analyst - Finance Team';

drop user jay_kumar;
-- Modify an existing user
ALTER USER jay_kumar SET DEFAULT_ROLE = SENIOR_ANALYST_ROLE;

-- Disable a user (e.g., employee on leave)
ALTER USER jay_kumar SET DISABLED = TRUE;

-- Re-enable
ALTER USER jay_kumar SET DISABLED = FALSE;

-- Reset a user's password
ALTER USER jay_kumar RESET PASSWORD;

-- Drop a user (off-boarding)
DROP USER jay_kumar;

-- Useful inspection queries
SHOW USERS;                                    -- All users in account
DESC USER jay_kumar;                        -- User details
SHOW GRANTS TO USER jay_kumar;             -- Roles granted to this user



-- In Snowflake, user management is the same for people and tools—but in real enterprises, we separate human users and service users. 

-- =============================================
-- ENTERPRISE RBAC DESIGN: RETAIL COMPANY
-- =============================================

USE ROLE SECURITYADMIN;

-- ─────────────────────────────────────────
-- TIER 2: DATA ACCESS ROLES (Granular)
-- ─────────────────────────────────────────

-- Database/Schema access roles
CREATE ROLE SALES_DB_READ       COMMENT = 'SELECT on SALES_DB reporting schema';
CREATE ROLE SALES_DB_WRITE      COMMENT = 'INSERT/UPDATE on SALES_DB staging schema';

-- Warehouse access roles
CREATE ROLE WH_XS_ACCESS        COMMENT = 'USAGE on COMPUTE_WH (X-Small)';


GRANT ROLE SALES_DB_READ TO role SENIOR_ANALYST_ROLE;
GRANT ROLE SALES_DB_WRITE TO role SENIOR_ANALYST_ROLE;
GRANT ROLE WH_XS_ACCESS TO role SENIOR_ANALYST_ROLE;


USE ROLE SYSADMIN;

-- PATTERN 1: Grant full database access to a role
GRANT USAGE ON DATABASE SALES_DB TO ROLE SALES_DB_READ;                         -- use Sales_DB
GRANT USAGE ON ALL SCHEMAS IN DATABASE SALES_DB TO ROLE SALES_DB_READ;          -- user Sales_DB include all schemas
GRANT SELECT ON ALL TABLES IN DATABASE SALES_DB TO ROLE SALES_DB_READ;
GRANT SELECT ON ALL VIEWS IN DATABASE SALES_DB TO ROLE SALES_DB_READ;


-- PATTERN 2: Grant schema-specific access
GRANT USAGE ON DATABASE SALES_DB TO ROLE SALES_DB_READ;                             -- use Sales_DB
GRANT USAGE ON SCHEMA SALES_DB.REPORTING TO ROLE SALES_DB_READ;                     -- user Sales_DB.REPORTING
GRANT SELECT ON ALL TABLES IN SCHEMA SALES_DB.REPORTING TO ROLE SALES_DB_READ;
GRANT SELECT ON ALL VIEWS  IN SCHEMA SALES_DB.REPORTING TO ROLE SALES_DB_READ;


-- PATTERN 3: Future grants (auto-apply to NEW objects created later)
GRANT SELECT ON FUTURE TABLES IN SCHEMA SALES_DB.REPORTING TO ROLE SALES_DB_READ;
GRANT SELECT ON FUTURE VIEWS  IN SCHEMA SALES_DB.REPORTING TO ROLE SALES_DB_READ;