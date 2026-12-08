# Talk track - "Did the holiday campaign work?"

Presenter script for the 30-minute demo. `DEMO_RUNBOOK.md` has setup, expected numbers and fallback;
this file covers **what to say, what to click, and where to point**. All data is synthetic.

> **Readiness (as of this commit):** the skills have not yet been rehearsed end to end from their one-line prompts,
> and the Snowsight changes are in progress: the skills still live in `.cortex/skills/` (Snowsight Workspaces read
> `.snowflake/cortex/skills/`), and write steps are not yet bundled into published worksheets, so Snowsight will show
> several approval cards. Until that lands, present from Cortex Code in the IDE or CLI, or use the approval tips below.

## The story in one breath

A rewards analyst gets two messy files from marketing and a PDF of offer rules, and has to answer leadership's
question: *did the holiday campaign work?* The manual way is a day of cleanup SQL. With Cortex Code it's two
prompts. It follows the team's standards and the PDF, asks before it writes, finds a production data gap nobody
mentioned, fixes it the way data engineering's runbook says, and produces a branded readout where every number
ties back to Snowflake.

## Demo flow at a glance

```
Act 1  What I have          3 min   sql/01_check_production.sql
Act 2a The manual way       3 min   sql/02_manual_ingest.sql
Act 2b The skill way        7 min   prompt 1 -> approve plan -> ingest summary
Act 3  The pipeline         4 min   sql/03_campaign_pipeline.sql
Act 4  The answer + wow    10 min   prompt 2 -> approve late-file fix -> campaign readout
Close                       3 min   repo + "same two prompts next month"
```

You type **two prompts** and click **approve twice**. Everything else is narration.

---

## Before you start (5 min, off camera)

1. Reset: `EXECUTE IMMEDIATE FROM @CARD_DB_COLLAB.LAB_REWARDS.PUBLISHED_SQL/99_reset_demo.sql;` and `rm -f reports/live/*`.
2. Open tabs: `landing/offer_responses.csv`, `landing/Holiday_Offer_Terms.pdf`, `standards/card_data_standards.md`,
   and the fallback reports `reports/backup/ingest_summary.html` and `reports/backup/campaign_report.html`.
3. Warehouse `CARD_DEMO_WH` running, role with access to `CARD_DB` and `CARD_DB_COLLAB`.
4. **Approvals (Snowsight):** stay on *Default approvals*. The first time a card appears for a statement type,
   choose **Allow in this chat** so it doesn't ask again. Don't use *Bypass approvals* - the "it asks before acting"
   message is part of the story. The two skill questions (plan approval, late-file approval) are questions, not
   tool cards, and still appear.

---

## Act 1 - What I already have (3 min)

**On screen:** `sql/01_check_production.sql`. Run steps 1-3.

**Say:**
> "This is production card data: about 59 million authorizations, a million accounts, three million statements.
> Data engineering loads it every night. I'm an analyst - I read it, I never write to it."

**Point at:** the row counts, then the monthly spend trend.

**Transition:**
> "That's what I have. Here's what marketing just sent me."

## Act 2a - The manual way (3 min)

**On screen:** `landing/offer_responses.csv` for 10 seconds, then `sql/02_manual_ingest.sql` step by step.

**Say, as each step runs:**
- Step 4: *"Five different date formats. Twenty ways to spell four channels."*
- Step 5: *"Zero of 1,209 responses match a production account. Zero."*
- Step 6: *"And now I've got full card numbers sitting in a text column. That breaks our card data standard on its own."*

**Land it:**
> "This is a day of cleanup SQL before I can even start the analysis. And next month I do it again."

## Act 2b - The skill way (7 min)

**On screen:** `standards/card_data_standards.md` for 20 seconds.

**Say:**
> "Governance gave us one page of rules: account numbers are 10 digits, card numbers are never stored, dates are
> ISO. The rules are enforced by published SQL functions, not by the AI. Watch it pick which rule applies where."

**Type prompt 1:**
> `$card-file-ingest load the two files in the landing stage using our card data standards and the rules in landing/Holiday_Offer_Terms.pdf`

**While it profiles (narrate, don't read the output):**
- *"It's reading the PDF for the offer codes and eligibility rules."*
- *"It's profiling - counts only. It never pulls a raw card number into the conversation."*
- *"Watch the dates: the target list is month-first, the call center file is day-first. It proves that per file from
  values like 15/11 that can only be one way."*
- *"Here's the big one: 0% match to production as delivered, 100% after restoring the leading zeros Excel stripped."*

**When the plan appears - stopping point 1:**
> "And it stops. It shows me its plan and waits. Nothing is written until I say yes."

Point at the file-to-table mapping and the three key decisions, then **approve**.

**When the ingest summary opens:**
- Top cards: *"6,221 rows read, 6,178 loaded, 43 rejected, 244 flagged."*
- Colored strip per file: *"Read, loaded, repaired, flagged, rejected - every row accounted for."*
- Amber panel: *"185 targets flagged as ineligible straight from the PDF's rules."*
- Rejected samples: *"Card numbers masked even in the reject log."*

**Optional, only if asked or if you're ahead of time:**
> `List the decisions you made and why.`

## Act 3 - The pipeline (4 min)

**On screen:** `sql/03_campaign_pipeline.sql`. Walk the five commented steps in plain words, then run it.

**Say:**
1. *"Pull campaign transactions from production."*
2. *"Qualifying spend - approved purchases only, cash-like merchants excluded, per the PDF."*
3. *"Who earned the $50 bonus: $500 within 30 days of enrolling."*
4. *"One row per account with spend, bonus and credit outcome."*
5. *"Reconciliation checks."*

**Land it:**
> "Expected equals actual on every check. My two files, joined to 59 million production rows, in seconds."

## Act 4 - The answer, and the wow (10 min)

**Type prompt 2:**
> `$card-report build the campaign readout`

**Set it up:**
> "Before it reports anything, the skill runs a data health check on production. Every time."

**When it finds the gap (let it explain, then add):**
> "Black Friday through Cyber Monday are running at 66 to 78 percent of normal volume. Those should be the busiest
> days of the year."
>
> "It went and read data engineering's pipeline runbook. The online processor file missed the 1:30 a.m. cutoff,
> and the late files are sitting in a landing folder."

**Stopping point 2 - it asks permission:**
> "It's asking to load the late files into *my lab*, not production. Production stays untouched. Yes."

**While it loads and reruns:**
> "878,477 late rows, checked for duplicates against production - zero overlap - then it reruns my pipeline."

**When the readout opens, walk it top to bottom:**
1. **Headline + green cards:** *"10.7% spend lift. $470,930 incremental spend for $45,800 of bonuses - 10.3x return."*
2. **Red BREACH card:** *"But the risk guardrail is breached: low-FICO responders are going delinquent at 2.1 times
   the control rate. The PDF says call that out, so it does."*
3. **Data check - FIXED, green tiles:** *"Before the fix: 885 customers earned the bonus. After: 916. Incremental spend
   $436K before, $471K after."*
4. **Channels:** *"App push is the winner at 38.9% response."*
5. **Definitions at the bottom:** *"Every number comes from one semantic view, with the definition straight from the PDF."*

**The line for the room:**
> "Without that check, we'd have told leadership 31 customers didn't earn a bonus they did earn, and undersold the
> campaign by $35K."

## Close (3 min)

> "Two prompts. It followed our standards, our offer rules and our pipeline runbook. It asked before it acted.
> And every number on that page ties back to Snowflake."
>
> "It's all in git: the skills, the standards, the SQL. Next month, same two prompts."

**Optional git moment (not yet rehearsed):** show the GitHub repo, or the Snowsight Workspace created from it,
and point at `.cortex/skills/` - *"The workflow is code. It's reviewed and versioned like anything else."*

---

## If someone asks...

| Question | Answer |
|---|---|
| "How do I know it didn't make numbers up?" | Every count is SQL, logged in `INGEST_LOG`. Report numbers go query -> JSON -> fixed template. The renderer rejects any commentary number that isn't in the data. Offer to edit `commentary.json` live to show it fail. |
| "Where did the fix come from?" | Open `docs/pipeline_flow.md` section 5. The agent matched the symptom to the documented cause and remedy. |
| "Did it touch production?" | No. Late rows went to `LAB_REWARDS.LATE_ARRIVING_TRANSACTIONS`, de-duplicated on `TXN_ID`. Drop the table once data engineering backfills. |
| "What about card numbers?" | Profiled by status counts only, never selected. Only masked value and last 4 are stored, including in rejects. |
| "What does it cost?" | Small warehouse; profiling returns counts, not rows; worksheets are published once and rerun, not regenerated. |
| "Will it look the same next month?" | Yes. Fixed template, same layout every run, so brand and compliance review it once. |

## If something goes wrong

| Symptom | Do this |
|---|---|
| Unexpected question from the skill (date conflict, match under 95%) | Answer it - "that's the guardrail working" - and continue. |
| A step fails or stalls | *"Here's the run from this morning."* Open the `reports/backup/*.html` tabs; query `CARD_DB_COLLAB.LAB_REWARDS_BACKUP`. |
| Running long | Skip "List the decisions"; in Act 3 run the worksheet without walking every step. |
| Too many approval cards | Choose **Allow in this chat** on the next one. |
