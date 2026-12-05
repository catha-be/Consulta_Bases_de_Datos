/* =====================================================================
   PRY2205 - Consulta de Bases de Datos
   Semana 7 - Actividad formativa: "Optimizando consultas SQL"
   Caso: Gestion de colaboradores "SpaceLive" Producciones
   Conexion : PRY2205_ACTIVIDAD_S7  (usuario PRY2205_S7)
   Requisito: haber ejecutado PRY2205_Exp3_S7_CreaEsquemaPoblado.sql
   ===================================================================== */

ALTER SESSION SET NLS_DATE_FORMAT = 'DD/MM/RRRR';
ALTER SESSION SET NLS_NUMERIC_CHARACTERS = ',.';
-- En Oracle Cloud (servicio _high) las consultas se ejecutan en paralelo:
-- se desactiva para que la secuencia siga el ORDER BY y el optimizador
-- pueda elegir los indices (en Oracle XE no tiene efecto negativo).
ALTER SESSION DISABLE PARALLEL QUERY;


/* =====================================================================
   CASO 1: BONIFICACION DE TRABAJADORES
   ===================================================================== */

-- 1.1 Sinonimos privados solicitados
CREATE OR REPLACE SYNONYM syn_trabajador FOR trabajador;
CREATE OR REPLACE SYNONYM syn_bono_antig FOR bono_antiguedad;
CREATE OR REPLACE SYNONYM syn_tickets    FOR tickets_concierto;

-- 1.2 Limpieza de la tabla destino (permite re-ejecutar el script)
TRUNCATE TABLE detalle_bonificaciones_trabajador;

-- 1.3 Insercion del reporte usando la secuencia SEQ_DET_BONIF
--     Se usa una subconsulta en el FROM (vista en linea) porque Oracle
--     no permite NEXTVAL en un SELECT que tenga ORDER BY.
INSERT INTO detalle_bonificaciones_trabajador
      (num, rut, nombre_trabajador, sueldo_base, num_ticket, direccion,
       sistema_salud, monto, bonif_x_ticket, simulacion_x_ticket,
       simulacion_antiguedad)
SELECT seq_det_bonif.NEXTVAL,
       r.rut,
       r.nombre_trabajador,
       r.sueldo_base,
       r.num_ticket,
       r.direccion,
       r.sistema_salud,
       r.monto,
       r.bonif_x_ticket,
       r.simulacion_x_ticket,
       r.simulacion_antiguedad
FROM (
       SELECT t.numrut || '-' || t.dvrut                                AS rut,
              INITCAP(t.nombre || ' ' || t.appaterno || ' ' || t.apmaterno)
                                                                        AS nombre_trabajador,
              TRIM(TO_CHAR(t.sueldo_base, '$999G999G999'))              AS sueldo_base,
              NVL(TO_CHAR(tc.nro_ticket), 'No hay info')                AS num_ticket,
              INITCAP(t.direccion)                                      AS direccion,
              i.nombre_isapre                                           AS sistema_salud,
              TRIM(TO_CHAR(NVL(tc.monto_ticket, 0), '$999G999G999'))    AS monto,
              TRIM(TO_CHAR(
                   ROUND(CASE
                           WHEN tc.monto_ticket IS NULL     THEN 0
                           WHEN tc.monto_ticket <= 50000    THEN 0
                           WHEN tc.monto_ticket <= 100000   THEN tc.monto_ticket * 0.05
                           ELSE tc.monto_ticket * 0.07
                         END), '$999G999G999'))                         AS bonif_x_ticket,
              TRIM(TO_CHAR(
                   t.sueldo_base +
                   ROUND(CASE
                           WHEN tc.monto_ticket IS NULL     THEN 0
                           WHEN tc.monto_ticket <= 50000    THEN 0
                           WHEN tc.monto_ticket <= 100000   THEN tc.monto_ticket * 0.05
                           ELSE tc.monto_ticket * 0.07
                         END), '$999G999G999'))                         AS simulacion_x_ticket,
              TRIM(TO_CHAR(ROUND(t.sueldo_base * (1 + ba.porcentaje)),
                           '$999G999G999'))                             AS simulacion_antiguedad,
              NVL(tc.monto_ticket, 0)                                   AS monto_orden
       FROM syn_trabajador t
            JOIN isapre i
              ON i.cod_isapre = t.cod_isapre
            -- NonEquiJoin: años de antiguedad dentro del rango de BONO_ANTIGUEDAD
            JOIN syn_bono_antig ba
              ON TRUNC(MONTHS_BETWEEN(SYSDATE, t.fecing) / 12)
                 BETWEEN ba.limite_inferior AND ba.limite_superior
            -- Outer join: se incluyen trabajadores sin tickets vendidos
            LEFT JOIN syn_tickets tc
              ON tc.numrut_t = t.numrut
       WHERE i.porc_descto_isapre > 4
         AND TRUNC(MONTHS_BETWEEN(SYSDATE, t.fecnac) / 12) < 50
       ORDER BY monto_orden DESC, nombre_trabajador ASC
     ) r;

COMMIT;

-- 1.4 Verificacion del reporte (formato Figura 3)
SELECT *
FROM detalle_bonificaciones_trabajador
ORDER BY TO_NUMBER(REPLACE(REPLACE(monto, '$', ''), '.', '')) DESC,
         nombre_trabajador;


/* =====================================================================
   CASO 2 - ETAPA 1: VISTA V_AUMENTOS_ESTUDIOS
   ===================================================================== */

-- 2.1 Sinonimos privados (2 a eleccion)
CREATE OR REPLACE SYNONYM syn_bono_escolar FOR bono_escolar;
CREATE OR REPLACE SYNONYM syn_asig_familiar FOR asignacion_familiar;

-- 2.2 Vista de solo lectura
CREATE OR REPLACE VIEW v_aumentos_estudios AS
SELECT TO_CHAR(t.numrut, '99G999G999')                              AS rut_trabajador,
       INITCAP(t.nombre || ' ' || t.appaterno || ' ' || t.apmaterno) AS trabajador,
       be.descrip                                                    AS descrip,
       LPAD(TO_CHAR(be.porc_bono), 7, '0')                           AS pct_estudios,
       t.sueldo_base                                                 AS sueldo_actual,
       ROUND(t.sueldo_base * NVL(be.porc_bono, 0) / 100)             AS aumento,
       TO_CHAR(t.sueldo_base + ROUND(t.sueldo_base * NVL(be.porc_bono, 0) / 100),
               '$999G999G999')                                       AS sueldo_aumentado
FROM syn_trabajador t
     JOIN syn_bono_escolar be
       ON be.id_escolar = t.id_escolaridad_t
     JOIN tipo_trabajador tt
       ON tt.id_categoria = t.id_categoria_t
WHERE tt.desc_categoria = 'CAJERO'
   OR t.numrut IN ( SELECT af.numrut_t
                    FROM syn_asig_familiar af
                    GROUP BY af.numrut_t
                    HAVING COUNT(*) BETWEEN 1 AND 2 )
ORDER BY be.porc_bono ASC, trabajador ASC
WITH READ ONLY;

-- 2.3 Verificacion de la vista (formato Figura 5)
SELECT * FROM v_aumentos_estudios ORDER BY 4, 1;


/* =====================================================================
   CASO 2 - ETAPA 2: OPTIMIZACION DE CONSULTAS (INDICES)
   ---------------------------------------------------------------------
   Analisis: ambos planes de ejecucion muestran TABLE ACCESS FULL sobre
   TRABAJADOR, porque la columna APMATERNO no esta indexada.
   - Consulta 1 filtra por la columna directa   -> indice B-Tree.
   - Consulta 2 aplica UPPER() a la columna,  lo que impide usar un
     B-Tree normal                              -> indice basado en funcion.
   ===================================================================== */

CREATE INDEX idx_trabajador_apm   ON trabajador (apmaterno);
CREATE INDEX idx_trabajador_apm_2 ON trabajador (UPPER(apmaterno));

-- Se actualizan las estadisticas de la tabla y sus indices para que el
-- optimizador considere los nuevos indices en el plan de ejecucion.
EXEC DBMS_STATS.GATHER_TABLE_STATS(ownname => 'PRY2205_S7', tabname => 'TRABAJADOR', cascade => TRUE, estimate_percent => 100);

-- Consulta 1 (usa IDX_TRABAJADOR_APM -> INDEX RANGE SCAN)
SELECT numrut, fecnac, t.nombre, appaterno, t.apmaterno
FROM trabajador t JOIN isapre i
     ON ( i.cod_isapre = t.cod_isapre )
WHERE t.apmaterno = 'CASTILLO'
ORDER BY 3;

-- Consulta 2 (usa IDX_TRABAJADOR_APM_2 -> INDEX RANGE SCAN)
SELECT numrut, fecnac, t.nombre, appaterno, t.apmaterno
FROM trabajador t JOIN isapre i
     ON ( i.cod_isapre = t.cod_isapre )
WHERE UPPER(t.apmaterno) = 'CASTILLO'
ORDER BY 3;

-- Para revisar el plan sin SQL Developer (F10 / "Explicar plan"):
EXPLAIN PLAN FOR
SELECT numrut, fecnac, t.nombre, appaterno, t.apmaterno
FROM trabajador t JOIN isapre i ON ( i.cod_isapre = t.cod_isapre )
WHERE t.apmaterno = 'CASTILLO'
ORDER BY 3;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);

EXPLAIN PLAN FOR
SELECT numrut, fecnac, t.nombre, appaterno, t.apmaterno
FROM trabajador t JOIN isapre i ON ( i.cod_isapre = t.cod_isapre )
WHERE UPPER(t.apmaterno) = 'CASTILLO'
ORDER BY 3;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);
