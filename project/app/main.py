"""Small data API: the kind of service people ship in a Python container."""
import io

import numpy as np
import pandas as pd
import pyarrow as pa
import pyarrow.parquet as pq
from fastapi import FastAPI

app = FastAPI()

rng = np.random.default_rng(42)
SALES = pd.DataFrame(
    {
        "region": rng.choice(["north", "south", "east", "west"], 100_000),
        "amount": rng.uniform(1, 500, 100_000).round(2),
    }
)


@app.get("/health")
def health():
    return {"ok": True}


@app.get("/totals")
def totals():
    return SALES.groupby("region")["amount"].sum().round(2).to_dict()


@app.get("/parquet-size")
def parquet_size():
    buf = io.BytesIO()
    pq.write_table(pa.Table.from_pandas(SALES), buf)
    return {"bytes": buf.tell()}
