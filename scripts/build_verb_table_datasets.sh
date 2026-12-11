#!/usr/bin/env bash
# Build the offline EN/DE/RU verb tables from the matching Kaikki.org dumps.
# Requires curl, Ruby, Python 3, and the pinned wordfreq dependency.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

DATA_DIR="$ROOT_DIR/data/verb_tables"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/slovoklad-verb-data.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

REFRESH_DUMPS=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --refresh)
      REFRESH_DUMPS=true
      shift
      ;;
    --help|-h)
      cat <<'HELP'
Usage: bash scripts/build_verb_table_datasets.sh [--refresh]

Build the EN/DE/RU verb datasets. Source dumps are cached outside the repository
and reused on later runs. Pass --refresh to download the dumps again.

Set VERB_DUMP_CACHE_DIR to choose a different cache directory.
The EN_SNAPSHOT, DE_SNAPSHOT, RU_SNAPSHOT and corresponding
WIKTEXTRACT_VERSION environment variables can override source metadata.
HELP
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Run with --help for usage." >&2
      exit 2
      ;;
  esac
done

# Keep multi-gigabyte source dumps out of the repository working tree.
CACHE_DIR="${VERB_DUMP_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/slovoklad/verb-dumps}"

# Override these values when rebuilding from a newer Kaikki snapshot.
EN_SNAPSHOT="${EN_SNAPSHOT:-2026-10-01}"
EN_WIKTEXTRACT_VERSION="${EN_WIKTEXTRACT_VERSION:-19f9a30,6f96ddf}"
DE_SNAPSHOT="${DE_SNAPSHOT:-2026-12-01}"
DE_WIKTEXTRACT_VERSION="${DE_WIKTEXTRACT_VERSION:-1f1050a,43967f1}"
RU_SNAPSHOT="${RU_SNAPSHOT:-2026-11-01}"
RU_WIKTEXTRACT_VERSION="${RU_WIKTEXTRACT_VERSION:-19f9a30,6f96ddf}"

mkdir -p "$DATA_DIR" "$CACHE_DIR"

get_dump() {
  local language="$1"
  local url="$2"
  local snapshot="$3"
  local dump="$CACHE_DIR/${language}-${snapshot}.jsonl.gz"
  local partial="${dump}.part"

  if [[ "$REFRESH_DUMPS" == true || ! -s "$dump" ]]; then
    echo "Downloading ${language} Wiktionary dump from ${url}" >&2
    rm -f "$partial"
    curl --fail --location --retry 3 --output "$partial" "$url"
    mv "$partial" "$dump"
  else
    echo "Reusing cached ${language} Wiktionary dump: $dump" >&2
  fi

  printf '%s\\n' "$dump"
}

download_and_extract() {
  local language="$1"
  local url="$2"
  local snapshot="$3"
  local extraction_id="$4"
  local dump
  local intermediate="$WORK_DIR/${language}.all.json"

  dump="$(get_dump "$language" "$url" "$snapshot")"

  ruby scripts/generate_verb_table_data.rb \
    --input "$dump" \
    --language "$language" \
    --output "$intermediate" \
    --snapshot "$snapshot" \
    --wiktextract-version "$extraction_id"

  "$PYTHON" scripts/classify_verb_table_data.py \
    --input "$intermediate" \
    --language "$language" \
    --output "$DATA_DIR/${language}.json" \
    --compact-count 250
}

python3 -m venv "$WORK_DIR/venv"
if [[ -x "$WORK_DIR/venv/bin/python" ]]; then
  PYTHON="$WORK_DIR/venv/bin/python"
else
  PYTHON="$WORK_DIR/venv/Scripts/python.exe"
fi
"$PYTHON" -m pip install -r scripts/verb_data_requirements.txt

download_and_extract en \
  "https://kaikki.org/dictionary/raw-wiktextract-data.jsonl.gz" \
  "$EN_SNAPSHOT" "$EN_WIKTEXTRACT_VERSION"
download_and_extract de \
  "https://kaikki.org/dewiktionary/raw-wiktextract-data.jsonl.gz" \
  "$DE_SNAPSHOT" "$DE_WIKTEXTRACT_VERSION"
download_and_extract ru \
  "https://kaikki.org/ruwiktionary/raw-wiktextract-data.jsonl.gz" \
  "$RU_SNAPSHOT" "$RU_WIKTEXTRACT_VERSION"

"$PYTHON" -m unittest discover -s test -p 'verb_table_data_classifier_test.py'
ruby -Itest test/verb_table_data_generator_test.rb
ruby -Itest test/library_verb_dataset_import_test.rb

echo "Generated offline verb datasets in $DATA_DIR"
echo "Source dump cache: $CACHE_DIR"
echo "Use --refresh to download the source dumps again."
echo "Review each manifest and run the importer tests before committing the files."
