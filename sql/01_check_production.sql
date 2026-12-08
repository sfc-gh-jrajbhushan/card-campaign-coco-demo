-- =====================================================================
-- 01  WHAT PRODUCTION DATA DO I ALREADY HAVE?
-- CARD_DB.CARD_CORE_TB is owned by card data engineering and loaded
-- nightly. Analysts read it; they never write to it.
-- =====================================================================
USE WAREHOUSE CARD_DEMO_WH;

-- 1. Tables and row counts
SELECT table_name, row_count, ROUND(bytes / POWER(1024, 3), 2) AS size_gb, comment
FROM CARD_DB.INFORMATION_SCHEMA.TABLES
WHERE table_schema = 'CARD_CORE_TB' AND table_type = 'BASE TABLE'
ORDER BY row_count DESC;

-- 2. How far does the data go?
SELECT 'CARD_TRANSACTIONS' AS table_name, MIN(txn_date) AS first_date, MAX(txn_date) AS last_date FROM CARD_DB.CARD_CORE_TB.CARD_TRANSACTIONS
UNION ALL
SELECT 'CARD_STATEMENTS', MIN(cycle_date), MAX(cycle_date) FROM CARD_DB.CARD_CORE_TB.CARD_STATEMENTS;

-- 3. Card spend by month
SELECT DATE_TRUNC(month, txn_date) AS month,
       COUNT(*)                     AS authorizations,
       ROUND(SUM(IFF(auth_response_code = '00', amount, 0)) / 1e6, 1) AS approved_spend_usd_mm
FROM CARD_DB.CARD_CORE_TB.CARD_TRANSACTIONS
GROUP BY 1 ORDER BY 1;
