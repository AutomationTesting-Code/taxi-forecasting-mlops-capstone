# Capstone Runbook (macOS) and Video Plan

Run every command yourself from the repository root (`taxi-capstone/`).
Python 3.11 and the `.venv` with all requirements are already installed.

Official rules (C1 AIEMLOps Capstone Evaluation Guidelines):
- One .mp4, **max ~12 minutes**, full-screen capture, your own voice.
- First slide: full name, BITS ID, project name, **webcam identity check**.
- Show your **public GitHub repo and commit ID**.
- Long jobs (training, CI) may be shown from logs of a real earlier run.
- Never show passwords, keys, tokens or AWS account IDs.

---

## Part A - Run everything before recording (about 30-60 min)

Open a terminal in `taxi-capstone/`:

```bash
source .venv/bin/activate
```

### Phase 1-8 in one go (Golden path)

```bash
bash scripts/golden_path.sh
```

It stops at the first failing stage and writes one log per stage under
`logs/golden_path/<run-id>/`. If it fails, open that log and fix it before
moving on. Below are the same steps one by one, if you prefer.

### Quality gate (used in Phase 4)

```bash
python -m ruff check .
python -m pytest --cov=src --cov-report=term
```

### Phase 1 - Data pipeline

```bash
python -m scripts.run_pipeline --year 2024 --month 1
cat data/processed/pipeline_summary.json
ls data/features
```

### Phase 2 - Training + MLflow

```bash
python -m scripts.train_models --n-trials 1
python -m mlflow ui --backend-store-uri sqlite:///mlflow.db --host 127.0.0.1 --port 5000
```

Open http://127.0.0.1:5000. Check both experiments, the runs and the two
registered models: `taxi-demand-forecaster` and `taxi-fare-predictor`.

### Phase 3 - Serving (real-time API + batch)

Terminal 2:

```bash
source .venv/bin/activate
python -m uvicorn src.serving.api:app --host 127.0.0.1 --port 8000
```

Terminal 3:

```bash
curl -s http://127.0.0.1:8000/health
```

```bash
curl -s -X POST http://127.0.0.1:8000/predict/fare -H 'Content-Type: application/json' -d '{"trip_distance":3.4,"pu_location_id":132,"do_location_id":230,"passenger_count":1,"pickup_datetime":"2024-01-15T18:30:00"}'
```

```bash
curl -s -X POST http://127.0.0.1:8000/forecast/demand -H 'Content-Type: application/json' -d '{"horizon_hours":3,"zones":[132,161,230]}'
```

```bash
python -m scripts.batch_forecast --horizon 3
```

```bash
sqlite3 predictions.db "select * from demand_forecasts order by rowid desc limit 5;"
```

(If the table name differs, run `sqlite3 predictions.db .tables` first.)
Swagger UI: http://127.0.0.1:8000/docs

### Phase 4 - CI/CD + deployed container

1. Create a **public** GitHub repo (for example `taxi-forecasting-capstone`), then:

   ```bash
   git remote rename origin upstream
   git remote add origin https://github.com/<your-user>/taxi-forecasting-capstone.git
   git add .github/workflows/ci.yml scripts/golden_path.sh CAPSTONE_RUNBOOK.md .gitignore
   git commit -m "Add GitHub Actions CI, golden path script and runbook"
   git push -u origin main
   ```

2. Open the repo's **Actions** tab and wait for the green **CI** run: Ruff lint,
   pytest with coverage, and Terraform fmt/validate.
3. Deployed container (local Docker):

   ```bash
   python -m scripts.make_mlflow_portable --src mlflow.db --dest mlflow.container.db --new-base file:///app/mlruns
   docker compose -f docker/docker-compose.yml up --build -d
   docker compose -f docker/docker-compose.yml ps
   curl -s http://127.0.0.1:8000/health
   ```

   Stop the Terminal 2 uvicorn first, because both use port 8000.
   AWS (ECS via Terraform) is optional per the mentor. If you deploy it, show
   the ECS service status. Otherwise say clearly that you used the local Docker
   route.

### Phase 5 - Monitoring + drift

```bash
curl -s http://127.0.0.1:8000/metrics | grep http_requests_total
python -m scripts.monitoring.demo_drift_report --problem all --mode drift
ls artifacts/drift
```

Explain that `--mode drift` deliberately shifts features (synthetic). PSI above
0.2 flags a feature. A drift flag raises an alert and does not retrain
automatically.

### Phase 6 - Responsible AI

```bash
python -m scripts.responsible.run_analysis
ls artifacts/responsible docs/model_cards
```

Show the fare SHAP summary PNG and the fare fairness JSON or model card. For
example, show the airport vs non-airport RMSE disparity ratio (above 1.5 is
flagged) and one mitigation: more data, retraining, or limiting the scope.

### Phase 7 - Dashboard

```bash
export API_BASE_URL=http://127.0.0.1:8000
python -m streamlit run dashboard/app.py --server.address 127.0.0.1 --server.port 8501
```

Open http://127.0.0.1:8501 and do one interaction, such as changing the zone
or horizon in the demand forecast.

### Phase 8 - Golden path

Show the README / `docs/SETUP.md`, run `bash scripts/golden_path.sh` (or show
its completed log folder), and point to the final
"GOLDEN PATH COMPLETE" line plus the per-stage logs.

---

## Part B - Before you press record

Open these, in order, as clearly named windows or tabs:

1. Intro slide (full name, BITS ID, project) + webcam
2. GitHub repo page showing the latest commit ID
3. Terminal 1: pipeline output / `pipeline_summary.json`
4. MLflow UI (port 5000)
5. Terminal 2: API running. Swagger at `/docs`
6. Terminal 3: for curl, batch and drift commands
7. GitHub Actions: green CI run
8. Docker Desktop / `docker compose ps`
9. `artifacts/drift` report + `/metrics`
10. SHAP PNG + model card / fairness JSON
11. Streamlit dashboard (port 8501)
12. `logs/golden_path/<run-id>/` folder

## Part C - Timed script (target 11:30)

| Time | Phase | Show | Say (in your own words) |
|---|---|---|---|
| 0:00-0:40 | Intro | Slide + webcam, GitHub repo + commit ID | Name, BITS ID, "NYC taxi demand and fare forecasting MLOps capstone" |
| 0:40-1:50 | 1 Data | TLC source URL in `config/config.yaml`, run the pipeline (or rerun with `--skip-download`), `pipeline_summary.json` | Raw rows -> cleaned -> hourly zone demand + trip features -> chronological splits |
| 1:50-3:00 | 2 Training | `train_models` log, MLflow runs, registered models, val/test RMSE | XGBoost vs LightGBM, Optuna, winner chosen on validation RMSE only |
| 3:00-4:15 | 3 Serving | `/health`, one live fare call, one forecast call, batch run + SQLite rows | Real-time vs batch inference |
| 4:15-5:45 | 4 CI/CD | Actions run (lint, tests, coverage, Terraform), Docker container healthy | Quality gate before release. Container serving the same API |
| 5:45-7:00 | 5 Monitoring | `/metrics`, drift report with PSI flags | Synthetic drift, alert threshold, no automatic retraining |
| 7:00-8:45 | 6 Responsible AI | SHAP plot, fairness JSON / model card disparity ratios | Top features, flagged subgroup, mitigation, limitations |
| 8:45-10:00 | 7 Dashboard | One interaction in Streamlit | Live API + report files combined |
| 10:00-11:30 | 8 Golden path | SETUP docs, `golden_path.sh`, stage logs all OK | Reproducible from a clean start |

---

## Part D - Your actual results (run on 29 Nov 2026, Apple Silicon Mac)

Logs for each step are in `logs/`.

| Phase | Evidence | Result |
|---|---|---|
| Quality gate | `pytest --cov=src`, `ruff check .` | 120 passed, coverage 94.67% (min 75%), Ruff clean |
| 1 Data | `data/processed/pipeline_summary.json` | 2,964,624 raw trips -> 2,727,349 clean (237,275 dropped: passenger count 167,879, duration 36,999, fare 32,321, distance 58, period 18); 145,728 demand rows |
| 1 Splits | `data/features/*` | Fare train/val/test 2,181,879 / 272,735 / 272,735; demand 116,582 / 14,573 / 14,573 |
| 2 Training | `logs/phase2_training.log`, MLflow UI | Winner LightGBM for both (selected on validation RMSE) |
| 2 Demand test | registry `taxi-demand-forecaster` v1 | RMSE 8.62, MAE 2.52, R² 0.971 (XGBoost RMSE 9.07) |
| 2 Fare test | registry `taxi-fare-predictor` v1 | RMSE 3.47, MAE 0.82, R² 0.955 (XGBoost RMSE 3.77) |
| 3 API | `/health` | status ok, both models loaded, 744 history hours, 253 zones |
| 3 Real-time | `/predict/fare` 3.4 mi, zone 132 -> 230 | $20.16; invalid request -> HTTP 422 |
| 3 Batch | `scripts.batch_forecast --horizon 3` | 759 rows (253 zones x 3 h) in `predictions.db` |
| 5 Monitoring | `/metrics` | Prometheus `http_requests_total` by route and status |
| 5 Drift | `artifacts/drift/*.json` (PSI > 0.2) | Demand 2/20 drifted (lag_2, lag_3); fare 2/14 (PULocationID, DOLocationID). Synthetic `--mode drift` |
| 6 SHAP | `docs/model_cards/*.md` | Fare: trip_distance 6.85, trip_duration_min 3.73. Demand: lag_1 12.42, lag_168 7.68, lag_24 4.23 |
| 6 Fairness (fare) | `artifacts/responsible/fare_fairness.json` | Flagged: borough 8.12 (Unknown vs Manhattan), airport 2.54, time of day 1.84 (overnight). OK: weekday/weekend 1.32, holiday 1.0 |
| 7 Dashboard | http://127.0.0.1:8501 | All 6 sections load: Overview, Demand forecast, Fare prediction, Explainability, Responsible AI, Monitoring & KPIs |

What to say about fairness: the airport RMSE is 2.54x the non-airport RMSE,
which is above the 1.5 threshold. These are operational slices, not
demographic groups. Possible mitigations: more months of data, more Bronx and
airport samples, airport-specific features, or documenting airport trips as
out of scope.
| 4 CI | GitHub Actions run 46265139330 | Both jobs green: "Lint, tests and coverage" and "Terraform fmt and validate" |
| 4 Container | `docker ps` -> `taxi-api-capstone` | `taxi-forecasting-api:capstone` Up (healthy) on 8001; `/health` ok; same $20.16 fare |
| 8 Golden path | `bash scripts/golden_path.sh` | 13/13 stages OK, "GOLDEN PATH COMPLETE" (logs in `logs/golden_path/<run-id>/`) |

Repository: https://github.com/AutomationTesting-Code/taxi-forecasting-mlops-capstone
CI runs: https://github.com/AutomationTesting-Code/taxi-forecasting-mlops-capstone/actions

Note: each golden-path run retrains and registers a new model version
(`latest` moves). The already-running API keeps the version it loaded at
startup, so restart it if you want it to serve the newest version.

### Running the Docker container (Phase 4)

```bash
python -m scripts.make_mlflow_portable --src mlflow.db --dest mlflow.container.db --new-base file:///app/mlruns
docker build -f docker/Dockerfile -t taxi-forecasting-api:capstone .
docker run -d --name taxi-api-capstone -p 8001:8000 taxi-forecasting-api:capstone
docker ps
curl -s http://127.0.0.1:8001/health
```
