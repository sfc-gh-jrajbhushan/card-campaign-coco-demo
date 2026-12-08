-- =====================================================================
-- 02  THE MANUAL WAY: load the marketing files as-is
-- Every column lands as text. This is where most analysts start -
-- and where the trouble begins.
-- =====================================================================
USE WAREHOUSE CARD_DEMO_WH;
USE SCHEMA CARD_DB_COLLAB.LAB_REWARDS;

-- 1. Load the target list as text
CREATE OR REPLACE TABLE RAW_CAMPAIGN_TARGETS (
  ACCOUNT_NUMBER VARCHAR, CARD VARCHAR, OFFER VARCHAR, CHANNEL VARCHAR,
  TEST_GROUP VARCHAR, SELECTED_ON VARCHAR, EMAIL_OK VARCHAR
);
COPY INTO RAW_CAMPAIGN_TARGETS FROM @CAMPAIGN_LANDING/campaign_targets.csv FILE_FORMAT = (FORMAT_NAME = 'FF_CSV_TEXT');

-- 2. Load the responses as text
CREATE OR REPLACE TABLE RAW_OFFER_RESPONSES (
  ACCT_NUM VARCHAR, OFFER_CD VARCHAR, RESP_DT VARCHAR, RESP_METHOD VARCHAR
);
COPY INTO RAW_OFFER_RESPONSES FROM @CAMPAIGN_LANDING/offer_responses.csv FILE_FORMAT = (FORMAT_NAME = 'FF_CSV_TEXT');

-- 3. Look at it
SELECT * FROM RAW_CAMPAIGN_TARGETS LIMIT 15;

-- 4. How many ways did people write a date? a channel?
SELECT 'date formats' AS what, COUNT(DISTINCT REGEXP_REPLACE(REGEXP_REPLACE(selected_on, '[0-9]', '9'), '[A-Za-z]', 'a')) AS variations FROM RAW_CAMPAIGN_TARGETS
UNION ALL
SELECT 'channel spellings', COUNT(DISTINCT channel) FROM RAW_CAMPAIGN_TARGETS
UNION ALL
SELECT 'test group spellings', COUNT(DISTINCT test_group) FROM RAW_CAMPAIGN_TARGETS;

-- 5. Try to join the responses to production accounts
SELECT COUNT(*) AS responses, COUNT(a.account_id) AS matched_to_production
FROM RAW_OFFER_RESPONSES r
LEFT JOIN CARD_DB.CARD_CORE_TB.CARD_ACCOUNTS a ON a.account_id = r.acct_num;
-- 0 matches. Why? (Look at ACCT_NUM vs ACCOUNT_ID.)

-- 6. And RAW_CAMPAIGN_TARGETS.CARD now holds full card numbers in plain text,
--    which breaks the card data standard. Clean up.
DROP TABLE RAW_CAMPAIGN_TARGETS;
DROP TABLE RAW_OFFER_RESPONSES;
