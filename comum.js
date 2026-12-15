// Quiz — código partilhado entre o anfitrião e os jogadores
(function () {
  const cfg = window.QUIZ_CONFIG || {};
  const configurado = cfg.SUPABASE_URL && !/COLOCAR-AQUI/.test(cfg.SUPABASE_URL + cfg.SUPABASE_KEY);
  const sb = configurado
    ? window.supabase.createClient(cfg.SUPABASE_URL, cfg.SUPABASE_KEY, {
        auth: { persistSession: false, autoRefreshToken: false },
        realtime: { params: { eventsPerSecond: 5 } }
      })
    : null;

  const MENSAGENS = {
    senha_errada: 'Senha errada.',
    sala_invalida: 'Esta sessão de jogo já não existe.',
    pin_invalido: 'Não encontrámos nenhum jogo com esse PIN.',
    nome_curto: 'O nome precisa de pelo menos 2 letras.',
    nome_em_uso: 'Já há alguém com esse nome. Experimenta outro.',
    sala_cheia: 'O jogo está cheio.',
    sem_perguntas: 'O questionário não tem perguntas.',
    demasiadas_perguntas: 'Máximo de 100 perguntas.',
    pergunta_sem_texto: 'Há uma pergunta sem texto.',
    opcoes_invalidas: 'Cada pergunta precisa de 2 a 4 respostas.',
    correta_invalida: 'Há uma pergunta sem resposta certa marcada.',
    tempo_invalido: 'O tempo tem de estar entre 5 e 240 segundos.',
    jogador_invalido: 'Foste removido do jogo.',
    opcao_invalida: 'Resposta inválida.'
  };

  function traduzErro(e) {
    const m = (e && e.message) || String(e || '');
    for (const k in MENSAGENS) if (m.includes(k)) return MENSAGENS[k];
    if (/fetch|network|Failed/i.test(m)) return 'Sem ligação à internet. A tentar de novo…';
    return 'Ocorreu um erro: ' + m;
  }

  async function rpc(nome, args) {
    if (!sb) throw new Error('O ficheiro config.js ainda não tem o URL e a chave do Supabase.');
    const { data, error } = await sb.rpc(nome, args || {});
    if (error) throw new Error(error.message || 'erro');
    return data;
  }

  // Ouve mudanças numa sala (tempo real). Devolve { ligado(), parar() }.
  function ouvirSala(pin, aoMudar) {
    let ligado = false;
    if (!sb) return { ligado: () => false, parar() {} };
    const canal = sb.channel('quiz-' + pin)
      .on('postgres_changes',
          { event: '*', schema: 'public', table: 'quiz_salas', filter: 'pin=eq.' + pin },
          (p) => aoMudar(p.new))
      .subscribe((estado) => { ligado = estado === 'SUBSCRIBED'; });
    return { ligado: () => ligado, parar() { sb.removeChannel(canal); } };
  }

  const guardar = {
    ler(k, sessao) { try { return JSON.parse((sessao ? sessionStorage : localStorage).getItem(k)); } catch (e) { return null; } },
    escrever(k, v, sessao) { try { (sessao ? sessionStorage : localStorage).setItem(k, JSON.stringify(v)); } catch (e) {} },
    apagar(k, sessao) { try { (sessao ? sessionStorage : localStorage).removeItem(k); } catch (e) {} }
  };

  let toastT;
  function toast(msg, erro) {
    let el = document.querySelector('.toast');
    if (!el) { el = document.createElement('div'); el.className = 'toast'; el.setAttribute('role', 'status'); document.body.appendChild(el); }
    el.textContent = msg;
    el.classList.toggle('err', !!erro);
    el.classList.add('show');
    clearTimeout(toastT);
    toastT = setTimeout(() => el.classList.remove('show'), erro ? 4500 : 2600);
  }

  function esc(s) {
    return String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  }

  const LETRAS = ['A', 'B', 'C', 'D'];
  const CLASSES = ['opt-a', 'opt-b', 'opt-c', 'opt-d'];

  const MARCA = Object.assign({ nome: 'Quiz', logo: '', assinatura: '' }, cfg.MARCA || {});

  // Logótipo (ou marca de 4 quadrados) + texto opcional
  function marca(texto) {
    const logo = MARCA.logo
      ? '<img class="brand-logo" src="' + esc(MARCA.logo) + '" alt="' + esc(MARCA.nome) + '">'
      : '<span class="brand-mark"><i></i><i></i><i></i><i></i></span>';
    const t = texto == null ? (MARCA.logo ? '' : MARCA.nome) : texto;
    return logo + (t ? (MARCA.logo ? '<span class="brand-sep"></span>' : '') + '<span class="brand-txt">' + esc(t) + '</span>' : '');
  }

  // Endereço que os jogadores devem abrir (sem https://)
  function enderecoJogadores() {
    if (cfg.ENDERECO_JOGADORES) return cfg.ENDERECO_JOGADORES.replace(/^https?:\/\//, '').replace(/\/$/, '');
    const pasta = location.pathname.replace(/[^/]*$/, '').replace(/\/$/, '');
    return location.host + pasta;
  }

  function ordinal(n) { return n + '.º'; }
  function pts(n) { return Number(n || 0).toLocaleString('pt-PT'); }

  window.QZ = { cfg, MARCA, marca, enderecoJogadores, configurado, sb, rpc, ouvirSala, traduzErro, guardar, toast, esc, LETRAS, CLASSES, ordinal, pts };
})();

// Nome da marca no separador do browser e preenchimento dos blocos [data-marca]
document.addEventListener('DOMContentLoaded', function () {
  document.title = document.title.replace('Quiz', QZ.MARCA.nome);
  document.querySelectorAll('[data-marca]').forEach(function (el) { el.innerHTML = QZ.marca(el.dataset.marca || null); });
});
