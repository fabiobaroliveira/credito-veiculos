-- 01_bronze_load.sql
-- Carrega no bronze os 15 arquivos anuais do SCR.data (veículos, pessoa física).
-- Tudo entra como texto (STRING): a conversão de tipos é feita na silver.

LOAD DATA OVERWRITE `credito-veiculos.bronze.scr_veiculos_pf`
(
  data_base STRING,
  uf STRING,
  segmento STRING,
  cliente STRING,
  cnae_ocupacao STRING,
  porte STRING,
  modalidade STRING,
  submodalidade STRING,
  origem STRING,
  indexador STRING,
  numero_de_operacoes STRING,
  a_vencer_ate_90_dias STRING,
  a_vencer_de_91_ate_360_dias STRING,
  a_vencer_de_361_ate_1080_dias STRING,
  a_vencer_de_1081_ate_1800_dias STRING,
  a_vencer_de_1801_ate_5400_dias STRING,
  a_vencer_acima_de_5400_dias STRING,
  carteira_a_vencer STRING,
  vencido_de_15_ate_90_dias STRING,
  vencido_acima_de_90_dias STRING,
  carteira_vencida STRING,
  carteira_ativa STRING,
  carteira_inadimplencia STRING,
  ativo_problematico STRING,
  arquivo_origem STRING
)
FROM FILES (
  format = 'CSV',
  uris = ['gs://credito-veiculos-bronze/src/scr_veiculos_pf_*.csv.gz'],
  field_delimiter = ';',
  skip_leading_rows = 1
);

-- Conferência
SELECT
  COUNT(*) AS linhas,
  COUNT(DISTINCT data_base) AS meses,
  MIN(data_base) AS primeiro_mes,
  MAX(data_base) AS ultimo_mes,
  COUNT(DISTINCT arquivo_origem) AS arquivos_do_bc
FROM `credito-veiculos.bronze.scr_veiculos_pf`;
