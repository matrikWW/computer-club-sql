-- Лабораторная работа 5. Часть 2. Запросы
-- Перед запуском должен быть выполнен файл 01_structure.sql

SET NAMES utf8mb4;
USE computer_club;


-- 1. Неявное соединение таблиц с фильтром (WHERE) и сортировкой (ORDER BY)
-- Отчёт 1 из ЛР1 "Выручка за смену" для смены 000201.
-- Таблицы перечислены через запятую, а условия связи по ключам записаны в WHERE.
SELECT o.order_num,
       o.card_num,
       o.start_time,
       oi.place_num,
       z.zone_name,
       t.tariff_name,
       oi.hours,
       oi.price_per_hour,
       oi.hours * oi.price_per_hour AS amount
FROM orders o, order_items oi, places p, zones z, tariffs t
WHERE oi.order_num = o.order_num
  AND p.place_num = oi.place_num
  AND z.zone_code = p.zone_code
  AND t.tariff_code = oi.tariff_code
  AND o.shift_num = '000201'
ORDER BY o.order_num, oi.place_num;

-- Клиенты, которые брали ночной тариф, по алфавиту
SELECT DISTINCT c.client_name, c.card_num
FROM clients c, orders o, order_items oi
WHERE o.card_num = c.card_num
  AND oi.order_num = o.order_num
  AND oi.tariff_code = '04'
ORDER BY c.client_name;


-- 2. Явное соединение таблиц (JOIN)

-- Шапка отчёта за смену: номер, дата, вид смены и ФИО дежурного администратора
SELECT s.shift_num, s.shift_date, s.shift_type, a.admin_name
FROM shifts s
INNER JOIN admins a ON a.tab_num = s.tab_num
ORDER BY s.shift_num;

-- Все заказы с клиентом, сменой и администратором, который оформил заказ
SELECT o.order_num, o.order_date, o.start_time,
       c.client_name, s.shift_type, a.admin_name
FROM orders o
JOIN clients c ON c.card_num = o.card_num
JOIN shifts s  ON s.shift_num = o.shift_num
JOIN admins a  ON a.tab_num = s.tab_num
ORDER BY o.order_date, o.start_time;

-- LEFT JOIN: все клиенты, в том числе те, у кого ещё нет заказов (у них NULL)
SELECT c.card_num, c.client_name, o.order_num
FROM clients c
LEFT JOIN orders o ON o.card_num = c.card_num
ORDER BY c.client_name, o.order_num;

-- RIGHT JOIN: все администраторы, даже без смен в графике
SELECT a.admin_name, s.shift_num, s.shift_date
FROM shifts s
RIGHT JOIN admins a ON a.tab_num = s.tab_num
ORDER BY a.admin_name;


-- 3. Агрегирующие операции (SUM, AVG, COUNT, MAX, MIN)

-- Общие показатели клуба за весь период
SELECT COUNT(DISTINCT order_num)        AS orders_count,
       COUNT(*)                         AS rented_places,
       SUM(hours)                       AS total_hours,
       SUM(hours * price_per_hour)      AS total_revenue,
       ROUND(AVG(price_per_hour), 2)    AS avg_price,
       MAX(price_per_hour)              AS max_price,
       MIN(price_per_hour)              AS min_price
FROM order_items;

-- Сумма заказа 15 (по бизнес-правилу сумма не хранится, а вычисляется)
SELECT SUM(hours * price_per_hour) AS order_total
FROM order_items
WHERE order_num = 15;


-- 4. Группировка GROUP BY и фильтрация HAVING

-- Выручка по каждой смене
SELECT o.shift_num,
       SUM(oi.hours) AS hours_sold,
       SUM(oi.hours * oi.price_per_hour) AS revenue
FROM orders o
JOIN order_items oi ON oi.order_num = o.order_num
GROUP BY o.shift_num
ORDER BY o.shift_num;

-- Отчёт 2 из ЛР1 "Загрузка игровых мест по зонам" за период 03.10 - 06.10.2026 (4 дня).
-- Доступно часов = число мест в зоне * 24 часа * число дней.
SELECT z.zone_name,
       pc.places_in_zone,
       COALESCE(SUM(oi.hours), 0) AS hours_sold,
       pc.places_in_zone * 24 * 4 AS hours_available,
       ROUND(COALESCE(SUM(oi.hours), 0) / (pc.places_in_zone * 24 * 4) * 100, 1) AS load_percent,
       COALESCE(SUM(oi.hours * oi.price_per_hour), 0) AS revenue
FROM zones z
JOIN (SELECT zone_code, COUNT(*) AS places_in_zone
      FROM places
      GROUP BY zone_code) pc ON pc.zone_code = z.zone_code
LEFT JOIN places p ON p.zone_code = z.zone_code
LEFT JOIN order_items oi ON oi.place_num = p.place_num
GROUP BY z.zone_code, z.zone_name, pc.places_in_zone
ORDER BY revenue DESC;

-- Отчёт 4 из ЛР1 "Постоянные клиенты": клиенты, сделавшие 2 и более заказа.
-- WHERE фильтрует строки до группировки, HAVING фильтрует уже готовые группы.
SELECT c.card_num,
       c.client_name,
       COUNT(DISTINCT o.order_num) AS orders_count,
       SUM(oi.hours) AS total_hours,
       SUM(oi.hours * oi.price_per_hour) AS total_paid
FROM clients c
JOIN orders o       ON o.card_num = c.card_num
JOIN order_items oi ON oi.order_num = o.order_num
GROUP BY c.card_num, c.client_name
HAVING COUNT(DISTINCT o.order_num) >= 2
ORDER BY total_paid DESC;


-- 5. Вложенные подзапросы, операторы IN и ALL

-- IN: клиенты, которые хотя бы раз арендовали место в VIP-зоне
SELECT card_num, client_name
FROM clients
WHERE card_num IN (SELECT o.card_num
                   FROM orders o
                   JOIN order_items oi ON oi.order_num = o.order_num
                   JOIN places p ON p.place_num = oi.place_num
                   WHERE p.zone_code = 'VP');

-- NOT IN: игровые места, которые ни разу не арендовали
SELECT place_num, zone_code
FROM places
WHERE place_num NOT IN (SELECT place_num FROM order_items)
ORDER BY place_num;

-- ALL: строка заказа с самой высокой ценой часа (цена больше или равна всем остальным)
SELECT order_num, place_num, price_per_hour
FROM order_items
WHERE price_per_hour >= ALL (SELECT price_per_hour FROM order_items);

-- ALL: заказы, сумма которых больше суммы любого заказа клиента 100245
SELECT order_num, SUM(hours * price_per_hour) AS order_total
FROM order_items
GROUP BY order_num
HAVING SUM(hours * price_per_hour) > ALL (
    SELECT SUM(oi.hours * oi.price_per_hour)
    FROM order_items oi
    JOIN orders o ON o.order_num = oi.order_num
    WHERE o.card_num = '100245'
    GROUP BY oi.order_num
);

-- Подзапрос в SELECT: количество заказов у каждого клиента
SELECT c.client_name,
       (SELECT COUNT(*) FROM orders o WHERE o.card_num = c.card_num) AS orders_count
FROM clients c
ORDER BY orders_count DESC;


-- 6. Функция управления потоком IF

-- Проверка бизнес-правила: клиентам младше 18 лет ночной тариф не оформляется.
-- TIMESTAMPDIFF считает полный возраст клиента на дату заказа.
SELECT o.order_num,
       c.client_name,
       TIMESTAMPDIFF(YEAR, c.birth_date, o.order_date) AS age,
       t.tariff_name,
       IF(TIMESTAMPDIFF(YEAR, c.birth_date, o.order_date) < 18 AND oi.tariff_code = '04',
          'Нарушение', 'Допустимо') AS night_check
FROM orders o
JOIN clients c      ON c.card_num = o.card_num
JOIN order_items oi ON oi.order_num = o.order_num
JOIN tariffs t      ON t.tariff_code = oi.tariff_code
ORDER BY o.order_num;

-- Статус клиента для назначения скидки: 3 и более заказа - постоянный клиент
SELECT c.client_name,
       COUNT(o.order_num) AS orders_count,
       IF(COUNT(o.order_num) >= 3, 'Постоянный (скидка 10%)', 'Обычный') AS client_status
FROM clients c
LEFT JOIN orders o ON o.card_num = c.card_num
GROUP BY c.card_num, c.client_name
ORDER BY orders_count DESC;

-- CASE: к какой смене по времени относится начало заказа
SELECT order_num, start_time,
       CASE
           WHEN start_time >= '08:00' AND start_time < '20:00' THEN 'Дневное время'
           ELSE 'Ночное время'
       END AS time_of_day
FROM orders;


-- 7. Представление (CREATE VIEW) на самый популярный запрос
-- Чаще всего нужна полная строка заказа: клиент, место, зона, тариф и сумма.
-- На этом представлении строятся все отчёты клуба.
CREATE OR REPLACE VIEW v_order_lines AS
SELECT o.order_num,
       o.order_date,
       o.start_time,
       o.shift_num,
       c.card_num,
       c.client_name,
       oi.place_num,
       z.zone_name,
       t.tariff_name,
       oi.hours,
       oi.price_per_hour,
       oi.hours * oi.price_per_hour AS amount
FROM orders o
JOIN clients c      ON c.card_num = o.card_num
JOIN order_items oi ON oi.order_num = o.order_num
JOIN places p       ON p.place_num = oi.place_num
JOIN zones z        ON z.zone_code = p.zone_code
JOIN tariffs t      ON t.tariff_code = oi.tariff_code;

-- Пользуемся представлением как обычной таблицей
SELECT * FROM v_order_lines WHERE shift_num = '000203';

SELECT zone_name, SUM(amount) AS revenue
FROM v_order_lines
GROUP BY zone_name;

-- Временное представление WITH (существует только во время выполнения запроса).
-- Отчёт 3 из ЛР1 "Популярность тарифов" с долей каждого тарифа в выручке.
WITH tariff_stats AS (
    SELECT t.tariff_name,
           COUNT(*) AS places_rented,
           SUM(oi.hours) AS hours_sold,
           SUM(oi.hours * oi.price_per_hour) AS revenue
    FROM order_items oi
    JOIN tariffs t ON t.tariff_code = oi.tariff_code
    GROUP BY t.tariff_name
),
total AS (
    SELECT SUM(revenue) AS total_revenue FROM tariff_stats
)
SELECT ts.tariff_name,
       ts.places_rented,
       ts.hours_sold,
       ts.revenue,
       ROUND(ts.revenue / total.total_revenue * 100, 1) AS share_percent
FROM tariff_stats ts, total
ORDER BY ts.revenue DESC;


-- 8. Анализ и оптимизация запросов (EXPLAIN, CREATE INDEX)

-- Частый запрос: заказы за определённую дату.
-- До создания индекса в плане type = ALL, то есть полный просмотр таблицы.
EXPLAIN
SELECT order_num, start_time, card_num
FROM orders
WHERE order_date = '2026-10-05';

-- Создаём индекс по дате заказа
CREATE INDEX idx_orders_date ON orders (order_date);

-- После создания индекса type = ref, key = idx_orders_date: MySQL ищет по индексу
EXPLAIN
SELECT order_num, start_time, card_num
FROM orders
WHERE order_date = '2026-10-05';

-- Поиск клиента по ФИО: тоже полный просмотр без индекса
EXPLAIN
SELECT card_num, client_name FROM clients WHERE client_name LIKE 'Сидоров%';

CREATE INDEX idx_clients_name ON clients (client_name);

-- С индексом type = range: поиск по началу строки использует индекс
EXPLAIN
SELECT card_num, client_name FROM clients WHERE client_name LIKE 'Сидоров%';

-- Список индексов таблицы
SHOW INDEX FROM orders;


-- 9. Транзакции (START TRANSACTION)

-- Оформление заказа: шапка и строки заказа должны сохраниться вместе.
-- Если что-то пойдёт не так, ни одна запись не попадёт в базу.
START TRANSACTION;

INSERT INTO orders (order_date, start_time, shift_num, card_num)
VALUES ('2026-10-06', '15:00', '000207', '100733');

-- LAST_INSERT_ID() возвращает номер только что созданного заказа
SET @new_order = LAST_INSERT_ID();

INSERT INTO order_items (order_num, place_num, tariff_code, hours, price_per_hour) VALUES
    (@new_order, '026', '02', 3, 175.00),
    (@new_order, '027', '02', 3, 175.00);

COMMIT;

SELECT * FROM v_order_lines WHERE order_num = @new_order;

-- Отмена транзакции: клиент передумал во время оформления заказа
START TRANSACTION;

INSERT INTO orders (order_date, start_time, shift_num, card_num)
VALUES ('2026-10-06', '16:00', '000207', '100512');

SET @cancel_order = LAST_INSERT_ID();

INSERT INTO order_items (order_num, place_num, tariff_code, hours, price_per_hour)
VALUES (@cancel_order, '012', '01', 2, 120.00);

ROLLBACK;

-- Заказа нет: ROLLBACK отменил все изменения транзакции
SELECT COUNT(*) AS found FROM orders WHERE order_num = @cancel_order;

-- Точка сохранения SAVEPOINT: продление аренды сохраняем, ошибочную скидку отменяем
START TRANSACTION;

UPDATE order_items SET hours = hours + 1
WHERE order_num = 50 AND place_num = '004';

SAVEPOINT after_extend;

UPDATE order_items SET price_per_hour = 0
WHERE order_num = 50 AND place_num = '004';

ROLLBACK TO SAVEPOINT after_extend;

COMMIT;

SELECT order_num, place_num, hours, price_per_hour
FROM order_items
WHERE order_num = 50;


-- 10. Подготовленный запрос (PREPARE, EXECUTE, DEALLOCATE)
-- Отчёт о выручке за смену с параметром: вместо ? подставляется номер смены.
PREPARE shift_report FROM
    'SELECT order_num, place_num, zone_name, tariff_name, hours, price_per_hour, amount
     FROM v_order_lines
     WHERE shift_num = ?
     ORDER BY order_num, place_num';

SET @shift = '000201';
EXECUTE shift_report USING @shift;

-- Тот же запрос выполняем для другой смены без повторной подготовки
SET @shift = '000202';
EXECUTE shift_report USING @shift;

DEALLOCATE PREPARE shift_report;
