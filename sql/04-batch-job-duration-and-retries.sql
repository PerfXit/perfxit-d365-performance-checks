/* =============================================================================
  PerfXit - Batch job duration and retries
  Target   : D365 F&O (AxDB) and AX 2012 (BATCH, BATCHJOB, BATCHHISTORY)
  Purpose  : Find the longest-running and most error-prone batch tasks, jobs that keep retrying, and what is executing right now.
  Safety   : READ-ONLY. SELECT / DMV queries only. Test in non-production first.
  Notes    : Dates in the batch tables are stored in UTC.
             BatchStatus enum (check your version): 0 Hold, 1 Waiting, 2 Executing, 3 Error, 4 Finished,
             5 Ready, 6 NotRun, 7 Canceling, 8 Canceled.
             If a column name differs in your version, check INFORMATION_SCHEMA.COLUMNS for the table.
  More     : https://www.perfxit.com/guides/  |  https://www.perfxit.nl/
  License  : MIT (c) 2026 PerfXit / Alexander Weurding
============================================================================= */

DECLARE @days INT = 14;

-- ---------------------------------------------------------------------------
-- 1) Batch tasks that ran in the last @days: duration statistics per class
-- ---------------------------------------------------------------------------
SELECT TOP (30)
        h.CLASSNUMBER,
        COUNT(*)                                                     AS runs,
        SUM(CASE WHEN h.STATUS = 3 THEN 1 ELSE 0 END)                AS runs_in_error,
        AVG(DATEDIFF(SECOND, h.STARTDATETIME, h.ENDDATETIME))        AS avg_seconds,
        MAX(DATEDIFF(SECOND, h.STARTDATETIME, h.ENDDATETIME))        AS max_seconds,
        SUM(DATEDIFF(SECOND, h.STARTDATETIME, h.ENDDATETIME)) / 60   AS total_minutes
FROM    dbo.BATCHHISTORY AS h
WHERE   h.STARTDATETIME >= DATEADD(DAY, -@days, SYSUTCDATETIME())
  AND   h.ENDDATETIME   >  h.STARTDATETIME
GROUP BY h.CLASSNUMBER
ORDER BY total_minutes DESC;

-- ---------------------------------------------------------------------------
-- 2) Batch tasks that are in error or have been retried
-- ---------------------------------------------------------------------------
SELECT TOP (50)
        b.RECID,
        b.BATCHJOBID,
        b.CLASSNUMBER,
        b.CAPTION,
        b.STATUS,
        b.RETRIES,
        b.RETRIESONFAILURE,
        b.STARTDATETIME,
        b.ENDDATETIME
FROM    dbo.BATCH AS b
WHERE   b.STATUS = 3                -- Error
   OR   b.RETRIES > 0
ORDER BY b.RETRIES DESC, b.STARTDATETIME DESC;

-- ---------------------------------------------------------------------------
-- 3) What is executing right now, and for how long
-- ---------------------------------------------------------------------------
SELECT  b.BATCHJOBID,
        b.CLASSNUMBER,
        b.CAPTION,
        b.STARTDATETIME,
        DATEDIFF(MINUTE, b.STARTDATETIME, SYSUTCDATETIME())          AS running_minutes,
        b.RETRIES
FROM    dbo.BATCH AS b
WHERE   b.STATUS = 2                -- Executing
ORDER BY b.STARTDATETIME;

-- ---------------------------------------------------------------------------
-- 4) Backlog: tasks waiting or ready per hour (is the queue growing?)
-- ---------------------------------------------------------------------------
SELECT  b.STATUS,
        COUNT(*)                                                     AS task_count,
        MIN(b.STARTDATETIME)                                         AS oldest_start
FROM    dbo.BATCH AS b
WHERE   b.STATUS IN (1, 5)          -- Waiting, Ready
GROUP BY b.STATUS;
