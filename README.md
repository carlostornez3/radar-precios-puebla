# Radar de precios para minisúper en Puebla

> **Caso simulado con datos públicos.** No existe un cliente real: el proyecto plantea la pregunta que se haría el dueño de un minisúper en Puebla y la responde con datos abiertos de PROFECO.

**Estado:** terminado. Proceso en Python, modelo y consultas en PostgreSQL, índice de precios con regresión y tablero de 4 páginas en Power BI.

---

## Pregunta de negocio

**¿Cuál es el rango de precio competitivo en Puebla para los productos de mayor venta, y qué tienda marca el precio más bajo?**

### Quién usaría el resultado y para qué

El dueño o encargado de compras de un minisúper o tienda de abarrotes en Puebla, para:

- **Fijar precios:** saber si su lista está por encima o por debajo del rango del mercado en cada producto.
- **Elegir productos "gancho":** identificar artículos en los que vale la pena ser el más barato para atraer clientes.
- **Reabastecerse de urgencia:** saber qué tienda vende más barato cuando necesita comprar al menudeo.
- **Seguir la canasta básica:** comparar entre tiendas, mes a mes, el costo de la canasta PACIC (24 productos).

---

## Tablero

Tablero de 4 páginas en Power BI. Versión completa en PDF: [`powerbi/radar_precios.pdf`](powerbi/radar_precios.pdf).

**Resumen:** índice de precios por tienda frente a Wal-mart, costo de la canasta PACIC por mes y hallazgos clave.

![Página Resumen del tablero](docs/img/resumen.png)

**Tiendas:** brecha del producto típico de cada tienda contra el precio de mercado, con filtro por categoría.

![Página Tiendas del tablero](docs/img/tiendas.png)

**Producto:** precio de un producto en cada tienda frente al precio de mercado y su evolución mes a mes.

![Página Producto del tablero](docs/img/producto.png)

**Alertas:** productos que más subieron en el último mes y alzas o bajas de 15 % o más en cada tienda, con la serie completa para distinguir un alza real del fin de una promoción.

![Página Alertas del tablero](docs/img/alertas.png)

---

## Datos

| Campo | Valor |
|---|---|
| Fuente | PROFECO, programa *Quién es Quién en los Precios* (QQP) |
| Portal | [datos.gob.mx · Programa Quién es quién en los precios (2025)](https://www.datos.gob.mx/dataset/programa_quien_es_quien_precios_2025) |
| Licencia | Creative Commons Atribución 4.0 (CC BY 4.0) |
| Periodo | 2 de junio al 28 de noviembre de 2025 (6 meses, 12 archivos CSV quincenales) |
| Alcance geográfico | Estado de Puebla |
| Catálogos | `Basicos` (productos de consumo por marca y presentación) y `Pacic` (canasta del Paquete Contra la Inflación y la Carestía) |

### Volumen tras la preparación

| Elemento | Cantidad |
|---|---|
| Registros de precio | 89,094 |
| Productos (producto + presentación + marca) | 1,279 |
| Categorías | 38 |
| Cadenas | 10 (8 incluidas en las comparaciones) |
| Tiendas físicas | 26 |

*Fuente de los datos: PROFECO, Quién es Quién en los Precios. Este proyecto no representa una postura oficial de PROFECO.*

---

## Arquitectura

```
CSV de PROFECO (12 archivos)
        │
        ▼
src/preparar_qqp.py      Python: filtra Puebla, limpia, elimina duplicados, valida
        │
        ▼
data/interim/qqp_puebla_mvp_6m.parquet
        │
        ▼
src/cargar_staging.py    Python: carga transaccional a PostgreSQL
        │
        ▼
stg_precios              Tabla de carga (copia plana)
        │
        ▼
sql/02_poblar_modelo.sql SQL: normaliza al esquema estrella
        │
        ▼
Esquema estrella en PostgreSQL ──► Power BI (en desarrollo)
```

La transformación pesada ocurre **dentro de la base de datos** (enfoque ELT): Python solo prepara y carga; SQL normaliza.

### Modelo de datos (esquema estrella)

```mermaid
erDiagram
    dim_categoria ||--o{ dim_producto : clasifica
    dim_producto ||--o{ fact_precio : "se registra en"
    dim_cadena ||--o{ dim_establecimiento : agrupa
    dim_establecimiento ||--o{ fact_precio : "registra"

    fact_precio {
        bigint precio_id PK
        date fecha
        int producto_id FK
        int establecimiento_id FK
        text catalogo
        numeric precio
        text archivo_origen
    }
    dim_producto {
        int producto_id PK
        text producto_key UK
        text producto
        text presentacion
        text marca
        int categoria_id FK
        boolean es_nucleo
    }
    dim_categoria {
        int categoria_id PK
        text nombre UK
    }
    dim_establecimiento {
        int establecimiento_id PK
        int cadena_id FK
        text nombre_comercial
        text giro
        text direccion
        text municipio
        float latitud
        float longitud
    }
    dim_cadena {
        int cadena_id PK
        text nombre UK
        boolean en_comparacion
    }
```

- **`fact_precio`**: una fila por cada precio registrado (la medición).
- **Dimensiones**: describen una sola vez cada producto, categoría, tienda y cadena.
- **`en_comparacion`** y **`es_nucleo`**: banderas que guardan como dato las reglas de qué tiendas y qué productos entran a las comparaciones, en lugar de repetirlas en cada consulta.
- **Integridad**: llaves foráneas, restricciones `UNIQUE` y `CHECK` (precio mayor a 0, catálogo válido) protegen los datos dentro de la base.

---

## Estructura del repositorio

```
radar-precios-puebla/
├── data/                       (ignorada por git; ver "Cómo reproducir")
│   ├── raw/                    CSV originales de PROFECO
│   └── interim/                Parquet limpio de Puebla
├── notebooks/
│   ├── 01_exploracion.ipynb    Exploración de un mes y decisiones iniciales
│   ├── 02_cobertura.ipynb      Cobertura de 6 meses y decisiones de alcance
│   └── 03_indice_precios.ipynb Índice de precios por tienda (regresión con efectos fijos)
├── src/
│   ├── preparar_qqp.py         Preparación y validación de los CSV
│   └── cargar_staging.py       Carga del Parquet a PostgreSQL
├── sql/
│   ├── 01_schema.sql           Creación del esquema estrella
│   ├── 02_poblar_modelo.sql    Normalización de staging al modelo
│   ├── 03_consultas_analisis.sql  Consultas que responden las preguntas de negocio
│   └── diagnosticos_calidad.sql  Revisiones de calidad de datos
├── powerbi/
│   ├── radar_precios.pbix      Tablero de Power BI
│   └── radar_precios.pdf       Tablero exportado a PDF
├── docs/img/                   Capturas del tablero para este README
├── .env.example                Plantilla de variables de conexión
└── README.md
```

---

## Decisiones de alcance

1. **Catálogos:** solo `Basicos` y `Pacic`. Se excluyen medicamentos, electrodomésticos, juguetes, productos de temporada, frutas y legumbres, y pescados y mariscos frescos, por estar fuera del giro de un minisúper.
2. **Productos analizados ("núcleo"):** las comparaciones y tendencias usan solo productos con precio en **3 o más tiendas comparables y en los 6 meses**: 843 productos. Se calcula en SQL con la bandera `es_nucleo` de `dim_producto` y coincide con el cálculo independiente hecho en Python.
3. **Tiendas comparadas (8):** Wal-mart, Mega Soriana, Chedraui, Bodega Aurrera, City Market, Farmacia Guadalajara, Oxxo y Neto. Se excluyen *Tortillerías Tradicionales* (16 negocios, 1 producto) y *Panaderías Tradicionales* (2 negocios, 2 productos), por no ser cadenas comparables.
4. **Canasta PACIC:** solo 5 tiendas tienen los 24 productos. **Regla:** una tienda entra al costo de la canasta de un mes solo si ese mes tiene los 24 productos. No se imputan precios faltantes. Por esta regla, Bodega Aurrera queda fuera en junio de 2025 (23 de 24 productos).
   **Método:** para cada tienda, mes y producto genérico (aceite, arroz, atún…) se toma el precio de **la opción más barata** registrada, y se suman los 24. No se usa una lista fija de presentaciones porque no existe: solo 11 de los 24 productos tienen una presentación idéntica en las 5 tiendas. Los empacados (aceite, arroz, frijol, leche, pasta…) se cumplen con la marca propia de cada cadena.
5. **Transparencia muestral:** toda comparación entre tiendas muestra cuántos productos se compararon.
6. **Productos sin marca (`S/m`) fuera de las comparaciones entre tiendas:** pan dulce, jitomate, carnes a granel y similares no son idénticos de una tienda a otra (cambian calidad y corte), así que se excluyen del ranking de tiendas y de la brecha contra el mercado. Sí se incluyen en la variación mensual, donde cada tienda se compara consigo misma, y en la canasta PACIC, que PROFECO define con productos genéricos.

---

## Calidad de datos

Revisiones automatizadas en `src/preparar_qqp.py` (con `assert`) y en `sql/diagnosticos_calidad.sql`:

| Revisión | Resultado |
|---|---|
| Duplicados entre catálogos `Basicos` y `Pacic` | Detectados y eliminados; se conserva la versión `Pacic` |
| Fechas inválidas | 0 |
| Precios menores o iguales a 0 | 0 |
| Productos con más de una categoría | 0 |
| Productos con más de una versión (incluyendo nulos) | 0 (1,279 llaves = 1,279 versiones) |
| Tiendas con más de una versión (incluyendo nulos) | 0 (26 = 26) |
| Filas perdidas o duplicadas al poblar el modelo | 0 (89,094 en staging = 89,094 en `fact_precio`) |

---

## Limitaciones

- **Una sola tienda por cadena.** PROFECO monitorea una sucursal por cadena en Puebla. Las comparaciones son **entre esas 8 tiendas**, no entre cadenas completas: otra sucursal de la misma cadena podría tener precios distintos.
- **El "mercado" son las tiendas que monitorea PROFECO**, no las tiendas de abarrotes independientes.
- **Solo precios al público, sin costos:** el análisis no mide márgenes de ganancia.
- **Registros desiguales por mes:** junio y la segunda quincena de octubre tienen menos registros que el resto.
- **La canasta PACIC de este análisis no es el costo oficial.** Suma una unidad de la opción más barata de cada producto; PROFECO calcula la canasta para una familia de cuatro con sus propias cantidades y presentaciones, y reportó costos promedio de entre 830 y 890 pesos en 2026. Por eso no se compara contra el tope oficial de 910 pesos: la métrica sirve para comparar tiendas entre sí y su evolución.
- **Presentaciones no idénticas en la canasta:** un mismo producto genérico puede venir en tamaños algo distintos según la tienda (por ejemplo, aceite de 850 a 946 ml, una diferencia de hasta 11 %).

---

## Cómo reproducir

### Requisitos

- Python 3.11 o superior
- PostgreSQL 15 o superior (se usa `UNIQUE NULLS NOT DISTINCT`)
- Paquetes de Python: `pandas`, `numpy`, `pyarrow`, `sqlalchemy`, `psycopg[binary]`, `python-dotenv`, `statsmodels`, `jupyter`

### Pasos

1. **Descargar los datos.** Bajar de [datos.gob.mx](https://www.datos.gob.mx/dataset/programa_quien_es_quien_precios_2025) los CSV de junio a noviembre de 2025 (dos partes por mes) y guardarlos en `data/raw/` con el formato `MM-AAAA_NN.csv` (por ejemplo, `06-2025_01.csv`).
2. **Preparar los datos:**
   ```bash
   python src/preparar_qqp.py
   ```
3. **Crear la base de datos** `radar_precios` en PostgreSQL y ejecutar `sql/01_schema.sql`.
4. **Configurar la conexión:** copiar `.env.example` como `.env` y llenar la contraseña de PostgreSQL.
5. **Cargar los datos a staging:**
   ```bash
   python src/cargar_staging.py
   ```
6. **Poblar el modelo:** ejecutar `sql/02_poblar_modelo.sql`. La consulta de verificación al final debe mostrar 89,094 precios y 843 productos en el núcleo.
7. **Análisis:** ejecutar `sql/03_consultas_analisis.sql`.
8. **Índice de precios por tienda:** ejecutar `notebooks/03_indice_precios.ipynb` (requiere además `statsmodels`). Guarda el resultado en la tabla `resultado_indice_tienda`.
9. **Tablero:** abrir `powerbi/radar_precios.pbix` en Power BI Desktop. Si la base de datos está en otro servidor, cambiar la conexión en *Transformar datos → Configuración de origen de datos* y actualizar.

---

## Avance

- [x] Exploración y decisiones de alcance (Python)
- [x] Proceso reproducible de preparación con validaciones (Python)
- [x] Esquema estrella en PostgreSQL y carga transaccional
- [x] Diagnósticos de calidad de datos (SQL)
- [x] Consulta 1: precio mediano por producto y tienda (vista)
- [x] Consulta 2: ranking de tiendas más baratas (`RANK()`), sin productos sin marca
- [x] Consulta 3: variación mensual "like-for-like" por tienda y por producto (`LAG()`, vista)
- [x] Consulta 4: brecha contra el mercado por producto y por tienda (CTE)
- [x] Consulta 5: costo de la canasta PACIC por tienda y mes (`HAVING`)
- [x] Índice de precios por tienda con regresión de efectos fijos (Python)
- [x] Power BI: modelo importado, tabla `Calendario` y medidas DAX validadas contra SQL
- [x] Power BI: páginas Resumen, Tiendas, Producto y Alertas
- [x] Hallazgos
- [x] Tablero exportado a PDF y capturas

---

## Hallazgos


### ¿Qué tienda es la más barata con más frecuencia?

Para cada producto del núcleo con marca se comparó su precio mediano (junio a noviembre de 2025) entre las tiendas que lo venden.

| Tienda (sucursal monitoreada) | Productos comparados | Más barata o empatada | % |
|---|---|---|---|
| Chedraui (9 Poniente) | 693 | 315 | 45.5 |
| Bodega Aurrera (11 Sur) | 603 | 260 | 43.1 |
| Neto (Calle 3 Norte) | 120 | 49 | 40.8 |
| City Market (Vía Atlixcáyotl) | 578 | 117 | 20.2 |
| Farmacia Guadalajara (31 Poniente) | 387 | 78 | 20.2 |
| Wal-mart (Blvd. Atlixco) | 641 | 97 | 15.1 |
| Oxxo (17 Sur) | 188 | 26 | 13.8 |
| Mega Soriana (Blvd. Héroes del 5 de Mayo) | 730 | 88 | 12.1 |

**Lectura:** la sucursal de Chedraui fue la más barata, o empató, en el 45.5 % de los 693 productos comparados, seguida de Bodega Aurrera (43.1 %). Mega Soriana y Oxxo lo fueron en menos del 14 %.

**Cómo interpretarlo:**
- **Resultado robusto:** al excluir los productos sin marca (200 de 4,140 comparaciones), los porcentajes cambiaron menos de un punto y el orden de las tiendas se mantuvo.
- **Hay empates:** en varios productos, dos o más tiendas tienen el mismo precio mediano y todas cuentan como "más barata".
- **El tamaño de muestra varía:** el 40.8 % de Neto se basa en 120 productos, frente a más de 600 en las tiendas grandes.
- **Mide frecuencia, no magnitud:** una tienda puede ganar muchos productos por centavos y perder otros por mucho. La magnitud se medirá con la brecha contra el mercado y el índice de precios por tienda.

### ¿Qué tan cara es cada tienda frente al mercado?

El ranking anterior dice **con qué frecuencia** gana cada tienda; esta sección mide **por cuánto**. Para cada producto con marca se calculó un precio de mercado (la mediana de los precios medianos de las tiendas que lo venden, para que cada tienda pese igual) y la brecha de cada tienda contra ese precio.

| Tienda (sucursal monitoreada) | Productos comparados | Brecha del producto típico | Productos > 15 % arriba | Productos > 15 % abajo |
|---|---|---|---|---|
| Oxxo (17 Sur) | 188 | **+4.1 %** | 45 (23.9 %) | 9 |
| Mega Soriana (Blvd. Héroes del 5 de Mayo) | 730 | +2.6 % | 51 (7.0 %) | 10 |
| Farmacia Guadalajara (31 Poniente) | 387 | +1.2 % | 52 (13.4 %) | 19 |
| Wal-mart (Blvd. Atlixco) | 641 | 0.0 % | 16 (2.5 %) | 16 |
| City Market (Vía Atlixcáyotl) | 578 | 0.0 % | 32 (5.5 %) | 16 |
| Bodega Aurrera (11 Sur) | 603 | −1.3 % | 8 (1.3 %) | 52 |
| Chedraui (9 Poniente) | 693 | −1.9 % | 3 (0.4 %) | 56 |
| Neto (Calle 3 Norte) | 120 | **−2.8 %** | 1 (0.8 %) | 20 |

**Lectura:**
- **En el producto típico, las diferencias son pequeñas:** entre −2.8 % (Neto) y +4.1 % (Oxxo). Las tiendas no se distinguen tanto por su precio "normal" como por sus extremos.
- **Las diferencias reales están en las colas.** Casi 1 de cada 4 productos de Oxxo (23.9 %) cuesta más de 15 % sobre el mercado, sobre todo agua embotellada, refrescos, sopas instantáneas, galletas y cerveza (por ejemplo, agua Ciel de 1 L a $18.00 contra $10.75 de mercado). En el otro extremo, Chedraui tiene 56 productos más de 15 % por debajo del mercado y solo 3 por encima.
- **Coincide con el ranking de frecuencia:** Neto, Chedraui y Bodega Aurrera son a la vez las que más veces ganan y las que tienen brecha típica negativa; Oxxo y Mega Soriana, lo contrario.

**Qué significa para un minisúper:**
- **Oxxo es su competidor directo y cobra una prima de conveniencia amplia** en bebidas, botanas y sopas instantáneas: ahí hay margen para vender por debajo de Oxxo y seguir por encima del supermercado.
- **Para reabastecerse al menudeo**, las referencias más baratas son Chedraui, Bodega Aurrera y Neto.

**Cómo interpretarlo:**
- **Una brecha de 0.0 % no es un error:** cuando una tienda está en el centro de los precios de un producto, ella misma es el precio de mercado. Wal-mart y City Market ocupan ese lugar con frecuencia.
- **Excluye productos sin marca**, por la decisión de alcance 6.

### ¿Cambia la tienda más barata según la categoría?

Sí. Con el filtro de categoría del tablero (página *Tiendas*), la brecha del producto típico de cada tienda cambia de orden según lo que se compre. Cada resultado se acompaña del número de productos en que se basa:

| Categoría | Resultado | Productos comparados | Solidez |
|---|---|---|---|
| Derivados de leche | **Oxxo cobra +14.9 %** sobre el mercado (casi 4 veces su prima general de +4.1 %); la más barata es **Bodega Aurrera (−4.7 %)** | Oxxo: 10 | Sólido |
| Tortillas y derivados del maíz | **Bodega Aurrera es la más barata (−7.0 %)** | 5 | Moderado |
| Tortillas y derivados del maíz | Neto, la más barata en general, aquí queda entre las más caras (+2.2 %) | 3 | Débil: solo indicativo |
| Arroz y cereales | Neto aparece −11.1 % por debajo del mercado | 1 | No concluyente: un solo producto |

**Lectura:**
- **"La tienda más barata" depende de qué se compre.** Para reabastecer lácteos, Bodega Aurrera es la referencia más barata, y Oxxo la más cara.
- **La prima de conveniencia de Oxxo se concentra en lácteos:** es donde un minisúper tiene más margen para competir contra él.
- **El tamaño de muestra decide si un resultado es hallazgo o anécdota.** El −11.1 % de Neto en arroz y cereales sale de un solo producto; por eso el tablero muestra en cuántos productos se basa cada barra.

### Índice de precios por tienda: una sola cifra, comparando productos idénticos

Para resumir frecuencia y magnitud en un solo número se ajustó una regresión sobre el precio mediano de cada producto con marca en cada tienda (3,940 combinaciones):

> log(precio) = efecto del producto + efecto de la tienda + error

El **efecto del producto** (efecto fijo) absorbe el nivel de precio propio de cada producto, de modo que el **efecto de la tienda** mide cuánto más cara o más barata es esa tienda que la referencia (Wal-mart) **comparando el mismo producto**. Los intervalos de confianza al 95 % usan errores estándar agrupados por producto, porque los precios de un mismo producto en distintas tiendas no son independientes.

| Tienda (sucursal monitoreada) | Índice vs. Wal-mart | Intervalo de confianza 95 % | ¿Diferencia clara? |
|---|---|---|---|
| Neto (Calle 3 Norte) | **−6.8 %** | −9.0 % a −4.5 % | Sí |
| Bodega Aurrera (11 Sur) | −4.5 % | −5.4 % a −3.6 % | Sí |
| Chedraui (9 Poniente) | −4.5 % | −5.4 % a −3.5 % | Sí |
| Wal-mart (Blvd. Atlixco) | 0 % (referencia) | — | — |
| City Market (Vía Atlixcáyotl) | +0.9 % | −0.2 % a +1.9 % | No |
| Farmacia Guadalajara (31 Poniente) | +3.1 % | +1.4 % a +4.8 % | Sí |
| Mega Soriana (Blvd. Héroes del 5 de Mayo) | +3.3 % | +2.3 % a +4.4 % | Sí |
| Oxxo (17 Sur) | **+7.2 %** | +4.6 % a +9.9 % | Sí |

**Lectura:**
- **En productos idénticos (misma marca y presentación), Oxxo cobra en promedio alrededor de 15 % más que Neto** (1.072 / 0.932), y Mega Soriana alrededor de 8 % más que Chedraui.
- **Tres grupos claros:** las baratas (Neto, Bodega Aurrera, Chedraui, entre 4.5 % y 7 % abajo de Wal-mart), las de en medio (Wal-mart y City Market, que no se distinguen entre sí) y las caras (Farmacia Guadalajara, Mega Soriana y Oxxo).
- **Coincide con los análisis anteriores:** el orden es prácticamente el mismo que el del ranking de frecuencia y el de la brecha contra el mercado. Que tres métodos distintos lleguen a la misma conclusión la hace sólida.

**Cómo interpretarlo:**
- **City Market parece contradecir a la canasta PACIC,** donde es la más cara. No es contradicción: el índice excluye productos sin marca, y la canasta sí los incluye (jitomate, carnes, frutas y verduras a granel). Lo más probable es que City Market sea cara en frescos y a granel, no en empacados de marca.
- **El intervalo de Neto es más ancho** porque se comparó en solo 120 productos. Su intervalo (−9.0 % a −4.5 %) se traslapa con los de Chedraui y Bodega Aurrera, así que **su ventaja frente a ellas no es concluyente**. Además, Neto vende muchos menos productos y nunca tiene la canasta PACIC completa: es la referencia más barata en los básicos que maneja, mientras que Chedraui y Bodega Aurrera lo son para una compra amplia.
- **El índice es un promedio y la brecha mediana es el producto típico:** por eso los porcentajes del índice son algo mayores; el promedio incorpora los extremos (por ejemplo, los productos de conveniencia de Oxxo con más de 15 % de sobreprecio).

### ¿Cuánto cuesta la canasta PACIC en cada tienda?

Costo de comprar una unidad de cada uno de los 24 productos de la canasta PACIC en su opción más barata, por tienda y mes (en pesos):

| Tienda (sucursal monitoreada) | Jun | Jul | Ago | Sep | Oct | Nov |
|---|---|---|---|---|---|---|
| Bodega Aurrera (11 Sur) | — | 632.10 | **619.70** | 655.50 | **613.90** | **624.70** |
| Chedraui (9 Poniente) | **624.20** | **620.00** | 620.80 | **629.40** | 622.30 | 626.90 |
| Mega Soriana (Blvd. Héroes del 5 de Mayo) | 698.70 | 661.40 | 659.90 | 648.10 | 644.70 | 659.40 |
| Wal-mart (Blvd. Atlixco) | 633.20 | 648.30 | 690.40 | 693.20 | 659.20 | 681.30 |
| City Market (Vía Atlixcáyotl) | 695.75 | 710.25 | 705.25 | 699.45 | 706.00 | 697.30 |

*En negritas, la más barata de cada mes. Bodega Aurrera no aparece en junio porque ese mes le faltó 1 de los 24 productos.*

**Lectura:**
- **La misma canasta cuesta entre 70 y 92 pesos más (11 % a 15 %)** en la tienda más cara que en la más barata de cada mes.
- **Chedraui y Bodega Aurrera se turnan el primer lugar** todos los meses; City Market es la más cara en 5 de 6 meses. Coincide con el ranking de frecuencia y con la brecha contra el mercado.
- **Tendencias:** Wal-mart subió de 633 a 681 pesos (+7.6 %) entre junio y noviembre; Mega Soriana bajó de 699 a 659 (−5.6 %); Chedraui se mantuvo prácticamente estable.

**Cómo interpretarlo:** este costo no es el oficial de PROFECO ni se compara con el tope de 910 pesos (ver *Limitaciones*); sirve para comparar tiendas entre sí y seguir su evolución.

### ¿Qué productos subieron más de precio en noviembre de 2025?

Se comparó el precio mediano de noviembre contra el de octubre **dentro de cada tienda** (cada tienda contra sí misma) y después se resumió por producto. Se exigieron al menos 2 tiendas con dato en ambos meses.

| Producto | Variación mediana | Tiendas que subieron / con dato |
|---|---|---|
| Mantequilla Gloria, barra 90 g sin sal | +49.8 % | 3 / 5 |
| Toalla femenina Always, 22 piezas extra largas | +42.0 % | 2 / 3 |
| Carne de cerdo (cabeza), 1 kg a granel | +33.0 % | **4 / 4** |
| Queso tipo americano La Villita, 175 g | +30.4 % | 2 / 3 |
| Aceite de maíz Mazola, 765 ml | +30.4 % | 2 / 3 |
| Refresco Squirt, 2 L no retornable | +26.0 % | **5 / 6** |
| Chiles chipotles San Marcos, lata 215 g | +23.9 % | 3 / 5 |
| Cerveza Bohemia Pilsner, 6 botellas | +22.7 % | 3 / 4 |

**Lectura:** que muchas tiendas coincidan no basta; también hay que ver la serie completa. De los dos productos con más acuerdo entre tiendas, solo la carne de cerdo parece un alza real. El refresco Squirt, igual que la mantequilla, es el fin de una promoción (ver abajo).

#### Carne de cerdo: alza real, con el porcentaje de Chedraui inflado

Subió en las 4 tiendas que la venden (mediana +33 %). En Chedraui, la única que pasó del 15 %, fue de $34.90 a $54.90 (+57.3 %). Su serie muestra que noviembre es el precio **más alto de los 6 meses**, así que no es solo el regreso a un precio anterior. Pero octubre fue un mes bajo, y medir contra ese mes exagera el porcentaje. Es producto a granel sin marca, por lo que solo se compara cada tienda contra sí misma.

#### El refresco Squirt no subió: terminó una promoción

En Bodega Aurrera, Wal-mart y City Market pasó de unos $25 a unos $33 (+32 %). Las tres series siguen el mismo patrón: precio estable cerca de $33, una baja temporal a unos $25 antes de noviembre y el regreso al nivel de siempre. Como en la mantequilla (siguiente sección), el cambio ocurrió a la vez en tres cadenas distintas, lo que apunta a una promoción de la marca o de la embotelladora.

#### La mantequilla Gloria no subió: terminó una promoción

El primer lugar de la tabla cambia de lectura al ver la serie completa de 6 meses (tablero de Power BI, precio mediano mensual en cada tienda):

| Tienda | Jun | Jul | Ago | Sep | **Oct** | Nov |
|---|---|---|---|---|---|---|
| Wal-mart | $26.00 | $30.00 | $30.00 | $30.00 | **$20.00** | $30.00 |
| City Market | $25.80 | $29.78 | $29.80 | $29.70 | **$19.80** | $29.65 |
| Bodega Aurrera | $24.50 | $19.00 | $19.00 | $30.00 | **$20.00** | $30.00 |

Las tres tiendas bajaron la mantequilla a unos $20 **en octubre** y la regresaron a su precio habitual de unos $30 en noviembre. El "+50 %" de noviembre no es un aumento: es **el fin de una promoción de octubre**, probablemente de la marca, porque ocurrió al mismo tiempo en tres cadenas distintas.

**Por qué importa:** comparar solo un mes contra el anterior convierte una oferta temporal en una aparente alza. Por eso el tablero muestra la serie de 6 meses de cada producto antes de tratar un cambio como tendencia.

**Cómo interpretarlo:**
- **Por qué cada tienda contra sí misma:** una primera versión comparaba la mediana de todas las tiendas juntas y mostraba alzas que en parte se debían a qué tiendas registraron el producto cada mes (efecto composición). Comparar cada tienda consigo misma elimina ese sesgo.
- **Fin de promoción contra alza real:** como muestran la mantequilla y el refresco Squirt, un salto de octubre a noviembre puede ser el regreso al precio normal. Antes de leer una alza como tendencia hay que ver su serie completa.
- **Con 2 o 3 tiendas, el consenso es débil:** la columna de tiendas que subieron indica qué tan generalizada es cada alza.

---

## Autor

**Jose Carlos Tornez Membrila** · [LinkedIn](https://www.linkedin.com/in/carlos-tornez-859a17144/) · [GitHub](https://github.com/carlostornez3)
