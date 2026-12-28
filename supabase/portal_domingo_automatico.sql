  -- Portal dos Cantores + Nexos: o pedido "Quero cantar no próximo domingo" entra SOZINHO na playlist Domingo do líder.
  -- Rodar uma vez no SQL Editor do Supabase, depois de supabase/portal_domingo.sql.
  --
  -- O Nexos (qualquer aparelho aberto) reserva cada pedido novo nesta coluna e coloca a música na playlist Domingo.
  -- Como fica reservado, se o líder tirar a música da playlist ela não volta sozinha.
  -- Só esta coluna pode ser alterada (o resto do pedido continua protegido).
  --
  -- Para desfazer:
  --   drop policy if exists portal_domingo_marcar on portal_domingo;
  --   alter table portal_domingo drop column if exists adicionado_playlist_em;
  
  alter table portal_domingo add column if not exists adicionado_playlist_em timestamptz;
  
  revoke update on portal_domingo from anon, authenticated;
  grant update (adicionado_playlist_em) on portal_domingo to anon, authenticated;
  
  drop policy if exists portal_domingo_marcar on portal_domingo;
  create policy portal_domingo_marcar on portal_domingo for update using (true) with check (true);
