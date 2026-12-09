-- =====================================================================
-- HANDS-ON: ENGENHARIA DE DADOS - STORED PROCEDURES E ARQUITETURA MEDALHAO
-- Empresa: AgroTech Digital 


CREATE DATABASE IF NOT EXISTS db_sp
    CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

DROP PROCEDURE IF EXISTS db_sp.sp_carregar_silver;

DELIMITER $$
CREATE PROCEDURE db_sp.sp_carregar_silver()
BEGIN
   
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        DROP TEMPORARY TABLE IF EXISTS tmp_vendas_tratadas;
        RESIGNAL;
    END;

   
    DROP TEMPORARY TABLE IF EXISTS tmp_vendas_tratadas;
    CREATE TEMPORARY TABLE tmp_vendas_tratadas (
        id_venda       INT PRIMARY KEY,
        id_cliente     INT,
        valor_original VARCHAR(30),
        data_original  VARCHAR(30),
        produto        VARCHAR(100),
        valor_texto    VARCHAR(40),     -- texto normalizado (ponto decimal)
        valor_num      DECIMAL(12,2),   -- NULL se nao for numerico
        data_num       DATE             -- NULL se invalida
    );

    
    INSERT INTO tmp_vendas_tratadas
        (id_venda, id_cliente, valor_original, data_original, produto, valor_texto)
    SELECT id_venda, id_cliente, valor_venda, data_venda, produto,
           CASE
               WHEN TRIM(valor_venda) LIKE '%,%'
                   THEN REPLACE(REPLACE(TRIM(valor_venda), '.', ''), ',', '.')
               ELSE TRIM(valor_venda)
           END
    FROM db_bronze.tb_vendas_raw;

    
    UPDATE tmp_vendas_tratadas
    SET valor_num = CAST(valor_texto AS DECIMAL(12,2))
    WHERE valor_texto REGEXP '^-?[0-9]{1,10}(\\.[0-9]+)?$';

    
    
    UPDATE tmp_vendas_tratadas
    SET data_num = CASE
        WHEN TRIM(data_original) REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
            THEN STR_TO_DATE(TRIM(data_original), '%Y-%m-%d')
        WHEN TRIM(data_original) REGEXP '^[0-9]{4}/[0-9]{2}/[0-9]{2}$'
            THEN STR_TO_DATE(TRIM(data_original), '%Y/%m/%d')
        WHEN TRIM(data_original) REGEXP '^[0-9]{2}-[0-9]{2}-[0-9]{4}$'
            THEN STR_TO_DATE(TRIM(data_original), '%d-%m-%Y')
        WHEN TRIM(data_original) REGEXP '^[0-9]{4}\\.[0-9]{2}\\.[0-9]{2}$'
            THEN STR_TO_DATE(TRIM(data_original), '%Y.%m.%d')
        ELSE NULL
    END;

    
    START TRANSACTION;

    -- Limpeza controlada (filhos antes do pai, por causa da FK).
    DELETE FROM db_silver.tb_vendas_rejeitadas;
    DELETE FROM db_silver.tb_vendas;
    DELETE FROM db_silver.tb_clientes;

    
    INSERT INTO db_silver.tb_clientes
        (id_cliente, nome, email, status_email, cidade, data_cadastro)
    SELECT
        id_cliente,
        nome,
        CASE
            WHEN TRIM(email) REGEXP '^[^@ ]+@[^@ ]+\\.[^@ ]+$' THEN TRIM(email)
            WHEN TRIM(email) REGEXP '^[^@ ]+@gmail$'          THEN CONCAT(TRIM(email), '.com')
            ELSE NULL
        END,
        CASE
            WHEN TRIM(email) REGEXP '^[^@ ]+@[^@ ]+\\.[^@ ]+$' THEN 'VALIDO'
            WHEN TRIM(email) REGEXP '^[^@ ]+@gmail$'          THEN 'CORRIGIDO'
            ELSE 'INVALIDO'
        END,
        cidade,
        CASE
            WHEN TRIM(data_cadastro) REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
                THEN STR_TO_DATE(TRIM(data_cadastro), '%Y-%m-%d')
            WHEN TRIM(data_cadastro) REGEXP '^[0-9]{4}/[0-9]{2}/[0-9]{2}$'
                THEN STR_TO_DATE(TRIM(data_cadastro), '%Y/%m/%d')
            WHEN TRIM(data_cadastro) REGEXP '^[0-9]{2}-[0-9]{2}-[0-9]{4}$'
                THEN STR_TO_DATE(TRIM(data_cadastro), '%d-%m-%Y')
            WHEN TRIM(data_cadastro) REGEXP '^[0-9]{4}\\.[0-9]{2}\\.[0-9]{2}$'
                THEN STR_TO_DATE(TRIM(data_cadastro), '%Y.%m.%d')
            ELSE NULL
        END
    FROM db_bronze.tb_clientes_raw;

    
    INSERT INTO db_silver.tb_vendas
        (id_venda, id_cliente, valor_venda, data_venda, produto)
    SELECT t.id_venda, t.id_cliente, t.valor_num, t.data_num, t.produto
    FROM tmp_vendas_tratadas t
    JOIN db_silver.tb_clientes c ON c.id_cliente = t.id_cliente
    WHERE t.valor_num IS NOT NULL
      AND t.valor_num > 0
      AND t.data_num  IS NOT NULL;

    
    INSERT INTO db_silver.tb_vendas_rejeitadas
        (id_venda, id_cliente, valor_venda_original, data_venda_original, produto, motivo)
    SELECT t.id_venda, t.id_cliente, t.valor_original, t.data_original, t.produto,
           CASE
               WHEN c.id_cliente IS NULL  THEN 'CLIENTE_INEXISTENTE'
               WHEN t.valor_num  IS NULL  THEN 'VALOR_INVALIDO'
               WHEN t.valor_num  <= 0     THEN 'VALOR_NAO_POSITIVO'
               ELSE                            'DATA_INVALIDA'
           END
    FROM tmp_vendas_tratadas t
    LEFT JOIN db_silver.tb_clientes c ON c.id_cliente = t.id_cliente
    WHERE c.id_cliente IS NULL
       OR t.valor_num  IS NULL
       OR t.valor_num  <= 0
       OR t.data_num   IS NULL;

    COMMIT;

    DROP TEMPORARY TABLE IF EXISTS tmp_vendas_tratadas;
END $$
DELIMITER ;


-- =====================================================================
-- PARTE 2 - PROCEDURE GOLD: db_sp.sp_carregar_gold()

DROP PROCEDURE IF EXISTS db_sp.sp_carregar_gold;

DELIMITER $$
CREATE PROCEDURE db_sp.sp_carregar_gold()
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        DROP TEMPORARY TABLE IF EXISTS tmp_resumo_vendas;
        RESIGNAL;
    END;

  
    DROP TEMPORARY TABLE IF EXISTS tmp_resumo_vendas;
    CREATE TEMPORARY TABLE tmp_resumo_vendas (
        id_cliente   INT PRIMARY KEY,
        nome_cliente VARCHAR(100) NOT NULL,
        total_vendas DECIMAL(14,2) NOT NULL,
        qtd_vendas   INT NOT NULL,
        ticket_medio DECIMAL(14,2) NOT NULL
    );

    INSERT INTO tmp_resumo_vendas
        (id_cliente, nome_cliente, total_vendas, qtd_vendas, ticket_medio)
    SELECT
        c.id_cliente,
        c.nome,
        COALESCE(SUM(v.valor_venda), 0),
        COUNT(v.id_venda),
        COALESCE(ROUND(AVG(v.valor_venda), 2), 0)
    FROM db_silver.tb_clientes c
    LEFT JOIN db_silver.tb_vendas v ON v.id_cliente = c.id_cliente
    GROUP BY c.id_cliente, c.nome;

   
    START TRANSACTION;

    DELETE FROM db_gold.tb_relatorio_vendas;

    INSERT INTO db_gold.tb_relatorio_vendas
        (id_cliente, nome_cliente, total_vendas, qtd_vendas, ticket_medio)
    SELECT id_cliente, nome_cliente, total_vendas, qtd_vendas, ticket_medio
    FROM tmp_resumo_vendas;

    COMMIT;

    DROP TEMPORARY TABLE IF EXISTS tmp_resumo_vendas;
END $$
DELIMITER ;


-- =====================================================================
-- PARTE 3 - CONSULTAS DE VALIDACAO

-- ---------------------------------------------------------------
-- Teste 1 - Processamento da Silver
-- ---------------------------------------------------------------
CALL db_sp.sp_carregar_silver();

SELECT * FROM db_silver.tb_clientes ORDER BY id_cliente;
SELECT * FROM db_silver.tb_vendas ORDER BY id_venda;
SELECT * FROM db_silver.tb_vendas_rejeitadas ORDER BY id_venda;


SELECT status_email, COUNT(*) AS clientes
FROM db_silver.tb_clientes GROUP BY status_email;

SELECT motivo, COUNT(*) AS vendas
FROM db_silver.tb_vendas_rejeitadas GROUP BY motivo ORDER BY motivo;

SELECT COUNT(*) AS vendas_validas, SUM(valor_venda) AS receita_silver
FROM db_silver.tb_vendas;

-- ---------------------------------------------------------------
-- Teste 2 - Processamento da Gold
-- ---------------------------------------------------------------
CALL db_sp.sp_carregar_gold();

SELECT * FROM db_gold.tb_relatorio_vendas ORDER BY total_vendas DESC, id_cliente;

-- ---------------------------------------------------------------
-- Teste 3 - Reexecucao (as contagens devem permanecer identicas)
-- ---------------------------------------------------------------
CALL db_sp.sp_carregar_silver();
CALL db_sp.sp_carregar_gold();

SELECT
    (SELECT COUNT(*) FROM db_silver.tb_clientes)          AS clientes_silver,   
    (SELECT COUNT(*) FROM db_silver.tb_vendas)            AS vendas_validas,    
    (SELECT COUNT(*) FROM db_silver.tb_vendas_rejeitadas) AS vendas_rejeitadas, 
    (SELECT COUNT(*) FROM db_gold.tb_relatorio_vendas)    AS linhas_gold;       


SELECT id_cliente, COUNT(*) AS ocorrencias
FROM db_gold.tb_relatorio_vendas
GROUP BY id_cliente
HAVING COUNT(*) > 1;

-- ---------------------------------------------------------------
-- Teste 4 - Conferencia dos indicadores
-- ---------------------------------------------------------------


SELECT id_cliente, nome_cliente, total_vendas, qtd_vendas, ticket_medio
FROM db_gold.tb_relatorio_vendas
ORDER BY total_vendas DESC, id_cliente
LIMIT 3;


SELECT id_cliente, nome_cliente, total_vendas, qtd_vendas, ticket_medio
FROM db_gold.tb_relatorio_vendas
WHERE ticket_medio = (SELECT MAX(ticket_medio) FROM db_gold.tb_relatorio_vendas);


SELECT id_cliente, nome_cliente
FROM db_gold.tb_relatorio_vendas
WHERE qtd_vendas = 0
ORDER BY id_cliente;


SELECT SUM(valor_venda) AS receita_silver FROM db_silver.tb_vendas;


SELECT SUM(total_vendas) AS receita_gold FROM db_gold.tb_relatorio_vendas;


SELECT
    (SELECT SUM(valor_venda)  FROM db_silver.tb_vendas)          AS receita_silver,
    (SELECT SUM(total_vendas) FROM db_gold.tb_relatorio_vendas)  AS receita_gold,
    CASE
        WHEN (SELECT SUM(valor_venda)  FROM db_silver.tb_vendas)
           = (SELECT SUM(total_vendas) FROM db_gold.tb_relatorio_vendas)
        THEN 'OK - TOTAIS COINCIDEM'
        ELSE 'DIVERGENCIA'
    END AS conferencia;