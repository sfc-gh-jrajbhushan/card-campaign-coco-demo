# Standards -> rule function map

The business standards live in `<PROJECT_ROOT>/standards/card_data_standards.md` (owned by governance, readable by anyone).
This file maps each standard to the published function in `CARD_DB_COLLAB.LAB_REWARDS` that enforces it.
Every load must use these functions. Never re-implement them in ad-hoc SQL.

| Standard (card_data_standards.md) | Function |
|---|---|
| Account number: 10 digits, keep leading zeros | `STD_ACCOUNT_ID` |
| Card number: never stored in full, last 4 only, Luhn check | `PAN_STATUS`, `MASK_PAN`, `PAN_LAST4` |
| Dates: YYYY-MM-DD | `STD_DATE` |
| Day/month order decided per file from evidence | `SLASH_DATE_EVIDENCE` then `STD_DATE(s, 'MDY'/'DMY')` |
| Campaign channel | `STD_CHANNEL` |
| Test group | `STD_GROUP` |
| Yes / No fields | `STD_FLAG` |
| Response method | `STD_RESPONSE_METHOD` |
| Currency amounts | `STD_AMOUNT` |
| Offer codes exist in the offer terms | join to `REF_OFFER_CODES` (built from the PDF) |

If a standard in the business doc has no function here, **stop and tell the user** rather than writing new logic.

## Outcomes: repair vs flag vs reject

| Outcome | Meaning | Where it goes |
|---|---|---|
| **Repaired** | A standard rule changed the value (date format, zero-padding, masking, code spelling). | Loaded row; counted in `INGEST_LOG.REPAIR_DETAIL` |
| **Flagged** | Value is valid but fails a **business rule** (e.g. offer eligibility). | Loaded with a flag column; counted in `FLAG_DETAIL` |
| **Rejected** | Fails a **data-quality** rule and cannot be trusted. | `INGEST_REJECTS` with reason (card numbers masked); counted in `REJECT_DETAIL` |

Never silently drop or guess. If a value cannot be standardized with evidence, reject it or ask.

## Rule functions

| Function | Use for | Notes |
|---|---|---|
| `STD_ACCOUNT_ID(s)` | Account numbers | 10 digits, restores leading zeros lost by Excel |
| `PAN_STATUS(s)` | Card numbers - classify | VALID, ALREADY_MASKED, INVALID_LUHN, INVALID_FORMAT, MISSING |
| `MASK_PAN(s)` / `PAN_LAST4(s)` | Card numbers - store | Only masked value and last 4 are ever stored |
| `SLASH_DATE_EVIDENCE(s)` | NN/NN/YYYY dates | DMY_PROOF, MDY_PROOF, AMBIGUOUS, NOT_SLASH - aggregate per file |
| `STD_DATE(s, 'MDY'\|'DMY')` | All dates | ISO, slash, `Mon D, YYYY`, `DD-Mon-YY`, `YYYYMMDD`, Excel serials |
| `STD_CHANNEL(s)` | Campaign channel | EMAIL, APP, MAIL, CONTROL |
| `STD_GROUP(s)` | Test group | TEST, CONTROL |
| `STD_FLAG(s)` | Yes/no columns | Y/N, yes/no, TRUE/FALSE, 1/0 |
| `STD_RESPONSE_METHOD(s)` | Response method | APP, WEB, PHONE |
| `STD_AMOUNT(s)` | Currency | `$1,234.50`, `(50.00)` = negative |

## Date convention decision (per file, never per row)

Run `SLASH_DATE_EVIDENCE` over the file's date column(s):
- Only `MDY_PROOF` (+ AMBIGUOUS) -> use `'MDY'`.
- Only `DMY_PROOF` (+ AMBIGUOUS) -> use `'DMY'`; ambiguous rows follow the file convention.
- Both proofs present, or no slash dates with proof and many AMBIGUOUS -> **stop and ask the user**.
- Different columns or sources can have different conventions; decide per column if needed.

## Card number handling (PCI)

- Never `SELECT` raw card values into the conversation. Profile with `PAN_STATUS` counts only.
- Never create a table that holds full card numbers. Read the stage directly and write only `MASK_PAN` / `PAN_LAST4`.
- In `INGEST_REJECTS.RAW_RECORD`, replace the card value with `MASK_PAN(card)` or `'INVALID-XXXX-' || last 4 digits`.
- If the account exists in production, compare `PAN_LAST4` to `CARD_DB.CARD_CORE_TB.CARD_ACCOUNTS.CARD_LAST4` and report the match rate.

## Account checks

- Compute the match rate to `CARD_DB.CARD_CORE_TB.CARD_ACCOUNTS` **as delivered** and **after `STD_ACCOUNT_ID`**. Report both when they differ.
- A match rate under 95% after standardization -> status `NEEDS_REVIEW` and tell the user before continuing.

## Standard reject reasons

`DUPLICATE_ROW`, `DUPLICATE_RESPONSE`, `INVALID_ACCOUNT_ID`, `INVALID_CARD_NUMBER_<status>`, `UNPARSEABLE_DATE`,
`UNKNOWN_OFFER_CODE`, `CHANNEL_OFFER_MISMATCH`, `GROUP_OFFER_MISMATCH`, `ACCOUNT_NOT_IN_PROD`, `NOT_IN_TARGET_LIST`,
`CONTROL_CANNOT_RESPOND`, `OFFER_CODE_MISMATCH`, `OUTSIDE_ENROLLMENT_WINDOW`.

## INGEST_LOG status

`OK` (nothing changed), `REPAIRED` (values standardized), `NEEDS_REVIEW` (low match rate or open question), `FAILED`.
All counts in `INGEST_LOG` must be computed by SQL from the loaded tables, never typed in.
