-- ============================================================================
-- 06_benchmark_data.sql
-- УП.11.01. База данных сервисного центра (PostgreSQL).
-- Шаг 6: дополнительный нагрузочный набор данных.
--
-- Порядок выполнения:
--   psql -U postgres -d service_center_db -f sql/06_benchmark_data.sql
--
-- Доводит число заказов до 10 500 (суммарно с основным набором),
-- для каждой загрузочной позиции создаётся 1-3 услуги (порядка 20 000
-- позиций). Данные корректны с точки зрения всех внешних ключей и
-- ограничений; даты и ключи разнообразны, что позволяет подобрать
-- селективные условия поиска. Генерация выполняется SQL-средствами
-- (generate_series), что воспроизводимо и не зависит от ручного ввода.
-- ============================================================================

\connect service_center_db

BEGIN;

-- 10 450 дополнительных заказов: суммарно 50 + 10 450 = 10 500 заказов.
-- Дата приёма отсчитывается от 01.12.2024 (738 дней). Для завершённых
-- заказов приём ограничен 03.12.2026, чтобы фактическая дата завершения
-- (приём + 1..6 дней) не превышала дату замера 10.12.2026; факт всегда
-- не раньше приёма (chk_orders_completion_date). Плановая дата отсчитывается
-- от той же базовой даты приёма, поэтому не раньше приёма (chk_orders_dates).
WITH src AS (
    SELECT g,
           DATE '2024-12-01' + (g % 738) AS base_accepted
    FROM generate_series(1, 10450) AS g
)
INSERT INTO service_center.orders (device_id, employee_id, status,
                                   accepted_at, planned_completion, completed_at)
SELECT
    1 + (g % 29),                                   -- устройства 1-29
    1 + (g % 4),                                    -- сотрудники 1-4
    CASE g % 10
        WHEN 0 THEN 'completed'
        WHEN 1 THEN 'completed'
        WHEN 2 THEN 'completed'
        WHEN 3 THEN 'completed'
        WHEN 4 THEN 'in_progress'
        WHEN 5 THEN 'in_progress'
        WHEN 6 THEN 'accepted'
        WHEN 7 THEN 'accepted'
        ELSE 'cancelled'
    END,
    CASE WHEN g % 10 < 4
         THEN LEAST(base_accepted, DATE '2026-12-03')
         ELSE base_accepted END,                    -- приём за ~2 года
    base_accepted + 3 + (g % 15),                   -- план: +3..17 дней
    CASE WHEN g % 10 < 4
         THEN LEAST(base_accepted, DATE '2026-12-03') + 1 + (g % 6)  -- факт: приём +1..6
         ELSE NULL END                              -- факт только для completed
FROM src;

-- позиции нагрузочных заказов: 2 услуги на заказ (около 20 900 строк)
INSERT INTO service_center.order_items (order_id, service_id, quantity, price)
SELECT o.id,
       s.id,
       1 + ((o.id + s.id) % 2),
       s.price
FROM service_center.orders o
CROSS JOIN generate_series(1, 10) AS svc
JOIN service_center.services s
     ON s.id = svc
WHERE o.id > 50                                   -- только нагрузочные заказы
  AND ((o.id + svc) % 5) = 1;                     -- 2 услуги на заказ

COMMIT;

-- обновление статистики для планировщика
ANALYZE service_center.orders;
ANALYZE service_center.order_items;

-- контрольный подсчёт итоговых объёмов
SELECT 'orders'      AS table_name, COUNT(*) FROM service_center.orders
UNION ALL
SELECT 'order_items',               COUNT(*) FROM service_center.order_items;
