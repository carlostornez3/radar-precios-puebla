import pandas as pd
from pathlib import Path
RUTA_RAW = Path(__file__).resolve().parent.parent/"data"/"raw"
RUTA_SALIDA = Path(__file__).resolve().parent.parent/"data"/"interim"
CATALOGOS= ["Basicos", "Pacic"]
def preparar_archivo(ruta):
    puebla=[]
    chunksize=1000000
    for chunk in pd.read_csv(ruta, chunksize=chunksize):
        puebla.append(chunk[chunk["estado"]=="Puebla"])
    puebla_df=pd.concat(puebla, ignore_index=True)
    puebla_df["fecha_registro"]=pd.to_datetime(puebla_df["fecha_registro"],yearfirst=True, errors="coerce")
    puebla_df.drop(columns="estado", inplace=True)
    puebla_df = puebla_df[puebla_df["catalogo"].isin(CATALOGOS)]
    puebla_df = puebla_df.sort_values("catalogo", ascending=False)
    puebla_df.drop_duplicates(subset=puebla_df.columns.drop("catalogo"), inplace=True)
    cols = ["producto", "presentacion", "marca"]
    # Paso a texto plano; los nulos se vuelven "SIN_DATO" para que no se pierdan ni se mezclen
    partes = puebla_df[cols].astype(object).fillna("SIN_DATO").astype(str)
    partes = partes.apply(lambda s: s.str.strip())  # quita espacios sobrantes al inicio y al final
    puebla_df["producto_key"] = partes["producto"] + " | " + partes["presentacion"] + " | " + partes["marca"]
    puebla_df["archivo_origen"]=ruta.name
    return puebla_df

def preparar_todo():
    dataframes=[]
    for archivo in sorted(RUTA_RAW.glob("*.csv")):
        dataframes.append(preparar_archivo(archivo))

    
    df = pd.concat(dataframes, ignore_index=True)
    cols_dup = df.columns.drop(["archivo_origen", "catalogo", "producto_key"], errors="ignore")
    df = df.sort_values("catalogo", ascending=False)
    df.drop_duplicates(subset=cols_dup, inplace=True)
    
    for column in ["cadena_comercial","municipio", "categoria", "marca"]:
        df[column]=df[column].astype("category")
        # Columnas que definen un registro único (sin las que agregaste o derivaste)
    
    
    # 1. Hay datos
    assert len(df) > 0, "El DataFrame está vacío: ¿el glob encontró archivos?"
    
    # 2. Cero duplicados
    n_dup = df.duplicated(subset=cols_dup).sum()
    assert n_dup == 0, f"Hay {n_dup} filas duplicadas"
    
    # 3. Solo los catálogos del MVP
    assert df["catalogo"].isin(CATALOGOS).all(), \
        f"Catálogos inesperados: {set(df['catalogo'].unique()) - set(CATALOGOS)}"
    
    # 4. Fechas válidas
    n_nat = df["fecha_registro"].isna().sum()
    assert n_nat == 0, f"Hay {n_nat} fechas nulas"
    
    # 5. Precios positivos
    n_malos = (df["precio"] <= 0).sum()
    assert n_malos == 0, f"Hay {n_malos} precios <= 0"
    
    # 6. Canasta PACIC completa
    n_pacic = df.loc[df["catalogo"] == "Pacic", "producto"].nunique()
    assert n_pacic == 24, f"La canasta PACIC tiene {n_pacic} productos, se esperaban 24"
    return df

if __name__ == "__main__":
    puebla_df = preparar_todo()
    RUTA_SALIDA.mkdir(parents=True, exist_ok=True)
    puebla_df.to_parquet(RUTA_SALIDA/"qqp_puebla_mvp_6m.parquet", index=False)
    print("=" * 50)
    print("RESUMEN DE LA PREPARACIÓN")
    print("=" * 50)
    print(f"Filas totales: {len(puebla_df):,}")
    print(f"Rango de fechas: {puebla_df['fecha_registro'].min():%Y-%m-%d} "
          f"a {puebla_df['fecha_registro'].max():%Y-%m-%d}")
    print(f"Productos distintos: {puebla_df['producto_key'].nunique():,}")
    print(f"Cadenas distintas: {puebla_df['cadena_comercial'].nunique()}")

    print("\nFilas por catálogo:")
    print(puebla_df["catalogo"].value_counts().to_string())

    print("\nFilas por archivo de origen:")
    print(puebla_df["archivo_origen"].value_counts().sort_index().to_string())

    print("\nFilas por mes:")
    print(puebla_df["fecha_registro"].dt.to_period("M").value_counts().sort_index().to_string())
    