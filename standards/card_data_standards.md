# Card data standards for analyst files

**Owner:** Card Data Governance (synthetic demo document) · **Applies to:** any file loaded into a `CARD_DB_COLLAB.LAB_*` schema

Analysts receive files from marketing, vendors and call centers. Before a file can be joined to `CARD_DB` production data,
every field must meet these standards. If a value can't be brought to standard **with evidence**, the row is rejected
with a reason. Nothing is silently dropped or guessed.

## Field standards

| Field | Standard | Common problems we see |
|---|---|---|
| **Account number** | Exactly **10 digits**, keep leading zeros (e.g. `0000123456`) | Excel strips leading zeros (`123456`); spaces or dashes |
| **Card number** | **Never stored in full.** Keep only the last 4 digits, displayed as `XXXX-XXXX-XXXX-1234`. Must pass the Luhn check digit test or the row is rejected | Dashes, spaces, already-masked values, typos |
| **Dates** | `YYYY-MM-DD` | `10/24/2026`, `24-Oct-26`, `Oct 24, 2026`, Excel serial numbers like `46319` |
| **Day/month order** | Decide **per file** from evidence: a value like `15/11/2026` proves day-first. Ambiguous values (`03/11/2026`) follow the file's proven order. No evidence = ask | Vendors and call centers export day-first; US systems month-first |
| **Campaign channel** | One of `EMAIL`, `APP`, `MAIL`, `CONTROL` | `e-mail`, `App Push`, `DM`, `holdout` |
| **Test group** | `TEST` or `CONTROL` | `T`, `C`, `Holdout` |
| **Yes / No fields** | `TRUE` / `FALSE` | `Y`, `yes`, `1`, `No` |
| **Response method** | `APP`, `WEB`, `PHONE` | `Mobile`, `Online`, `call center` |
| **Currency amounts** | Number with 2 decimals; `(50.00)` means negative | `$1,234.50`, `1234.5` |
| **Offer codes** | Must exist in the offer terms document for the campaign | Typos, codes from a different campaign |

## Every load must also

1. **Check accounts against production:** report what share of account numbers match `CARD_DB.CARD_CORE_TB.CARD_ACCOUNTS`,
   both as delivered and after standardizing. Under 95% after standardizing = stop and review.
2. **Remove duplicates:** exact duplicate rows, or more than one response per account (keep the earliest valid one).
3. **Apply the campaign's business rules** (e.g. eligibility) from the offer terms document. Rows that fail are kept but **flagged**.
4. **Log the load:** rows read, loaded, repaired, flagged, rejected, and the decisions made.

## Three outcomes for a row

| Outcome | Meaning |
|---|---|
| **Repaired** | A standard fixed the value (date format, leading zeros, masking, code spelling) |
| **Flagged** | Valid data that fails a business rule (e.g. account was not eligible for the offer) |
| **Rejected** | Can't be trusted (bad card number, unusable date, duplicate, not on the target list) and is kept aside with the reason |
