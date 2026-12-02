#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .runtime/lib
# Project-local MySQL; no sudo and no system service changes.
if [[ ! -x .runtime/mysql/bin/mysqld ]]; then
  curl -fL --retry 2 https://cdn.mysql.com/Downloads/MySQL-8.4/mysql-8.4.7-linux-glibc2.28-x86_64-minimal.tar.xz -o .runtime/mysql.tar.xz
  mkdir -p .runtime/mysql
  tar -xJf .runtime/mysql.tar.xz -C .runtime/mysql --strip-components=1
fi
if [[ ! -e /usr/lib/libncurses.so.6 && -e /usr/lib/libncursesw.so.6 && ! -e .runtime/lib/libncurses.so.6 ]]; then
  ln -s /usr/lib/libncursesw.so.6 .runtime/lib/libncurses.so.6
fi
export LD_LIBRARY_PATH="$PWD/.runtime/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
if [[ ! -d .runtime/mysql-data/mysql ]]; then
  .runtime/mysql/bin/mysqld --no-defaults --initialize-insecure --basedir="$PWD/.runtime/mysql" --datadir="$PWD/.runtime/mysql-data" --log-error="$PWD/.runtime/mysql-init.log"
fi
if [[ ! -f .runtime/mysql.pid ]] || ! kill -0 "$(<.runtime/mysql.pid)" 2>/dev/null; then
  .runtime/mysql/bin/mysqld --no-defaults --daemonize --basedir="$PWD/.runtime/mysql" --datadir="$PWD/.runtime/mysql-data" --socket="$PWD/.runtime/mysql.sock" --pid-file="$PWD/.runtime/mysql.pid" --port=3307 --bind-address=127.0.0.1 --mysqlx=OFF --log-error="$PWD/.runtime/mysql.log"
fi
umask 077
if [[ ! -f .runtime/root.cnf ]]; then
  .runtime/mysql/bin/mysql --no-defaults --socket="$PWD/.runtime/mysql.sock" -uroot -e "ALTER USER 'root'@'localhost' IDENTIFIED BY 'drone_root_local_change_me';"
  printf '[client]\nuser=root\npassword=drone_root_local_change_me\nsocket=%s/.runtime/mysql.sock\n' "$PWD" > .runtime/root.cnf
fi
.runtime/mysql/bin/mysql --defaults-extra-file="$PWD/.runtime/root.cnf" <<'SQL'
-- Isolated teaching instance: migration owner may create triggers with binary logging enabled.
SET GLOBAL log_bin_trust_function_creators = 1;
CREATE DATABASE IF NOT EXISTS drone_logistics CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
CREATE USER IF NOT EXISTS 'drone_migrator'@'localhost' IDENTIFIED BY 'drone_migrate_local';
GRANT ALL PRIVILEGES ON drone_logistics.* TO 'drone_migrator'@'localhost';
CREATE USER IF NOT EXISTS 'drone_app'@'localhost' IDENTIFIED BY 'drone_local_change_me';
SQL
printf '项目 MySQL 已就绪：127.0.0.1:3307；数据保存在 .runtime/mysql-data\n'
