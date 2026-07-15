# Rebuild a MariaDB replica from the primary

## Purpose

Use this procedure when a replica must be re-seeded from a consistent logical
backup of its primary. This procedure replaces the replica's copy of the selected
database and resets its replication configuration.

This is a manual, destructive operation. Have another operator review the target
host and captured values before running `RESET SLAVE ALL` or importing the dump.

## Impact

- Replication is unavailable while the replica is rebuilt.
- The conservative procedure below holds a global read lock for the entire dump.
  Writes on the primary are blocked during that interval.
- Importing the dump replaces objects included in the dump because
  `--add-drop-table` is used.
- The example excludes the `app.logs` table. Confirm that this is intentional.

For a large database or a short downtime budget, use a tested physical-backup or
snapshot procedure instead of improvising changes to this runbook.

## Prerequisites

- Confirm that both servers run compatible MariaDB versions.
- Confirm that GTID replication is enabled and that `MASTER_USE_GTID=slave_pos`
  is supported by the installed version.
- Confirm that there is enough space for both the dump and the restored database.
- Confirm network connectivity from replica to primary on the database port.
- Retrieve the replication credential from the secret manager. Do not put it in
  this repository or shell history.
- Schedule and communicate the primary write outage.
- Take or verify a recoverable backup of the replica before replacing data.
- Use an administrative client option file with restrictive permissions instead
  of passing database passwords on the command line.

Record these values in the change ticket, not in this repository:

| Value | Example |
|---|---|
| Database | `app` |
| Primary host | `primary.example.internal` |
| Primary port | `3306` |
| Replication user | secret-manager reference |
| Dump path | a protected temporary path |
| Maintenance window | approved start and end |

## 1. Capture the current replica state

On the **replica**, save the output securely with the change record. It is useful
for diagnosis and recovery:

```sql
SHOW SLAVE STATUS\G
SELECT @@GLOBAL.gtid_slave_pos;
```

Verify twice that the connected server is the intended replica. Then stop
replication:

```sql
STOP SLAVE;
```

Do not reset its configuration yet.

## 2. Lock the primary and capture its position

Open an administrative SQL session on the **primary** and keep this session open:

```sql
FLUSH TABLES WITH READ LOCK;
SHOW MASTER STATUS\G
SELECT @@GLOBAL.gtid_binlog_pos;
```

Copy the complete value returned by `@@GLOBAL.gtid_binlog_pos` into the protected
change record as `PRIMARY_GTID_POSITION`. Do not construct or edit the GTID: it
may contain multiple domain/server/sequence components.

If the session disconnects, assume the lock was released. Discard the dump and
restart this step.

## 3. Dump the database

While the primary SQL session remains open and locked, run this from a protected
administration host. Replace the option-file and output paths. The option file
must contain the primary connection details and credentials.

```sh
mariadb-dump --defaults-extra-file=/secure/path/primary.cnf \
  --single-transaction \
  --max-allowed-packet=64M \
  --triggers --routines --events --hex-blob --add-drop-table \
  --databases app \
  --ignore-table=app.logs \
  --result-file=/secure/path/app-primary.sql
```

On installations that provide `mysqldump` rather than `mariadb-dump`, use that
binary with the equivalent options. Check the exit status and verify that the
dump exists and is non-empty before continuing.

Back in the still-open **primary** SQL session, release the lock:

```sql
UNLOCK TABLES;
```

Always release the lock if the dump fails.

## 4. Reset and restore the replica

This is the destructive boundary. On the **replica**, verify the hostname and the
saved state again, then remove the old replication configuration:

```sql
RESET SLAVE ALL;
```

Import the dump with binary logging disabled for the import session. One safe way
is to add these lines to a temporary copy of the dump (do not edit the retained
backup):

```sql
SET SESSION sql_log_bin = 0;
-- dump contents follow
SET SESSION sql_log_bin = 1;
```

Then import the temporary file using a replica administrative option file:

```sh
mariadb --defaults-extra-file=/secure/path/replica.cnf < /secure/path/app-primary-import.sql
```

Check the client exit status. If any statement failed, stop and investigate; do
not start replication on a partial restore.

## 5. Configure GTID replication

On the **replica**, substitute the exact complete GTID captured in step 2:

```sql
SET GLOBAL gtid_slave_pos = '<PRIMARY_GTID_POSITION>';
```

Configure the primary. Substitute values interactively; obtain the password from
the secret manager and do not save the completed statement:

```sql
CHANGE MASTER TO
  MASTER_HOST='<PRIMARY_HOST>',
  MASTER_USER='<REPLICATION_USER>',
  MASTER_PASSWORD='<REPLICATION_PASSWORD>',
  MASTER_PORT=3306,
  MASTER_CONNECT_RETRY=10,
  MASTER_USE_GTID=slave_pos;
```

Start replication:

```sql
START SLAVE;
SHOW SLAVE STATUS\G
```

## 6. Validate

Do not declare success until all checks pass:

- `Slave_IO_Running` is `Yes`.
- `Slave_SQL_Running` is `Yes`.
- `Last_IO_Error` and `Last_SQL_Error` are empty.
- `Seconds_Behind_Master` trends toward zero. Treat it only as a lag indicator,
  not proof of data consistency.
- `Using_Gtid` reports the expected GTID mode.
- Application-level row counts or checksums for critical tables match.
- The intentionally excluded `app.logs` table has the expected state.

Monitor the replica through the agreed observation period and securely remove
temporary import files when retention policy permits.

## Failure and recovery

- **Dump failure:** release the primary lock, remove the incomplete dump, correct
  the cause, and restart from step 2.
- **Import failure:** keep replication stopped. Correct the cause and restore again
  from a known-good dump; do not skip failed statements casually.
- **Replication error:** run `SHOW SLAVE STATUS\G`, preserve the exact error and
  GTID values, and investigate before retrying. Do not use `sql_slave_skip_counter`
  with GTID replication as an ad-hoc fix.
- **Need to abandon the rebuild:** keep replication stopped and restore the
  replica backup and configuration captured before the destructive boundary.
  Escalate according to the database incident procedure.

## Version notes

This runbook uses MariaDB's established `MASTER`/`SLAVE` SQL command spelling for
broad compatibility. Before production use, compare every command with the
documentation for the installed MariaDB release and update the runbook through a
reviewed change.
