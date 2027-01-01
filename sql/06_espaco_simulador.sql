-- 06_espaco_simulador.sql
-- Cria as tabelas das duas páginas novas do painel:
--   "Espaço para crescer"         -> gold.espaco_uf e gold.publico_profissao
--   "Qual carro cabe no bolso?"   -> gold.renda_uf (os carros estão no 07_carros.sql)
-- Público das duas: pessoa física com renda acima de 5 salários mínimos.

DECLARE mes_atual DATE DEFAULT DATE '2026-10-31';
-- 5 salários mínimos de 2024 em um ano (a renda da Receita é de 2024)
DECLARE corte_renda FLOAT64 DEFAULT 5 * 1412 * 12;

-- 1. Bronze: os arquivos como vieram, tudo em texto
LOAD DATA OVERWRITE `credito-veiculos.bronze.renda_uf`
(
  ano_renda STRING,
  uf STRING,
  centil STRING,
  contribuintes STRING,
  limite_superior STRING,
  soma_renda STRING
)
FROM FILES (
  format = 'CSV',
  uris = ['gs://credito-veiculos-bronze/renda/renda_uf.csv'],
  field_delimiter = ';',
  skip_leading_rows = 1
);

LOAD DATA OVERWRITE `credito-veiculos.bronze.dividas_pf`
(
  data_base STRING,
  uf STRING,
  porte STRING,
  modalidade STRING,
  submodalidade STRING,
  carteira_ativa STRING,
  carteira_inadimplencia STRING
)
FROM FILES (
  format = 'CSV',
  uris = ['gs://credito-veiculos-bronze/dividas/dividas_pf.csv'],
  field_delimiter = ';',
  skip_leading_rows = 1
);

-- 2. Silver: tipos certos
CREATE OR REPLACE TABLE `credito-veiculos.silver.renda_uf` AS
SELECT
  CAST(ano_renda AS INT64) AS ano_renda,
  uf,
  CAST(centil AS INT64) AS centil,
  CAST(contribuintes AS INT64) AS contribuintes,
  CAST(limite_superior AS FLOAT64) AS limite_superior,
  CAST(soma_renda AS FLOAT64) AS soma_renda
FROM `credito-veiculos.bronze.renda_uf`;

CREATE OR REPLACE TABLE `credito-veiculos.silver.dividas_pf` AS
SELECT
  CAST(data_base AS DATE) AS data_base,
  uf,
  porte AS faixa_renda,
  modalidade,
  submodalidade,
  CAST(carteira_ativa AS NUMERIC) AS carteira_ativa,
  CAST(carteira_inadimplencia AS NUMERIC) AS carteira_inadimplente
FROM `credito-veiculos.bronze.dividas_pf`;

-- 3. Gold: uma linha por estado, com os dois testes
CREATE OR REPLACE TABLE `credito-veiculos.gold.espaco_uf` AS
WITH centis AS (
  SELECT
    *,
    COALESCE(
      LAG(limite_superior) OVER (PARTITION BY uf ORDER BY centil), 0
    ) AS limite_inferior
  FROM `credito-veiculos.silver.renda_uf`
),
pessoas AS (
  SELECT
    uf,
    -- No centil que o corte atravessa, conta só a parte que fica acima dele
    SUM(
      CASE
        WHEN limite_inferior >= corte_renda THEN contribuintes
        WHEN limite_superior > corte_renda
          THEN contribuintes * (limite_superior - corte_renda)
            / (limite_superior - limite_inferior)
        ELSE 0
      END
    ) AS pessoas
  FROM centis
  GROUP BY uf
),
veiculos AS (
  SELECT
    uf,
    SUM(qtd_operacoes) AS contratos,
    SUM(carteira_ativa) AS carteira_veiculos,
    SUM(carteira_inadimplente) AS atraso_veiculos
  FROM `credito-veiculos.silver.carteira_mensal`
  WHERE data_base = mes_atual AND ordem_renda BETWEEN 5 AND 7
  GROUP BY uf
),
dividas AS (
  SELECT
    uf,
    SUM(carteira_ativa) AS divida_total,
    SUM(carteira_inadimplente) AS divida_atrasada
  FROM `credito-veiculos.silver.dividas_pf`
  WHERE faixa_renda IN (
    SELECT faixa_renda
    FROM `credito-veiculos.gold.dim_faixa_renda`
    WHERE ordem_renda BETWEEN 5 AND 7
  )
  GROUP BY uf
),
medidas AS (
  SELECT
    p.uf,
    p.pessoas,
    v.contratos,
    v.carteira_veiculos,
    v.atraso_veiculos,
    d.divida_total,
    d.divida_atrasada,
    100 * v.contratos / p.pessoas AS contratos_por_100,
    100 * SUM(v.contratos) OVER () / SUM(p.pessoas) OVER () AS media_contratos,
    100 * d.divida_atrasada / d.divida_total AS atraso_total_pct,
    100 * SUM(d.divida_atrasada) OVER () / SUM(d.divida_total) OVER () AS media_atraso,
    100 * v.atraso_veiculos / v.carteira_veiculos AS atraso_veiculos_pct,
    100 * SUM(v.atraso_veiculos) OVER () / SUM(v.carteira_veiculos) OVER ()
      AS media_atraso_veiculos
  FROM pessoas AS p
  JOIN veiculos AS v ON v.uf = p.uf
  JOIN dividas AS d ON d.uf = p.uf
),
testes AS (
  SELECT
    *,
    contratos_por_100 <= media_contratos AS tem_espaco,
    -- Em dia = atraso até a média do Brasil no veículo E no total das dívidas
    atraso_veiculos_pct <= media_atraso_veiculos
      AND atraso_total_pct <= media_atraso AS em_dia
  FROM medidas
)
SELECT
  uf,
  CAST(ROUND(pessoas) AS INT64) AS pessoas,
  contratos,
  carteira_veiculos,
  atraso_veiculos,
  divida_total,
  divida_atrasada,
  ROUND(contratos_por_100, 1) AS contratos_por_100,
  ROUND(atraso_veiculos_pct, 2) AS atraso_veiculos_pct,
  ROUND(atraso_total_pct, 2) AS atraso_total_pct,
  CASE
    WHEN tem_espaco AND em_dia THEN '1. Tem espaço e está em dia'
    WHEN tem_espaco THEN '2. Tem espaço, mas atrasa mais'
    WHEN em_dia THEN '3. Está em dia, mas já disputado'
    ELSE '4. Disputado e atrasa mais'
  END AS prioridade
FROM testes;

-- 4. Gold: quem é esse público, por profissão
CREATE OR REPLACE TABLE `credito-veiculos.gold.publico_profissao` AS
SELECT
  uf,
  ocupacao,
  SUM(qtd_operacoes) AS contratos,
  SUM(carteira_ativa) AS carteira,
  SUM(carteira_inadimplente) AS atraso
FROM `credito-veiculos.silver.carteira_mensal`
WHERE data_base = mes_atual AND ordem_renda BETWEEN 5 AND 7
GROUP BY uf, ocupacao;

-- 5. Gold: a fila de renda de cada estado, em valor por mês (para o simulador)
CREATE OR REPLACE TABLE `credito-veiculos.gold.renda_uf` AS
SELECT
  uf,
  centil,
  contribuintes,
  COALESCE(
    LAG(limite_superior) OVER (PARTITION BY uf ORDER BY centil), 0
  ) / 12 AS renda_mensal_de,
  limite_superior / 12 AS renda_mensal_ate
FROM `credito-veiculos.silver.renda_uf`;

-- Conferência 1: os dois testes
SELECT
  prioridade,
  COUNT(*) AS estados,
  STRING_AGG(uf, ', ' ORDER BY pessoas DESC) AS quais,
  SUM(pessoas) AS pessoas,
  ROUND(100 * SUM(contratos) / SUM(pessoas), 1) AS contratos_por_100,
  ROUND(100 * SUM(atraso_veiculos) / SUM(carteira_veiculos), 2) AS atraso_veiculos_pct,
  ROUND(100 * SUM(divida_atrasada) / SUM(divida_total), 2) AS atraso_total_pct
FROM `credito-veiculos.gold.espaco_uf`
GROUP BY prioridade
ORDER BY prioridade;

-- Conferência 2: tamanho das outras tabelas
SELECT
  (SELECT COUNT(*) FROM `credito-veiculos.gold.publico_profissao`) AS linhas_profissao,
  (SELECT COUNT(*) FROM `credito-veiculos.gold.renda_uf`) AS linhas_renda;
