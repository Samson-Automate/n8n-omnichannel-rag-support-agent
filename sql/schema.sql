-- Enable pgvector extension
create extension if not exists vector;

-- Create documents table for n8n / LangChain Supabase Vector Store
-- Note: Uses vector(3072) to match Google Gemini embedding dimensions.
-- Standard pgvector HNSW/IVFFlat indexes have a 2000-dimension limit on `vector` columns.
create table if not exists public.documents (
  id bigserial primary key,
  content text not null,
  metadata jsonb default '{}'::jsonb,
  embedding vector(3072)
);

-- Create similarity search function used by n8n Supabase Vector Store node
create or replace function public.match_documents (
  query_embedding vector(3072),
  match_count int default 4,
  filter jsonb default '{}'::jsonb
)
returns table (
  id bigint,
  content text,
  metadata jsonb,
  similarity float
)
language plpgsql
as $$
begin
  return query
  select
    d.id,
    d.content,
    d.metadata,
    1 - (d.embedding <=> query_embedding) as similarity
  from public.documents d
  where d.metadata @> filter
  order by d.embedding <=> query_embedding
  limit match_count;
end;
$$;

-- Grant table, sequence, and function permissions
grant usage on schema public to anon, authenticated, service_role;
grant select, insert, update, delete on table public.documents to anon, authenticated, service_role;
grant usage, select on sequence public.documents_id_seq to anon, authenticated, service_role;
grant execute on function public.match_documents(vector(3072), int, jsonb) to anon, authenticated, service_role;
