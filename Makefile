export DBT_PROFILES_DIR := .
PYTHON ?= python3     # dbt needs Python 3.10-3.12, e.g. make setup PYTHON=python3.12
DBT := .venv/bin/dbt
# make ci builds into its own warehouse file, so it never touches your dev warehouse.duckdb
CI_WAREHOUSE := target/ci/warehouse.duckdb

.PHONY: setup load-1 load-2 reset lint ci

setup:            ## create the virtualenv, install dbt packages and the git hooks
	$(PYTHON) -m venv .venv && .venv/bin/pip install -r requirements.txt && $(DBT) deps
	.venv/bin/pre-commit install

load-1:           ## load batch 1 (January - March) into raw.*
	.venv/bin/python scripts/load_batch.py 1

load-2:           ## load batch 2 (April + late data) into raw.*
	.venv/bin/python scripts/load_batch.py 2

reset:            ## delete the local warehouse
	rm -f warehouse.duckdb warehouse.duckdb.wal

lint:             ## SQLFluff on models, tests and analyses
	.venv/bin/sqlfluff lint models tests analyses

ci: export WAREHOUSE_PATH := $(CI_WAREHOUSE)
ci:               ## what CI runs: lint, then batch 1 and batch 2 into a fresh warehouse, dbt build after each
	rm -rf target/ci && mkdir -p target/ci
	$(MAKE) lint
	.venv/bin/python scripts/load_batch.py 1
	$(DBT) seed
	$(DBT) run --empty    # creates the incremental relations, which their unit tests need on a fresh warehouse
	$(DBT) build
	.venv/bin/python scripts/load_batch.py 2
	$(DBT) build          # no --full-refresh: the incremental models must pick up batch 2 by themselves
