#!/bin/sh
set -eu
ingest_dir="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
ingest_data_dir="${SHIZZLE_INGEST_DATA_DIR:-$HOME/Library/Application Support/Shizzle/ingest}"
mkdir -p "$ingest_data_dir"
SHIZZLE_INGEST_DATA_DIR="$ingest_data_dir" SHIZZLE_INGEST_UID="$(id -u)" SHIZZLE_INGEST_GID="$(id -g)" \
  docker compose -f "$ingest_dir/compose.yaml" up -d --build "$@"
