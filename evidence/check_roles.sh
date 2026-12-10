#!/usr/bin/env bash
# Негативные и позитивные проверки прав доступа (A10, A11).
# Выполняются отдельно от основного сценария развёртывания; каждая проверка —
# отдельное подключение psql под соответствующей ролью, SQL подаётся через stdin.
#
# Параметры подключения переопределяются переменными окружения PGHOST и PGPORT
# (по умолчанию localhost и 5433). Пароли ролей задаются администратором
# отдельно и запрашиваются psql интерактивно; в файлах проекта они не хранятся.
#
# Запуск: bash evidence/check_roles.sh > evidence/roles_check.txt
HOST="${PGHOST:-localhost}"
PORT="${PGPORT:-5433}"
DB="service_center_db"
ADMIN="psql -h $HOST -p $PORT -U postgres -d $DB -v ON_ERROR_STOP=1 -P pager=off"
OP="psql -h $HOST -p $PORT -U sc_operator_kostornov -d $DB -v ON_ERROR_STOP=1 -P pager=off"
OB="psql -h $HOST -p $PORT -U sc_observer_kostornov -d $DB -v ON_ERROR_STOP=1 -P pager=off"

check() { # $1 заголовок, $2 команда psql (строка с ролью), $3 ожидание
  local title="$1" cmd="$2" expect="$3"
  echo "### $title [ожидается: $expect]"
  eval "$cmd" 2>&1 | sed 's/^/    /' | head -6
  echo ""
}

echo "=================================================================="
echo "ПРОВЕРКА ПРАВ ДОСТУПА: роли sc_operator_kostornov / sc_observer_kostornov"
echo "=================================================================="

check "Оператор: SELECT клиентов (разрешено)" \
  "$OP -f -" OK <<'SQL'
SELECT COUNT(*) AS clients_visible FROM service_center.clients;
SQL

check "Оператор: INSERT заказа (разрешено)" \
  "$OP -f -" OK <<'SQL'
INSERT INTO service_center.orders (device_id, employee_id, status, accepted_at)
VALUES (3, 2, 'accepted', CURRENT_DATE);
SQL

check "Оператор: UPDATE своего заказа (разрешено)" \
  "$OP -f -" OK <<'SQL'
UPDATE service_center.orders SET status = 'in_progress'
WHERE id = (SELECT MAX(id) FROM service_center.orders);
SQL

check "Оператор: INSERT позиции своего заказа (разрешено)" \
  "$OP -f -" OK <<'SQL'
INSERT INTO service_center.order_items (order_id, service_id, quantity, price)
SELECT MAX(id), 1, 1, 500.00 FROM service_center.orders;
SQL

check "Оператор: DELETE заказа (запрещено)" \
  "$OP -f -" DENY <<'SQL'
DELETE FROM service_center.orders WHERE id = 51;
SQL

check "Оператор: INSERT в справочник услуг (запрещено)" \
  "$OP -f -" DENY <<'SQL'
INSERT INTO service_center.services (name, price) VALUES ('Новая услуга', 100);
SQL

check "Оператор: UPDATE цены услуги (запрещено)" \
  "$OP -f -" DENY <<'SQL'
UPDATE service_center.services SET price = 1 WHERE id = 1;
SQL

check "Оператор: DELETE из справочника (запрещено)" \
  "$OP -f -" DENY <<'SQL'
DELETE FROM service_center.device_types WHERE id = 1;
SQL

check "Оператор: CREATE TABLE (запрещено — нет права CREATE на схему)" \
  "$OP -f -" DENY <<'SQL'
CREATE TABLE service_center.t_x (id int);
SQL

check "Наблюдатель: SELECT заказов (разрешено)" \
  "$OB -f -" OK <<'SQL'
SELECT COUNT(*) AS orders_visible FROM service_center.orders;
SQL

check "Наблюдатель: SELECT позиций (разрешено)" \
  "$OB -f -" OK <<'SQL'
SELECT COUNT(*) AS items_visible FROM service_center.order_items;
SQL

check "Наблюдатель: INSERT (запрещено)" \
  "$OB -f -" DENY <<'SQL'
INSERT INTO service_center.orders (device_id, employee_id, status, accepted_at)
VALUES (3, 2, 'accepted', CURRENT_DATE);
SQL

check "Наблюдатель: UPDATE (запрещено)" \
  "$OB -f -" DENY <<'SQL'
UPDATE service_center.orders SET status = 'completed' WHERE id = 1;
SQL

check "Наблюдатель: DELETE (запрещено)" \
  "$OB -f -" DENY <<'SQL'
DELETE FROM service_center.order_items WHERE id = 1;
SQL

check "Наблюдатель: CREATE TABLE (запрещено)" \
  "$OB -f -" DENY <<'SQL'
CREATE TABLE service_center.t_y (id int);
SQL

check "Наблюдатель: ALTER TABLE (запрещено)" \
  "$OB -f -" DENY <<'SQL'
ALTER TABLE service_center.orders ADD COLUMN zzz int;
SQL

check "Атрибуты ролей: SUPERUSER/CREATEDB/CREATEROLE отключены" \
  "$ADMIN -f -" OK <<'SQL'
SELECT rolname, rolsuper, rolcreatedb, rolcreaterole, rolinherit
FROM pg_roles
WHERE rolname IN ('sc_operator_kostornov', 'sc_observer_kostornov')
ORDER BY rolname;
SQL

check "Владелец рабочих объектов — postgres (роли объектами не владеют)" \
  "$ADMIN -f -" OK <<'SQL'
SELECT tableowner, COUNT(*) AS tables_owned
FROM pg_tables WHERE schemaname = 'service_center'
GROUP BY tableowner ORDER BY tableowner;
SQL

check "Права роли PUBLIC на схему и таблицы отсутствуют" \
  "$ADMIN -f -" OK <<'SQL'
SELECT has_schema_privilege('public', 'service_center', 'USAGE')  AS public_usage_schema,
       has_schema_privilege('public', 'service_center', 'CREATE') AS public_create_schema,
       has_table_privilege('public', 'service_center.orders', 'SELECT') AS public_select_orders,
       has_table_privilege('public', 'service_center.orders', 'INSERT') AS public_insert_orders,
       has_table_privilege('public', 'service_center.orders', 'DELETE') AS public_delete_orders;
SQL

echo "=================================================================="
echo "Очистка тестовых записей (из сеанса владельца объектов)"
echo "=================================================================="
$ADMIN <<'SQL' 2>&1 | sed 's/^/    /'
-- тестовый заказ оператора — последний вставленный; позиции удаляются каскадно
DELETE FROM service_center.orders
WHERE id = (SELECT MAX(id) FROM service_center.orders);
SELECT 'итого заказов после очистки: ' || COUNT(*) FROM service_center.orders;
SELECT 'итого позиций после очистки: ' || COUNT(*) FROM service_center.order_items;
SQL
