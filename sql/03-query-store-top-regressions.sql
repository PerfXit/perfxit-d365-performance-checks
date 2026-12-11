/* =============================================================================
  PerfXit - Query Store top regressions
  Target   : D365 F&O (AxDB, Query Store is on by default) and AX 2012 on SQL Server 2016+ with Query Store enabled
  Purpose  : Find statements that got slower in the last 24 hours compared to the previous 7 days, and statements that have several plans with a big CPU spread (parameter sniffing signal).
  Safety   : READ-ONLY. SELECT / DMV queries only. Test in non-production first.
  Notes    : Durations/CPU in Query Store are in microseconds; shown here in milliseconds.
             Adjust @recent_hours and @baseline_days below.
  More     : https://www.perfxit.com/guides/  |  https://www.perfxit.nl/
  License  : MIT (c) 2026 PerfXit / Alexander Weurding
============================================================================= */

DECLARE @recent_hours  INT = 24;
DECLARE @baseline_days INT = 7;
DECLARE @min_executions INT = 20;   -- ignore rarely executed statements

-- ---------------------------------------------------------------------------
-- 1) Regressions: recent average CPU vs baseline average CPU
-- ---------------------------------------------------------------------------
WITH agg AS (
    SELECT  p.query_id,
            CASE WHEN i.start_time >= DATEADD(HOUR, -@recent_hours, SYSUTCDATETIME())
                 THEN 'recent' ELSE 'baseline' END               AS period,
            SUM(rs.count_executions)                             AS executions,
            SUM(rs.avg_cpu_time * rs.count_executions)           AS total_cpu_us,
            SUM(rs.avg_duration * rs.count_executions)           AS total_duration_us,
            SUM(rs.avg_logical_io_reads * rs.count_executions)   AS total_reads
    FROM    sys.query_store_runtime_stats          AS rs
    JOIN    sys.query_store_runtime_stats_interval AS i ON i.runtime_stats_interval_id = rs.runtime_stats_interval_id
    JOIN    sys.query_store_plan                   AS p ON p.plan_id = rs.plan_id
    WHERE   i.start_time >= DATEADD(DAY, -@baseline_days, SYSUTCDATETIME())
    GROUP BY p.query_id,
            CASE WHEN i.start_time >= DATEADD(HOUR, -@recent_hours, SYSUTCDATETIME())
                 THEN 'recent' ELSE 'baseline' END
)
SELECT TOP (25)
        r.query_id,
        r.executions                                             AS recent_executions,
        b.executions                                             AS baseline_executions,
        r.total_cpu_us    / r.executions / 1000.0                AS recent_avg_cpu_ms,
        b.total_cpu_us    / b.executions / 1000.0                AS baseline_avg_cpu_ms,
        (r.total_cpu_us / r.executions) * 1.0
          / NULLIF(b.total_cpu_us / b.executions, 0)             AS cpu_slowdown_factor,
        r.total_duration_us / r.executions / 1000.0              AS recent_avg_duration_ms,
        r.total_reads     / r.executions                         AS recent_avg_logical_reads,
        r.total_cpu_us / 1000.0                                  AS recent_total_cpu_ms,
        qt.query_sql_text
FROM    agg AS r
JOIN    agg AS b  ON b.query_id = r.query_id AND b.period = 'baseline'
JOIN    sys.query_store_query      AS q  ON q.query_id = r.query_id
JOIN    sys.query_store_query_text AS qt ON qt.query_text_id = q.query_text_id
WHERE   r.period = 'recent'
  AND   r.executions >= @min_executions
  AND   b.executions >= @min_executions
ORDER BY (r.total_cpu_us - (b.total_cpu_us * 1.0 / b.executions) * r.executions) DESC;  -- extra CPU caused

-- ---------------------------------------------------------------------------
-- 2) Several plans for one query, big gap between best and worst average CPU
-- ---------------------------------------------------------------------------
SELECT TOP (25)
        q.query_id,
        COUNT(DISTINCT p.plan_id)                                AS plans,
        MIN(rs.avg_cpu_time) / 1000.0                            AS best_avg_cpu_ms,
        MAX(rs.avg_cpu_time) / 1000.0                            AS worst_avg_cpu_ms,
        MAX(rs.avg_cpu_time) * 1.0 / NULLIF(MIN(rs.avg_cpu_time), 0) AS spread_factor,
        MAX(qt.query_sql_text)                                   AS query_text
FROM    sys.query_store_query         AS q
JOIN    sys.query_store_query_text    AS qt ON qt.query_text_id = q.query_text_id
JOIN    sys.query_store_plan          AS p  ON p.query_id = q.query_id
JOIN    sys.query_store_runtime_stats AS rs ON rs.plan_id = p.plan_id
GROUP BY q.query_id
HAVING  COUNT(DISTINCT p.plan_id) > 1
   AND  MAX(rs.avg_cpu_time) > 5 * NULLIF(MIN(rs.avg_cpu_time), 0)
ORDER BY spread_factor DESC;
