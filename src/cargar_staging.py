from pathlib import Path 
from dotenv import load_dotenv
import os
from sqlalchemy import create_engine, text
from sqlalchemy.engine import URL
import pandas as pd


RUTA_PARQUET = Path(__file__).resolve().parent.parent/"data"/"interim"/"qqp_puebla_mvp_6m.parquet"
RUTA_ENV = Path(__file__).resolve().parent.parent/".env"

def crear_conexion():
    load_dotenv(RUTA_ENV)
    user = os.getenv("DB_USER")
    password = os.getenv("DB_PASSWORD")
    host = os.getenv("DB_HOST")
    port = int(os.getenv("DB_PORT"))
    name = os.getenv("DB_NAME")
    url = URL.create(
        drivername = "postgresql+psycopg",
        username = user,
        password = password,
        host = host,
        port = port,
        database = name
    )
    engine = create_engine(url)
    return engine

if __name__ == "__main__":
    engine = crear_conexion()
    df_parquet = pd.read_parquet(RUTA_PARQUET)
    with engine.begin() as conn:
        conn.execute(text("TRUNCATE stg_precios"))
        filas_insertadas = df_parquet.to_sql(name="stg_precios", con=conn, if_exists="append",index=False, chunksize=1000, method="multi")

    print(pd.read_sql("SELECT COUNT(*) FROM stg_precios", engine))