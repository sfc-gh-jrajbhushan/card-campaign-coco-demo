# Card nightly pipeline - CARD_NIGHTLY_LOAD

**Owner:** Card Data Engineering (synthetic demo document) · **Target:** `CARD_DB.CARD_CORE_TB` · **Run history:** `CARD_DB.CARD_CORE_TB.PIPELINE_RUN_LOG`

## 1. What it loads

| Table | Source | Feed id | Refresh |
|---|---|---|---|
| `CARD_TRANSACTIONS` | Card processor - card-present authorizations (POS, contactless) | `AUTH_CP` | Nightly, previous business date |
| `CARD_TRANSACTIONS` | Card processor - card-not-present authorizations (online, in-app) | `AUTH_CNP` | Nightly, previous business date |
| `CARD_ACCOUNTS` | Card core account system | `ACCOUNTS` | Nightly, changed accounts only |
| `CARD_STATEMENTS` | Billing system | `STATEMENTS` | Monthly at cycle end |

`CARD_TRANSACTIONS.SOURCE_FEED` records which feed each row arrived in.

## 2. Schedule

- Processor files must land in `@CARD_DB.CARD_CORE_TB.PROCESSOR_LANDING` by **01:30 ET**.
- `CARD_NIGHTLY_LOAD` runs at **02:00 ET** and loads whatever has arrived.
- One row per feed per night is written to `PIPELINE_RUN_LOG` with `STATUS` = `SUCCEEDED` or `PARTIAL`.

## 3. Expected volumes

| Feed | Typical rows per day | Notes |
|---|---|---|
| `AUTH_CP` | ~430,000 | |
| `AUTH_CNP` | ~220,000 | Rises on holiday and promotional days |
| All authorizations | ~650,000 | A day **below 80% of the trailing 7-day average** means data is missing - investigate before using that day |

## 4. Health check (run before publishing any analysis that uses `CARD_TRANSACTIONS`)

```sql
SELECT data_date, source_feed, rows_loaded, status, status_detail
FROM CARD_DB.CARD_CORE_TB.PIPELINE_RUN_LOG
WHERE table_name = 'CARD_TRANSACTIONS' AND data_date BETWEEN '<start>' AND '<end>' AND status <> 'SUCCEEDED';
```
Also compare daily row counts in `CARD_TRANSACTIONS` against section 3.

## 5. Known issue: late-arriving processor files

At holiday peaks the processor can miss the 01:30 ET cutoff. The nightly load then runs without that feed, and the run
is logged as `PARTIAL` for the affected `SOURCE_FEED` and `DATA_DATE`.

- **Where the late file lands:** `@CARD_DB.CARD_CORE_TB.PROCESSOR_LANDING/late_arrivals/<FEED>_<YYYYMMDD>/`
- **Format:** gzip CSV with a header row. Columns, in order:
  `TXN_ID, ACCOUNT_ID, TXN_TS, TXN_DATE, AMOUNT, MERCHANT_NAME, MCC, CHANNEL, AUTH_RESPONSE_CODE, SOURCE_FEED`
- **Backfill:** data engineering backfills `CARD_CORE_TB` within 3-5 business days after reconciliation with the processor.
  The run log status then changes to `BACKFILLED`.

**If your analysis can't wait for the backfill:**
1. **Never write to `CARD_CORE_TB`.** Production is owned by data engineering.
2. Load the late files into your lab as `LATE_ARRIVING_TRANSACTIONS` (same columns as above).
3. Combine with production, **de-duplicated on `TXN_ID`** so nothing is counted twice after the backfill lands.
4. Say in your readout that late-arriving data was included, and from which files.
5. Drop `LATE_ARRIVING_TRANSACTIONS` once the run log shows `BACKFILLED`.

## 6. What is not affected

`CARD_STATEMENTS` comes from the billing system, which receives authorizations on its own schedule.
Statement balances, payments and days past due are complete even when an authorization feed is late.
