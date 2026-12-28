-- Portal dos Cantores: botão "Próximo ensaio" nas músicas da biblioteca.
-- Rodar uma vez no SQL Editor do Supabase, DEPOIS de supabase/portal_domingo.sql (usa portal_musica_ensaiada).
--
-- Como funciona:
--  * o cantor toca em "Próximo ensaio" numa música que ainda não ensaiou;
--  * a música entra no primeiro ensaio marcado em que a escolha ainda está aberta (até 3 dias antes)
--    e em que esse cantor ainda não tem música (a regra de 1 música por cantor por ensaio continua);
--  * se não existe ensaio assim, a música fica "na fila" (coluna proximo_ensaio_em) e entra sozinha
--    quando o líder marcar um ensaio (ou mudar a data/situação de um existente).
--
-- Para desfazer:
--   drop trigger if exists portal_ensaio_fila on portal_ensaio;
--   drop function if exists portal_fila_distribuir();
--   drop function if exists portal_proximo_ensaio(bigint, bigint);
--   drop function if exists portal_encaixar_musica(bigint);
--   alter table portal_musica drop column if exists proximo_ensaio_em;

alter table portal_musica add column if not exists proximo_ensaio_em timestamptz;

-- tenta colocar a música no primeiro ensaio possível; devolve o id do ensaio, ou null se não deu
create or replace function portal_encaixar_musica(p_musica bigint) returns bigint
language plpgsql security definer set search_path = public as $$
declare
  m portal_musica;
  v_ensaio bigint;
  v_linhas int;
begin
  select * into m from portal_musica where id = p_musica;
  if not found then return null; end if;

  -- já ensaiada: não entra em outro ensaio e sai da fila
  if portal_musica_ensaiada(m.cantor_id, m.titulo, m.artista) then
    update portal_musica set proximo_ensaio_em = null where id = m.id;
    return null;
  end if;

  select e.id into v_ensaio
    from portal_ensaio e
   where e.status = 'agendado'
     and now() < e.data_hora - interval '3 days'
     and not exists (select 1 from portal_selecao s where s.ensaio_id = e.id and s.cantor_id = m.cantor_id)
   order by e.data_hora, e.id
   limit 1;
  if v_ensaio is null then return null; end if;

  insert into portal_selecao (ensaio_id, cantor_id, musica_id, titulo, artista, tom)
  values (v_ensaio, m.cantor_id, m.id, m.titulo, m.artista, m.tom)
  on conflict do nothing;
  get diagnostics v_linhas = row_count;
  if v_linhas = 0 then return null; end if;

  update portal_musica set proximo_ensaio_em = null where id = m.id;
  return v_ensaio;
end $$;

-- chamada pelo botão do portal: encaixa agora ou deixa na fila
create or replace function portal_proximo_ensaio(p_musica bigint, p_cantor bigint) returns json
language plpgsql security definer set search_path = public as $$
declare
  m portal_musica;
  v_ensaio bigint;
  v_data timestamptz;
begin
  select * into m from portal_musica where id = p_musica and cantor_id = p_cantor;
  if not found then raise exception 'musica_nao_encontrada'; end if;
  if portal_musica_ensaiada(m.cantor_id, m.titulo, m.artista) then raise exception 'ja_ensaiada'; end if;

  v_ensaio := portal_encaixar_musica(m.id);
  if v_ensaio is null then
    update portal_musica set proximo_ensaio_em = coalesce(proximo_ensaio_em, now()) where id = m.id;
    return json_build_object('fila', true);
  end if;
  select data_hora into v_data from portal_ensaio where id = v_ensaio;
  return json_build_object('fila', false, 'ensaio_id', v_ensaio, 'data_hora', v_data);
end $$;
grant execute on function portal_proximo_ensaio(bigint, bigint) to anon, authenticated;

-- quando o líder marca um ensaio (ou muda data/situação), as músicas da fila entram sozinhas
create or replace function portal_fila_distribuir() returns trigger
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  if new.status = 'agendado' then
    for r in select id from portal_musica where proximo_ensaio_em is not null order by proximo_ensaio_em, id loop
      perform portal_encaixar_musica(r.id);
    end loop;
  end if;
  return null;
end $$;
drop trigger if exists portal_ensaio_fila on portal_ensaio;
create trigger portal_ensaio_fila after insert or update of data_hora, status on portal_ensaio
  for each row execute function portal_fila_distribuir();

-- funções internas: só o banco chama (o app usa apenas portal_proximo_ensaio)
revoke execute on function portal_encaixar_musica(bigint) from public, anon, authenticated;
revoke execute on function portal_fila_distribuir() from public, anon, authenticated;
