-- =====================================================================
-- Test queries for CC_SEARCH_SERVICE_CS
-- Service : CC_QUICKSTART_CORTEX_SEARCH_DOCS.DATA.CC_SEARCH_SERVICE_CS
-- Columns : CHUNK (search), CHUNK_INDEX, RELATIVE_PATH, FILE_URL, CATEGORY (filter)
-- Categories: 'Bike', 'Snow'
-- =====================================================================
USE DATABASE CC_QUICKSTART_CORTEX_SEARCH_DOCS;
USE SCHEMA DATA;
USE WAREHOUSE COMPUTE_WH;

-- ---------------------------------------------------------------------
-- Q1. Basic semantic search (no filter)
-- Problem: A customer asks 'Which skis are best for racing?' without naming a category. Find the most relevant passages across ALL product manuals.
-- ---------------------------------------------------------------------
SELECT v.value:relative_path::string AS doc,
       v.value:chunk::string         AS chunk
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'CC_SEARCH_SERVICE_CS',   -- name of search service
    '{"query":"What skis are best for racing?","columns":["chunk","relative_path","category"],"limit":5}'    --- Top K
)):results)) v;

-- ---------------------------------------------------------------------
-- Q2. Search filtered by category = Bike
-- Problem: A bike shop agent needs information on frame material and brakes. Search ONLY bike manuals so ski documents don't show up in the results.
-- ---------------------------------------------------------------------
SELECT v.value:relative_path::string AS doc,
       v.value:chunk::string         AS chunk
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'CC_SEARCH_SERVICE_CS',
    '{"query":"frame material and brakes","columns":["chunk","relative_path"],"filter":{"@eq":{"category":"Bike"}},"limit":5}'
)):results)) v;

-- ---------------------------------------------------------------------
-- Q3. RAG answer with AI_COMPLETE (Snow category)
-- Problem: A customer wants to know the flex rating and sizes of the TDBootz ski boots. Give them a short, grounded answer built from the Snow documents (RAG).
-- ---------------------------------------------------------------------
WITH ctx AS (
    SELECT LISTAGG(v.value:chunk::string, '\n---\n') AS c
    FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
        'CC_SEARCH_SERVICE_CS',
        '{"query":"ski boots flex and sizing","columns":["chunk"],"filter":{"@eq":{"category":"Snow"}},"limit":4}'
    )):results)) v
)
SELECT AI_COMPLETE('claude-sonnet-4-5',
    'Answer using only the context. If not found, say so.\nContext:\n' || c ||
    '\nQuestion: What flex rating and sizes do the TDBootz ski boots have?') AS answer
FROM ctx;

-- ---------------------------------------------------------------------
-- Q4. RAG answer for a kids' bike question
-- Problem: A parent asks what age the Mondracer infant bike is for and how safe it is. Answer in plain language using only the product manual.
-- ---------------------------------------------------------------------
WITH ctx AS (
    SELECT LISTAGG(v.value:chunk::string, '\n---\n') AS c
    FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
        'CC_SEARCH_SERVICE_CS',
        '{"query":"infant bike age range safety","columns":["chunk"],"limit":4}'
    )):results)) v
)
SELECT AI_COMPLETE('claude-sonnet-4-5',
    'Answer using only the context.\nContext:\n' || c ||
    '\nQuestion: What age is the Mondracer infant bike for and what safety features does it have?') AS answer
FROM ctx;

-- ---------------------------------------------------------------------
-- Q5. AI_SUMMARIZE_AGG: summarize all retrieved chunks for a topic
-- Problem: The support team wants one short summary of the care and maintenance guidance spread across all manuals.
-- ---------------------------------------------------------------------
SELECT AI_SUMMARIZE_AGG(v.value:chunk::string) AS summary
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'CC_SEARCH_SERVICE_CS',
    '{"query":"maintenance and care instructions","columns":["chunk"],"limit":8}'
)):results)) v;

-- ---------------------------------------------------------------------
-- Q6. AI_CLASSIFY: classify each retrieved chunk by content type
-- Problem: The content team wants to know what kind of information each manual section contains (specs, safety, maintenance, warranty, marketing) so they can find gaps.
-- ---------------------------------------------------------------------
SELECT v.value:relative_path::string AS doc,
       AI_CLASSIFY(v.value:chunk::string,
           ['specifications', 'safety', 'maintenance', 'warranty', 'marketing'])['labels'][0]::string AS content_type,
       LEFT(v.value:chunk::string, 150) AS preview
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'CC_SEARCH_SERVICE_CS',
    '{"query":"product features","columns":["chunk","relative_path"],"limit":8}'
)):results)) v;

-- ---------------------------------------------------------------------
-- Q7. AI_EXTRACT: pull structured specs from retrieved chunks
-- Problem: The catalog team needs product name, price, weight and material pulled out of the unstructured manuals into structured fields.
-- ---------------------------------------------------------------------
SELECT v.value:relative_path::string AS doc,
       AI_EXTRACT(
           text => v.value:chunk::string,
           responseFormat => {'product_name': 'What is the product name?',
                              'price': 'What is the price?',
                              'weight': 'What is the weight?',
                              'material': 'What material is it made of?'}
       ) AS extracted
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'CC_SEARCH_SERVICE_CS',
    '{"query":"price weight material specifications","columns":["chunk","relative_path"],"limit":5}'
)):results)) v;

-- ---------------------------------------------------------------------
-- Q8. AI_FILTER: keep only chunks that really answer the question
-- Problem: Search can return loosely related passages. Keep only the chunks that really describe off-piste or powder skis before showing them to a customer.
-- ---------------------------------------------------------------------
SELECT v.value:relative_path::string AS doc,
       v.value:chunk::string         AS chunk
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'CC_SEARCH_SERVICE_CS',
    '{"query":"off-piste skiing in deep powder","columns":["chunk","relative_path"],"limit":10}'
)):results)) v
WHERE AI_FILTER(PROMPT('Does this text describe skis suited for off-piste or powder skiing? {0}', v.value:chunk::string));

-- ---------------------------------------------------------------------
-- Q9. AI_SENTIMENT: tone of the marketing text in retrieved chunks
-- Problem: Marketing wants to check the tone of the product descriptions about road performance: positive, neutral or negative.
-- ---------------------------------------------------------------------
SELECT v.value:relative_path::string AS doc,
       AI_SENTIMENT(v.value:chunk::string) AS sentiment,
       LEFT(v.value:chunk::string, 150) AS preview
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'CC_SEARCH_SERVICE_CS',
    '{"query":"performance and experience on the road","columns":["chunk","relative_path"],"limit":5}'
)):results)) v;

-- ---------------------------------------------------------------------
-- Q10. AI_TRANSLATE: answer a question in another language
-- Problem: The company sells in Spain and Germany. Answer a question about the Xtreme Road Bike 105 SL components and give it in English, Spanish and German.
-- ---------------------------------------------------------------------
WITH ctx AS (
    SELECT LISTAGG(v.value:chunk::string, '\n---\n') AS c
    FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
        'CC_SEARCH_SERVICE_CS',
        '{"query":"Xtreme Road Bike 105 SL components","columns":["chunk"],"limit":4}'
    )):results)) v
),
ans AS (
    SELECT AI_COMPLETE('claude-sonnet-4-5',
        'Answer briefly using only the context.\nContext:\n' || c ||
        '\nQuestion: What components does the Xtreme Road Bike 105 SL use?') AS en
    FROM ctx
)
SELECT en,
       AI_TRANSLATE(en, 'en', 'es') AS spanish,
       AI_TRANSLATE(en, 'en', 'de') AS german
FROM ans;

-- ---------------------------------------------------------------------
-- Q11. Multilingual query: translate the user question to English, then search
-- Problem: A Spanish-speaking customer asks which skis suit beginners. The documents are in English, so translate the question before searching.
-- ---------------------------------------------------------------------
SET q_en = (SELECT AI_TRANSLATE('¿Qué esquís son mejores para principiantes?', 'es', 'en'));
SELECT $q_en AS translated_query,
       v.value:relative_path::string AS doc,
       LEFT(v.value:chunk::string, 200) AS chunk
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'CC_SEARCH_SERVICE_CS',
    '{"query":"' || $q_en || '","columns":["chunk","relative_path"],"limit":5}'
)):results)) v;

-- ---------------------------------------------------------------------
-- Q12. Compare two products (RAG across both categories)
-- Problem: A customer can't decide between Carver and RacingFast skis. Build a side-by-side comparison from the specification guides.
-- ---------------------------------------------------------------------
WITH ctx AS (
    SELECT LISTAGG(v.value:relative_path::string || ': ' || v.value:chunk::string, '\n---\n') AS c
    FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
        'CC_SEARCH_SERVICE_CS',
        '{"query":"Carver skis vs RacingFast skis","columns":["chunk","relative_path"],"filter":{"@eq":{"category":"Snow"}},"limit":8}'
    )):results)) v
)
SELECT AI_COMPLETE('claude-sonnet-4-5',
    'Using only the context, compare Carver Skis and RacingFast Skis in a short table (use case, length, key features).\nContext:\n' || c) AS comparison
FROM ctx;

-- ---------------------------------------------------------------------
-- Q13. AI_SIMILARITY: score how relevant each result is to the question
-- Problem: Check search quality: how closely does each returned chunk match the question 'How do I adjust the bike seat height?'
-- ---------------------------------------------------------------------
SELECT v.value:relative_path::string AS doc,
       AI_SIMILARITY('How do I adjust the bike seat height?', v.value:chunk::string) AS similarity,
       LEFT(v.value:chunk::string, 150) AS preview
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'CC_SEARCH_SERVICE_CS',
    '{"query":"adjust seat height","columns":["chunk","relative_path"],"filter":{"@eq":{"category":"Bike"}},"limit":5}'
)):results)) v
ORDER BY similarity DESC;

-- ---------------------------------------------------------------------
-- Q14. Negative test: question not covered by the docs (should say "not found")
-- Problem: Guard against made-up answers. When asked about a product that isn't in the documents (an electric scooter), the assistant must say it wasn't found instead of inventing one.
-- ---------------------------------------------------------------------
WITH ctx AS (
    SELECT LISTAGG(v.value:chunk::string, '\n---\n') AS c
    FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
        'CC_SEARCH_SERVICE_CS',
        '{"query":"electric scooter battery range","columns":["chunk"],"limit":3}'
    )):results)) v
)
SELECT AI_COMPLETE('claude-sonnet-4-5',
    'Answer only from the context. If the answer is not there, reply exactly: NOT FOUND IN DOCUMENTS.\nContext:\n' || c ||
    '\nQuestion: What is the battery range of the electric scooter?') AS answer
FROM ctx;

-- ---------------------------------------------------------------------
-- Q15. AI_COUNT_TOKENS: estimate prompt size before calling the LLM
-- Problem: Control cost and context size. Estimate how many tokens the retrieved context will use before sending it to the LLM.
-- ---------------------------------------------------------------------
SELECT AI_COUNT_TOKENS('ai_complete', 'claude-sonnet-4-5', LISTAGG(v.value:chunk::string, '\n')) AS context_tokens
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW(
    'CC_SEARCH_SERVICE_CS',
    '{"query":"bike user guide","columns":["chunk"],"limit":10}'
)):results)) v;
