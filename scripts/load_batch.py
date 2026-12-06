"""
Loads one batch of raw files into the RAW schema of warehouse.duckdb, the way the production loaders would.

    python scripts/load_batch.py 1
    python scripts/load_batch.py 2

Every load APPENDS to the raw tables and stamps the rows with _batch_id and _loaded_at. Do not change this script:
your models must work with the raw tables exactly as it leaves them. Loading the same batch twice is refused.
"""
import os
import sys

import duckdb

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DB = os.environ.get("WAREHOUSE_PATH", os.path.join(ROOT, "warehouse.duckdb"))
LOADED_AT = {1: "2026-04-01 06:00:00", 2: "2026-05-01 06:00:00"}

CSV_TABLES = ["employers", "employer_contracts", "members_cdc", "affiliate_transactions", "fx_rates"]
JSON_TABLES = {"click_events": "click_events.ndjson.gz", "offers": "offers.ndjson"}


def main(batch: int) -> None:
    folder = os.path.join(ROOT, "data", f"batch_{batch}")
    con = duckdb.connect(DB)
    con.execute("create schema if not exists raw")
    con.execute("create table if not exists raw._load_log (batch_id integer, loaded_at timestamp)")
    if con.execute("select count(*) from raw._load_log where batch_id = ?", [batch]).fetchone()[0]:
        sys.exit(f"batch {batch} is already loaded into {DB}")

    stamp = f"{batch}::integer as _batch_id, timestamp '{LOADED_AT[batch]}' as _loaded_at"
    for t in CSV_TABLES:
        src = f"read_csv('{os.path.join(folder, t + '.csv')}', all_varchar = true, header = true)"
        con.execute(f"create table if not exists raw.{t} as select *, {stamp} from {src} limit 0")
        con.execute(f"insert into raw.{t} by name select *, {stamp} from {src}")
    for t, f in JSON_TABLES.items():
        # one JSON document per row, untouched: parsing is your job
        src = f"read_json_objects('{os.path.join(folder, f)}', format = 'newline_delimited')"
        con.execute(f"create table if not exists raw.{t} as select json as payload, {stamp} from {src} limit 0")
        con.execute(f"insert into raw.{t} select json as payload, {stamp} from {src}")

    con.execute("insert into raw._load_log values (?, ?)", [batch, LOADED_AT[batch]])
    for (t,) in con.execute("select table_name from information_schema.tables where table_schema = 'raw' order by 1").fetchall():
        print(f"raw.{t:<24}{con.execute(f'select count(*) from raw.{t}').fetchone()[0]:>10,} rows")


if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in ("1", "2"):
        sys.exit("usage: python scripts/load_batch.py 1|2")
    main(int(sys.argv[1]))
