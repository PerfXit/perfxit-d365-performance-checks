/* =============================================================================
  PerfXit - Missing indexes, high impact
  Target   : D365 F&O (AxDB) and AX 2012, SQL Server / Azure SQL
  Purpose  : Rank the optimizer's missing-index suggestions by a rough benefit score, with how many indexes the table already has.
  Safety   : READ-ONLY. SELECT / DMV queries only. Test in non-production first.
  Notes    : These are SUGGESTIONS, not instructions. In D365 F&O and AX 2012 indexes belong in the model
             (AOT), not directly in the database: test in a non-production environment, merge overlapping
             suggestions and avoid adding five near-identical indexes. DMV data resets on restart/failover.
  More     : https://www.perfxit.com/guides/  |  https://www.perfxit.nl/
  License  : MIT (c) 2026 PerfXit / Alexander Weurding
============================================================================= */

SELECT TOP (30)
        ROUND(migs.avg_total_user_cost * migs.avg_user_impact
              * (migs.user_seeks + migs.user_scans), 0)              AS benefit_score,
        mid.statement                                                AS table_name,
        mid.equality_columns,
        mid.inequality_columns,
        mid.included_columns,
        migs.user_seeks,
        migs.user_scans,
        migs.avg_user_impact                                         AS est_impact_pct,
        migs.last_user_seek,
        ix.existing_index_count
FROM    sys.dm_db_missing_index_group_stats AS migs
JOIN    sys.dm_db_missing_index_groups      AS mig ON mig.index_group_handle = migs.group_handle
JOIN    sys.dm_db_missing_index_details     AS mid ON mid.index_handle = mig.index_handle
OUTER APPLY (
        SELECT COUNT(*) AS existing_index_count
        FROM   sys.indexes AS i
        WHERE  i.object_id = mid.object_id
          AND  i.index_id  > 0
) AS ix
WHERE   mid.database_id = DB_ID()
  AND   migs.avg_user_impact >= 50          -- at least 50% estimated improvement
  AND   (migs.user_seeks + migs.user_scans) >= 100
ORDER BY benefit_score DESC;
