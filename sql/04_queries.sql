-- ============================================================================
-- 04_queries.sql
-- УП.11.01. База данных сервисного центра (PostgreSQL).
-- Шаг 4: обязательные запросы выборки Q01-Q10.
--
-- Порядок выполнения:
--   psql -U postgres -d service_center_db -f sql/04_queries.sql
--
-- Каждый запрос имеет комментарий о назначении. Имена объектов соответствуют
-- схеме service_center (см. design/data_dictionary.md).
-- ============================================================================

\connect service_center_db

-- ---------------------------------------------------------------------------
-- Q01. Получить активные заказы (принятые и выполняемые) за заданный период
--      с сортировкой по дате приёма.
--      Средства: WHERE, IN, BETWEEN, ORDER BY.
-- ---------------------------------------------------------------------------
SELECT o.id,
       o.status,
       o.accepted_at,
       o.planned_completion,
       d.model
FROM service_center.orders o
JOIN service_center.devices d ON d.id = o.device_id
WHERE o.status IN ('accepted', 'in_progress')
  AND o.accepted_at BETWEEN DATE '2026-11-01' AND DATE '2026-12-07'
ORDER BY o.accepted_at, o.id;

-- ---------------------------------------------------------------------------
-- Q02. Найти клиента или устройство по части наименования / имени.
--      Средства: ILIKE (поиск без учёта регистра).
-- ---------------------------------------------------------------------------
-- Q02a. Клиенты, в имени которых встречается «Мар»
SELECT id, full_name, phone
FROM service_center.clients
WHERE full_name ILIKE '%мар%'
ORDER BY full_name;

-- Q02b. Устройства, в модели которых встречается «galaxy»
SELECT d.id, d.model, t.name AS device_type, c.full_name AS owner
FROM service_center.devices d
JOIN service_center.device_types t ON t.id = d.device_type_id
JOIN service_center.clients c ON c.id = d.client_id
WHERE d.model ILIKE '%galaxy%'
ORDER BY d.id;

-- ---------------------------------------------------------------------------
-- Q03. Вывести заказы с данными клиента, устройства и ответственного
--      сотрудника (соединение четырёх таблиц).
--      Средства: JOIN не менее трёх таблиц.
-- ---------------------------------------------------------------------------
SELECT o.id AS order_id,
       o.accepted_at,
       o.status,
       c.full_name  AS client,
       d.model      AS device,
       e.full_name  AS employee
FROM service_center.orders o
JOIN service_center.devices   d ON d.id = o.device_id
JOIN service_center.clients   c ON c.id = d.client_id
JOIN service_center.employees e ON e.id = o.employee_id
ORDER BY o.id
LIMIT 10;

-- ---------------------------------------------------------------------------
-- Q04. Вывести всех клиентов, включая тех, у кого нет заказов,
--      с количеством их заказов.
--      Средства: LEFT JOIN, COUNT, GROUP BY.
-- ---------------------------------------------------------------------------
SELECT c.id,
       c.full_name,
       COUNT(o.id) AS orders_count
FROM service_center.clients c
LEFT JOIN service_center.devices d  ON d.client_id = c.id
LEFT JOIN service_center.orders  o  ON o.device_id = d.id
GROUP BY c.id, c.full_name
ORDER BY orders_count DESC, c.id;

-- ---------------------------------------------------------------------------
-- Q05. Рассчитать стоимость каждого заказа с учётом количества
--      и цены позиций.
--      Средства: SUM, GROUP BY (стоимость позиции = quantity * price).
-- ---------------------------------------------------------------------------
SELECT o.id AS order_id,
       o.status,
       SUM(oi.quantity * oi.price) AS total_cost
FROM service_center.orders o
JOIN service_center.order_items oi ON oi.order_id = o.id
GROUP BY o.id, o.status
ORDER BY total_cost DESC
LIMIT 10;

-- ---------------------------------------------------------------------------
-- Q06. Найти сотрудников, обработавших не менее 5 завершённых заказов.
--      Средства: GROUP BY, HAVING.
-- ---------------------------------------------------------------------------
SELECT e.id,
       e.full_name,
       e.position,
       COUNT(o.id) AS completed_orders
FROM service_center.employees e
LEFT JOIN service_center.orders o ON o.employee_id = e.id
                                AND o.status = 'completed'
GROUP BY e.id, e.full_name, e.position
HAVING COUNT(o.id) >= 5
ORDER BY completed_orders DESC, e.id;

-- ---------------------------------------------------------------------------
-- Q07. Найти заказы, стоимость которых превышает среднюю стоимость
--      заказов с позициями.
--      Средства: CTE, агрегирование, подзапрос.
-- ---------------------------------------------------------------------------
WITH order_totals AS (
    SELECT oi.order_id,
           SUM(oi.quantity * oi.price) AS total_cost
    FROM service_center.order_items oi
    GROUP BY oi.order_id
)
SELECT t.order_id,
       t.total_cost,
       ROUND((SELECT AVG(total_cost) FROM order_totals), 2) AS avg_cost
FROM order_totals t
WHERE t.total_cost > (SELECT AVG(total_cost) FROM order_totals)
ORDER BY t.total_cost DESC
LIMIT 10;

-- ---------------------------------------------------------------------------
-- Q08. Вывести просроченные незавершённые заказы: план завершения
--      уже пройден, но заказ не завершён и не отменён.
--      Средства: сравнение дат, фильтрация по статусу.
-- ---------------------------------------------------------------------------
SELECT o.id,
       o.status,
       o.accepted_at,
       o.planned_completion,
       CURRENT_DATE - o.planned_completion AS days_overdue
FROM service_center.orders o
WHERE o.status IN ('accepted', 'in_progress')
  AND o.planned_completion < CURRENT_DATE
ORDER BY days_overdue DESC;

-- ---------------------------------------------------------------------------
-- Q09. Сформировать список наиболее востребованных услуг (топ-5)
--      по суммарному количеству использований.
--      Средства: JOIN, GROUP BY, ORDER BY, LIMIT.
-- ---------------------------------------------------------------------------
SELECT s.id,
       s.name,
       COUNT(oi.order_id)   AS used_in_orders,
       SUM(oi.quantity)     AS total_quantity,
       SUM(oi.quantity * oi.price) AS earned
FROM service_center.services s
JOIN service_center.order_items oi ON oi.service_id = s.id
GROUP BY s.id, s.name
ORDER BY total_quantity DESC, earned DESC, s.name
LIMIT 5;

-- ---------------------------------------------------------------------------
-- Q10. Сформировать сводку по заказам за выбранный месяц (ноябрь 2026):
--      количество по статусам и стоимость завершённых заказов.
--      Средства: агрегирование, CASE и FILTER.
-- ---------------------------------------------------------------------------
SELECT
    COUNT(*)                                            AS orders_total,
    COUNT(*) FILTER (WHERE o.status = 'accepted')       AS accepted,
    COUNT(*) FILTER (WHERE o.status = 'in_progress')    AS in_progress,
    COUNT(*) FILTER (WHERE o.status = 'completed')      AS completed,
    COUNT(*) FILTER (WHERE o.status = 'cancelled')      AS cancelled,
    COALESCE(SUM(ot.total_cost) FILTER
        (WHERE o.status = 'completed'), 0)              AS completed_total_cost
FROM service_center.orders o
LEFT JOIN (
    SELECT oi.order_id,
           SUM(oi.quantity * oi.price) AS total_cost
    FROM service_center.order_items oi
    GROUP BY oi.order_id
) ot ON ot.order_id = o.id
WHERE o.accepted_at BETWEEN DATE '2026-11-01' AND DATE '2026-11-30';
