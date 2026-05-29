#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "Usage: bash scripts/run_validation.sh path/to/export.xml artifacts/run-name [labels.csv]" >&2
  exit 1
fi

EXPORT_XML="$1"
OUT_DIR="$2"
LABELS="${3:-}"

if [[ -z "$OUT_DIR" || "$OUT_DIR" == "/" || "$OUT_DIR" == "$HOME" || "$OUT_DIR" == "$PWD" ]]; then
  echo "Refusing to use unsafe validation output directory: $OUT_DIR" >&2
  exit 1
fi

if [[ -e "$OUT_DIR" && ! -f "$OUT_DIR/.apple-whoop-validation-output" ]]; then
  echo "Refusing to overwrite existing non-validation output directory: $OUT_DIR" >&2
  exit 1
fi

if [[ -e "$OUT_DIR" ]]; then
  rm -rf "$OUT_DIR"
fi
mkdir -p "$OUT_DIR"
touch "$OUT_DIR/.apple-whoop-validation-output"

python -m recovery_validation export-samples "$EXPORT_XML" --out "$OUT_DIR/raw_samples.csv"
python -m recovery_validation audit "$EXPORT_XML" --out "$OUT_DIR/density"
python -m recovery_validation features "$EXPORT_XML" --out "$OUT_DIR/feature_windows.csv" --window-minutes 15

if [[ -n "$LABELS" ]]; then
  python -m recovery_validation baselines "$OUT_DIR/feature_windows.csv" --labels "$LABELS" --out "$OUT_DIR/baselines"
else
  python -m recovery_validation baselines "$OUT_DIR/feature_windows.csv" --out "$OUT_DIR/baselines"
fi

cp docs/go_no_go_template.md "$OUT_DIR/go_no_go.md"

echo "Validation artifacts written to $OUT_DIR"
