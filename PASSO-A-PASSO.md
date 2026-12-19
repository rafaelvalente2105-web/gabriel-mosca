# Gabriel Mosca na internet, com ranking

Duas peças, cada uma com um papel:

- **GitHub Pages** guarda os arquivos do jogo (`index.html` e `musica.mp3`) e dá um endereço público,
  tipo `https://rafaelvalente2105-web.github.io/gabriel-mosca/`. Ele é só uma "vitrine": mostra arquivos,
  mas não consegue guardar nada que os jogadores mandam.
- **Supabase** é o banco de dados que guarda os pontos do ranking. O jogo conversa com ele direto do navegador.

Por que precisa dos dois? Um site no GitHub Pages é "estático": todo mundo recebe os mesmos arquivos,
e não existe um servidor para anotar os pontos de ninguém. O Supabase é esse lugar onde os pontos ficam.

---

## Parte 1 — Banco do ranking (Supabase)

1. Entre em https://supabase.com e crie um projeto novo chamado `gabriel-mosca`
   (ou use um projeto que você já tem; a tabela nova não mexe nas outras).
2. No menu da esquerda, abra **SQL Editor** > **New query**.
3. Abra o arquivo `ranking.sql` desta pasta, copie tudo, cole lá e clique em **Run**.
   Ele cria a tabela `ranking` e as regras de segurança:
   - qualquer pessoa pode **ler** o ranking;
   - ninguém grava direto na tabela; os pontos só entram pela função `registra_pontos`,
     que confere o apelido e só troca o resultado se for **maior** que o recorde daquele apelido.
4. Vá em **Project Settings** > **API Keys** e copie duas coisas:
   - o **Project URL** (`https://xxxx.supabase.co`, fica em Settings > Data API);
   - a chave **publishable** (`sb_publishable_...`) ou, em projetos antigos, a **anon public**.
5. Me mande essas duas no chat. Eu coloco no começo do `index.html`, no bloco `RANKING`.

> A chave publishable pode ficar à vista no código: ela é feita para isso.
> **Nunca** mande nem coloque no jogo a chave **secret** / **service_role**: essa abre o banco inteiro.

## Parte 2 — Colocar o jogo no ar (GitHub Pages)

Você já tem o GitHub instalado e logado (conta `rafaelvalente2105-web`). Eu posso fazer isto por você:

1. Criar um repositório **público** chamado `gabriel-mosca` com os arquivos desta pasta.
   (O GitHub Pages grátis só funciona com repositório público. A sua música vai junto e fica pública.)
2. Ligar o **GitHub Pages** nele.
3. Em 1 ou 2 minutos o jogo fica no ar no endereço acima.

Se quiser fazer na mão: github.com > **New repository** > nome `gabriel-mosca` > Public > Create.
Depois **Add file** > **Upload files** > arraste `index.html` e `musica.mp3` > Commit.
Por fim, **Settings** > **Pages** > Branch `main`, pasta `/ (root)` > Save.

## Para atualizar depois

Toda vez que o jogo mudar, é só mandar os arquivos de novo para o repositório
(eu faço com `git push`). O endereço continua o mesmo.

## Bom saber

- Não tem login: qualquer um pode jogar com qualquer apelido, inclusive um que já existe.
  Para um ranking entre amigos funciona bem. Se um dia virar problema, dá para pôr login.
- Alguém que entenda de programação consegue mandar uma pontuação falsa (até 100.000 pontos).
  Se acontecer, é só apagar a linha no Supabase (Table Editor > ranking).
- O artifact no claude.ai continua sendo a versão de teste. Lá o ranking online não aparece,
  porque o claude.ai bloqueia conexões com outros sites.
