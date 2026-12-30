# Omnichannel RAG Customer Support AI Agent (n8n + Supabase + Gemini)

A production-ready, omnichannel Retrieval-Augmented Generation (RAG) customer support agent built with **n8n**, **Supabase (pgvector)**, and **Google Gemini**. It supports **Web, Telegram, and WhatsApp** payloads through a unified webhook, retrieves grounded answers from a vector knowledge base with source citations, enforces strict JSON output, and automatically escalates unanswerable or sensitive queries to a human team via **Gmail**.

---

## Architecture Overview

The system is split into two decoupled n8n workflows:

1. **Knowledge Ingestion (`RAG_01_Knowledge_Ingestion`)**
   - Accepts document uploads via an n8n Form trigger.
   - Extracts binary document content, preserves source filename metadata (`metadata.source`), splits text into chunks, generates `3072`-dimensional embeddings with Google Gemini, and stores vectors in Supabase (`public.documents`).

2. **Omnichannel Support Agent (`RAG_02_Support_Agent`)**
   - Receives incoming messages via a `POST` webhook and normalizes channel-specific fields (`channel`, `message`, `sessionId`, `userId`, `timestamp`).
   - Calls the Supabase Vector Store tool before answering, using conversation memory per session.
   - Runs a JavaScript post-processing node to strip any markdown code fences, parse clean JSON, and guarantee `sources: []` on escalation.
   - Branches on `escalate`:
     - **`true`:** Sends a formatted escalation alert email via **Gmail**, then returns the structured JSON response via `Respond to Webhook`.
     - **`false`:** Returns the grounded answer and cited source filenames directly via `Respond to Webhook`.

```mermaid
flowchart LR
    subgraph Ingestion["RAG_01_Knowledge_Ingestion"]
        F[Form Trigger] --> L[Default Data Loader<br/>metadata.source]
        L --> E1[Gemini Embeddings<br/>3072-dim]
        E1 --> DB[(Supabase pgvector<br/>public.documents)]
    end

    subgraph Agent["RAG_02_Support_Agent"]
        W[POST Webhook] --> N[Normalize Channel Payload]
        N --> A[Support RAG Agent<br/>Gemini + Memory]
        A <--> V[Supabase Vector Store Tool]
        V <--> DB
        A --> C[Code Node<br/>Clean JSON & Source Guard]
        C --> IF{escalate == true?}
        IF -- true --> G[Gmail Alert] --> R1[Respond to Webhook]
        IF -- false --> R2[Respond to Webhook]
    end
```

---

## Screenshots

| Workflow / View | Preview |
|---|---|
| **Knowledge Ingestion Workflow** | ![Ingestion Workflow](assets/ingestion-workflow.png) |
| **Support Agent Workflow** | ![Support Agent Workflow](assets/support-agent-workflow.png) |
| **Escalation Email Alert (Gmail)** | ![Escalation Email Demo](assets/escalation-email-demo.png) |

---

## Features

- **Omnichannel Input Normalization:** Unified `POST` webhook schema supporting `web`, `whatsapp`, and `telegram`.
- **Grounded RAG with Citations:** Always queries the Supabase vector store first and cites exact ingested filenames (e.g., `refund-policy.txt`).
- **Deterministic JSON Output:** Post-processing `Code` node strips markdown fences (`` ```json ``) and guarantees a clean JSON object for downstream channels.
- **Zero Source Leaks on Escalation:** When `escalate` is `true`, `sources` is strictly enforced as `[]`.
- **Automated Human Handoff:** Triggers a Gmail escalation alert containing the channel, user ID, session ID, original message, escalation reason, and bot reply.

---

## Tech Stack

- **Orchestration:** n8n
- **Vector Database:** Supabase (PostgreSQL + `pgvector`)
- **LLM & Embeddings:** Google Gemini (`3072`-dimensional embeddings)
- **Escalation Alerts:** Gmail (via n8n Gmail node)

---

## Repository Structure

```text
n8n-omnichannel-rag-support-agent/
├── README.md
├── .env.example
├── .gitignore
├── LICENSE
├── workflows/
│   ├── RAG_01_Knowledge_Ingestion.json
│   └── RAG_02_Support_Agent.json
├── sql/
│   └── schema.sql
├── sample-docs/
│   └── refund-policy.txt
├── sample-payloads/
│   ├── positive-query.json
│   └── escalation-query.json
└── assets/
    ├── ingestion-workflow.png
    ├── support-agent-workflow.png
    └── escalation-email-demo.png
```

---

## Setup Instructions

### 1. Configure Supabase (`pgvector`)
1. Create a Supabase project and open the **SQL Editor**.
2. Run `sql/schema.sql` to create:
   - The `public.documents` table using `vector(3072)` embeddings.
   - The `match_documents` similarity search RPC function.
   - Sequence permissions for `documents_id_seq`.

### 2. Import n8n Workflows
1. Open n8n and import both JSON files from `workflows/`:
   - `RAG_01_Knowledge_Ingestion.json`
   - `RAG_02_Support_Agent.json`
2. Connect your own credentials inside n8n (never commit credentials to Git):
   - **Google Gemini** (Chat Model & Embeddings)
   - **Supabase** (Vector Store)
   - **Gmail** (Escalation Alert node — update the recipient email address)

### 3. Ingest a Sample Document
1. Run `RAG_01_Knowledge_Ingestion`.
2. Open the Form URL and upload `sample-docs/refund-policy.txt`.
3. Verify in Supabase Table Editor (`public.documents`) that rows were inserted with `"source": "refund-policy.txt"` inside `metadata`.

### 4. Publish & Test the Support Agent
1. Activate/Publish `RAG_02_Support_Agent`.
2. Send a `POST` request to your production webhook URL (`.../webhook/rag-support-webhook`).

---

## API Examples

### Positive Query (Grounded Answer)

**Request (`sample-payloads/positive-query.json`):**
```json
{
  "channel": "web",
  "sessionId": "user-102",
  "userId": "cust-101",
  "message": "What is your refund policy for annual plans?"
}
```

**Response (`200 OK`):**
```json
{
  "reply": "Annual plans are eligible for a full refund within 30 days of purchase. After 30 days, annual plans are non-refundable, but you can cancel anytime to stop automatic renewal.",
  "escalate": false,
  "reason": "",
  "sources": ["refund-policy.txt"]
}
```

### Negative Query (Escalation Triggered)

**Request (`sample-payloads/escalation-query.json`):**
```json
{
  "channel": "web",
  "sessionId": "user-102",
  "userId": "cust-101",
  "message": "Do you offer student discounts?"
}
```

**Response (`200 OK`):**
```json
{
  "reply": "I am sorry, I cannot find any information about student discounts in the documentation.",
  "escalate": true,
  "reason": "The user is asking a question that is not in the knowledge base.",
  "sources": []
}
```

*Side effect:* Sends an `[ESCALATION]` alert email to the support inbox via Gmail.

---

## Known Trade-offs & Notes

- **Vector Dimension vs. Indexing:** `public.documents` uses `vector(3072)` to match the Google Gemini embedding output. Standard `pgvector` HNSW/IVFFlat indexes have a `2000`-dimension limit on `vector` columns. For small-to-medium knowledge bases, exact search works cleanly with high accuracy; for very large datasets, consider dimensionality reduction (`halfvec` or `1536`/`768` embeddings).
- **Security:** Replace placeholder webhook authentication with a Header Auth token or secret check before exposing the endpoint publicly.
- **Data Privacy:** Ensure exported workflow JSON files and screenshots do not contain API keys, live webhook secrets, or personal email addresses.

---

## License

MIT
