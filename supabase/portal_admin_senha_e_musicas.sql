-- Portal dos Cantores: trocar a senha do admin pela tela + admin adiciona músicas para um cantor.
-- Rodar UMA VEZ no SQL Editor do Supabase (depois de portal_cantores.sql).
-- Não contém nenhuma senha: a troca é feita na tela do Administrador, botão "Trocar senha".
-- Para desfazer:
--   drop function if exists portal_admin_trocar_senha(text, text);
--   drop function if exists portal_admin_salvar_musica(text, bigint, bigint, text, text, text, text, text);
--   drop function if exists portal_admin_excluir_musica(text, bigint);

-- ---------- trocar a senha da administração (conferida no servidor) ----------
create or replace function portal_admin_trocar_senha(p_senha_atual text, p_senha_nova text) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  if p_senha_nova is null or length(p_senha_nova) < 6 then
    raise exception 'senha_curta' using errcode = '22023';
  end if;
  if not portal_admin_verificar(p_senha_atual) then
    return false;   -- portal_admin_verificar já espera 1s para atrapalhar tentativas em sequência
  end if;
  insert into portal_config (chave, valor)
  values ('admin_senha', extensions.crypt(p_senha_nova, extensions.gen_salt('bf')))
  on conflict (chave) do update set valor = excluded.valor;
  return true;
end $$;

-- ---------- admin salva música na biblioteca de um cantor ----------
create or replace function portal_admin_salvar_musica(
  p_senha text, p_id bigint, p_cantor_id bigint,
  p_titulo text, p_artista text default null, p_tom text default null,
  p_letra text default null, p_categoria text default 'ja_canto'
) returns portal_musica
language plpgsql security definer set search_path = public, extensions as $$
declare r portal_musica;
begin
  perform portal_exigir_admin(p_senha);
  if not exists (select 1 from portal_cantor where id = p_cantor_id) then
    raise exception 'cantor_nao_encontrado' using errcode = '23503';
  end if;
  if p_id is null then
    insert into portal_musica (cantor_id, titulo, artista, tom, letra, categoria)
    values (p_cantor_id, trim(p_titulo), nullif(trim(coalesce(p_artista, '')), ''),
            nullif(trim(coalesce(p_tom, '')), ''), nullif(trim(coalesce(p_letra, '')), ''),
            coalesce(p_categoria, 'ja_canto'))
    returning * into r;
  else
    update portal_musica
       set titulo = trim(p_titulo),
           artista = nullif(trim(coalesce(p_artista, '')), ''),
           tom = nullif(trim(coalesce(p_tom, '')), ''),
           letra = nullif(trim(coalesce(p_letra, '')), ''),
           categoria = coalesce(p_categoria, 'ja_canto')
     where id = p_id and cantor_id = p_cantor_id
    returning * into r;
    if r.id is null then
      raise exception 'musica_nao_encontrada' using errcode = 'P0002';
    end if;
  end if;
  return r;
end $$;

-- ---------- admin remove música da biblioteca de um cantor ----------
create or replace function portal_admin_excluir_musica(p_senha text, p_id bigint) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform portal_exigir_admin(p_senha);
  delete from portal_musica where id = p_id;
end $$;

grant execute on function portal_admin_trocar_senha(text, text) to anon, authenticated;
grant execute on function portal_admin_salvar_musica(text, bigint, bigint, text, text, text, text, text) to anon, authenticated;
grant execute on function portal_admin_excluir_musica(text, bigint) to anon, authenticated;

-- tempo real: a biblioteca aberta no admin atualiza sozinha quando o cantor mexe nas músicas dele
do $$
begin
  alter publication supabase_realtime add table portal_musica;
exception when duplicate_object then null;
end $$;
