-- 07_carros.sql
-- Preço de compra e perda de valor dos 10 carros da página "Qual carro cabe no bolso?"
-- Preço de compra: versão de entrada, a mais barata da FIPE.
-- Perda de valor: zero km contra modelo 2024, na própria versão quando ela já existia
-- em 2024, ou em uma versão de referência do mesmo carro.

-- 1. Bronze: o arquivo como veio, tudo em texto
-- Apaga a tabela antes, porque o arquivo ganhou a coluna "uso"
DROP TABLE IF EXISTS `credito-veiculos.bronze.fipe`;

LOAD DATA OVERWRITE `credito-veiculos.bronze.fipe`
(
  mes_referencia STRING,
  carro STRING,
  grupo STRING,
  uso STRING,
  versao STRING,
  codigo_fipe STRING,
  ano_modelo STRING,
  preco STRING
)
FROM FILES (
  format = 'CSV',
  uris = ['gs://credito-veiculos-bronze/fipe/fipe.csv'],
  field_delimiter = ';',
  skip_leading_rows = 1
);

-- 2. Silver: preço em número
CREATE OR REPLACE TABLE `credito-veiculos.silver.fipe` AS
SELECT
  mes_referencia,
  carro,
  grupo,
  uso,
  versao,
  codigo_fipe,
  ano_modelo,
  -- "R$ 120.987,00" vira 120987.00
  CAST(
    REPLACE(REPLACE(REPLACE(preco, 'R$ ', ''), '.', ''), ',', '.') AS NUMERIC
  ) AS preco
FROM `credito-veiculos.bronze.fipe`;

-- 3. Gold: uma linha por carro
CREATE OR REPLACE TABLE `credito-veiculos.gold.carros` AS
WITH compra AS (
  -- Zero km: compra o zero. Seminovo: compra o modelo 2024 (cerca de 3 anos de uso)
  SELECT carro, grupo, versao, codigo_fipe, mes_referencia, preco AS preco_compra
  FROM `credito-veiculos.silver.fipe`
  WHERE uso = 'entrada'
    AND ano_modelo = IF(grupo = 'Zero km', 'zero', '2024')
),
precos AS (
  SELECT
    carro,
    MAX(IF(uso = 'entrada' AND ano_modelo = 'zero', preco, NULL)) AS entrada_zero,
    MAX(IF(uso = 'entrada' AND ano_modelo = '2024', preco, NULL)) AS entrada_2024,
    MAX(IF(uso = 'referencia' AND ano_modelo = 'zero', preco, NULL)) AS referencia_zero,
    MAX(IF(uso = 'referencia' AND ano_modelo = '2024', preco, NULL)) AS referencia_2024
  FROM `credito-veiculos.silver.fipe`
  GROUP BY carro
),
perda AS (
  -- Usa a versão de entrada. Se ela é nova demais, usa a versão de referência
  SELECT
    carro,
    IF(entrada_2024 / entrada_zero IS NULL, referencia_zero, entrada_zero) AS preco_zero,
    IF(entrada_2024 / entrada_zero IS NULL, referencia_2024, entrada_2024) AS preco_2024,
    CASE
      WHEN entrada_2024 / entrada_zero IS NOT NULL THEN 'Própria versão'
      WHEN referencia_2024 / referencia_zero IS NOT NULL THEN 'Outra versão do carro'
      ELSE 'Média dos outros carros'
    END AS origem_da_perda
  FROM precos
)
SELECT
  compra.carro,
  compra.grupo,
  compra.versao,
  compra.codigo_fipe,
  compra.mes_referencia,
  compra.preco_compra,
  perda.preco_zero,
  perda.preco_2024,
  ROUND(COALESCE(
    perda.preco_2024 / perda.preco_zero,
    AVG(perda.preco_2024 / perda.preco_zero) OVER ()
  ), 4) AS valor_apos_3_anos_pct,
  perda.origem_da_perda,
  perda.origem_da_perda != 'Própria versão' AS valor_estimado
FROM compra
JOIN perda USING (carro);

-- Conferência: os 10 carros, do mais barato ao mais caro de cada grupo
SELECT carro, grupo, codigo_fipe, preco_compra, valor_apos_3_anos_pct, origem_da_perda
FROM `credito-veiculos.gold.carros`
ORDER BY grupo, preco_compra;
