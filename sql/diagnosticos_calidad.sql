-- ============================================================
-- diagnosticos_calidad.sql
-- Revisión de calidad de stg_precios antes de poblar el modelo.
-- Objetivo: confirmar que cada producto y cada tienda tienen una
-- sola versión, para no violar las restricciones UNIQUE de
-- dim_producto y dim_establecimiento.
-- Este archivo solo LEE datos; no modifica nada.
-- ============================================================


-- ------------------------------------------------------------
-- A1. Productos con más de una categoría
-- Si un producto_key aparece con dos categorías distintas,
-- dim_producto tendría dos filas con la misma llave.
-- Nota: COUNT(DISTINCT) ignora los NULL; la prueba A3 los cubre.
-- Resultado 2026-12-21: 0 filas
-- ------------------------------------------------------------
SELECT
    producto_key,
    COUNT(DISTINCT categoria) AS num_categorias
FROM stg_precios
GROUP BY producto_key
HAVING COUNT(DISTINCT categoria) > 1;


-- ------------------------------------------------------------
-- A2. Tiendas con más de un giro, municipio o coordenada
-- Una tienda se identifica por (cadena, nombre comercial, dirección).
-- Si esa combinación aparece con atributos distintos, dim_establecimiento
-- tendría dos filas para la misma tienda.
-- Nota: COUNT(DISTINCT) ignora los NULL; la prueba A4 los cubre.
-- Resultado 2026-12-21: 0 filas
-- ------------------------------------------------------------
SELECT
    cadena_comercial,
    nombre_comercial,
    direccion,
    COUNT(DISTINCT giro)      AS num_giros,
    COUNT(DISTINCT municipio) AS num_municipios,
    COUNT(DISTINCT latitud)   AS num_latitudes,
    COUNT(DISTINCT longitud)  AS num_longitudes
FROM stg_precios
GROUP BY cadena_comercial, nombre_comercial, direccion
HAVING COUNT(DISTINCT giro)      > 1
    OR COUNT(DISTINCT municipio) > 1
    OR COUNT(DISTINCT latitud)   > 1
    OR COUNT(DISTINCT longitud)  > 1;


-- ------------------------------------------------------------
-- A3. Prueba definitiva de productos (incluye NULL)
-- Compara cuántas llaves hay contra cuántas versiones completas
-- del producto hay. SELECT DISTINCT sí trata los NULL como un valor,
-- así que si un producto tuviera la categoría vacía en algunas filas,
-- aquí saldría una versión extra.
-- Si ambos números coinciden, cada llave tiene una sola versión.
-- Resultado 2026-12-22: 1,279 = 1,279 ✔
-- ------------------------------------------------------------
SELECT
    (SELECT COUNT(DISTINCT producto_key)
     FROM stg_precios) AS llaves_distintas,

    (SELECT COUNT(*)
     FROM (SELECT DISTINCT producto_key, producto, presentacion, marca, categoria
           FROM stg_precios) AS t) AS versiones_distintas;


-- ------------------------------------------------------------
-- A4. Prueba definitiva de tiendas (incluye NULL)
-- Igual que A3, pero la llave tiene tres columnas, así que no se
-- puede usar COUNT(DISTINCT ...) directamente: se cuenta con una
-- subconsulta SELECT DISTINCT para cada lado.
-- Si ambos números coinciden, cada tienda tiene una sola versión.
-- Resultado 2026-12-22: ______ = ______
-- ------------------------------------------------------------
SELECT
    (SELECT COUNT(*)
     FROM (SELECT DISTINCT cadena_comercial, nombre_comercial, direccion
           FROM stg_precios) AS t1) AS tiendas_distintas,

    (SELECT COUNT(*)
     FROM (SELECT DISTINCT cadena_comercial, nombre_comercial, direccion,
                           giro, municipio, latitud, longitud
           FROM stg_precios) AS t2) AS versiones_distintas;


-- ------------------------------------------------------------
-- A5. Tiendas monitoreadas por cadena
-- Cuenta cuántas tiendas físicas tiene cada cadena en el modelo.
-- Define qué tan generalizable es cada comparación: con una sola
-- tienda, el "precio de la cadena" es en realidad el precio de
-- esa sucursal.
-- Corre sobre el modelo (requiere 02_poblar_modelo.sql).
--
-- Resultado 2026-12-24:
--   Las 8 cadenas comparables tienen 1 tienda cada una.
--   Tortillerias Tradicionales: 16 negocios; Panaderias Tradicionales: 2.
-- Implicación: las comparaciones son entre 8 sucursales, no entre
-- cadenas completas (va en Limitaciones del README).
-- ------------------------------------------------------------
SELECT
    c.nombre  AS nombre,
    COUNT(*)  AS num_tiendas      -- filas por grupo = tiendas por cadena
FROM dim_establecimiento AS e
JOIN dim_cadena AS c
    ON c.cadena_id = e.cadena_id  -- traduce cadena_id a su nombre
GROUP BY c.nombre                 -- un grupo por cadena
ORDER BY num_tiendas DESC;        -- las de más tiendas primero