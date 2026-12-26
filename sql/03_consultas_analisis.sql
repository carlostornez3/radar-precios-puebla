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



-- ------------------------------------------------------------
-- Consulta 2. Ranking de tiendas: ¿cuál es la más barata en más productos?
-- Pregunta: ¿qué tienda conviene más como referencia de precio bajo?
--
-- Parte de la vista de la consulta 1 (precio mediano por producto
-- y tienda) y, dentro de cada producto, ordena las tiendas del
-- precio más bajo al más alto.
--
-- Decisiones:
--   RANK() y no ROW_NUMBER(): si dos tiendas empatan como las más
--     baratas, las dos reciben la posición 1 (las dos "ganan").
--   Porcentaje y no solo conteo: cada tienda se compara en un número
--     distinto de productos; el porcentaje evita que gane la que
--     simplemente aparece en más productos.
-- ------------------------------------------------------------
WITH ranking AS (
    -- Posición de cada tienda dentro de cada producto (1 = más barata).
    -- Función de ventana: no colapsa filas; agrega una columna nueva.
    -- Va en una CTE porque las funciones de ventana se calculan
    -- después del WHERE y del GROUP BY, así que no se puede agrupar
    -- sobre "posicion" en la misma consulta donde se crea.
    SELECT
        *,
        RANK() OVER (
            PARTITION BY producto_id      -- cada producto es su propio grupo
            ORDER BY precio_mediano       -- de más barata a más cara
        ) AS posicion
    FROM vw_mediana_producto_tienda
),

resumen AS (
    -- Conteos por tienda.
    SELECT
        cadena,
        direccion,
        COUNT(*)                               AS productos_comparados,
        COUNT(*) FILTER (WHERE posicion = 1)   AS veces_mas_barata
    FROM ranking
    GROUP BY cadena, direccion
)

-- Consulta final: aquí los alias de "resumen" ya existen como columnas,
-- así que se pueden usar para calcular el porcentaje.
SELECT
    cadena,
    direccion,
    productos_comparados,
    veces_mas_barata,
    ROUND(veces_mas_barata * 100.0 / productos_comparados, 1) AS pct_mas_barata
FROM resumen
ORDER BY pct_mas_barata DESC;


-- Verificación de la consulta 2
-- Esperado: total_comparados = 4,140 (filas de la vista)
--           total_ganadores >= 843 (cada producto tiene al menos
--           una tienda en la posición 1; los empates suman extras)
WITH ranking AS (
    SELECT
        RANK() OVER (PARTITION BY producto_id ORDER BY precio_mediano) AS posicion
    FROM vw_mediana_producto_tienda
)
SELECT
    COUNT(*)                             AS total_comparados,
    COUNT(*) FILTER (WHERE posicion = 1) AS total_ganadores
FROM ranking;


-- ------------------------------------------------------------
-- Consulta 3. Productos con mayor alza de precio el último mes
-- Pregunta: ¿qué productos subieron más de precio recientemente?
-- (útil para la página de Alertas del tablero)
--
-- Método:
--   1. Precio mediano de mercado de cada producto en cada mes
--      (mediana de todos sus precios en las tiendas comparables).
--   2. LAG() trae el precio del mes anterior dentro de cada producto.
--   3. Variación % = (actual - anterior) / anterior * 100.
--
-- Filtros: es_nucleo (productos con precio en los 6 meses y en
-- >= 3 tiendas) y en_comparacion (8 tiendas comparables).
--
-- Cautela (efecto composición): la mediana mensual mezcla tiendas.
-- Si en un mes una tienda barata no registró un producto, la mediana
-- puede subir sin que ninguna tienda haya subido su precio.
-- ------------------------------------------------------------
WITH mensual AS (
    -- Precio mediano de mercado por producto y mes.
    SELECT
        p.producto_id,
        p.producto_key,
        DATE_TRUNC('month', f.fecha)::DATE AS mes,   -- primer día del mes, sin hora
        CAST(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY f.precio) AS NUMERIC(10,2))
                                           AS precio_mediano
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
        DATE_TRUNC('month', f.fecha)::DATE
),

variacion AS (
    -- LAG() devuelve el valor de la fila anterior dentro de cada
    -- producto, ordenado por mes. En el primer mes devuelve NULL.
    SELECT
        *,
        LAG(precio_mediano) OVER (
            PARTITION BY producto_id
            ORDER BY mes
        ) AS precio_mes_anterior
    FROM mensual
)

-- Consulta final: solo el último mes disponible y las 15 mayores alzas.
-- MAX(mes) hace que la consulta se actualice sola al agregar meses.
SELECT
    producto_key,
    mes,
    precio_mes_anterior,
    precio_mediano                                       AS precio_actual,
    ROUND((precio_mediano - precio_mes_anterior)
          / precio_mes_anterior * 100, 1)                AS variacion_pct
FROM variacion
WHERE mes = (SELECT MAX(mes) FROM mensual)
ORDER BY variacion_pct DESC NULLS LAST   -- mayores alzas primero; nulos al final
LIMIT 15;
