import json
import streamlit as st
from snowflake.snowpark.context import get_active_session

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
CORTEX_SEARCH_DATABASE = "CC_QUICKSTART_CORTEX_SEARCH_DOCS"
CORTEX_SEARCH_SCHEMA = "DATA"
CORTEX_SEARCH_SERVICE = "CC_SEARCH_SERVICE_CS"
SEARCH_SERVICE_FQN = f"{CORTEX_SEARCH_DATABASE}.{CORTEX_SEARCH_SCHEMA}.{CORTEX_SEARCH_SERVICE}"

COLUMNS = ["chunk", "chunk_index", "relative_path", "category"]
MODELS = [
    "llama3.1-70b",
    "llama3.1-8b",
    "snowflake-llama-3.3-70b",
    "claude-4-sonnet",
    "mistral-large2",
]
LINK_TTL_SECONDS = 3600
NO_INFO_MESSAGE = "There is no information to answer the question."

# Example question per category, shown when a question can't be answered
CATEGORY_EXAMPLES = {
    "Bike": "What maintenance does the premium bike need?",
    "Snow": "Which skis are best for deep powder?",
}

SUGGESTIONS = [
    "Is there a special lubricant for the premium bike?",
    "What maintenance does the bike need each season?",
    "Which accessories fit the mountain bike?",
]

st.set_page_config(page_title="Ask your documents", page_icon="❄️", layout="centered")

# ---------------------------------------------------------------------------
# Styling
# ---------------------------------------------------------------------------
st.markdown(
    """
    <style>
    @import url('https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@400;500;600;700;800&display=swap');

    :root {
        --ink: #0F2A3D;
        --ink-soft: #4C6475;
        --frost: #EAF4FA;
        --mist: #F6FAFC;
        --line: #D5E3EC;
        --blue: #1F8FD6;
        --blue-deep: #11567F;
    }

    html, body, [class*="css"], .stApp {
        font-family: 'Plus Jakarta Sans', sans-serif;
        color: var(--ink);
    }
    .stApp { background: var(--mist); }

    /* hide Streamlit chrome */
    #MainMenu, footer, header[data-testid="stHeader"] { visibility: hidden; height: 0; }
    .block-container { padding-top: 2.5rem; max-width: 780px; }

    /* hero */
    .hero {
        background: linear-gradient(135deg, var(--blue-deep) 0%, var(--blue) 100%);
        border-radius: 22px;
        padding: 2.2rem 2.2rem 2rem 2.2rem;
        color: #fff;
        margin-bottom: 1.4rem;
    }
    .hero h1 {
        font-size: 2rem; font-weight: 800; letter-spacing: -0.02em;
        margin: 0 0 .4rem 0; color: #fff;
    }
    .hero p { margin: 0; font-size: 1rem; opacity: .88; max-width: 34rem; }

    /* chat bubbles */
    [data-testid="stChatMessage"] {
        background: #fff;
        border: 1px solid var(--line);
        border-radius: 16px;
        padding: 1rem 1.2rem;
        margin-bottom: .8rem;
    }
    [data-testid="stChatMessage"]:has([data-testid="stChatMessageAvatarUser"]) {
        background: var(--frost);
        border-color: transparent;
    }

    /* suggestion buttons */
    div.stButton > button {
        width: 100%;
        text-align: left;
        background: #fff;
        color: var(--ink);
        border: 1px solid var(--line);
        border-radius: 12px;
        padding: .75rem 1rem;
        font-weight: 500;
        transition: border-color .15s ease, background .15s ease;
    }
    div.stButton > button:hover { border-color: var(--blue); background: var(--frost); color: var(--blue-deep); }
    div.stButton > button:focus-visible { outline: 2px solid var(--blue); outline-offset: 2px; }

    /* chat input */
    [data-testid="stChatInput"] { border-radius: 14px; border: 1px solid var(--line); }

    /* sources */
    [data-testid="stExpander"] { border: 1px solid var(--line); border-radius: 12px; background: var(--mist); }
    [data-testid="stExpander"] a { color: var(--blue-deep); font-weight: 600; text-decoration: none; }
    [data-testid="stExpander"] a:hover { text-decoration: underline; }

    /* sidebar */
    section[data-testid="stSidebar"] { background: #fff; border-right: 1px solid var(--line); }
    section[data-testid="stSidebar"] h3 { font-size: 1rem; font-weight: 700; }
    </style>
    """,
    unsafe_allow_html=True,
)

# ---------------------------------------------------------------------------
# Snowflake connections
# ---------------------------------------------------------------------------
session = get_active_session()


@st.cache_data(ttl=600)
def get_categories():
    rows = session.sql("select category from CC_QUICKSTART_CORTEX_SEARCH_DOCS.DATA.DOCS_CHUNKS_TABLE group by category").collect()
    return ["All"] + [row.CATEGORY for row in rows]

@st.cache_data(ttl=600)
def get_category_topics():
    """Map each category to the product names covered by its documents."""
    rows = session.sql(
        "select category, relative_path from CC_QUICKSTART_CORTEX_SEARCH_DOCS.DATA.DOCS_CHUNKS_TABLE "
        "group by category, relative_path order by category, relative_path"
    ).collect()
    topics = {}
    for row in rows:
        name = row.RELATIVE_PATH.rsplit(".", 1)[0].replace("_", " ")
        topics.setdefault(row.CATEGORY, []).append(name)
    return topics


def suggest_categories(category):
    """Build a follow-up message pointing the user to categories they can ask about."""
    topics = get_category_topics()
    if not topics:
        return ""
    lines = ["", "**Try asking about one of these categories:**"]
    for cat, products in topics.items():
        example = CATEGORY_EXAMPLES.get(cat)
        line = f"- **{cat}**: {', '.join(products)}"
        if example:
            line += f"  \n  _e.g. \"{example}\"_"
        lines.append(line)
    if category != "All":
        lines.append(f"\nYou searched only **{category}**. Choose another category or **All** in the sidebar.")
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# Core logic
# ---------------------------------------------------------------------------
def search_chunks(query, category, num_chunks):
    request = {"query": query, "columns": COLUMNS, "limit": num_chunks}
    if category != "All":
        request["filter"] = {"@eq": {"category": category}}
    row = session.sql(
        "select SNOWFLAKE.CORTEX.SEARCH_PREVIEW(?, ?) as RESPONSE",
        params=[SEARCH_SERVICE_FQN, json.dumps(request)],
    ).collect()[0]
    return json.loads(row["RESPONSE"])["results"]


def build_prompt(question, chunks):
    if not chunks:
        return f"Question: {question}\nAnswer:"

    context = "\n\n".join(item["chunk"] for item in chunks)
    return f"""
You are an expert assistant that extracts information from the CONTEXT provided
between <context> and </context> tags.
When answering the question between <question> and </question> tags,
be concise and do not hallucinate.
Only answer if you can extract the answer from the CONTEXT.
If the CONTEXT does not contain the information needed to answer the question,
reply with exactly this sentence and nothing else:
{NO_INFO_MESSAGE}
Do not mention the CONTEXT in your answer.
Do not mention or list any source file names or file paths in your answer.

<context>
{context}
</context>
<question>
{question}
</question>
Answer:
"""


def get_source_links(chunks):
    links = []
    for path in sorted({item["relative_path"] for item in chunks}):
        try:
            row = session.sql(
                "select GET_PRESIGNED_URL(@CC_QUICKSTART_CORTEX_SEARCH_DOCS.DATA.DOCS, ?, ?) as URL_LINK",
                params=[path, LINK_TTL_SECONDS],
            ).collect()[0]
            links.append((path, row["URL_LINK"]))
        except Exception:
            links.append((path, None))
    return links


def ask(question, model, use_docs, category, num_chunks):
    chunks = search_chunks(question, category, num_chunks) if use_docs else []
    prompt = build_prompt(question, chunks)

    result = session.sql(
        "select AI_COMPLETE(?, ?) as response",
        params=[model, prompt],
    ).collect()

    answer = result[0]["RESPONSE"]

    # Suggest categories when the model could not answer
    if NO_INFO_MESSAGE.lower() in answer.lower():
        return NO_INFO_MESSAGE + "\n" + suggest_categories(category), []

    # Source file names are not shown with the answer
    return answer, []


def render_sources(sources):
    if not sources:
        return
    with st.expander(f"Sources ({len(sources)})"):
        for path, url in sources:
            st.markdown(f"[{path}]({url})" if url else path)


# ---------------------------------------------------------------------------
# Sidebar
# ---------------------------------------------------------------------------
with st.sidebar:
    st.markdown("### Settings")
    use_docs = st.toggle("Answer from my documents", value=True)

    category = "All"
    if use_docs:
        category = st.selectbox("Product category", get_categories())

    model = st.selectbox("Model", MODELS)
    num_chunks = st.slider("Passages per answer", 1, 8, 3, disabled=not use_docs)

    if st.button("Clear conversation"):
        st.session_state.messages = []
        st.rerun()

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
if "messages" not in st.session_state:
    st.session_state.messages = []

pending = st.session_state.pop("pending_question", None)

if not st.session_state.messages and not pending:
    st.markdown(
        """
        <div class="hero">
            <h1>Ask your documents</h1>
            <p>Get short answers from your product manuals and guides.</p>
        </div>
        """,
        unsafe_allow_html=True,
    )
    for i, text in enumerate(SUGGESTIONS):
        if st.button(text, key=f"suggestion_{i}"):
            st.session_state.pending_question = text
            st.rerun()

for msg in st.session_state.messages:
    with st.chat_message(msg["role"]):
        st.markdown(msg["content"])
        if msg["role"] == "assistant":
            render_sources(msg.get("sources"))

question = st.chat_input("Ask a question about your documents") or pending

if question:
    st.session_state.messages.append({"role": "user", "content": question})
    with st.chat_message("user"):
        st.markdown(question)

    with st.chat_message("assistant"):
        with st.spinner("Searching your documents..." if use_docs else "Thinking..."):
            try:
                answer, sources = ask(question, model, use_docs, category, num_chunks)
            except Exception as exc:
                answer, sources = f"Something went wrong while answering: {exc}", []
        st.markdown(answer)
        render_sources(sources)

    st.session_state.messages.append(
        {"role": "assistant", "content": answer, "sources": sources}
    )