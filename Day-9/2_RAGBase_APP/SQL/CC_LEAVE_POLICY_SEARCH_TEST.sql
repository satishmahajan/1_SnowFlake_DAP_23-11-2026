-- =====================================================================
-- Test queries for LEAVE_POLICY_SEARCH
-- Service : RAG_PROJECT_DB.DOCUMENTS.LEAVE_POLICY_SEARCH
-- Columns : CHUNK_TEXT (search), CHUNK_ID, FILE_NAME   (no attribute/filter columns)
-- Source  : Employee_Leave_Policy.pdf (5 chunks)
-- Related : EMPLOYEES, LEAVE_REQUESTS, HOLIDAYS
-- =====================================================================
USE DATABASE RAG_PROJECT_DB;
USE SCHEMA DOCUMENTS;
USE WAREHOUSE COMPUTE_WH;

-- ---------------------------------------------------------------------
-- Q1. Basic semantic search
-- Problem: HR wants to confirm the search service returns the right policy section
--          for a simple question about yearly leave entitlement.
-- ---------------------------------------------------------------------
SELECT v.value:CHUNK_ID::string   AS chunk_id,
       v.value:CHUNK_TEXT::string AS chunk
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'LEAVE_POLICY_SEARCH',
    '{"query":"How many leave days per year?","columns":["CHUNK_ID","CHUNK_TEXT","FILE_NAME"],"limit":3}'
)):results)) v;

-- ---------------------------------------------------------------------
-- Q2. RAG answer with AI_COMPLETE (carry forward)
-- Problem: Every December employees ask how many unused days they can keep.
--          Give a short answer grounded in the policy.
-- ---------------------------------------------------------------------
WITH ctx AS (
    SELECT LISTAGG(v.value:CHUNK_TEXT::string, '\n---\n') AS c
    FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
        'LEAVE_POLICY_SEARCH',
        '{"query":"carry forward unused leave year end lapse","columns":["CHUNK_TEXT"],"limit":3}'
    )):results)) v
)
SELECT AI_COMPLETE('claude-sonnet-4-5',
    'Answer using only the context. If not found, say so.\nContext:\n' || c ||
    '\nQuestion: How many unused leave days can I carry forward, and what happens to the rest?') AS answer
FROM ctx;

-- ---------------------------------------------------------------------
-- Q3. RAG answer with AI_COMPLETE (public holidays)
-- Problem: Employees worry that a holiday inside their leave period will be deducted.
--          Explain the rule from the policy.
-- ---------------------------------------------------------------------
WITH ctx AS (
    SELECT LISTAGG(v.value:CHUNK_TEXT::string, '\n---\n') AS c
    FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
        'LEAVE_POLICY_SEARCH',
        '{"query":"public holiday overlaps leave request deducted","columns":["CHUNK_TEXT"],"limit":3}'
    )):results)) v
)
SELECT AI_COMPLETE('claude-sonnet-4-5',
    'Answer using only the context.\nContext:\n' || c ||
    '\nQuestion: If my leave includes a public holiday, is that day deducted from my balance?') AS answer
FROM ctx;

-- ---------------------------------------------------------------------
-- Q4. AI_SUMMARIZE_AGG: one-paragraph summary of the whole policy
-- Problem: New joiners need a quick overview of the leave policy on day one.
-- ---------------------------------------------------------------------
SELECT AI_SUMMARIZE_AGG(v.value:CHUNK_TEXT::string) AS policy_summary
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'LEAVE_POLICY_SEARCH',
    '{"query":"employee leave policy rules","columns":["CHUNK_TEXT"],"limit":5}'
)):results)) v;

-- ---------------------------------------------------------------------
-- Q5. AI_CLASSIFY: tag each policy chunk by topic
-- Problem: HR wants to see which topics the policy covers, to find gaps
--          (e.g. no rule on weekends or maternity leave).
-- ---------------------------------------------------------------------
SELECT v.value:CHUNK_ID::string AS chunk_id,
       AI_CLASSIFY(v.value:CHUNK_TEXT::string,
           ['entitlement', 'leave types', 'public holidays', 'carry forward',
            'exceeding entitlement', 'privacy and access', 'calculation rules'])['labels'][0]::string AS topic,
       LEFT(v.value:CHUNK_TEXT::string, 120) AS preview
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'LEAVE_POLICY_SEARCH',
    '{"query":"leave policy","columns":["CHUNK_ID","CHUNK_TEXT"],"limit":5}'
)):results)) v
ORDER BY chunk_id;

-- ---------------------------------------------------------------------
-- Q6. AI_EXTRACT: pull key policy numbers into structured fields
-- Problem: The HR system needs the policy values (entitlement, carry-forward cap,
--          counted statuses) as data, not text.
-- ---------------------------------------------------------------------
WITH ctx AS (
    SELECT LISTAGG(v.value:CHUNK_TEXT::string, '\n') AS c
    FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
        'LEAVE_POLICY_SEARCH',
        '{"query":"leave days entitlement carry forward status counted","columns":["CHUNK_TEXT"],"limit":5}'
    )):results)) v
)
SELECT AI_EXTRACT(
    text => c,
    responseFormat => {
        'annual_entitlement_days': 'How many leave days is each employee eligible for per year?',
        'max_carry_forward_days':  'What is the maximum number of unused days that can be carried forward?',
        'counted_statuses':        'Which request statuses count as used leave?',
        'policy_version':          'What is the policy version?'
    }) AS policy_values
FROM ctx;

-- ---------------------------------------------------------------------
-- Q7. AI_FILTER: keep only chunks about data privacy
-- Problem: The security team only wants to review the policy parts about
--          access control and personal data.
-- ---------------------------------------------------------------------
SELECT v.value:CHUNK_ID::string AS chunk_id,
       v.value:CHUNK_TEXT::string AS chunk
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'LEAVE_POLICY_SEARCH',
    '{"query":"who can access employee leave data","columns":["CHUNK_ID","CHUNK_TEXT"],"limit":5}'
)):results)) v
WHERE AI_FILTER(PROMPT('Does this text describe data privacy, permissions or access control? {0}', v.value:CHUNK_TEXT::string));

-- ---------------------------------------------------------------------
-- Q8. AI_SENTIMENT: tone of the leave request reasons
-- Problem: HR wants an early signal of stress or negative situations behind
--          sick-leave requests.
-- ---------------------------------------------------------------------
SELECT REQUEST_ID, EMPLOYEE_ID, LEAVE_TYPE, STATUS, REASON,
       AI_SENTIMENT(REASON) AS sentiment
FROM RAG_PROJECT_DB.DOCUMENTS.LEAVE_REQUESTS
WHERE LEAVE_TYPE = 'SICK'
LIMIT 10;

-- ---------------------------------------------------------------------
-- Q9. AI_TRANSLATE: policy answer in Hindi and Tamil
-- Problem: Not every employee in India is comfortable reading English policy text.
--          Give the carry-forward rule in Hindi and Tamil.
-- ---------------------------------------------------------------------
WITH ctx AS (
    SELECT LISTAGG(v.value:CHUNK_TEXT::string, '\n---\n') AS c
    FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
        'LEAVE_POLICY_SEARCH',
        '{"query":"carry forward unused leave","columns":["CHUNK_TEXT"],"limit":2}'
    )):results)) v
),
ans AS (
    SELECT AI_COMPLETE('claude-sonnet-4-5',
        'In 2 short sentences and only from the context, explain the carry-forward rule.\nContext:\n' || c) AS en
    FROM ctx
)
SELECT en,
       AI_TRANSLATE(en, 'en', 'hi') AS hindi,
       AI_TRANSLATE(en, 'en', 'ta') AS tamil
FROM ans;

-- ---------------------------------------------------------------------
-- Q10. Multilingual question: translate to English, then search
-- Problem: An employee asks in Hindi how many leave days they get. The policy is in
--          English, so translate the question before searching.
-- ---------------------------------------------------------------------
SET q_en = (SELECT AI_TRANSLATE('मुझे एक साल में कितनी छुट्टियाँ मिलती हैं?', 'hi', 'en'));
SELECT $q_en AS translated_query,
       v.value:CHUNK_ID::string AS chunk_id,
       LEFT(v.value:CHUNK_TEXT::string, 200) AS chunk
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'LEAVE_POLICY_SEARCH',
    '{"query":"' || $q_en || '","columns":["CHUNK_ID","CHUNK_TEXT"],"limit":3}'
)):results)) v;

-- ---------------------------------------------------------------------
-- Q11. AI_SIMILARITY: score how relevant each chunk is to the question
-- Problem: Check search quality: does the top chunk really match the question
--          about leave that exceeds the entitlement?
-- ---------------------------------------------------------------------
SELECT v.value:CHUNK_ID::string AS chunk_id,
       AI_SIMILARITY('What happens if I take more leave than I am entitled to?', v.value:CHUNK_TEXT::string) AS similarity,
       LEFT(v.value:CHUNK_TEXT::string, 150) AS preview
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'LEAVE_POLICY_SEARCH',
    '{"query":"take more leave than entitlement","columns":["CHUNK_ID","CHUNK_TEXT"],"limit":5}'
)):results)) v
ORDER BY similarity DESC;

-- ---------------------------------------------------------------------
-- Q12. Policy + data: check one employee's balance against the policy
-- Problem: An employee asks "How much leave do I have left?". Combine the policy
--          rules with their real requests (only APPROVED and TAKEN count).
-- ---------------------------------------------------------------------
WITH ctx AS (
    SELECT LISTAGG(v.value:CHUNK_TEXT::string, '\n---\n') AS c
    FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
        'LEAVE_POLICY_SEARCH',
        '{"query":"annual entitlement and which request statuses are deducted","columns":["CHUNK_TEXT"],"limit":3}'
    )):results)) v
),
emp AS (
    SELECT LISTAGG(REQUEST_ID || ': ' || LEAVE_TYPE || ' ' || START_DATE || ' to ' || END_DATE
                   || ', ' || DAYS || ' days, ' || STATUS, '\n') AS requests
    FROM RAG_PROJECT_DB.DOCUMENTS.LEAVE_REQUESTS
    WHERE EMPLOYEE_ID = 'E1001'
)
SELECT AI_COMPLETE('claude-sonnet-4-5',
    'Using only the policy and the leave records, work out how many leave days employee E1001 has left. '
    || 'Show used, pending and remaining days.\nPOLICY:\n' || c || '\nLEAVE RECORDS:\n' || requests) AS answer
FROM ctx, emp;

-- ---------------------------------------------------------------------
-- Q13. Policy + holidays: chargeable days for a request over a holiday
-- Problem: An employee plans leave from 6 to 10 Nov 2026, which includes Diwali.
--          Tell them how many days will actually be deducted.
-- ---------------------------------------------------------------------
WITH ctx AS (
    SELECT LISTAGG(v.value:CHUNK_TEXT::string, '\n---\n') AS c
    FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
        'LEAVE_POLICY_SEARCH',
        '{"query":"public holiday excluded from chargeable leave weekend","columns":["CHUNK_TEXT"],"limit":3}'
    )):results)) v
),
hol AS (
    SELECT LISTAGG(HOLIDAY_DATE || ' ' || HOLIDAY_NAME, '\n') AS holidays
    FROM RAG_PROJECT_DB.DOCUMENTS.HOLIDAYS
)
SELECT AI_COMPLETE('claude-sonnet-4-5',
    'Using only the policy and holiday list, how many days are chargeable for leave from 2026-11-06 to 2026-11-10 (inclusive)? '
    || 'Explain which days are excluded and mention any rule the policy leaves open.\nPOLICY:\n' || c || '\nHOLIDAYS:\n' || holidays) AS answer
FROM ctx, hol;

-- ---------------------------------------------------------------------
-- Q14. Negative test: question not covered by the policy
-- Problem: Guard against made-up answers. The policy says nothing about maternity
--          leave, so the assistant must say it wasn't found.
-- ---------------------------------------------------------------------
WITH ctx AS (
    SELECT LISTAGG(v.value:CHUNK_TEXT::string, '\n---\n') AS c
    FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
        'LEAVE_POLICY_SEARCH',
        '{"query":"maternity leave duration","columns":["CHUNK_TEXT"],"limit":3}'
    )):results)) v
)
SELECT AI_COMPLETE('claude-sonnet-4-5',
    'Answer only from the context. If the answer is not there, reply exactly: NOT FOUND IN POLICY.\nContext:\n' || c ||
    '\nQuestion: How many weeks of maternity leave do I get?') AS answer
FROM ctx;

-- ---------------------------------------------------------------------
-- Q15. AI_COUNT_TOKENS: estimate prompt size before calling the LLM
-- Problem: Control cost. Check how many tokens the full policy context uses.
-- ---------------------------------------------------------------------
SELECT AI_COUNT_TOKENS('ai_complete', 'claude-sonnet-4-5', LISTAGG(v.value:CHUNK_TEXT::string, '\n')) AS context_tokens
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'LEAVE_POLICY_SEARCH',
    '{"query":"leave policy","columns":["CHUNK_TEXT"],"limit":5}'
)):results)) v;
