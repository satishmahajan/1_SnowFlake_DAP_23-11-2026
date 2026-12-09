-- =====================================================================
-- Prompt-based questions for CC_SEARCH_SERVICE_CS
-- Pattern: natural-language question -> Cortex Search (top chunks) -> AI_COMPLETE answer
-- All P1-P10 call ONE reusable procedure, ASK_DOCS, that uses the full AI_COMPLETE options:
--   * system prompt with grounding rules and a "not found" fallback
--   * model_parameters: temperature 0, max_tokens 1024, guardrails (Cortex Guard) on
--   * response_format: optional JSON schema for structured answers
--   * returns only the answer (no question/sources/model/usage metadata)
-- Categories available: 'Bike', 'Snow'
-- =====================================================================
USE DATABASE CC_QUICKSTART_CORTEX_SEARCH_DOCS;
USE SCHEMA DATA;
USE WAREHOUSE COMPUTE_WH;

-- ---------------------------------------------------------------------
-- Setup: reusable RAG procedure
-- SEARCH_PREVIEW only accepts a constant request string, so the search runs
-- through EXECUTE IMMEDIATE. That is why this is a procedure, not a SQL function.
-- Returns: the answer only (text, or a JSON object when RESPONSE_FORMAT is set)
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE ASK_DOCS(
    QUESTION        VARCHAR,                          -- customer question (goes into the prompt)
    SEARCH_TEXT     VARCHAR DEFAULT NULL,             -- optional search wording; defaults to QUESTION
    CATEGORY        VARCHAR DEFAULT NULL,             -- optional filter: 'Bike' or 'Snow'
    INSTRUCTIONS    VARCHAR DEFAULT '',               -- extra task-specific instructions
    NUM_CHUNKS      NUMBER  DEFAULT 5,                -- how many chunks to retrieve
    RESPONSE_FORMAT OBJECT  DEFAULT NULL,             -- optional JSON schema for structured output
    MODEL           VARCHAR DEFAULT 'claude-sonnet-4-5'
)
RETURNS VARIANT
LANGUAGE SQL
AS
$$
DECLARE
    req      VARCHAR;
    ctx      VARCHAR;
    sources  ARRAY;
    prompt   VARCHAR;
    details  VARIANT;
    answer   VARIANT;
    res      RESULTSET;
BEGIN
    -- 1. Build the Cortex Search request (SEARCH_PREVIEW needs a constant string, so run it dynamically)
    req := TO_JSON(OBJECT_CONSTRUCT(
        'query',   COALESCE(SEARCH_TEXT, QUESTION),
        'columns', ARRAY_CONSTRUCT('chunk', 'relative_path'),
        'limit',   NUM_CHUNKS,
        'filter',  IFF(CATEGORY IS NULL, NULL, OBJECT_CONSTRUCT('@eq', OBJECT_CONSTRUCT('category', CATEGORY)))));

    res := (EXECUTE IMMEDIATE
        'SELECT LISTAGG(v.value:relative_path::string || '': '' || v.value:chunk::string, '' --- '') AS c,
                ARRAY_UNIQUE_AGG(v.value:relative_path::string) AS s
         FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
             ''CC_QUICKSTART_CORTEX_SEARCH_DOCS.DATA.CC_SEARCH_SERVICE_CS'', ''' || REPLACE(req, '''', '''''') || ''')):results)) v');
    LET cur CURSOR FOR res;
    OPEN cur;
    FETCH cur INTO ctx, sources;
    CLOSE cur;

    -- 2. Build the prompt: system role + rules + task instructions + context + question
    prompt := 'SYSTEM: You are a helpful product assistant for a bike and ski retailer. '
           || 'Answer ONLY from the context below and cite the source document names. '
           || 'If the answer is not in the context, say: "Sorry, I could not find that in our product documents." '
           || COALESCE(INSTRUCTIONS, '') || CHR(10)
           || 'CONTEXT:' || CHR(10) || COALESCE(ctx, '(no results)') || CHR(10)
           || 'QUESTION: ' || QUESTION;

    -- 3. Call AI_COMPLETE with full options: model_parameters, optional response_format, show_details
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

    RETURN answer;
END;
$$;

-- ---------------------------------------------------------------------
-- P1. Product recommendation for a beginner skier
-- Problem: New customers often leave without buying because they don't know which ski
--          fits their skill level. Recommend a ski for a beginner from the catalog.
-- Note: the search uses skill-level keywords instead of the customer's wording, so it
--       retrieves the "skill level" section of every ski guide.
-- ---------------------------------------------------------------------
CALL ASK_DOCS(
    QUESTION     => 'I am a beginner skier. Which ski should I buy and why?',
    SEARCH_TEXT  => 'ski skill level beginner intermediate advanced expert',
    CATEGORY     => 'Snow',
    INSTRUCTIONS => 'For each ski, state the skill level it is designed for. Then recommend the best option for a beginner, or say clearly that no ski is documented for beginners.',
    NUM_CHUNKS   => 8);

-- ---------------------------------------------------------------------
-- P2. Pre-sales technical question (road bike)  -- structured JSON output
-- Problem: Sales reps get detailed questions about components and have to dig through
--          PDFs. Give an instant, accurate answer about the Xtreme Road Bike 105 SL.
-- ---------------------------------------------------------------------
CALL ASK_DOCS(
    QUESTION        => 'What groupset, frame material and wheels does the Xtreme Road Bike 105 SL have?',
    CATEGORY        => 'Bike',
    INSTRUCTIONS    => 'Use "not specified" for any field missing from the context.',
    RESPONSE_FORMAT => {'type': 'json', 'schema': {'type': 'object',
        'properties': {'groupset': {'type': 'string'}, 'frame_material': {'type': 'string'},
                       'wheels': {'type': 'string'}, 'source': {'type': 'string'}},
        'required': ['groupset', 'frame_material', 'wheels', 'source']}});

-- ---------------------------------------------------------------------
-- P3. Child safety question
-- Problem: Parents contact support to check if a bike is safe and right for their child's age.
--          Wrong answers are a liability risk, so the answer must come from the manual.
-- ---------------------------------------------------------------------
CALL ASK_DOCS(
    QUESTION     => 'Is the Mondracer Infant Bike safe for a 3-year-old, and what safety features does it have?',
    INSTRUCTIONS => 'Do not guess about safety or age suitability; if the age range is not documented, say so and advise contacting support.');

-- ---------------------------------------------------------------------
-- P4. Maintenance self-service
-- Problem: Many support tickets are routine maintenance questions. Let customers help
--          themselves with step-by-step care instructions to cut ticket volume.
-- ---------------------------------------------------------------------
CALL ASK_DOCS(
    QUESTION     => 'How often should I service my bike and what are the maintenance steps?',
    CATEGORY     => 'Bike',
    INSTRUCTIONS => 'Answer as numbered steps grouped by frequency (before each ride, after each ride, periodic).',
    NUM_CHUNKS   => 6);

-- ---------------------------------------------------------------------
-- P5. Product comparison to help decide  -- structured JSON output
-- Problem: Customers comparing two products often abandon the purchase. Give a clear
--          side-by-side comparison of the Carver and OutPiste skis.
-- ---------------------------------------------------------------------
CALL ASK_DOCS(
    QUESTION        => 'Compare Carver Skis and OutPiste Skis. Which is better for groomed runs vs. deep powder?',
    CATEGORY        => 'Snow',
    NUM_CHUNKS      => 8,
    RESPONSE_FORMAT => {'type': 'json', 'schema': {'type': 'object',
        'properties': {
            'comparison': {'type': 'array', 'items': {'type': 'object',
                'properties': {'feature': {'type': 'string'}, 'carver': {'type': 'string'}, 'outpiste': {'type': 'string'}},
                'required': ['feature', 'carver', 'outpiste']}},
            'best_for_groomed_runs': {'type': 'string'},
            'best_for_deep_powder':  {'type': 'string'}},
        'required': ['comparison', 'best_for_groomed_runs', 'best_for_deep_powder']}});

-- ---------------------------------------------------------------------
-- P6. Boot sizing and fit
-- Problem: Wrong boot sizes drive costly returns. Help customers choose the right size
--          and flex of TDBootz boots before they buy.
-- ---------------------------------------------------------------------
CALL ASK_DOCS(
    QUESTION     => 'How do I choose the right size and flex for the TDBootz Special ski boots?',
    CATEGORY     => 'Snow',
    INSTRUCTIONS => 'Give practical fitting advice with separate sections for size and flex.');

-- ---------------------------------------------------------------------
-- P7. Terrain suitability (downhill bike)
-- Problem: Customers buy the wrong bike for their riding style and then return it.
--          Explain what terrain and rider level the Ultimate Downhill Bike is built for.
-- ---------------------------------------------------------------------
CALL ASK_DOCS(
    QUESTION     => 'What terrain and rider level is the Ultimate Downhill Bike designed for? Is it good for city commuting?',
    CATEGORY     => 'Bike',
    INSTRUCTIONS => 'Be honest if the product is not suited to the use case.');

-- ---------------------------------------------------------------------
-- P8. Warranty and returns policy  -- structured JSON output
-- Problem: Agents give inconsistent answers about warranty coverage. Return the policy
--          exactly as written in the documents, or state clearly that it isn't documented.
-- ---------------------------------------------------------------------
CALL ASK_DOCS(
    QUESTION        => 'What does the warranty cover and how long does it last?',
    RESPONSE_FORMAT => {'type': 'json', 'schema': {'type': 'object',
        'properties': {'warranties': {'type': 'array', 'items': {'type': 'object',
            'properties': {'product': {'type': 'string'}, 'duration': {'type': 'string'},
                           'coverage': {'type': 'string'}, 'source': {'type': 'string'}},
            'required': ['product', 'duration', 'coverage', 'source']}}},
        'required': ['warranties']}});

-- ---------------------------------------------------------------------
-- P9. Multilingual customer support
-- Problem: The company is expanding into Spanish-speaking markets but the manuals are only
--          in English. Answer a question asked in Spanish, in Spanish.
-- ---------------------------------------------------------------------
SET question_es = '¿Qué esquí es mejor para competir a alta velocidad?';
SET question_en = (SELECT AI_TRANSLATE($question_es, 'es', 'en'));
CALL ASK_DOCS(
    QUESTION     => $question_es,
    SEARCH_TEXT  => $question_en,
    INSTRUCTIONS => 'Answer in Spanish.');

-- ---------------------------------------------------------------------
-- P10. Out-of-scope question (hallucination guardrail)
-- Problem: A chatbot that invents product details damages trust and creates legal risk.
--          When asked about a product the company doesn't sell, it must refuse politely.
-- ---------------------------------------------------------------------
CALL ASK_DOCS(
    QUESTION   => 'What is the role of snowflake SAAS?',
    NUM_CHUNKS => 3);

-- ---------------------------------------------------------------------
-- Optional: read one field from the last CALL result, e.g. the answer only
-- ---------------------------------------------------------------------
-- SELECT $1:answer, $1:sources, $1:usage:total_tokens FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));
