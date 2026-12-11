/* =============================================================================
  PerfXit - Active blocking chains
  Target   : D365 F&O (AxDB) and AX 2012, SQL Server / Azure SQL
  Purpose  : Show who blocks whom right now, how long, on which resource, and what the head blocker runs.
  Safety   : READ-ONLY. SELECT / DMV queries only. Test in non-production first.
  Notes    : Run while the problem is happening. Needs VIEW SERVER STATE (VIEW DATABASE STATE on Azure SQL).
             Blocking that clears in seconds is normal; look for chains that last minutes.
  More     : https://www.perfxit.com/guides/  |  https://www.perfxit.nl/
  License  : MIT (c) 2026 PerfXit / Alexander Weurding
============================================================================= */

WITH blocked AS (
    SELECT  r.session_id,
            r.blocking_session_id,
            r.wait_type,
            r.wait_time,
            r.wait_resource,
            r.sql_handle,
            r.statement_start_offset,
            r.statement_end_offset
    FROM    sys.dm_exec_requests AS r
    WHERE   r.blocking_session_id <> 0
),
chain AS (
    -- anchor: head blockers (they block others but are not blocked themselves)
    SELECT  s.session_id,
            CAST(NULL AS INT)           AS blocking_session_id,
            0                           AS chain_level,
            CAST(s.session_id AS VARCHAR(400)) AS chain_path
    FROM    sys.dm_exec_sessions AS s
    WHERE   s.session_id IN (SELECT blocking_session_id FROM blocked)
      AND   s.session_id NOT IN (SELECT session_id FROM blocked)
    UNION ALL
    SELECT  b.session_id,
            b.blocking_session_id,
            c.chain_level + 1,
            CAST(c.chain_path + ' > ' + CAST(b.session_id AS VARCHAR(10)) AS VARCHAR(400))
    FROM    blocked AS b
    JOIN    chain   AS c ON c.session_id = b.blocking_session_id
)
SELECT  c.chain_level,
        c.chain_path,
        c.session_id,
        c.blocking_session_id,
        s.login_name,
        s.host_name,
        s.program_name,
        s.status                                   AS session_status,
        s.open_transaction_count,
        b.wait_type,
        b.wait_time / 1000.0                       AS wait_seconds,
        b.wait_resource,
        COALESCE(
          SUBSTRING(t.text, (b.statement_start_offset / 2) + 1,
            ((CASE b.statement_end_offset WHEN -1 THEN DATALENGTH(t.text)
              ELSE b.statement_end_offset END - b.statement_start_offset) / 2) + 1),
          lt.text)                                 AS statement_text
FROM    chain AS c
JOIN    sys.dm_exec_sessions AS s ON s.session_id = c.session_id
LEFT JOIN blocked AS b            ON b.session_id = c.session_id
OUTER APPLY sys.dm_exec_sql_text(b.sql_handle) AS t
-- head blocker is usually sleeping: show its last executed statement instead
LEFT JOIN sys.dm_exec_connections AS cn ON cn.session_id = c.session_id
OUTER APPLY sys.dm_exec_sql_text(cn.most_recent_sql_handle) AS lt
ORDER BY c.chain_path, c.chain_level
OPTION (MAXRECURSION 50);
