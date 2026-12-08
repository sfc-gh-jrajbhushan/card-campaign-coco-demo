-- =====================================================================
-- CAMPAIGN_SV : governed definitions for Holiday Spend Bonus 2026
-- Every metric below is the formula from Holiday_Offer_Terms.pdf (sections 5-6).
-- All metrics apply the PDF rule "eligible accounts only" inside the formula,
-- so no report or question can forget it.
-- Replace LAB_REWARDS with the target schema if needed.
-- =====================================================================
CREATE OR REPLACE SEMANTIC VIEW CARD_DB_COLLAB.{{ schema }}.CAMPAIGN_SV
  TABLES (
    results AS CARD_DB_COLLAB.{{ schema }}.CAMPAIGN_ACCOUNT_RESULTS
      PRIMARY KEY (account_id)
      WITH SYNONYMS = ('campaign accounts', 'holiday campaign')
      COMMENT = 'One row per targeted account in the Holiday Spend Bonus 2026 campaign',
    offers AS CARD_DB_COLLAB.{{ schema }}.REF_OFFER_CODES
      PRIMARY KEY (offer_code)
      COMMENT = 'Offer codes from Holiday_Offer_Terms.pdf section 2'
  )
  RELATIONSHIPS (
    results_to_offers AS results (offer_code) REFERENCES offers
  )
  FACTS (
    results.oct_qual_spend AS oct_qual_spend COMMENT = 'October 2026 qualifying spend (approved, excluding cash-like MCCs)',
    results.nov_qual_spend AS nov_qual_spend COMMENT = 'November 2026 qualifying spend',
    results.post_enroll_30d_spend AS post_enroll_30d_spend COMMENT = 'Qualifying spend in the 30 days after enrollment',
    results.bonus_amount AS bonus_amount COMMENT = 'Bonus paid: 50 USD if engaged, else 0',
    results.nov_utilization_pct AS nov_utilization_pct COMMENT = 'Nov 30 statement balance / credit limit * 100'
  )
  DIMENSIONS (
    results.account_id AS account_id COMMENT = '10-digit account id',
    results.offer_code AS offer_code COMMENT = 'HOL26_A, HOL26_B, HOL26_C, HOL26_CTRL',
    results.channel AS channel WITH SYNONYMS = ('offer channel', 'marketing channel') COMMENT = 'EMAIL, APP, MAIL, CONTROL',
    results.test_group AS test_group WITH SYNONYMS = ('group', 'test vs control') COMMENT = 'TEST or CONTROL (holdout)',
    results.is_eligible AS is_eligible COMMENT = 'Meets PDF eligibility rules E1-E3 at launch',
    results.ineligible_reason AS ineligible_reason COMMENT = 'E1_NOT_ACTIVE, E2_OPEN_LT_6_MONTHS, E3_30_DPD_AT_LAUNCH',
    results.fico_tier AS fico_tier WITH SYNONYMS = ('credit tier', 'risk tier') COMMENT = 'LOW FICO (<660) or HIGHER FICO (660+) - PDF section 6',
    results.fico_band AS fico_band COMMENT = '<600, 600-659, 660-719, 720-779, 780+',
    results.product_code AS product_code COMMENT = 'Card product code',
    results.responded AS responded WITH SYNONYMS = ('enrolled', 'responder') COMMENT = 'Account enrolled in the offer',
    results.response_date AS response_date COMMENT = 'Enrollment date',
    results.response_method AS response_method COMMENT = 'APP, WEB, PHONE',
    results.is_engaged AS is_engaged COMMENT = 'Enrolled and spent 500+ USD qualifying within 30 days of enrolling',
    results.current_at_launch AS current_at_launch COMMENT = 'Under 30 days past due on the Oct 31 statement',
    results.is_new_30dpd AS is_new_30dpd COMMENT = 'Current at launch and 30+ days past due on the Nov 30 statement',
    offers.channel_name AS channel_name COMMENT = 'Channel as written in the offer terms',
    offers.offer_description AS description COMMENT = 'Offer description from the PDF'
  )
  METRICS (
    results.eligible_test_accounts AS COUNT_IF(is_eligible AND test_group = 'TEST')
      COMMENT = 'Eligible accounts that received an offer',
    results.eligible_control_accounts AS COUNT_IF(is_eligible AND test_group = 'CONTROL')
      COMMENT = 'Eligible holdout accounts',
    results.ineligible_targets AS COUNT_IF(NOT is_eligible)
      COMMENT = 'Targeted accounts that fail eligibility rules E1-E3 (excluded from all other metrics)',
    results.enrolled_accounts AS COUNT_IF(is_eligible AND responded)
      WITH SYNONYMS = ('responders', 'enrollments') COMMENT = 'Eligible test accounts that enrolled',
    results.response_rate AS COUNT_IF(is_eligible AND responded) / NULLIF(COUNT_IF(is_eligible AND test_group = 'TEST'), 0)
      COMMENT = 'PDF 5: enrolled eligible test accounts / eligible test accounts targeted (fraction)',
    results.engaged_customers AS COUNT_IF(is_eligible AND is_engaged)
      COMMENT = 'PDF 5: enrolled accounts with 500+ USD qualifying spend within 30 days of enrolling',
    results.engagement_rate AS COUNT_IF(is_eligible AND is_engaged) / NULLIF(COUNT_IF(is_eligible AND responded), 0)
      COMMENT = 'PDF 5: engaged customers / enrolled accounts (fraction)',
    results.bonus_cost AS SUM(IFF(is_eligible, bonus_amount, 0))
      COMMENT = 'PDF 5: 50 USD x engaged customers',
    results.test_oct_spend_per_account AS AVG(IFF(is_eligible AND test_group = 'TEST', oct_qual_spend, NULL))
      COMMENT = 'Test group October qualifying spend per eligible account',
    results.test_nov_spend_per_account AS AVG(IFF(is_eligible AND test_group = 'TEST', nov_qual_spend, NULL))
      COMMENT = 'Test group November qualifying spend per eligible account',
    results.control_oct_spend_per_account AS AVG(IFF(is_eligible AND test_group = 'CONTROL', oct_qual_spend, NULL))
      COMMENT = 'Control group October qualifying spend per eligible account',
    results.control_nov_spend_per_account AS AVG(IFF(is_eligible AND test_group = 'CONTROL', nov_qual_spend, NULL))
      COMMENT = 'Control group November qualifying spend per eligible account',
    results.incremental_spend_per_account AS
      (AVG(IFF(is_eligible AND test_group = 'TEST', nov_qual_spend, NULL)) - AVG(IFF(is_eligible AND test_group = 'TEST', oct_qual_spend, NULL)))
      - (AVG(IFF(is_eligible AND test_group = 'CONTROL', nov_qual_spend, NULL)) - AVG(IFF(is_eligible AND test_group = 'CONTROL', oct_qual_spend, NULL)))
      WITH SYNONYMS = ('incremental spend', 'lift per account')
      COMMENT = 'PDF 5: (Test Nov - Test Oct) - (Control Nov - Control Oct), qualifying spend per eligible account. Removes seasonal effects that hit both groups.',
    results.spend_lift_pct AS 100 * (
      (AVG(IFF(is_eligible AND test_group = 'TEST', nov_qual_spend, NULL)) - AVG(IFF(is_eligible AND test_group = 'TEST', oct_qual_spend, NULL)))
      - (AVG(IFF(is_eligible AND test_group = 'CONTROL', nov_qual_spend, NULL)) - AVG(IFF(is_eligible AND test_group = 'CONTROL', oct_qual_spend, NULL))))
      / NULLIF(AVG(IFF(is_eligible AND test_group = 'CONTROL', nov_qual_spend, NULL)), 0)
      COMMENT = 'PDF 5: incremental spend per account / control November spend per account, in percent',
    results.total_incremental_spend AS (
      (AVG(IFF(is_eligible AND test_group = 'TEST', nov_qual_spend, NULL)) - AVG(IFF(is_eligible AND test_group = 'TEST', oct_qual_spend, NULL)))
      - (AVG(IFF(is_eligible AND test_group = 'CONTROL', nov_qual_spend, NULL)) - AVG(IFF(is_eligible AND test_group = 'CONTROL', oct_qual_spend, NULL))))
      * COUNT_IF(is_eligible AND test_group = 'TEST')
      COMMENT = 'PDF 5: incremental spend per account x eligible test accounts',
    results.spend_return_on_bonus AS (
      (AVG(IFF(is_eligible AND test_group = 'TEST', nov_qual_spend, NULL)) - AVG(IFF(is_eligible AND test_group = 'TEST', oct_qual_spend, NULL)))
      - (AVG(IFF(is_eligible AND test_group = 'CONTROL', nov_qual_spend, NULL)) - AVG(IFF(is_eligible AND test_group = 'CONTROL', oct_qual_spend, NULL))))
      * COUNT_IF(is_eligible AND test_group = 'TEST') / NULLIF(SUM(IFF(is_eligible, bonus_amount, 0)), 0)
      COMMENT = 'PDF 5: total incremental spend / bonus cost (dollars of spend per bonus dollar)',
    results.responder_new_30dpd_rate AS AVG(IFF(is_eligible AND current_at_launch AND responded, IFF(is_new_30dpd, 1, 0), NULL))
      COMMENT = 'PDF 6: share of enrolled accounts, current at launch, that are 30+ DPD on Nov 30 (fraction)',
    results.control_new_30dpd_rate AS AVG(IFF(is_eligible AND current_at_launch AND test_group = 'CONTROL', IFF(is_new_30dpd, 1, 0), NULL))
      COMMENT = 'PDF 6: same rate for control accounts (fraction)',
    results.dpd_ratio_vs_control AS AVG(IFF(is_eligible AND current_at_launch AND responded, IFF(is_new_30dpd, 1, 0), NULL))
      / NULLIF(AVG(IFF(is_eligible AND current_at_launch AND test_group = 'CONTROL', IFF(is_new_30dpd, 1, 0), NULL)), 0)
      COMMENT = 'PDF 6: responder new 30+ DPD rate / control rate within a FICO tier. Above 1.5 is a guardrail breach.',
    results.responder_avg_utilization AS AVG(IFF(is_eligible AND current_at_launch AND responded, nov_utilization_pct, NULL))
      COMMENT = 'PDF 6: average Nov 30 utilization percent of enrolled accounts',
    results.control_avg_utilization AS AVG(IFF(is_eligible AND current_at_launch AND test_group = 'CONTROL', nov_utilization_pct, NULL))
      COMMENT = 'PDF 6: average Nov 30 utilization percent of control accounts'
  )
  COMMENT = 'Holiday Spend Bonus 2026 campaign measurement. Definitions from Holiday_Offer_Terms.pdf v1.2. Synthetic demo data.'
  AI_SQL_GENERATION 'All metrics already exclude ineligible accounts. For incremental spend, lift, and return on bonus never group by channel or test_group. Evaluate the risk guardrail by grouping dpd_ratio_vs_control by fico_tier; a value above 1.5 is a breach.';
