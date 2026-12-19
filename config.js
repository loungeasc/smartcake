// Configuração do quiz
window.QUIZ_CONFIG = {
  // Supabase > Project Settings > API: "Project URL" e a chave publishable/anon.
  // A chave pública pode estar aqui: as tabelas do quiz estão fechadas e só se mexe nelas pelas funções.
  SUPABASE_URL: 'https://jolgxklbvgywrknssexl.supabase.co',
  SUPABASE_KEY: 'sb_publishable_1_2rB__3dIttXK9bGtBjTw_Zc44x9Rb',

  // Endereço mostrado no ecrã do projetor. Vazio = usa o endereço onde o site está (recomendado no Vercel).
  ENDERECO_JOGADORES: '',

  // Quantos lugares são premiados: aparecem todos na classificação e no ecrã final
  PREMIADOS: 6,

  // Nas últimas N perguntas a classificação não aparece (nem no projetor nem nos telemóveis),
  // para guardar a surpresa até à revelação dos vencedores. 1 = só a última.
  SEM_CLASSIFICACAO_NAS_ULTIMAS: 5,

  MARCA: {
    nome: 'Quiz SmartCake',
    logo: 'marca/logo-claro.svg',      // versão clara, para fundo escuro
    assinatura: 'Intelligent Bakery & Pastry'
  },

  // Questionário de exemplo (botão "Criar um questionário de exemplo" e modelo CSV)
  EXEMPLO: [
    { texto: 'Que ingrediente faz a massa do pão crescer?', opcoes: ['Sal', 'Fermento', 'Açúcar', 'Manteiga'], correta: 1, tempo: 20 },
    { texto: 'O pastel de nata é tradicionalmente associado a que zona de Lisboa?', opcoes: ['Alfama', 'Chiado', 'Belém', 'Baixa'], correta: 2, tempo: 20 },
    { texto: 'A massa do croissant é uma massa folhada levedada, feita com manteiga.', opcoes: ['Verdadeiro', 'Falso'], correta: 0, tempo: 15 },
    { texto: 'No bolo-rei tradicional, quem encontra a fava…', opcoes: ['Ganha um prémio', 'Paga o bolo-rei seguinte', 'Faz um pedido', 'Corta o bolo'], correta: 1, tempo: 20 },
    { texto: 'Que parte do ovo se usa para fazer suspiros?', opcoes: ['Gema', 'Ovo inteiro', 'Casca', 'Clara'], correta: 3, tempo: 15 },
    { texto: 'A que temperatura, mais ou menos, se coze o pão num forno?', opcoes: ['120 °C', '160 °C', '230 °C', '320 °C'], correta: 2, tempo: 20 }
  ]
};
