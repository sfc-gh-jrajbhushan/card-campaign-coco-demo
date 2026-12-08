#!/usr/bin/env python3
"""Render the Holiday campaign readout from report_data.json + commentary.json.

Numbers come only from report_data.json (produced in Snowflake by @PUBLISHED_SQL/report_data.sql).
The model writes commentary.json; this script rejects commentary that cites a number
not present in the data, so the report cannot contain invented figures.

Usage:
  python3 render_campaign_report.py --data report_data.json --commentary commentary.json --out campaign_report.html
Exit code 1 = validation failed (message explains what to fix).
"""
import argparse
import html
import json
import re
import sys
from pathlib import Path

TEMPLATE = Path(__file__).resolve().parent.parent / "assets" / "campaign_report_template.html"
COMMENTARY_KEYS = ["headline", "data_check", "spend", "channel", "risk", "recommendation"]
MAX_CHARS = 420
DEFINITION_ORDER = [
    ("SPEND_LIFT_PCT", "Spend lift %"),
    ("INCREMENTAL_SPEND_PER_ACCOUNT", "Incremental spend per account"),
    ("TOTAL_INCREMENTAL_SPEND", "Total incremental spend"),
    ("SPEND_RETURN_ON_BONUS", "Return on bonus"),
    ("RESPONSE_RATE", "Response rate"),
    ("ENGAGED_CUSTOMERS", "Engaged customers"),
    ("ENGAGEMENT_RATE", "Engagement rate"),
    ("BONUS_COST", "Bonus cost"),
    ("DPD_RATIO_VS_CONTROL", "Risk ratio vs control"),
    ("RESPONDER_NEW_30DPD_RATE", "Responder new 30+ DPD rate"),
    ("INELIGIBLE_TARGETS", "Ineligible targets"),
]
MONTHS = r"(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\.?"


def pct(frac, d=1):
    return f"{frac * 100:.{d}f}%"


def money(v):
    return f"${v:,.0f}"


def num(v):
    return f"{v:,.0f}"


def times(v):
    return f"{v:.1f}x"


BEFORE_AFTER = [
    ("ENGAGED_CUSTOMERS", "Customers who earned the bonus", num),
    ("TOTAL_INCREMENTAL_SPEND", "Total incremental spend", money),
    ("SPEND_LIFT_PCT", "Spend lift", lambda v: f"{v:.1f}%"),
    ("SPEND_RETURN_ON_BONUS", "Return on bonus", times),
]


def data_check(data):
    """Build the data check section: issue days, late file used, before vs after."""
    health = data.get("data_health") or {}
    days = health.get("issue_days") or []
    before, after = data.get("before_fix"), data["headline"]
    late_used = health.get("late_rows_used_for_campaign") or 0
    if not days:
        return "healthy", "HEALTHY", "", "<div class='dcnote'>Every day in the campaign window is within normal volume and fully loaded.</div>"
    fixed = bool(before) and late_used > 0
    rows = "".join(
        f"<tr><td>{html.escape(d['data_date'])}</td><td class='num'>{num(d['rows_in_prod'])}</td>"
        f"<td class='num low'>{d['pct_of_normal']:.1f}%</td><td>{html.escape(d.get('load_status') or 'volume below normal')}</td>"
        f"<td class='num'>{num(d['late_rows_added'])}</td><td class='num'>{num(d['combined_rows'])}</td></tr>"
        for d in days)
    body = ("<div class='tablewrap'><table><thead><tr><th>Date</th><th class='num'>Rows in production</th>"
            "<th class='num'>% of normal</th><th>Nightly load</th><th class='num'>Late rows added</th>"
            f"<th class='num'>Combined</th></tr></thead><tbody>{rows}</tbody></table></div>")
    if fixed:
        tiles = []
        for key, label, fmt in BEFORE_AFTER:
            b, a = before.get(key), after.get(key)
            if b is None or a is None:
                continue
            diff = a - b
            delta = (f"+{num(diff)}" if fmt is num else f"+{money(diff)}" if fmt is money else
                     f"+{diff:.1f} pts" if key == "SPEND_LIFT_PCT" else f"+{diff:.1f}x")
            if diff < 0:
                delta = delta.replace("+", "-").replace("--", "-")
            tiles.append(f"<div>{label}<div class='from'>{fmt(b)}</div><div class='to'>{fmt(a)}</div>"
                         f"<div class='delta'>{delta}</div></div>")
        body = f"<div class='ba'>{''.join(tiles)}</div>" + body
        feeds = ", ".join(health.get("late_source_feeds") or [])
        body += (f"<div class='dcnote'>Fix: {num(health.get('late_files'))} late {html.escape(feeds)} files "
                 f"({num(health.get('late_rows_loaded'))} rows) loaded into the lab table LATE_ARRIVING_TRANSACTIONS; "
                 f"{num(late_used)} of them belong to campaign accounts. Production was not modified. "
                 "Follows docs/pipeline_flow.md section 5; drop the table once data engineering backfills.</div>")
        return "", "FIXED", "fixed", body
    body += "<div class='dcnote'>Numbers above are understated for these days until the late data is loaded.</div>"
    return "issue", "ISSUE FOUND", "issue", body


def fail(msg):
    print(f"VALIDATION FAILED: {msg}", file=sys.stderr)
    sys.exit(1)


def allowed_numbers(data, display_values):
    """Every number the commentary may cite: displayed values, raw values at common roundings, rules, years."""
    allowed = set()

    def add(x):
        for d in (0, 1, 2):
            allowed.add(round(float(x), d))

    def walk(o):
        if isinstance(o, dict):
            for v in o.values():
                walk(v)
        elif isinstance(o, list):
            for v in o:
                walk(v)
        elif isinstance(o, (int, float)) and not isinstance(o, bool):
            add(o)
            if abs(o) <= 1:              # fractions are displayed as percentages
                add(o * 100)
        elif isinstance(o, str):
            for m in re.findall(r"\d+(?:\.\d+)?", o):
                add(m)

    walk({k: v for k, v in data.items() if k != "definitions"})
    for v in display_values:
        for m in re.findall(r"\d[\d,]*(?:\.\d+)?", v):
            add(m.replace(",", ""))
    allowed.update({2026.0, 100.0})
    return allowed


def check_commentary(commentary, allowed):
    unverified, checked = [], 0
    for key in COMMENTARY_KEYS:
        text = commentary.get(key, "")
        if not text.strip():
            fail(f"commentary.{key} is empty")
        if len(text) > MAX_CHARS:
            fail(f"commentary.{key} is {len(text)} characters; limit is {MAX_CHARS}")
        for m in re.finditer(r"\d[\d,]*(?:\.\d+)?", text):
            before = text[max(0, m.start() - 6):m.start()]
            if re.search(MONTHS + r"\s$", before):       # day of month, e.g. "Nov 30"
                continue
            checked += 1
            value = float(m.group().replace(",", ""))
            if not any(abs(value - a) < 0.051 for a in allowed):
                unverified.append(f"{key}: '{m.group()}'")
    if unverified:
        fail("commentary cites numbers that are not in report_data.json -> " + "; ".join(unverified)
             + ". Rewrite the commentary using only figures from the data.")
    return checked


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True)
    ap.add_argument("--commentary", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    data = json.loads(Path(args.data).read_text())
    commentary = json.loads(Path(args.commentary).read_text())
    h, rules, ing = data["headline"], data["rules"], data["ingest"]
    threshold = float(rules["R1"])

    risk_rows, breach_tiers = [], []
    for r in data["risk"]:
        breach = r["DPD_RATIO_VS_CONTROL"] is not None and r["DPD_RATIO_VS_CONTROL"] > threshold
        if breach:
            breach_tiers.append(r["FICO_TIER"])
        badge = '<span class="badge breach">BREACH</span>' if breach else '<span class="badge ok">OK</span>'
        risk_rows.append(
            f"<tr><td>{html.escape(r['FICO_TIER'])}</td><td class='num'>{pct(r['RESPONDER_NEW_30DPD_RATE'])}</td>"
            f"<td class='num'>{pct(r['CONTROL_NEW_30DPD_RATE'])}</td><td class='num'>{times(r['DPD_RATIO_VS_CONTROL'])}</td>"
            f"<td class='num'>{r['RESPONDER_AVG_UTILIZATION']:.0f}% / {r['CONTROL_AVG_UTILIZATION']:.0f}%</td><td>{badge}</td></tr>")

    max_rr = max(c["RESPONSE_RATE"] for c in data["channels"])
    channel_rows = [
        f"<tr><td>{html.escape(c['CHANNEL'])}</td><td class='num'>{num(c['ELIGIBLE_TEST_ACCOUNTS'])}</td>"
        f"<td class='num'>{num(c['ENROLLED_ACCOUNTS'])}</td>"
        f"<td><span class='bar' style='width:{int(110 * c['RESPONSE_RATE'] / max_rr)}px'></span> {pct(c['RESPONSE_RATE'])}</td>"
        f"<td class='num'>{num(c['ENGAGED_CUSTOMERS'])}</td><td class='num'>{money(c['BONUS_COST'])}</td></tr>"
        for c in data["channels"]]

    spend = [("Test - October", h["TEST_OCT_SPEND_PER_ACCOUNT"], "test"),
             ("Test - November", h["TEST_NOV_SPEND_PER_ACCOUNT"], "test"),
             ("Control - October", h["CONTROL_OCT_SPEND_PER_ACCOUNT"], "control"),
             ("Control - November", h["CONTROL_NOV_SPEND_PER_ACCOUNT"], "control")]
    top = max(v for _, v, _ in spend)
    spend_bars = "\n    ".join(
        f"<div>{label}</div><div class='track'><div class='fill {cls}' style='width:{100 * v / top:.1f}%'></div></div>"
        f"<div class='num' style='text-align:right'>{money(v)}</div>" for label, v, cls in spend)

    defs = data["definitions"]
    definition_rows = "".join(
        f"<tr><td>{label}</td><td>{html.escape(defs[key])}</td></tr>" for key, label in DEFINITION_ORDER if key in defs)

    dc_class, dc_text, dc_badge, dc_body = data_check(data)

    values = {
        "DC_CLASS": dc_class,
        "DC_BADGE_TEXT": dc_text,
        "DC_BADGE_CLASS": dc_badge or dc_class or "healthy",
        "DC_BODY": dc_body,
        "TITLE": "Holiday Spend Bonus 2026 - Campaign Readout",
        "SUBTITLE": "Campaign period Nov 1-30, 2026 vs October pre-period  |  Eligible accounts only  |  Card Marketing Analytics",
        "GENERATED_AT": html.escape(data["generated_at"]),
        "KPI_SPEND_LIFT": f"{h['SPEND_LIFT_PCT']:.1f}%",
        "KPI_TOTAL_INCREMENTAL": money(h["TOTAL_INCREMENTAL_SPEND"]),
        "KPI_INCREMENTAL_PER_ACCOUNT": money(h["INCREMENTAL_SPEND_PER_ACCOUNT"]),
        "KPI_RETURN_ON_BONUS": times(h["SPEND_RETURN_ON_BONUS"]),
        "KPI_RISK_CLASS": "alert" if breach_tiers else "",
        "KPI_RISK_STATUS": "BREACH" if breach_tiers else "OK",
        "KPI_RISK_NOTE": html.escape(", ".join(breach_tiers)) if breach_tiers else "no tier above threshold",
        "KPI_RESPONSE_RATE": pct(h["RESPONSE_RATE"]),
        "KPI_ENROLLED": num(h["ENROLLED_ACCOUNTS"]),
        "KPI_ELIGIBLE_TEST": num(h["ELIGIBLE_TEST_ACCOUNTS"]),
        "KPI_ENGAGED": num(h["ENGAGED_CUSTOMERS"]),
        "KPI_ENGAGEMENT_RATE": pct(h["ENGAGEMENT_RATE"], 0),
        "KPI_BONUS_COST": money(h["BONUS_COST"]),
        "KPI_INELIGIBLE": num(h["INELIGIBLE_TARGETS"]),
        "SPEND_BARS": spend_bars,
        "CHANNEL_ROWS": "".join(channel_rows),
        "RISK_ROWS": "".join(risk_rows),
        "RISK_BADGE_CLASS": "breach" if breach_tiers else "ok",
        "RISK_BADGE_TEXT": "BREACH" if breach_tiers else "WITHIN GUARDRAIL",
        "RISK_THRESHOLD": f"{threshold:g}x",
        "DQ_FILES": num(ing["files"]),
        "DQ_ROWS_LOADED": num(ing["rows_loaded"]),
        "DQ_ROWS_REJECTED": num(ing["rows_rejected"]),
        "DQ_ROWS_FLAGGED": num(ing["rows_flagged"]),
        "SEMANTIC_VIEW": html.escape(data["semantic_view"]),
        "DEFINITION_ROWS": definition_rows,
    }

    allowed = allowed_numbers(data, list(values.values()))
    checked = check_commentary(commentary, allowed)
    for key in COMMENTARY_KEYS:
        values[f"COMMENTARY_{key.upper()}"] = html.escape(commentary[key])
    values["FOOTER"] = (f"All figures computed in Snowflake from {html.escape(data['semantic_view'])} "
                        f"(ingest run {html.escape(str(ing['run_id']))}). Commentary validated: {checked} cited numbers matched "
                        f"the report data. Template campaign_report_template.html v2.0. Synthetic demo data.")

    out = TEMPLATE.read_text()
    for k, v in values.items():
        out = out.replace("{{" + k + "}}", str(v))
    leftover = re.findall(r"\{\{[A-Z_]+\}\}", out)
    if leftover:
        fail(f"unfilled placeholders: {sorted(set(leftover))}")
    Path(args.out).write_text(out)
    print(f"OK: wrote {args.out} | {checked} commentary numbers verified | risk breach: {', '.join(breach_tiers) or 'none'}")


if __name__ == "__main__":
    main()
