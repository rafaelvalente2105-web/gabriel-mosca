-- =====================================================================
-- Ranking do Flappy Mosca
-- Rodar no Supabase: menu SQL Editor > New query > colar tudo > Run.
-- Pode rodar de novo sem medo: cada parte confere se já existe antes de criar.
-- =====================================================================

-- 1) A tabela: uma linha por apelido, guardando o MELHOR resultado dele.
create table if not exists public.ranking (
  nick          text        not null check (char_length(nick) between 2 and 30),
  pontos        integer     not null default 0 check (pontos between 0 and 100000),
  metros        integer     not null default 0 check (metros >= 0),
  pratos        integer     not null default 0 check (pratos >= 0),
  atualizado_em timestamptz not null default now()
);
-- "dono" = código secreto do aparelho que criou o apelido (fica guardado no navegador da pessoa).
-- Só esse aparelho consegue somar pontos naquele apelido.
alter table public.ranking add column if not exists dono uuid;
-- quando esse aparelho mandou pontos pela última vez (para o limite de frequência).
-- Como não está na lista de colunas liberadas para leitura, ninguém de fora vê.
alter table public.ranking add column if not exists ultimo_envio timestamptz;
-- o jogador escolhe até 16 letras (a função confere); o banco aceita até 30 para o dono do jogo
-- poder renomear alguém com um nome maior
alter table public.ranking drop constraint if exists ranking_nick_check;
alter table public.ranking add constraint ranking_nick_check check (char_length(nick) between 2 and 30);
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

-- 0) Apelidos proibidos (palavrões e ofensas mais óbvias).
--    Antes de comparar, o apelido é "limpo": minúsculo, sem acento, números viram letras
--    (0→o 1→i 3→e 4→a 5→s 7→t) e letras repetidas viram uma só (puuuta → puta).
--    Lista A: proibida em qualquer parte do apelido (sem contar espaço, ponto, traço).
--    Lista B: palavras curtas, proibidas só como palavra separada (para não pegar "Cuca").
create or replace function public.normaliza_nick(p text)
returns text language sql immutable as $$
  select regexp_replace(
    translate(lower(coalesce(p, '')), 'áàâãäéèêëíìîïóòôõöúùûüçñ013457', 'aaaaaeeeeiiiiooooouuuucnoieast'),
    '(.)\1+', '\1', 'g');
$$;
create or replace function public.nick_proibido(p text)
returns boolean language sql immutable as $$
  with n as (select normaliza_nick(p) as limpo)
  select exists (
      select 1 from n, unnest(array['porra','caralho','krl','krlh','puta','putinha','putaria','fdp','filhadaputa','filhodaputa','vsf','vtnc','tnc','tomanocu','pqp','foder','fode','fodase','fuder','merda','bosta','buceta','boceta','xoxota','xereca','xota','piroca','pirocao','caceta','cacete','penis','vagina','rabao','bunda','punheta','siririca','boquete','gozar','gozo','transar','sexo','porno','nude','nudes','tesao','chupa','mamada','estupra','estupro','estulpra','pedofilo','pedofilia','viado','viadinho','bicha','baitola','boiola','sapatao','traveco','crioulo','nazi','nazista','hitler','retardado','mongol','aleijado','macacopreto','pretomacaco','pretoimundo','pretosujo','tuairma','tuamae','suamae']) w
      -- palavras normais que têm um palavrão dentro (com-PUTA-dor, de-PUTA-do, dis-PUTA) não contam
      where regexp_replace(regexp_replace(regexp_replace(n.limpo, '[^a-z]', '', 'g'), '(.)\1+', '\1', 'g'),
                           'computa|deputad|reputa|disputa|imputa', '', 'g') like '%' || normaliza_nick(w) || '%'
    ) or exists (
      select 1 from n, unnest(regexp_split_to_array(n.limpo, '[^a-z]+')) t
      where t = any (select normaliza_nick(b) from unnest(array['cu','cuzao','cuzinho','pau','pica','rola','pinto','saco','teta','peito','xana','corno','rapariga','vagabunda','piranha','prostituta','anus']) b)
    );
$$;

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
--    Cada aparelho (código "dono") tem UMA linha no ranking. Se o aparelho já tem linha,
--    os pontos vão sempre para ela, mesmo que o dono do jogo tenha trocado o nome dela
--    no banco (ex.: apelido feio renomeado). Só troca o resultado se for MAIOR.
--    Devolve o apelido que ficou valendo, para o jogo atualizar o nome na tela.
drop function if exists public.registra_pontos(text, integer, integer, integer);        -- versão antiga, sem dono
drop function if exists public.registra_pontos(text, integer, integer, integer, uuid);  -- recria sempre (mudou o que devolve)
create function public.registra_pontos(p_nick text, p_pontos integer, p_metros integer, p_pratos integer, p_dono uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  n text := regexp_replace(btrim(p_nick), '\s+', ' ', 'g');
  atual ranking%rowtype;
  resto integer;
begin
  if p_pontos is null or p_pontos < 0 or p_pontos > 100000
     or p_metros is null or p_metros < 0 or p_pratos is null or p_pratos < 0 then
    raise exception 'pontuação inválida';
  end if;
  if p_dono is null then
    raise exception 'aparelho inválido';
  end if;

  -- REGRA DE COERÊNCIA: pontos = metros + pratos × 10 + desenhos × 67.
  -- O que sobra depois de tirar metros e pratos tem que ser um número exato de desenhos.
  resto := p_pontos - p_metros - p_pratos * 10;
  if resto < 0 or resto % 67 <> 0 then
    raise exception 'pontuação inválida';
  end if;
  -- e não dá para comer mais do que o caminho permite (com folga, mesmo usando o ímã):
  -- no máximo 1 prato a cada 2 metros e 1 desenho a cada 40 metros (+ uma margem pequena)
  if p_pratos > p_metros / 2 + 5 or resto / 67 > p_metros / 40 + 2 then
    raise exception 'pontuação impossível';
  end if;

  -- o aparelho já tem linha? os pontos vão para ela, com o nome que estiver lá
  select * into atual from ranking where dono = p_dono order by pontos desc limit 1 for update;
  if not found then
    if n !~ '^[A-Za-z0-9À-ÿ _.-]{2,16}$' then
      raise exception 'apelido inválido';
    end if;
    if nick_proibido(n) then
      raise exception 'apelido proibido';
    end if;
    select * into atual from ranking where lower(nick) = lower(n) for update;
    if not found then
      insert into ranking (nick, pontos, metros, pratos, dono, ultimo_envio)
      values (n, p_pontos, p_metros, p_pratos, p_dono, now())
      on conflict ((lower(nick))) do nothing;
      return n;
    end if;
    if atual.dono is not null and atual.dono <> p_dono then
      raise exception 'apelido em uso';
    end if;
  end if;

  -- LIMITE DE FREQUÊNCIA: entre um envio e outro do mesmo aparelho tem que passar
  -- pelo menos o tempo de jogar aquela distância (a mosca anda no máximo ~6,2 m por segundo;
  -- uso 7 para dar folga), e nunca menos de 3 segundos.
  if atual.dono = p_dono and atual.ultimo_envio is not null
     and now() - atual.ultimo_envio < make_interval(secs => greatest(3, p_metros / 7.0)) then
    raise exception 'muito rápido';
  end if;

  update ranking set
    dono          = p_dono,
    pontos        = greatest(pontos, p_pontos),
    metros        = case when p_pontos > pontos then p_metros else metros end,
    pratos        = case when p_pontos > pontos then p_pratos else pratos end,
    atualizado_em = case when p_pontos > pontos then now() else atualizado_em end,
    ultimo_envio  = now()
  where lower(nick) = lower(atual.nick);
  return atual.nick;
end;
$$;

-- 5) "Qual é o meu apelido no ranking?" — o jogo pergunta ao abrir, para mostrar
--    o nome certo se ele tiver sido trocado no banco.
create or replace function public.meu_nick(p_dono uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select nick from ranking where dono = p_dono order by pontos desc limit 1;
$$;
create index if not exists ranking_dono on public.ranking (dono);

revoke all on function public.nick_livre(text, uuid) from public;
grant execute on function public.nick_livre(text, uuid) to anon, authenticated;
revoke all on function public.registra_pontos(text, integer, integer, integer, uuid) from public;
grant execute on function public.registra_pontos(text, integer, integer, integer, uuid) to anon, authenticated;
revoke all on function public.meu_nick(uuid) from public;
grant execute on function public.meu_nick(uuid) to anon, authenticated;

-- Para trocar o nome de alguém no ranking (o aparelho dele passa a jogar com o nome novo):
--   update public.ranking set nick = 'nome novo' where nick = 'nome antigo';
