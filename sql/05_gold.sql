-- 05_gold.sql
-- Tabelas prontas para o painel: 3 dimensões, 3 fatos e 1 resumo por UF e renda.

-- Escolhas do projeto (não são regras do Banco Central). Mude aqui se quiser testar.
DECLARE tamanho_minimo NUMERIC DEFAULT 200000000;  -- R$ 200 mi: abaixo disso, o % oscila demais
DECLARE limite_baixo NUMERIC DEFAULT 0.8;          -- até 80% da média: atraso baixo
DECLARE limite_alto NUMERIC DEFAULT 1.2;           -- 120% da média ou mais: atraso alto
DECLARE mes_atual DATE DEFAULT (
  SELECT MAX(data_base) FROM `credito-veiculos.silver.carteira_mensal`
);
DECLARE mes_ano_antes DATE DEFAULT LAST_DAY(DATE_SUB(mes_atual, INTERVAL 12 MONTH));

-- 1. Calendário, um dia por linha (o Power BI exige dias sem buracos)
CREATE OR REPLACE TABLE `credito-veiculos.gold.dim_calendario` AS
SELECT
  dia AS data,
  EXTRACT(YEAR FROM dia) AS ano,
  EXTRACT(MONTH FROM dia) AS mes,
  EXTRACT(YEAR FROM dia) * 100 + EXTRACT(MONTH FROM dia) AS ano_mes,
  dia = LAST_DAY(dia) AS fim_de_mes,
  dia >= DATE '2025-01-01' AS regra_nova
FROM UNNEST(GENERATE_DATE_ARRAY(DATE '2006-01-01', LAST_DAY(mes_atual, YEAR))) AS dia;

-- 2. Estados
CREATE OR REPLACE TABLE `credito-veiculos.gold.dim_uf` AS
SELECT DISTINCT uf, regiao
FROM `credito-veiculos.silver.carteira_mensal`;

-- 3. Faixas de renda, com a ordem certa
CREATE OR REPLACE TABLE `credito-veiculos.gold.dim_faixa_renda` AS
SELECT DISTINCT
  faixa_renda,
  IF(faixa_renda = 'Indisponível', 9, IF(faixa_renda = 'Sem rendimento', 8, ordem_renda)) AS ordem_renda,
  renda_informada
FROM `credito-veiculos.silver.carteira_mensal`;

-- 4. Carteira por mês, UF, tipo de instituição e renda
CREATE OR REPLACE TABLE `credito-veiculos.gold.fato_carteira` AS
SELECT
  data_base,
  uf,
  tipo_instituicao,
  faixa_renda,
  SUM(carteira_ativa) AS carteira_ativa,
  SUM(carteira_inadimplente) AS carteira_inadimplente,
  SUM(vencido_15_a_90_dias) AS vencido_15_a_90_dias
FROM `credito-veiculos.silver.carteira_mensal`
GROUP BY data_base, uf, tipo_instituicao, faixa_renda;

-- 5. Indicadores por mês, com o fator que traz valores antigos para reais de hoje
CREATE OR REPLACE TABLE `credito-veiculos.gold.fato_indicadores` AS
WITH ipca AS (
  SELECT
    *,
    EXP(SUM(LN(1 + CAST(ipca_mes AS FLOAT64) / 100)) OVER (ORDER BY data_base)) AS indice_ipca
  FROM `credito-veiculos.silver.indicadores_mensais`
  WHERE data_base <= mes_atual
)
SELECT
  * EXCEPT (indice_ipca),
  MAX(IF(data_base = mes_atual, indice_ipca, NULL)) OVER () / indice_ipca AS fator_inflacao
FROM ipca;

-- 6. Safras por ano de contratação, prazo e idade
CREATE OR REPLACE TABLE `credito-veiculos.gold.fato_safras` AS
WITH meses AS (
  SELECT ano_safra, idade_meses, COUNT(DISTINCT mes_contratacao) AS meses_na_idade
  FROM `credito-veiculos.silver.safras`
  GROUP BY ano_safra, idade_meses
)
SELECT
  s.ano_safra,
  s.faixa_prazo,
  s.ordem_prazo,
  s.idade_meses,
  -- Só compare anos em que os 12 meses de contratação já chegaram a esta idade
  m.meses_na_idade = 12 AS ano_completo,
  SUM(s.valor_contratado) AS valor_contratado,
  SUM(s.valor_problema) AS valor_problema
FROM `credito-veiculos.silver.safras` AS s
JOIN meses AS m
  ON m.ano_safra = s.ano_safra AND m.idade_meses = s.idade_meses
GROUP BY s.ano_safra, s.faixa_prazo, s.ordem_prazo, s.idade_meses, m.meses_na_idade;

-- 7. Resumo por UF e renda no último mês, com um primeiro sinal
CREATE OR REPLACE TABLE `credito-veiculos.gold.resumo_uf_renda` AS
WITH grupos AS (
  SELECT
    uf,
    faixa_renda,
    SUM(IF(data_base = mes_atual, carteira_ativa, 0)) AS carteira,
    SUM(IF(data_base = mes_atual, carteira_inadimplente, 0)) AS atraso,
    SUM(IF(data_base = mes_ano_antes, carteira_ativa, 0)) AS carteira_antes,
    SUM(IF(data_base = mes_ano_antes, carteira_inadimplente, 0)) AS atraso_antes
  FROM `credito-veiculos.silver.carteira_mensal`
  WHERE renda_informada AND data_base IN (mes_atual, mes_ano_antes)
  GROUP BY uf, faixa_renda
),
medidas AS (
  SELECT
    *,
    100 * atraso / carteira AS inadimplencia_pct,
    100 * atraso / carteira - 100 * atraso_antes / carteira_antes AS variacao_12m_pp,
    100 * (carteira / carteira_antes - 1) AS crescimento_12m_pct,
    100 * SUM(atraso) OVER () / SUM(carteira) OVER () AS media_pct,
    100 * SUM(atraso) OVER () / SUM(carteira) OVER ()
      - 100 * SUM(atraso_antes) OVER () / SUM(carteira_antes) OVER () AS variacao_media_pp
  FROM grupos
)
SELECT
  mes_atual AS data_base,
  uf,
  faixa_renda,
  carteira,
  atraso,
  ROUND(inadimplencia_pct, 2) AS inadimplencia_pct,
  ROUND(variacao_12m_pp, 2) AS variacao_12m_pp,
  ROUND(crescimento_12m_pct, 1) AS crescimento_12m_pct,
  CASE
    WHEN carteira < tamanho_minimo THEN 'Pequeno demais'
    WHEN inadimplencia_pct >= limite_alto * media_pct THEN 'Segurar'
    WHEN inadimplencia_pct <= limite_baixo * media_pct
      AND variacao_12m_pp <= variacao_media_pp THEN 'Crescer'
    ELSE 'Manter'
  END AS sinal
FROM medidas;

-- Conferência 1: a gold precisa somar o mesmo que a silver
SELECT
  (SELECT COUNT(*) FROM `credito-veiculos.gold.fato_carteira`) AS linhas_carteira,
  (SELECT COUNT(*) FROM `credito-veiculos.gold.fato_indicadores`) AS linhas_indicadores,
  (SELECT COUNT(*) FROM `credito-veiculos.gold.fato_safras`) AS linhas_safras,
  (SELECT SUM(carteira_ativa) FROM `credito-veiculos.gold.fato_carteira`)
    - (SELECT SUM(carteira_ativa) FROM `credito-veiculos.silver.carteira_mensal`) AS diferenca_carteira,
  (SELECT SUM(valor_problema) FROM `credito-veiculos.gold.fato_safras`)
    - (SELECT SUM(valor_problema) FROM `credito-veiculos.silver.safras`) AS diferenca_safras;

-- Conferência 2: como ficaram os grupos
SELECT
  sinal,
  COUNT(*) AS grupos,
  ROUND(SUM(carteira) / 1e9, 1) AS carteira_bi,
  ROUND(100 * SUM(atraso) / SUM(carteira), 2) AS inadimplencia_pct
FROM `credito-veiculos.gold.resumo_uf_renda`
GROUP BY sinal
ORDER BY inadimplencia_pct;
