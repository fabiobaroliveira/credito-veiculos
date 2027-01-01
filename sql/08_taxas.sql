-- 08_taxas.sql
-- Taxas de financiamento de veículos do mercado, para comparar com o nosso ponto de empate.

-- 1. Bronze: o arquivo como veio, tudo em texto
LOAD DATA OVERWRITE `credito-veiculos.bronze.taxas`
(
  fonte STRING,
  inicio STRING,
  fim STRING,
  instituicao STRING,
  taxa_mes STRING,
  taxa_ano STRING,
  condicao STRING
)
FROM FILES (
  format = 'CSV',
  uris = ['gs://credito-veiculos-bronze/taxas/taxas.csv'],
  field_delimiter = ';',
  skip_leading_rows = 1
);

-- 2. Silver: tipos certos, com todas as instituições
CREATE OR REPLACE TABLE `credito-veiculos.silver.taxas` AS
SELECT
  fonte,
  CAST(inicio AS DATE) AS inicio,
  CAST(fim AS DATE) AS fim,
  instituicao,
  CAST(taxa_mes AS NUMERIC) AS taxa_mes,
  CAST(taxa_ano AS NUMERIC) AS taxa_ano,
  condicao
FROM `credito-veiculos.bronze.taxas`;

-- 3. Gold: as instituições do gráfico, com nome curto e grupo (escolha do projeto)
-- Ficam fora: bancos de caminhão, de moto, regionais e os muito pequenos
CREATE OR REPLACE TABLE `credito-veiculos.gold.taxas_mercado` AS
WITH escolhidas AS (
  SELECT 'BANCO HYUNDAI CAPITAL BRASIL' AS instituicao, 'Hyundai' AS nome, 'Montadora' AS grupo
  UNION ALL SELECT 'BCO RCI BRASIL S.A.', 'Renault (RCI)', 'Montadora'
  UNION ALL SELECT 'BCO GM S.A.', 'GM', 'Montadora'
  UNION ALL SELECT 'STELLANTIS FINANCIAMENTOS CFI', 'Stellantis', 'Montadora'
  UNION ALL SELECT 'BCO VOLKSWAGEN S.A', 'Volkswagen', 'Montadora'
  UNION ALL SELECT 'BCO TOYOTA DO BRASIL S.A.', 'Toyota', 'Montadora'
  UNION ALL SELECT 'CAIXA ECONOMICA FEDERAL', 'Caixa', 'Banco ou financeira'
  UNION ALL SELECT 'BCO DO BRASIL S.A.', 'Banco do Brasil', 'Banco ou financeira'
  UNION ALL SELECT 'SAFRA SCFI S.A.', 'Safra', 'Banco ou financeira'
  UNION ALL SELECT 'BCO C6 S.A.', 'C6', 'Banco ou financeira'
  UNION ALL SELECT 'SANTANDER SCFI S.A.', 'Santander', 'Banco ou financeira'
  UNION ALL SELECT 'ITAÚ UNIBANCO HOLDING S.A.', 'Itaú', 'Banco ou financeira'
  UNION ALL SELECT 'BCO BRADESCO FINANC. S.A.', 'Bradesco Financ.', 'Banco ou financeira'
  UNION ALL SELECT 'BCO VOTORANTIM S.A.', 'BV', 'Banco ou financeira'
  UNION ALL SELECT 'BANCO PAN', 'Pan', 'Banco ou financeira'
  UNION ALL SELECT 'Movida', 'Movida (seminovo)', 'Locadora'
  UNION ALL SELECT 'Unidas', 'Unidas (seminovo)', 'Locadora'
)
SELECT
  escolhidas.nome AS instituicao,
  escolhidas.grupo,
  taxas.taxa_mes,
  taxas.taxa_ano,
  taxas.inicio,
  taxas.fim,
  taxas.condicao,
  taxas.fonte
FROM escolhidas
JOIN `credito-veiculos.silver.taxas` AS taxas USING (instituicao);

-- Conferência: quantas de cada grupo e a faixa de taxas
SELECT
  grupo,
  COUNT(*) AS instituicoes,
  MIN(taxa_mes) AS menor,
  MAX(taxa_mes) AS maior,
  ROUND(AVG(taxa_mes), 2) AS media
FROM `credito-veiculos.gold.taxas_mercado`
GROUP BY grupo
ORDER BY media;
