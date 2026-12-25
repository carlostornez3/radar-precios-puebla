-- ============================================================
-- 03_consultas_analisis.sql
-- Consultas de análisis sobre el esquema estrella para responder
-- las preguntas de negocio del minisúper.
-- Requiere: 01_schema.sql, carga de staging y 02_poblar_modelo.sql.
-- ============================================================


-- ------------------------------------------------------------
-- Consulta 1. Precio mediano de cada producto en cada tienda
-- Pregunta: ¿cuál es el precio típico de cada producto en cada tienda?
--
-- Se guarda como VISTA porque las consultas 2 y 4 parten de este
-- resultado; así no se repiten los JOIN ni el cálculo.
--
-- Filtros:
--   es_nucleo       -> solo productos con datos suficientes
--                      (>= 3 tiendas comparables y 6 meses)
--   en_comparacion  -> solo las 8 tiendas comparables
--
-- Se usa la mediana y no el promedio porque no se deja jalar
-- por precios atípicos.
-- n_precios indica cuántas observaciones respaldan cada mediana.
--
-- Resultado 2026-12-24: 4,140 filas (843 productos en ~4.9 tiendas
-- en promedio).
-- ------------------------------------------------------------
DROP VIEW IF EXISTS vw_mediana_producto_tienda;

CREATE VIEW vw_mediana_producto_tienda AS
SELECT
    -- Identificación de la fila
    p.producto_id,
    p.producto_key,
    p.producto,
    c.nombre     AS cadena,
    e.direccion,

    -- Métricas
    -- PERCENTILE_CONT(0.5) = percentil 50 = mediana; devuelve un float,
    -- así que se convierte a NUMERIC(10,2) para manejarlo como dinero.
    CAST(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY f.precio) AS NUMERIC(10,2))
                 AS precio_mediano,
    COUNT(*)     AS n_precios
FROM fact_precio AS f
JOIN dim_producto AS p
    ON p.producto_id = f.producto_id
JOIN dim_establecimiento AS e
    ON e.establecimiento_id = f.establecimiento_id
JOIN dim_cadena AS c
    ON c.cadena_id = e.cadena_id
WHERE p.es_nucleo
  AND c.en_comparacion
GROUP BY
    p.producto_id,
    p.producto_key,
    p.producto,
    c.nombre,
    e.direccion;


-- Verificación: número de filas (esperado entre 843 x 3 y 843 x 8).
SELECT COUNT(*) AS filas FROM vw_mediana_producto_tienda;

-- Muestra ordenada para revisión visual.
SELECT *
FROM vw_mediana_producto_tienda
ORDER BY producto_key, precio_mediano
LIMIT 20;