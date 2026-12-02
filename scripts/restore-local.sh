#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 2 ]] || { echo '用法：bash scripts/restore-local.sh 备份文件 新数据库名（必须以drone_restore_开头）' >&2; exit 1; }
file=$1; database=$2
[[ -f "$file" && "$database" =~ ^drone_restore_[a-zA-Z0-9_]+$ ]] || { echo '备份文件不存在或恢复库名称不符合要求' >&2; exit 1; }
export LD_LIBRARY_PATH="$PWD/.runtime/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
client=(.runtime/mysql/bin/mysql --defaults-extra-file="$PWD/.runtime/root.cnf")
# Intentionally no IF NOT EXISTS: never overwrite an existing database.
"${client[@]}" -e "CREATE DATABASE \`$database\` CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;"
# Preserve the local backup's DEFINER account and grant it access to the new schema.
# Without this, restored views and SQL SECURITY DEFINER routines cannot read restored data.
"${client[@]}" -e "GRANT ALL PRIVILEGES ON \`$database\`.* TO 'drone_migrator'@'localhost';"
"${client[@]}" "$database" < "$file"
printf '已恢复到独立数据库 %s，原业务库未改动。\n' "$database"
