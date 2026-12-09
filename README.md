# HANDS-ON-Engenharia-de-Dados-Stored-Procedures-e-Arquitetura-Medalh-o-11-11

A empresa fictícia AgroTech Digital está implementando uma arquitetura de dados para melhorar a qualidade das informações utilizadas em seus relatórios gerenciais.
Atualmente, os dados de clientes e vendas são recebidos de diferentes sistemas e armazenados na camada Bronze. Entretanto, esses registros apresentam inconsistências que dificultam sua utilização.
Entre os problemas identificados estão datas em formatos diferentes, valores monetários não padronizados, e-mails incompletos e registros de vendas inválidos.
A equipe de Engenharia de Dados foi encarregada de desenvolver um processo automatizado que transforme esses registros em informações confiáveis.
Para isso, deverão ser desenvolvidas duas Stored Procedures, responsáveis pelo processamento das camadas Silver e Gold.
Objetivo do trabalho
Desenvolver duas Stored Procedures utilizando MySQL:
1. sp_carregar_silver — Bronze → Silver
Responsável por realizar o tratamento, a padronização e a validação dos dados brutos.
2. sp_carregar_gold — Silver → Gold
Responsável por consolidar os dados tratados, calcular indicadores de vendas e armazená-los em uma tabela analítica.
As procedures deverão permitir a reexecução dos processos sem gerar registros duplicados.
