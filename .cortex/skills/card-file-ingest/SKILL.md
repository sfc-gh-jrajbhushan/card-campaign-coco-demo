---
name: card-file-ingest
description: "Ingest messy card campaign files (CSV target lists, offer responses) into Snowflake using the card data standards (standards/card_data_standards.md) and the published LAB_REWARDS rule functions: profile, standardize dates/account ids/codes, mask card numbers, apply offer rules from a terms PDF, reject bad rows with reasons, log every file, and produce an HTML ingestion summary. Use when: loading campaign files, landing CSVs, standardizing analyst files, ingestion summary. Triggers: ingest, load files, campaign files, landing, card-file-ingest."
---

# Card campaign file ingestion

Loads analyst files from `@CARD_DB_COLLAB.LAB_REWARDS.CAMPAIGN_LANDING` into a target schema using the
**published rule functions** in `CARD_DB_COLLAB.LAB_REWARDS`. The agent decides *which* rule applies to
*which* column; the functions do the transforming, so results are identical every run.

## Setup

1. **Load** `<PROJECT_ROOT>/standards/card_data_standards.md` (the business standards). Required.
2. **Load** `references/ingest_standards.md` (standard -> function map, outcomes, card-number handling). Required.
3. **Load** `references/load_patterns.sql` (tested SQL patterns P0-P6). Required.
4. Defaults unless the user says otherwise:
   - Target schema: `LAB_REWARDS` (database `CARD_DB_COLLAB`)
   - Run id: `LIVE_<YYYYMMDD_HHMI>` (current time)
   - Project root: the folder containing `.cortex/` and `landing/`
   - Warehouse: `CARD_DEMO_WH`
   - Production: `CARD_DB.CARD_CORE_TB` (read only - never write to it)

## Workflow

### Step 1: Find the files

1. `LIST @CARD_DB_COLLAB.LAB_REWARDS.CAMPAIGN_LANDING;`
2. If the user named local files (e.g. in `landing/`) that are not on the stage, upload them:
   `PUT file://<PROJECT_ROOT>/landing/<file> @CARD_DB_COLLAB.LAB_REWARDS.CAMPAIGN_LANDING AUTO_COMPRESS=FALSE OVERWRITE=TRUE;`
3. Skip files already in `LAB_REWARDS.INGEST_LOG` for this target schema unless the user asks to reload.

### Step 2: Read the business rules document

If an offer terms PDF is provided (e.g. `landing/Holiday_Offer_Terms.pdf`), **read it** and extract:
offer codes + channels, eligibility rules, qualifying-spend rules, bonus terms, risk guardrail, periods.
Prepare pattern **P3** values (rule ids E1-E3, Q1-Q3, B1-B2, R1-R2, P1-P2). Quote the PDF section for each.

### Step 3: Profile every CSV (no loading yet)

For each file:
1. **P0** - read the header. Map columns to the standard by **content**, not by header name
   (e.g. `Acct Num` -> account_id, `Resp Dt` -> response date).
2. **P1** - profile: card number status counts, date patterns, `SLASH_DATE_EVIDENCE`, code values, duplicates.
   Never select raw card values.
3. **P2** - account match rate as delivered vs after `STD_ACCOUNT_ID`. If they differ, find out why
   (e.g. lengths 6-7 instead of 10 = leading zeros stripped).
4. Decide the **date convention per file** using the rule in `ingest_standards.md`.
5. Decide the **load order**: files that reference another file (responses -> targets) load after it.

### Step 4: Present the plan

**MANDATORY STOPPING POINT** - present one plan for all files and wait for approval:

```
Plan for run <RUN_ID> -> CARD_DB_COLLAB.<SCHEMA>
Reference tables from <PDF>: REF_OFFER_CODES (<n> codes), REF_OFFER_RULES (<n> rules)
1. <file>  (<rows> rows)  -> <TABLE>
   Columns: <source> -> <standard> ...
   Decisions: <date convention + evidence>, <account id fix + match rates>, <card numbers: n valid / n masked / n invalid>
   Rejects: <rules>   Flags: <business rules>
2. <file> ...
Approve? (yes / change something)
```

Also stop and ask if: date evidence conflicts, match rate after standardization is under 95%, or a column
cannot be mapped confidently.

### Step 5: Load (after approval, in the planned order)

1. **P3** - create `REF_OFFER_CODES` and `REF_OFFER_RULES` in the target schema.
2. Per file, adapt **P4** (target list) or **P5** (responses): set column positions, `<DATE_ORDER>`,
   dates and thresholds from `REF_OFFER_RULES`. For other file types, follow the same shape:
   `_STD_` working table from the stage -> rejects insert -> final table from rows with no reject reason.
3. **P6** - insert one `INGEST_LOG` row per file. `NOTES` = the decisions and their evidence in plain English.

**If a statement fails:** fix the SQL and retry (max 3 attempts per statement), then ask the user.

### Step 6: Verify

For each file check: `rows_read = rows_loaded + rows_rejected`; loaded table count = `ROWS_LOADED`;
no column in any table holds a full card number. Report any mismatch to the user before Step 7.

### Step 7: Ingestion summary

1. Show a short table in chat from `INGEST_LOG` for the run (file, read, loaded, repaired, flagged, rejected, match %).
2. HTML summary - numbers come only from Snowflake:
   ```bash
   mkdir -p <PROJECT_ROOT>/reports/<OUT>
   ```
   Then (OUT = `live` unless told otherwise):
   ```sql
   EXECUTE IMMEDIATE FROM @CARD_DB_COLLAB.LAB_REWARDS.PUBLISHED_SQL/ingest_summary_data.sql USING (run_id => '<RUN_ID>', out => '<OUT>');
   GET @CARD_DB_COLLAB.LAB_REWARDS.REPORT_OUT/<OUT>/ingest_summary.json file://<PROJECT_ROOT>/reports/<OUT>/;
   ```
   ```bash
   python3 <SKILL_DIR>/scripts/render_ingest_summary.py --data <PROJECT_ROOT>/reports/<OUT>/ingest_summary.json --out <PROJECT_ROOT>/reports/<OUT>/ingest_summary.html
   ```
3. Open the HTML for the user.

## Stopping Points

- Step 4: plan approval (one approval for all files)
- Step 3/4: conflicting date evidence, match rate under 95%, or unmappable column
- Step 6: any reconciliation mismatch

**Resume rule:** after approval, run Steps 5-7 without asking again unless a stopping condition occurs.

## If asked "what decisions did you make?"

Answer from `INGEST_LOG.NOTES` and the profiling evidence: a numbered list, one line each, with the evidence.

## Output

- `CARD_DB_COLLAB.<SCHEMA>`: `REF_OFFER_CODES`, `REF_OFFER_RULES`, one clean table per file
- `LAB_REWARDS.INGEST_LOG` (one row per file) and `INGEST_REJECTS` (masked)
- `reports/<OUT>/ingest_summary.html`
