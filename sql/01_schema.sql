DROP TABLE IF EXISTS
    fact_precio,
    dim_establecimiento,
    dim_producto,
    dim_categoria,
    dim_cadena,
    stg_precios; 

CREATE TABLE stg_precios (
    producto          TEXT,
    presentacion      TEXT,
    marca             TEXT,
    categoria         TEXT,
    catalogo          TEXT,
    precio            NUMERIC(10,2),
    fecha_registro    TIMESTAMP,
    cadena_comercial  TEXT,
    giro              TEXT,
    nombre_comercial  TEXT,
    direccion         TEXT,
    municipio         TEXT,
    latitud           DOUBLE PRECISION,
    longitud          DOUBLE PRECISION,
    producto_key      TEXT,
    archivo_origen    TEXT
);

CREATE TABLE dim_cadena (
	cadena_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	nombre TEXT NOT NULL UNIQUE,
	en_comparacion BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE dim_categoria (
categoria_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
nombre TEXT NOT NULL UNIQUE
);

CREATE TABLE dim_producto(
producto_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
producto_key TEXT NOT NULL UNIQUE,
producto TEXT,
presentacion TEXT,
marca TEXT,
categoria_id INTEGER REFERENCES dim_categoria(categoria_id),
es_nucleo BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE TABLE dim_establecimiento(
establecimiento_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
cadena_id INTEGER NOT NULL REFERENCES dim_cadena(cadena_id),
nombre_comercial TEXT,
giro TEXT,
direccion TEXT,
municipio TEXT,
latitud DOUBLE PRECISION,
longitud DOUBLE PRECISION,
 UNIQUE NULLS NOT DISTINCT (cadena_id, nombre_comercial, direccion)
);
CREATE TABLE fact_precio(
precio_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
fecha DATE NOT NULL,
producto_id INTEGER NOT NULL REFERENCES dim_producto(producto_id),
establecimiento_id INTEGER NOT NULL REFERENCES dim_establecimiento(establecimiento_id),
catalogo TEXT NOT NULL CHECK (catalogo IN ('Basicos','Pacic')),
precio NUMERIC(10,2) NOT NULL CHECK (precio>0),
archivo_origen TEXT
);
CREATE INDEX fact_index on fact_precio(producto_id);
CREATE INDEX precio_index on fact_precio(establecimiento_id);
CREATE INDEX fecha_index on fact_precio(fecha);