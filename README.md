# PerfXit D365 performance checks

Read-only diagnostic **SQL** and **KQL** scripts for **Dynamics 365 Finance & Operations** and **Dynamics AX 2012**, from [PerfXit](https://www.perfxit.com/), an independent D365 F&O and AX 2012 performance specialist (14+ years).

The scripts cover the checks you typically do first when a D365 F&O or AX 2012 environment is slow: database growth, blocking, query regressions, batch, indexes and statistics, inventory close, slow forms and throttling. For every script, this README shows an **example output** and a short note on **what to look for**.

> ## Safety notice
> **All scripts are strictly read-only SELECT/KQL queries; always test in non-production first.**
> They do not insert, update, delete, drop, alter or truncate anything. Even so, DMV and `dm_db_index_physical_stats` queries use resources: run heavier scripts off-peak, and read the header of each script first. `scripts/verify-readonly.py` (also run by CI) fails the build if a mutating keyword appears in any `.sql` file.

## Contents

- [SQL scripts](#sql-scripts-sql)
- [KQL queries](#kql-queries-kql)
- [Example outputs](#example-outputs)
- [How to use](#how-to-use)
- [Learn more](#learn-more)

## SQL scripts (`sql/`)

Run them against the D365 F&O database (AxDB, via just-in-time access in sandbox/production) or the AX 2012 model database, in SQL Server Management Studio or Azure Data Studio.

| Script | What it answers | D365 F&O | AX 2012 | Example |
|---|---|:--:|:--:|:--:|
| [`01-top-tables-storage-bloat.sql`](sql/01-top-tables-storage-bloat.sql) | Which tables are biggest? Are `BATCHHISTORY`, `SYSDATABASELOG`, `INVENTSUMLOGTTS`, `DOCUVALUE` and friends growing out of hand? | yes | yes | [output](#sql-01-top-tables-and-storage-bloat) |
| [`02-active-blocking-chains.sql`](sql/02-active-blocking-chains.sql) | Who blocks whom right now, for how long, and what does the head blocker run? | yes | yes | [output](#sql-02-active-blocking-chains) |
| [`03-query-store-top-regressions.sql`](sql/03-query-store-top-regressions.sql) | Which statements got slower than their baseline? Which have plans that vary wildly (parameter sniffing)? | yes | SQL 2016+ with Query Store | [output](#sql-03-query-store-top-regressions) |
| [`04-batch-job-duration-and-retries.sql`](sql/04-batch-job-duration-and-retries.sql) | Longest, most failing and most retried batch tasks; what runs now; queue backlog | yes | yes | [output](#sql-04-batch-job-duration-and-retries) |
| [`05-missing-indexes-high-impact.sql`](sql/05-missing-indexes-high-impact.sql) | High-impact missing-index suggestions, ranked | yes | yes | [output](#sql-05-missing-indexes-high-impact) |
| [`06-index-fragmentation-and-stats-age.sql`](sql/06-index-fragmentation-and-stats-age.sql) | Fragmented indexes, stale statistics, indexes that are written but never read | yes | yes | [output](#sql-06-index-fragmentation-and-statistics-age) |
| [`07-inventory-close-bottleneck-check.sql`](sql/07-inventory-close-bottleneck-check.sql) | How heavy is inventory close (open transactions, settlements), is it blocked, which indexes are missing | yes | yes | [output](#sql-07-inventory-close-bottleneck-check) |
| [`08-ax2012-long-running-queries-and-waits.sql`](sql/08-ax2012-long-running-queries-and-waits.sql) | Heaviest cached statements, long-running requests now, top wait types | yes | yes (DMV-only) | [output](#sql-08-ax-2012-long-running-queries-and-waits) |

## KQL queries (`kql/`)

Run them in the Application Insights / Log Analytics resource that receives your D365 F&O telemetry (monitoring and telemetry setup in Lifecycle Services).

| Query | What it answers | Example |
|---|---|:--:|
| [`01-slow-forms.kql`](kql/01-slow-forms.kql) | Slowest forms by P95 load time and their daily trend | [output](#kql-01-slow-forms) |
| [`02-batch-throughput.kql`](kql/02-batch-throughput.kql) | Batch activity per hour, noisiest batch messages, where failures cluster | [output](#kql-02-batch-throughput) |
| [`03-throttling-429.kql`](kql/03-throttling-429.kql) | Throttled OData/integration requests (HTTP 429): who, when, how much | [output](#kql-03-throttling-and-http-429) |

Telemetry dimension names can differ per environment version and configuration. The queries say where to check and adjust; nothing in them changes data.

## Example outputs

> **About these examples:** all rows below are **illustrative, anonymized example output**. They were made up to look like typical D365 F&O / AX 2012 results, so you can see the shape of each result set and how to read it. They are **not** taken from a customer environment, and your own numbers will differ. Long statement texts are shortened with `...`.

---

### SQL 01: Top tables and storage bloat

[`sql/01-top-tables-storage-bloat.sql`](sql/01-top-tables-storage-bloat.sql)

**Example output, query 1 (database size):**

| database_name | data_size_mb |
|---|--:|
| AxDB | 412,880 |

**Example output, query 2 (top tables by reserved space, first rows):**

| table_name | row_count | reserved_mb | used_mb | housekeeping_hint |
|---|--:|--:|--:|---|
| INVENTTRANS | 184,320,551 | 61,204 | 60,118 | NULL |
| BATCHHISTORY | 96,412,077 | 48,733 | 47,902 | Batch history: review the "Batch history clean-up" job and retention |
| INVENTSETTLEMENT | 121,905,412 | 39,860 | 39,115 | NULL |
| SYSDATABASELOG | 210,774,318 | 33,417 | 32,966 | Database log: review which tables/fields are logged; archive/clean per policy |
| DOCUVALUE | 4,118,209 | 27,540 | 27,102 | Attachments stored in the database: consider Azure Blob storage / retention |
| INVENTSUMLOGTTS | 88,203,640 | 14,925 | 14,610 | Inventory on-hand log for planning: should be small; growth usually means planning is not consuming it |
| SALESLINE | 52,118,904 | 12,377 | 12,040 | NULL |

**Example output, query 3 (the usual suspects):**

| table_name | row_count | reserved_mb |
|---|--:|--:|
| BATCHHISTORY | 96,412,077 | 48,733 |
| SYSDATABASELOG | 210,774,318 | 33,417 |
| DOCUVALUE | 4,118,209 | 27,540 |
| INVENTSUMLOGTTS | 88,203,640 | 14,925 |
| BATCHJOBHISTORY | 7,902,441 | 1,186 |
| SYSOUTGOINGEMAILTABLE | 2,310,775 | 412 |

**What to look for:** Log and history tables that take a large share of the database. Here `BATCHHISTORY`, `SYSDATABASELOG` and `DOCUVALUE` together are about a quarter of the data size. A growing `INVENTSUMLOGTTS` usually points to master planning not consuming its on-hand log. Agree retention before any clean-up, and clean up through the standard batch jobs.

---

### SQL 02: Active blocking chains

[`sql/02-active-blocking-chains.sql`](sql/02-active-blocking-chains.sql)

**Example output:**

| chain_level | chain_path | session_id | blocking_session_id | program_name | session_status | open_transaction_count | wait_type | wait_seconds | wait_resource | statement_text |
|--:|---|--:|--:|---|---|--:|---|--:|---|---|
| 0 | 87 | 87 | NULL | Microsoft Dynamics AX | sleeping | 1 | NULL | NULL | NULL | UPDATE INVENTSUM SET POSTEDQTY = @P1 ... WHERE PARTITION = @P2 AND DATAAREAID = @P3 AND ITEMID = @P4 AND INVENTDIMID = @P5 |
| 1 | 87 > 112 | 112 | 87 | Microsoft Dynamics AX | suspended | 1 | LCK_M_U | 184.212 | KEY: 5:7205759404... (a1b2c3d4e5f6) | UPDATE INVENTSUM SET RESERVPHYSICAL = @P1 ... WHERE ... ITEMID = @P4 AND INVENTDIMID = @P5 |
| 1 | 87 > 145 | 145 | 87 | Microsoft Dynamics AX | suspended | 1 | LCK_M_U | 121.905 | KEY: 5:7205759404... (a1b2c3d4e5f6) | SELECT ... FROM INVENTSUM WITH (UPDLOCK) WHERE ... |
| 2 | 87 > 112 > 203 | 203 | 112 | Microsoft Dynamics AX | suspended | 1 | LCK_M_S | 63.440 | KEY: 5:7205759405... (9f8e7d6c5b4a) | SELECT ... FROM INVENTTRANS WHERE ... |

**What to look for:** A head blocker (level 0) that is `sleeping` with `open_transaction_count = 1` usually means the application opened a transaction and has not committed yet, for example because of a long X++ process or a call to an external service. Chains that last minutes, or a head blocker on a hot table such as `INVENTSUM` or a number sequence, matter more than waits of a few seconds.

---

### SQL 03: Query Store top regressions

[`sql/03-query-store-top-regressions.sql`](sql/03-query-store-top-regressions.sql)

**Example output, query 1 (last 24 hours vs previous 7 days):**

| query_id | recent_executions | baseline_executions | recent_avg_cpu_ms | baseline_avg_cpu_ms | cpu_slowdown_factor | recent_avg_duration_ms | recent_avg_logical_reads | recent_total_cpu_ms | query_sql_text |
|--:|--:|--:|--:|--:|--:|--:|--:|--:|---|
| 184213 | 4,812 | 29,640 | 1,842.6 | 96.4 | 19.11 | 2,310.8 | 3,914,220 | 8,866,591.2 | SELECT ... FROM INVENTTRANS T1 JOIN INVENTDIM T2 ON ... WHERE T1.DATAAREAID = @P1 AND T2.INVENTSITEID = @P2 ... |
| 97741 | 1,206 | 8,115 | 612.3 | 141.7 | 4.32 | 1,488.0 | 802,115 | 738,433.8 | SELECT ... FROM SALESLINE WHERE ... ORDER BY ... |
| 205118 | 318,440 | 2,091,772 | 3.9 | 1.1 | 3.55 | 4.2 | 1,204 | 1,241,916.0 | SELECT ... FROM CUSTTRANS WHERE PARTITION = @P1 AND DATAAREAID = @P2 AND ACCOUNTNUM = @P3 ... |
| 66102 | 842 | 5,960 | 88.1 | 71.5 | 1.23 | 104.6 | 41,880 | 74,180.2 | SELECT ... FROM INVENTTABLE WHERE ... |

**Example output, query 2 (several plans, big CPU spread):**

| query_id | plans | best_avg_cpu_ms | worst_avg_cpu_ms | spread_factor | query_text |
|--:|--:|--:|--:|--:|---|
| 184213 | 3 | 71.2 | 2,405.9 | 33.79 | SELECT ... FROM INVENTTRANS T1 JOIN INVENTDIM T2 ON ... WHERE T2.INVENTSITEID = @P2 ... |
| 142870 | 2 | 4.8 | 96.3 | 20.06 | SELECT ... FROM WHSWORKLINE WHERE ... AND WORKSTATUS = @P3 ... |
| 97741 | 4 | 118.0 | 744.5 | 6.31 | SELECT ... FROM SALESLINE WHERE ... |

**What to look for:** Rank by extra CPU, not by factor alone: query 205118 is only 3.5x slower but runs more than 300,000 times a day. A query that shows up in both lists (here 184213) with several plans and a large spread is a classic parameter-sniffing or plan-change candidate; compare the plans in Query Store before changing anything.

---

### SQL 04: Batch job duration and retries

[`sql/04-batch-job-duration-and-retries.sql`](sql/04-batch-job-duration-and-retries.sql)

**Example output, query 1 (per class, last 14 days).** `CLASSNUMBER` is the class id; resolve it to the class name in your environment.

| CLASSNUMBER | runs | runs_in_error | avg_seconds | max_seconds | total_minutes |
|--:|--:|--:|--:|--:|--:|
| 19427 | 14 | 2 | 9,412 | 21,876 | 2,196 |
| 33108 | 336 | 0 | 244 | 1,905 | 1,366 |
| 12044 | 20,160 | 1,412 | 3 | 41 | 1,008 |
| 28871 | 14 | 0 | 2,731 | 4,118 | 637 |

**Example output, query 2 (errors and retries):**

| RECID | BATCHJOBID | CLASSNUMBER | CAPTION | STATUS | RETRIES | RETRIESONFAILURE | STARTDATETIME | ENDDATETIME |
|--:|--:|--:|---|--:|--:|--:|---|---|
| 5639201844 | 5639201801 | 12044 | Process integration messages | 3 | 5 | 5 | 2026-12-09 02:15:04 | 2026-12-09 02:15:39 |
| 5639110227 | 5639110200 | 19427 | Inventory close | 3 | 1 | 3 | 2026-12-07 23:00:11 | 2026-12-08 04:12:47 |
| 5638994310 | 5638994290 | 30112 | Export sales orders to webshop | 4 | 2 | 3 | 2026-12-06 06:30:00 | 2026-12-06 06:47:12 |

**Example output, query 3 (executing now):**

| BATCHJOBID | CLASSNUMBER | CAPTION | STARTDATETIME | running_minutes | RETRIES |
|--:|--:|---|---|--:|--:|
| 5639201801 | 19427 | Inventory close | 2026-12-10 23:00:08 | 412 | 0 |
| 5639188770 | 33108 | Master planning | 2026-12-11 04:00:02 | 96 | 0 |

**Example output, query 4 (backlog):**

| STATUS | task_count | oldest_start |
|--:|--:|---|
| 1 | 1,284 | 2026-12-11 05:10:00 |
| 5 | 37 | 2026-12-11 05:42:13 |

**What to look for:** Classes with the highest `total_minutes` are where tuning pays off. A high `runs_in_error` share (here class 12044: 1,412 of 20,160 runs) usually means a recurring data or integration problem, not a performance problem. A large and growing number of `Waiting`/`Ready` tasks points to too few batch threads, an overloaded batch server group, or long jobs holding up the queue.

---

### SQL 05: Missing indexes, high impact

[`sql/05-missing-indexes-high-impact.sql`](sql/05-missing-indexes-high-impact.sql)

**Example output:**

| benefit_score | table_name | equality_columns | inequality_columns | included_columns | user_seeks | user_scans | est_impact_pct | last_user_seek | existing_index_count |
|--:|---|---|---|---|--:|--:|--:|---|--:|
| 18,442,910 | [AxDB].[dbo].[INVENTTRANS] | [PARTITION], [DATAAREAID], [ITEMID], [STATUSISSUE] | [DATEPHYSICAL] | [QTY], [INVENTDIMID] | 412,880 | 1,204 | 96.41 | 2026-12-11 09:14:22 | 14 |
| 6,207,455 | [AxDB].[dbo].[WHSWORKLINE] | [PARTITION], [DATAAREAID], [WORKID] | NULL | [ITEMID], [WORKSTATUS] | 188,203 | 0 | 88.70 | 2026-12-11 09:12:05 | 9 |
| 1,944,318 | [AxDB].[dbo].[CUSTTRANS] | [PARTITION], [DATAAREAID], [ACCOUNTNUM] | [TRANSDATE] | NULL | 52,771 | 318 | 73.15 | 2026-12-11 08:58:41 | 11 |
| 402,116 | [AxDB].[dbo].[INVENTTRANS] | [PARTITION], [DATAAREAID], [ITEMID] | NULL | [STATUSISSUE], [DATEPHYSICAL] | 31,440 | 92 | 61.02 | 2026-12-11 07:40:19 | 14 |

**What to look for:** Treat these as hints, not instructions. Rows 1 and 4 are overlapping suggestions on the same table: merge them into one index in the model instead of creating both. A table that already has many indexes (here `INVENTTRANS` has 14) pays for every extra index on each insert and update, so check whether an existing index can be extended. Add indexes in the AOT and deploy through your normal process, never directly in the database.

---

### SQL 06: Index fragmentation and statistics age

[`sql/06-index-fragmentation-and-stats-age.sql`](sql/06-index-fragmentation-and-stats-age.sql)

**Example output, query 1 (fragmented indexes):**

| table_name | index_name | avg_fragmentation_in_percent | page_count |
|---|---|--:|--:|
| INVENTTRANS | I_175ITEMIDIDX | 41.82 | 2,914,377 |
| INVENTSETTLEMENT | I_587SETTLETRANSIDX | 36.14 | 1,208,940 |
| SYSDATABASELOG | I_418RECID | 67.55 | 1,044,216 |
| BATCHHISTORY | I_1330BATCHIDX | 33.07 | 612,408 |

**Example output, query 2 (statistics that look stale):**

| table_name | stats_name | last_updated | rows | rows_sampled | modification_counter | pct_modified |
|---|---|---|--:|--:|--:|--:|
| INVENTTRANS | I_175ITEMIDIDX | 2026-12-10 01:12:44 | 184,320,551 | 9,216,027 | 38,114,902 | 20.68 |
| INVENTSUM | I_174ITEMDIMIDX | 2026-11-19 01:05:10 | 6,402,118 | 6,402,118 | 1,877,350 | 29.32 |
| SALESLINE | _WA_Sys_0000000C_3F115E1A | 2026-11-22 03:41:02 | 52,118,904 | 4,169,512 | 612,440 | 1.18 |
| INVENTSETTLEMENT | I_587ITEMIDIDX | 2026-12-09 01:10:31 | 121,905,412 | 6,095,270 | 14,902,118 | 12.22 |

**Example output, query 3 (written to but never read):**

| table_name | index_name | writes | reads |
|---|---|--:|--:|
| INVENTTRANS | I_175STATUSRECEIPTIDX | 9,412,887 | 0 |
| INVENTTRANSPOSTING | I_14882VOUCHERIDX | 3,118,204 | 0 |
| CUSTINVOICETRANS | I_158INVENTTRANSIDX | 1,204,551 | 0 |

**What to look for:** Fragmentation on very large tables matters mostly for scans and read-ahead; on modern storage it is often less important than stale statistics. Statistics with a high `pct_modified` on large tables (here `INVENTTRANS` at about 21%) can lead to bad plans and sudden slowdowns. Only judge "never read" indexes after the counters have covered a full business cycle, such as a month-end or year-end close.

---

### SQL 07: Inventory close bottleneck check

[`sql/07-inventory-close-bottleneck-check.sql`](sql/07-inventory-close-bottleneck-check.sql)

**Example output, query 1 (inventory table sizes):**

| table_name | row_count | reserved_mb |
|---|--:|--:|
| INVENTTRANS | 184,320,551 | 61,204 |
| INVENTTRANSORIGIN | 171,446,208 | 18,912 |
| INVENTSETTLEMENT | 121,905,412 | 39,860 |
| INVENTSUM | 6,402,118 | 2,377 |
| INVENTSUMLOGTTS | 88,203,640 | 14,925 |
| INVENTDIM | 9,884,102 | 3,140 |

**Example output, query 2 (financial value open):**

| VALUEOPEN | transaction_count |
|--:|--:|
| 0 | 171,882,340 |
| 1 | 12,438,211 |

**Example output, query 3 (settlements per year):**

| settlement_year | settlement_count | cancelled_count |
|--:|--:|--:|
| 2026 | 24,118,905 | 1,877,412 |
| 2025 | 23,402,118 | 1,540,877 |
| 2024 | 21,977,640 | 1,402,315 |

**Example output, query 4 (inventory close / recalculation tasks):**

| BATCHJOBID | CLASSNUMBER | CAPTION | STATUS | STARTDATETIME | minutes_since_start | RETRIES |
|--:|--:|---|--:|---|--:|--:|
| 5639201801 | 19427 | Inventory close | 2 | 2026-12-10 23:00:08 | 412 | 0 |
| 5639110200 | 19427 | Inventory close | 3 | 2026-12-07 23:00:11 | 4,927 | 1 |

**Example output, query 5 (sessions touching inventory tables now):**

| session_id | blocking_session_id | wait_type | wait_seconds | cpu_time | logical_reads | running_statement |
|--:|--:|---|--:|--:|--:|---|
| 156 | 0 | PAGEIOLATCH_SH | 0.412 | 188,402 | 41,882,117 | SELECT ... FROM INVENTSETTLEMENT WHERE ... ITEMID = @P3 ... |
| 203 | 112 | LCK_M_S | 63.440 | 1,204 | 88,412 | SELECT ... FROM INVENTTRANS WHERE ... |
| 112 | 87 | LCK_M_U | 121.905 | 402 | 12,118 | UPDATE INVENTSUM SET RESERVPHYSICAL = @P1 ... |

**Example output, query 6 (missing-index suggestions on inventory tables):**

| table_name | equality_columns | inequality_columns | included_columns | est_impact_pct | requests |
|---|---|---|---|--:|--:|
| [AxDB].[dbo].[INVENTTRANS] | [PARTITION], [DATAAREAID], [ITEMID], [STATUSISSUE] | [DATEPHYSICAL] | [QTY], [INVENTDIMID] | 96.41 | 414,084 |
| [AxDB].[dbo].[INVENTSETTLEMENT] | [PARTITION], [DATAAREAID], [ITEMID], [CANCELLED] | [TRANSDATE] | NULL | 81.33 | 96,412 |

**What to look for:** A large open population (`VALUEOPEN = 1`, here about 12.4 million transactions) and many settlements per year mean a heavy close. If the close runs for hours and query 5 shows inventory statements waiting on locks or on `PAGEIOLATCH_*`, look at blocking batch jobs, I/O and the index suggestions before changing close settings. A close task that ended in `STATUS = 3` (error) needs its batch log checked first.

---

### SQL 08: AX 2012 long-running queries and waits

[`sql/08-ax2012-long-running-queries-and-waits.sql`](sql/08-ax2012-long-running-queries-and-waits.sql)

**Example output, query 1 (top cached statements by total elapsed time):**

| total_elapsed_ms | execution_count | avg_elapsed_ms | avg_cpu_ms | avg_logical_reads | last_execution_time | statement_text |
|--:|--:|--:|--:|--:|---|---|
| 41,882,117 | 18,440 | 2,271.3 | 412.8 | 1,204,551 | 2026-12-11 09:41:02 | SELECT ... FROM INVENTTRANS T1 ... WHERE T1.DATAAREAID = @P1 ... |
| 18,204,551 | 2,114,802 | 8.6 | 2.1 | 1,842 | 2026-12-11 09:41:55 | SELECT ... FROM NUMBERSEQUENCETABLE WITH (UPDLOCK) WHERE ... |
| 9,877,412 | 612 | 16,139.6 | 12,402.1 | 38,114,902 | 2026-12-11 06:12:40 | SELECT ... FROM CUSTTRANS ... GROUP BY ... |
| 4,118,905 | 96,412 | 42.7 | 38.9 | 21,440 | 2026-12-11 09:40:18 | UPDATE INVENTSUM SET ... WHERE ... |

**Example output, query 2 (requests running longer than 30 seconds now):**

| session_id | login_name | host_name | program_name | status | wait_type | blocking_session_id | elapsed_seconds | cpu_time | logical_reads | running_statement |
|--:|---|---|---|---|---|--:|--:|--:|--:|---|
| 156 | ax_service | AOS01 | Microsoft Dynamics AX | runnable | PAGEIOLATCH_SH | 0 | 412.8 | 188,402 | 41,882,117 | SELECT ... FROM INVENTSETTLEMENT WHERE ... |
| 203 | ax_service | AOS02 | Microsoft Dynamics AX | suspended | LCK_M_S | 112 | 63.4 | 1,204 | 88,412 | SELECT ... FROM INVENTTRANS WHERE ... |

**Example output, query 3 (top waits):**

| wait_type | waiting_tasks_count | wait_time_ms | signal_wait_time_ms | resource_wait_ms |
|---|--:|--:|--:|--:|
| CXPACKET | 18,402,118 | 912,440,551 | 88,204,117 | 824,236,434 |
| PAGEIOLATCH_SH | 4,118,905 | 402,118,440 | 2,114,802 | 400,003,638 |
| LCK_M_U | 612,440 | 188,402,117 | 402,118 | 187,999,999 |
| WRITELOG | 9,412,887 | 96,412,077 | 1,877,412 | 94,534,665 |
| SOS_SCHEDULER_YIELD | 22,118,904 | 41,882,117 | 41,882,117 | 0 |

**What to look for:** Separate "slow per execution" (high `avg_elapsed_ms`, high `avg_logical_reads`) from "cheap but very frequent" (number sequence updates). In the waits list, high `PAGEIOLATCH_SH` together with high logical reads points to scans and memory pressure, `LCK_M_*` to blocking, and `WRITELOG` to transaction log latency. Wait stats are cumulative since the last restart, so compare snapshots over time.

---

### KQL 01: Slow forms

[`kql/01-slow-forms.kql`](kql/01-slow-forms.kql)

**Example output, query 1 (slowest forms by P95, last 7 days):**

| form | opens | p50_ms | p95_ms | max_ms | users |
|---|--:|--:|--:|--:|--:|
| SalesTable | 18,442 | 2,140.5 | 14,882.3 | 61,204.0 | 212 |
| InventOnhandItem | 9,118 | 1,402.8 | 9,440.1 | 38,117.6 | 96 |
| CustTable | 24,905 | 812.4 | 4,118.9 | 22,540.2 | 188 |
| WHSWorkTable | 6,412 | 640.1 | 3,902.7 | 18,204.5 | 54 |
| PurchTable | 11,377 | 704.6 | 2,811.0 | 15,118.9 | 77 |

**Example output, query 2 (daily P95 trend for the slowest forms, excerpt):**

| form | timestamp | p95_ms | opens |
|---|---|--:|--:|
| SalesTable | 2026-12-05 | 6,118.4 | 2,904 |
| SalesTable | 2026-12-06 | 6,340.2 | 1,118 |
| SalesTable | 2026-12-07 | 6,205.7 | 2,877 |
| SalesTable | 2026-12-08 | 15,902.1 | 3,012 |
| SalesTable | 2026-12-09 | 16,440.8 | 2,966 |
| InventOnhandItem | 2026-12-08 | 9,118.0 | 1,402 |
| InventOnhandItem | 2026-12-09 | 9,402.6 | 1,377 |

**What to look for:** Forms with a high P95 but a normal P50 (here `SalesTable`: 2.1 s vs 14.9 s) are slow only in some situations, such as certain filters, large customers or peak hours. A step change in the daily trend (here `SalesTable` from 8 December) often lines up with a deployment, a data load or a configuration change on that date.

---

### KQL 02: Batch throughput

[`kql/02-batch-throughput.kql`](kql/02-batch-throughput.kql)

**Example output, query 1 (batch events per hour, excerpt):**

| timestamp | events | errors |
|---|--:|--:|
| 2026-12-11 01:00 | 4,118 | 12 |
| 2026-12-11 02:00 | 3,902 | 1,284 |
| 2026-12-11 03:00 | 4,205 | 1,377 |
| 2026-12-11 04:00 | 3,877 | 18 |
| 2026-12-11 08:00 | 9,440 | 41 |

**Example output, query 2 (noisiest batch messages):**

| message | events | errors | first_seen | last_seen |
|---|--:|--:|---|---|
| Batch task 'Process integration messages' failed: ... | 12,418 | 12,418 | 2026-12-09 02:15:04 | 2026-12-11 03:58:41 |
| Batch job started: Master planning | 1,008 | 0 | 2026-12-08 04:00:01 | 2026-12-11 04:00:02 |
| Batch task finished: DMF import | 8,412 | 37 | 2026-12-08 00:10:12 | 2026-12-11 09:40:55 |
| Batch server heartbeat | 25,920 | 0 | 2026-12-08 00:00:03 | 2026-12-11 09:59:58 |

**Example output, query 3 (batch exceptions by role instance):**

| type | outerMessage | cloud_RoleInstance | failures |
|---|---|---|--:|
| System.Data.SqlClient.SqlException | Batch task failed: Transaction (Process ID ...) was deadlocked ... | BatchVM-02 | 1,912 |
| Microsoft.Dynamics.Ax.Xpp.ErrorException | Batch task failed: Update conflict ... | BatchVM-02 | 604 |
| System.TimeoutException | Batch task failed: The request timed out ... | BatchVM-01 | 88 |

**What to look for:** Hours where `errors` jump (here 02:00-03:00) while `events` stay normal point to a specific scheduled job. If failures cluster on one role instance (here `BatchVM-02`), check that server's load and configuration before looking at the jobs themselves. Heartbeat-type messages can dominate the list; filter them out once you know your message texts.

---

### KQL 03: Throttling and HTTP 429

[`kql/03-throttling-429.kql`](kql/03-throttling-429.kql)

**Example output, query 1 (throttled requests per hour, excerpt):**

| resultCode | timestamp | throttled |
|---|---|--:|
| 429 | 2026-12-10 06:00 | 1,842 |
| 429 | 2026-12-10 07:00 | 2,118 |
| 429 | 2026-12-10 08:00 | 312 |
| 503 | 2026-12-10 07:00 | 14 |

**Example output, query 2 (endpoints and callers):**

| name | client_IP | user_AuthenticatedId | throttled | first_seen | last_seen |
|---|---|---|--:|---|---|
| POST /data/SalesOrderLines | 203.0.113.24 | integration-webshop | 3,412 | 2026-12-05 06:00:12 | 2026-12-11 07:58:44 |
| GET /data/InventOnHandEntries | 203.0.113.24 | integration-webshop | 1,204 | 2026-12-05 06:01:40 | 2026-12-11 07:57:10 |
| POST /api/services/... | 198.51.100.7 | integration-wms | 188 | 2026-12-08 22:10:03 | 2026-12-09 01:44:19 |

**Example output, query 3 (share of throttled requests per endpoint):**

| name | total | throttled | throttled_pct |
|---|--:|--:|--:|
| POST /data/SalesOrderLines | 41,882 | 3,412 | 8.15 |
| GET /data/InventOnHandEntries | 28,440 | 1,204 | 4.23 |
| POST /api/services/... | 9,118 | 188 | 2.06 |

**Example output, query 4 (fallback: throttling in traces, excerpt):**

| timestamp | events |
|---|--:|
| 2026-12-10 06:00 | 1,905 |
| 2026-12-10 07:00 | 2,204 |

**What to look for:** Throttling that repeats at the same hours (here 06:00-07:00) usually comes from a scheduled integration that sends requests in parallel bursts. If one caller (`integration-webshop`) causes most 429s, the fix is on the integration side: fewer parallel threads, batching (`$batch`), and honouring `Retry-After`. IP addresses in the example use the documentation ranges from RFC 5737.

---

## How to use

1. Open the script and read its header (target, purpose, notes).
2. Run it in a **non-production** copy first (a sandbox restored from production is ideal).
3. Look at the top rows, not the whole result. Compare them with the example output above. Measure first, change one thing, fix the biggest thing first, then re-measure.
4. In D365 F&O and AX 2012, fix indexes and code in the model (AOT) and deploy through your normal process; never add indexes straight into the database.

## Learn more

* [PerfXit](https://www.perfxit.com/): background on D365 F&O and AX 2012 performance work
* [PerfXit guides](https://www.perfxit.com/guides/): free articles per performance topic (slow forms, batch, indexes and statistics, throttling, inventory close, storage and more)
* Nederlandstalig: [perfxit.nl kennisbank](https://www.perfxit.nl/kennisbank/)

## Contributing

Issues and pull requests are welcome. Keep every script read-only, add a header (target, purpose, safety, notes), and run `python3 scripts/verify-readonly.py .` before you open a pull request.

## License

[MIT](LICENSE) - Copyright (c) 2026 PerfXit / Alexander Weurding.

These scripts are provided as is, without warranty. You are responsible for testing them in your own environment. PerfXit is an independent company and is not affiliated with Microsoft; Dynamics 365 and Dynamics AX are trademarks of Microsoft Corporation.
