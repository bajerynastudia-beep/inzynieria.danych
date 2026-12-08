"""Wywołaj job po ładowaniu i przekaż jego wynik do GitHub Actions."""
import json
import os
import time
from urllib.request import Request, urlopen

API = "https://nb865.us1.dbt.com/api/v2/accounts/70506183177396"
JOB = "70506183148497"


def request(path, payload=None):
    data = json.dumps(payload).encode() if payload is not None else None
    headers = {"Authorization": "Token " + os.environ["DBT_CLOUD_TOKEN"],
               "Content-Type": "application/json"}
    with urlopen(Request(API + path, data=data, headers=headers), timeout=30) as response:
        return json.load(response)["data"]


def main():
    run = request(f"/jobs/{JOB}/run/", {"cause": "GitHub Actions " + os.environ["GITHUB_RUN_ID"]})
    run_id = run["id"]
    print(f"dbt Cloud run {run_id}", flush=True)
    for _ in range(120):
        status = request(f"/runs/{run_id}/")["status"]
        if status == 10:
            return
        if status in (20, 30):
            raise SystemExit(f"Run {run_id}: status {status}")
        time.sleep(30)
    raise SystemExit(f"Run {run_id}: limit oczekiwania 60 min")


if __name__ == "__main__":
    main()
