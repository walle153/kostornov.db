-- Негативные проверки ограничений целостности (A03, A04).
-- Выполняются отдельно от основного сценария развёртывания; каждая проверка
-- должна завершаться отказом PostgreSQL, данные не изменяются.
-- Запуск: psql -U postgres -d service_center_db -f evidence/check_constraints.sql (без ON_ERROR_STOP)
\pset pager off
\echo '=== A03: заказ с несуществующим устройством (внешний ключ) ==='
INSERT INTO service_center.orders (device_id, employee_id, status, accepted_at)
VALUES (99999, 1, 'accepted', CURRENT_DATE);

\echo '=== A04.1: дубликат уникального телефона клиента (UNIQUE) ==='
INSERT INTO service_center.clients (full_name, phone, email)
VALUES ('Тестовый Тест Тестович', '+7922100001', 'test.test@example.com');

\echo '=== A04.2: позиция заказа с нулевым количеством (CHECK quantity > 0) ==='
INSERT INTO service_center.order_items (order_id, service_id, quantity, price)
VALUES (1, 1, 0, 500.00);

\echo '=== A04.3: устройство без обязательной модели (NOT NULL) ==='
INSERT INTO service_center.devices (client_id, device_type_id)
VALUES (1, 1);

\echo '=== A04.4: завершённый заказ без фактической даты (CHECK chk_orders_completed) ==='
UPDATE service_center.orders SET completed_at = NULL WHERE id = 1;

\echo '=== A04.5: плановая дата раньше даты приёма (CHECK chk_orders_dates) ==='
INSERT INTO service_center.orders (device_id, employee_id, status,
                                   accepted_at, planned_completion)
VALUES (1, 1, 'accepted', DATE '2026-12-01', DATE '2026-11-01');

\echo '=== A04.6: недопустимый статус заказа (CHECK chk_orders_status) ==='
INSERT INTO service_center.orders (device_id, employee_id, status)
VALUES (1, 1, 'unknown_status');

\echo '=== A04.7: отрицательная цена услуги (CHECK price >= 0) ==='
INSERT INTO service_center.services (name, price)
VALUES ('Тест отрицательной цены', -100.00);

\echo '=== A04.8: дата завершения раньше даты приёма (CHECK chk_orders_completion_date) ==='
INSERT INTO service_center.orders (device_id, employee_id, status,
                                   accepted_at, planned_completion, completed_at)
VALUES (1, 1, 'completed', DATE '2026-12-01', DATE '2026-12-05', DATE '2026-11-30');
