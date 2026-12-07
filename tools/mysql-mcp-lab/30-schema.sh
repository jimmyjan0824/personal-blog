#!/usr/bin/env bash
# 情境一：接手陌生的 shop 資料庫 —— 有哪些表、哪幾張最大、彼此怎麼關聯
. "$(dirname "$0")/lib.sh"
exec > >(tee results/30-schema.log) 2>&1

note "1. 資料庫與資料表"
mcp list_databases list_tables '{"database":"shop"}' table_size '{"database":"shop"}'

note "2. 關聯與欄位"
mcp foreign_keys '{"database":"shop"}' search_schema '{"pattern":"%customer%"}' describe_table '{"database":"shop","table":"orders"}'

note "3. 索引與 DDL"
mcp list_indexes '{"database":"shop","table":"orders"}' show_create_table '{"database":"shop","table":"orders"}'
