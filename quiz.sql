-- =====================================================================
--  Quiz — SmartCake
--  Correr UMA vez no SQL Editor de um projeto Supabase (pode ser novo e vazio).
--
--  Cria só tabelas com prefixo quiz_. Não toca em nenhuma tabela existente.
--  Todas as tabelas têm RLS ativa e SEM acesso direto pela chave pública,
--  exceto leitura de quiz_salas (só estado do jogo, sem segredos),
--  necessária para o tempo real. Tudo o resto passa por funções.
--
--  Senha do anfitrião: ver o INSERT em quiz_config mais abaixo.
--  Para a mudar depois:
--    update public.quiz_config set senha_hash = extensions.crypt('NOVA', extensions.gen_salt('bf')) where id = 1;
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------
--  Tabelas
-- ---------------------------------------------------------------------
create table if not exists public.quiz_config (
  id          int primary key default 1 check (id = 1),
  senha_hash  text not null
);

create table if not exists public.quiz_questionarios (
  id          uuid primary key default gen_random_uuid(),
  titulo      text not null,
  perguntas   jsonb not null,
  atualizado  timestamptz not null default now()
);

create table if not exists public.quiz_salas (
  id               uuid primary key default gen_random_uuid(),
  pin              text not null unique,
  titulo           text not null,
  estado           text not null default 'lobby'
                   check (estado in ('lobby','pergunta','revelar','ranking','fim')),
  pergunta_idx     int  not null default -1,
  total_perguntas  int  not null,
  pergunta_inicio  timestamptz,
  versao           int  not null default 0,
  criada           timestamptz not null default now()
);

create table if not exists public.quiz_salas_segredo (
  sala_id     uuid primary key references public.quiz_salas(id) on delete cascade,
  host_token  uuid not null default gen_random_uuid() unique
);

create table if not exists public.quiz_perguntas (
  sala_id  uuid not null references public.quiz_salas(id) on delete cascade,
  idx      int  not null,
  texto    text not null,
  opcoes   text[] not null,
  correta  int  not null,
  tempo    int  not null,
  imagem   text,
  primary key (sala_id, idx)
);

create table if not exists public.quiz_jogadores (
  id         uuid primary key default gen_random_uuid(),
  sala_id    uuid not null references public.quiz_salas(id) on delete cascade,
  nome       text not null,
  token      uuid not null default gen_random_uuid() unique,
  pontos     int  not null default 0,
  sequencia  int  not null default 0,
  entrou     timestamptz not null default now()
);
create unique index if not exists quiz_jogadores_nome_unico
  on public.quiz_jogadores (sala_id, lower(nome));

create table if not exists public.quiz_respostas (
  jogador_id  uuid not null references public.quiz_jogadores(id) on delete cascade,
  sala_id     uuid not null references public.quiz_salas(id) on delete cascade,
  idx         int  not null,
  opcao       int  not null,
  correta     boolean not null,
  pontos      int  not null,
  ms          int  not null,
  respondida  timestamptz not null default now(),
  primary key (jogador_id, idx)
);
create index if not exists quiz_respostas_sala_idx on public.quiz_respostas (sala_id, idx);

-- ---------------------------------------------------------------------
--  Segurança: RLS em tudo, chave pública só lê quiz_salas
-- ---------------------------------------------------------------------
alter table public.quiz_config        enable row level security;
alter table public.quiz_questionarios enable row level security;
alter table public.quiz_salas         enable row level security;
alter table public.quiz_salas_segredo enable row level security;
alter table public.quiz_perguntas     enable row level security;
alter table public.quiz_jogadores     enable row level security;
alter table public.quiz_respostas     enable row level security;

revoke all on public.quiz_config, public.quiz_questionarios, public.quiz_salas,
              public.quiz_salas_segredo, public.quiz_perguntas,
              public.quiz_jogadores, public.quiz_respostas
  from anon, authenticated;
grant select on public.quiz_salas to anon, authenticated;

drop policy if exists quiz_salas_ler on public.quiz_salas;
create policy quiz_salas_ler on public.quiz_salas
  for select to anon, authenticated using (true);

-- Senha do anfitrião (muda-a se quiseres — ver topo do ficheiro)
insert into public.quiz_config (id, senha_hash)
values (1, extensions.crypt('croissant-canela-pralina-47', extensions.gen_salt('bf')))
on conflict (id) do nothing;

-- ---------------------------------------------------------------------
--  Funções internas
-- ---------------------------------------------------------------------
create or replace function public.quiz__senha_ok(p_senha text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
declare h text;
begin
  select senha_hash into h from quiz_config where id = 1;
  if h is null or p_senha is null or crypt(p_senha, h) <> h then
    perform pg_sleep(0.6);
    return false;
  end if;
  return true;
end $$;

create or replace function public.quiz__sala_do_host(p_token uuid)
returns public.quiz_salas language plpgsql security definer set search_path = public as $$
declare s quiz_salas;
begin
  select q.* into s from quiz_salas q join quiz_salas_segredo g on g.sala_id = q.id
   where g.host_token = p_token;
  if not found then raise exception 'sala_invalida'; end if;
  return s;
end $$;

create or replace function public.quiz__validar_perguntas(p jsonb)
returns void language plpgsql set search_path = public as $$
declare q jsonb; n int;
begin
  if jsonb_typeof(p) <> 'array' or jsonb_array_length(p) = 0 then
    raise exception 'sem_perguntas';
  end if;
  if jsonb_array_length(p) > 100 then raise exception 'demasiadas_perguntas'; end if;
  for q in select * from jsonb_array_elements(p) loop
    n := jsonb_array_length(q->'opcoes');
    if coalesce(trim(q->>'texto'), '') = '' then raise exception 'pergunta_sem_texto'; end if;
    if n < 2 or n > 4 then raise exception 'opcoes_invalidas'; end if;
    if coalesce((q->>'correta')::int, -1) < 0 or (q->>'correta')::int >= n then raise exception 'correta_invalida'; end if;
    if coalesce((q->>'tempo')::int, 0) < 5 or (q->>'tempo')::int > 240 then raise exception 'tempo_invalido'; end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------
--  Anfitrião: login e questionários guardados
-- ---------------------------------------------------------------------
create or replace function public.quiz_login(p_senha text)
returns boolean language sql security definer set search_path = public as $$
  select quiz__senha_ok(p_senha);
$$;

create or replace function public.quiz_listar(p_senha text)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not quiz__senha_ok(p_senha) then raise exception 'senha_errada'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
            'id', id, 'titulo', titulo, 'perguntas', perguntas, 'atualizado', atualizado)
            order by atualizado desc) from quiz_questionarios), '[]'::jsonb);
end $$;

create or replace function public.quiz_guardar(p_senha text, p_id uuid, p_titulo text, p_perguntas jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not quiz__senha_ok(p_senha) then raise exception 'senha_errada'; end if;
  perform quiz__validar_perguntas(p_perguntas);
  insert into quiz_questionarios (id, titulo, perguntas, atualizado)
  values (coalesce(p_id, gen_random_uuid()), left(trim(p_titulo), 120), p_perguntas, now())
  on conflict (id) do update set titulo = excluded.titulo, perguntas = excluded.perguntas, atualizado = now()
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.quiz_apagar(p_senha text, p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not quiz__senha_ok(p_senha) then raise exception 'senha_errada'; end if;
  delete from quiz_questionarios where id = p_id;
end $$;

-- ---------------------------------------------------------------------
--  Anfitrião: jogo
-- ---------------------------------------------------------------------
create or replace function public.quiz_criar_sala(p_senha text, p_titulo text, p_perguntas jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_pin text; v_sala uuid; v_token uuid; q jsonb; i int := 0;
begin
  if not quiz__senha_ok(p_senha) then raise exception 'senha_errada'; end if;
  perform quiz__validar_perguntas(p_perguntas);

  -- limpeza de salas antigas
  delete from quiz_salas where criada < now() - interval '2 days';

  loop
    v_pin := lpad((floor(random() * 900000) + 100000)::int::text, 6, '0');
    exit when not exists (select 1 from quiz_salas where pin = v_pin);
  end loop;

  insert into quiz_salas (pin, titulo, total_perguntas)
  values (v_pin, left(trim(p_titulo), 120), jsonb_array_length(p_perguntas))
  returning id into v_sala;
  insert into quiz_salas_segredo (sala_id) values (v_sala) returning host_token into v_token;

  for q in select * from jsonb_array_elements(p_perguntas) loop
    insert into quiz_perguntas (sala_id, idx, texto, opcoes, correta, tempo, imagem)
    values (v_sala, i, trim(q->>'texto'),
            array(select trim(x) from jsonb_array_elements_text(q->'opcoes') x),
            (q->>'correta')::int, (q->>'tempo')::int, nullif(trim(q->>'imagem'), ''));
    i := i + 1;
  end loop;

  return jsonb_build_object('pin', v_pin, 'token', v_token, 'sala_id', v_sala);
end $$;

create or replace function public.quiz_host_estado(p_token uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s quiz_salas; v_resp int; v_jog jsonb; v_dist jsonb; v_perg jsonb;
begin
  s := quiz__sala_do_host(p_token);

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', j.id, 'nome', j.nome, 'pontos', j.pontos, 'sequencia', j.sequencia,
           'ganhos', coalesce(r.pontos, 0), 'respondeu', r.jogador_id is not null,
           'correta', coalesce(r.correta, false))
           order by j.pontos desc, j.entrou), '[]'::jsonb)
    into v_jog
    from quiz_jogadores j
    left join quiz_respostas r on r.jogador_id = j.id and r.idx = s.pergunta_idx
   where j.sala_id = s.id;

  select count(*) into v_resp from quiz_respostas where sala_id = s.id and idx = s.pergunta_idx;

  select coalesce(jsonb_agg(c order by o), '[]'::jsonb) into v_dist from (
    select o, (select count(*) from quiz_respostas r
                where r.sala_id = s.id and r.idx = s.pergunta_idx and r.opcao = o) c
      from generate_series(0, 3) o) t;

  select jsonb_build_object('texto', texto, 'opcoes', to_jsonb(opcoes), 'correta', correta,
                            'tempo', tempo, 'imagem', imagem)
    into v_perg from quiz_perguntas where sala_id = s.id and idx = s.pergunta_idx;

  return jsonb_build_object(
    'pin', s.pin, 'titulo', s.titulo, 'estado', s.estado, 'idx', s.pergunta_idx,
    'total', s.total_perguntas, 'jogadores', v_jog, 'respostas', v_resp,
    'distribuicao', v_dist, 'pergunta', v_perg,
    'decorrido_ms', case when s.pergunta_inicio is null then null
                         else (extract(epoch from now() - s.pergunta_inicio) * 1000)::int end);
end $$;

create or replace function public.quiz_abrir_pergunta(p_token uuid, p_idx int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s quiz_salas;
begin
  s := quiz__sala_do_host(p_token);
  if p_idx < 0 or p_idx >= s.total_perguntas then raise exception 'pergunta_invalida'; end if;
  update quiz_salas set estado = 'pergunta', pergunta_idx = p_idx, pergunta_inicio = now(),
                        versao = versao + 1
   where id = s.id;
  return quiz_host_estado(p_token);
end $$;

create or replace function public.quiz_revelar(p_token uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s quiz_salas;
begin
  s := quiz__sala_do_host(p_token);
  if s.estado = 'pergunta' then
    -- quem não respondeu perde a sequência
    update quiz_jogadores j set sequencia = 0
     where j.sala_id = s.id
       and not exists (select 1 from quiz_respostas r where r.jogador_id = j.id and r.idx = s.pergunta_idx);
    update quiz_salas set estado = 'revelar', versao = versao + 1 where id = s.id;
  end if;
  return quiz_host_estado(p_token);
end $$;

create or replace function public.quiz_mostrar_ranking(p_token uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s quiz_salas;
begin
  s := quiz__sala_do_host(p_token);
  update quiz_salas set estado = 'ranking', versao = versao + 1 where id = s.id;
  return quiz_host_estado(p_token);
end $$;

create or replace function public.quiz_terminar(p_token uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s quiz_salas;
begin
  s := quiz__sala_do_host(p_token);
  update quiz_salas set estado = 'fim', versao = versao + 1 where id = s.id;
  return quiz_host_estado(p_token);
end $$;

create or replace function public.quiz_expulsar(p_token uuid, p_jogador uuid)
returns void language plpgsql security definer set search_path = public as $$
declare s quiz_salas;
begin
  s := quiz__sala_do_host(p_token);
  delete from quiz_jogadores where id = p_jogador and sala_id = s.id;
  update quiz_salas set versao = versao + 1 where id = s.id;
end $$;

-- ---------------------------------------------------------------------
--  Jogadores
-- ---------------------------------------------------------------------
create or replace function public.quiz_verificar_pin(p_pin text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s quiz_salas;
begin
  select * into s from quiz_salas where pin = trim(p_pin);
  if not found or s.estado = 'fim' then return jsonb_build_object('ok', false); end if;
  return jsonb_build_object('ok', true, 'titulo', s.titulo, 'estado', s.estado);
end $$;

create or replace function public.quiz_entrar(p_pin text, p_nome text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s quiz_salas; v_nome text; v_token uuid;
begin
  select * into s from quiz_salas where pin = trim(p_pin);
  if not found or s.estado = 'fim' then raise exception 'pin_invalido'; end if;
  v_nome := left(regexp_replace(trim(coalesce(p_nome, '')), '\s+', ' ', 'g'), 20);
  if length(v_nome) < 2 then raise exception 'nome_curto'; end if;
  if (select count(*) from quiz_jogadores where sala_id = s.id) >= 150 then
    raise exception 'sala_cheia';
  end if;
  begin
    insert into quiz_jogadores (sala_id, nome) values (s.id, v_nome) returning token into v_token;
  exception when unique_violation then
    raise exception 'nome_em_uso';
  end;
  update quiz_salas set versao = versao + 1 where id = s.id;
  return jsonb_build_object('token', v_token, 'nome', v_nome, 'sala_id', s.id, 'pin', s.pin);
end $$;

create or replace function public.quiz_jogador_estado(p_token uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare j quiz_jogadores; s quiz_salas; p quiz_perguntas; r quiz_respostas;
        v_pos int; v_n int; v_res jsonb; v_restante int; v_frente jsonb;
begin
  select * into j from quiz_jogadores where token = p_token;
  if not found then return jsonb_build_object('expulso', true); end if;
  select * into s from quiz_salas where id = j.sala_id;
  select * into p from quiz_perguntas where sala_id = s.id and idx = s.pergunta_idx;
  select * into r from quiz_respostas where jogador_id = j.id and idx = s.pergunta_idx;

  select pos, n into v_pos, v_n from (
    select id, rank() over (order by pontos desc) pos, count(*) over () n
      from quiz_jogadores where sala_id = s.id) t where t.id = j.id;

  -- quem está imediatamente à frente (para "estás a X pontos de ...")
  select jsonb_build_object('nome', nome, 'diferenca', pontos - j.pontos) into v_frente
    from quiz_jogadores where sala_id = s.id and pontos > j.pontos
   order by pontos asc limit 1;

  v_res := jsonb_build_object(
    'nome', j.nome, 'titulo', s.titulo, 'estado', s.estado, 'versao', s.versao,
    'idx', s.pergunta_idx, 'total', s.total_perguntas,
    'pontos', j.pontos, 'sequencia', j.sequencia, 'posicao', v_pos, 'jogadores', v_n,
    'frente', v_frente,
    'respondeu', r.jogador_id is not null, 'minha_opcao', r.opcao);

  if s.estado = 'pergunta' and p.idx is not null then
    -- durante a pergunta não se revela se a resposta dada estava certa
    v_res := (v_res - 'posicao' - 'frente' - 'sequencia')
             || jsonb_build_object('pontos', j.pontos - coalesce(r.pontos, 0));
    v_restante := greatest(0, p.tempo * 1000 - (extract(epoch from now() - s.pergunta_inicio) * 1000)::int);
    v_res := v_res || jsonb_build_object(
      'pergunta', jsonb_build_object('texto', p.texto, 'opcoes', to_jsonb(p.opcoes), 'tempo', p.tempo),
      'restante_ms', v_restante);
  elsif s.estado in ('revelar', 'ranking') and p.idx is not null then
    v_res := v_res || jsonb_build_object(
      'pergunta', jsonb_build_object('texto', p.texto, 'opcoes', to_jsonb(p.opcoes), 'correta', p.correta),
      'acertou', coalesce(r.correta, false), 'ganhos', coalesce(r.pontos, 0));
  end if;
  return v_res;
end $$;

create or replace function public.quiz_responder(p_token uuid, p_idx int, p_opcao int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare j quiz_jogadores; s quiz_salas; p quiz_perguntas; v_ms int; v_ok boolean; v_pts int := 0;
begin
  select * into j from quiz_jogadores where token = p_token;
  if not found then raise exception 'jogador_invalido'; end if;
  select * into s from quiz_salas where id = j.sala_id;
  if s.estado <> 'pergunta' or s.pergunta_idx <> p_idx then
    return jsonb_build_object('ok', false, 'motivo', 'fora_de_tempo');
  end if;
  select * into p from quiz_perguntas where sala_id = s.id and idx = p_idx;
  if p_opcao < 0 or p_opcao >= array_length(p.opcoes, 1) then raise exception 'opcao_invalida'; end if;

  v_ms := (extract(epoch from now() - s.pergunta_inicio) * 1000)::int;
  if v_ms > p.tempo * 1000 + 1500 then
    return jsonb_build_object('ok', false, 'motivo', 'fora_de_tempo');
  end if;
  v_ms := least(v_ms, p.tempo * 1000);

  v_ok := (p_opcao = p.correta);
  if v_ok then
    -- 1000 pontos se instantâneo, 500 no último segundo, + bónus de sequência
    v_pts := round(1000 * (1 - (v_ms::numeric / (p.tempo * 1000)) / 2))::int
             + least(j.sequencia, 5) * 50;
  end if;

  insert into quiz_respostas (jogador_id, sala_id, idx, opcao, correta, pontos, ms)
  values (j.id, s.id, p_idx, p_opcao, v_ok, v_pts, v_ms)
  on conflict (jogador_id, idx) do nothing;
  if not found then return jsonb_build_object('ok', false, 'motivo', 'ja_respondeu'); end if;

  update quiz_jogadores
     set pontos = pontos + v_pts,
         sequencia = case when v_ok then sequencia + 1 else 0 end
   where id = j.id;
  return jsonb_build_object('ok', true);
end $$;

-- ---------------------------------------------------------------------
--  Permissões das funções
-- ---------------------------------------------------------------------
revoke execute on function public.quiz__senha_ok(text)            from public, anon, authenticated;
revoke execute on function public.quiz__sala_do_host(uuid)        from public, anon, authenticated;
revoke execute on function public.quiz__validar_perguntas(jsonb)  from public, anon, authenticated;

grant execute on function
  public.quiz_login(text),
  public.quiz_listar(text),
  public.quiz_guardar(text, uuid, text, jsonb),
  public.quiz_apagar(text, uuid),
  public.quiz_criar_sala(text, text, jsonb),
  public.quiz_host_estado(uuid),
  public.quiz_abrir_pergunta(uuid, int),
  public.quiz_revelar(uuid),
  public.quiz_mostrar_ranking(uuid),
  public.quiz_terminar(uuid),
  public.quiz_expulsar(uuid, uuid),
  public.quiz_verificar_pin(text),
  public.quiz_entrar(text, text),
  public.quiz_jogador_estado(uuid),
  public.quiz_responder(uuid, int, int)
to anon, authenticated;

-- ---------------------------------------------------------------------
--  Tempo real: os telemóveis ouvem as mudanças em quiz_salas
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
                      where pubname = 'supabase_realtime' and tablename = 'quiz_salas') then
    alter publication supabase_realtime add table public.quiz_salas;
  end if;
end $$;
