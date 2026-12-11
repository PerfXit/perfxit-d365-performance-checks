/* =============================================================================
  PerfXit - Index fragmentation and statistics age
  Target   : D365 F&O (AxDB) and AX 2012, SQL Server / Azure SQL
  Purpose  : List fragmented indexes (LIMITED scan) and statistics that look stale, plus indexes that are written to but never read.
  Safety   : READ-ONLY. SELECT / DMV queries only. Test in non-production first.
  Notes    : sys.dm_db_index_physical_stats in LIMITED mode is the cheap mode but still reads pages:
             run off-peak on large databases. Index and statistics maintenance is normally handled by the
             platform/your maintenance plan; this script only reports. Usage counters reset on restart.
  More     : https://www.perfxit.com/guides/  |  https://www.perfxit.nl/
  License  : MIT (c) 2026 PerfXit / Alexander Weurding
============================================================================= */

-- ---------------------------------------------------------------------------
-- 1) Fragmented indexes (ignore small ones)
-- ---------------------------------------------------------------------------
SELECT TOP (50)
        OBJECT_NAME(ps.object_id)                                    AS table_name,
        i.name                                                       AS index_name,
        ps.avg_fragmentation_in_percent,
        ps.page_count
FROM    sys.dm_db_index_physical_stats(DB_ID(), NULL, NULL, NULL, 'LIMITED') AS ps
JOIN    sys.indexes AS i ON i.object_id = ps.object_id AND i.index_id = ps.index_id
WHERE   ps.index_id > 0
  AND   ps.page_count >= 1000
  AND   ps.avg_fragmentation_in_percent > 30
ORDER BY ps.page_count DESC;

-- ---------------------------------------------------------------------------
-- 2) Statistics that look stale: many changes since last update, or very old
-- ---------------------------------------------------------------------------
SELECT TOP (50)
        OBJECT_NAME(s.object_id)                                     AS table_name,
        s.name                                                       AS stats_name,
        sp.last_updated,
        sp.rows,
        sp.rows_sampled,
        sp.modification_counter,
        sp.modification_counter * 100.0 / NULLIF(sp.rows, 0)         AS pct_modified
FROM    sys.stats AS s
CROSS APPLY sys.dm_db_stats_properties(s.object_id, s.stats_id) AS sp
WHERE   OBJECTPROPERTY(s.object_id, 'IsUserTable') = 1
  AND   sp.rows > 100000
  AND   (sp.modification_counter > 0.10 * sp.rows
         OR sp.last_updated < DATEADD(DAY, -14, SYSDATETIME()))
ORDER BY sp.modification_counter DESC;

-- ---------------------------------------------------------------------------
-- 3) Non-unique nonclustered indexes that are written to but never read
--    (judge over a full business cycle, e.g. a month-end)
-- ---------------------------------------------------------------------------
SELECT TOP (50)
        OBJECT_NAME(i.object_id)                                     AS table_name,
        i.name                                                       AS index_name,
        ISNULL(us.user_updates, 0)                                   AS writes,
        ISNULL(us.user_seeks, 0) + ISNULL(us.user_scans, 0)
          + ISNULL(us.user_lookups, 0)                               AS reads
FROM    sys.indexes AS i
LEFT JOIN sys.dm_db_index_usage_stats AS us
       ON us.object_id = i.object_id AND us.index_id = i.index_id AND us.database_id = DB_ID()
WHERE   OBJECTPROPERTY(i.object_id, 'IsUserTable') = 1
  AND   i.type_desc = 'NONCLUSTERED'
  AND   i.is_unique = 0
  AND   i.is_primary_key = 0
  AND   i.is_unique_constraint = 0
  AND   ISNULL(us.user_seeks, 0) + ISNULL(us.user_scans, 0) + ISNULL(us.user_lookups, 0) = 0
ORDER BY writes DESC;
