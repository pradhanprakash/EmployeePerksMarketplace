export DBT_PROFILES_DIR := .
PYTHON ?= python3     # dbt needs Python 3.10-3.12, e.g. make setup PYTHON=python3.12

.PHONY: setup load-1 load-2 reset

setup:            ## create the virtualenv and install dbt packages
	$(PYTHON) -m venv .venv && .venv/bin/pip install -r requirements.txt && .venv/bin/dbt deps

load-1:           ## load batch 1 (January - March) into raw.*
	.venv/bin/python scripts/load_batch.py 1

load-2:           ## load batch 2 (April + late data) into raw.*
	.venv/bin/python scripts/load_batch.py 2

reset:            ## delete the local warehouse
	rm -f warehouse.duckdb warehouse.duckdb.wal
