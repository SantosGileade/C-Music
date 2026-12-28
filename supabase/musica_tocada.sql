-- Nexos > "Música mais tocada do ano": cada música vale 1 por domingo em que esteve na playlist Domingo.
-- Rodar uma vez no SQL Editor do Supabase, ANTES de publicar a versão nova do app.
-- Para desfazer: drop table if exists musica_tocada;

create table if not exists musica_tocada (
  id bigserial primary key,
  musica_id bigint not null references musica(id) on delete cascade,
  domingo date not null,
  created_at timestamptz not null default now(),
  unique (musica_id, domingo)
);
create index if not exists musica_tocada_domingo_idx on musica_tocada (domingo);

alter table musica_tocada enable row level security;
drop policy if exists musica_tocada_todos on musica_tocada;
create policy musica_tocada_todos on musica_tocada for all using (true) with check (true);

grant select, insert on musica_tocada to anon, authenticated;
grant usage, select on sequence musica_tocada_id_seq to anon, authenticated;
