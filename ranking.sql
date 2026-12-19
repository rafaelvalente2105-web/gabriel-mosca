-- =====================================================================
-- Ranking do Gabriel Mosca
-- Rodar UMA vez no Supabase: menu SQL Editor > New query > colar tudo > Run.
-- =====================================================================

-- 1) A tabela: uma linha por apelido, guardando o MELHOR resultado dele.
create table if not exists public.ranking (
  nick          text        not null check (char_length(nick) between 2 and 16),
  pontos        integer     not null default 0 check (pontos between 0 and 100000),
  metros        integer     not null default 0 check (metros >= 0),
  pratos        integer     not null default 0 check (pratos >= 0),
  atualizado_em timestamptz not null default now()
);
-- "Gabriel" e "gabriel" contam como o mesmo apelido
create unique index if not exists ranking_nick_unico on public.ranking (lower(nick));
create index if not exists ranking_pontos on public.ranking (pontos desc);

-- 2) Segurança (RLS): qualquer pessoa pode LER o ranking,
--    mas ninguém escreve direto na tabela.
alter table public.ranking enable row level security;
grant select on public.ranking to anon, authenticated;
drop policy if exists "todos leem o ranking" on public.ranking;
create policy "todos leem o ranking" on public.ranking
  for select to anon, authenticated using (true);

-- 3) A única porta de entrada para gravar pontos.
--    Ela confere o apelido e os números e só troca o resultado se for MAIOR
--    que o recorde que aquele apelido já tinha.
create or replace function public.registra_pontos(p_nick text, p_pontos integer, p_metros integer, p_pratos integer)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  n text := regexp_replace(btrim(p_nick), '\s+', ' ', 'g');
begin
  if n !~ '^[A-Za-z0-9À-ÿ _.-]{2,16}$' then
    raise exception 'apelido inválido';
  end if;
  if p_pontos is null or p_pontos < 0 or p_pontos > 100000
     or p_metros is null or p_metros < 0 or p_pratos is null or p_pratos < 0 then
    raise exception 'pontuação inválida';
  end if;

  insert into ranking (nick, pontos, metros, pratos)
  values (n, p_pontos, p_metros, p_pratos)
  on conflict ((lower(nick))) do update
    set pontos = excluded.pontos,
        metros = excluded.metros,
        pratos = excluded.pratos,
        atualizado_em = now()
    where excluded.pontos > ranking.pontos;
end;
$$;

revoke all on function public.registra_pontos(text, integer, integer, integer) from public;
grant execute on function public.registra_pontos(text, integer, integer, integer) to anon, authenticated;
