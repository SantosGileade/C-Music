-- Remove do Supabase as tabelas da antiga tela "Operador de Som" (que saiu do app).
-- O app novo nao usa mais essas tabelas. Rode so depois que a versao nova estiver no ar
-- (celulares ainda na versao antiga poderiam dar erro ao consultar tabelas que nao existem).
drop table if exists public.pedidos_operador;
drop table if exists public.operador_atual;
