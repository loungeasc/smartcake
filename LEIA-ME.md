# Quiz SmartCake

Jogo de perguntas em tempo real (até ~150 jogadores) para eventos. Ecrã do anfitrião no projetor, jogadores no telemóvel.

- Jogadores: `https://<o-teu-dominio>/`
- Anfitrião: `https://<o-teu-dominio>/anfitriao`
- Senha do anfitrião: **croissant-canela-pralina-47** (para mudar, ver o topo de `quiz.sql`)

## 1. Supabase — já está feito
Projeto **Quiz SmartCake** (conta ASCCOM, região Paris), com o `quiz.sql` aplicado e o `config.js` preenchido.
O `quiz.sql` fica aqui só como referência, caso um dia seja preciso montar noutro projeto.

## 2. Vercel
Não há build: é um site estático.

**Opção A — linha de comandos** (na pasta do projeto):
```
npx vercel --prod
```
Responde *Enter* às perguntas (framework: Other, sem build command).

**Opção B — GitHub**
1. Cria um repositório e envia estes ficheiros.
2. Em vercel.com → **Add New → Project** → importa o repositório.
3. Framework Preset: **Other**. Build command: vazio. Output directory: vazio (raiz). **Deploy**.

Cada alteração enviada para o GitHub fica no ar sozinha.

**Domínio próprio (opcional):** no Vercel, **Settings → Domains** → `quiz.smartcake.pt`, e no DNS do domínio um registo `CNAME quiz → cname.vercel-dns.com`.
O endereço que aparece no projetor ajusta-se sozinho ao domínio onde o site está.

## 3. Mudar a marca
- `config.js` → nome, logótipo, questionário de exemplo.
- `marca/marca.css` → cores e tipo de letra.
- `marca/` → logótipo (`logo-claro.svg` para fundo escuro, `logo-original.svg`) e favicon.

## No dia
- Portátil no projetor: `/anfitriao` → senha → **Jogar** → **Ecrã inteiro**.
- Espaço / Enter / → avançam. Clicar num nome na sala de espera remove o jogador.
- No fim: **Descarregar resultados (CSV)**.
- Perguntas em Excel: **Descarregar modelo CSV**, preencher, **Importar CSV**.
