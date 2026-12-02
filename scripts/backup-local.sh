#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -f .runtime/root.cnf ]] || { echo '请先启动本地数据库' >&2; exit 1; }
umask 077
mkdir -p .runtime/backups
file=".runtime/backups/drone-$(date +%Y%m%d-%H%M%S)-$$.sql"
export LD_LIBRARY_PATH="$PWD/.runtime/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
.runtime/mysql/bin/mysqldump --defaults-extra-file="$PWD/.runtime/root.cnf" --single-transaction --routines --triggers --events --no-tablespaces --set-gtid-purged=OFF drone_logistics > "$file"
printf '完整逻辑备份：%s\n' "$file"
