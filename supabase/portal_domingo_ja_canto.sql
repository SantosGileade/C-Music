-- Portal dos Cantores: "Pedir para cantar no próximo culto" vale para músicas da categoria "Já canto"
-- (e continua valendo para músicas que o cantor já ensaiou em algum ensaio).
-- Rodar uma vez no SQL Editor do Supabase, depois de supabase/portal_domingo.sql.
--
-- Para voltar à regra antiga (só músicas ensaiadas):
--   drop policy if exists portal_domingo_inserir on portal_domingo;
--   create policy portal_domingo_inserir on portal_domingo for insert
--     with check (domingo = portal_proximo_domingo() and portal_musica_ensaiada(cantor_id, titulo, artista));
--   drop function if exists portal_pode_cantar(bigint, bigint, text, text);

create or replace function portal_pode_cantar(p_cantor bigint, p_musica bigint, p_titulo text, p_artista text) returns boolean
language sql stable security definer set search_path = public as $$
  select portal_musica_ensaiada(p_cantor, p_titulo, p_artista)
      or exists (
        select 1 from portal_musica m
         where m.id = p_musica and m.cantor_id = p_cantor and m.categoria = 'ja_canto'
           and lower(trim(m.titulo)) = lower(trim(p_titulo))
           and lower(trim(coalesce(m.artista, ''))) = lower(trim(coalesce(p_artista, '')))
      );
$$;
grant execute on function portal_pode_cantar(bigint, bigint, text, text) to anon, authenticated;

drop policy if exists portal_domingo_inserir on portal_domingo;
create policy portal_domingo_inserir on portal_domingo for insert
  with check (domingo = portal_proximo_domingo() and portal_pode_cantar(cantor_id, musica_id, titulo, artista));
