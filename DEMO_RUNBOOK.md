# Demo runbook - "Did the holiday campaign work?" (30 min)

All data is synthetic. Account `DEMO_JRAJBHUSHAN` · warehouse `CARD_DEMO_WH` (Small).
Run Cortex Code from this folder so the project skills in `.cortex/skills/` load.
Word-for-word presenter script: `TALK_TRACK.md`.

## Where things live (Capital One naming)

| Location | What | Story role |
|---|---|---|
| `CARD_DB.CARD_CORE_TB` | 1M accounts, ~59M authorizations (Sep-Nov), 3M statements, code lookups, `PIPELINE_RUN_LOG`, `CARD_NIGHTLY_LOAD` task (suspended), `PROCESSOR_LANDING` stage | Production, owned by data engineering. Read only |
| `CARD_DB_COLLAB.LAB_REWARDS` | Rule functions, landing stage with the 2 CSVs + PDF, ingest log | Rewards team lab. Live demo writes here |
| `CARD_DB_COLLAB.LAB_REWARDS_BACKUP` | Finished run, including the data fix | Fallback |

## Files you show

| File | When |
|---|---|
| `sql/01_check_production.sql` | Act 1 |
| `sql/02_manual_ingest.sql` | Act 2a - the manual way |
| `standards/card_data_standards.md` | Act 2b - one page of rules |
| `sql/03_campaign_pipeline.sql` | Act 3 |
| `docs/pipeline_flow.md` | Act 4 - only if someone asks where the fix came from |

Everything else (`sql/setup/`, `.cortex/skills/`) stays behind the scenes.

## Before the call

1. Reset: `EXECUTE IMMEDIATE FROM @CARD_DB_COLLAB.LAB_REWARDS.PUBLISHED_SQL/99_reset_demo.sql;` and `rm -f reports/live/*`
2. Browser tabs (fallback): `reports/backup/ingest_summary.html`, `reports/backup/campaign_report.html`
3. Open `landing/offer_responses.csv` and `landing/Holiday_Offer_Terms.pdf`
4. Rehearse once with the prompts below, then reset again.

## Flow

### Act 1 - What I already have (3 min)
Run `sql/01_check_production.sql`. "~59M authorizations, 1M accounts, loaded every night by data engineering. I don't touch it."

### Act 2 - What I just got (10 min)
**2a. The manual way (3 min).** Run `sql/02_manual_ingest.sql` step by step:
5 date formats, 20 channel spellings, **0 of 1,209 responses match production**, full card numbers in a text column.
"This is a day of cleanup SQL before I can even start."

**2b. The skill way (7 min).** Show `standards/card_data_standards.md` for 20 seconds. Then:
> $card-file-ingest load the two files in the landing stage using our card data standards and the rules in landing/Holiday_Offer_Terms.pdf

Watch for: dates fixed per file (targets MM/DD, call center DD/MM), card numbers masked, **0% -> 100% match after restoring
leading zeros**, 185 ineligible targets flagged from the PDF, then **it stops for plan approval**. Approve.
Expected: 6,221 read · 6,178 loaded · 43 rejected · 244 flagged.
> List the decisions you made and why.

### Act 3 - The pipeline (4 min)
Open `sql/03_campaign_pipeline.sql`, walk the 5 commented steps in plain words, run it.
The reconciliation checks tie out. "My files, joined to 59M production rows, in seconds."

### Act 4 - The answer, and the wow (10 min)
> $card-report build the campaign readout

What happens:
1. The skill runs a **data health check** on production before reporting.
2. **Something's off:** Nov 27-30 (Black Friday to Cyber Monday) are at 66-78% of normal volume, when they should be the peak.
3. It reads `docs/pipeline_flow.md`: the online (`AUTH_CNP`) processor file missed the 01:30 cutoff, and the late files are in `PROCESSOR_LANDING/late_arrivals/`.
4. It explains this and **asks permission** to load the late files into the lab (never production). Approve.
5. It loads 878,477 late rows, confirms volume is back to normal with 0 duplicates, and reruns your pipeline.
6. The report includes a **Data check: FIXED** section:

| | Before fix | After fix |
|---|---|---|
| Customers who earned the bonus | 885 | **916** (+31) |
| Total incremental spend | $436,042 | **$470,930** |
| Spend lift | 10.5% | **10.7%** |
| Return on bonus | 9.9x | **10.3x** |

Headline: **10.7% lift, $470,930 incremental for $45,800 of bonuses**. App push best at 38.9% response.
**Risk guardrail BREACH**: low-FICO responders at 2.1x control delinquency.

Line for the room: *"Without the check, we'd have told leadership 31 customers didn't earn a bonus they did earn, and undersold the campaign by $35K."*

### Close (3 min)
"Two prompts. It followed our standards, our offer rules and our pipeline runbook, asked before acting, and every number ties to Snowflake. Next month: same two prompts."

## Why it doesn't hallucinate or cost a lot (talking points)

- Standards are a readable doc; enforcement is published SQL functions. The agent picks which rule applies; the functions transform.
- Decisions come from evidence (date proof, match rates, volume vs normal), with human approval before any write.
- Every count is computed by SQL and logged. Report numbers go query -> JSON -> template; the model never types them.
- The renderer rejects commentary numbers that aren't in the data. Try editing `commentary.json` to show it.
- A fixed template means the same layout every month; brand/compliance review it once.
- Published worksheets run with `EXECUTE IMMEDIATE FROM ... USING (schema => ...)`. Rerun, don't regenerate.
- Small warehouse; profiling returns counts, never raw rows; card numbers are never selected or stored.

## Fallback
"Here's the run from this morning": open the `reports/backup/*.html` tabs; query `CARD_DB_COLLAB.LAB_REWARDS_BACKUP`.

## Caveats
- The skills have not been rehearsed end-to-end from their one-line prompts after this restructure. Every SQL step was tested in the backup run. Rehearse first.
- The demo depends on project skills, local `PUT`/`GET` and a local Python renderer, so run it from Cortex Code in the IDE or CLI. Support in Cortex Code in Snowsight is not verified.
- The commentary check proves cited numbers exist in the data, not that each is used in the right sentence.
