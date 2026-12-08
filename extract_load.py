import os
import psycopg2
import pandas as pd
from psycopg2 import sql
from google.api_core.exceptions import NotFound
from google.cloud import bigquery

# ============================================================
# KONFIGURACJA -- tu wprowadzacie zmiany na labie
# ============================================================

NEON_CONNECTION_STRING = os.environ["NEON_CONNECTION_STRING"]
BQ_PROJECT_ID = os.environ["BQ_PROJECT_ID"]
BQ_DATASET = os.environ["BQ_DATASET"]
BQ_TABLE = os.environ["BQ_TABLE"]

# Nazwa tabeli źródłowej w Neon -- podawana przez workflow dla każdego kroku
# (dostawcy -> klienci -> produkty -> zamowienia -> pozycje_zamowienia)
SOURCE_TABLE = os.environ["SOURCE_TABLE"]

INCREMENTAL_COLUMN = "updated_at"
LOAD_MODE = os.getenv("LOAD_MODE", "incremental")

# ============================================================
# LOGIKA -- zwykle nie trzeba tego modyfikować
# ============================================================


def get_last_loaded_timestamp(bq_client: bigquery.Client, table_ref: str):
    """Zwraca znacznik ostatniego załadowanego rekordu lub None."""
    query = f"SELECT MAX({INCREMENTAL_COLUMN}) AS max_ts FROM `{table_ref}`"
    try:
        result = bq_client.query(query).result()
        row = next(iter(result))
        return row.max_ts
    except NotFound:
        return None


def extract_from_neon(mode: str, last_ts=None):
    """Łączy się z bazą Neon i wyciąga dane z tabeli źródłowej."""
    conn = psycopg2.connect(NEON_CONNECTION_STRING)
    try:
        table = sql.Identifier("public", SOURCE_TABLE)
        with conn, conn.cursor() as cursor:
            # Zaczekaj na zapis otwartych transakcji przed wyznaczeniem zakresu.
            cursor.execute(sql.SQL("LOCK TABLE {} IN SHARE MODE").format(table))
            query = sql.SQL("SELECT * FROM {}").format(table)
            params = ()
            if mode == "incremental" and last_ts is not None:
                query += sql.SQL(" WHERE updated_at > %s")
                params = (last_ts,)
            cursor.execute(query, params)
            columns = [column.name for column in cursor.description]
            types = {column.name: column.type_code for column in cursor.description}
            frame = pd.DataFrame.from_records(cursor.fetchall(), columns=columns)
        return frame, types
    finally:
        conn.close()


def load_to_bigquery(client, df, types, table_ref, mode):
    """Ładuje DataFrame do BigQuery.

    full_refresh -> WRITE_TRUNCATE (nadpisuje całą tabelę)
    incremental  -> WRITE_APPEND   (dopisuje nowe wiersze)
    """
    write_disposition = (
        bigquery.WriteDisposition.WRITE_TRUNCATE
        if mode == "full_refresh"
        else bigquery.WriteDisposition.WRITE_APPEND
    )
    # Typy PostgreSQL z kursora zapewniają schema również dla pustego źródła.
    type_map = {20: "INT64", 21: "INT64", 23: "INT64", 25: "STRING",
                1042: "STRING", 1043: "STRING", 1082: "DATE",
                1114: "TIMESTAMP", 1184: "TIMESTAMP", 1700: "NUMERIC"}
    schema = [bigquery.SchemaField(name, type_map[oid]) for name, oid in types.items()]
    job_config = bigquery.LoadJobConfig(write_disposition=write_disposition, schema=schema)
    job = client.load_table_from_dataframe(df, table_ref, job_config=job_config)
    job.result()  # czeka na zakończenie load jobu
    return job


def refresh_snapshot(client, frame, types, history):
    """Zastąp migawkę i dopisz do historii tylko brakujące wersje."""
    snapshot = history + "_snapshot"
    load_to_bigquery(client, frame, types, snapshot, "full_refresh")
    schema = client.get_table(snapshot).schema
    client.create_table(bigquery.Table(history, schema=schema), exists_ok=True)
    keys = ("zamowienie_id", "nr_pozycji") if SOURCE_TABLE == "pozycje_zamowienia" else ("id",)
    match = " AND ".join(f"h.{key} = s.{key}" for key in (*keys, "updated_at"))
    # Jawna kolejność kolumn odpowiada istniejącej tabeli docelowej.
    columns = ", ".join(f"s.`{field.name}`" for field in client.get_table(history).schema)
    query = f"""SELECT {columns} FROM `{snapshot}` s
                WHERE NOT EXISTS (SELECT 1 FROM `{history}` h WHERE {match})"""
    config = bigquery.QueryJobConfig(destination=history, write_disposition="WRITE_APPEND")
    client.query(query, job_config=config).result()
    print(f"Migawka: {snapshot}, liczba wierszy: {len(frame)}. Historia: {history}.")


def main():
    if LOAD_MODE not in {"incremental", "full_refresh"}:
        raise ValueError(f"Nieznany LOAD_MODE: {LOAD_MODE}")
    table_ref = f"{BQ_PROJECT_ID}.{BQ_DATASET}.{BQ_TABLE}"
    bq_client = bigquery.Client(project=BQ_PROJECT_ID, location=os.getenv("BQ_LOCATION"))

    last_ts = None
    if LOAD_MODE == "incremental":
        last_ts = get_last_loaded_timestamp(bq_client, table_ref)
        print(f"Ostatni załadowany timestamp w BigQuery: {last_ts}")

    df, types = extract_from_neon(LOAD_MODE, last_ts)
    print(f"Wyciągnięto {len(df)} wierszy z Neon (tabela źródłowa: {SOURCE_TABLE})")

    if df.empty and LOAD_MODE == "incremental" and last_ts is not None:
        print("Brak nowych danych do załadowania -- kończę.")
        return

    if LOAD_MODE == "full_refresh":
        refresh_snapshot(bq_client, df, types, table_ref)
        return

    job = load_to_bigquery(bq_client, df, types, table_ref, LOAD_MODE)
    print(f"Załadowano {job.output_rows} wierszy do {table_ref} (tryb: {LOAD_MODE})")


if __name__ == "__main__":
    main()
