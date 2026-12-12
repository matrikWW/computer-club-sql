-- Лабораторная работа 5. Часть 3. Процедурные расширения SQL
-- Перед запуском должны быть выполнены файлы 01_structure.sql и 02_queries.sql
--
-- DELIMITER меняет символ конца команды на $$, чтобы точки с запятой
-- внутри тела процедуры не завершали команду CREATE раньше времени.

SET NAMES utf8mb4;
USE computer_club;


-- 1. Хранимые процедуры (PROCEDURE)

-- Таблица для истории статистики. В неё процедура записывает строку с текущей датой.
CREATE TABLE IF NOT EXISTS revenue_stats (
    stat_id       INT AUTO_INCREMENT PRIMARY KEY,
    stat_date     DATE          NOT NULL,
    items_count   INT           NOT NULL,
    total_revenue DECIMAL(10, 2) NOT NULL,
    avg_amount    DECIMAL(10, 2) NOT NULL,
    max_amount    DECIMAL(10, 2) NOT NULL,
    min_amount    DECIMAL(10, 2) NOT NULL
);

DROP PROCEDURE IF EXISTS sp_revenue_stats;

DELIMITER $$

-- Процедура 1. Описательная статистика по суммам строк заказов
-- (среднее, сумма, максимум, минимум) и запись результата с текущей датой.
CREATE PROCEDURE sp_revenue_stats()
BEGIN
    DECLARE v_count INT;
    DECLARE v_sum   DECIMAL(10, 2);
    DECLARE v_avg   DECIMAL(10, 2);
    DECLARE v_max   DECIMAL(10, 2);
    DECLARE v_min   DECIMAL(10, 2);

    -- SELECT ... INTO кладёт результаты запроса в локальные переменные
    SELECT COUNT(*),
           SUM(hours * price_per_hour),
           AVG(hours * price_per_hour),
           MAX(hours * price_per_hour),
           MIN(hours * price_per_hour)
    INTO v_count, v_sum, v_avg, v_max, v_min
    FROM order_items;

    INSERT INTO revenue_stats (stat_date, items_count, total_revenue, avg_amount, max_amount, min_amount)
    VALUES (CURRENT_DATE, v_count, v_sum, v_avg, v_max, v_min);

    SELECT v_count AS items_count, v_sum AS total_revenue, v_avg AS avg_amount,
           v_max AS max_amount, v_min AS min_amount;
END$$

DELIMITER ;

CALL sp_revenue_stats();
SELECT * FROM revenue_stats;


DROP PROCEDURE IF EXISTS sp_shift_report;

DELIMITER $$

-- Процедура 2. Отчёт о выручке за смену (входной параметр - номер смены)
-- и итог через выходной параметр OUT.
CREATE PROCEDURE sp_shift_report(IN p_shift_num CHAR(6), OUT p_total DECIMAL(10, 2))
BEGIN
    -- Шапка отчёта
    SELECT s.shift_num, s.shift_date, s.shift_type, a.admin_name
    FROM shifts s
    JOIN admins a ON a.tab_num = s.tab_num
    WHERE s.shift_num = p_shift_num;

    -- Строки отчёта
    SELECT order_num, card_num, start_time, place_num, zone_name,
           tariff_name, hours, price_per_hour, amount
    FROM v_order_lines
    WHERE shift_num = p_shift_num
    ORDER BY order_num, place_num;

    -- Итог за смену. COALESCE вернёт 0, если в смене не было заказов.
    SELECT COALESCE(SUM(amount), 0) INTO p_total
    FROM v_order_lines
    WHERE shift_num = p_shift_num;
END$$

DELIMITER ;

CALL sp_shift_report('000201', @total);
SELECT @total AS shift_total;


DROP PROCEDURE IF EXISTS sp_extend_rental;

DELIMITER $$

-- Процедура 3. Продление аренды места с проверками.
-- SIGNAL выдаёт ошибку с понятным текстом, если данные неверные.
CREATE PROCEDURE sp_extend_rental(IN p_order_num INT, IN p_place_num CHAR(3), IN p_add_hours INT)
BEGIN
    DECLARE v_hours INT;

    SELECT hours INTO v_hours
    FROM order_items
    WHERE order_num = p_order_num AND place_num = p_place_num;

    IF v_hours IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Место в этом заказе не найдено';
    ELSEIF p_add_hours <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Количество часов должно быть больше нуля';
    ELSEIF v_hours + p_add_hours > 24 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'В одном заказе нельзя оплатить больше 24 часов за место';
    ELSE
        UPDATE order_items
        SET hours = hours + p_add_hours
        WHERE order_num = p_order_num AND place_num = p_place_num;
    END IF;
END$$

DELIMITER ;

CALL sp_extend_rental(30, '004', 1);
SELECT order_num, place_num, hours FROM order_items WHERE order_num = 30;


-- 2. Функции (FUNCTION)
-- DETERMINISTIC / READS SQL DATA сообщают MySQL, что функция только читает данные.

DROP FUNCTION IF EXISTS fn_count_places_in_zone;

DELIMITER $$

-- Функция 1. Количество игровых мест в зоне.
-- Результат записывается в локальную переменную v_count и возвращается.
CREATE FUNCTION fn_count_places_in_zone(p_zone_code CHAR(2))
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_count INT DEFAULT 0;

    SELECT COUNT(*) INTO v_count
    FROM places
    WHERE zone_code = p_zone_code;

    RETURN v_count;
END$$

DELIMITER ;

SELECT zone_code, zone_name, fn_count_places_in_zone(zone_code) AS places_count
FROM zones;


DROP FUNCTION IF EXISTS fn_count_client_orders;

DELIMITER $$

-- Функция 2. Количество заказов клиента по номеру карты
CREATE FUNCTION fn_count_client_orders(p_card_num CHAR(6))
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_count INT DEFAULT 0;

    SELECT COUNT(*) INTO v_count
    FROM orders
    WHERE card_num = p_card_num;

    RETURN v_count;
END$$

DELIMITER ;

SELECT card_num, client_name, fn_count_client_orders(card_num) AS orders_count
FROM clients
ORDER BY orders_count DESC;


DROP FUNCTION IF EXISTS fn_order_total;

DELIMITER $$

-- Функция 3. Сумма заказа: сумма (цена за час * часы) по всем местам заказа
CREATE FUNCTION fn_order_total(p_order_num INT)
RETURNS DECIMAL(10, 2)
READS SQL DATA
BEGIN
    DECLARE v_total DECIMAL(10, 2);

    SELECT COALESCE(SUM(hours * price_per_hour), 0) INTO v_total
    FROM order_items
    WHERE order_num = p_order_num;

    RETURN v_total;
END$$

DELIMITER ;

SELECT order_num, order_date, fn_order_total(order_num) AS order_total
FROM orders
ORDER BY order_num;


DROP FUNCTION IF EXISTS fn_client_age;

DELIMITER $$

-- Функция 4. Полный возраст клиента на заданную дату (нужен для проверки ночного тарифа)
CREATE FUNCTION fn_client_age(p_card_num CHAR(6), p_on_date DATE)
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_birth DATE;

    SELECT birth_date INTO v_birth
    FROM clients
    WHERE card_num = p_card_num;

    RETURN TIMESTAMPDIFF(YEAR, v_birth, p_on_date);
END$$

DELIMITER ;

SELECT card_num, client_name, fn_client_age(card_num, '2026-10-06') AS age
FROM clients;


-- 3. Триггеры (TRIGGER)

-- Добавляем в таблицу зон поле с количеством мест.
-- Его будут автоматически пересчитывать триггеры при добавлении и удалении мест.
ALTER TABLE zones ADD COLUMN places_count INT NOT NULL DEFAULT 0;

-- Заполняем начальные значения для уже существующих мест
UPDATE zones z
SET places_count = (SELECT COUNT(*) FROM places p WHERE p.zone_code = z.zone_code);

DROP TRIGGER IF EXISTS trg_places_after_insert;
DROP TRIGGER IF EXISTS trg_places_after_delete;
DROP TRIGGER IF EXISTS trg_places_after_update;

DELIMITER $$

-- Триггер 1. Добавили место - в его зоне стало на одно место больше.
-- NEW - это новая строка, которую только что вставили.
CREATE TRIGGER trg_places_after_insert
AFTER INSERT ON places
FOR EACH ROW
BEGIN
    UPDATE zones
    SET places_count = places_count + 1
    WHERE zone_code = NEW.zone_code;
END$$

-- Триггер 2. Удалили место - в его зоне стало на одно место меньше.
-- OLD - это строка, которую удалили.
CREATE TRIGGER trg_places_after_delete
AFTER DELETE ON places
FOR EACH ROW
BEGIN
    UPDATE zones
    SET places_count = places_count - 1
    WHERE zone_code = OLD.zone_code;
END$$

-- Триггер 3. Место перевели в другую зону - пересчитываем обе зоны
CREATE TRIGGER trg_places_after_update
AFTER UPDATE ON places
FOR EACH ROW
BEGIN
    IF OLD.zone_code <> NEW.zone_code THEN
        UPDATE zones SET places_count = places_count - 1 WHERE zone_code = OLD.zone_code;
        UPDATE zones SET places_count = places_count + 1 WHERE zone_code = NEW.zone_code;
    END IF;
END$$

DELIMITER ;

-- Проверка триггеров: смотрим количество, добавляем, переводим и удаляем место
SELECT zone_code, zone_name, places_count FROM zones;

INSERT INTO places (place_num, zone_code) VALUES ('036', 'BC');
SELECT zone_code, places_count FROM zones WHERE zone_code = 'BC';

UPDATE places SET zone_code = 'VP' WHERE place_num = '036';
SELECT zone_code, places_count FROM zones;

DELETE FROM places WHERE place_num = '036';
SELECT zone_code, places_count FROM zones;


DROP TRIGGER IF EXISTS trg_order_items_before_insert;
DROP TRIGGER IF EXISTS trg_clients_before_insert;

DELIMITER $$

-- Триггер 4. Бизнес-правило из ЛР1: клиентам младше 18 лет ночной тариф не оформляется.
-- BEFORE INSERT срабатывает до вставки и может её запретить через SIGNAL.
CREATE TRIGGER trg_order_items_before_insert
BEFORE INSERT ON order_items
FOR EACH ROW
BEGIN
    DECLARE v_age INT;

    IF NEW.tariff_code = '04' THEN
        SELECT TIMESTAMPDIFF(YEAR, c.birth_date, o.order_date) INTO v_age
        FROM orders o
        JOIN clients c ON c.card_num = o.card_num
        WHERE o.order_num = NEW.order_num;

        IF v_age < 18 THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Ночной тариф запрещён для клиентов младше 18 лет';
        END IF;
    END IF;
END$$

-- Триггер 5. Клиентом клуба может быть только человек не младше 14 лет
CREATE TRIGGER trg_clients_before_insert
BEFORE INSERT ON clients
FOR EACH ROW
BEGIN
    IF TIMESTAMPDIFF(YEAR, NEW.birth_date, CURRENT_DATE) < 14 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Клиент должен быть не младше 14 лет';
    END IF;
END$$

DELIMITER ;

-- Проверка триггера 4: несовершеннолетняя клиентка 100618 пробует взять ночной тариф.
-- Команда завершится ошибкой "Ночной тариф запрещён..." и строка не добавится.
-- Строка закомментирована, чтобы скрипт выполнялся до конца. Для проверки уберите "-- ".
-- INSERT INTO orders (order_num, order_date, start_time, shift_num, card_num) VALUES (99, '2026-10-06', '23:00', '000208', '100618');
-- INSERT INTO order_items (order_num, place_num, tariff_code, hours, price_per_hour) VALUES (99, '015', '04', 5, 90.00);


-- 4. Курсоры (DECLARE ... CURSOR)

-- Таблица резервной копии клиентов: те же поля плюс дата копирования
CREATE TABLE IF NOT EXISTS clients_backup (
    card_num     CHAR(6)      NOT NULL,
    client_name  VARCHAR(100) NOT NULL,
    birth_date   DATE         NOT NULL,
    phone_number VARCHAR(20)  NULL,
    backup_time  DATETIME     NOT NULL
);

DROP PROCEDURE IF EXISTS sp_backup_clients;

DELIMITER $$

-- Курсор 1. Резервное копирование таблицы клиентов.
-- Курсор проходит по строкам результата SELECT по одной и копирует каждую.
CREATE PROCEDURE sp_backup_clients()
BEGIN
    DECLARE v_done  INT DEFAULT 0;
    DECLARE v_card  CHAR(6);
    DECLARE v_name  VARCHAR(100);
    DECLARE v_birth DATE;
    DECLARE v_phone VARCHAR(20);
    DECLARE v_now   DATETIME DEFAULT NOW();

    DECLARE cur_clients CURSOR FOR
        SELECT card_num, client_name, birth_date, phone_number FROM clients;

    -- Когда строки закончатся, FETCH вызовет NOT FOUND и флаг станет 1
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

    OPEN cur_clients;

    read_loop: LOOP
        FETCH cur_clients INTO v_card, v_name, v_birth, v_phone;
        IF v_done = 1 THEN
            LEAVE read_loop;
        END IF;

        INSERT INTO clients_backup (card_num, client_name, birth_date, phone_number, backup_time)
        VALUES (v_card, v_name, v_birth, v_phone, v_now);
    END LOOP;

    CLOSE cur_clients;

    SELECT COUNT(*) AS copied_rows FROM clients_backup WHERE backup_time = v_now;
END$$

DELIMITER ;

CALL sp_backup_clients();
SELECT * FROM clients_backup;


-- Таблица резервной копии строк заказов
CREATE TABLE IF NOT EXISTS order_items_backup (
    order_num      INT           NOT NULL,
    place_num      CHAR(3)       NOT NULL,
    tariff_code    CHAR(2)       NOT NULL,
    hours          TINYINT       NOT NULL,
    price_per_hour DECIMAL(6, 2) NOT NULL,
    backup_time    DATETIME      NOT NULL
);

DROP PROCEDURE IF EXISTS sp_backup_order_items;

DELIMITER $$

-- Курсор 2. Резервное копирование строк заказов за указанный период
CREATE PROCEDURE sp_backup_order_items(IN p_date_from DATE, IN p_date_to DATE)
BEGIN
    DECLARE v_done   INT DEFAULT 0;
    DECLARE v_order  INT;
    DECLARE v_place  CHAR(3);
    DECLARE v_tariff CHAR(2);
    DECLARE v_hours  TINYINT;
    DECLARE v_price  DECIMAL(6, 2);
    DECLARE v_now    DATETIME DEFAULT NOW();

    DECLARE cur_items CURSOR FOR
        SELECT oi.order_num, oi.place_num, oi.tariff_code, oi.hours, oi.price_per_hour
        FROM order_items oi
        JOIN orders o ON o.order_num = oi.order_num
        WHERE o.order_date BETWEEN p_date_from AND p_date_to;

    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

    OPEN cur_items;

    copy_loop: LOOP
        FETCH cur_items INTO v_order, v_place, v_tariff, v_hours, v_price;
        IF v_done = 1 THEN
            LEAVE copy_loop;
        END IF;

        INSERT INTO order_items_backup (order_num, place_num, tariff_code, hours, price_per_hour, backup_time)
        VALUES (v_order, v_place, v_tariff, v_hours, v_price, v_now);
    END LOOP;

    CLOSE cur_items;

    SELECT COUNT(*) AS copied_rows FROM order_items_backup WHERE backup_time = v_now;
END$$

DELIMITER ;

CALL sp_backup_order_items('2026-10-03', '2026-10-04');
SELECT * FROM order_items_backup;


DROP PROCEDURE IF EXISTS sp_client_list;

DELIMITER $$

-- Курсор 3. Собирает в одну строку список клиентов, у которых есть заказы,
-- с количеством заказов, например: "Сидоров Алексей Викторович (4); ..."
CREATE PROCEDURE sp_client_list(OUT p_list TEXT)
BEGIN
    DECLARE v_done  INT DEFAULT 0;
    DECLARE v_name  VARCHAR(100);
    DECLARE v_count INT;

    DECLARE cur_list CURSOR FOR
        SELECT c.client_name, COUNT(*)
        FROM clients c
        JOIN orders o ON o.card_num = c.card_num
        GROUP BY c.card_num, c.client_name
        ORDER BY COUNT(*) DESC;

    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

    SET p_list = '';
    OPEN cur_list;

    list_loop: LOOP
        FETCH cur_list INTO v_name, v_count;
        IF v_done = 1 THEN
            LEAVE list_loop;
        END IF;
        SET p_list = CONCAT(p_list, v_name, ' (', v_count, '); ');
    END LOOP;

    CLOSE cur_list;
END$$

DELIMITER ;

CALL sp_client_list(@list);
SELECT @list AS clients_with_orders;
