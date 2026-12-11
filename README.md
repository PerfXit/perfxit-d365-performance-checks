# PerfXit D365 performance checks

Read-only diagnostic **SQL** and **KQL** scripts for **Dynamics 365 Finance & Operations** and **Dynamics AX 2012**, from [PerfXit](https://www.perfxit.com/): an independent D365 F&O and AX 2012 performance specialist for 14+ years and member of [The Dynamics Society](https://dynamicssociety.com).

The scripts match the checks in our published guides, so you can follow a guide and run the matching query next to it.

> ## Safety notice
> **All scripts are strictly read-only SELECT/KQL queries; always test in non-production first.**
> They do not insert, update, delete, drop, alter or truncate anything. Even so, DMV and `dm_db_index_physical_stats` queries use resources: run heavier scripts off-peak, and read the header of each script first. `scripts/verify-readonly.py` (also run by CI) fails the build if a mutating keyword appears in any `.sql` file.

## SQL scripts (`sql/`)

Run them against the D365 F&O database (AxDB, via just-in-time access in sandbox/production) or the AX 2012 model database, in SQL Server Management Studio or Azure Data Studio.

| Script | What it answers | D365 F&O | AX 2012 |
|---|---|:--:|:--:|
| [`01-top-tables-storage-bloat.sql`](sql/01-top-tables-storage-bloat.sql) | Which tables are biggest? Are `BATCHHISTORY`, `SYSDATABASELOG`, `INVENTSUMLOGTTS`, `DOCUVALUE` and friends growing out of hand? | yes | yes |
| [`02-active-blocking-chains.sql`](sql/02-active-blocking-chains.sql) | Who blocks whom right now, for how long, and what does the head blocker run? | yes | yes |
| [`03-query-store-top-regressions.sql`](sql/03-query-store-top-regressions.sql) | Which statements got slower than their baseline? Which have plans that vary wildly (parameter sniffing)? | yes | SQL 2016+ with Query Store |
| [`04-batch-job-duration-and-retries.sql`](sql/04-batch-job-duration-and-retries.sql) | Longest, most failing and most retried batch tasks; what runs now; queue backlog | yes | yes |
| [`05-missing-indexes-high-impact.sql`](sql/05-missing-indexes-high-impact.sql) | High-impact missing-index suggestions, ranked | yes | yes |
| [`06-index-fragmentation-and-stats-age.sql`](sql/06-index-fragmentation-and-stats-age.sql) | Fragmented indexes, stale statistics, indexes that are written but never read | yes | yes |
| [`07-inventory-close-bottleneck-check.sql`](sql/07-inventory-close-bottleneck-check.sql) | How heavy is inventory close (open transactions, settlements), is it blocked, which indexes are missing | yes | yes |
| [`08-ax2012-long-running-queries-and-waits.sql`](sql/08-ax2012-long-running-queries-and-waits.sql) | Heaviest cached statements, long-running requests now, top wait types | yes | yes (DMV-only) |

## KQL queries (`kql/`)

Run them in the Application Insights / Log Analytics resource that receives your D365 F&O telemetry (monitoring and telemetry setup in Lifecycle Services).

| Query | What it answers |
|---|---|
| [`01-slow-forms.kql`](kql/01-slow-forms.kql) | Slowest forms by P95 load time and their daily trend |
| [`02-batch-throughput.kql`](kql/02-batch-throughput.kql) | Batch activity per hour, noisiest batch messages, where failures cluster |
| [`03-throttling-429.kql`](kql/03-throttling-429.kql) | Throttled OData/integration requests (HTTP 429): who, when, how much |

Telemetry dimension names can differ per environment version and configuration. The queries say where to check and adjust; nothing in them changes data.

## How to use

1. Open the script and read its header (target, purpose, notes).
2. Run it in a **non-production** copy first (a sandbox restored from production is ideal).
3. Look at the top rows, not the whole result. Measure first, change one thing, fix the biggest thing first, then re-measure.
4. In D365 F&O and AX 2012, fix indexes and code in the model (AOT) and deploy through your normal process; never add indexes straight into the database.

## Learn more

* [PerfXit guides](https://www.perfxit.com/guides/): free articles per performance topic (batch, indexes, throttling, inventory close, storage costs and more)
* [10 Quick Performance Checks for D365 F&O](https://www.perfxit.com/guide/) (full guide, EUR 49 excl. VAT): the printable checklist behind these scripts
* [Performance Scan](https://www.perfxit.com/performance-scan/): a fixed-price, 7-day independent performance scan of your D365 F&O or AX 2012 environment (EUR 5,000 excl. VAT)
* Nederlandstalig: [perfxit.nl](https://www.perfxit.nl/)

## Contributing

Issues and pull requests are welcome. Keep every script read-only, add a header (target, purpose, safety, notes), and run `python3 scripts/verify-readonly.py .` before you open a pull request.

## License

[MIT](LICENSE) - Copyright (c) 2026 PerfXit / Alexander Weurding.

These scripts are provided as is, without warranty. You are responsible for testing them in your own environment. PerfXit is an independent company and is not affiliated with Microsoft; Dynamics 365 and Dynamics AX are trademarks of Microsoft Corporation.
