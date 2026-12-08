#!/usr/bin/env python3
"""Render the ingestion summary from ingest_summary.json (produced in Snowflake by @PUBLISHED_SQL/ingest_summary_data.sql).

Every number comes from LAB_REWARDS.INGEST_LOG / INGEST_REJECTS. This script only formats.

Usage:
  python3 render_ingest_summary.py --data ingest_summary.json --out ingest_summary.html
"""
import argparse
import html
import json
import re
import sys
from pathlib import Path

TEMPLATE = Path(__file__).resolve().parent.parent / "assets" / "ingest_summary_template.html"


def num(v):
    return f"{int(v or 0):,}"


LABELS = {
    "E1_NOT_ACTIVE": "E1: account not active",
    "E2_OPEN_LT_6_MONTHS": "E2: open less than 6 months",
    "E3_30_DPD_AT_LAUNCH": "E3: 30+ days past due at launch",
    "RESPONDER_TARGET_INELIGIBLE": "Responder's account is ineligible",
    "INVALID_CARD_NUMBER_INVALID_LUHN": "Invalid card number (Luhn check)",
    "INVALID_CARD_NUMBER_INVALID_FORMAT": "Invalid card number (format)",
    "INVALID_CARD_NUMBER_MISSING": "Missing card number",
    "DUPLICATE_ROW": "Duplicate row",
    "DUPLICATE_RESPONSE": "Duplicate response",
    "UNPARSEABLE_DATE": "Unusable date",
    "NOT_IN_TARGET_LIST": "Account not in target list",
    "dates_read_as_dd_mm": "Dates read as DD/MM (call center)",
    "account_ids_zero_padded": "Account ids: leading zeros restored",
}


def label(key):
    return LABELS.get(key, key.replace("_", " ").capitalize())


def detail_list(detail, css, title):
    items = sorted((detail or {}).items(), key=lambda kv: -kv[1])
    if not items:
        return f"<div class='col {css}'><h3>{title}</h3><div class='none'>None</div></div>"
    top = max(v for _, v in items) or 1
    rows = "".join(
        f"<div class='item'><span>{html.escape(label(k))}</span><span class='n'>{num(v)}</span>"
        f"<div class='track'><div class='fill' style='width:{100 * v / top:.0f}%'></div></div></div>"
        for k, v in items)
    return f"<div class='col {css}'><h3>{title}</h3>{rows}</div>"


def file_section(f):
    status = html.escape(f["status"])
    return f"""
<section>
  <h2>{html.escape(f['file_name'])} <span class="badge {status}">{status}</span></h2>
  <div class="meta">Loaded to {html.escape(f['target_table'])}  |  Match to production accounts: {f['match_rate_pct']}%</div>
  <div class="flow">
    <div><b>{num(f['rows_read'])}</b>read</div>
    <div><b>{num(f['rows_loaded'])}</b>loaded</div>
    <div><b>{num(f['rows_repaired'])}</b>repaired</div>
    <div><b>{num(f['rows_flagged'])}</b>flagged</div>
    <div><b>{num(f['rows_rejected'])}</b>rejected</div>
  </div>
  <div class="decisions"><b>Decisions made:</b> {html.escape(f.get('notes') or '')}</div>
  <div class="cols">
    {detail_list(f.get('repair_detail'), 'rep', 'Repaired by standard rules')}
    {detail_list(f.get('flag_detail'), 'flag', 'Flagged by business rules')}
    {detail_list(f.get('reject_detail'), 'rej', 'Rejected')}
  </div>
</section>"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    d = json.loads(Path(args.data).read_text())

    reject_rows = "".join(
        f"<tr><td>{html.escape(s['file_name'])}</td><td>{s['source_row']}</td><td>{html.escape(label(s['reason']))}</td>"
        f"<td><code>{html.escape(json.dumps(s['raw']))}</code></td></tr>"
        for s in d.get("reject_samples") or [])

    values = {
        "RUN_ID": html.escape(d["run_id"]),
        "GENERATED_AT": html.escape(d["generated_at"]),
        "FILE_COUNT": num(d["file_count"]),
        "ROWS_READ": num(d["rows_read"]),
        "ROWS_LOADED": num(d["rows_loaded"]),
        "ROWS_REPAIRED": num(d["rows_repaired"]),
        "ROWS_FLAGGED": num(d["rows_flagged"]),
        "ROWS_REJECTED": num(d["rows_rejected"]),
        "FILE_SECTIONS": "".join(file_section(f) for f in d["files"]),
        "REJECT_ROWS": reject_rows or "<tr><td colspan='4' class='none'>No rejected rows</td></tr>",
        "FOOTER": "All counts read from CARD_DB_COLLAB.LAB_REWARDS.INGEST_LOG and INGEST_REJECTS. "
                  "Template ingest_summary_template.html v2.0. Synthetic demo data.",
    }
    out = TEMPLATE.read_text()
    for k, v in values.items():
        out = out.replace("{{" + k + "}}", str(v))
    leftover = re.findall(r"\{\{[A-Z_]+\}\}", out)
    if leftover:
        print(f"VALIDATION FAILED: unfilled placeholders {sorted(set(leftover))}", file=sys.stderr)
        sys.exit(1)
    Path(args.out).write_text(out)
    print(f"OK: wrote {args.out} | {d['file_count']} files, {d['rows_loaded']} loaded, {d['rows_rejected']} rejected")


if __name__ == "__main__":
    main()
