-- =====================================================================
-- Ranking do Flappy Mosca
-- Rodar no Supabase: menu SQL Editor > New query > colar tudo > Run.
-- Pode rodar de novo sem medo: cada parte confere se já existe antes de criar.
-- =====================================================================

-- 1) A tabela: uma linha por apelido, guardando o MELHOR resultado dele.
create table if not exists public.ranking (
  nick          text        not null check (char_length(nick) between 2 and 16),
  pontos        integer     not null default 0 check (pontos between 0 and 100000),
  metros        integer     not null default 0 check (metros >= 0),
  pratos        integer     not null default 0 check (pratos >= 0),
  atualizado_em timestamptz not null default now()
);
-- "dono" = código secreto do aparelho que criou o apelido (fica guardado no navegador da pessoa).
-- Só esse aparelho consegue somar pontos naquele apelido.
alter table public.ranking add column if not exists dono uuid;
-- "Gabriel" e "gabriel" contam como o mesmo apelido
create unique index if not exists ranking_nick_unico on public.ranking (lower(nick));
create index if not exists ranking_pontos on public.ranking (pontos desc);

-- 2) Segurança (RLS): qualquer pessoa pode LER o ranking, mas ninguém escreve direto na tabela.
--    E a coluna "dono" NÃO pode ser lida por ninguém de fora: se pudesse, qualquer um copiava
--    o código e jogava no nome dos outros. Por isso a leitura é liberada coluna por coluna.
alter table public.ranking enable row level security;
revoke select on public.ranking from anon, authenticated;
grant select (nick, pontos, metros, pratos, atualizado_em) on public.ranking to anon, authenticated;
drop policy if exists "todos leem o ranking" on public.ranking;
create policy "todos leem o ranking" on public.ranking
  for select to anon, authenticated using (true);

-- 3) Pergunta "esse apelido está livre para este aparelho?"
--    Responde sim se ninguém usa o apelido ou se ele já é deste aparelho.
create or replace function public.nick_livre(p_nick text, p_dono uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select not exists (
    select 1 from ranking
    where lower(nick) = lower(regexp_replace(btrim(p_nick), '\s+', ' ', 'g'))
      and dono is not null
      and dono is distinct from p_dono
  );
$$;

-- 4) A única porta de entrada para gravar pontos.
--    Confere apelido, números e o código do aparelho; só troca o resultado se for MAIOR.
drop function if exists public.registra_pontos(text, integer, integer, integer);  -- versão antiga, sem dono
create or replace function public.registra_pontos(p_nick text, p_pontos integer, p_metros integer, p_pratos integer, p_dono uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  n text := regexp_replace(btrim(p_nick), '\s+', ' ', 'g');
  atual ranking%rowtype;
begin
  if n !~ '^[A-Za-z0-9À-ÿ _.-]{2,16}$' then
    raise exception 'apelido inválido';
  end if;
  if p_pontos is null or p_pontos < 0 or p_pontos > 100000
     or p_metros is null or p_metros < 0 or p_pratos is null or p_pratos < 0 then
    raise exception 'pontuação inválida';
  end if;
  if p_dono is null then
    raise exception 'aparelho inválido';
  end if;

  select * into atual from ranking where lower(nick) = lower(n) for update;
  if not found then
    insert into ranking (nick, pontos, metros, pratos, dono)
    values (n, p_pontos, p_metros, p_pratos, p_dono)
    on conflict ((lower(nick))) do nothing;
    return;
  end if;

  if atual.dono is not null and atual.dono <> p_dono then
    raise exception 'apelido em uso';
  end if;

  update ranking set
    dono          = p_dono,
    pontos        = greatest(pontos, p_pontos),
    metros        = case when p_pontos > pontos then p_metros else metros end,
    pratos        = case when p_pontos > pontos then p_pratos else pratos end,
    atualizado_em = case when p_pontos > pontos then now() else atualizado_em end
  where lower(nick) = lower(n);
end;
$$;

revoke all on function public.nick_livre(text, uuid) from public;
grant execute on function public.nick_livre(text, uuid) to anon, authenticated;
revoke all on function public.registra_pontos(text, integer, integer, integer, uuid) from public;
grant execute on function public.registra_pontos(text, integer, integer, integer, uuid) to anon, authenticated;
