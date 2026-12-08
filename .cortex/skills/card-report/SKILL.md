---
name: card-report
description: "Build the Holiday Spend Bonus campaign readout from the campaign pipeline output: refresh the CAMPAIGN_SV semantic view, run the production data health check, troubleshoot and fix late-arriving data using docs/pipeline_flow.md (with approval), pull every number from Snowflake, write short commentary, and render the fixed HTML template with number validation. Use when: campaign report, campaign readout, did the campaign work, report from template. Triggers: card-report, campaign report, readout, HTML report."
---

# Card campaign readout

Produces `reports/<OUT>/campaign_report.html` from a **fixed template**. Numbers come only from Snowflake
(`report_data.sql`); the model writes commentary only, and the renderer rejects any commentary number that
is not in the data. **Before reporting, the skill checks that production data is complete** and fixes gaps
the way `docs/pipeline_flow.md` prescribes.

## Setup

Defaults unless the user says otherwise: schema `LAB_REWARDS` (database `CARD_DB_COLLAB`), output folder `live`,
project root = folder containing `.cortex/`, campaign window `2026-10-01` to `2026-11-30`.
Production `CARD_DB.CARD_CORE_TB` is **read only** - never write to it.

## Workflow

### Step 1: Check inputs

`CAMPAIGN_TARGETS`, `OFFER_RESPONSES`, `REF_OFFER_CODES`, `REF_OFFER_RULES` must exist in the schema
(from `card-file-ingest`). If missing, tell the user to run `card-file-ingest` first and stop.
If `CAMPAIGN_ACCOUNT_RESULTS` is missing, run the pipeline worksheet (Step 4.4 command).

### Step 2: Refresh definitions

```sql
EXECUTE IMMEDIATE FROM @CARD_DB_COLLAB.LAB_REWARDS.PUBLISHED_SQL/04_semantic_view.sql USING (schema => '<SCHEMA>');
CREATE TABLE IF NOT EXISTS CARD_DB_COLLAB.<SCHEMA>.REPORT_SNAPSHOTS (SNAPSHOT_LABEL VARCHAR, TAKEN_AT TIMESTAMP_NTZ, METRICS VARIANT);
```

### Step 3: Production data health check (always)

Run **H1** and **H2** from `references/data_health_check.sql` for the campaign window.

- **No rows from H1** -> data is complete. Go to Step 5.
- **Rows from H1** -> something is off. Continue to Step 4.

### Step 4: Troubleshoot and fix

1. **Read** `<PROJECT_ROOT>/docs/pipeline_flow.md`. Match the symptom (which days, which `SOURCE_FEED`,
   `% of normal`, `STATUS_DETAIL`) to the documented cause and remedy.
2. **Explain to the user** in 3-4 lines: what is off, why (quote the doc section), which campaign numbers
   it affects, and the documented fix (late files found in H2).
3. **MANDATORY STOPPING POINT** - ask: "Load the late files into <SCHEMA>.LATE_ARRIVING_TRANSACTIONS and rerun the
   pipeline? Production stays untouched." If the user declines, go to Step 5 and report the issue unfixed.
4. After approval, run in order from `references/data_health_check.sql`:
   - **F0** snapshot - only if `LATE_ARRIVING_TRANSACTIONS` is empty (so "before" is truly before)
   - **F1** load the late files (set `PATTERN` to the affected feed and dates)
   - **F2** confirm combined volume is back to normal and `already_in_prod` = 0
   - **F3** rerun the pipeline:
     `EXECUTE IMMEDIATE FROM @CARD_DB_COLLAB.LAB_REWARDS.PUBLISHED_SQL/03_campaign_pipeline.sql USING (schema => '<SCHEMA>');`
5. **If any reconciliation check in F3 has expected <> actual: STOP** and show the user.

### Step 5: Export report data (no hand-typed numbers)

```bash
mkdir -p <PROJECT_ROOT>/reports/<OUT>
```
```sql
EXECUTE IMMEDIATE FROM @CARD_DB_COLLAB.LAB_REWARDS.PUBLISHED_SQL/report_data.sql USING (schema => '<SCHEMA>', out => '<OUT>');
GET @CARD_DB_COLLAB.LAB_REWARDS.REPORT_OUT/<OUT>/report_data.json file://<PROJECT_ROOT>/reports/<OUT>/;
```
Read `report_data.json`.

### Step 6: Write commentary

Write `<PROJECT_ROOT>/reports/<OUT>/commentary.json` with exactly these keys, plain text, max 420 characters each:

| Key | Content |
|---|---|
| `headline` | Did it work, in 1-2 sentences: lift, incremental spend vs bonus cost, risk result |
| `data_check` | What the health check found, the cause from the pipeline doc, and before -> after for engaged customers and incremental spend (or "all days complete") |
| `spend` | Test vs control, October vs November, incremental spend per account |
| `channel` | Best and worst channel by response rate; engaged customers |
| `risk` | Guardrail result per FICO tier vs the R1 threshold; utilization |
| `recommendation` | One concrete action that follows from the numbers (include data follow-up if a fix was applied) |

Rules:
- Cite only numbers present in `report_data.json`, rounded as displayed (percents 1 decimal, dollars whole, ratios 1 decimal).
- Fractions in the data (e.g. `0.293597`) are shown as percents (`29.4%`).
- If the risk ratio exceeds `rules.R1` in any tier, the headline and recommendation must say so.

### Step 7: Render and validate

```bash
python3 <SKILL_DIR>/scripts/render_campaign_report.py --data <PROJECT_ROOT>/reports/<OUT>/report_data.json --commentary <PROJECT_ROOT>/reports/<OUT>/commentary.json --out <PROJECT_ROOT>/reports/<OUT>/campaign_report.html
```
**If it prints VALIDATION FAILED:** rewrite only `commentary.json` and rerun (max 3 attempts).
Never edit `report_data.json` or the template. After 3 failures, show the message to the user.

### Step 8: Deliver

Open the HTML and give a 4-bullet summary: data check result, lift, return on bonus, risk guardrail.

## Stopping Points

- Step 4.3: approval before loading late data
- Step 4.5: reconciliation mismatch after the fix
- Step 7: validation still failing after 3 attempts

**Resume rule:** after approval in Step 4.3, run through Step 8 without asking again.

## Output

`reports/<OUT>/report_data.json`, `commentary.json`, `campaign_report.html`
(template `assets/campaign_report_template.html` v2.0, Capital One palette - layout never changes between runs).
