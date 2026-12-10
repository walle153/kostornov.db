-- ============================================================================
-- 02_schema.sql
-- УП.11.01. База данных сервисного центра (PostgreSQL).
-- Шаг 2: пользовательская схема, таблицы, ключи и ограничения.
--
-- Порядок выполнения:
--   psql -U postgres -d service_center_db -f sql/02_schema.sql
--   (скрипт сам переключается на целевую базу командой \connect)
--
-- Модель: 7 таблиц в схеме service_center, нормализация до 3НФ.
-- Связи 1:N: клиенты-устройства, типы-устройства, устройства-заказы,
--            сотрудники-заказы, заказы-позиции, услуги-позиции.
-- Связь M:N: заказы-услуги реализована таблицей order_items.
-- ============================================================================

\connect service_center_db

CREATE SCHEMA IF NOT EXISTS service_center;

-- ---------------------------------------------------------------------------
-- 1. Типы устройств (справочник)
-- ---------------------------------------------------------------------------
CREATE TABLE service_center.device_types (
    id    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name  varchar(60) NOT NULL UNIQUE
);

COMMENT ON TABLE  service_center.device_types IS 'Справочник типов устройств';
COMMENT ON COLUMN service_center.device_types.name IS 'Наименование типа устройства';

-- ---------------------------------------------------------------------------
-- 2. Клиенты
-- ---------------------------------------------------------------------------
CREATE TABLE service_center.clients (
    id          integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name   varchar(120) NOT NULL,
    phone       varchar(20)  NOT NULL UNIQUE,
    email       varchar(120) UNIQUE,
    created_at  date NOT NULL DEFAULT CURRENT_DATE,
    CONSTRAINT chk_clients_created CHECK (created_at >= DATE '2000-01-01')
);

COMMENT ON TABLE  service_center.clients IS 'Клиенты сервисного центра';
COMMENT ON COLUMN service_center.clients.full_name  IS 'ФИО клиента';
COMMENT ON COLUMN service_center.clients.phone      IS 'Контактный телефон (уникальный)';
COMMENT ON COLUMN service_center.clients.email      IS 'Электронная почта (уникальная, может отсутствовать)';
COMMENT ON COLUMN service_center.clients.created_at IS 'Дата первого обращения';

-- ---------------------------------------------------------------------------
-- 3. Устройства клиентов
-- ---------------------------------------------------------------------------
CREATE TABLE service_center.devices (
    id              integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    client_id       integer NOT NULL REFERENCES service_center.clients (id)
                        ON DELETE RESTRICT ON UPDATE CASCADE,
    device_type_id  integer NOT NULL REFERENCES service_center.device_types (id)
                        ON DELETE RESTRICT ON UPDATE CASCADE,
    model           varchar(100) NOT NULL,
    serial_number   varchar(60)  NOT NULL UNIQUE,
    purchased_at    date,
    CONSTRAINT chk_devices_purchased
        CHECK (purchased_at IS NULL OR purchased_at >= DATE '2000-01-01')
);

COMMENT ON TABLE  service_center.devices IS 'Устройства, принадлежащие клиентам';
COMMENT ON COLUMN service_center.devices.client_id      IS 'Владелец устройства (FK clients)';
COMMENT ON COLUMN service_center.devices.device_type_id IS 'Тип устройства (FK device_types)';
COMMENT ON COLUMN service_center.devices.model          IS 'Модель устройства';
COMMENT ON COLUMN service_center.devices.serial_number  IS 'Серийный номер (уникальный)';
COMMENT ON COLUMN service_center.devices.purchased_at   IS 'Дата покупки (если известна)';

-- ---------------------------------------------------------------------------
-- 4. Сотрудники
-- ---------------------------------------------------------------------------
CREATE TABLE service_center.employees (
    id         integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name  varchar(120) NOT NULL,
    position   varchar(60)  NOT NULL,
    hired_at   date NOT NULL DEFAULT CURRENT_DATE,
    active     boolean NOT NULL DEFAULT TRUE
);

COMMENT ON TABLE  service_center.employees IS 'Сотрудники сервисного центра';
COMMENT ON COLUMN service_center.employees.full_name IS 'ФИО сотрудника';
COMMENT ON COLUMN service_center.employees.position  IS 'Должность';
COMMENT ON COLUMN service_center.employees.hired_at  IS 'Дата приёма на работу';
COMMENT ON COLUMN service_center.employees.active    IS 'TRUE, если сотрудник работает';

-- ---------------------------------------------------------------------------
-- 5. Каталог услуг
-- ---------------------------------------------------------------------------
CREATE TABLE service_center.services (
    id    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name  varchar(120) NOT NULL UNIQUE,
    price numeric(10, 2) NOT NULL,
    CONSTRAINT chk_services_price CHECK (price >= 0)
);

COMMENT ON TABLE  service_center.services IS 'Каталог услуг с текущей стоимостью';
COMMENT ON COLUMN service_center.services.name  IS 'Наименование услуги (уникальное)';
COMMENT ON COLUMN service_center.services.price IS 'Текущая стоимость услуги';

-- ---------------------------------------------------------------------------
-- 6. Заказы на ремонт
-- ---------------------------------------------------------------------------
CREATE TABLE service_center.orders (
    id                 integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    device_id          integer NOT NULL REFERENCES service_center.devices (id)
                           ON DELETE RESTRICT ON UPDATE CASCADE,
    employee_id        integer NOT NULL REFERENCES service_center.employees (id)
                           ON DELETE RESTRICT ON UPDATE CASCADE,
    status             varchar(20) NOT NULL DEFAULT 'accepted',
    accepted_at        date NOT NULL DEFAULT CURRENT_DATE,
    planned_completion date,
    completed_at       date,
    CONSTRAINT chk_orders_status
        CHECK (status IN ('accepted', 'in_progress', 'completed', 'cancelled')),
    CONSTRAINT chk_orders_dates
        CHECK (planned_completion IS NULL OR planned_completion >= accepted_at),
    CONSTRAINT chk_orders_completed
        CHECK (status <> 'completed' OR completed_at IS NOT NULL),
    CONSTRAINT chk_orders_completion_date
        CHECK (completed_at IS NULL OR completed_at >= accepted_at),
    CONSTRAINT chk_orders_cancelled
        CHECK (status <> 'cancelled' OR completed_at IS NULL)
);

COMMENT ON TABLE  service_center.orders IS 'Заказы на ремонт устройств';
COMMENT ON COLUMN service_center.orders.device_id          IS 'Устройство в ремонте (FK devices)';
COMMENT ON COLUMN service_center.orders.employee_id        IS 'Ответственный сотрудник (FK employees)';
COMMENT ON COLUMN service_center.orders.status             IS 'Статус: accepted / in_progress / completed / cancelled';
COMMENT ON COLUMN service_center.orders.accepted_at        IS 'Дата приёма заказа';
COMMENT ON COLUMN service_center.orders.planned_completion IS 'Плановая дата завершения (если известна)';
COMMENT ON COLUMN service_center.orders.completed_at       IS 'Фактическая дата завершения';

-- ---------------------------------------------------------------------------
-- 7. Позиции заказов (реализация связи M:N между заказами и услугами)
-- ---------------------------------------------------------------------------
CREATE TABLE service_center.order_items (
    id         integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id   integer NOT NULL REFERENCES service_center.orders (id)
                   ON DELETE CASCADE ON UPDATE CASCADE,
    service_id integer NOT NULL REFERENCES service_center.services (id)
                   ON DELETE RESTRICT ON UPDATE CASCADE,
    quantity   integer NOT NULL,
    price      numeric(10, 2) NOT NULL,
    CONSTRAINT chk_items_quantity CHECK (quantity > 0),
    CONSTRAINT chk_items_price    CHECK (price >= 0),
    CONSTRAINT uq_items_order_service UNIQUE (order_id, service_id)
);

COMMENT ON TABLE  service_center.order_items IS 'Позиции заказов: услуги в составе заказа (связь M:N)';
COMMENT ON COLUMN service_center.order_items.order_id   IS 'Заказ (FK orders)';
COMMENT ON COLUMN service_center.order_items.service_id IS 'Услуга (FK services)';
COMMENT ON COLUMN service_center.order_items.quantity   IS 'Количество единиц услуги';
COMMENT ON COLUMN service_center.order_items.price      IS 'Стоимость услуги на момент оформления заказа';
