-- 03_indicadores.sql
-- Carrega os indicadores do BC (SGS) e monta uma tabela com uma linha por mês.

LOAD DATA OVERWRITE `credito-veiculos.bronze.indicadores_sgs`
(
  data STRING,
  codigo_sgs STRING,
  indicador STRING,
  valor STRING
)
FROM FILES (
  format = 'CSV',
  uris = ['gs://credito-veiculos-bronze/sgs/indicadores_sgs.csv'],
  field_delimiter = ';',
  skip_leading_rows = 1
);

CREATE OR REPLACE TABLE `credito-veiculos.silver.indicadores_mensais` AS
WITH convertido AS (
  SELECT
    PARSE_DATE('%d/%m/%Y', data) AS dia,
    LAST_DAY(PARSE_DATE('%d/%m/%Y', data)) AS data_base,
    indicador,
    CAST(valor AS NUMERIC) AS valor
  FROM `credito-veiculos.bronze.indicadores_sgs`
),
ultimo_do_mes AS (
  -- A Selic é diária: fica só o último valor de cada mês.
  -- As outras séries têm um valor por mês e passam sem mudança.
  SELECT data_base, indicador, valor
  FROM convertido
  QUALIFY ROW_NUMBER() OVER (PARTITION BY data_base, indicador ORDER BY dia DESC) = 1
),
por_mes AS (
  -- Transforma as linhas em colunas
  SELECT
    data_base,
    MAX(IF(indicador = 'selic_meta_aa', valor, NULL)) AS selic_aa,
    MAX(IF(indicador = 'juros_veiculos_aa', valor, NULL)) AS juros_veiculos_aa,
    MAX(IF(indicador = 'ipca_mes', valor, NULL)) AS ipca_mes,
    MAX(IF(indicador = 'concessoes_veiculos_mi', valor, NULL)) AS concessoes_mi,
    MAX(IF(indicador = 'prazo_medio_concessoes_meses', valor, NULL)) AS prazo_medio_meses,
    MAX(IF(indicador = 'comprometimento_renda_pct', valor, NULL)) AS comprometimento_renda_pct,
    MAX(IF(indicador = 'inadimplencia_oficial_pct', valor, NULL)) AS inadimplencia_oficial_pct
  FROM ultimo_do_mes
  GROUP BY data_base
)
SELECT
  *,
  juros_veiculos_aa - selic_aa AS juros_menos_selic
FROM por_mes;

-- Conferência: a nossa inadimplência contra a oficial do BC
WITH nossa AS (
  SELECT
    data_base,
    100 * SUM(carteira_inadimplente) / SUM(carteira_ativa) AS inadimplencia_scr
  FROM `credito-veiculos.silver.carteira_mensal`
  GROUP BY data_base
)
SELECT
  i.data_base,
  i.selic_aa,
  i.juros_veiculos_aa,
  i.juros_menos_selic,
  i.prazo_medio_meses,
  i.comprometimento_renda_pct,
  ROUND(n.inadimplencia_scr, 2) AS inadimplencia_scr,
  i.inadimplencia_oficial_pct
FROM `credito-veiculos.silver.indicadores_mensais` AS i
JOIN nossa AS n ON n.data_base = i.data_base
WHERE EXTRACT(MONTH FROM i.data_base) = 12 OR i.data_base = '2026-10-31'
ORDER BY i.data_base;
