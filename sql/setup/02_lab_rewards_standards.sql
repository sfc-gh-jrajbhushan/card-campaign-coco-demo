-- =====================================================================
-- CARD_DB_COLLAB.LAB_REWARDS : published ingestion standards
-- Publish once; every analyst, skill, and pipeline calls the same rules.
-- Pure SQL (no Python packages). Synthetic demo data only.
-- =====================================================================
USE SCHEMA CARD_DB_COLLAB.LAB_REWARDS;

-- ---------- Account numbers ----------
CREATE OR REPLACE FUNCTION STD_ACCOUNT_ID(S VARCHAR)
RETURNS VARCHAR
COMMENT = 'Standard 10-digit account number. Strips non-digits and restores leading zeros lost by Excel. NULL if not 1-10 digits.'
AS $$
  IFF(REGEXP_REPLACE(S, '[^0-9]', '') RLIKE '^[0-9]{1,10}$', LPAD(REGEXP_REPLACE(S, '[^0-9]', ''), 10, '0'), NULL)
$$;

-- ---------- Card numbers (never stored in full) ----------
CREATE OR REPLACE FUNCTION LUHN_SUM(D VARCHAR)
RETURNS NUMBER
COMMENT = 'Internal helper: Luhn checksum of a digit string (up to 19 digits).'
AS $$
  IFF(LENGTH(D) >= 1, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 0, 1)), 0) +
  IFF(LENGTH(D) >= 2, IFF(TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 1, 1)) * 2 > 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 1, 1)) * 2 - 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 1, 1)) * 2), 0) +
  IFF(LENGTH(D) >= 3, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 2, 1)), 0) +
  IFF(LENGTH(D) >= 4, IFF(TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 3, 1)) * 2 > 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 3, 1)) * 2 - 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 3, 1)) * 2), 0) +
  IFF(LENGTH(D) >= 5, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 4, 1)), 0) +
  IFF(LENGTH(D) >= 6, IFF(TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 5, 1)) * 2 > 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 5, 1)) * 2 - 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 5, 1)) * 2), 0) +
  IFF(LENGTH(D) >= 7, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 6, 1)), 0) +
  IFF(LENGTH(D) >= 8, IFF(TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 7, 1)) * 2 > 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 7, 1)) * 2 - 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 7, 1)) * 2), 0) +
  IFF(LENGTH(D) >= 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 8, 1)), 0) +
  IFF(LENGTH(D) >= 10, IFF(TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 9, 1)) * 2 > 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 9, 1)) * 2 - 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 9, 1)) * 2), 0) +
  IFF(LENGTH(D) >= 11, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 10, 1)), 0) +
  IFF(LENGTH(D) >= 12, IFF(TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 11, 1)) * 2 > 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 11, 1)) * 2 - 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 11, 1)) * 2), 0) +
  IFF(LENGTH(D) >= 13, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 12, 1)), 0) +
  IFF(LENGTH(D) >= 14, IFF(TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 13, 1)) * 2 > 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 13, 1)) * 2 - 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 13, 1)) * 2), 0) +
  IFF(LENGTH(D) >= 15, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 14, 1)), 0) +
  IFF(LENGTH(D) >= 16, IFF(TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 15, 1)) * 2 > 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 15, 1)) * 2 - 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 15, 1)) * 2), 0) +
  IFF(LENGTH(D) >= 17, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 16, 1)), 0) +
  IFF(LENGTH(D) >= 18, IFF(TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 17, 1)) * 2 > 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 17, 1)) * 2 - 9, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 17, 1)) * 2), 0) +
  IFF(LENGTH(D) >= 19, TRY_TO_NUMBER(SUBSTR(D, LENGTH(D) - 18, 1)), 0)
$$;

CREATE OR REPLACE FUNCTION PAN_STATUS(S VARCHAR)
RETURNS VARCHAR
COMMENT = 'Classifies a card number value: VALID, ALREADY_MASKED, INVALID_LUHN, INVALID_FORMAT, or MISSING.'
AS $$
  CASE
    WHEN S IS NULL OR TRIM(S) = '' THEN 'MISSING'
    WHEN UPPER(TRIM(S)) RLIKE '^[X*]{4}[- ]?[X*]{4}[- ]?[X*]{4}[- ]?[0-9]{4}$' THEN 'ALREADY_MASKED'
    WHEN NOT (TRIM(S) RLIKE '^[0-9 -]+$') THEN 'INVALID_FORMAT'
    WHEN LENGTH(REGEXP_REPLACE(S, '[^0-9]', '')) NOT BETWEEN 13 AND 19 THEN 'INVALID_FORMAT'
    WHEN MOD(CARD_DB_COLLAB.LAB_REWARDS.LUHN_SUM(REGEXP_REPLACE(S, '[^0-9]', '')), 10) = 0 THEN 'VALID'
    ELSE 'INVALID_LUHN'
  END
$$;

CREATE OR REPLACE FUNCTION MASK_PAN(S VARCHAR)
RETURNS VARCHAR
COMMENT = 'Masks a card number to XXXX-XXXX-XXXX-1234. Returns NULL for invalid or missing numbers.'
AS $$
  IFF(CARD_DB_COLLAB.LAB_REWARDS.PAN_STATUS(S) IN ('VALID', 'ALREADY_MASKED'),
      'XXXX-XXXX-XXXX-' || RIGHT(REGEXP_REPLACE(S, '[^0-9]', ''), 4), NULL)
$$;

CREATE OR REPLACE FUNCTION PAN_LAST4(S VARCHAR)
RETURNS VARCHAR
COMMENT = 'Last 4 digits of a valid or already-masked card number; NULL otherwise.'
AS $$
  IFF(CARD_DB_COLLAB.LAB_REWARDS.PAN_STATUS(S) IN ('VALID', 'ALREADY_MASKED'), RIGHT(REGEXP_REPLACE(S, '[^0-9]', ''), 4), NULL)
$$;

-- ---------- Dates ----------
CREATE OR REPLACE FUNCTION SLASH_DATE_EVIDENCE(S VARCHAR)
RETURNS VARCHAR
COMMENT = 'For NN/NN/YYYY values: DMY_PROOF (first part > 12), MDY_PROOF (second part > 12), AMBIGUOUS, or NOT_SLASH. Use across a whole file to decide its convention.'
AS $$
  CASE
    WHEN NOT (TRIM(S) RLIKE '^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$') THEN 'NOT_SLASH'
    WHEN SPLIT_PART(TRIM(S), '/', 1)::INT > 12 THEN 'DMY_PROOF'
    WHEN SPLIT_PART(TRIM(S), '/', 2)::INT > 12 THEN 'MDY_PROOF'
    ELSE 'AMBIGUOUS'
  END
$$;

CREATE OR REPLACE FUNCTION STD_DATE(S VARCHAR, SLASH_ORDER VARCHAR DEFAULT 'MDY')
RETURNS DATE
COMMENT = 'Standardizes mixed date text to DATE. Handles YYYY-MM-DD, NN/NN/YYYY (SLASH_ORDER MDY or DMY), Mon D YYYY, DD-Mon-YY, DD-Mon-YYYY, YYYYMMDD, and Excel serial numbers. NULL if unparseable.'
AS $$
  CASE
    WHEN TRIM(S) RLIKE '^[0-9]{4}-[0-9]{1,2}-[0-9]{1,2}$' THEN TRY_TO_DATE(TRIM(S), 'YYYY-MM-DD')
    WHEN TRIM(S) RLIKE '^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$'
      THEN TRY_TO_DATE(TRIM(S), IFF(UPPER(SLASH_ORDER) = 'DMY', 'DD/MM/YYYY', 'MM/DD/YYYY'))
    WHEN TRIM(S) RLIKE '^[A-Za-z]{3} [0-9]{1,2}, [0-9]{4}$' THEN TRY_TO_DATE(TRIM(S), 'MON DD, YYYY')
    WHEN TRIM(S) RLIKE '^[0-9]{1,2}-[A-Za-z]{3}-[0-9]{2}$' THEN TRY_TO_DATE(TRIM(S), 'DD-MON-YY')
    WHEN TRIM(S) RLIKE '^[0-9]{1,2}-[A-Za-z]{3}-[0-9]{4}$' THEN TRY_TO_DATE(TRIM(S), 'DD-MON-YYYY')
    WHEN TRIM(S) RLIKE '^[0-9]{8}$' THEN TRY_TO_DATE(TRIM(S), 'YYYYMMDD')
    WHEN TRIM(S) RLIKE '^[0-9]{5}$' AND TRIM(S)::INT BETWEEN 20000 AND 60000
      THEN DATEADD(day, TRIM(S)::INT, '1899-12-30'::DATE)
    ELSE NULL
  END
$$;

-- ---------- Codes and flags ----------
CREATE OR REPLACE FUNCTION STD_CHANNEL(S VARCHAR)
RETURNS VARCHAR
COMMENT = 'Standard campaign channel: EMAIL, APP, MAIL, CONTROL. NULL if unrecognized.'
AS $$
  CASE REGEXP_REPLACE(UPPER(S), '[^A-Z]', '')
    WHEN 'EMAIL' THEN 'EMAIL'
    WHEN 'APP' THEN 'APP' WHEN 'APPPUSH' THEN 'APP' WHEN 'PUSH' THEN 'APP' WHEN 'MOBILEAPP' THEN 'APP'
    WHEN 'MAIL' THEN 'MAIL' WHEN 'DIRECTMAIL' THEN 'MAIL' WHEN 'DM' THEN 'MAIL'
    WHEN 'CONTROL' THEN 'CONTROL' WHEN 'CTRL' THEN 'CONTROL' WHEN 'HOLDOUT' THEN 'CONTROL'
    ELSE NULL
  END
$$;

CREATE OR REPLACE FUNCTION STD_GROUP(S VARCHAR)
RETURNS VARCHAR
COMMENT = 'Standard test group: TEST or CONTROL. NULL if unrecognized.'
AS $$
  CASE UPPER(TRIM(S))
    WHEN 'TEST' THEN 'TEST' WHEN 'T' THEN 'TEST'
    WHEN 'CONTROL' THEN 'CONTROL' WHEN 'C' THEN 'CONTROL' WHEN 'HOLDOUT' THEN 'CONTROL'
    ELSE NULL
  END
$$;

CREATE OR REPLACE FUNCTION STD_FLAG(S VARCHAR)
RETURNS BOOLEAN
COMMENT = 'Standard yes/no flag from Y/N, YES/NO, TRUE/FALSE, T/F, 1/0. NULL if unrecognized.'
AS $$
  CASE UPPER(TRIM(S))
    WHEN 'Y' THEN TRUE WHEN 'YES' THEN TRUE WHEN 'TRUE' THEN TRUE WHEN 'T' THEN TRUE WHEN '1' THEN TRUE
    WHEN 'N' THEN FALSE WHEN 'NO' THEN FALSE WHEN 'FALSE' THEN FALSE WHEN 'F' THEN FALSE WHEN '0' THEN FALSE
    ELSE NULL
  END
$$;

CREATE OR REPLACE FUNCTION STD_RESPONSE_METHOD(S VARCHAR)
RETURNS VARCHAR
COMMENT = 'Standard response method: APP, WEB, PHONE. NULL if unrecognized.'
AS $$
  CASE REGEXP_REPLACE(UPPER(S), '[^A-Z]', '')
    WHEN 'APP' THEN 'APP' WHEN 'MOBILE' THEN 'APP' WHEN 'MOBILEAPP' THEN 'APP'
    WHEN 'WEB' THEN 'WEB' WHEN 'ONLINE' THEN 'WEB'
    WHEN 'PHONE' THEN 'PHONE' WHEN 'CALLCENTER' THEN 'PHONE'
    ELSE NULL
  END
$$;

CREATE OR REPLACE FUNCTION STD_AMOUNT(S VARCHAR)
RETURNS NUMBER(14,2)
COMMENT = 'Standard currency amount: strips $ and commas; (50.00) means negative. NULL if unparseable.'
AS $$
  IFF(TRIM(S) RLIKE '^\\(.*\\)$', -1, 1) * TRY_TO_NUMBER(REGEXP_REPLACE(S, '[^0-9.]', ''), 14, 2)
$$;

-- ---------- Offer reference (from Holiday_Offer_Terms.pdf section 2) ----------
-- Created by the skill from the PDF during the demo; see the card-file-ingest skill.

-- ---------- Ingestion audit tables ----------
CREATE TABLE IF NOT EXISTS INGEST_LOG (
  RUN_ID VARCHAR COMMENT 'One id per skill run',
  FILE_NAME VARCHAR,
  TARGET_TABLE VARCHAR,
  ROWS_READ NUMBER,
  ROWS_LOADED NUMBER,
  ROWS_REJECTED NUMBER COMMENT 'Failed a data-quality rule; written to INGEST_REJECTS',
  ROWS_REPAIRED NUMBER COMMENT 'Loaded after a standard rule changed the value (dates, ids, masking, codes)',
  ROWS_FLAGGED NUMBER COMMENT 'Loaded but failed a business rule (e.g. offer eligibility)',
  MATCH_RATE_PCT NUMBER(5,1) COMMENT 'Share of loaded rows whose account exists in CARD_DB.CARD_CORE_TB.CARD_ACCOUNTS',
  STATUS VARCHAR COMMENT 'OK, REPAIRED, NEEDS_REVIEW, FAILED',
  NOTES VARCHAR COMMENT 'Decisions made during the load',
  LOADED_AT TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,
  REPAIR_DETAIL VARIANT COMMENT 'Counts by repair type',
  FLAG_DETAIL VARIANT COMMENT 'Counts by business-rule flag',
  REJECT_DETAIL VARIANT COMMENT 'Counts by reject reason'
) COMMENT = 'One row per file per ingestion run. Source of truth for ingestion summaries.';

CREATE TABLE IF NOT EXISTS INGEST_REJECTS (
  RUN_ID VARCHAR,
  FILE_NAME VARCHAR,
  SOURCE_ROW NUMBER COMMENT 'Row number in the source file (first data row = 1)',
  REJECT_REASON VARCHAR,
  RAW_RECORD VARIANT COMMENT 'Original row with card numbers masked - full card numbers are never stored'
) COMMENT = 'Rows that failed a data-quality rule, with the reason.';

-- ---------- Landing stage + file format ----------
CREATE STAGE IF NOT EXISTS CAMPAIGN_LANDING
  DIRECTORY = (ENABLE = TRUE)
  COMMENT = 'Landing zone for analyst campaign files';

CREATE OR REPLACE FILE FORMAT FF_CSV_TEXT
  TYPE = CSV SKIP_HEADER = 1 FIELD_OPTIONALLY_ENCLOSED_BY = '"' TRIM_SPACE = TRUE
  EMPTY_FIELD_AS_NULL = TRUE NULL_IF = ('')
  COMMENT = 'Read every CSV column as text; standards are applied with the STD_ functions';

CREATE OR REPLACE FILE FORMAT FF_CSV_HEADER
  TYPE = CSV SKIP_HEADER = 0 FIELD_OPTIONALLY_ENCLOSED_BY = '"'
  COMMENT = 'Same as FF_CSV_TEXT but keeps the header row - use to read column names';

CREATE STAGE IF NOT EXISTS REPORT_OUT
  COMMENT = 'Report data JSON handoff: query results land here and are downloaded unchanged for rendering';

CREATE STAGE IF NOT EXISTS PUBLISHED_SQL
  COMMENT = 'Published SQL worksheets run with EXECUTE IMMEDIATE FROM (schema passed as a parameter)';
