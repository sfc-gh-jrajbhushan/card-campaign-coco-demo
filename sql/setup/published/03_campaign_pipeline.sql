-- =====================================================================
-- 03  CAMPAIGN RESULTS PIPELINE - Holiday Spend Bonus 2026
-- Joins the standardized campaign files (this lab) to production card
-- data (CARD_DB.CARD_CORE_TB). Run top to bottom; each step takes seconds.
-- Definitions come from Holiday_Offer_Terms.pdf (table REF_OFFER_RULES).
-- =====================================================================
USE WAREHOUSE CARD_DEMO_WH;
USE SCHEMA CARD_DB_COLLAB.{{ schema }};

-- ---------------------------------------------------------------------
-- 1. Campaign transactions: production + any late-arriving files
--    LATE_ARRIVING_TRANSACTIONS is empty unless a processor file is late
--    (docs/pipeline_flow.md section 5). De-duplicated on TXN_ID.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS LATE_ARRIVING_TRANSACTIONS (
  TXN_ID VARCHAR, ACCOUNT_ID VARCHAR(10), TXN_TS TIMESTAMP_NTZ, TXN_DATE DATE, AMOUNT NUMBER(12,2),
  MERCHANT_NAME VARCHAR, MCC VARCHAR(4), CHANNEL VARCHAR, AUTH_RESPONSE_CODE VARCHAR(2), SOURCE_FEED VARCHAR,
  SOURCE_FILE VARCHAR, LOADED_AT TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
) COMMENT = 'Processor files that missed the nightly cutoff, loaded into this lab until data engineering backfills production';

CREATE OR REPLACE TRANSIENT TABLE _CAMPAIGN_TXNS AS
SELECT x.txn_id, x.account_id, x.txn_date, x.amount, x.mcc, x.auth_response_code, FALSE AS from_late_file
FROM CARD_DB.CARD_CORE_TB.CARD_TRANSACTIONS x
JOIN CAMPAIGN_TARGETS t ON t.account_id = x.account_id
WHERE x.txn_date BETWEEN '2026-10-01' AND '2026-11-30'
UNION ALL
SELECT l.txn_id, l.account_id, l.txn_date, l.amount, l.mcc, l.auth_response_code, TRUE
FROM LATE_ARRIVING_TRANSACTIONS l
JOIN CAMPAIGN_TARGETS t ON t.account_id = l.account_id
WHERE l.txn_date BETWEEN '2026-10-01' AND '2026-11-30'
  AND NOT EXISTS (SELECT 1 FROM CARD_DB.CARD_CORE_TB.CARD_TRANSACTIONS p WHERE p.txn_id = l.txn_id AND p.txn_date = l.txn_date);

-- ---------------------------------------------------------------------
-- 2. Qualifying spend per account, October vs November
--    Rules Q1 + Q2: approved purchases only, cash-like MCCs excluded
-- ---------------------------------------------------------------------
CREATE OR REPLACE TRANSIENT TABLE _MONTHLY_QUAL_SPEND AS
SELECT account_id,
       SUM(IFF(txn_date BETWEEN '2026-10-01' AND '2026-10-31', amount, 0)) AS oct_qual_spend,
       SUM(IFF(txn_date BETWEEN '2026-11-01' AND '2026-11-30', amount, 0)) AS nov_qual_spend
FROM _CAMPAIGN_TXNS
WHERE auth_response_code = '00'
  AND mcc NOT IN (SELECT TRIM(value) FROM REF_OFFER_RULES, LATERAL SPLIT_TO_TABLE(param_value, ',') WHERE rule_id = 'Q2')
GROUP BY account_id;

-- ---------------------------------------------------------------------
-- 3. Bonus qualification: $500+ qualifying spend within 30 days of enrolling
--    Rules Q3 + B1 + B2
-- ---------------------------------------------------------------------
CREATE OR REPLACE TRANSIENT TABLE _POST_ENROLL_SPEND AS
SELECT r.account_id, SUM(x.amount) AS post_enroll_30d_spend
FROM OFFER_RESPONSES r
JOIN _CAMPAIGN_TXNS x
  ON x.account_id = r.account_id
 AND x.txn_date BETWEEN r.response_date AND LEAST(DATEADD(day, 30, r.response_date), '2026-11-30'::DATE)
 AND x.auth_response_code = '00'
 AND x.mcc NOT IN (SELECT TRIM(value) FROM REF_OFFER_RULES, LATERAL SPLIT_TO_TABLE(param_value, ',') WHERE rule_id = 'Q2')
GROUP BY r.account_id;

-- ---------------------------------------------------------------------
-- 4. One row per campaign account: who they are, what they did, credit outcome
--    Risk guardrail inputs (PDF section 6): DPD at launch vs Nov 30, utilization
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE CAMPAIGN_ACCOUNT_RESULTS
COMMENT = 'Holiday Spend Bonus 2026 - one row per targeted account with spend, enrollment, bonus and credit outcomes'
AS
SELECT
  t.account_id, t.offer_code, t.channel, t.test_group, t.is_eligible, t.ineligible_reason,
  a.product_code, a.fico_band,
  IFF(a.fico_score < 660, 'LOW FICO (<660)', 'HIGHER FICO (660+)')           AS fico_tier,
  r.account_id IS NOT NULL                                                   AS responded,
  r.response_date, r.response_method,
  COALESCE(m.oct_qual_spend, 0)                                              AS oct_qual_spend,
  COALESCE(m.nov_qual_spend, 0)                                              AS nov_qual_spend,
  COALESCE(p.post_enroll_30d_spend, 0)                                       AS post_enroll_30d_spend,
  (r.account_id IS NOT NULL AND COALESCE(p.post_enroll_30d_spend, 0) >= 500)  AS is_engaged,
  IFF(r.account_id IS NOT NULL AND COALESCE(p.post_enroll_30d_spend, 0) >= 500, 50, 0) AS bonus_amount,
  COALESCE(s_oct.days_past_due, 0) < 30                                      AS current_at_launch,
  s_nov.days_past_due                                                        AS nov_days_past_due,
  (COALESCE(s_oct.days_past_due, 0) < 30 AND s_nov.days_past_due >= 30)      AS is_new_30dpd,
  s_nov.utilization_pct                                                      AS nov_utilization_pct
FROM CAMPAIGN_TARGETS t
JOIN CARD_DB.CARD_CORE_TB.CARD_ACCOUNTS a              ON a.account_id = t.account_id
LEFT JOIN OFFER_RESPONSES r                            ON r.account_id = t.account_id
LEFT JOIN _MONTHLY_QUAL_SPEND m                        ON m.account_id = t.account_id
LEFT JOIN _POST_ENROLL_SPEND p                         ON p.account_id = t.account_id
LEFT JOIN CARD_DB.CARD_CORE_TB.CARD_STATEMENTS s_oct   ON s_oct.account_id = t.account_id AND s_oct.cycle_date = '2026-10-31'
LEFT JOIN CARD_DB.CARD_CORE_TB.CARD_STATEMENTS s_nov   ON s_nov.account_id = t.account_id AND s_nov.cycle_date = '2026-11-30';

-- ---------------------------------------------------------------------
-- 5. Reconciliation checks - every number should tie out
-- ---------------------------------------------------------------------
SELECT 'targets in results' AS check_name,
       (SELECT COUNT(*) FROM CAMPAIGN_TARGETS) AS expected,
       (SELECT COUNT(*) FROM CAMPAIGN_ACCOUNT_RESULTS) AS actual
UNION ALL
SELECT 'responders in results',
       (SELECT COUNT(*) FROM OFFER_RESPONSES),
       (SELECT COUNT_IF(responded) FROM CAMPAIGN_ACCOUNT_RESULTS)
UNION ALL
SELECT 'Nov qualifying spend ($): production + late files',
       ROUND((SELECT SUM(x.amount) FROM CARD_DB.CARD_CORE_TB.CARD_TRANSACTIONS x JOIN CAMPAIGN_TARGETS t USING (account_id)
         WHERE x.txn_date BETWEEN '2026-11-01' AND '2026-11-30' AND x.auth_response_code = '00' AND x.mcc NOT IN ('6011','6051','4829','7995'))
       + (SELECT COALESCE(SUM(l.amount), 0) FROM LATE_ARRIVING_TRANSACTIONS l JOIN CAMPAIGN_TARGETS t USING (account_id)
         WHERE l.txn_date BETWEEN '2026-11-01' AND '2026-11-30' AND l.auth_response_code = '00' AND l.mcc NOT IN ('6011','6051','4829','7995')
           AND NOT EXISTS (SELECT 1 FROM CARD_DB.CARD_CORE_TB.CARD_TRANSACTIONS p WHERE p.txn_id = l.txn_id AND p.txn_date = l.txn_date))),
       (SELECT ROUND(SUM(nov_qual_spend)) FROM CAMPAIGN_ACCOUNT_RESULTS)
UNION ALL
SELECT 'late-arriving rows used (info)',
       (SELECT COUNT_IF(from_late_file) FROM _CAMPAIGN_TXNS),
       (SELECT COUNT_IF(from_late_file) FROM _CAMPAIGN_TXNS);
