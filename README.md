# MariaDB replica rebuild runbook

This repository contains a manual operations runbook for rebuilding a MariaDB
replica from a logical backup of its primary.

The procedure is intentionally not an executable script. It includes destructive
steps, commands that must run on different hosts, and values that an operator must
verify before continuing.

## Scope

- MariaDB replication using GTID
- A primary and one replica
- A logical dump made with `mariadb-dump` or `mysqldump`
- InnoDB databases (non-transactional tables require additional care)

See [RUNBOOK.md](RUNBOOK.md) for the procedure.

## Repository safety

Keep this repository private if infrastructure topology is sensitive. Do not
commit database dumps, passwords, option files, or captured production output.
Credentials belong in the organization's secret manager.

Review and test the runbook against the exact MariaDB version and topology before
using it in production. Command names differ between MariaDB releases; older
versions use `SLAVE`, while newer documentation may use `REPLICA` terminology.
