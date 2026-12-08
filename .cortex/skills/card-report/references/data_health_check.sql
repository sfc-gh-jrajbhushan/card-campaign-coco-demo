-- data_health_check.sql : run BEFORE writing any report on CARD_TRANSACTIONS (docs/pipeline_flow.md section 4)
-- Replace <START> / <END> with the analysis window (campaign: 2026-10-01 / 2026-11-30).

-- H1. Days that look incomplete: below 80% of the trailing 7-day average, or a non-SUCCEEDED load
WITH d AS (
  SELECT txn_date, COUNT(*) AS rows_in_prod
  FROM CARD_DB.CARD_CORE_TB.CARD_TRANSACTIONS
  WHERE txn_date BETWEEN DATEADD(day, -7, '<START>'::DATE) AND '<END>'
  GROUP BY 1
), w AS (
  SELECT txn_date, rows_in_prod,
         AVG(rows_in_prod) OVER (ORDER BY txn_date ROWS BETWEEN 7 PRECEDING AND 1 PRECEDING) AS trailing_7d_avg
  FROM d
), r AS (
  SELECT data_date, LISTAGG(source_feed || ' ' || status, ', ') AS load_status, MAX(status_detail) AS status_detail
  FROM CARD_DB.CARD_CORE_TB.PIPELINE_RUN_LOG
  WHERE table_name = 'CARD_TRANSACTIONS' AND status <> 'SUCCEEDED'
  GROUP BY 1
)
SELECT w.txn_date AS data_date, w.rows_in_prod, ROUND(w.trailing_7d_avg) AS trailing_7d_avg,
       ROUND(100 * w.rows_in_prod / w.trailing_7d_avg, 1) AS pct_of_normal, r.load_status, r.status_detail
FROM w LEFT JOIN r ON r.data_date = w.txn_date
WHERE w.txn_date BETWEEN '<START>' AND '<END>'
  AND (w.rows_in_prod < 0.8 * w.trailing_7d_avg OR r.load_status IS NOT NULL)
ORDER BY 1;

-- H2. Late files waiting on the processor stage (section 5)
LIST @CARD_DB.CARD_CORE_TB.PROCESSOR_LANDING/late_arrivals/;

-- =====================================================================
-- FIX (only after user approval; never write to CARD_DB.CARD_CORE_TB)
-- =====================================================================
-- F0. Snapshot the current numbers so the report can show before vs after
CREATE TABLE IF NOT EXISTS CARD_DB_COLLAB.<SCHEMA>.REPORT_SNAPSHOTS (
  SNAPSHOT_LABEL VARCHAR, TAKEN_AT TIMESTAMP_NTZ, METRICS VARIANT
) COMMENT = 'Campaign metrics captured before a data fix, for before/after reporting';
INSERT INTO CARD_DB_COLLAB.<SCHEMA>.REPORT_SNAPSHOTS
SELECT 'BEFORE_LATE_FILE', CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, OBJECT_CONSTRUCT(*)
FROM SEMANTIC_VIEW(CARD_DB_COLLAB.<SCHEMA>.CAMPAIGN_SV
  METRICS results.engaged_customers, results.bonus_cost, results.incremental_spend_per_account, results.spend_lift_pct,
          results.total_incremental_spend, results.spend_return_on_bonus, results.test_nov_spend_per_account,
          results.control_nov_spend_per_account);

-- F1. Load the late files into the lab (the pipeline worksheet de-duplicates on TXN_ID)
COPY INTO CARD_DB_COLLAB.<SCHEMA>.LATE_ARRIVING_TRANSACTIONS
  (TXN_ID, ACCOUNT_ID, TXN_TS, TXN_DATE, AMOUNT, MERCHANT_NAME, MCC, CHANNEL, AUTH_RESPONSE_CODE, SOURCE_FEED, SOURCE_FILE)
FROM (SELECT $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, METADATA$FILENAME
      FROM @CARD_DB.CARD_CORE_TB.PROCESSOR_LANDING/late_arrivals/)
FILE_FORMAT = (FORMAT_NAME = 'CARD_DB_COLLAB.LAB_REWARDS.FF_PROCESSOR_CSV')
PATTERN = '<regex for the affected feed and dates, e.g. .*AUTH_CNP_202611(27|28|29|30).*>';

-- F2. Confirm the late rows fill the gap: production + late file vs normal volume
SELECT l.txn_date, l.source_feed, COUNT(*) AS late_rows,
       (SELECT COUNT(*) FROM CARD_DB.CARD_CORE_TB.CARD_TRANSACTIONS p WHERE p.txn_date = l.txn_date) AS prod_rows,
       COUNT(*) + (SELECT COUNT(*) FROM CARD_DB.CARD_CORE_TB.CARD_TRANSACTIONS p WHERE p.txn_date = l.txn_date) AS combined_rows,
       COUNT_IF(EXISTS (SELECT 1 FROM CARD_DB.CARD_CORE_TB.CARD_TRANSACTIONS p WHERE p.txn_id = l.txn_id)) AS already_in_prod
FROM CARD_DB_COLLAB.<SCHEMA>.LATE_ARRIVING_TRANSACTIONS l
GROUP BY 1, 2 ORDER BY 1;

-- F3. Rerun the pipeline worksheet (it unions production + LATE_ARRIVING_TRANSACTIONS)
EXECUTE IMMEDIATE FROM @CARD_DB_COLLAB.LAB_REWARDS.PUBLISHED_SQL/03_campaign_pipeline.sql USING (schema => '<SCHEMA>');
