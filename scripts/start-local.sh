#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/local-db.sh
export DB_URL='jdbc:mysql://127.0.0.1:3307/drone_logistics?connectionTimeZone=%2B08:00&forceConnectionTimeZoneToSession=true&characterEncoding=UTF-8'
export DB_USER=drone_app DB_PASSWORD=drone_local_change_me
export DB_MIGRATION_USER=drone_migrator DB_MIGRATION_PASSWORD=drone_migrate_local
mvn -q -DskipTests package flyway:migrate
LD_LIBRARY_PATH="$PWD/.runtime/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" .runtime/mysql/bin/mysql --defaults-extra-file="$PWD/.runtime/root.cnf" < scripts/runtime-grants.sql
exec java -jar target/drone-logistics-1.0.0.jar
