-- Лабораторная работа 5. Часть 1. Создание структуры БД
-- Тема: учёт заказов на аренду игровых мест в компьютерном клубе (г. Пермь)
-- СУБД: MySQL 8

SET NAMES utf8mb4;

-- 1. Создание базы данных
-- Если база уже есть (повторный запуск скрипта), удаляем её и создаём заново.
DROP DATABASE IF EXISTS computer_club;

CREATE DATABASE computer_club
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_0900_ai_ci;

USE computer_club;


-- 2. Создание таблиц и связей
-- Сначала создаются родительские таблицы (справочники), потом дочерние,
-- потому что внешний ключ может ссылаться только на уже существующую таблицу.

-- Зона клуба: Стандарт, VIP, Bootcamp
CREATE TABLE zones (
    zone_code CHAR(2)     NOT NULL,
    zone_name VARCHAR(30) NOT NULL,
    PRIMARY KEY (zone_code),
    UNIQUE KEY uq_zone_name (zone_name)
);

-- Тариф: Почасовой, Пакет 3 часа, Пакет 5 часов, Ночной
CREATE TABLE tariffs (
    tariff_code CHAR(2)     NOT NULL DEFAULT '01',
    tariff_name VARCHAR(30) NOT NULL,
    PRIMARY KEY (tariff_code),
    UNIQUE KEY uq_tariff_name (tariff_name)
);

-- Игровое место. Связь НАХОДИТСЯ_В: зона (1) -> места (M)
-- ON UPDATE CASCADE: если поменять код зоны, он сам поменяется у мест.
-- ON DELETE RESTRICT: нельзя удалить зону, в которой есть места.
CREATE TABLE places (
    place_num CHAR(3) NOT NULL,
    zone_code CHAR(2) NOT NULL,
    PRIMARY KEY (place_num),
    CONSTRAINT fk_places_zone FOREIGN KEY (zone_code)
        REFERENCES zones (zone_code)
        ON UPDATE CASCADE ON DELETE RESTRICT
);

-- Администратор клуба
CREATE TABLE admins (
    tab_num    CHAR(6)      NOT NULL,
    admin_name VARCHAR(100) NOT NULL,
    PRIMARY KEY (tab_num)
);

-- Смена. Связь ДЕЖУРИТ: администратор (1) -> смены (M)
-- Пара "дата + вид смены" уникальна: в сутки одна дневная и одна ночная смена.
CREATE TABLE shifts (
    shift_num  CHAR(6)    NOT NULL,
    shift_date DATE       NOT NULL,
    shift_type VARCHAR(7) NOT NULL DEFAULT 'Дневная',
    tab_num    CHAR(6)    NOT NULL,
    PRIMARY KEY (shift_num),
    UNIQUE KEY uq_shift_date_type (shift_date, shift_type),
    CONSTRAINT chk_shift_type CHECK (shift_type IN ('Дневная', 'Ночная')),
    CONSTRAINT fk_shifts_admin FOREIGN KEY (tab_num)
        REFERENCES admins (tab_num)
        ON UPDATE CASCADE ON DELETE RESTRICT
);

-- Клиент клуба (номер клубной карты)
CREATE TABLE clients (
    card_num    CHAR(6)      NOT NULL,
    client_name VARCHAR(100) NOT NULL,
    birth_date  DATE         NOT NULL,
    PRIMARY KEY (card_num)
);

-- Шапка заказа. Связи ОФОРМЛЯЕТСЯ_В (смена -> заказы) и ДЕЛАЕТ (клиент -> заказы)
-- AUTO_INCREMENT выдаёт следующий по порядку номер заказа.
CREATE TABLE orders (
    order_num  INT     NOT NULL AUTO_INCREMENT,
    order_date DATE    NOT NULL DEFAULT (CURRENT_DATE),
    start_time TIME    NOT NULL DEFAULT (CURRENT_TIME),
    shift_num  CHAR(6) NOT NULL,
    card_num   CHAR(6) NOT NULL,
    PRIMARY KEY (order_num),
    CONSTRAINT fk_orders_shift FOREIGN KEY (shift_num)
        REFERENCES shifts (shift_num)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_orders_client FOREIGN KEY (card_num)
        REFERENCES clients (card_num)
        ON UPDATE CASCADE ON DELETE RESTRICT
);

-- Строка заказа (место в заказе). Связи СОСТОИТ_ИЗ, АРЕНДУЕТСЯ, ПРИМЕНЯЕТСЯ
-- Первичный ключ составной: одно место в одном заказе встречается один раз.
-- ON DELETE CASCADE у заказа: удалили шапку заказа, удалились и его строки.
CREATE TABLE order_items (
    order_num      INT           NOT NULL,
    place_num      CHAR(3)       NOT NULL,
    tariff_code    CHAR(2)       NOT NULL DEFAULT '01',
    hours          TINYINT       NOT NULL DEFAULT 1,
    price_per_hour DECIMAL(6, 2) NOT NULL,
    PRIMARY KEY (order_num, place_num),
    CONSTRAINT chk_hours CHECK (hours BETWEEN 1 AND 24),
    CONSTRAINT chk_price CHECK (price_per_hour >= 0),
    CONSTRAINT fk_items_order FOREIGN KEY (order_num)
        REFERENCES orders (order_num)
        ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_items_place FOREIGN KEY (place_num)
        REFERENCES places (place_num)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_items_tariff FOREIGN KEY (tariff_code)
        REFERENCES tariffs (tariff_code)
        ON UPDATE CASCADE ON DELETE RESTRICT
);


-- 3. Изменение структуры таблиц (ALTER TABLE)

-- Добавляем проверки формата кодов из требований ЛР1.
-- Флаг 'c' в REGEXP_LIKE включает учёт регистра (только заглавные буквы).
ALTER TABLE zones
    ADD CONSTRAINT chk_zone_code CHECK (REGEXP_LIKE(zone_code, '^[A-Z]{2}$', 'c'));

ALTER TABLE tariffs
    ADD CONSTRAINT chk_tariff_code CHECK (REGEXP_LIKE(tariff_code, '^[0-9]{2}$'));

ALTER TABLE places
    ADD CONSTRAINT chk_place_num CHECK (REGEXP_LIKE(place_num, '^[0-9]{3}$') AND place_num <> '000');

ALTER TABLE clients
    ADD CONSTRAINT chk_card_num CHECK (REGEXP_LIKE(card_num, '^[0-9]{6}$'));

-- Добавляем клиенту необязательный телефон для связи
ALTER TABLE clients
    ADD COLUMN phone VARCHAR(12) NULL AFTER birth_date;

-- Меняем тип поля: номер в формате +7 (xxx) xxx-xx-xx не помещается в 12 символов
ALTER TABLE clients
    MODIFY COLUMN phone VARCHAR(20) NULL;

-- Переименовываем поле, чтобы название было понятнее
ALTER TABLE clients
    RENAME COLUMN phone TO phone_number;


-- 4. Вставка записей (INSERT INTO)
-- Данные взяты из контрольного примера ЛР2 и дополнены.

INSERT INTO zones (zone_code, zone_name) VALUES
    ('ST', 'Стандарт'),
    ('VP', 'VIP'),
    ('BC', 'Bootcamp');

INSERT INTO tariffs (tariff_code, tariff_name) VALUES
    ('01', 'Почасовой'),
    ('02', 'Пакет 3 часа'),
    ('03', 'Пакет 5 часов'),
    ('04', 'Ночной');

-- 20 мест в зоне Стандарт, 10 мест VIP, 5 мест Bootcamp (по ЛР1)
INSERT INTO places (place_num, zone_code) VALUES
    ('001', 'ST'), ('002', 'ST'), ('003', 'ST'), ('004', 'ST'), ('005', 'ST'),
    ('006', 'ST'), ('007', 'ST'), ('008', 'ST'), ('009', 'ST'), ('010', 'ST'),
    ('011', 'ST'), ('012', 'ST'), ('013', 'ST'), ('014', 'ST'), ('015', 'ST'),
    ('016', 'ST'), ('017', 'ST'), ('018', 'ST'), ('019', 'ST'), ('020', 'ST'),
    ('021', 'VP'), ('022', 'VP'), ('023', 'VP'), ('024', 'VP'), ('025', 'VP'),
    ('026', 'VP'), ('027', 'VP'), ('028', 'VP'), ('029', 'VP'), ('030', 'VP'),
    ('031', 'BC'), ('032', 'BC'), ('033', 'BC'), ('034', 'BC'), ('035', 'BC');

INSERT INTO admins (tab_num, admin_name) VALUES
    ('000017', 'Петров Иван Сергеевич'),
    ('000023', 'Орлова Елена Дмитриевна'),
    ('000031', 'Смирнов Олег Викторович'),
    ('000042', 'Ковалёва Анна Игоревна');

INSERT INTO shifts (shift_num, shift_date, shift_type, tab_num) VALUES
    ('000201', '2026-10-03', 'Дневная', '000017'),
    ('000202', '2026-10-03', 'Ночная',  '000023'),
    ('000203', '2026-10-04', 'Дневная', '000017'),
    ('000204', '2026-10-04', 'Ночная',  '000023'),
    ('000205', '2026-10-05', 'Дневная', '000031'),
    ('000206', '2026-10-05', 'Ночная',  '000023'),
    ('000207', '2026-10-06', 'Дневная', '000017'),
    ('000208', '2026-10-06', 'Ночная',  '000031');

INSERT INTO clients (card_num, client_name, birth_date, phone_number) VALUES
    ('100245', 'Сидоров Алексей Викторович', '2001-05-14', '+79021234567'),
    ('100317', 'Козлова Мария Андреевна',    '1999-09-02', NULL),
    ('100512', 'Ильин Денис Петрович',       '2003-11-21', '+79125550011'),
    ('100618', 'Ветрова Ольга Сергеевна',    '2010-06-15', NULL),
    ('100733', 'Гусев Павел Андреевич',      '1995-12-01', '+79508887766'),
    ('100841', 'Лебедев Артём Ильич',        '2004-07-19', NULL);

-- Номера заказов указаны явно, как в контрольном примере ЛР2.
-- Следующий заказ без номера получит номер 51 (AUTO_INCREMENT).
INSERT INTO orders (order_num, order_date, start_time, shift_num, card_num) VALUES
    (1,  '2026-10-03', '12:30', '000201', '100245'),
    (2,  '2026-10-03', '15:00', '000201', '100317'),
    (3,  '2026-10-03', '18:00', '000201', '100618'),
    (15, '2026-10-03', '23:00', '000202', '100512'),
    (16, '2026-10-03', '21:00', '000202', '100733'),
    (30, '2026-10-04', '10:00', '000203', '100245'),
    (31, '2026-10-04', '14:00', '000203', '100733'),
    (45, '2026-10-05', '02:00', '000204', '100317'),
    (46, '2026-10-05', '11:00', '000205', '100512'),
    (47, '2026-10-05', '16:30', '000205', '100245'),
    (48, '2026-10-05', '22:30', '000206', '100733'),
    (49, '2026-10-06', '13:00', '000207', '100618'),
    (50, '2026-10-06', '20:30', '000208', '100245');

INSERT INTO order_items (order_num, place_num, tariff_code, hours, price_per_hour) VALUES
    (1,  '004', '01', 2, 120.00),
    (1,  '005', '01', 3, 120.00),
    (2,  '021', '02', 3, 180.00),
    (3,  '010', '01', 2, 120.00),
    (15, '031', '04', 5,  90.00),
    (15, '032', '04', 5,  90.00),
    (15, '033', '04', 5,  90.00),
    (16, '022', '01', 2, 200.00),
    (30, '004', '02', 3, 110.00),
    (31, '023', '03', 5, 170.00),
    (31, '024', '03', 5, 170.00),
    (45, '021', '04', 4, 150.00),
    (46, '034', '02', 3, 100.00),
    (46, '035', '02', 3, 100.00),
    (47, '006', '01', 1, 120.00),
    (48, '025', '04', 6, 140.00),
    (49, '011', '03', 5, 105.00),
    (50, '004', '01', 2, 130.00);


-- 5. Обновление записей (UPDATE)

-- Продление аренды: клиент по заказу 47 доплатил ещё 2 часа за место 006
UPDATE order_items
SET hours = hours + 2
WHERE order_num = 47 AND place_num = '006';

-- Техник перевёл место 020 из зоны Стандарт в зону VIP
UPDATE places
SET zone_code = 'VP'
WHERE place_num = '020';

-- Клиент сообщил новый номер телефона
UPDATE clients
SET phone_number = '+79027654321'
WHERE card_num = '100317';


-- 6. Удаление записей (DELETE FROM)

-- Добавим тестовый тариф и удалим его как неиспользуемый
INSERT INTO tariffs (tariff_code, tariff_name) VALUES ('05', 'Акция выходного дня');

DELETE FROM tariffs
WHERE tariff_code = '05';

-- Добавим ошибочно зарегистрированного клиента и удалим его.
-- Удаление сработает, потому что у клиента нет заказов (иначе мешает внешний ключ).
INSERT INTO clients (card_num, client_name, birth_date) VALUES ('199999', 'Тестовый Клиент', '2000-01-01');

DELETE FROM clients
WHERE card_num = '199999';


-- 7. Создание пользователей и наделение их правами
-- Права выданы по анализу требований из ЛР1 (категории пользователей).
-- Пароли учебные, в реальной системе их нужно заменить.

DROP USER IF EXISTS 'club_admin'@'localhost', 'club_tech'@'localhost',
                    'club_manager'@'localhost', 'club_director'@'localhost';

-- Администратор клуба: регистрирует клиентов, оформляет и продлевает заказы
CREATE USER 'club_admin'@'localhost' IDENTIFIED BY 'Admin_2026';
GRANT SELECT, INSERT, UPDATE ON computer_club.clients TO 'club_admin'@'localhost';
GRANT SELECT, INSERT ON computer_club.orders TO 'club_admin'@'localhost';
GRANT SELECT, INSERT ON computer_club.order_items TO 'club_admin'@'localhost';
GRANT UPDATE (hours) ON computer_club.order_items TO 'club_admin'@'localhost';
GRANT SELECT ON computer_club.places TO 'club_admin'@'localhost';
GRANT SELECT ON computer_club.zones TO 'club_admin'@'localhost';
GRANT SELECT ON computer_club.tariffs TO 'club_admin'@'localhost';
GRANT SELECT ON computer_club.shifts TO 'club_admin'@'localhost';
GRANT SELECT ON computer_club.admins TO 'club_admin'@'localhost';

-- Техник: добавляет игровые места и переводит их между зонами
CREATE USER 'club_tech'@'localhost' IDENTIFIED BY 'Tech_2026';
GRANT SELECT, INSERT, UPDATE ON computer_club.places TO 'club_tech'@'localhost';
GRANT SELECT ON computer_club.zones TO 'club_tech'@'localhost';

-- Управляющий: ведёт справочники, администраторов, график смен, смотрит отчёты
CREATE USER 'club_manager'@'localhost' IDENTIFIED BY 'Manager_2026';
GRANT SELECT, INSERT, UPDATE, DELETE ON computer_club.zones TO 'club_manager'@'localhost';
GRANT SELECT, INSERT, UPDATE, DELETE ON computer_club.tariffs TO 'club_manager'@'localhost';
GRANT SELECT, INSERT, UPDATE ON computer_club.admins TO 'club_manager'@'localhost';
GRANT SELECT, INSERT, UPDATE ON computer_club.shifts TO 'club_manager'@'localhost';
GRANT SELECT ON computer_club.places TO 'club_manager'@'localhost';
GRANT SELECT ON computer_club.clients TO 'club_manager'@'localhost';
GRANT SELECT ON computer_club.orders TO 'club_manager'@'localhost';
GRANT SELECT ON computer_club.order_items TO 'club_manager'@'localhost';

-- Директор: только просмотр всех таблиц
CREATE USER 'club_director'@'localhost' IDENTIFIED BY 'Director_2026';
GRANT SELECT ON computer_club.* TO 'club_director'@'localhost';

-- Проверка выданных прав
SHOW GRANTS FOR 'club_admin'@'localhost';
SHOW GRANTS FOR 'club_director'@'localhost';


-- 8. Выгрузка метаданных таблиц (DESCRIBE)

DESCRIBE zones;
DESCRIBE tariffs;
DESCRIBE places;
DESCRIBE admins;
DESCRIBE shifts;
DESCRIBE clients;
DESCRIBE orders;
DESCRIBE order_items;

-- Список всех внешних ключей базы (какая таблица на какую ссылается)
SELECT table_name, column_name, constraint_name,
       referenced_table_name, referenced_column_name
FROM information_schema.key_column_usage
WHERE table_schema = 'computer_club'
  AND referenced_table_name IS NOT NULL
ORDER BY table_name;
