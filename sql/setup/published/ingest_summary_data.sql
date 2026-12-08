-- ingest_summary_data.sql : the ONLY source of numbers for the ingestion summary.
-- Replace {{ run_id }} and {{ out }} (output folder name) before running.
COPY INTO @CARD_DB_COLLAB.LAB_REWARDS.REPORT_OUT/{{ out }}/ingest_summary.json
FROM (
  WITH f AS (
    SELECT ARRAY_AGG(OBJECT_CONSTRUCT(
             'file_name', file_name, 'target_table', target_table, 'rows_read', rows_read, 'rows_loaded', rows_loaded,
             'rows_rejected', rows_rejected, 'rows_repaired', rows_repaired, 'rows_flagged', rows_flagged,
             'match_rate_pct', match_rate_pct, 'status', status, 'notes', notes,
             'repair_detail', repair_detail, 'flag_detail', flag_detail, 'reject_detail', reject_detail))
           WITHIN GROUP (ORDER BY loaded_at) AS files,
           SUM(rows_read) AS rows_read, SUM(rows_loaded) AS rows_loaded, SUM(rows_rejected) AS rows_rejected,
           SUM(rows_repaired) AS rows_repaired, SUM(rows_flagged) AS rows_flagged, COUNT(*) AS file_count
    FROM CARD_DB_COLLAB.LAB_REWARDS.INGEST_LOG WHERE run_id = '{{ run_id }}'
  ), s AS (
    SELECT ARRAY_AGG(OBJECT_CONSTRUCT('file_name', file_name, 'source_row', source_row, 'reason', reject_reason, 'raw', raw_record))
             WITHIN GROUP (ORDER BY file_name, reject_reason, source_row) AS samples
    FROM (SELECT * FROM CARD_DB_COLLAB.LAB_REWARDS.INGEST_REJECTS
          WHERE run_id = '{{ run_id }}'
          QUALIFY ROW_NUMBER() OVER (PARTITION BY file_name, reject_reason ORDER BY source_row) <= 2)
  )
  SELECT OBJECT_CONSTRUCT('run_id', '{{ run_id }}', 'generated_at', TO_VARCHAR(CURRENT_TIMESTAMP(), 'YYYY-MM-DD HH24:MI TZH:TZM'),
         'file_count', f.file_count, 'rows_read', f.rows_read, 'rows_loaded', f.rows_loaded, 'rows_rejected', f.rows_rejected,
         'rows_repaired', f.rows_repaired, 'rows_flagged', f.rows_flagged, 'files', f.files, 'reject_samples', s.samples)
  FROM f, s
)
FILE_FORMAT = (TYPE = JSON COMPRESSION = NONE)
SINGLE = TRUE OVERWRITE = TRUE;
