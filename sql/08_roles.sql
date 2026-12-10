-- ============================================================================
-- 08_roles.sql
-- УП.11.01. База данных сервисного центра (PostgreSQL).
-- Шаг 8: разграничение прав доступа (роли прикладного уровня).
--
-- Порядок выполнения:
--   psql -U postgres -d service_center_db -f sql/08_roles.sql
--
-- Модель доступа (по ТЗ):
--   * владелец объектов   — администрация БД, не для прикладной работы;
--   * оператор (LOGIN)    — чтение + INSERT/UPDATE заказов и позиций,
--                           без DELETE, DDL и изменения справочников;
--   * наблюдатель (LOGIN) — только чтение всех рабочих таблиц.
--
-- Имена ролей уникальны на общем сервере (префикс sc_ + фамилия проекта).
-- Пароли НЕ хранятся в файлах проекта: они назначаются интерактивно
-- от администратора, например:
--   psql -U postgres -d service_center_db \
--        -c "ALTER ROLE sc_operator_kostornov PASSWORD :'operator_pw';" \
--        -v operator_pw='<вводится с клавиатуры>'
-- Документированный порядок безопасного назначения паролей приведён в README.
-- ============================================================================

\connect service_center_db

-- ---------------------------------------------------------------------------
-- 1. Прикладные роли (LOGIN, без повышенных прав)
-- ---------------------------------------------------------------------------
-- роли создаются без SUPERUSER, CREATEDB, CREATEROLE и INHERIT-наследования
-- привилегий групповых ролей; пароль назначается отдельно интерактивно
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'sc_operator_kostornov') THEN
        CREATE ROLE sc_operator_kostornov LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'sc_observer_kostornov') THEN
        CREATE ROLE sc_observer_kostornov LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE;
    END IF;
END;
$$;

-- ---------------------------------------------------------------------------
-- 2. Очистка лишних прав PUBLIC в пределах собственной базы и схемы
-- ---------------------------------------------------------------------------
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
REVOKE ALL ON SCHEMA service_center FROM PUBLIC;

-- ---------------------------------------------------------------------------
-- 3. Общие права на схему: только USAGE
-- ---------------------------------------------------------------------------
GRANT USAGE ON SCHEMA service_center TO sc_operator_kostornov;
GRANT USAGE ON SCHEMA service_center TO sc_observer_kostornov;

-- ---------------------------------------------------------------------------
-- 4. Наблюдатель: чтение всех рабочих таблиц, ничего больше
-- ---------------------------------------------------------------------------
GRANT SELECT ON ALL TABLES IN SCHEMA service_center TO sc_observer_kostornov;

-- ---------------------------------------------------------------------------
-- 5. Оператор: чтение всех таблиц; изменение только заказов и позиций;
--    доступ к последовательностям, необходимый для вставки
-- ---------------------------------------------------------------------------
GRANT SELECT ON ALL TABLES IN SCHEMA service_center TO sc_operator_kostornov;
GRANT INSERT, UPDATE ON TABLE service_center.orders,
                            service_center.order_items TO sc_operator_kostornov;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA service_center TO sc_operator_kostornov;

-- на случай будущих таблиц: права оператора и наблюдателя по умолчанию
ALTER DEFAULT PRIVILEGES IN SCHEMA service_center GRANT SELECT ON TABLES TO sc_observer_kostornov;
ALTER DEFAULT PRIVILEGES IN SCHEMA service_center GRANT SELECT ON TABLES TO sc_operator_kostornov;
ALTER DEFAULT PRIVILEGES IN SCHEMA service_center GRANT INSERT, UPDATE ON TABLES TO sc_operator_kostornov;
ALTER DEFAULT PRIVILEGES IN SCHEMA service_center GRANT USAGE ON SEQUENCES TO sc_operator_kostornov;

-- ---------------------------------------------------------------------------
-- 6. Контроль: явное снятие запрещённых прав у оператора и наблюдателя
--    (DELETE, изменение справочников, последовательности наблюдателя, DDL)
-- ---------------------------------------------------------------------------
-- оператору запрещено менять и удалять данные справочников
REVOKE INSERT, UPDATE, DELETE ON TABLE service_center.device_types,
                                       service_center.clients,
                                       service_center.employees,
                                       service_center.services
    FROM sc_operator_kostornov;
-- оператору запрещено удалять заказы и позиции
REVOKE DELETE ON TABLE service_center.orders, service_center.order_items
    FROM sc_operator_kostornov;
-- наблюдателю запрещены любые изменения данных и доступ к последовательностям
REVOKE INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA service_center
    FROM sc_observer_kostornov;
REVOKE USAGE ON ALL SEQUENCES IN SCHEMA service_center
    FROM sc_observer_kostornov;

-- ---------------------------------------------------------------------------
-- 7. Проверка итоговой матрицы прав
-- ---------------------------------------------------------------------------
SELECT grantee, table_name, privilege_type
FROM information_schema.role_table_grants
WHERE table_schema = 'service_center'
  AND grantee IN ('sc_operator_kostornov', 'sc_observer_kostornov')
ORDER BY grantee, table_name, privilege_type;

-- ---------------------------------------------------------------------------
-- 8. Контроль отсутствия повышенных прав, владения объектами и прав PUBLIC
--    (ожидается: rolsuper/rolcreatedb/rolcreaterole = f; все объекты
--    принадлежат postgres; у PUBLIC нет прав на схему и таблицы)
-- ---------------------------------------------------------------------------
SELECT rolname, rolsuper, rolcreatedb, rolcreaterole, rolinherit
FROM pg_roles
WHERE rolname IN ('sc_operator_kostornov', 'sc_observer_kostornov')
ORDER BY rolname;

SELECT tableowner, COUNT(*) AS tables_owned
FROM pg_tables
WHERE schemaname = 'service_center'
GROUP BY tableowner
ORDER BY tableowner;

SELECT has_schema_privilege('public', 'service_center', 'USAGE')  AS public_usage_schema,
       has_schema_privilege('public', 'service_center', 'CREATE') AS public_create_schema,
       has_table_privilege('public', 'service_center.orders', 'SELECT') AS public_select_orders,
       has_table_privilege('public', 'service_center.orders', 'INSERT') AS public_insert_orders,
       has_table_privilege('public', 'service_center.orders', 'DELETE') AS public_delete_orders;
