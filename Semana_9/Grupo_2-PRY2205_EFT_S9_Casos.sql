/* =====================================================================
   PRY2205 - Consulta de Bases de Datos
   Semana 9 - Evaluacion Final Transversal
   Caso: PANGOPLIN (tarjeta PANGO-CARD)

   Orden de ejecucion (cada seccion con la conexion que se indica):
     SECCION 1  ADMIN            usuarios, roles y privilegios  (Caso 1)
     SECCION 2  PRY2205_EFT      tablas, sinonimos y accesos    (Caso 1)
     SECCION 3  PRY2205_EFT_DES  informe de cobro mensual       (Caso 2)
     SECCION 4  PRY2205_EFT      vista e indices                (Caso 3)
     SECCION 5  PRY2205_EFT_CON  consulta de los informes       (Casos 2 y 3)
   ===================================================================== */


/* =====================================================================
   SECCION 1 - USUARIO ADMIN (Oracle Cloud)
   CASO 1: ESTRATEGIA DE SEGURIDAD
   Nota: en Oracle XE local se ejecuta con SYS/SYSTEM, anteponiendo
         ALTER SESSION SET "_ORACLE_SCRIPT" = TRUE;
         y reemplazando el tablespace DATA por USERS.
   ===================================================================== */
SHOW USER

-- Solo para volver a ejecutar todo desde cero (quitar los comentarios):
-- DROP USER pry2205_eft CASCADE;
-- DROP USER pry2205_eft_des CASCADE;
-- DROP USER pry2205_eft_con CASCADE;
-- DROP ROLE pry2205_rol_d;
-- DROP ROLE pry2205_rol_c;
-- DROP PUBLIC SYNONYM syn_cliente;
-- DROP PUBLIC SYNONYM syn_tarjeta;
-- DROP PUBLIC SYNONYM syn_cuota;
-- DROP PUBLIC SYNONYM syn_pago;
-- DROP PUBLIC SYNONYM syn_cobro_mensual;
-- DROP PUBLIC SYNONYM syn_info_cliente;

-- 1.1 Creacion de usuarios
-- Contraseñas: 12 o mas caracteres, minusculas, 2 mayusculas, 2 numeros y
-- sin el nombre de la cuenta.
-- EFT: dueño de las tablas del modelo.
CREATE USER pry2205_eft
IDENTIFIED BY "Pangoplin.Duenio_09"
DEFAULT TABLESPACE data
TEMPORARY TABLESPACE temp
QUOTA 10M ON data;

-- EFT_DES: desarrollador, construye el informe del Caso 2.
CREATE USER pry2205_eft_des
IDENTIFIED BY "Pangoplin.Desarr_09"
DEFAULT TABLESPACE data
TEMPORARY TABLESPACE temp
QUOTA 10M ON data;

-- EFT_CON: solo consulta los informes terminados.
CREATE USER pry2205_eft_con
IDENTIFIED BY "Pangoplin.Consul_09"
DEFAULT TABLESPACE data
TEMPORARY TABLESPACE temp
QUOTA 10M ON data;

-- 1.2 Creacion de roles
CREATE ROLE pry2205_rol_d;
CREATE ROLE pry2205_rol_c;

-- 1.3 Privilegios individuales
-- EFT es el unico dueño del modelo, por eso no se justifica un rol.
-- CREATE TABLE ya permite crear indices sobre las tablas propias
-- (no existe un privilegio de sistema CREATE INDEX).
GRANT CREATE SESSION TO pry2205_eft, pry2205_eft_des, pry2205_eft_con;
GRANT CREATE TABLE, CREATE VIEW, CREATE SEQUENCE,
      CREATE SYNONYM, CREATE PUBLIC SYNONYM TO pry2205_eft;

-- 1.4 Privilegios agrupados en un rol: son propios del perfil desarrollador
--     y los tendria cualquier otro desarrollador que se incorpore.
GRANT CREATE SEQUENCE, CREATE TRIGGER, CREATE TABLE TO pry2205_rol_d;

-- 1.5 Asignacion de roles. El rol C no tiene privilegios de sistema: solo
--     recibe lectura de los informes (secciones 3 y 4).
GRANT pry2205_rol_d TO pry2205_eft_des;
GRANT pry2205_rol_c TO pry2205_eft_con;

-- 1.6 Verificacion
SELECT username, default_tablespace, temporary_tablespace
FROM dba_users
WHERE username LIKE 'PRY2205\_EFT%' ESCAPE '\'
ORDER BY username;

SELECT grantee, privilege AS privilegio_o_rol
FROM dba_sys_privs
WHERE grantee LIKE 'PRY2205\_EFT%' ESCAPE '\'
   OR grantee IN ('PRY2205_ROL_D', 'PRY2205_ROL_C')
UNION ALL
SELECT grantee, granted_role
FROM dba_role_privs
WHERE grantee LIKE 'PRY2205\_EFT%' ESCAPE '\'
ORDER BY 1, 2;


/* =====================================================================
   SECCION 2 - USUARIO PRY2205_EFT
   CASO 1: TABLAS, SINONIMOS Y ACCESO A LOS DATOS
   ===================================================================== */
SHOW USER

-- 2.1 Creacion y poblado de tablas: ejecutar en esta misma conexion el
--     script PRY2205_EFT_S9_CreaEsquemaPoblado (forma B).sql

-- 2.2 Sinonimos PUBLICOS: objetos que tambien usan otros usuarios. Asi
--     PRY2205_EFT_DES y PRY2205_EFT_CON no conocen el dueño ni el nombre
--     real de las tablas. Solo las necesarias para el Caso 2.
CREATE OR REPLACE PUBLIC SYNONYM syn_cliente       FOR pry2205_eft.cliente;
CREATE OR REPLACE PUBLIC SYNONYM syn_tarjeta       FOR pry2205_eft.tarjeta_cliente;
CREATE OR REPLACE PUBLIC SYNONYM syn_cuota         FOR pry2205_eft.cuota_transac_tarjeta_cliente;
CREATE OR REPLACE PUBLIC SYNONYM syn_pago          FOR pry2205_eft.pago_mensual_tarjeta_cliente;
CREATE OR REPLACE PUBLIC SYNONYM syn_cobro_mensual FOR pry2205_eft.cobro_mensual_tarjeta;

-- 2.3 Sinonimos PRIVADOS: tablas que usa solamente PRY2205_EFT en la vista
--     del Caso 3, por lo que no es necesario que otros usuarios los vean.
CREATE OR REPLACE SYNONYM syn_priv_tipo_cliente FOR tipo_cliente;
CREATE OR REPLACE SYNONYM syn_priv_profesion    FOR profesion_oficio;
CREATE OR REPLACE SYNONYM syn_priv_comuna       FOR comuna;
CREATE OR REPLACE SYNONYM syn_priv_region       FOR region;

-- 2.4 Acceso a los datos. Un sinonimo no entrega permisos: se otorgan al
--     rol, y solo lectura de las cuatro tablas que usa el informe.
GRANT SELECT ON syn_cliente TO pry2205_rol_d;
GRANT SELECT ON syn_tarjeta TO pry2205_rol_d;
GRANT SELECT ON syn_cuota   TO pry2205_rol_d;
GRANT SELECT ON syn_pago    TO pry2205_rol_d;

-- 2.5 Tabla del informe: privilegio individual. DES debe poder ceder la
--     lectura a otro usuario, y WITH GRANT OPTION no se puede dar a un rol.
GRANT INSERT ON syn_cobro_mensual TO pry2205_eft_des;
GRANT SELECT ON syn_cobro_mensual TO pry2205_eft_des WITH GRANT OPTION;

-- 2.6 Verificacion
SELECT grantee, table_name, privilege, grantable
FROM user_tab_privs_made
WHERE grantee LIKE 'PRY2205%'
ORDER BY grantee, table_name, privilege;


/* =====================================================================
   SECCION 3 - USUARIO PRY2205_EFT_DES
   CASO 2: INFORME DE COBRO MENSUAL DE TARJETAS
   ===================================================================== */
SHOW USER

-- 3.1 Almacenamiento del informe
--     Periodo de proceso: no se escribe ninguna fecha fija. Se obtiene el
--     ultimo periodo registrado en los pagos, que es MARZO 2024 (202403).
--     Todas las cuotas y pagos se comparan contra ese unico valor.
INSERT INTO syn_cobro_mensual
      (fecha_proceso, nro_tarjeta, run_cliente, nombre_cliente,
       cupo_total_asignado, cupo_disponible_antes_pago, valor_pago_mes,
       saldo_pago_mes_ant, valor_total_pagar_mes, cupo_disponible_dp_pago,
       fecha_ultimo_pago)
SELECT cm.periodo,
       t.nro_tarjeta,
       c.numrun || '-' || c.dvrun,
       UPPER(TRIM(c.pnombre) || ' ' || TRIM(c.appaterno)),
       -- Los avances en efectivo ya estan incluidos en el cupo de compra
       t.cupo_compra + t.cupo_super_avance,
       t.cupo_disp_compra + t.cupo_disp_sp_avance,
       cm.valor_cuota_mes,
       NVL(pm.saldo_pendiente, 0),
       NVL(pm.saldo_pendiente, 0) + cm.valor_cuota_mes,
       t.cupo_disp_compra + t.cupo_disp_sp_avance + cm.valor_cuota_mes,
       -- La columna es obligatoria: una tarjeta sin pagos registrados
       -- queda con la fecha en que se solicito
       NVL(pm.fecha_ultimo_pago, t.fecha_solic_tarjeta)
FROM syn_cliente c
     JOIN syn_tarjeta t
       ON t.numrun = c.numrun
     -- Suma de las cuotas que vencen en el mes de proceso, por tarjeta
     JOIN ( SELECT ct.nro_tarjeta,
                   TO_NUMBER(TO_CHAR(ct.fecha_venc_cuota, 'YYYYMM')) AS periodo,
                   ROUND(SUM(ct.valor_cuota))                        AS valor_cuota_mes
            FROM syn_cuota ct
            WHERE TO_NUMBER(TO_CHAR(ct.fecha_venc_cuota, 'YYYYMM')) =
                  ( SELECT MAX(p.anno_mes_pago) FROM syn_pago p )
            GROUP BY ct.nro_tarjeta, TO_CHAR(ct.fecha_venc_cuota, 'YYYYMM')
            HAVING SUM(ct.valor_cuota) > 0
          ) cm
       ON cm.nro_tarjeta = t.nro_tarjeta
     -- Saldo por pagar y fecha del ultimo pago realizado, por tarjeta
     LEFT JOIN ( SELECT p.nro_tarjeta,
                        ROUND(SUM(p.saldo_por_pagar)) AS saldo_pendiente,
                        MAX(p.fecha_pago)             AS fecha_ultimo_pago
                 FROM syn_pago p
                 GROUP BY p.nro_tarjeta
               ) pm
       ON pm.nro_tarjeta = t.nro_tarjeta;

COMMIT;

-- 3.2 Informe (formato Figura 2), ordenado por periodo y monto a pagar
SELECT fecha_proceso                           AS fecha_proceso,
       nro_tarjeta                             AS nro_tarjeta,
       run_cliente                             AS run_cliente,
       nombre_cliente                          AS nombre_cliente,
       cupo_total_asignado                     AS cupo_total_asignado,
       cupo_disponible_antes_pago              AS cupo_disponible_antes_pago,
       valor_pago_mes                          AS valor_pago_mes,
       saldo_pago_mes_ant                      AS saldo_pago_mes_ant,
       valor_total_pagar_mes                   AS valor_total_pagar_mes,
       cupo_disponible_dp_pago                 AS cupo_disponible_dp_pago,
       TO_CHAR(fecha_ultimo_pago, 'DD/MM/YY')  AS fecha_ultimo_pago
FROM syn_cobro_mensual
ORDER BY fecha_proceso, valor_total_pagar_mes;

-- 3.3 Permiso de lectura para PRY2205_EFT_CON, a traves de su rol
GRANT SELECT ON syn_cobro_mensual TO pry2205_rol_c;


/* =====================================================================
   SECCION 4 - USUARIO PRY2205_EFT
   CASO 3: OPTIMIZACION DE SENTENCIAS SQL
   ===================================================================== */
SHOW USER

-- El servicio _high de Oracle Cloud ejecuta en paralelo: se desactiva
-- para que los planes de ejecucion sean comparables.
ALTER SESSION DISABLE PARALLEL QUERY;

-- ---------------------------------------------------------------------
-- CASO 3.1: VISTA CON LA INFORMACION COMPLETA DE CLIENTES
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_info_cliente_completa AS
SELECT ROW_NUMBER() OVER (ORDER BY c.numrun)               AS nro,
       -- LPAD alinea el RUN a la derecha, como en la Figura 3
       LPAD(TO_CHAR(c.numrun, 'FM99G999G999',
                    'NLS_NUMERIC_CHARACTERS='',.''')
            || '-' || c.dvrun, 12)                         AS run_cliente,
       INITCAP(TRIM(c.pnombre) || ' ' || TRIM(c.appaterno)) AS nombre_cliente,
       tc.nombre_tipo_cliente                              AS nombre_tipo_cliente,
       INITCAP(po.nombre_prof_ofic)                        AS profesion,
       co.nombre_comuna                                    AS nombre_comuna,
       r.nombre_region                                     AS nombre_region,
       CASE
          WHEN c.cod_tipo_cliente BETWEEN 10 AND 20 THEN 'ALTO INGRESO'
          WHEN c.cod_tipo_cliente = 30              THEN 'MEDIO INGRESO'
          ELSE 'BAJO INGRESO'
       END                                                 AS segmento_ingreso,
       NVL(t.nro_tarjeta, 0)                               AS numero_tarjeta
FROM syn_cliente c
     JOIN syn_priv_tipo_cliente tc
       ON tc.cod_tipo_cliente = c.cod_tipo_cliente
     JOIN syn_priv_profesion po
       ON po.cod_prof_ofic = c.cod_prof_ofic
     JOIN syn_priv_comuna co
       ON  co.cod_region    = c.cod_region
       AND co.cod_provincia = c.cod_provincia
       AND co.cod_comuna    = c.cod_comuna
     JOIN syn_priv_region r
       ON r.cod_region = co.cod_region
     -- Una sola tarjeta por cliente. LEFT JOIN: se incluyen todos los
     -- clientes, aunque no tengan tarjeta (quedan con 0)
     LEFT JOIN ( SELECT numrun,
                        MIN(nro_tarjeta) AS nro_tarjeta
                 FROM syn_tarjeta
                 GROUP BY numrun
               ) t
       ON t.numrun = c.numrun
ORDER BY nro
WITH READ ONLY;

-- Informe (formato Figura 3)
SELECT *
FROM vw_info_cliente_completa
ORDER BY nro ASC;

-- Permiso de lectura para PRY2205_EFT_CON, a traves de su rol, y sinonimo
-- publico para que no use el nombre real de la vista
CREATE OR REPLACE PUBLIC SYNONYM syn_info_cliente FOR pry2205_eft.vw_info_cliente_completa;
GRANT SELECT ON syn_info_cliente TO pry2205_rol_c;

-- ---------------------------------------------------------------------
-- CASO 3.2: CREACION DE INDICES
-- ---------------------------------------------------------------------
-- Plan de ejecucion ANTES de crear los indices
EXPLAIN PLAN FOR
SELECT * FROM vw_info_cliente_completa;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);

-- Analisis del plan inicial: TABLE ACCESS FULL en cinco tablas.
--   TARJETA_CLIENTE   se agrupa por NUMRUN, clave foranea sin indice.
--   CLIENTE           se lee completa (con FOTO y DIRECCION) aunque la
--                     vista usa solo nueve columnas.
--   COMUNA, PROFESION_OFICIO, TIPO_CLIENTE   se leen para el nombre, que
--                     no esta en el indice de su clave primaria.
--   REGION            ya se accede por su clave primaria.
-- La vista no tiene WHERE (muestra a todos los clientes), por eso un indice
-- solo ayuda si contiene todas las columnas que se necesitan: asi Oracle lee
-- el indice y no la tabla.
CREATE INDEX idx_tarjeta_numrun ON tarjeta_cliente (numrun, nro_tarjeta);
CREATE INDEX idx_cliente_info   ON cliente (numrun, dvrun, pnombre, appaterno,
                                            cod_tipo_cliente, cod_prof_ofic,
                                            cod_region, cod_provincia, cod_comuna);
CREATE INDEX idx_comuna_nombre  ON comuna (cod_region, cod_provincia, cod_comuna, nombre_comuna);
CREATE INDEX idx_profesion_nombre    ON profesion_oficio (cod_prof_ofic, nombre_prof_ofic);
CREATE INDEX idx_tipo_cliente_nombre ON tipo_cliente (cod_tipo_cliente, nombre_tipo_cliente);

-- Plan de ejecucion DESPUES de crear los indices: las cinco tablas pasan de
-- TABLE ACCESS FULL a INDEX FULL SCAN y el costo baja (de 19 a 8 en Oracle Cloud).
EXPLAIN PLAN FOR
SELECT * FROM vw_info_cliente_completa;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);

-- Verificacion de los indices creados
SELECT index_name, table_name, column_name, column_position
FROM user_ind_columns
WHERE index_name LIKE 'IDX\_%' ESCAPE '\'
ORDER BY index_name, column_position;


/* =====================================================================
   SECCION 5 - USUARIO PRY2205_EFT_CON
   CONSULTA DE LOS INFORMES (CASOS 2 Y 3)
   ===================================================================== */
SHOW USER

-- 5.1 Informe de cobro mensual (Caso 2), por sinonimo publico
SELECT fecha_proceso                           AS fecha_proceso,
       nro_tarjeta                             AS nro_tarjeta,
       run_cliente                             AS run_cliente,
       nombre_cliente                          AS nombre_cliente,
       cupo_total_asignado                     AS cupo_total_asignado,
       cupo_disponible_antes_pago              AS cupo_disponible_antes_pago,
       valor_pago_mes                          AS valor_pago_mes,
       saldo_pago_mes_ant                      AS saldo_pago_mes_ant,
       valor_total_pagar_mes                   AS valor_total_pagar_mes,
       cupo_disponible_dp_pago                 AS cupo_disponible_dp_pago,
       TO_CHAR(fecha_ultimo_pago, 'DD/MM/YY')  AS fecha_ultimo_pago
FROM syn_cobro_mensual
ORDER BY fecha_proceso, valor_total_pagar_mes;

-- 5.2 Informe de clientes (Caso 3), por sinonimo publico
SELECT *
FROM syn_info_cliente
ORDER BY nro ASC;

-- 5.3 Menor privilegio: esta consulta debe FALLAR (ORA-00942), porque
--     PRY2205_EFT_CON no tiene acceso a las tablas base.
-- SELECT * FROM syn_cliente;
