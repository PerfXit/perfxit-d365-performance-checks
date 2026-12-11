/* =============================================================================
  PerfXit - Top tables / storage bloat
  Target   : D365 F&O (AxDB) and AX 2012 (model database), SQL Server / Azure SQL
  Purpose  : Find the biggest tables and flag the well-known housekeeping candidates (batch history, database log, inventory planning log, document values).
  Safety   : READ-ONLY. SELECT / DMV queries only. Test in non-production first.
  Notes    : Row counts and sizes come from sys.dm_db_partition_stats (metadata, cheap).
             In D365 F&O sandbox/production you normally get query access via just-in-time (JIT) access.
             Cleanup is a separate, planned activity: agree retention with finance/audit first.
  More     : https://www.perfxit.com/guides/  |  https://www.perfxit.nl/
  License  : MIT (c) 2026 PerfXit / Alexander Weurding
============================================================================= */

-- ---------------------------------------------------------------------------
-- 1) Database size overview (data files only, MB)
-- ---------------------------------------------------------------------------
SELECT  DB_NAME()                                              AS database_name,
        SUM(CASE WHEN type_desc = 'ROWS' THEN size END) * 8 / 1024 AS data_size_mb
FROM    sys.database_files;

-- ---------------------------------------------------------------------------
-- 2) Top 40 tables by reserved space
-- ---------------------------------------------------------------------------
SELECT TOP (40)
        t.name                                                  AS table_name,
        SUM(CASE WHEN ps.index_id IN (0, 1) THEN ps.row_count ELSE 0 END) AS row_count,
        SUM(ps.reserved_page_count) * 8 / 1024                 AS reserved_mb,
        SUM(ps.used_page_count)     * 8 / 1024                 AS used_mb,
        CASE UPPER(t.name)
            WHEN 'BATCHHISTORY'      THEN 'Batch history: review the "Batch history clean-up" job and retention'
            WHEN 'BATCHJOBHISTORY'   THEN 'Batch job history: same clean-up job as BATCHHISTORY'
            WHEN 'SYSDATABASELOG'    THEN 'Database log: review which tables/fields are logged; archive/clean per policy'
            WHEN 'INVENTSUMLOGTTS'   THEN 'Inventory on-hand log for planning: should be small; growth usually means planning is not consuming it'
            WHEN 'DOCUVALUE'         THEN 'Attachments stored in the database: consider Azure Blob storage / retention'
            WHEN 'SYSEXCEPTIONTABLE' THEN 'Exception log: review and clean via standard clean-up'
            WHEN 'SYSOUTGOINGEMAILTABLE' THEN 'Outgoing email log: review the email history clean-up'
            ELSE NULL
        END                                                     AS housekeeping_hint
FROM    sys.dm_db_partition_stats AS ps
JOIN    sys.tables                AS t ON t.object_id = ps.object_id
GROUP BY t.name
ORDER BY reserved_mb DESC;

-- ---------------------------------------------------------------------------
-- 3) The usual suspects, even if they are not in the top 40
-- ---------------------------------------------------------------------------
SELECT  t.name                                                  AS table_name,
        SUM(CASE WHEN ps.index_id IN (0, 1) THEN ps.row_count ELSE 0 END) AS row_count,
        SUM(ps.reserved_page_count) * 8 / 1024                 AS reserved_mb
FROM    sys.dm_db_partition_stats AS ps
JOIN    sys.tables                AS t ON t.object_id = ps.object_id
WHERE   UPPER(t.name) IN ('BATCHHISTORY', 'BATCHJOBHISTORY', 'SYSDATABASELOG',
                          'INVENTSUMLOGTTS', 'DOCUVALUE', 'SYSEXCEPTIONTABLE',
                          'SYSOUTGOINGEMAILTABLE', 'EVENTCUD', 'SYSUSERLOG')
GROUP BY t.name
ORDER BY reserved_mb DESC;
