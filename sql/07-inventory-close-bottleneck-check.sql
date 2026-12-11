/* =============================================================================
  PerfXit - Inventory close bottleneck check
  Target   : D365 F&O (AxDB) and AX 2012 (inventory tables)
  Purpose  : Gauge how heavy the inventory close / recalculation workload is (open transactions, settlements, planning log) and whether it is currently blocked or running.
  Safety   : READ-ONLY. SELECT / DMV queries only. Test in non-production first.
  Notes    : Inventory close time is driven by the number of open transactions and settlements, the
             size of the inventory tables and blocking from other batch jobs. Table sizes are read from
             metadata. Column names (VALUEOPEN, TRANSDATE, CANCELLED, ...) are those of the standard
             tables; verify in your version and add DATAAREAID/PARTITION filters if you need per company.
  More     : https://www.perfxit.com/guides/  |  https://www.perfxit.nl/
  License  : MIT (c) 2026 PerfXit / Alexander Weurding
============================================================================= */

-- ---------------------------------------------------------------------------
-- 1) Size of the inventory tables that drive inventory close
-- ---------------------------------------------------------------------------
SELECT  t.name                                                       AS table_name,
        SUM(CASE WHEN ps.index_id IN (0, 1) THEN ps.row_count ELSE 0 END) AS row_count,
        SUM(ps.reserved_page_count) * 8 / 1024                       AS reserved_mb
FROM    sys.dm_db_partition_stats AS ps
JOIN    sys.tables AS t ON t.object_id = ps.object_id
WHERE   UPPER(t.name) IN ('INVENTTRANS', 'INVENTTRANSORIGIN', 'INVENTSETTLEMENT',
                          'INVENTSUM', 'INVENTSUMLOGTTS', 'INVENTDIM')
GROUP BY t.name
ORDER BY row_count DESC;

-- ---------------------------------------------------------------------------
-- 2) Inventory transactions by "financial value open" status
--    (a large open population means a heavy close / recalculation)
-- ---------------------------------------------------------------------------
SELECT  it.VALUEOPEN,
        COUNT_BIG(*)                                                 AS transaction_count
FROM    dbo.INVENTTRANS AS it
GROUP BY it.VALUEOPEN
ORDER BY it.VALUEOPEN;

-- ---------------------------------------------------------------------------
-- 3) Settlements per year (volume the close has to carry)
-- ---------------------------------------------------------------------------
SELECT  YEAR(s.TRANSDATE)                                            AS settlement_year,
        COUNT_BIG(*)                                                 AS settlement_count,
        SUM(CASE WHEN s.CANCELLED <> 0 THEN 1 ELSE 0 END)            AS cancelled_count
FROM    dbo.INVENTSETTLEMENT AS s
GROUP BY YEAR(s.TRANSDATE)
ORDER BY settlement_year DESC;

-- ---------------------------------------------------------------------------
-- 4) Inventory close / recalculation batch tasks: running or recent errors
-- ---------------------------------------------------------------------------
SELECT  b.BATCHJOBID,
        b.CLASSNUMBER,
        b.CAPTION,
        b.STATUS,                                                    -- 2 = Executing, 3 = Error
        b.STARTDATETIME,
        DATEDIFF(MINUTE, b.STARTDATETIME, SYSUTCDATETIME())          AS minutes_since_start,
        b.RETRIES
FROM    dbo.BATCH AS b
WHERE   (b.CAPTION LIKE '%nventory clos%' OR b.CAPTION LIKE '%nventory recalc%'
      OR b.CAPTION LIKE '%nventory settle%' OR b.CAPTION LIKE '%nventory adjust%')
  AND   b.STATUS IN (2, 3, 7)
ORDER BY b.STARTDATETIME;

-- ---------------------------------------------------------------------------
-- 5) Right now: sessions waiting on, or blocked while touching, inventory tables
-- ---------------------------------------------------------------------------
SELECT  r.session_id,
        r.blocking_session_id,
        r.wait_type,
        r.wait_time / 1000.0                                         AS wait_seconds,
        r.cpu_time,
        r.logical_reads,
        SUBSTRING(t.text, (r.statement_start_offset / 2) + 1,
          ((CASE r.statement_end_offset WHEN -1 THEN DATALENGTH(t.text)
            ELSE r.statement_end_offset END - r.statement_start_offset) / 2) + 1)
                                                                     AS running_statement
FROM    sys.dm_exec_requests AS r
CROSS APPLY sys.dm_exec_sql_text(r.sql_handle) AS t
WHERE   r.session_id <> @@SPID
  AND   (t.text LIKE '%INVENTSETTLEMENT%' OR t.text LIKE '%INVENTTRANS%'
      OR t.text LIKE '%INVENTSUM%')
ORDER BY r.wait_time DESC;

-- ---------------------------------------------------------------------------
-- 6) Missing-index suggestions on the inventory tables
-- ---------------------------------------------------------------------------
SELECT TOP (15)
        mid.statement                                                AS table_name,
        mid.equality_columns,
        mid.inequality_columns,
        mid.included_columns,
        migs.avg_user_impact                                         AS est_impact_pct,
        migs.user_seeks + migs.user_scans                            AS requests
FROM    sys.dm_db_missing_index_group_stats AS migs
JOIN    sys.dm_db_missing_index_groups      AS mig ON mig.index_group_handle = migs.group_handle
JOIN    sys.dm_db_missing_index_details     AS mid ON mid.index_handle = mig.index_handle
WHERE   mid.database_id = DB_ID()
  AND   (mid.statement LIKE '%INVENTTRANS%' OR mid.statement LIKE '%INVENTSETTLEMENT%'
      OR mid.statement LIKE '%INVENTSUM%')
ORDER BY migs.avg_total_user_cost * migs.avg_user_impact * (migs.user_seeks + migs.user_scans) DESC;
