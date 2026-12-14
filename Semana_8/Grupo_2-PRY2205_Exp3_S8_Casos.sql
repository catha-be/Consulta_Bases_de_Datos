/* =====================================================================
   PRY2205 - Consulta de Bases de Datos
   Semana 8 - Actividad sumativa: "Aplicando control de acceso a BD"
   Caso: Biblioteca DBMS COLLEGE

   Orden de ejecucion (cada seccion con la conexion que se indica):
     SECCION 1  ADMIN          usuarios, roles y privilegios   (Caso 1)
     SECCION 2  PRY2205_USER1  tablas, sinonimos y accesos     (Caso 1)
     SECCION 3  PRY2205_USER2  secuencia e informe             (Caso 2)
     SECCION 4  PRY2205_USER1  vista e indices                 (Caso 3)
   ===================================================================== */


/* =====================================================================
   SECCION 1 - USUARIO ADMIN (Oracle Cloud)
   CASO 1: ESTRATEGIA DE SEGURIDAD
   Nota: en Oracle XE local se ejecuta con SYS/SYSTEM, anteponiendo
         ALTER SESSION SET "_ORACLE_SCRIPT" = TRUE;
         y reemplazando el tablespace DATA por USERS.
   ===================================================================== */

-- Solo para volver a ejecutar todo desde cero (quitar los comentarios):
-- DROP USER pry2205_user1 CASCADE;
-- DROP USER pry2205_user2 CASCADE;
-- DROP ROLE pry2205_rol_d;
-- DROP ROLE pry2205_rol_p;
-- DROP PUBLIC SYNONYM syn_prestamo;
-- DROP PUBLIC SYNONYM syn_libro;
-- DROP PUBLIC SYNONYM syn_alumno;
-- DROP PUBLIC SYNONYM syn_carrera;
-- DROP PUBLIC SYNONYM syn_valor_multa;
-- DROP PUBLIC SYNONYM syn_rebaja_multa;
-- DROP PUBLIC SYNONYM syn_detalle_prestamo;

-- 1.1 Creacion de usuarios
-- USER1: dueño de las tablas, por eso necesita espacio sin limite.
CREATE USER pry2205_user1
IDENTIFIED BY "Biblioteca.Duenio_08"
DEFAULT TABLESPACE data
TEMPORARY TABLESPACE temp
QUOTA UNLIMITED ON data;

-- USER2: desarrollador, no crea tablas; basta una cuota pequeña.
CREATE USER pry2205_user2
IDENTIFIED BY "Biblioteca.Desarr_08"
DEFAULT TABLESPACE data
TEMPORARY TABLESPACE temp
QUOTA 10M ON data;

-- 1.2 Creacion de roles
CREATE ROLE pry2205_rol_d;
CREATE ROLE pry2205_rol_p;

-- 1.3 Privilegios agrupados en roles (conjunto de permisos relacionados)
-- CREATE TABLE ya permite crear indices sobre las tablas propias
-- (no existe un privilegio de sistema CREATE INDEX).
GRANT CREATE TABLE, CREATE VIEW, CREATE SYNONYM TO pry2205_rol_d;
GRANT CREATE SEQUENCE, CREATE PROCEDURE TO pry2205_rol_p;

-- 1.4 Privilegios individuales: conexion, y los que afectan a toda la
--     base de datos, para que no los herede quien reciba el rol despues.
GRANT CREATE SESSION, CREATE PUBLIC SYNONYM TO pry2205_user1;
GRANT CREATE SESSION, CREATE ROLE TO pry2205_user2;

-- 1.5 Asignacion de roles, habilitados por defecto al conectarse
GRANT pry2205_rol_d TO pry2205_user1;
GRANT pry2205_rol_p TO pry2205_user2;
ALTER USER pry2205_user1 DEFAULT ROLE pry2205_rol_d;
ALTER USER pry2205_user2 DEFAULT ROLE pry2205_rol_p;

-- 1.6 Verificacion
SELECT grantee, privilege AS privilegio_o_rol
FROM dba_sys_privs
WHERE grantee LIKE 'PRY2205\_USER_' ESCAPE '\'
   OR grantee LIKE 'PRY2205\_ROL\__' ESCAPE '\'
UNION ALL
SELECT grantee, granted_role
FROM dba_role_privs
WHERE grantee LIKE 'PRY2205\_USER_' ESCAPE '\'
ORDER BY 1, 2;


/* =====================================================================
   SECCION 2 - USUARIO PRY2205_USER1
   CASO 1: TABLAS, SINONIMOS Y ACCESO A LOS DATOS
   ===================================================================== */

-- 2.1 Creacion y poblado de tablas: ejecutar primero esta linea y luego,
--     en esta misma conexion, el script PRY2205_Exp3_S8_CreaEsquemaPoblado.
ALTER SESSION SET NLS_DATE_FORMAT = 'DD/MM/YYYY';

-- 2.2 Sinonimos PUBLICOS: para las tablas que tambien usa PRY2205_USER2.
--     Solo las siete que necesita el informe del Caso 2.
CREATE OR REPLACE PUBLIC SYNONYM syn_prestamo         FOR pry2205_user1.prestamo;
CREATE OR REPLACE PUBLIC SYNONYM syn_libro            FOR pry2205_user1.libro;
CREATE OR REPLACE PUBLIC SYNONYM syn_alumno           FOR pry2205_user1.alumno;
CREATE OR REPLACE PUBLIC SYNONYM syn_carrera          FOR pry2205_user1.carrera;
CREATE OR REPLACE PUBLIC SYNONYM syn_valor_multa      FOR pry2205_user1.valor_multa_prestamo;
CREATE OR REPLACE PUBLIC SYNONYM syn_rebaja_multa     FOR pry2205_user1.rebaja_multa;
CREATE OR REPLACE PUBLIC SYNONYM syn_detalle_prestamo FOR pry2205_user1.detalle_prestamo_mensual;

-- 2.3 Sinonimos PRIVADOS: los usa solamente PRY2205_USER1 en la vista del
--     Caso 3, por lo que no es necesario que otros usuarios los vean.
CREATE OR REPLACE SYNONYM syn_priv_detalle FOR detalle_prestamo_mensual;
CREATE OR REPLACE SYNONYM syn_priv_carrera FOR carrera;
CREATE OR REPLACE SYNONYM syn_priv_alumno  FOR alumno;

-- 2.4 Acceso a los datos. Un sinonimo no entrega permisos: se otorgan al
--     rol, y solo los minimos (lectura, e insercion en la tabla del informe).
GRANT SELECT ON syn_prestamo     TO pry2205_rol_p;
GRANT SELECT ON syn_libro        TO pry2205_rol_p;
GRANT SELECT ON syn_alumno       TO pry2205_rol_p;
GRANT SELECT ON syn_carrera      TO pry2205_rol_p;
GRANT SELECT ON syn_valor_multa  TO pry2205_rol_p;
GRANT SELECT ON syn_rebaja_multa TO pry2205_rol_p;
GRANT SELECT, INSERT ON syn_detalle_prestamo TO pry2205_rol_p;

-- 2.5 Verificacion
SELECT grantee, table_name, privilege
FROM user_tab_privs_made
WHERE grantee = 'PRY2205_ROL_P'
ORDER BY table_name, privilege;


/* =====================================================================
   SECCION 3 - USUARIO PRY2205_USER2
   CASO 2: INFORME DETALLE MENSUAL DE PRESTAMOS
   ===================================================================== */

-- El servicio _high de Oracle Cloud ejecuta en paralelo: se desactiva
-- para que el correlativo respete el orden del informe.
ALTER SESSION DISABLE PARALLEL QUERY;

-- 3.1 Secuencia para el numero correlativo
CREATE SEQUENCE seq_det_prestamo_mensual
START WITH 1
INCREMENT BY 1
NOCACHE;

-- 3.2 Almacenamiento del informe
--     Se analizan los prestamos iniciados el mismo mes del año anterior.
--     NEXTVAL no se puede usar junto a ORDER BY, por eso el orden se
--     resuelve antes, en la subconsulta del FROM.
INSERT INTO syn_detalle_prestamo
      (correlativo, fecha_proceso, prestamoid, libro, ejemplarid, alumno,
       carrera, dias_atraso_devolucion, valor_multa)
SELECT seq_det_prestamo_mensual.NEXTVAL,
       TO_CHAR(SYSDATE, 'MM/YYYY'),
       i.prestamoid,
       i.libro,
       i.ejemplarid,
       i.alumno,
       i.carrera,
       i.dias_atraso,
       -- Tabla 4: multa segun dias de atraso (0 si no hay tramo)
       -- Tabla 5: rebaja para las carreras en convenio
       -- MIN: 3 dias calza en dos tramos (1-3 y 3-5); se cobra una sola
       --      multa por prestamo, la del tramo menor.
       ROUND(NVL(( SELECT MIN(vm.valor_multa)
                   FROM syn_valor_multa vm
                   WHERE i.dias_atraso BETWEEN vm.cant_dias_ini
                                           AND vm.cant_dias_ter ), 0)
             * (1 - i.porc_rebaja / 100))
FROM ( SELECT p.prestamoid                                       AS prestamoid,
              l.nombre_libro                                     AS libro,
              p.ejemplarid                                       AS ejemplarid,
              INITCAP(a.nombre || ' ' || a.apaterno || ' ' || a.amaterno)
                                                                 AS alumno,
              c.descripcion                                      AS carrera,
              -- Sin atraso = 0; si aun no se devuelve, se cuenta hasta hoy
              GREATEST(NVL(p.fecha_entrega, TRUNC(SYSDATE))
                       - p.fecha_termino, 0)                     AS dias_atraso,
              NVL(rm.porc_rebaja_multa, 0)                       AS porc_rebaja
       FROM syn_prestamo p
            JOIN syn_libro l
              ON l.libroid = p.libroid
            JOIN syn_alumno a
              ON a.alumnoid = p.alumnoid
            JOIN syn_carrera c
              ON c.carreraid = a.carreraid
            -- Outer join: no todas las carreras tienen convenio
            LEFT JOIN syn_rebaja_multa rm
              ON rm.carreraid = c.carreraid
       WHERE p.fecha_inicio >= ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -12)
         AND p.fecha_inicio <  ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -11)
       ORDER BY p.prestamoid
     ) i;

COMMIT;

-- 3.3 Informe (formato Figura 2)
SELECT correlativo            AS correlativo,
       fecha_proceso          AS fecha_proceso,
       prestamoid             AS prestamoid,
       libro                  AS libro,
       ejemplarid             AS ejemplarid,
       alumno                 AS alumno,
       carrera                AS carrera,
       dias_atraso_devolucion AS dias_atraso_devolucion,
       valor_multa            AS valor_multa
FROM syn_detalle_prestamo
ORDER BY correlativo;


/* =====================================================================
   SECCION 4 - USUARIO PRY2205_USER1
   CASO 3: OPTIMIZACION DE SENTENCIAS SQL
   ===================================================================== */

ALTER SESSION DISABLE PARALLEL QUERY;

-- ---------------------------------------------------------------------
-- CASO 3.1: VISTA RESUMEN MENSUAL DE PRESTAMOS POR CARRERA
-- Muestra el proceso del mes en curso.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_resumen_prestamo_mensual AS
SELECT ROWNUM                       AS correlativo,
       r.fecha_proceso              AS fecha_proceso,
       r.carrera                    AS carrera,
       r.total_alumnos_carrera      AS total_alumnos_carrera,
       r.total_alumnos_solicita_libro AS total_alumnos_solicita_libro,
       r.total_devol_en_plazo       AS total_devol_en_plazo,
       r.total_devol_fuera_plazo    AS total_devol_fuera_plazo,
       r.valor_total_multa          AS valor_total_multa
FROM ( SELECT d.fecha_proceso,
              c.descripcion                                      AS carrera,
              ( SELECT COUNT(*)
                FROM syn_priv_alumno a
                WHERE a.carreraid = c.carreraid )                AS total_alumnos_carrera,
              COUNT(DISTINCT d.alumno)                           AS total_alumnos_solicita_libro,
              SUM(CASE WHEN d.dias_atraso_devolucion = 0
                       THEN 1 ELSE 0 END)                        AS total_devol_en_plazo,
              SUM(CASE WHEN d.dias_atraso_devolucion > 0
                       THEN 1 ELSE 0 END)                        AS total_devol_fuera_plazo,
              ROUND(SUM(NVL(d.valor_multa, 0)))                  AS valor_total_multa
       FROM syn_priv_detalle d
            JOIN syn_priv_carrera c
              ON c.descripcion = d.carrera
       WHERE d.fecha_proceso = TO_CHAR(SYSDATE, 'MM/YYYY')
       GROUP BY d.fecha_proceso, c.carreraid, c.descripcion
       ORDER BY c.descripcion ASC
     ) r
WITH READ ONLY;

-- Informe (formato Figura 3)
SELECT *
FROM vw_resumen_prestamo_mensual
ORDER BY carrera ASC;

-- ---------------------------------------------------------------------
-- CASO 3.2: CREACION DE INDICES
-- ---------------------------------------------------------------------
-- Se actualizan las estadisticas con las filas que inserto PRY2205_USER2.
EXEC DBMS_STATS.GATHER_TABLE_STATS(ownname => 'PRY2205_USER1', tabname => 'DETALLE_PRESTAMO_MENSUAL', cascade => TRUE, estimate_percent => 100);

-- Plan de ejecucion ANTES de crear los indices
EXPLAIN PLAN FOR
SELECT * FROM vw_resumen_prestamo_mensual;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);

-- Analisis del plan inicial:
--   ALUMNO   TABLE ACCESS FULL, una vez por cada carrera del informe
--            -> indice por CARRERAID (clave foranea sin indice).
--   CARRERA  TABLE ACCESS FULL, se une por DESCRIPCION y no por su PK
--            -> indice por DESCRIPCION; incluye CARRERAID para resolver
--               el join solo con el indice, sin leer la tabla.
--   DETALLE  INDEX SKIP SCAN: la PK comienza con CORRELATIVO, no con la
--            columna del filtro -> indice que comienza con FECHA_PROCESO.
CREATE INDEX idx_alumno_carrera ON alumno (carreraid);
CREATE INDEX idx_carrera_descripcion ON carrera (descripcion, carreraid);
CREATE INDEX idx_detalle_fecha_carrera ON detalle_prestamo_mensual (fecha_proceso, carrera);

-- Plan de ejecucion DESPUES de crear los indices: las tres tablas se
-- acceden por indice y el costo baja (de 12 a 7 en Oracle Cloud).
EXPLAIN PLAN FOR
SELECT * FROM vw_resumen_prestamo_mensual;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);

-- Verificacion de los indices creados
SELECT index_name, table_name, column_name, column_position
FROM user_ind_columns
WHERE index_name LIKE 'IDX\_%' ESCAPE '\'
ORDER BY index_name, column_position;
