-- =====================================================================
-- Prompt-based questions for LEAVE_POLICY_SEARCH
-- Pattern: natural-language question -> Cortex Search (policy chunks)
--          [+ employee leave records + holiday calendar] -> AI_COMPLETE answer
-- All P1-P10 call ONE reusable procedure, ASK_LEAVE_POLICY, that uses the full AI_COMPLETE options:
--   * system prompt with grounding rules and a "not found" fallback
--   * model_parameters: temperature 0, max_tokens 1024, guardrails (Cortex Guard) on
--   * response_format: optional JSON schema for structured answers
--   * show_details: returns model name and token usage
-- =====================================================================
USE DATABASE RAG_PROJECT_DB;
USE SCHEMA DOCUMENTS;
USE WAREHOUSE COMPUTE_WH;

-- ---------------------------------------------------------------------
-- Setup: reusable RAG procedure
-- SEARCH_PREVIEW only accepts a constant request string, so the search runs
-- through EXECUTE IMMEDIATE. That is why this is a procedure, not a SQL function.
-- Employee data is looked up inside the procedure (session variables are limited
-- to 256 bytes, too small to pass leave records in).
-- Returns: {question, answer, sources, employee_id, model, usage}
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE ASK_LEAVE_POLICY(
    QUESTION         VARCHAR,                          -- employee question (goes into the prompt)
    SEARCH_TEXT      VARCHAR DEFAULT NULL,             -- optional search wording; defaults to QUESTION
    EMPLOYEE_ID      VARCHAR DEFAULT NULL,             -- optional: add this employee's profile and leave records
    INCLUDE_HOLIDAYS BOOLEAN DEFAULT FALSE,            -- optional: add the 2026 holiday calendar
    INSTRUCTIONS     VARCHAR DEFAULT '',               -- extra task-specific instructions
    NUM_CHUNKS       NUMBER  DEFAULT 3,                -- policy chunks to retrieve (the policy has 5)
    RESPONSE_FORMAT  OBJECT  DEFAULT NULL,             -- optional JSON schema for structured output
    MODEL            VARCHAR DEFAULT 'claude-sonnet-4-5'
)
RETURNS VARIANT
LANGUAGE SQL
AS
$$
DECLARE
    req       VARCHAR;
    ctx       VARCHAR;
    sources   ARRAY;
    emp_ctx   VARCHAR DEFAULT '';
    hol_ctx   VARCHAR DEFAULT '';
    prompt    VARCHAR;
    details   VARIANT;
    answer    VARIANT;
    res       RESULTSET;
BEGIN
    -- 1. Search the policy (SEARCH_PREVIEW needs a constant string, so run it dynamically)
    req := TO_JSON(OBJECT_CONSTRUCT(
        'query',   COALESCE(SEARCH_TEXT, QUESTION),
        'columns', ARRAY_CONSTRUCT('CHUNK_ID', 'FILE_NAME', 'CHUNK_TEXT'),
        'limit',   NUM_CHUNKS));

    res := (EXECUTE IMMEDIATE
        'SELECT LISTAGG(v.value:CHUNK_TEXT::string, '' --- '') AS c,
                ARRAY_UNIQUE_AGG(v.value:FILE_NAME::string) AS s
         FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
             ''RAG_PROJECT_DB.DOCUMENTS.LEAVE_POLICY_SEARCH'', ''' || REPLACE(req, '''', '''''') || ''')):results)) v');
    LET cur CURSOR FOR res;
    OPEN cur;
    FETCH cur INTO ctx, sources;
    CLOSE cur;

    -- 2. Optional employee context: profile + every leave request (bind variable, no SQL injection)
    IF (EMPLOYEE_ID IS NOT NULL) THEN
        SELECT 'Employee: ' || ANY_VALUE(e.EMPLOYEE_NAME) || ' (' || ANY_VALUE(e.EMPLOYEE_ID) || '), '
               || ANY_VALUE(e.DEPARTMENT) || ', manager ' || ANY_VALUE(e.MANAGER_NAME)
               || ', joined ' || ANY_VALUE(e.JOINING_DATE) || CHR(10) || 'Leave requests:' || CHR(10)
               || COALESCE(LISTAGG(r.REQUEST_ID || ': ' || r.LEAVE_TYPE || ' ' || r.START_DATE || ' to ' || r.END_DATE
                                   || ', ' || r.DAYS || ' days, ' || r.STATUS || ' (' || r.REASON || ')', '\n')
                           WITHIN GROUP (ORDER BY r.START_DATE), '(none)')
          INTO :emp_ctx
          FROM RAG_PROJECT_DB.DOCUMENTS.EMPLOYEES e
          LEFT JOIN RAG_PROJECT_DB.DOCUMENTS.LEAVE_REQUESTS r ON r.EMPLOYEE_ID = e.EMPLOYEE_ID
         WHERE e.EMPLOYEE_ID = :EMPLOYEE_ID;
        emp_ctx := 'EMPLOYEE RECORDS:' || CHR(10) || COALESCE(emp_ctx, 'No employee found with ID ' || EMPLOYEE_ID) || CHR(10);
    END IF;

    -- 3. Optional holiday calendar
    IF (INCLUDE_HOLIDAYS) THEN
        SELECT LISTAGG(HOLIDAY_DATE || ' (' || DAYNAME(HOLIDAY_DATE) || ') ' || HOLIDAY_NAME, '\n')
                   WITHIN GROUP (ORDER BY HOLIDAY_DATE)
          INTO :hol_ctx
          FROM RAG_PROJECT_DB.DOCUMENTS.HOLIDAYS;
        hol_ctx := 'PUBLIC HOLIDAYS 2026:' || CHR(10) || hol_ctx || CHR(10);
    END IF;

    -- 4. Build the prompt: system role + rules + task instructions + context + question
    prompt := 'SYSTEM: You are an HR leave-policy assistant. '
           || 'Answer ONLY from the policy, employee records and holiday list below. '
           || 'If the answer is not there, say: "Sorry, this is not covered in the leave policy. Please contact HR." '
           || 'Never invent rules, numbers or salary calculations. '
           || COALESCE(INSTRUCTIONS, '') || CHR(10)
           || 'POLICY:' || CHR(10) || COALESCE(ctx, '(no results)') || CHR(10)
           || emp_ctx || hol_ctx
           || 'QUESTION: ' || QUESTION;

    -- 5. Call AI_COMPLETE with full options: model_parameters, optional response_format, show_details
    IF (RESPONSE_FORMAT IS NULL) THEN
        details := AI_COMPLETE(
            model            => :MODEL,
            prompt           => :prompt,
            model_parameters => {'temperature': 0, 'max_tokens': 1024, 'guardrails': TRUE},
            show_details     => TRUE);
        answer := details:choices[0]:messages;
    ELSE
        details := AI_COMPLETE(
            model            => :MODEL,
            prompt           => :prompt,
            model_parameters => {'temperature': 0, 'max_tokens': 1024, 'guardrails': TRUE},
            response_format  => :RESPONSE_FORMAT,
            show_details     => TRUE);
        answer := details:structured_output[0]:raw_message;
        answer := COALESCE(answer, details:structured_output);
    END IF;

    RETURN OBJECT_CONSTRUCT(
        'question',    QUESTION,
        'answer',      answer,
        'sources',     sources,
        'employee_id', EMPLOYEE_ID,
        'model',       details:model,
        'usage',       details:usage);
END;
$$;

-- ---------------------------------------------------------------------
-- P1. Annual entitlement
-- Problem: HR receives the same "how many leave days do I get?" question from every
--          new joiner. Answer it instantly from the policy.
-- ---------------------------------------------------------------------
CALL ASK_LEAVE_POLICY(
    QUESTION => 'How many leave days do I get in a year, and what types of leave are there?');

-- ---------------------------------------------------------------------
-- P2. Personal leave balance  -- structured JSON output
-- Problem: Employees email HR to ask how much leave they have left. Work it out from
--          their real requests using the policy rules (only APPROVED and TAKEN count).
-- ---------------------------------------------------------------------
CALL ASK_LEAVE_POLICY(
    QUESTION        => 'How many leave days do I have left this year?',
    SEARCH_TEXT     => 'annual entitlement 24 days which statuses are deducted approved taken pending rejected',
    EMPLOYEE_ID     => 'E1001',
    INSTRUCTIONS    => 'Entitlement minus APPROVED and TAKEN days = remaining. Show PENDING days separately.',
    RESPONSE_FORMAT => {'type': 'json', 'schema': {'type': 'object',
        'properties': {'employee_name': {'type': 'string'}, 'entitlement_days': {'type': 'number'},
                       'used_days': {'type': 'number'}, 'pending_days': {'type': 'number'},
                       'remaining_days': {'type': 'number'}, 'explanation': {'type': 'string'}},
        'required': ['employee_name', 'entitlement_days', 'used_days', 'pending_days', 'remaining_days', 'explanation']}});

-- ---------------------------------------------------------------------
-- P3. Leave over a public holiday
-- Problem: Employees are unsure whether Diwali inside their leave period is deducted,
--          which leads to wrong balances and disputes.
-- ---------------------------------------------------------------------
CALL ASK_LEAVE_POLICY(
    QUESTION         => 'I want leave from 6 to 10 November 2026. How many days will be deducted from my balance?',
    SEARCH_TEXT      => 'public holiday excluded from chargeable leave days weekend',
    INCLUDE_HOLIDAYS => TRUE,
    INSTRUCTIONS     => 'List each date with its weekday, mark holidays, and state clearly any rule the policy leaves open (e.g. weekends).');

-- ---------------------------------------------------------------------
-- P4. Year-end carry forward
-- Problem: In December, HR is flooded with questions about unused leave. Explain what
--          a specific employee can carry forward and what will lapse.
-- ---------------------------------------------------------------------
CALL ASK_LEAVE_POLICY(
    QUESTION     => 'If I do not take any more leave this year, how many days will I carry forward and how many will lapse?',
    SEARCH_TEXT  => 'carry forward maximum unused days lapse year end entitlement',
    EMPLOYEE_ID  => 'E1002',
    INSTRUCTIONS => 'Use only APPROVED and TAKEN requests as used leave. Show the calculation step by step.');

-- ---------------------------------------------------------------------
-- P5. Request that exceeds the entitlement
-- Problem: Employees book long leave without knowing it goes beyond their allowance.
--          The assistant must warn them and send salary questions to HR/payroll.
-- ---------------------------------------------------------------------
CALL ASK_LEAVE_POLICY(
    QUESTION     => 'Can I take 20 more days of planned leave in December?',
    SEARCH_TEXT  => 'request exceeds available leave entitlement warning salary deduction unpaid',
    EMPLOYEE_ID  => 'E1001',
    INSTRUCTIONS => 'Compare the request with the remaining balance. If it exceeds the entitlement, warn clearly. Do not calculate salary deductions.');

-- ---------------------------------------------------------------------
-- P6. Pending request status
-- Problem: Employees don't know whether a pending request already reduces their balance,
--          so they over- or under-plan their leave.
-- ---------------------------------------------------------------------
CALL ASK_LEAVE_POLICY(
    QUESTION     => 'My November request is still pending. Has it already been deducted from my balance?',
    SEARCH_TEXT  => 'pending requests not deducted until approved rejected',
    EMPLOYEE_ID  => 'E1001');

-- ---------------------------------------------------------------------
-- P7. Data privacy and access  -- structured JSON output
-- Problem: Managers ask what leave data they are allowed to see. Give the access rules
--          per role so the app can enforce them.
-- ---------------------------------------------------------------------
CALL ASK_LEAVE_POLICY(
    QUESTION        => 'Who is allowed to see employee leave information?',
    SEARCH_TEXT     => 'privacy access employees managers HR role controls',
    RESPONSE_FORMAT => {'type': 'json', 'schema': {'type': 'object',
        'properties': {'access_rules': {'type': 'array', 'items': {'type': 'object',
            'properties': {'role': {'type': 'string'}, 'can_access': {'type': 'string'}},
            'required': ['role', 'can_access']}},
            'security_notes': {'type': 'string'}},
        'required': ['access_rules', 'security_notes']}});

-- ---------------------------------------------------------------------
-- P8. Upcoming holidays for planning
-- Problem: Employees want to plan long weekends. List the remaining 2026 holidays and
--          explain how they affect leave.
-- ---------------------------------------------------------------------
CALL ASK_LEAVE_POLICY(
    QUESTION         => 'Which public holidays are left after October 2026, and could I combine any with leave for a long weekend?',
    SEARCH_TEXT      => 'public holidays not deducted from leave balance',
    INCLUDE_HOLIDAYS => TRUE,
    INSTRUCTIONS     => 'Use the weekday shown for each holiday.');

-- ---------------------------------------------------------------------
-- P9. Multilingual support (Hindi)
-- Problem: Not every employee is comfortable with English. Answer a question asked in
--          Hindi, in Hindi.
-- ---------------------------------------------------------------------
SET question_hi = 'साल के अंत में कितनी छुट्टियाँ आगे ले जा सकते हैं?';
SET question_en = (SELECT AI_TRANSLATE($question_hi, 'hi', 'en'));
CALL ASK_LEAVE_POLICY(
    QUESTION     => $question_hi,
    SEARCH_TEXT  => $question_en,
    INSTRUCTIONS => 'Answer in Hindi.');

-- ---------------------------------------------------------------------
-- P10. Out-of-scope question (hallucination guardrail)
-- Problem: An HR bot that invents leave rules creates legal and payroll risk.
--          When the policy doesn't cover something (maternity leave), it must say so.
-- ---------------------------------------------------------------------
CALL ASK_LEAVE_POLICY(
    QUESTION => 'How many weeks of paid maternity leave am I entitled to?');

-- ---------------------------------------------------------------------
-- Optional: read one field from the last CALL result, e.g. the answer only
-- ---------------------------------------------------------------------
-- SELECT $1:answer, $1:sources, $1:usage:total_tokens FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));
