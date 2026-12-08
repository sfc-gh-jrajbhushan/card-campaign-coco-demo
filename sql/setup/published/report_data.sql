-- report_data.sql : the ONLY source of numbers for the campaign report.
-- Replace {{ schema }} (LAB_REWARDS or LAB_REWARDS_BACKUP) and {{ out }} (output folder name) before running.
-- Requires: CAMPAIGN_SV, LATE_ARRIVING_TRANSACTIONS (created by the pipeline), REPORT_SNAPSHOTS (create if missing).
-- Writes one JSON object to @CARD_DB_COLLAB.LAB_REWARDS.REPORT_OUT/{{ out }}/report_data.json
COPY INTO @CARD_DB_COLLAB.LAB_REWARDS.REPORT_OUT/{{ out }}/report_data.json
FROM (
  WITH h AS (
    SELECT OBJECT_CONSTRUCT(*) AS o FROM SEMANTIC_VIEW(CARD_DB_COLLAB.{{ schema }}.CAMPAIGN_SV
      METRICS results.eligible_test_accounts, results.eligible_control_accounts, results.ineligible_targets,
              results.enrolled_accounts, results.response_rate, results.engaged_customers, results.engagement_rate,
              results.bonus_cost, results.test_oct_spend_per_account, results.test_nov_spend_per_account,
              results.control_oct_spend_per_account, results.control_nov_spend_per_account,
              results.incremental_spend_per_account, results.spend_lift_pct, results.total_incremental_spend,
              results.spend_return_on_bonus)
  ), c AS (
    SELECT ARRAY_AGG(OBJECT_CONSTRUCT(*)) WITHIN GROUP (ORDER BY response_rate DESC) AS a
    FROM SEMANTIC_VIEW(CARD_DB_COLLAB.{{ schema }}.CAMPAIGN_SV
      DIMENSIONS results.channel
      METRICS results.eligible_test_accounts, results.enrolled_accounts, results.response_rate,
              results.engaged_customers, results.engagement_rate, results.bonus_cost)
    WHERE channel <> 'CONTROL'
  ), r AS (
    SELECT ARRAY_AGG(OBJECT_CONSTRUCT(*)) WITHIN GROUP (ORDER BY fico_tier DESC) AS a
    FROM SEMANTIC_VIEW(CARD_DB_COLLAB.{{ schema }}.CAMPAIGN_SV
      DIMENSIONS results.fico_tier
      METRICS results.responder_new_30dpd_rate, results.control_new_30dpd_rate, results.dpd_ratio_vs_control,
              results.responder_avg_utilization, results.control_avg_utilization)
  ), d AS (
    SELECT OBJECT_AGG(name, comment::VARIANT) AS o
    FROM CARD_DB_COLLAB.INFORMATION_SCHEMA.SEMANTIC_METRICS
    WHERE semantic_view_schema = '{{ schema }}' AND semantic_view_name = 'CAMPAIGN_SV'
  ), ru AS (
    SELECT OBJECT_AGG(rule_id, param_value::VARIANT) AS o FROM CARD_DB_COLLAB.{{ schema }}.REF_OFFER_RULES
  ), ig AS (
    SELECT OBJECT_CONSTRUCT('run_id', MAX(run_id), 'files', COUNT(*), 'rows_read', SUM(rows_read), 'rows_loaded', SUM(rows_loaded),
                            'rows_rejected', SUM(rows_rejected), 'rows_flagged', SUM(rows_flagged)) AS o
    FROM CARD_DB_COLLAB.LAB_REWARDS.INGEST_LOG
    WHERE run_id = (SELECT run_id FROM CARD_DB_COLLAB.LAB_REWARDS.INGEST_LOG
                    WHERE target_table LIKE '{{ schema }}.%' ORDER BY loaded_at DESC LIMIT 1)
  ), daily AS (
    SELECT txn_date, COUNT(*) AS rows_in_prod
    FROM CARD_DB.CARD_CORE_TB.CARD_TRANSACTIONS
    WHERE txn_date BETWEEN '2026-09-24' AND '2026-11-30' GROUP BY 1
  ), win AS (
    SELECT txn_date, rows_in_prod, AVG(rows_in_prod) OVER (ORDER BY txn_date ROWS BETWEEN 7 PRECEDING AND 1 PRECEDING) AS trailing
    FROM daily
  ), runlog AS (
    SELECT data_date, LISTAGG(source_feed || ' ' || status, ', ') AS load_status
    FROM CARD_DB.CARD_CORE_TB.PIPELINE_RUN_LOG WHERE table_name = 'CARD_TRANSACTIONS' AND status <> 'SUCCEEDED' GROUP BY 1
  ), late AS (
    SELECT txn_date, COUNT(*) AS late_rows FROM CARD_DB_COLLAB.{{ schema }}.LATE_ARRIVING_TRANSACTIONS GROUP BY 1
  ), issues AS (
    SELECT ARRAY_AGG(OBJECT_CONSTRUCT('data_date', TO_VARCHAR(w.txn_date, 'YYYY-MM-DD'), 'rows_in_prod', w.rows_in_prod,
             'pct_of_normal', ROUND(100 * w.rows_in_prod / w.trailing, 1), 'load_status', rl.load_status,
             'late_rows_added', COALESCE(l.late_rows, 0), 'combined_rows', w.rows_in_prod + COALESCE(l.late_rows, 0)))
             WITHIN GROUP (ORDER BY w.txn_date) AS a
    FROM win w LEFT JOIN runlog rl ON rl.data_date = w.txn_date LEFT JOIN late l ON l.txn_date = w.txn_date
    WHERE w.txn_date BETWEEN '2026-10-01' AND '2026-11-30' AND (w.rows_in_prod < 0.8 * w.trailing OR rl.load_status IS NOT NULL)
  ), health AS (
    SELECT OBJECT_CONSTRUCT(
      'issue_days', COALESCE((SELECT a FROM issues), ARRAY_CONSTRUCT()),
      'late_files', (SELECT COUNT(DISTINCT source_file) FROM CARD_DB_COLLAB.{{ schema }}.LATE_ARRIVING_TRANSACTIONS),
      'late_rows_loaded', (SELECT COUNT(*) FROM CARD_DB_COLLAB.{{ schema }}.LATE_ARRIVING_TRANSACTIONS),
      'late_rows_used_for_campaign', (SELECT COUNT_IF(from_late_file) FROM CARD_DB_COLLAB.{{ schema }}._CAMPAIGN_TXNS),
      'late_source_feeds', (SELECT ARRAY_AGG(DISTINCT source_feed) FROM CARD_DB_COLLAB.{{ schema }}.LATE_ARRIVING_TRANSACTIONS)) AS o
  ), b AS (
    SELECT metrics AS o FROM CARD_DB_COLLAB.{{ schema }}.REPORT_SNAPSHOTS
    WHERE snapshot_label = 'BEFORE_LATE_FILE' ORDER BY taken_at DESC LIMIT 1
  )
  SELECT OBJECT_CONSTRUCT_KEEP_NULL(
    'semantic_view', 'CARD_DB_COLLAB.{{ schema }}.CAMPAIGN_SV',
    'generated_at', TO_VARCHAR(CURRENT_TIMESTAMP(), 'YYYY-MM-DD HH24:MI TZH:TZM'),
    'headline', h.o, 'channels', c.a, 'risk', r.a, 'definitions', d.o, 'rules', ru.o, 'ingest', ig.o,
    'data_health', health.o, 'before_fix', (SELECT o FROM b))
  FROM h, c, r, d, ru, ig, health
)
FILE_FORMAT = (TYPE = JSON COMPRESSION = NONE)
SINGLE = TRUE OVERWRITE = TRUE;
