-- 02_silver_carteira.sql
-- Converte os tipos, padroniza nomes e cria colunas de apoio.
-- Nenhuma linha é removida: a silver tem as mesmas 1.246.418 linhas da bronze.

CREATE TEMP FUNCTION numero(texto STRING) AS (
  CAST(REPLACE(texto, ',', '.') AS NUMERIC)
);

CREATE OR REPLACE TABLE `credito-veiculos.silver.carteira_mensal` AS
SELECT
  -- Quando e onde
  CAST(data_base AS DATE) AS data_base,
  uf,
  CASE
    WHEN uf IN ('AC', 'AM', 'AP', 'PA', 'RO', 'RR', 'TO') THEN 'Norte'
    WHEN uf IN ('AL', 'BA', 'CE', 'MA', 'PB', 'PE', 'PI', 'RN', 'SE') THEN 'Nordeste'
    WHEN uf IN ('DF', 'GO', 'MS', 'MT') THEN 'Centro-Oeste'
    WHEN uf IN ('ES', 'MG', 'RJ', 'SP') THEN 'Sudeste'
    WHEN uf IN ('PR', 'RS', 'SC') THEN 'Sul'
  END AS regiao,

  -- Quem emprestou e quem pegou
  segmento AS tipo_instituicao,
  cnae_ocupacao AS ocupacao,
  porte AS faixa_renda,
  CASE porte
    WHEN 'Até 1 salário mínimo' THEN 1
    WHEN 'Mais de 1 a 2 salários mínimos' THEN 2
    WHEN 'Mais de 2 a 3 salários mínimos' THEN 3
    WHEN 'Mais de 3 a 5 salários mínimos' THEN 4
    WHEN 'Mais de 5 a 10 salários mínimos' THEN 5
    WHEN 'Mais de 10 a 20 salários mínimos' THEN 6
    WHEN 'Acima de 20 salários mínimos' THEN 7
    ELSE 99
  END AS ordem_renda,
  porte NOT IN ('Sem rendimento', 'Indisponível') AS renda_informada,

  -- Tipo do crédito
  origem AS destinacao,
  indexador,

  -- -1 não é uma quantidade: aparece em grupos muito pequenos. Vira nulo
  NULLIF(CAST(numero_de_operacoes AS INT64), -1) AS qtd_operacoes,

  -- Valores em reais
  numero(a_vencer_ate_90_dias) AS a_vencer_ate_90_dias,
  numero(a_vencer_de_91_ate_360_dias) AS a_vencer_91_a_360_dias,
  numero(a_vencer_de_361_ate_1080_dias) AS a_vencer_361_a_1080_dias,
  numero(a_vencer_de_1081_ate_1800_dias) AS a_vencer_1081_a_1800_dias,
  numero(a_vencer_de_1801_ate_5400_dias) AS a_vencer_1801_a_5400_dias,
  numero(a_vencer_acima_de_5400_dias) AS a_vencer_acima_5400_dias,
  numero(carteira_a_vencer) AS carteira_a_vencer,
  numero(vencido_de_15_ate_90_dias) AS vencido_15_a_90_dias,
  numero(vencido_acima_de_90_dias) AS vencido_acima_90_dias,
  numero(carteira_vencida) AS carteira_vencida,
  numero(carteira_ativa) AS carteira_ativa,
  numero(carteira_inadimplencia) AS carteira_inadimplente,
  numero(ativo_problematico) AS ativo_problematico,

  -- A regra contábil mudou em 01/2025 (Resolução CMN 4.966)
  CAST(data_base AS DATE) >= DATE '2025-01-01' AS regra_nova,

  arquivo_origem
FROM `credito-veiculos.bronze.scr_veiculos_pf`;

-- Conferência
SELECT
  COUNT(*) AS linhas,
  COUNTIF(regiao IS NULL) AS sem_regiao,
  COUNTIF(ordem_renda = 99 AND renda_informada) AS renda_nao_mapeada,
  COUNTIF(qtd_operacoes IS NULL) AS qtd_sem_informacao,
  ROUND(SUM(IF(data_base = '2026-10-31', carteira_ativa, 0)) / 1e9, 2) AS carteira_out26_bi,
  ROUND(SUM(IF(data_base = '2026-10-31', carteira_inadimplente, 0)) / 1e9, 2) AS atraso_out26_bi
FROM `credito-veiculos.silver.carteira_mensal`;
