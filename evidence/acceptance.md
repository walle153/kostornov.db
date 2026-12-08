# Протокол приёмочных проверок A01–A13

Проект: база данных сервисного центра, УП.11.01.
СУБД: PostgreSQL 19.0, локальный экземпляр (порт 5433).
Каждая проверка выполнена на фактически развёрнутой базе; для ожидаемых
отказов приведены реальные сообщения PostgreSQL. Материалы-подтверждения —
в каталоге `evidence/`.

| Код | Действие (проверка) | Ожидаемый результат | Фактический результат | Статус | Подтверждение |
| --- | --- | --- | --- | --- | --- |
| A01 | Сверка ER-диаграммы и словаря данных с фактической схемой (`\d service_center.*`) | Полное соответствие: 7 таблиц, поля, ключи, ограничения | Соответствует: те же 7 таблиц, типы, PK/FK/UNIQUE/CHECK/DEFAULT | Пройден | design/erd.png, design/data_dictionary.md, sql/02_schema.sql |
| A02 | Развёртывание с нуля: 01→02→03 на чистом экземпляре | База, схема, не менее 6 связанных таблиц создаются SQL-скриптами | Создано: база service_center_db, схема service_center, 7 таблиц (включая таблицу связи M:N order_items) | Пройден | artifacts/step01–step02 (выполнение скриптов), sql/01–02 |
| A03 | Вставка заказа с несуществующим device_id = 99999 | Отказ: нарушение внешнего ключа | Отказ: `ERROR: insert or update on table "orders" violates foreign key constraint "orders_device_id_fkey"; DETAIL: Key (device_id)=(99999) is not present in table "devices".` | Пройден | evidence/constraints_check.txt (A03) |
| A04 | Негативные проверки: дубликат phone (UNIQUE); quantity = 0 (CHECK); NULL в model (NOT NULL); завершённый заказ без completed_at (CHECK); плановая дата раньше даты приёма (CHECK); недопустимый статус (CHECK); отрицательная цена услуги (CHECK) | Все 7 операций отклоняются | Все 7 отклонены с сообщениями: `duplicate key value violates unique constraint "clients_phone_key"`, `violates check constraint "chk_items_quantity"`, `violates not-null constraint`, `"chk_orders_completed"`, `"chk_orders_dates"`, `"chk_orders_status"`, `"chk_services_price"` | Пройден | evidence/constraints_check.txt (A04.1–A04.7) |
| A05 | Сверка объёмов наборов данных | Основной: 20/30/5/10/50/≥100; нагрузочный: заказов ≥ 10 000 | Основной: клиентов 20, устройств 30, сотрудников 5, услуг 10, заказов 50, позиций 110; нагрузочный: заказов 10 500, позиций 21 010; все зависимости корректны | Пройден | sql/03_seed.sql, sql/06_benchmark_data.sql, итоговые подсчёты в evidence/restore_check.txt |
| A06 | Выполнение запросов Q01–Q10 на основном наборе | Каждый запрос возвращает содержательный результат по своему назначению | Q01: 14 активных заказов за ноябрь–декабрь 2026; Q02: поиск по ILIKE (клиент «Мар…», устройства «Galaxy»); Q03: заказы с клиентом, устройством и сотрудником (4 таблицы); Q04: 20 клиентов, у №20 — 0 заказов; Q05: стоимость каждого заказа; Q06: 2 сотрудника с ≥ 5 завершёнными заказами; Q07: заказы дороже средней стоимости 9 912,00; Q08: 10 просроченных незавершённых; Q09: топ-5 услуг; Q10: сводка за ноябрь 2026 (25 заказов, 4 завершённых, 41 000,00) | Пройден | artifacts/step04_queries.txt, sql/04_queries.sql |
| A07 | D01: создание заказа с двумя позициями в одной транзакции (data-modifying CTE, COMMIT); D02: перевод заказа в completed с датой; D03: удаление тестовой записи | Атомарное создание; корректное изменение; удаление без нарушения ссылочной целостности | D01: заказ и 2 позиции созданы одной инструкцией, COMMIT; D02: status='completed', completed_at заполнена (ограничение chk_orders_completed соблюдено); D03: заказ удалён, позиции удалены каскадно (ON DELETE CASCADE), остатков нет | Пройден | artifacts/step05_dml.txt, sql/05_dml_transactions.sql |
| A08 | D04: UPDATE цены услуги в транзакции с ROLLBACK | После ROLLBACK исходные данные сохранены | Внутри транзакции price = 999,99; после ROLLBACK price = 500,00 (исходное) | Пройден | artifacts/step05_dml.txt (D04) |
| A09 | Три дополнительных индекса (I01–I03) и два сравнения планов на нагрузочном наборе (10 500 заказов) после ANALYZE | Индексы созданы без дублирования PK/UNIQUE; планы до/после зафиксированы; результаты выборок совпадают | Созданы idx_order_items_order_id, idx_orders_device_id, idx_orders_status_accepted_at. P1 (Q01): Seq Scan orders → Bitmap Index Scan; 1,509 мс → 0,496 мс; буферов 89 → 40; сортировка 6 842 строк сохранена. P2 (история устройства №7): Seq Scan orders → Bitmap Index Scan по idx_orders_device_id; 2,969 мс → 2,384 мс; Seq Scan по order_items сохраняется планировщиком (21 010 строк соединяются с ~727 заказами — индекс по order_id используется вложенными циклами при точечных выборках); результаты совпали (727 строк) | Пройден | evidence/plans_before.txt, evidence/plans_after.txt, sql/07_indexes.sql |
| A10 | Оператор sc_operator_kostornov: SELECT; INSERT/UPDATE заказа и позиции; DELETE; INSERT/UPDATE справочников; CREATE TABLE | Разрешённые выполняются, запрещённые отклоняются | SELECT 20 клиентов; INSERT заказа — `INSERT 0 1`; UPDATE заказа — `UPDATE 1`; INSERT позиции — `INSERT 0 1`; DELETE заказа — `ERROR: permission denied for table orders`; INSERT в services — `ERROR: permission denied for table services`; UPDATE services — отказ; DELETE device_types — отказ; CREATE TABLE — `ERROR: permission denied for schema service_center` | Пройден | evidence/roles_check.txt (блок «Оператор») |
| A11 | Наблюдатель sc_observer_kostornov: SELECT всех таблиц; INSERT/UPDATE/DELETE; CREATE/ALTER TABLE | Чтение разрешено, любые изменения и DDL отклоняются | SELECT заказов — 10 500; SELECT позиций — 21 010; INSERT — `ERROR: permission denied for table orders`; UPDATE — отказ; DELETE — отказ; CREATE TABLE — `permission denied for schema service_center`; ALTER TABLE — `ERROR: must be owner of table orders` | Пройден | evidence/roles_check.txt (блок «Наблюдатель») |
| A12 | pg_dump (custom) → восстановление в отдельную базу service_center_restore_test → сверка | Копия восстанавливается без изменения оригинала; таблицы, записи, ограничения и индексы совпадают | Дамп 232 КБ восстановлен; по всем 7 таблицам количество строк совпало (orders 10 500, order_items 21 010 и др.); три дополнительных индекса восстановлены; ограничения восстановлены (orders — 12, order_items — 11 и т. д.); контрольные суммы orders совпали (Σ id = 55 140 700, 10 500 строк); тестовая база после сверки удалена | Пройден | evidence/restore_check.txt, backup/database.dump |
| A13 | Воспроизводимость комплекта и отсутствие секретов | Повторное развёртывание на чистой базе даёт эквивалентный результат; паролей в материалах нет | Полная цепочка 01–08 выполнена повторно на чистом экземпляре с тем же результатом; в SQL-файлах, README, дампе и отчёте пароли отсутствуют (роль-владелец `postgres` создаёт объекты, пароли прикладных ролей назначаются интерактивно) | Пройден | sql/README, evidence/*, репозиторий проекта |

## Примечания к протоколу

* Проверки, вызывающие изменения (A07, A10, A11), выполнялись на отдельных
  тестовых записях; после каждой группы проверок основная база возвращалась
  в исходное состояние (удаление тестового заказа с каскадным удалением позиции).
* Негативные проверки (A03, A04) выполнены отдельным скриптом
  (evidence/constraints_check.txt), не входящим в основной сценарий
  развёртывания, поэтому ни одна проверка не оставила базу в повреждённом
  состоянии.
* Время выполнения в замерах планов — фактическое (EXPLAIN ANALYZE);
  на нагрузочном наборе 10 500 заказов выигрыш P1 устойчив (Seq Scan
  с фильтрацией 9 818 строк заменён адресным Bitmap Index Scan), для P2
  планировщик сохраняет Seq Scan по order_items из-за высокой доли
  выбираемых строк соединения, что отражено в анализе раздела 3 отчёта.
