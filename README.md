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