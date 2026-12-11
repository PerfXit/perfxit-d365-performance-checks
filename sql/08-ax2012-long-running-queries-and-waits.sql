/* =============================================================================
  PerfXit - AX 2012 long-running queries and waits
  Target   : Dynamics AX 2012 (R2/R3) on SQL Server; also works on D365 F&O AxDB with query access
  Purpose  : Show the heaviest cached statements by elapsed time, requests running for a long time right now, and the top wait types.
  Safety   : READ-ONLY. SELECT / DMV queries only. Test in non-production first.
  Notes    : AX 2012 does not use Query Store by default, so this script relies on DMVs only.
             Statistics in sys.dm_exec_query_stats reset on restart and when plans leave the cache.
             sys.dm_os_wait_stats is server-wide (SQL Server). On Azure SQL use sys.dm_db_wait_stats.
  More     : https://www.perfxit.com/guides/  |  https://www.perfxit.nl/
  License  : MIT (c) 2026 PerfXit / Alexander Weurding
============================================================================= */

DECLARE @long_running_seconds INT = 30;

-- ---------------------------------------------------------------------------
-- 1) Top 25 cached statements by total elapsed time
-- ---------------------------------------------------------------------------
SELECT TOP (25)
        qs.total_elapsed_time / 1000                                 AS total_elapsed_ms,
        qs.execution_count,
        qs.total_elapsed_time / qs.execution_count / 1000.0          AS avg_elapsed_ms,
        qs.total_worker_time  / qs.execution_count / 1000.0          AS avg_cpu_ms,
        qs.total_logical_reads / qs.execution_count                  AS avg_logical_reads,
        qs.last_execution_time,
        SUBSTRING(st.text, (qs.statement_start_offset / 2) + 1,
          ((CASE qs.statement_end_offset WHEN -1 THEN DATALENGTH(st.text)
            ELSE qs.statement_end_offset END - qs.statement_start_offset) / 2) + 1)
                                                                     AS statement_text
FROM    sys.dm_exec_query_stats AS qs
CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) AS st
ORDER BY qs.total_elapsed_time DESC;

-- ---------------------------------------------------------------------------
-- 2) Requests running longer than @long_running_seconds right now
-- ---------------------------------------------------------------------------
SELECT  r.session_id,
        s.login_name,
        s.host_name,
        s.program_name,
        r.status,
        r.wait_type,
        r.blocking_session_id,
        r.total_elapsed_time / 1000.0                                AS elapsed_seconds,
        r.cpu_time,
        r.logical_reads,
        SUBSTRING(t.text, (r.statement_start_offset / 2) + 1,
          ((CASE r.statement_end_offset WHEN -1 THEN DATALENGTH(t.text)
            ELSE r.statement_end_offset END - r.statement_start_offset) / 2) + 1)
                                                                     AS running_statement
FROM    sys.dm_exec_requests AS r
JOIN    sys.dm_exec_sessions AS s ON s.session_id = r.session_id
CROSS APPLY sys.dm_exec_sql_text(r.sql_handle) AS t
WHERE   s.is_user_process = 1
  AND   r.session_id <> @@SPID
  AND   r.total_elapsed_time >= @long_running_seconds * 1000
ORDER BY r.total_elapsed_time DESC;

-- ---------------------------------------------------------------------------
-- 3) Top waits since the last restart (30-second health indicator)
-- ---------------------------------------------------------------------------
SELECT TOP (15)
        wait_type,
        waiting_tasks_count,
        wait_time_ms,
        signal_wait_time_ms,
        wait_time_ms - signal_wait_time_ms                           AS resource_wait_ms
FROM    sys.dm_os_wait_stats
WHERE   wait_type NOT LIKE 'SLEEP%'
  AND   wait_type NOT LIKE 'XE%'
  AND   wait_type NOT LIKE 'BROKER%'
  AND   wait_type NOT LIKE 'HADR%'
  AND   wait_type NOT IN ('CHECKPOINT_QUEUE', 'LAZYWRITER_SLEEP', 'REQUEST_FOR_DEADLOCK_SEARCH',
                          'SQLTRACE_BUFFER_FLUSH', 'WAITFOR', 'DIRTY_PAGE_POLL',
                          'LOGMGR_QUEUE', 'FT_IFTS_SCHEDULER_IDLE_WAIT', 'ONDEMAND_TASK_QUEUE')
  AND   waiting_tasks_count > 0
ORDER BY wait_time_ms DESC;
