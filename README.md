# Card Campaign Demo - "Did the holiday campaign work?"

A 30-minute Cortex Code demo for a card rewards analyst. Two one-line prompts take two messy marketing files
from landing to a governed campaign readout. Along the way, Cortex Code follows the team's data standards,
the offer rules in a PDF and data engineering's pipeline runbook. It asks before every write.

> All data is synthetic. Card numbers are from a test range. Production (`CARD_DB.CARD_CORE_TB`) is read only.

## The story

| Act | What the audience sees | File / prompt |
|---|---|---|
| 1. What I have | ~59M authorizations and 1M accounts in production, loaded nightly by data engineering | `sql/01_check_production.sql` |
| 2a. The manual way | 5 date formats, 20 channel spellings, 0 of 1,209 responses match production, full card numbers in a text column | `sql/02_manual_ingest.sql` |
| 2b. The skill way | Dates fixed per file, cards masked, leading zeros restored (0% -> 100% match), PDF rules applied, then a stop for plan approval | `$card-file-ingest load the two files in the landing stage using our card data standards and the rules in landing/Holiday_Offer_Terms.pdf` |
| 3. The pipeline | Campaign files joined to production; reconciliation checks tie out | `sql/03_campaign_pipeline.sql` |
| 4. The answer | A health check finds Black Friday to Cyber Monday under-loaded, traces it to late processor files, fixes it in the lab (with approval), then renders the report | `$card-report build the campaign readout` |

Headline from the backup run: **10.7% spend lift, $470,930 incremental for $45,800 of bonuses**. The low-FICO
risk guardrail is **breached** (2.1x control delinquency). Without the data fix, the report would have
undercounted the bonus earners by 31 and the incremental spend by about $35K.

## How it flows

```mermaid
flowchart LR
    subgraph IN["Inputs"]
        CSV["landing/*.csv<br/>targets + responses"]
        PDF["Holiday_Offer_Terms.pdf<br/>offer rules"]
        STD["standards/<br/>card_data_standards.md"]
    end

    subgraph SKILL1["$card-file-ingest"]
        P["Profile files<br/>dates, IDs, cards, codes"]
        A1{{"Plan approval"}}
        L["Load via published<br/>rule functions"]
    end

    subgraph LAB["CARD_DB_COLLAB.LAB_REWARDS"]
        T["Clean tables<br/>+ INGEST_LOG"]
        PIPE["03_campaign_pipeline.sql"]
        SV["CAMPAIGN_SV<br/>semantic view"]
    end

    PROD[("CARD_DB.CARD_CORE_TB<br/>production - read only")]

    subgraph SKILL2["$card-report"]
        H["Data health check"]
        A2{{"Approval to load<br/>late files"}}
        F["Load late files into lab<br/>rerun pipeline"]
        R["report_data.json<br/>+ commentary"]
        HTML["campaign_report.html"]
    end

    CSV --> P
    PDF --> P
    STD --> P
    P --> A1 --> L --> T --> PIPE
    PROD --> PIPE
    PIPE --> SV
    PROD --> H
    H -- "gap found" --> A2 --> F --> PIPE
    H -- "complete" --> R
    SV --> R --> HTML
```

## Why the numbers can be trusted

- **Rules are code, not prompts.** The standards doc is readable; enforcement is published SQL functions in `LAB_REWARDS`. The agent picks which rule applies, and the functions do the transforming.
- **Human in the loop.** Both skills stop for approval before writing: once for the ingest plan, once before loading late data.
- **No hand-typed numbers.** Report figures flow query -> JSON -> fixed HTML template. The renderer rejects any commentary number that isn't in the data.
- **Production is never touched.** Fixes go into the lab schema, de-duplicated on `TXN_ID`, as `docs/pipeline_flow.md` prescribes.
- **Rerun, don't regenerate.** Worksheets are published once and run with `EXECUTE IMMEDIATE FROM ... USING (schema => ...)`.

## Repo layout

```
DEMO_RUNBOOK.md              Presenter script, timings, expected numbers, fallback
TALK_TRACK.md                What to say, click and point at in each act; Q&A and recovery
standards/                   Card data standards (shown in Act 2b)
landing/                     The two messy CSVs + offer terms PDF
docs/pipeline_flow.md        Data engineering runbook (source of the Act 4 fix)
sql/                         Worksheets shown on screen (01, 02, 03, 99)
sql/setup/                   Rule functions + parameterized copies published to @PUBLISHED_SQL
.cortex/skills/              card-file-ingest and card-report project skills
reports/backup/              Finished run, used as the fallback
reports/live/                Output of the live run (git-ignored)
```

## Running it

1. Open this folder in Cortex Code (IDE or CLI) so the skills in `.cortex/skills/` load. Running from Snowsight hasn't been verified.
2. Reset: `EXECUTE IMMEDIATE FROM @CARD_DB_COLLAB.LAB_REWARDS.PUBLISHED_SQL/99_reset_demo.sql;` then `rm -f reports/live/*`.
3. Follow `DEMO_RUNBOOK.md` act by act, with `TALK_TRACK.md` open for the script.
4. If anything goes wrong, open `reports/backup/*.html` and query `CARD_DB_COLLAB.LAB_REWARDS_BACKUP`.

**Requires:** a Snowflake account with `CARD_DB`, `CARD_DB_COLLAB` and warehouse `CARD_DEMO_WH` (Small) set up, plus Python 3 for the local renderers.
