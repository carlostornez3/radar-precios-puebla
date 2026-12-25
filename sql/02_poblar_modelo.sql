-- ============================================================
-- 02_poblar_modelo.sql
-- Reparte los datos planos de stg_precios en el esquema estrella:
-- 4 dimensiones (cadena, categoría, producto, establecimiento)
-- y la tabla de hechos (fact_precio).
--
-- Requisitos: haber corrido 01_schema.sql y cargado stg_precios
-- con src/cargar_staging.py.
-- Se puede correr varias veces: vacía el modelo antes de llenarlo.
-- ============================================================


-- Todo va en una transacción: si cualquier paso falla, se deshace
-- todo y el modelo queda como estaba. Si algo truena, ejecuta
-- ROLLBACK; antes de volver a correr el archivo.
BEGIN;


-- ------------------------------------------------------------
-- 1. Vaciar el modelo
-- RESTART IDENTITY reinicia los IDs autogenerados en 1.
-- CASCADE vacía también las tablas que dependen de estas.
-- stg_precios NO se vacía: es la fuente de este proceso.
-- ------------------------------------------------------------
TRUNCATE dim_cadena, dim_categoria, dim_producto, dim_establecimiento, fact_precio
    RESTART IDENTITY CASCADE;


-- ------------------------------------------------------------
-- 2. dim_cadena: una fila por cadena comercial
-- en_comparacion toma TRUE por defecto (definido en el esquema).
-- ------------------------------------------------------------
INSERT INTO dim_cadena (nombre)
SELECT DISTINCT cadena_comercial
FROM stg_precios;


-- ------------------------------------------------------------
-- 3. Excluir de las comparaciones a los negocios tradicionales
-- No son cadenas comparables (venden 1 y 2 productos). Sus datos
-- se conservan, pero las consultas y el tablero los filtran con
-- en_comparacion. Verificar en Messages: debe decir UPDATE 2.
-- ------------------------------------------------------------
UPDATE dim_cadena
SET en_comparacion = FALSE
WHERE nombre IN ('Tortillerias Tradicionales', 'Panaderias Tradicionales');


-- ------------------------------------------------------------
-- 4. dim_categoria: una fila por categoría de producto
-- ------------------------------------------------------------
INSERT INTO dim_categoria (nombre)
SELECT DISTINCT categoria
FROM stg_precios
WHERE categoria IS NOT NULL;


-- ------------------------------------------------------------
-- 5. dim_producto: un producto por producto_key, con su categoria_id
-- El JOIN traduce el nombre de la categoría a su ID numérico.
-- LEFT JOIN conserva el producto aunque no tuviera categoría.
-- Diagnóstico A3 confirmó: una sola versión por llave (1,279).
-- ------------------------------------------------------------
INSERT INTO dim_producto (producto_key, producto, presentacion, marca, categoria_id)
SELECT DISTINCT
    s.producto_key,
    s.producto,
    s.presentacion,
    s.marca,
    c.categoria_id
FROM stg_precios AS s
LEFT JOIN dim_categoria AS c
    ON c.nombre = s.categoria;


-- ------------------------------------------------------------
-- 6. dim_establecimiento: una fila por tienda física, con su cadena_id
-- Una tienda se identifica por (cadena, nombre comercial, dirección).
-- Diagnóstico A4 confirmó: una sola versión por tienda (26).
-- ------------------------------------------------------------
INSERT INTO dim_establecimiento
    (nombre_comercial, cadena_id, giro, direccion, municipio, longitud, latitud)
SELECT DISTINCT
    s.nombre_comercial,
    c.cadena_id,
    s.giro,
    s.direccion,
    s.municipio,
    s.longitud,
    s.latitud
FROM stg_precios AS s
LEFT JOIN dim_cadena AS c
    ON c.nombre = s.cadena_comercial;


-- ------------------------------------------------------------
-- 7. fact_precio: una fila por cada precio registrado
-- Sin DISTINCT: cada fila de staging es una medición y entra tal cual.
-- Los JOIN traducen textos a IDs:
--   producto_key            -> producto_id
--   nombre de cadena        -> cadena_id (paso intermedio)
--   cadena + nombre + dirección -> establecimiento_id
-- IS NOT DISTINCT FROM compara tratando NULL = NULL como verdadero;
-- con "=" se perderían en silencio las tiendas con campos vacíos.
-- Si algún JOIN no encontrara coincidencia, el ID quedaría NULL,
-- la restricción NOT NULL fallaría y la transacción se desharía.
-- ------------------------------------------------------------
INSERT INTO fact_precio (fecha, producto_id, establecimiento_id, catalogo, precio, archivo_origen)
SELECT
    s.fecha_registro::DATE,      -- TIMESTAMP -> DATE (la hora no aporta)
    p.producto_id,
    e.establecimiento_id,
    s.catalogo,
    s.precio,
    s.archivo_origen
FROM stg_precios AS s
LEFT JOIN dim_producto AS p
    ON p.producto_key = s.producto_key
LEFT JOIN dim_cadena AS c
    ON c.nombre = s.cadena_comercial
LEFT JOIN dim_establecimiento AS e
    ON  e.cadena_id = c.cadena_id
    AND e.nombre_comercial IS NOT DISTINCT FROM s.nombre_comercial
    AND e.direccion        IS NOT DISTINCT FROM s.direccion;

UPDATE dim_producto SET es_nucleo=TRUE
WHERE producto_id in (
SELECT f.producto_id FROM fact_precio as f
JOIN dim_establecimiento as e
ON f.establecimiento_id=e.establecimiento_id
JOIN dim_cadena as c
ON c.cadena_id = e.cadena_id
WHERE c.en_comparacion=TRUE
GROUP BY f.producto_id
HAVING COUNT(DISTINCT e.establecimiento_id) >=3 AND COUNT(DISTINCT DATE_TRUNC('month',f.fecha))=6
);
-- Confirmar todos los cambios.
COMMIT;


-- ------------------------------------------------------------
-- 8. Verificación (fuera de la transacción)
-- Valores esperados: 10 cadenas, 1,279 productos, 26 tiendas,
-- 89,094 precios (= filas de stg_precios).
-- Si fact_precio da menos: algún JOIN perdió filas.
-- Si da más: algún JOIN duplicó filas.
-- ------------------------------------------------------------
SELECT
    (SELECT COUNT(*) FROM dim_cadena)          AS cadenas,
    (SELECT COUNT(*) FROM dim_cadena
     WHERE en_comparacion)                     AS cadenas_comparables,
    (SELECT COUNT(*) FROM dim_categoria)       AS categorias,
    (SELECT COUNT(*) FROM dim_producto)        AS productos,
    (SELECT COUNT(*) FROM dim_establecimiento) AS tiendas,
    (SELECT COUNT(*) FROM fact_precio)         AS precios,
    (SELECT COUNT(*) FROM stg_precios)         AS precios_staging,
	(SELECT COUNT(*) FROM dim_producto WHERE es_nucleo=TRUE) AS productos_nucleo;
