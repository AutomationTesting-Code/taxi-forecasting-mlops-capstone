#!/usr/bin/env bash
# Golden path: run the whole taxi-forecasting lifecycle from a clean checkout.
#
#   bash scripts/golden_path.sh            # full run (downloads Jan 2024 TLC data)
#   N_TRIALS=1 bash scripts/golden_path.sh # quick tuning budget (default 1)
#   CLEAN=1 bash scripts/golden_path.sh    # delete generated data/models first
#
# Every stage writes a timestamped log under logs/golden_path/<run-id>/ and the
# script stops at the first failing stage, so a green run is traceable evidence
# that all stages completed for the current git commit.

set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
PY="${PYTHON:-python3.11}"
N_TRIALS="${N_TRIALS:-1}"
API_PORT="${API_PORT:-8000}"
RUN_ID="$(date +%Y%m%d-%H%M%S)"
LOG_DIR="$ROOT/logs/golden_path/$RUN_ID"
mkdir -p "$LOG_DIR"

stage() {
  local name="$1"; shift
  local log="$LOG_DIR/${name}.log"
  printf '\n=== [%s] %s ===\n' "$(date +%H:%M:%S)" "$name"
  if "$@" >"$log" 2>&1; then
    printf 'OK    %s  (log: %s)\n' "$name" "${log#"$ROOT"/}"
    tail -n 3 "$log" | sed 's/^/      /'
  else
    printf 'FAIL  %s  (log: %s)\n' "$name" "${log#"$ROOT"/}"
    tail -n 30 "$log"
    exit 1
  fi
}

echo "Golden path run $RUN_ID"
echo "Commit: $(git rev-parse --short HEAD) on $(git rev-parse --abbrev-ref HEAD)"

if [[ "${CLEAN:-0}" == "1" ]]; then
  echo "CLEAN=1: removing generated data, registry, artifacts and reports"
  rm -rf data/raw/* data/processed/* data/features/* mlruns mlflow.db \
    mlflow.container.db predictions.db artifacts docs/model_cards/*.md
fi

# 1. Environment + quality gate
if [[ ! -x .venv/bin/python ]]; then
  stage 00_create_venv "$PY" -m venv .venv
fi
VPY="$ROOT/.venv/bin/python"
stage 01_install_requirements "$VPY" -m pip install -r requirements.txt -r requirements-dashboard.txt
stage 02_ruff_lint "$VPY" -m ruff check .
stage 03_pytest_coverage "$VPY" -m pytest --cov=src --cov-report=term

# 2. Phase 1 - data pipeline
if compgen -G "data/raw/*.parquet" >/dev/null; then
  stage 10_data_pipeline "$VPY" -m scripts.run_pipeline --year 2024 --month 1 --skip-download
else
  stage 10_data_pipeline "$VPY" -m scripts.run_pipeline --year 2024 --month 1
fi

# 3. Phase 2 - training, MLflow tracking and registry
stage 20_train_models "$VPY" -m scripts.train_models --n-trials "$N_TRIALS"

# 4. Phase 3 - serving: real-time API + batch
"$VPY" -m uvicorn src.serving.api:app --host 127.0.0.1 --port "$API_PORT" \
  >"$LOG_DIR/30_api_server.log" 2>&1 &
API_PID=$!
trap 'kill $API_PID 2>/dev/null || true' EXIT
for _ in $(seq 1 60); do
  curl -sf "http://127.0.0.1:$API_PORT/health" >/dev/null 2>&1 && break
  sleep 2
done
stage 31_api_health curl -sf "http://127.0.0.1:$API_PORT/health"
stage 32_api_fare_prediction curl -sf -X POST "http://127.0.0.1:$API_PORT/predict/fare" \
  -H 'Content-Type: application/json' \
  -d '{"trip_distance":3.4,"pu_location_id":132,"do_location_id":230,"passenger_count":1,"pickup_datetime":"2024-01-15T18:30:00"}'
stage 34_api_demand_forecast curl -sf -X POST "http://127.0.0.1:$API_PORT/forecast/demand" \
  -H 'Content-Type: application/json' -d '{"horizon_hours":3,"zones":[132,161,230]}'
stage 33_batch_forecast "$VPY" -m scripts.batch_forecast --horizon 3

# 5. Phase 5 - monitoring + drift
stage 50_api_metrics curl -sf "http://127.0.0.1:$API_PORT/metrics"
stage 51_drift_report "$VPY" -m scripts.monitoring.demo_drift_report --problem all --mode drift

# 6. Phase 6 - responsible AI
stage 60_responsible_ai "$VPY" -m scripts.responsible.run_analysis

# 7. Phase 7 - dashboard smoke test (import + data loaders)
stage 70_dashboard_import "$VPY" -c "import dashboard.data, dashboard.sections, dashboard.api_client; print('dashboard modules OK')"

echo
echo "GOLDEN PATH COMPLETE - all stages passed. Logs: ${LOG_DIR#"$ROOT"/}"
ls -1 "$LOG_DIR"
