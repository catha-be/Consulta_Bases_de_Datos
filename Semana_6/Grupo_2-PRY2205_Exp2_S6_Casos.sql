/* =====================================================================
   PRY2205 - Consulta de Bases de Datos
   Semana 6 - Actividad sumativa: "Insertando, eliminando y manipulando datos"
   Caso: BANK OF BONK
   Usuario / conexión: PRY2205_S6  (PRY2205_ACTIVIDAD_S6)

   Consideraciones generales:
   - Ninguna fecha está escrita en forma fija: todos los periodos se
     calculan a partir de SYSDATE.
     * Año anterior      : EXTRACT(YEAR FROM SYSDATE) - 1
     * 10 años anteriores: EXTRACT(YEAR FROM SYSDATE) - 10 .. - 1
   - Los valores calculados se redondean a enteros (ROUND).
   - Los formatos monetarios y de RUN usan separador de miles '.'
     (se fija NLS_NUMERIC_CHARACTERS dentro de TO_CHAR para que el
     resultado no dependa de la configuración regional del cliente).
   - No se utiliza la cláusula WITH.
   ===================================================================== */

ALTER SESSION SET NLS_DATE_FORMAT = 'DD/MM/YYYY';


/* =====================================================================
   CASO 1: REPORTERÍA DE CLIENTES
   ---------------------------------------------------------------------
   Lista las tarjetas con mayor actividad durante el año calendario
   anterior al de ejecución. Una tarjeta se incluye sólo si:
     a) tiene una cantidad de transacciones >= a la ingresada por el
        usuario (variable de sustitución &cant_minima_transacciones), y
     b) registró al menos un "Avance en Efectivo" o un
        "Súper Avance en Efectivo".
   Ambas condiciones se resuelven en una subconsulta con el operador
   SET INTERSECT (tarjetas que cumplen a) INTERSECT tarjetas que cumplen b).
   La zona del cliente se obtiene a partir del código de región.
   ===================================================================== */

SELECT
    -- Nombre: primer nombre + apellidos con inicial mayúscula.
    -- Si el apellido materno es nulo, NVL evita que quede un espacio extra.
    INITCAP(c.pnombre) || ' ' || INITCAP(c.appaterno)
        || NVL2(c.apmaterno, ' ' || INITCAP(c.apmaterno), NULL)   AS "Nombre Cliente",
    -- RUN con separador de miles, guion y DV en mayúscula
    TO_CHAR(c.numrun, 'FM99G999G999', 'NLS_NUMERIC_CHARACTERS='',.''')
        || '-' || UPPER(c.dvrun)                                   AS "RUT Cliente",
    -- Fecha de inscripción en formato MES-AÑO
    TO_CHAR(c.fecha_inscripcion, 'MON-YYYY',
            'NLS_DATE_LANGUAGE=SPANISH')                           AS "Fecha Inscripción",
    -- Zona del cliente según su región de residencia
    CASE
        WHEN c.cod_region IN (1, 2, 3, 4, 15)        THEN 'Zona Norte'
        WHEN c.cod_region IN (5, 6, 7, 8, 13, 16)    THEN 'Zona Centro'
        WHEN c.cod_region IN (9, 10, 11, 12, 14)     THEN 'Zona Sur'
        ELSE 'Sin Clasificar'
    END                                                            AS "Zona cliente",
    tc.nombre_tipo_cliente                                         AS "Tipo cliente",
    -- Cantidad de transacciones del año anterior (función de grupo)
    COUNT(tr.nro_transaccion)                                      AS "Transacciones",
    t.nro_tarjeta                                                  AS "Número tarjeta",
    -- Cupos en formato monetario
    TO_CHAR(t.cupo_compra, 'FML999G999G999',
            'NLS_NUMERIC_CHARACTERS='',.'' NLS_CURRENCY=''$''')    AS "Cupo compra",
    TO_CHAR(t.cupo_disp_compra, 'FML999G999G999',
            'NLS_NUMERIC_CHARACTERS='',.'' NLS_CURRENCY=''$''')    AS "Cupo disponible",
    -- % de disponibilidad; NULLIF controla la división por cero
    -- y NVL devuelve 0 cuando el cupo total es cero.
    NVL(ROUND(t.cupo_disp_compra / NULLIF(t.cupo_compra, 0) * 100), 0)
                                                                   AS "Disponibilidad %"
FROM cliente c
    JOIN tipo_cliente tc
        ON tc.cod_tipo_cliente = c.cod_tipo_cliente
    JOIN tarjeta_cliente t
        ON t.numrun = c.numrun
    JOIN transaccion_tarjeta_cliente tr
        ON tr.nro_tarjeta = t.nro_tarjeta
-- Restricción de datos: sólo transacciones del año calendario anterior
WHERE EXTRACT(YEAR FROM tr.fecha_transaccion) = EXTRACT(YEAR FROM SYSDATE) - 1
  -- Subconsulta con operador SET: tarjetas que cumplen ambas condiciones
  AND t.nro_tarjeta IN (
        -- a) Tarjetas con la cantidad mínima de transacciones
        SELECT tr1.nro_tarjeta
        FROM transaccion_tarjeta_cliente tr1
        WHERE EXTRACT(YEAR FROM tr1.fecha_transaccion) = EXTRACT(YEAR FROM SYSDATE) - 1
        GROUP BY tr1.nro_tarjeta
        HAVING COUNT(*) >= &cant_minima_transacciones
        INTERSECT
        -- b) Tarjetas con al menos un Avance o Súper Avance en Efectivo
        SELECT tr2.nro_tarjeta
        FROM transaccion_tarjeta_cliente tr2
            JOIN tipo_transaccion_tarjeta ttt
                ON ttt.cod_tptran_tarjeta = tr2.cod_tptran_tarjeta
        WHERE EXTRACT(YEAR FROM tr2.fecha_transaccion) = EXTRACT(YEAR FROM SYSDATE) - 1
          AND UPPER(ttt.nombre_tptran_tarjeta) IN ('AVANCE EN EFECTIVO',
                                                   'SÚPER AVANCE EN EFECTIVO')
      )
-- Grupo de datos: una fila por cliente y tarjeta
GROUP BY c.numrun, c.dvrun, c.pnombre, c.appaterno, c.apmaterno,
         c.fecha_inscripcion, c.cod_region, tc.nombre_tipo_cliente,
         t.nro_tarjeta, t.cupo_compra, t.cupo_disp_compra
-- Restricción de grupo: la tarjeta debe tener transacciones en el periodo
HAVING COUNT(tr.nro_transaccion) > 0
ORDER BY "Transacciones" DESC, "Zona cliente" ASC, "Nombre Cliente" ASC;


/* =====================================================================
   CASO 2: RESUMEN DE COMPRA
   ---------------------------------------------------------------------
   Carga anual de la tabla RESUMEN_COMPRA_AVANCE_PUNTOS.
   - Periodo de inscripción : clientes inscritos en los 10 años
     calendario anteriores al año de ejecución (sin incluir el actual).
   - Periodo de transacciones: sólo el año calendario anterior.
   - El cliente debe tener al menos una tarjeta (JOIN con TARJETA_CLIENTE).
   - Se usa LEFT JOIN con las transacciones (filtrando el año en el ON)
     para que los clientes con tarjeta pero sin movimientos queden con
     monto $0 y categoría 'SIN CATEGORIA'.
   - PUNTOS se inicializa en 0 (se calcula en el Caso 3).
   ===================================================================== */

-- Se limpia la tabla para que el proceso pueda re-ejecutarse
DELETE FROM resumen_compra_avance_puntos;

INSERT INTO resumen_compra_avance_puntos
    (run_cliente, nombre_cliente, monto_compras_avances,
     categorizacion_cliente, puntos)
SELECT
    -- RUN con separador de miles, guion y DV en minúscula
    TO_CHAR(c.numrun, 'FM09G999G999', 'NLS_NUMERIC_CHARACTERS='',.''')
        || '-' || LOWER(c.dvrun)                                   AS run_cliente,
    -- Nombre completo en formato título; NVL2 evita que un segundo
    -- nombre o apellido materno nulo deje espacios de más.
    INITCAP(c.pnombre
            || NVL2(c.snombre, ' ' || c.snombre, NULL)
            || ' ' || c.appaterno
            || NVL2(c.apmaterno, ' ' || c.apmaterno, NULL))        AS nombre_cliente,
    -- Monto acumulado del año anterior en formato monetario (0 si no hay)
    TO_CHAR(NVL(SUM(tr.monto_total_transaccion), 0), 'FML999G999G999',
            'NLS_NUMERIC_CHARACTERS='',.'' NLS_CURRENCY=''$''')    AS monto_compras_avances,
    -- Categorización según el monto acumulado
    CASE
        WHEN NVL(SUM(tr.monto_total_transaccion), 0) <=    99999 THEN 'SIN CATEGORIA'
        WHEN NVL(SUM(tr.monto_total_transaccion), 0) <=  1000000 THEN 'BRONCE'
        WHEN NVL(SUM(tr.monto_total_transaccion), 0) <=  4000000 THEN 'PLATA'
        WHEN NVL(SUM(tr.monto_total_transaccion), 0) <=  8000000 THEN 'SILVER'
        WHEN NVL(SUM(tr.monto_total_transaccion), 0) <= 15000000 THEN 'GOLD'
        ELSE 'PLATINUM'
    END                                                            AS categorizacion_cliente,
    0                                                              AS puntos
FROM cliente c
    -- Sólo clientes que poseen al menos una tarjeta BCARD
    JOIN tarjeta_cliente t
        ON t.numrun = c.numrun
    -- Transacciones del año anterior (LEFT JOIN: conserva clientes sin movimientos)
    LEFT JOIN transaccion_tarjeta_cliente tr
        ON  tr.nro_tarjeta = t.nro_tarjeta
        AND EXTRACT(YEAR FROM tr.fecha_transaccion) = EXTRACT(YEAR FROM SYSDATE) - 1
-- Restricción de datos: inscritos en los 10 años calendario anteriores
WHERE EXTRACT(YEAR FROM c.fecha_inscripcion)
      BETWEEN EXTRACT(YEAR FROM SYSDATE) - 10 AND EXTRACT(YEAR FROM SYSDATE) - 1
-- Grupo de datos: un registro por cliente (acumula todas sus tarjetas)
GROUP BY c.numrun, c.dvrun, c.pnombre, c.snombre, c.appaterno, c.apmaterno;

COMMIT;

-- Verificación del Caso 2: resumen ordenado por nombre de cliente
SELECT run_cliente, nombre_cliente, monto_compras_avances,
       categorizacion_cliente, puntos
FROM resumen_compra_avance_puntos
ORDER BY nombre_cliente ASC;


/* =====================================================================
   CASO 3: CÁLCULO DE PUNTOS
   ---------------------------------------------------------------------
   Actualiza la columna PUNTOS de RESUMEN_COMPRA_AVANCE_PUNTOS para los
   clientes que cumplen simultáneamente:
     - categoría distinta de 'SIN CATEGORIA', y
     - al menos una tarjeta con cupo de compra >= $1.000.000
       (subconsulta en la cláusula WHERE).
   Puntos = 250 por cada $10.000 transados el año calendario anterior,
   en forma proporcional y redondeado a entero. Se obtiene con una
   subconsulta correlacionada en la cláusula SET (relaciona el RUN
   formateado del resumen con el RUN del cliente).
   Los clientes que no cumplen conservan sus 0 puntos.
   ===================================================================== */

UPDATE resumen_compra_avance_puntos r
SET r.puntos = (
        -- Subconsulta correlacionada: monto del año anterior de todas
        -- las tarjetas del cliente convertido a puntos
        SELECT NVL(ROUND(SUM(tr.monto_total_transaccion) / 10000 * 250), 0)
        FROM cliente c
            JOIN tarjeta_cliente t
                ON t.numrun = c.numrun
            JOIN transaccion_tarjeta_cliente tr
                ON tr.nro_tarjeta = t.nro_tarjeta
        WHERE TO_CHAR(c.numrun, 'FM09G999G999', 'NLS_NUMERIC_CHARACTERS='',.''')
                  || '-' || LOWER(c.dvrun) = r.run_cliente
          AND EXTRACT(YEAR FROM tr.fecha_transaccion) = EXTRACT(YEAR FROM SYSDATE) - 1
        GROUP BY c.numrun
    )
WHERE r.categorizacion_cliente <> 'SIN CATEGORIA'
  -- Subconsulta en WHERE: clientes con al menos una tarjeta de cupo >= $1.000.000
  AND r.run_cliente IN (
        SELECT TO_CHAR(c.numrun, 'FM09G999G999', 'NLS_NUMERIC_CHARACTERS='',.''')
                   || '-' || LOWER(c.dvrun)
        FROM cliente c
            JOIN tarjeta_cliente t
                ON t.numrun = c.numrun
        WHERE t.cupo_compra >= 1000000
      );

COMMIT;

-- Verificación del Caso 3: puntos actualizados, ordenados por nombre
SELECT run_cliente, nombre_cliente, monto_compras_avances,
       categorizacion_cliente, puntos
FROM resumen_compra_avance_puntos
ORDER BY nombre_cliente ASC;
