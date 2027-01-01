# Crédito de veículos: onde crescer sem perder dinheiro

**Onde uma financeira pode crescer em financiamento de veículos com um retorno que compense o risco?**

Projeto de portfólio com dados públicos brasileiros, do download ao painel: Python, BigQuery e Power BI. A financeira é fictícia. Os dados são reais.

![Onde crescer](painel/2_onde_crescer.png)

## A resposta

1. **Crescer em SP, DF e ES, com clientes acima de 5 salários mínimos**, começando por quem tem renda fixa. São R$ 62,3 bi em carteira, com 3,80% de atraso.
2. **Seminovo de até 3 anos como carro-chefe**, para renda de 3 a 10 salários. No zero km, os bancos de montadora cobram em média 1,40% ao mês, abaixo do nosso ponto de empate, de 1,69%.
3. **Segurar onde o atraso não se paga:** RJ, AL e SE até 5 salários, e a faixa de 1 a 2 no resto do país.
4. **Prazo de até 48 meses.** Até 60 só com entrada de 40% ou mais, e acima de 5 salários.

## O que os dados mostram

| Achado | Número |
|---|---|
| Carteira de veículos, pessoa física (out/2026) | R$ 434,0 bi, com 6,72% de inadimplência |
| Atraso de quem ganha de 1 a 2 salários | 12,07% |
| Atraso de quem ganha de 5 a 10 salários | 4,50% |
| Público de SP acima de 5 salários | 31% das pessoas do país, 28% dos contratos |
| Safra de 2022, problema em 24 meses | 14,14%, a pior desde 2006 |
| Problema em 12 meses por prazo (safras de 2021 a 2023) | 4,51% em menos de 2 anos e 10,71% em 5 anos ou mais |

"Problema" soma atraso acima de 90 dias, prejuízo e contratos excluídos da base.

## O painel

| Página | Pergunta que responde |
|---|---|
| 1. Visão geral | Como está o crédito de veículos no Brasil? |
| 2. Onde crescer | Em que estados e rendas o atraso permite crescer? |
| 3. Espaço para crescer | Em que estados ainda há gente para financiar? |
| 4. Safras | O crédito fácil de hoje vira o atraso de amanhã? |
| 5. Retorno e risco | O juro paga a Selic, os custos e a perda? |
| 6. Mercado | O que bancos, montadoras e locadoras estão cobrando? |
| 7. Qual carro cabe no bolso? | Simulador de entrada, prazo e juro para 10 carros |

![Visão geral](painel/1_visao_geral.png)
![Espaço para crescer](painel/3_espaco_para_crescer.png)
![Safras](painel/4_safras.png)
![Retorno e risco](painel/5_retorno_e_risco.png)
![Mercado](painel/6_mercado.png)
![Qual carro cabe no bolso?](painel/7_qual_carro_cabe_no_bolso.png)

## Como foi construído

```
Fontes públicas -> Python -> Cloud Storage -> BigQuery (bronze, silver, gold) -> Power BI
```

### 1. Coleta, em Python

Sete scripts baixam as fontes, separam só o que interessa e padronizam datas e números. Alguns problemas resolvidos no caminho:

- **Volume:** a base de crédito do Banco Central traz todas as modalidades, um arquivo grande por mês. O script lê direto do arquivo compactado e guarda só veículos de pessoa física.
- **Formato que muda com o tempo:** os arquivos de safra têm acentos, datas e separadores diferentes ao longo dos anos. A padronização acontece antes da carga.
- **Falha silenciosa:** às vezes o site devolve uma página de erro como se fosse o arquivo. O script percebe e tenta de novo.

### 2. Modelagem, em SQL no BigQuery

| Camada | O que acontece |
|---|---|
| Bronze | O arquivo entra como veio, tudo em texto |
| Silver | Tipos certos, nomes padronizados e colunas de apoio. Nenhuma linha some: 1.246.418 na entrada e na saída |
| Gold | Dimensões, fatos e resumos, prontos para o painel |

As consultas estão na pasta [sql](sql), na ordem de execução. Um exemplo é a regra que dá o sinal de cada grupo de estado e renda:

```sql
CASE
  WHEN carteira < tamanho_minimo THEN 'Pequeno demais'
  WHEN inadimplencia_pct >= limite_alto * media_pct THEN 'Segurar'
  WHEN inadimplencia_pct <= limite_baixo * media_pct
    AND variacao_12m_pp <= variacao_media_pp THEN 'Crescer'
  ELSE 'Manter'
END AS sinal
```

Os limites (R$ 200 milhões, 120% e 80% da média) são escolhas do projeto, não regras do Banco Central.

### 3. Conferência

- Cada etapa termina com uma consulta comparada com um resultado esperado.
- A gold precisa somar o mesmo que a silver.
- A inadimplência calculada aqui foi comparada com a série oficial do Banco Central: diferença média de 0,14 ponto percentual e correlação de 0,996.

### 4. Painel, no Power BI

- Modelo em estrela, com medidas em DAX.
- Títulos que já dizem a conclusão, em cartões de HTML, com tema de cores próprio.
- Simulações em tempo real: perda por atraso, entrada, prazo e juro.

### Decisões que mudaram o projeto

- **Média esconde safra ruim.** A inadimplência total parecia melhorar no fim de 2024, enquanto os contratos de 2022 já eram os piores desde 2006. Por isso a página de safras existe.
- **Uma régua foi descartada.** O espaço para crescer começou medido pela frota de cada estado. Ela foi trocada por contratos a cada 100 pessoas com renda acima de 5 salários, mais ligada ao público do crédito.
- **O mercado mudou a recomendação.** A ideia inicial era focar no zero km. As taxas dos bancos de montadora ficaram abaixo do ponto de empate, e o foco passou para o seminovo.

### O que está neste repositório

As consultas SQL e as imagens do painel. Os scripts Python, as medidas DAX e o arquivo do Power BI não foram publicados. Posso mostrar e explicar qualquer um deles em uma conversa técnica.

## Fontes

| Dado | Fonte |
|---|---|
| Carteira e atraso por estado, renda e profissão | [SCR.data, Banco Central](https://dadosabertos.bcb.gov.br/dataset/scr_data) |
| Selic, juros, inflação e prazos | Séries temporais (SGS), Banco Central |
| Safras de crédito | [Inadimplência Coorte, Banco Central](https://www.bcb.gov.br/estabilidadefinanceira/inadimplencia_coorte) |
| Taxa por instituição | Taxas de juros, Banco Central, 10 a 16/12/2026 |
| Renda por estado | Receita Federal, centis do imposto de renda, ano-calendário 2024 |
| Preço dos carros | Tabela FIPE, janeiro de 2027, por [API não oficial](https://parallelum.com.br/fipe) |
| Custos de uma operação de crédito | Febraban, composição do spread, 2024 |
| Ofertas de seminovos e zero km | Sites da Movida, da Unidas, da GWM e de uma concessionária Volkswagen |

## Limitações

- **Um só juro para todos.** Não há dado público de juro por renda ou estado. Por isso o projeto também calcula o juro mínimo que paga a conta de cada grupo.
- **Regra contábil de janeiro de 2025.** O contrato atrasado passou a ficar mais tempo na carteira, e parte da alta da inadimplência vem daí. Por isso os grupos são comparados no mesmo mês.
- **Carro e moto juntos.** A base do Banco Central não separa os dois, nem zero km de usado.
- **Perda estimada.** O cenário do meio supõe 1 ponto de perda para cada ponto de atraso. O painel permite mudar.
- **Espaço não é demanda.** Parte das pessoas compra à vista. E contratos não são pessoas.
- **Rendas de 2024 e preços de 2027.** O simulador deve contar um pouco menos gente do que o real.
- **Salário mínimo de anos diferentes.** No Banco Central, a faixa vem do cadastro do banco. Na Receita, usamos o valor de 2024 (R$ 1.412).
- **A Selic é uma aproximação** do custo de captação. Uma financeira pequena tende a pagar mais caro.

## Autor

**Fabio Oliveira**, analista de dados e BI, com experiência no setor automotivo.

## Direitos

© 2027 Fabio Oliveira. Todos os direitos reservados. O conteúdo está aqui para consulta e avaliação. Para usar ou adaptar qualquer parte, peça autorização.
