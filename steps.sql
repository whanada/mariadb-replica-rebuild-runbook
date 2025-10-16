-- ON SLAVE:

STOP SLAVE;
RESET SLAVE ALL;



-- ON MASTER:

FLUSH TABLES WITH READ LOCK;
SHOW MASTER STATUS\G;
SELECT @@GLOBAL.gtid_binlog_pos;

-- DUMP DATABASE FROM DB-0 mysqldump --single-transaction --max_allowed_packet=64M --triggers --routines --events --hex-blob --add-drop-table --databases app --ignore-table=app.logs > ~/app.prod-0.sql

-- ON MASTER:

UNLOCK TABLES;


-- ON SLAVE:
-- IMPORT DUMP TO SLAVE with "SET SESSION sql_log_bin = 0;"

-- ON SLAVE:

SET GLOBAL gtid_slave_pos = '0-3000-<the_number_from_master>';


SET SESSION sql_log_bin = 1;

CHANGE MASTER TO
  MASTER_HOST='db-0.db.opdc-app-core.svc.cluster.local',
  MASTER_USER='REPLICATIONUSER',
  MASTER_PASSWORD='REPLICATIONPASSWORD',
  MASTER_PORT=3306,
  MASTER_CONNECT_RETRY=10,
  MASTER_USE_GTID=slave_pos;

START SLAVE;
SHOW SLAVE STATUS\G;
