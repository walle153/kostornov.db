-- ============================================================================
-- 05_dml_transactions.sql
-- УП.11.01. База данных сервисного центра (PostgreSQL).
-- Шаг 5: изменение данных и транзакции D01-D04.
--
-- Порядок выполнения:
--   psql -U postgres -d service_center_db -f sql/05_dml_transactions.sql
--
-- Все изменения выполняются над отдельными тестовыми записями, основной
-- набор данных не разрушается. После D03 и D04 база возвращается
-- в исходное состояние.
-- ============================================================================

\connect service_center_db

-- ---------------------------------------------------------------------------
-- D01. Создание заказа и связанных позиций услуг в одной транзакции
--      с COMMIT. Атомарность: либо заказ и его позиции создаются вместе,
--      либо не создаются вовсе.
-- ---------------------------------------------------------------------------
BEGIN;

-- заказ и обе его позиции создаются одной инструкцией:
-- RETURNING передаёт идентификатор нового заказа в позиции
WITH new_order AS (
    INSERT INTO service_center.orders (device_id, employee_id, status,
                                       accepted_at, planned_completion)
    VALUES (12, 1, 'accepted', CURRENT_DATE, CURRENT_DATE + 7)
    RETURNING id
)
INSERT INTO service_center.order_items (order_id, service_id, quantity, price)
SELECT n.id, s.id, 1, s.price
FROM new_order n
CROSS JOIN (VALUES ('Диагностика устройства'),
                   ('Замена термопасты')) AS names(name)
JOIN service_center.services s ON s.name = names.name;

COMMIT;

-- проверка: заказ и его две позиции созданы согласованно
SELECT o.id, o.device_id, o.status, o.accepted_at,
       COUNT(oi.id) AS items,
       SUM(oi.quantity * oi.price) AS total
FROM service_center.orders o
LEFT JOIN service_center.order_items oi ON oi.order_id = o.id
WHERE o.id = (SELECT MAX(id) FROM service_center.orders)
GROUP BY o.id, o.device_id, o.status, o.accepted_at;

-- ---------------------------------------------------------------------------
-- D02. Изменение статуса заказа и связанных с завершением полей:
--      переход в 'completed' требует фактической дату завершения
--      (ограничение chk_orders_completed).
-- ---------------------------------------------------------------------------
UPDATE service_center.orders
SET status = 'completed',
    completed_at = CURRENT_DATE
WHERE id = (SELECT MAX(id) FROM service_center.orders)
  AND status = 'accepted';

SELECT id, status, accepted_at, completed_at
FROM service_center.orders
WHERE id = (SELECT MAX(id) FROM service_center.orders);

-- ---------------------------------------------------------------------------
-- D03. Удаление специально добавленной тестовой записи с соблюдением
--      ссылочной целостности: позиции тестового заказа удаляются
--      каскадно (ON DELETE CASCADE), сам заказ удаляется.
--      Тестовые записи из D01-D02 удаляются, основной набор не затронут.
--      Идентификатор удаляемого заказа сохраняется во временной таблице,
--      затем отдельной инструкцией проверяется, что позиций с этим
--      order_id не осталось (отдельный запрос видит состояние ПОСЛЕ
--      каскадного удаления, в отличие от подзапроса внутри CTE).
-- ---------------------------------------------------------------------------
BEGIN;
CREATE TEMP TABLE d03_deleted ON COMMIT DROP AS
    SELECT MAX(id) AS deleted_order_id FROM service_center.orders;

DELETE FROM service_center.orders
WHERE id = (SELECT deleted_order_id FROM d03_deleted);

-- проверка: ни заказа, ни его позиций не осталось
SELECT d.deleted_order_id,
       (SELECT COUNT(*) FROM service_center.order_items oi
         WHERE oi.order_id = d.deleted_order_id) AS leftover_items
FROM d03_deleted d;
COMMIT;

-- ---------------------------------------------------------------------------
-- D04. Изменение в транзакции с ROLLBACK: попытка изменить цену услуги.
--      После ROLLBACK исходные данные сохранены без изменений.
-- ---------------------------------------------------------------------------
SELECT id, name, price
FROM service_center.services
WHERE id = 1;

BEGIN;

UPDATE service_center.services
SET price = 999.99
WHERE id = 1;

-- цена изменена только внутри незавершённой транзакции
SELECT id, price, 'внутри транзакции' AS state
FROM service_center.services
WHERE id = 1;

ROLLBACK;

-- после ROLLBACK исходное значение восстановлено
SELECT id, price, 'после ROLLBACK' AS state
FROM service_center.services
WHERE id = 1;
