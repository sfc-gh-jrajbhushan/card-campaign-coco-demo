-- load_patterns.sql : tested SQL patterns for card campaign files.
-- Placeholders: <SCHEMA> target schema, <RUN_ID> run id, <FILE> staged file name,
-- <DATE_ORDER> 'MDY' or 'DMY' (decided from SLASH_DATE_EVIDENCE), $n = column positions from the header.
-- Stage: @CARD_DB_COLLAB.LAB_REWARDS.CAMPAIGN_LANDING   Rules: CARD_DB_COLLAB.LAB_REWARDS.*
-- Always fully qualify; functions live in CARD_DB_COLLAB.LAB_REWARDS.

-- =====================================================================
-- P0. Read the header row (column names and positions)
-- =====================================================================
SELECT $1, $2, $3, $4, $5, $6, $7, $8
FROM @CARD_DB_COLLAB.LAB_REWARDS.CAMPAIGN_LANDING/<FILE> (FILE_FORMAT => 'CARD_DB_COLLAB.LAB_REWARDS.FF_CSV_HEADER')
LIMIT 1;

-- =====================================================================
-- P1. Profile a file (counts only - never select raw card numbers)
-- Adapt the column list; one UNION branch per check.
-- =====================================================================
WITH s AS (SELECT $1 c1, $2 c2, $3 c3, $4 c4 FROM @CARD_DB_COLLAB.LAB_REWARDS.CAMPAIGN_LANDING/<FILE> (FILE_FORMAT => 'CARD_DB_COLLAB.LAB_REWARDS.FF_CSV_TEXT'))
SELECT 'card_status' AS check_name, CARD_DB_COLLAB.LAB_REWARDS.PAN_STATUS(c2) AS val, COUNT(*) AS n FROM s GROUP BY 1, 2
UNION ALL SELECT 'date_pattern', REGEXP_REPLACE(REGEXP_REPLACE(c3, '[0-9]', '9'), '[A-Za-z]', 'a'), COUNT(*) FROM s GROUP BY 1, 2
UNION ALL SELECT 'slash_date_evidence', CARD_DB_COLLAB.LAB_REWARDS.SLASH_DATE_EVIDENCE(c3), COUNT(*) FROM s GROUP BY 1, 2
UNION ALL SELECT 'code_values', c4, COUNT(*) FROM s GROUP BY 1, 2
UNION ALL SELECT 'acct_length', LENGTH(c1)::VARCHAR, COUNT(*) FROM s GROUP BY 1, 2
UNION ALL SELECT 'exact_dup_rows', 'extra copies', COUNT(*) - COUNT(DISTINCT c1, c2, c3, c4) FROM s
ORDER BY 1, 3 DESC;

-- =====================================================================
-- P2. Account match rate: as delivered vs after STD_ACCOUNT_ID
-- =====================================================================
WITH s AS (SELECT $1 AS acct FROM @CARD_DB_COLLAB.LAB_REWARDS.CAMPAIGN_LANDING/<FILE> (FILE_FORMAT => 'CARD_DB_COLLAB.LAB_REWARDS.FF_CSV_TEXT'))
SELECT COUNT(*) AS rows_read,
  ROUND(100 * COUNT(a1.account_id) / COUNT(*), 1) AS match_pct_as_is,
  ROUND(100 * COUNT(a2.account_id) / COUNT(*), 1) AS match_pct_after_std,
  MIN(LENGTH(s.acct)) AS min_len, MAX(LENGTH(s.acct)) AS max_len
FROM s
LEFT JOIN CARD_DB.CARD_CORE_TB.CARD_ACCOUNTS a1 ON a1.account_id = s.acct
LEFT JOIN CARD_DB.CARD_CORE_TB.CARD_ACCOUNTS a2 ON a2.account_id = CARD_DB_COLLAB.LAB_REWARDS.STD_ACCOUNT_ID(s.acct);

-- =====================================================================
-- P3. Offer reference tables from the offer terms PDF (values come from the PDF text)
-- =====================================================================
CREATE OR REPLACE TABLE CARD_DB_COLLAB.<SCHEMA>.REF_OFFER_CODES (
  OFFER_CODE VARCHAR, CHANNEL_NAME VARCHAR, CHANNEL_CODE VARCHAR, TEST_GROUP VARCHAR, DESCRIPTION VARCHAR
) COMMENT = 'Offer codes - extracted from <PDF name and version>' AS
SELECT * FROM VALUES ('<code>', '<channel as written>', '<EMAIL|APP|MAIL|CONTROL>', '<TEST|CONTROL>', '<description>');

CREATE OR REPLACE TABLE CARD_DB_COLLAB.<SCHEMA>.REF_OFFER_RULES (
  RULE_ID VARCHAR, RULE_TYPE VARCHAR, RULE_TEXT VARCHAR, PARAM_VALUE VARCHAR, PDF_SECTION VARCHAR
) COMMENT = 'Offer rules and parameters - extracted from <PDF name and version>' AS
SELECT * FROM VALUES ('<id>', '<ELIGIBILITY|QUALIFYING_SPEND|BONUS|RISK_GUARDRAIL|PERIOD>', '<rule text>', '<param>', '<section>');
-- Rule ids the downstream pipeline expects: E1 E2 E3 Q1 Q2 (comma-separated MCCs) Q3 B1 B2 R1 R2 P1 P2

-- =====================================================================
-- P4. TARGET LIST file -> standardized working table (no full card numbers stored)
-- =====================================================================
CREATE OR REPLACE TRANSIENT TABLE CARD_DB_COLLAB.<SCHEMA>._STD_CAMPAIGN_TARGETS AS
WITH src AS (
  SELECT METADATA$FILE_ROW_NUMBER AS source_row, $1 acct_raw, $2 card_raw, $3 offer_raw, $4 channel_raw, $5 group_raw, $6 selected_raw, $7 email_ok_raw
  FROM @CARD_DB_COLLAB.LAB_REWARDS.CAMPAIGN_LANDING/<FILE> (FILE_FORMAT => 'CARD_DB_COLLAB.LAB_REWARDS.FF_CSV_TEXT')
), std AS (
  SELECT source_row,
    CARD_DB_COLLAB.LAB_REWARDS.STD_ACCOUNT_ID(acct_raw) AS account_id,
    CARD_DB_COLLAB.LAB_REWARDS.PAN_STATUS(card_raw) AS pan_status,
    CARD_DB_COLLAB.LAB_REWARDS.MASK_PAN(card_raw) AS card_masked,
    CARD_DB_COLLAB.LAB_REWARDS.PAN_LAST4(card_raw) AS card_last4,
    UPPER(TRIM(offer_raw)) AS offer_code,
    CARD_DB_COLLAB.LAB_REWARDS.STD_CHANNEL(channel_raw) AS channel,
    CARD_DB_COLLAB.LAB_REWARDS.STD_GROUP(group_raw) AS test_group,
    CARD_DB_COLLAB.LAB_REWARDS.STD_DATE(selected_raw, '<DATE_ORDER>') AS selected_date,
    CARD_DB_COLLAB.LAB_REWARDS.STD_FLAG(email_ok_raw) AS email_ok,
    acct_raw <> CARD_DB_COLLAB.LAB_REWARDS.STD_ACCOUNT_ID(acct_raw) AS fix_account_id,
    NOT (selected_raw RLIKE '^[0-9]{4}-[0-9]{2}-[0-9]{2}$') AS fix_date,
    channel_raw <> COALESCE(CARD_DB_COLLAB.LAB_REWARDS.STD_CHANNEL(channel_raw), '') AS fix_channel,
    group_raw <> COALESCE(CARD_DB_COLLAB.LAB_REWARDS.STD_GROUP(group_raw), '') AS fix_group,
    UPPER(email_ok_raw) NOT IN ('TRUE', 'FALSE') AS fix_flag,
    ROW_NUMBER() OVER (PARTITION BY acct_raw, card_raw, offer_raw, channel_raw, group_raw, selected_raw, email_ok_raw ORDER BY source_row) AS dup_rn,
    OBJECT_CONSTRUCT('Account Number', acct_raw,
                     'Card', COALESCE(CARD_DB_COLLAB.LAB_REWARDS.MASK_PAN(card_raw), 'INVALID-XXXX-' || RIGHT(REGEXP_REPLACE(card_raw, '[^0-9]', ''), 4)),
                     'Offer', offer_raw, 'Channel', channel_raw, 'Group', group_raw, 'Selected On', selected_raw, 'Email OK', email_ok_raw) AS raw_record_masked
  FROM src
)
SELECT s.*,
  CASE
    WHEN s.dup_rn > 1 THEN 'DUPLICATE_ROW'
    WHEN s.account_id IS NULL THEN 'INVALID_ACCOUNT_ID'
    WHEN s.pan_status NOT IN ('VALID', 'ALREADY_MASKED') THEN 'INVALID_CARD_NUMBER_' || s.pan_status
    WHEN s.selected_date IS NULL THEN 'UNPARSEABLE_DATE'
    WHEN o.offer_code IS NULL THEN 'UNKNOWN_OFFER_CODE'
    WHEN s.channel IS NULL OR s.channel <> o.channel_code THEN 'CHANNEL_OFFER_MISMATCH'
    WHEN s.test_group IS NULL OR s.test_group <> o.test_group THEN 'GROUP_OFFER_MISMATCH'
    WHEN a.account_id IS NULL THEN 'ACCOUNT_NOT_IN_PROD'
  END AS reject_reason
FROM std s
LEFT JOIN CARD_DB_COLLAB.<SCHEMA>.REF_OFFER_CODES o ON o.offer_code = s.offer_code
LEFT JOIN CARD_DB.CARD_CORE_TB.CARD_ACCOUNTS a ON a.account_id = s.account_id;

INSERT INTO CARD_DB_COLLAB.LAB_REWARDS.INGEST_REJECTS (RUN_ID, FILE_NAME, SOURCE_ROW, REJECT_REASON, RAW_RECORD)
SELECT '<RUN_ID>', '<FILE>', source_row, reject_reason, raw_record_masked
FROM CARD_DB_COLLAB.<SCHEMA>._STD_CAMPAIGN_TARGETS WHERE reject_reason IS NOT NULL;

-- Final table: eligibility rules E1-E3 evaluated against production
CREATE OR REPLACE TABLE CARD_DB_COLLAB.<SCHEMA>.CAMPAIGN_TARGETS (
  ACCOUNT_ID VARCHAR(10), CARD_MASKED VARCHAR, CARD_LAST4 VARCHAR(4), OFFER_CODE VARCHAR, CHANNEL VARCHAR, TEST_GROUP VARCHAR,
  SELECTED_DATE DATE, EMAIL_OK BOOLEAN, IS_ELIGIBLE BOOLEAN, INELIGIBLE_REASON VARCHAR, LAST4_MATCHES_PROD BOOLEAN,
  SOURCE_ROW NUMBER, RUN_ID VARCHAR
) COMMENT = 'Campaign target list - standardized from <FILE>' AS
SELECT s.account_id, s.card_masked, s.card_last4, s.offer_code, s.channel, s.test_group, s.selected_date, s.email_ok,
  (a.status_code = 'A' AND a.open_date <= '<E2 date>' AND COALESCE(st.days_past_due, 0) < <E3 days>) AS is_eligible,
  CASE WHEN a.status_code <> 'A' THEN 'E1_NOT_ACTIVE'
       WHEN COALESCE(st.days_past_due, 0) >= <E3 days> THEN 'E3_30_DPD_AT_LAUNCH'
       WHEN a.open_date > '<E2 date>' THEN 'E2_OPEN_LT_6_MONTHS' END AS ineligible_reason,
  s.card_last4 = a.card_last4,
  s.source_row, '<RUN_ID>'
FROM CARD_DB_COLLAB.<SCHEMA>._STD_CAMPAIGN_TARGETS s
JOIN CARD_DB.CARD_CORE_TB.CARD_ACCOUNTS a ON a.account_id = s.account_id
LEFT JOIN CARD_DB.CARD_CORE_TB.CARD_STATEMENTS st ON st.account_id = s.account_id AND st.cycle_date = '<statement date before launch>'
WHERE s.reject_reason IS NULL;

-- =====================================================================
-- P5. RESPONSES file -> standardized working table (load AFTER the target list)
-- =====================================================================
CREATE OR REPLACE TRANSIENT TABLE CARD_DB_COLLAB.<SCHEMA>._STD_OFFER_RESPONSES AS
WITH src AS (
  SELECT METADATA$FILE_ROW_NUMBER AS source_row, $1 acct_raw, $2 offer_raw, $3 resp_dt_raw, $4 method_raw
  FROM @CARD_DB_COLLAB.LAB_REWARDS.CAMPAIGN_LANDING/<FILE> (FILE_FORMAT => 'CARD_DB_COLLAB.LAB_REWARDS.FF_CSV_TEXT')
), std AS (
  SELECT source_row,
    CARD_DB_COLLAB.LAB_REWARDS.STD_ACCOUNT_ID(acct_raw) AS account_id,
    UPPER(TRIM(offer_raw)) AS offer_code,
    CARD_DB_COLLAB.LAB_REWARDS.STD_DATE(resp_dt_raw, '<DATE_ORDER>') AS response_date,
    CARD_DB_COLLAB.LAB_REWARDS.STD_RESPONSE_METHOD(method_raw) AS response_method,
    acct_raw <> COALESCE(CARD_DB_COLLAB.LAB_REWARDS.STD_ACCOUNT_ID(acct_raw), '') AS fix_account_id,
    CARD_DB_COLLAB.LAB_REWARDS.SLASH_DATE_EVIDENCE(resp_dt_raw) <> 'NOT_SLASH' AS fix_date_dmy,
    method_raw <> COALESCE(CARD_DB_COLLAB.LAB_REWARDS.STD_RESPONSE_METHOD(method_raw), '') AS fix_method,
    OBJECT_CONSTRUCT('Acct Num', acct_raw, 'Offer Cd', offer_raw, 'Resp Dt', resp_dt_raw, 'Resp Method', method_raw) AS raw_record_masked
  FROM src
), ranked AS (
  SELECT std.*, ROW_NUMBER() OVER (PARTITION BY account_id ORDER BY response_date NULLS LAST, source_row) AS dup_rn FROM std
)
SELECT r.*,
  CASE
    WHEN r.account_id IS NULL THEN 'INVALID_ACCOUNT_ID'
    WHEN r.response_date IS NULL THEN 'UNPARSEABLE_DATE'
    WHEN r.dup_rn > 1 THEN 'DUPLICATE_RESPONSE'
    WHEN t.account_id IS NULL THEN 'NOT_IN_TARGET_LIST'
    WHEN o.test_group = 'CONTROL' THEN 'CONTROL_CANNOT_RESPOND'
    WHEN r.offer_code <> t.offer_code THEN 'OFFER_CODE_MISMATCH'
    WHEN r.response_date NOT BETWEEN '<enrollment start>' AND '<enrollment end>' THEN 'OUTSIDE_ENROLLMENT_WINDOW'
  END AS reject_reason,
  t.is_eligible AS target_is_eligible
FROM ranked r
LEFT JOIN CARD_DB_COLLAB.<SCHEMA>.CAMPAIGN_TARGETS t ON t.account_id = r.account_id
LEFT JOIN CARD_DB_COLLAB.<SCHEMA>.REF_OFFER_CODES o ON o.offer_code = r.offer_code;

INSERT INTO CARD_DB_COLLAB.LAB_REWARDS.INGEST_REJECTS (RUN_ID, FILE_NAME, SOURCE_ROW, REJECT_REASON, RAW_RECORD)
SELECT '<RUN_ID>', '<FILE>', source_row, reject_reason, raw_record_masked
FROM CARD_DB_COLLAB.<SCHEMA>._STD_OFFER_RESPONSES WHERE reject_reason IS NOT NULL;

CREATE OR REPLACE TABLE CARD_DB_COLLAB.<SCHEMA>.OFFER_RESPONSES (
  ACCOUNT_ID VARCHAR(10), OFFER_CODE VARCHAR, RESPONSE_DATE DATE, RESPONSE_METHOD VARCHAR, TARGET_IS_ELIGIBLE BOOLEAN,
  SOURCE_ROW NUMBER, RUN_ID VARCHAR
) COMMENT = 'Campaign enrollments - standardized from <FILE>' AS
SELECT account_id, offer_code, response_date, response_method, target_is_eligible, source_row, '<RUN_ID>'
FROM CARD_DB_COLLAB.<SCHEMA>._STD_OFFER_RESPONSES WHERE reject_reason IS NULL;

-- =====================================================================
-- P6. INGEST_LOG row (all counts computed by SQL). Shown for the target list;
--     for responses use fix_account_id / fix_date_dmy / fix_method and FLAG RESPONDER_TARGET_INELIGIBLE.
-- =====================================================================
INSERT INTO CARD_DB_COLLAB.LAB_REWARDS.INGEST_LOG
  (RUN_ID, FILE_NAME, TARGET_TABLE, ROWS_READ, ROWS_LOADED, ROWS_REJECTED, ROWS_REPAIRED, ROWS_FLAGGED, MATCH_RATE_PCT, STATUS, NOTES, REPAIR_DETAIL, FLAG_DETAIL, REJECT_DETAIL)
WITH s AS (SELECT * FROM CARD_DB_COLLAB.<SCHEMA>._STD_CAMPAIGN_TARGETS),
t AS (SELECT * FROM CARD_DB_COLLAB.<SCHEMA>.CAMPAIGN_TARGETS),
ok AS (SELECT * FROM s WHERE reject_reason IS NULL)
SELECT '<RUN_ID>', '<FILE>', '<SCHEMA>.CAMPAIGN_TARGETS',
  (SELECT COUNT(*) FROM s), (SELECT COUNT(*) FROM t), (SELECT COUNT(*) FROM s WHERE reject_reason IS NOT NULL),
  (SELECT COUNT(*) FROM ok WHERE pan_status = 'VALID' OR fix_date OR fix_channel OR fix_group OR fix_flag OR fix_account_id),
  (SELECT COUNT(*) FROM t WHERE NOT is_eligible),
  (SELECT ROUND(100 * COUNT(a.account_id) / COUNT(*), 1) FROM t LEFT JOIN CARD_DB.CARD_CORE_TB.CARD_ACCOUNTS a USING (account_id)),
  '<OK|REPAIRED|NEEDS_REVIEW>',
  '<one or two sentences: the decisions made and the evidence for each. No counts that are not in the detail columns.>',
  (SELECT OBJECT_CONSTRUCT('card_numbers_masked', COUNT_IF(pan_status = 'VALID'), 'dates_standardized', COUNT_IF(fix_date),
                           'channels_standardized', COUNT_IF(fix_channel), 'groups_standardized', COUNT_IF(fix_group), 'flags_standardized', COUNT_IF(fix_flag)) FROM ok),
  (SELECT OBJECT_AGG(ineligible_reason, n::VARIANT) FROM (SELECT ineligible_reason, COUNT(*) n FROM t WHERE NOT is_eligible GROUP BY 1)),
  (SELECT OBJECT_AGG(reject_reason, n::VARIANT) FROM (SELECT reject_reason, COUNT(*) n FROM s WHERE reject_reason IS NOT NULL GROUP BY 1));
