# Словарь данных — база данных сервисного центра

СУБД: PostgreSQL 19.0. База данных: `service_center_db`. Схема: `service_center`.
Все идентификаторы — `integer GENERATED ALWAYS AS IDENTITY`. Имена объектов — snake_case.

## Таблицы

### 1. device_types — справочник типов устройств

| Поле | Тип | Обязательность | Ключи/ограничения | Назначение |
| --- | --- | --- | --- | --- |
| id | integer | NOT NULL | PK | Идентификатор типа |
| name | varchar(60) | NOT NULL | UNIQUE | Наименование типа (Смартфон, Ноутбук, …) |

### 2. clients — клиенты

| Поле | Тип | Обязательность | Ключи/ограничения | Назначение |
| --- | --- | --- | --- | --- |
| id | integer | NOT NULL | PK | Идентификатор клиента |
| full_name | varchar(120) | NOT NULL | — | ФИО клиента |
| phone | varchar(20) | NOT NULL | UNIQUE | Контактный телефон |
| email | varchar(120) | NULL | UNIQUE | Электронная почта (может отсутствовать) |
| created_at | date | NOT NULL | DEFAULT CURRENT_DATE; CHECK ≥ 2000-01-01 | Дата первого обращения |

### 3. devices — устройства клиентов

| Поле | Тип | Обязательность | Ключи/ограничения | Назначение |
| --- | --- | --- | --- | --- |
| id | integer | NOT NULL | PK | Идентификатор устройства |
| client_id | integer | NOT NULL | FK → clients(id) ON DELETE RESTRICT ON UPDATE CASCADE | Владелец устройства |
| device_type_id | integer | NOT NULL | FK → device_types(id) ON DELETE RESTRICT ON UPDATE CASCADE | Тип устройства |
| model | varchar(100) | NOT NULL | — | Модель устройства |
| serial_number | varchar(60) | NOT NULL | UNIQUE | Серийный номер |
| purchased_at | date | NULL | CHECK ≥ 2000-01-01 (если задана) | Дата покупки |

### 4. employees — сотрудники

| Поле | Тип | Обязательность | Ключи/ограничения | Назначение |
| --- | --- | --- | --- | --- |
| id | integer | NOT NULL | PK | Идентификатор сотрудника |
| full_name | varchar(120) | NOT NULL | — | ФИО сотрудника |
| position | varchar(60) | NOT NULL | — | Должность |
| hired_at | date | NOT NULL | DEFAULT CURRENT_DATE | Дата приёма на работу |
| active | boolean | NOT NULL | DEFAULT TRUE | Работает ли сотрудник |

### 5. services — каталог услуг

| Поле | Тип | Обязательность | Ключи/ограничения | Назначение |
| --- | --- | --- | --- | --- |
| id | integer | NOT NULL | PK | Идентификатор услуги |
| name | varchar(120) | NOT NULL | UNIQUE | Наименование услуги |
| price | numeric(10,2) | NOT NULL | CHECK ≥ 0 | Текущая стоимость услуги |

### 6. orders — заказы на ремонт

| Поле | Тип | Обязательность | Ключи/ограничения | Назначение |
| --- | --- | --- | --- | --- |
| id | integer | NOT NULL | PK | Идентификатор заказа |
| device_id | integer | NOT NULL | FK → devices(id) ON DELETE RESTRICT ON UPDATE CASCADE | Устройство в ремонте |
| employee_id | integer | NOT NULL | FK → employees(id) ON DELETE RESTRICT ON UPDATE CASCADE | Ответственный сотрудник |
| status | varchar(20) | NOT NULL | DEFAULT 'accepted'; CHECK IN ('accepted','in_progress','completed','cancelled') | Статус заказа |
| accepted_at | date | NOT NULL | DEFAULT CURRENT_DATE | Дата приёма |
| planned_completion | date | NULL | CHECK ≥ accepted_at (chk_orders_dates) | Плановая дата завершения |
| completed_at | date | NULL | CHECK: заполнена для completed (chk_orders_completed); не раньше accepted_at (chk_orders_completion_date); пуста для cancelled (chk_orders_cancelled) | Фактическая дата завершения |

### 7. order_items — позиции заказов (реализация связи M:N «заказы — услуги»)

| Поле | Тип | Обязательность | Ключи/ограничения | Назначение |
| --- | --- | --- | --- | --- |
| id | integer | NOT NULL | PK | Идентификатор позиции |
| order_id | integer | NOT NULL | FK → orders(id) ON DELETE CASCADE ON UPDATE CASCADE | Заказ |
| service_id | integer | NOT NULL | FK → services(id) ON DELETE RESTRICT ON UPDATE CASCADE | Услуга |
| quantity | integer | NOT NULL | CHECK > 0 | Количество единиц услуги |
| price | numeric(10,2) | NOT NULL | CHECK ≥ 0 | Стоимость услуги на момент оформления заказа |

Дополнительное ограничение: `UNIQUE (order_id, service_id)` — услуга не может
входить в один заказ дважды; повторное оказание оформляется увеличением quantity.

## Связи

| Связь | Тип | Реализация |
| --- | --- | --- |
| clients → devices | 1:N | devices.client_id |
| device_types → devices | 1:N | devices.device_type_id |
| devices → orders | 1:N | orders.device_id |
| employees → orders | 1:N | orders.employee_id |
| orders → services | M:N | таблица order_items (orders.order_id, services.service_id) |

## Дополнительные индексы (07_indexes.sql)

| Индекс | Поля | Назначение |
| --- | --- | --- |
| idx_order_items_order_id | order_items(order_id) | Соединение и точечная выборка позиций по заказу (Q03, Q05, Q09); в замере P2 планировщик сохраняет Hash Join, индекс работает при выборках по одному заказу |
| idx_orders_device_id | orders(device_id) | Выборка истории заказов устройства (замер P2) |
| idx_orders_status_accepted_at | orders(status, accepted_at) | Активные заказы за период с сортировкой по дате (Q01, Q08, замер P1) |

## Обоснование модели

* Нормализация до 3НФ: все неключевые атрибуты зависят от полного первичного
  ключа; повторяющиеся группы (услуги внутри заказа) вынесены в отдельную
  таблицу позиций; цены хранятся в позициях на момент оформления заказа,
  в каталоге — текущая цена, что устраняет зависимость от неявных данных.
* Денежные величины — `numeric(10,2)` (точный тип), даты — `date`, статусы —
  словарное значение с CHECK-ограничением.
* Поведение при удалении: справочники и устройства защищены RESTRICT
  (нельзя удалить клиента/устройство/услугу, на которые ссылаются записи);
  позиции заказа удаляются каскадно вместе с заказом (ON DELETE CASCADE),
  что исключает появление позиций «осиротевших» от заказа.
* Осознанные отклонения от 3НФ отсутствуют.
