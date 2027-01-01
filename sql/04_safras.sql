-- 04_safras.sql
-- Carrega a base de safras e calcula quanto de cada safra deu problema.

LOAD DATA OVERWRITE `credito-veiculos.bronze.safras_veiculos_pf`
(
  mes_contratacao STRING,
  tipo_cliente STRING,
  faixa_prazo STRING,
  mes_acompanhamento STRING,
  qtd_atraso_30 STRING,
  valor_atraso_30 STRING,
  qtd_atraso_60 STRING,
  valor_atraso_60 STRING,
  qtd_atraso_90 STRING,
  valor_atraso_90 STRING,
  qtd_prejuizo STRING,
  valor_prejuizo STRING,
  qtd_excluidas STRING,
  valor_excluidas STRING,
  qtd_contratada STRING,
  valor_contratado STRING,
  arquivo_origem STRING
)
FROM FILES (
  format = 'CSV',
  uris = ['gs://credito-veiculos-bronze/safras/safras_veiculos_pf.csv.gz'],
  field_delimiter = ';',
  skip_leading_rows = 1
);

CREATE OR REPLACE TABLE `credito-veiculos.silver.safras` AS
WITH convertido AS (
  SELECT
    CAST(mes_contratacao AS DATE) AS mes_contratacao,
    CAST(mes_acompanhamento AS DATE) AS mes_acompanhamento,
    faixa_prazo,
    CAST(valor_atraso_30 AS NUMERIC) AS valor_atraso_30,
    CAST(valor_atraso_60 AS NUMERIC) AS valor_atraso_60,
    CAST(valor_atraso_90 AS NUMERIC) AS valor_atraso_90,
    CAST(valor_prejuizo AS NUMERIC) AS valor_prejuizo,
    CAST(valor_excluidas AS NUMERIC) AS valor_excluidas,
    CAST(valor_contratado AS NUMERIC) AS valor_contratado
  FROM `credito-veiculos.bronze.safras_veiculos_pf`
)
SELECT
  mes_contratacao,
  EXTRACT(YEAR FROM mes_contratacao) AS ano_safra,
  mes_acompanhamento,
  -- Idade da safra: quantos meses se passaram desde a contratação
  DATE_DIFF(mes_acompanhamento, mes_contratacao, MONTH) AS idade_meses,
  faixa_prazo,
  CASE faixa_prazo
    WHEN '< 2 anos' THEN 1
    WHEN '>= 2 e < 3 anos' THEN 2
    WHEN '>= 3 e < 4 anos' THEN 3
    WHEN '>= 4 e < 5 anos' THEN 4
    WHEN '>= 5 anos' THEN 5
  END AS ordem_prazo,
  SUM(valor_contratado) AS valor_contratado,
  SUM(valor_atraso_30) AS valor_atraso_30,
  SUM(valor_atraso_60) AS valor_atraso_60,
  SUM(valor_atraso_90) AS valor_atraso_90,
  SUM(valor_prejuizo) AS valor_prejuizo,
  SUM(valor_excluidas) AS valor_excluidas,
  SUM(valor_atraso_90 + valor_prejuizo + valor_excluidas) AS valor_problema
FROM convertido
GROUP BY mes_contratacao, ano_safra, mes_acompanhamento, idade_meses, faixa_prazo, ordem_prazo;

-- Conferência: quanto de cada safra deu problema após 12 e 24 meses.
-- Só aparecem os anos em que os 12 meses de contratação já têm essa idade.
SELECT
  ano_safra,
  ROUND(SUM(IF(idade_meses = 12, valor_contratado, 0)) / 1e9, 1) AS contratado_bi,
  IF(COUNT(DISTINCT IF(idade_meses = 12, mes_contratacao, NULL)) = 12,
     ROUND(100 * SUM(IF(idade_meses = 12, valor_problema, 0))
         / SUM(IF(idade_meses = 12, valor_contratado, 0)), 2), NULL) AS problema_12m_pct,
  IF(COUNT(DISTINCT IF(idade_meses = 24, mes_contratacao, NULL)) = 12,
     ROUND(100 * SUM(IF(idade_meses = 24, valor_problema, 0))
         / SUM(IF(idade_meses = 24, valor_contratado, 0)), 2), NULL) AS problema_24m_pct
FROM `credito-veiculos.silver.safras`
WHERE ano_safra <= 2023
GROUP BY ano_safra
ORDER BY ano_safra;
