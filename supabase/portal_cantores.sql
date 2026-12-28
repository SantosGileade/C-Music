-- Portal dos Cantores — estrutura do banco (rodar uma vez no SQL Editor do Supabase).
-- Todas as tabelas começam com "portal_" e NÃO tocam nas tabelas do Nexos (musica, playlist, ...).
-- Para desfazer tudo: rode supabase/portal_cantores_desfazer.sql.
--
-- ANTES DE RODAR: troque SUA_SENHA_AQUI (mais abaixo) pela senha da administração do portal
-- (mínimo 6 caracteres). Para trocar a senha no futuro, rode este arquivo de novo com outra senha.

create extension if not exists pgcrypto with schema extensions;

-- ---------- configuração (guarda só o "hash" da senha; ninguém lê pela API) ----------
create table if not exists portal_config (
  chave text primary key,
  valor text not null
);
alter table portal_config enable row level security;   -- sem policies = inacessível pela API

do $$
declare v text := 'SUA_SENHA_AQUI';
begin
  if v = 'SUA_SENHA_AQUI' or length(v) < 6 then
    raise exception 'Troque SUA_SENHA_AQUI por uma senha de administração (minimo 6 caracteres) e rode de novo.';
  end if;
  insert into portal_config (chave, valor)
  values ('admin_senha', extensions.crypt(v, extensions.gen_salt('bf')))
  on conflict (chave) do update set valor = excluded.valor;
end $$;

-- ---------- tabelas ----------
create table if not exists portal_cantor (
  id bigserial primary key,
  nome text not null check (length(trim(nome)) between 1 and 80),
  foto_url text check (foto_url is null or length(foto_url) <= 500),
  ativo boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index if not exists portal_cantor_nome_uq on portal_cantor (lower(trim(nome)));

create table if not exists portal_musica (
  id bigserial primary key,
  cantor_id bigint not null references portal_cantor(id) on delete cascade,
  titulo text not null check (length(trim(titulo)) between 1 and 200),
  artista text check (artista is null or length(artista) <= 200),
  tom text check (tom is null or length(tom) <= 10),
  letra text check (letra is null or length(letra) <= 30000),
  categoria text not null default 'ja_canto' check (categoria in ('ja_canto', 'quero_ensaiar')),
  created_at timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
-- o mesmo cantor não repete a mesma música (título + artista)
create unique index if not exists portal_musica_dup_uq
  on portal_musica (cantor_id, lower(trim(titulo)), lower(trim(coalesce(artista, ''))));

create table if not exists portal_ensaio (
  id bigserial primary key,
  titulo text not null check (length(trim(titulo)) between 1 and 120),
  descricao text check (descricao is null or length(descricao) <= 1000),
  data_hora timestamptz not null,
  status text not null default 'agendado' check (status in ('agendado', 'realizado', 'cancelado')),
  created_at timestamptz not null default now()
);

-- músicas que cada cantor escolheu para cada ensaio (guarda uma cópia do título/artista/tom,
-- para a administração continuar vendo mesmo que o cantor apague a música da biblioteca dele)
create table if not exists portal_selecao (
  id bigserial primary key,
  ensaio_id bigint not null references portal_ensaio(id) on delete cascade,
  cantor_id bigint not null references portal_cantor(id) on delete cascade,
  musica_id bigint references portal_musica(id) on delete set null,
  titulo text not null check (length(trim(titulo)) between 1 and 200),
  artista text check (artista is null or length(artista) <= 200),
  tom text check (tom is null or length(tom) <= 10),
  enviado_em timestamptz not null default now()
);
create unique index if not exists portal_selecao_dup_uq
  on portal_selecao (ensaio_id, cantor_id, lower(trim(titulo)), lower(trim(coalesce(artista, ''))));
create index if not exists portal_selecao_ensaio_idx on portal_selecao (ensaio_id);
-- cada cantor escolhe no máximo 1 música por ensaio
create unique index if not exists portal_selecao_um_por_cantor_uq on portal_selecao (ensaio_id, cantor_id);

-- ---------- regra: escolha de músicas fica aberta até 3 dias antes do ensaio ----------
create or replace function portal_selecao_aberta(p_ensaio bigint) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from portal_ensaio e
    where e.id = p_ensaio and e.status = 'agendado' and now() < e.data_hora - interval '3 days'
  );
$$;
grant execute on function portal_selecao_aberta(bigint) to anon, authenticated;

create or replace function portal_touch() returns trigger language plpgsql as $$
begin new.atualizado_em = now(); return new; end $$;
drop trigger if exists portal_musica_touch on portal_musica;
create trigger portal_musica_touch before update on portal_musica
  for each row execute function portal_touch();

-- ---------- permissões (RLS) ----------
alter table portal_cantor enable row level security;
alter table portal_musica enable row level security;
alter table portal_ensaio enable row level security;
alter table portal_selecao enable row level security;

-- cantores e ensaios: todos leem; só a administração altera (pelas funções abaixo, com senha)
drop policy if exists portal_cantor_leitura on portal_cantor;
create policy portal_cantor_leitura on portal_cantor for select using (true);
drop policy if exists portal_ensaio_leitura on portal_ensaio;
create policy portal_ensaio_leitura on portal_ensaio for select using (true);

-- biblioteca dos cantores: acesso rápido, sem login
drop policy if exists portal_musica_todos on portal_musica;
create policy portal_musica_todos on portal_musica for all using (true) with check (true);

-- escolhas para o ensaio: o servidor só aceita enquanto a seleção está aberta (3 dias antes)
drop policy if exists portal_selecao_leitura on portal_selecao;
create policy portal_selecao_leitura on portal_selecao for select using (true);
drop policy if exists portal_selecao_inserir on portal_selecao;
create policy portal_selecao_inserir on portal_selecao for insert with check (portal_selecao_aberta(ensaio_id));
drop policy if exists portal_selecao_apagar on portal_selecao;
create policy portal_selecao_apagar on portal_selecao for delete using (portal_selecao_aberta(ensaio_id));

-- ---------- administração (senha conferida no servidor) ----------
create or replace function portal_admin_verificar(p_senha text) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  if exists (select 1 from portal_config where chave = 'admin_senha' and valor = crypt(coalesce(p_senha, ''), valor)) then
    return true;
  end if;
  perform pg_sleep(1);   -- atrapalha tentativas em sequência
  return false;
end $$;

create or replace function portal_exigir_admin(p_senha text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not portal_admin_verificar(p_senha) then
    raise exception 'senha_invalida' using errcode = '28000';
  end if;
end $$;
revoke execute on function portal_exigir_admin(text) from public, anon, authenticated;

create or replace function portal_admin_salvar_cantor(
  p_senha text, p_id bigint, p_nome text, p_foto text default null, p_ativo boolean default true
) returns portal_cantor
language plpgsql security definer set search_path = public, extensions as $$
declare r portal_cantor;
begin
  perform portal_exigir_admin(p_senha);
  if p_id is null then
    insert into portal_cantor (nome, foto_url, ativo)
    values (trim(p_nome), nullif(trim(coalesce(p_foto, '')), ''), coalesce(p_ativo, true))
    returning * into r;
  else
    update portal_cantor
       set nome = trim(p_nome), foto_url = nullif(trim(coalesce(p_foto, '')), ''), ativo = coalesce(p_ativo, true)
     where id = p_id
    returning * into r;
  end if;
  return r;
end $$;

create or replace function portal_admin_excluir_cantor(p_senha text, p_id bigint) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform portal_exigir_admin(p_senha);
  delete from portal_cantor where id = p_id;
end $$;

create or replace function portal_admin_salvar_ensaio(
  p_senha text, p_id bigint, p_titulo text, p_descricao text, p_data_hora timestamptz, p_status text default 'agendado'
) returns portal_ensaio
language plpgsql security definer set search_path = public, extensions as $$
declare r portal_ensaio;
begin
  perform portal_exigir_admin(p_senha);
  if p_id is null then
    insert into portal_ensaio (titulo, descricao, data_hora, status)
    values (trim(p_titulo), nullif(trim(coalesce(p_descricao, '')), ''), p_data_hora, coalesce(p_status, 'agendado'))
    returning * into r;
  else
    update portal_ensaio
       set titulo = trim(p_titulo), descricao = nullif(trim(coalesce(p_descricao, '')), ''),
           data_hora = p_data_hora, status = coalesce(p_status, 'agendado')
     where id = p_id
    returning * into r;
  end if;
  return r;
end $$;

create or replace function portal_admin_excluir_ensaio(p_senha text, p_id bigint) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform portal_exigir_admin(p_senha);
  delete from portal_ensaio where id = p_id;
end $$;

grant execute on function portal_admin_verificar(text) to anon, authenticated;
grant execute on function portal_admin_salvar_cantor(text, bigint, text, text, boolean) to anon, authenticated;
grant execute on function portal_admin_excluir_cantor(text, bigint) to anon, authenticated;
grant execute on function portal_admin_salvar_ensaio(text, bigint, text, text, timestamptz, text) to anon, authenticated;
grant execute on function portal_admin_excluir_ensaio(text, bigint) to anon, authenticated;

-- ---------- atualização em tempo real (admin vê as escolhas chegando) ----------
do $$
declare t text;
begin
  foreach t in array array['portal_cantor', 'portal_ensaio', 'portal_selecao'] loop
    begin
      execute format('alter publication supabase_realtime add table %I', t);
    exception when duplicate_object then null;
    end;
  end loop;
end $$;
