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
	-- Se excluyen productos sin marca
    SELECT
        *,
        RANK() OVER (
            PARTITION BY producto_id      -- cada producto es su propio grupo
            ORDER BY precio_mediano       -- de más barata a más cara
        ) AS posicion
    FROM vw_mediana_producto_tienda
			WHERE producto_key NOT LIKE '%| S/m'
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
-- Consulta 3. Variación mensual de precios ("like-for-like")
-- Pregunta: ¿qué productos subieron más de precio el último mes?
-- (alimenta la página de Alertas del tablero)
--
-- Método (misma tienda contra sí misma):
--   1. Precio mediano de cada producto en cada tienda y mes.
--   2. LAG() trae el precio del mes anterior dentro de cada
--      combinación producto-tienda.
--   3. Variación % = (actual - anterior) / anterior * 100.
--
-- Por qué así: una primera versión comparaba la mediana de mercado
-- (todas las tiendas juntas) entre meses y sufría efecto composición:
-- si una tienda barata no registraba un producto en un mes, la
-- mediana subía sin que nadie cambiara su precio. Comparar cada
-- tienda consigo misma elimina ese efecto.
--
-- Filtros: es_nucleo (precio en los 6 meses y en >= 3 tiendas) y
-- en_comparacion (8 tiendas comparables).
--
-- Cautela: un alza fuerte puede ser el fin de una promoción del mes
-- anterior y no un aumento permanente. Para distinguirlo hay que ver
-- la serie completa de 6 meses (se revisa en el tablero).
--
-- Se guarda como VISTA porque la usan la consulta 3a (por tienda),
-- la 3b (por producto) y la página de Alertas de Power BI.
-- ------------------------------------------------------------
DROP VIEW IF EXISTS vw_variacion_mensual_tienda;

CREATE VIEW vw_variacion_mensual_tienda AS
WITH mensual AS (
    -- Paso 1: precio mediano por producto, tienda y mes.
    SELECT
        p.producto_id,
        p.producto_key,
        e.establecimiento_id,
        e.nombre_comercial,                           -- solo para mostrar
        DATE_TRUNC('month', f.fecha)::DATE  AS mes,   -- primer día del mes, sin hora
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
        e.establecimiento_id,
        e.nombre_comercial,
        DATE_TRUNC('month', f.fecha)::DATE
),

con_anterior AS (
    -- Paso 2: precio del mes anterior de la MISMA tienda.
    -- PARTITION BY producto + tienda: cada combinación es su propia
    -- serie de tiempo; sin esto, LAG mezclaría tiendas o productos.
    -- La identidad de la tienda es establecimiento_id, no su nombre.
    SELECT
        *,
        LAG(precio_mediano) OVER (
            PARTITION BY producto_id, establecimiento_id
            ORDER BY mes
        ) AS precio_mes_anterior
    FROM mensual
)

-- Paso 3: variación porcentual (NULL en el primer mes de cada serie).
SELECT
    producto_id,
    producto_key,
    establecimiento_id,
    nombre_comercial,
    mes,
    precio_mes_anterior,
    precio_mediano                                     AS precio_actual,
    ROUND((precio_mediano - precio_mes_anterior)
          / precio_mes_anterior * 100, 2)              AS variacion_pct
FROM con_anterior;


-- ------------------------------------------------------------
-- Consulta 3a. Mayores alzas por tienda en el último mes
-- Ejemplo de lectura: "Walmart subió la mantequilla Gloria 50 %".
-- MAX(mes) hace que la consulta se actualice sola al agregar meses.
-- Resultado 2026-12-25 (nov vs oct 2025): mayores alzas entre +47 % y
-- +65 %; la mantequilla Gloria 90 g subió de 20 a 30 pesos (+50 %) en
-- Walmart, Bodega Aurrera y City Market.
-- ------------------------------------------------------------
SELECT
    nombre_comercial,
    producto_key,
    mes,
    precio_mes_anterior,
    precio_actual,
    ROUND(variacion_pct, 1) AS variacion_pct
FROM vw_variacion_mensual_tienda
WHERE mes = (SELECT MAX(mes) FROM vw_variacion_mensual_tienda)
ORDER BY variacion_pct DESC NULLS LAST    -- mayores alzas primero; nulos al final
LIMIT 15;


-- ------------------------------------------------------------
-- Consulta 3b. Mayores alzas por producto (consenso entre tiendas)
-- Pregunta: ¿qué productos están subiendo en el mercado, no solo
-- en una tienda?
--
-- Para cada producto, resume las variaciones de las tiendas que lo
-- venden:
--   variacion_mediana_pct -> variación típica entre tiendas
--   tiendas_con_dato      -> cuántas tiendas tienen ambos meses
--   tiendas_que_subieron  -> cuántas subieron el precio (consenso)
--
-- HAVING COUNT(*) >= 2: se exige al menos 2 tiendas para hablar de
-- tendencia de mercado; con una sola tienda, el resultado ya aparece
-- en la consulta 3a.
-- ------------------------------------------------------------
SELECT
    producto_id,
    producto_key,
    CAST(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY variacion_pct) AS NUMERIC(10,1))
                                              AS variacion_mediana_pct,
    COUNT(*)                                  AS tiendas_con_dato,
    COUNT(*) FILTER (WHERE variacion_pct > 0) AS tiendas_que_subieron,
    COUNT(*) FILTER (WHERE variacion_pct < 0) AS tiendas_que_bajaron
FROM vw_variacion_mensual_tienda
WHERE mes = (SELECT MAX(mes) FROM vw_variacion_mensual_tienda)
  AND variacion_pct IS NOT NULL               -- solo tiendas con dato en ambos meses
GROUP BY
    producto_id,
    producto_key
HAVING COUNT(*) >= 2
ORDER BY variacion_mediana_pct DESC
LIMIT 15;




-- ------------------------------------------------------------
-- Consulta 4a. Productos donde una tienda cobra más de 15 %
-- sobre el precio de mercado
-- Pregunta: ¿en qué productos una tienda es mucho más cara que
-- el resto? (complementa la consulta 2: aquella mide frecuencia,
-- esta mide magnitud)
--
-- Definiciones:
--   precio de la tienda  -> mediana de 6 meses de ese producto en
--                           esa tienda (vista de la consulta 1)
--   precio de mercado    -> mediana de las medianas de las tiendas
--                           que venden el producto. Se usa la mediana
--                           de las medianas, y no la de todos los
--                           precios, para que cada tienda pese igual:
--                           si no, la tienda con más registros
--                           dominaría el "mercado".
--   brecha %             -> (precio tienda - precio mercado)
--                           / precio mercado * 100
--
-- Nota de lectura: con un número impar de tiendas, la mediana es
-- el valor central, así que una tienda siempre tiene brecha 0 %
-- (ella "es" el mercado).
-- ------------------------------------------------------------
WITH mercado AS (
    -- Precio de mercado por producto.
    -- La vista tiene una fila por producto y tienda, así que al
    -- agrupar por producto, COUNT(*) = número de tiendas que lo venden.
    SELECT
        producto_id,
        CAST(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY precio_mediano) AS NUMERIC(10,2))
                  AS precio_mercado,
        COUNT(*)  AS tiendas
    FROM vw_mediana_producto_tienda
    GROUP BY producto_id
)

SELECT
    v.cadena,
    v.direccion,                    -- una sola sucursal por cadena: se muestra cuál
    v.producto_key,
    v.precio_mediano                AS precio_tienda,
    m.precio_mercado,
    ROUND((v.precio_mediano - m.precio_mercado)
          / m.precio_mercado * 100, 1)   AS brecha_pct,
    m.tiendas
FROM vw_mediana_producto_tienda AS v
JOIN mercado AS m                   -- cada fila producto-tienda recibe el
    ON m.producto_id = v.producto_id --   precio de mercado de su producto
WHERE ((v.precio_mediano - m.precio_mercado) / m.precio_mercado * 100 > 15) AND v.producto_key NOT LIKE '%| S/m'
ORDER BY brecha_pct DESC;

-- ------------------------------------------------------------
-- Consulta 4b. ¿Qué tan cara es cada tienda frente al mercado?
-- Pregunta: en un producto típico, ¿cuánto cobra cada tienda por
-- encima (o por debajo) del precio de mercado?
--
-- Complementa la consulta 2: aquella mide FRECUENCIA (en cuántos
-- productos es la más barata); esta mide MAGNITUD (por cuánto).
--
-- Definiciones (iguales a la 4a):
--   precio de mercado -> mediana de las medianas de las tiendas
--                        (cada tienda pesa lo mismo)
--   brecha %          -> (precio tienda - precio mercado)
--                        / precio mercado * 100
--   brecha mediana    -> brecha del producto típico de la tienda;
--                        negativa = más barata que el mercado
--
-- Se excluyen productos sin marca (S/m): no son idénticos entre
-- tiendas (calidad y corte varían), así que su brecha mediría
-- diferencias de producto, no de precio.
-- ------------------------------------------------------------
WITH mercado AS (
    -- Precio de mercado por producto.
    -- La vista tiene una fila por producto y tienda, así que
    -- COUNT(*) por producto = número de tiendas que lo venden.
    SELECT
        producto_id,
        CAST(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY precio_mediano) AS NUMERIC(10,2))
                  AS precio_mercado,
        COUNT(*)  AS tiendas
    FROM vw_mediana_producto_tienda
    WHERE producto_key NOT LIKE '%| S/m'      -- sin productos sin marca
    GROUP BY producto_id
),

brechas AS (
    -- Brecha de cada tienda en cada producto, SIN redondear
    -- (el redondeo es solo para mostrar; aquí se usa para calcular).
    SELECT
        v.cadena,
        v.direccion,
        v.producto_id,
        (v.precio_mediano - m.precio_mercado)
            / m.precio_mercado * 100           AS brecha
    FROM vw_mediana_producto_tienda AS v
    JOIN mercado AS m
        ON m.producto_id = v.producto_id
    -- Los productos S/m ya no están en "mercado", así que el JOIN
    -- también los descarta aquí.
)

-- Resumen por tienda.
SELECT
    cadena,
    direccion,
    COUNT(*)                                       AS productos_comparados,

    -- Cifra principal: brecha del producto típico de la tienda.
    CAST(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY brecha) AS NUMERIC(10,1))
                                                   AS brecha_mediana_pct,

    COUNT(*) FILTER (WHERE brecha >  15)           AS productos_arriba_15,
    COUNT(*) FILTER (WHERE brecha < -15)           AS productos_abajo_15,

    -- Proporción de productos muy caros. Se repiten las expresiones
    -- porque un alias no se puede usar en el mismo SELECT donde se crea.
    -- 100.0 (con decimal) fuerza una división decimal.
    ROUND(COUNT(*) FILTER (WHERE brecha > 15) * 100.0 / COUNT(*), 1)
                                                   AS pct_arriba_15
FROM brechas
GROUP BY cadena, direccion
ORDER BY brecha_mediana_pct DESC;                  -- la más cara primero


-- Verificación de la consulta 4b
-- Esperado: 3,940 (mismas comparaciones que el ranking sin S/m).
WITH mercado AS (
    SELECT producto_id
    FROM vw_mediana_producto_tienda
    WHERE producto_key NOT LIKE '%| S/m'
    GROUP BY producto_id
)
SELECT COUNT(*) AS total_comparados
FROM vw_mediana_producto_tienda AS v
JOIN mercado AS m
    ON m.producto_id = v.producto_id;


-- ------------------------------------------------------------
-- Consulta 5. Costo de la canasta PACIC por tienda y mes
-- Pregunta: ¿cuánto cuesta la canasta PACIC (24 productos) en cada
-- tienda y cómo cambia mes a mes?
--
-- Método:
--   1. Para cada tienda, mes y producto genérico (Aceite, Atún...),
--      se toma el precio de la OPCIÓN MÁS BARATA registrada (MIN):
--      lo que pagaría un cliente que elige la versión más económica.
--   2. Se suman los 24 productos.
--
-- Por qué por producto genérico y no por presentación: no existe
-- una canasta fija de presentaciones idénticas en las 5 tiendas
-- (diagnóstico A6); los empacados se cumplen con la marca propia
-- de cada cadena.
--
-- Regla: una tienda entra a un mes solo si tiene los 24 productos
-- (HAVING COUNT(*) = 24). No se imputan precios faltantes.
--
-- Filtros: catálogo Pacic y tiendas comparables. NO se aplican
-- es_nucleo ni la exclusión de productos sin marca: la canasta usa
-- sus 24 productos tal como los define PROFECO (varios son genéricos
-- a granel, como jitomate o carne).
--
-- Cautelas:
--   - No es el costo oficial de PROFECO (calculado para una familia
--     de cuatro con sus propias cantidades); no se compara con el
--     tope de 910 pesos. Sirve para comparar tiendas entre sí.
--   - Un mismo producto puede variar algo de tamaño entre tiendas
--     (por ejemplo, aceite de 850 a 946 ml).
--
-- Resultado 2026-12-26: 29 filas (5 tiendas x 6 meses, menos
-- Bodega Aurrera en junio, con 23 de 24). Costos de 613.90 a
-- 710.25 pesos; la tienda más cara de cada mes cuesta entre
-- 70 y 92 pesos (11 % a 15 %) más que la más barata.
-- ------------------------------------------------------------
WITH producto_mes AS (
    -- Paso 1: precio de la opción más barata de cada producto
    -- genérico, por tienda y mes.
    SELECT
        c.nombre                            AS cadena,
        e.direccion,
        DATE_TRUNC('month', f.fecha)::DATE  AS mes,   -- primer día del mes, sin hora
        p.producto,                                   -- nombre genérico, no la llave
        MIN(f.precio)                       AS precio_minimo
    FROM fact_precio AS f
    JOIN dim_producto AS p
        ON p.producto_id = f.producto_id
    JOIN dim_establecimiento AS e
        ON e.establecimiento_id = f.establecimiento_id
    JOIN dim_cadena AS c
        ON c.cadena_id = e.cadena_id
    WHERE f.catalogo = 'Pacic'
      AND c.en_comparacion
    GROUP BY
        c.nombre,
        e.direccion,
        DATE_TRUNC('month', f.fecha)::DATE,
        p.producto
)

-- Paso 2: costo de la canasta por tienda y mes.
SELECT
    cadena,
    direccion,
    mes,
    SUM(precio_minimo)  AS costo_canasta,
    COUNT(*)            AS n_productos    -- una fila por producto genérico
FROM producto_mes
GROUP BY
    cadena,
    direccion,
    mes
HAVING COUNT(*) = 24                      -- solo meses con la canasta completa
ORDER BY
    mes,
    costo_canasta;                        -- la más barata primero en cada mes



--Consulta 5 como vw:

DROP VIEW IF EXISTS vw_canasta_pacic;

CREATE VIEW  vw_canasta_pacic AS
WITH producto_mes AS (
    -- Paso 1: precio de la opción más barata de cada producto
    -- genérico, por tienda y mes.
    SELECT
        c.nombre                            AS cadena,
        e.direccion,
        DATE_TRUNC('month', f.fecha)::DATE  AS mes,   -- primer día del mes, sin hora
        p.producto,                                   -- nombre genérico, no la llave
		e.establecimiento_id,
        MIN(f.precio)                       AS precio_minimo
    FROM fact_precio AS f
    JOIN dim_producto AS p
        ON p.producto_id = f.producto_id
    JOIN dim_establecimiento AS e
        ON e.establecimiento_id = f.establecimiento_id
    JOIN dim_cadena AS c
        ON c.cadena_id = e.cadena_id
    WHERE f.catalogo = 'Pacic'
      AND c.en_comparacion
    GROUP BY
        c.nombre,
        e.direccion,
        DATE_TRUNC('month', f.fecha)::DATE,
        p.producto,
		e.establecimiento_id
)

-- Paso 2: costo de la canasta por tienda y mes.
SELECT
    cadena,
	establecimiento_id,
    direccion,
    mes,
    SUM(precio_minimo)  AS costo_canasta,
    COUNT(*)            AS n_productos    -- una fila por producto genérico
FROM producto_mes
GROUP BY
    cadena,
	establecimiento_id,
    direccion,
    mes
HAVING COUNT(*) = 24;                      -- solo meses con la canasta completa

