-- Лабораторная работа 5. Часть 4. Аналитика данных
-- Датасет: data/club_visits.csv, журнал посещений клуба (30 строк).
-- В данных специально есть пропуски, выбросы, дубликаты и разные написания зон и тарифов.
--
-- Запуск из корневой папки проекта (путь к CSV указан относительно неё):
--   mysql --local-infile=1 -u root -p < sql/04_analytics.sql

SET NAMES utf8mb4;
USE computer_club;

-- Разрешаем серверу принимать файлы с компьютера клиента (нужны права root)
SET GLOBAL local_infile = 1;


-- 1. Загрузка датасета (LOAD DATA)

-- Сырые данные загружаем в таблицу, где все поля текстовые,
-- чтобы загрузка не упала на неправильных датах и числах.
-- row_id нужен, чтобы отличать полностью одинаковые строки-дубликаты.
DROP TABLE IF EXISTS visits_raw;

CREATE TABLE visits_raw (
    row_id         INT AUTO_INCREMENT PRIMARY KEY,
    session_id     VARCHAR(10),
    visit_date     VARCHAR(20),
    card_num       VARCHAR(10),
    client_name    VARCHAR(100),
    zone_name      VARCHAR(30),
    tariff_name    VARCHAR(30),
    hours          VARCHAR(10),
    price_per_hour VARCHAR(20)
);

-- Поля разделены точкой с запятой, первая строка файла - заголовок (IGNORE 1 LINES).
-- Значения сначала читаются в переменные @..., затем в SET пустые строки
-- превращаются в NULL (NULLIF), а у последнего поля убирается символ \r (если файл с Windows).
LOAD DATA LOCAL INFILE 'data/club_visits.csv'
INTO TABLE visits_raw
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ';'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(session_id, visit_date, card_num, @client_name, @zone_name, tariff_name, @hours, @price)
SET client_name    = NULLIF(@client_name, ''),
    zone_name      = NULLIF(@zone_name, ''),
    hours          = NULLIF(@hours, ''),
    price_per_hour = NULLIF(TRIM(TRAILING '\r' FROM @price), '');

SELECT COUNT(*) AS loaded_rows FROM visits_raw;
SELECT * FROM visits_raw;


-- 2. Проверка данных на пропуски (ISNULL, COALESCE)

-- ISNULL(x) возвращает 1, если значение пустое, поэтому SUM даёт число пропусков в столбце
SELECT SUM(ISNULL(client_name))    AS empty_client_name,
       SUM(ISNULL(zone_name))      AS empty_zone,
       SUM(ISNULL(tariff_name))    AS empty_tariff,
       SUM(ISNULL(hours))          AS empty_hours,
       SUM(ISNULL(price_per_hour)) AS empty_price
FROM visits_raw;

-- Строки, в которых есть хотя бы один пропуск
SELECT *
FROM visits_raw
WHERE client_name IS NULL OR zone_name IS NULL
   OR hours IS NULL OR price_per_hour IS NULL;

-- COALESCE возвращает первое непустое значение из списка: так пропуски видно сразу
SELECT session_id,
       COALESCE(client_name, 'нет ФИО')   AS client_name,
       COALESCE(zone_name, 'не указана')  AS zone_name,
       COALESCE(hours, 'нет данных')      AS hours
FROM visits_raw
WHERE client_name IS NULL OR zone_name IS NULL OR hours IS NULL;

-- Заполняем пропуски.
-- ФИО берём из справочника клиентов по номеру карты.
UPDATE visits_raw v
JOIN clients c ON c.card_num = v.card_num
SET v.client_name = COALESCE(v.client_name, c.client_name)
WHERE v.client_name IS NULL;

-- Количество часов: значение по умолчанию из ЛР2 - 1 час
UPDATE visits_raw
SET hours = COALESCE(hours, '1')
WHERE hours IS NULL;

-- Зону, которую не указали, помечаем явно
UPDATE visits_raw
SET zone_name = COALESCE(zone_name, 'Не указана')
WHERE zone_name IS NULL;


-- 3. Обнаружение и удаление дубликатов

-- Дубликаты: одинаковые строки, которые встречаются больше одного раза
SELECT session_id, visit_date, card_num, zone_name, tariff_name, hours, price_per_hour,
       COUNT(*) AS repeats
FROM visits_raw
GROUP BY session_id, visit_date, card_num, zone_name, tariff_name, hours, price_per_hour
HAVING COUNT(*) > 1;

-- ROW_NUMBER нумерует одинаковые строки внутри группы: 1, 2, ...
-- Оставляем первую строку (rn = 1), остальные удаляем.
-- Внешний SELECT нужен, потому что MySQL не даёт удалять из таблицы,
-- которую тот же запрос читает напрямую.
DELETE FROM visits_raw
WHERE row_id IN (
    SELECT row_id FROM (
        SELECT row_id,
               ROW_NUMBER() OVER (
                   PARTITION BY session_id, visit_date, card_num, zone_name,
                                tariff_name, hours, price_per_hour
                   ORDER BY row_id) AS rn
        FROM visits_raw
    ) numbered
    WHERE rn > 1
);

SELECT COUNT(*) AS rows_without_duplicates FROM visits_raw;


-- 4. Унификация справочных данных

-- Видим разные написания одной и той же зоны и тарифа.
-- BINARY нужен, чтобы 'VIP' и 'vip' считались разными значениями.
SELECT DISTINCT BINARY zone_name AS zone_variant, zone_name FROM visits_raw;
SELECT DISTINCT BINARY tariff_name AS tariff_variant, tariff_name FROM visits_raw;

-- Приводим к названиям из справочников zones и tariffs.
-- TRIM убирает лишние пробелы, LOWER переводит в нижний регистр для сравнения.
UPDATE visits_raw
SET zone_name = CASE
        WHEN LOWER(TRIM(zone_name)) IN ('стандарт', 'standard') THEN 'Стандарт'
        WHEN LOWER(TRIM(zone_name)) IN ('vip', 'вип')           THEN 'VIP'
        WHEN LOWER(TRIM(zone_name)) IN ('bootcamp', 'буткемп')  THEN 'Bootcamp'
        ELSE TRIM(zone_name)
    END;

UPDATE visits_raw
SET tariff_name = CASE
        WHEN LOWER(TRIM(tariff_name)) = 'почасовой'           THEN 'Почасовой'
        WHEN LOWER(TRIM(tariff_name)) IN ('ночь', 'ночной')   THEN 'Ночной'
        ELSE TRIM(tariff_name)
    END;

-- Проверка: значения, которых нет в справочниках (должна остаться только 'Не указана')
SELECT DISTINCT zone_name FROM visits_raw
WHERE zone_name NOT IN (SELECT zone_name FROM zones);

SELECT DISTINCT tariff_name FROM visits_raw
WHERE tariff_name NOT IN (SELECT tariff_name FROM tariffs);


-- 5. Преобразование типов данных (CONVERT, REPLACE, STR_TO_DATE)

-- Пример преобразований на нескольких строках:
-- дата '05/10/2026' -> REPLACE меняет '/' на '.' -> STR_TO_DATE превращает текст в DATE;
-- цена '120,00' -> REPLACE меняет запятую на точку -> CONVERT превращает в DECIMAL.
SELECT visit_date,
       STR_TO_DATE(REPLACE(visit_date, '/', '.'), '%d.%m.%Y') AS visit_date_converted,
       price_per_hour,
       CONVERT(REPLACE(price_per_hour, ',', '.'), DECIMAL(8, 2)) AS price_converted,
       CONVERT(hours, UNSIGNED) AS hours_converted
FROM visits_raw
LIMIT 5;

-- Создаём чистую таблицу с правильными типами данных
DROP TABLE IF EXISTS visits;

CREATE TABLE visits (
    session_id     INT PRIMARY KEY,
    visit_date     DATE          NOT NULL,
    card_num       CHAR(6)       NOT NULL,
    client_name    VARCHAR(100)  NOT NULL,
    zone_name      VARCHAR(30)   NOT NULL,
    tariff_name    VARCHAR(30)   NOT NULL,
    hours          INT           NOT NULL,
    price_per_hour DECIMAL(8, 2) NULL,
    is_outlier     TINYINT       NOT NULL DEFAULT 0
);

INSERT INTO visits (session_id, visit_date, card_num, client_name, zone_name,
                    tariff_name, hours, price_per_hour)
SELECT CONVERT(session_id, UNSIGNED),
       STR_TO_DATE(REPLACE(visit_date, '/', '.'), '%d.%m.%Y'),
       card_num,
       client_name,
       zone_name,
       tariff_name,
       CONVERT(hours, UNSIGNED),
       CONVERT(REPLACE(price_per_hour, ',', '.'), DECIMAL(8, 2))
FROM visits_raw;

DESCRIBE visits;

-- Пропущенную цену заполняем средней ценой часа в той же зоне и с тем же тарифом
UPDATE visits v
JOIN (SELECT zone_name, tariff_name, ROUND(AVG(price_per_hour), 2) AS avg_price
      FROM visits
      WHERE price_per_hour IS NOT NULL
      GROUP BY zone_name, tariff_name) a
  ON a.zone_name = v.zone_name AND a.tariff_name = v.tariff_name
SET v.price_per_hour = a.avg_price
WHERE v.price_per_hour IS NULL;

SELECT * FROM visits ORDER BY session_id;


-- 6. Проверка данных на наличие выбросов

-- Способ 1. Нарушение бизнес-правила: за одно место можно оплатить от 1 до 24 часов
SELECT session_id, client_name, hours
FROM visits
WHERE hours NOT BETWEEN 1 AND 24;

-- Способ 2. Межквартильный размах (IQR) для цены часа.
-- Q1 и Q3 - первый и третий квартили, IQR = Q3 - Q1.
-- Выброс - значение меньше Q1 - 1.5*IQR или больше Q3 + 1.5*IQR.
-- Квартили считаем методом ближайшего ранга: строки нумеруются по возрастанию цены,
-- Q1 - первое значение, у которого номер не меньше 25% от числа строк.
SELECT MIN(CASE WHEN rn >= 0.25 * cnt THEN price_per_hour END),
       MIN(CASE WHEN rn >= 0.75 * cnt THEN price_per_hour END)
INTO @q1, @q3
FROM (SELECT price_per_hour,
             ROW_NUMBER() OVER (ORDER BY price_per_hour) AS rn,
             COUNT(*) OVER () AS cnt
      FROM visits) ordered;

SET @iqr = @q3 - @q1;

SELECT @q1 AS q1, @q3 AS q3, @iqr AS iqr,
       ROUND(@q1 - 1.5 * @iqr, 2) AS lower_bound,
       ROUND(@q3 + 1.5 * @iqr, 2) AS upper_bound;

SELECT session_id, client_name, zone_name, price_per_hour
FROM visits
WHERE price_per_hour < @q1 - 1.5 * @iqr
   OR price_per_hour > @q3 + 1.5 * @iqr;

-- Способ 3. Правило трёх сигм: значение дальше 3 стандартных отклонений от среднего
SELECT AVG(price_per_hour), STDDEV_SAMP(price_per_hour)
INTO @avg_price, @std_price
FROM visits;

SELECT session_id, price_per_hour,
       ROUND((price_per_hour - @avg_price) / @std_price, 2) AS z_score
FROM visits
WHERE ABS(price_per_hour - @avg_price) > 3 * @std_price;

-- Помечаем выбросы, чтобы не учитывать их в статистике (сами строки не удаляем)
UPDATE visits
SET is_outlier = 1
WHERE hours NOT BETWEEN 1 AND 24
   OR price_per_hour < @q1 - 1.5 * @iqr
   OR price_per_hour > @q3 + 1.5 * @iqr;

SELECT session_id, client_name, hours, price_per_hour
FROM visits
WHERE is_outlier = 1;

-- Дальше работаем с представлением, где нет выбросов, и сразу считаем сумму визита
CREATE OR REPLACE VIEW v_visits_clean AS
SELECT session_id, visit_date, card_num, client_name, zone_name, tariff_name,
       hours, price_per_hour, hours * price_per_hour AS amount
FROM visits
WHERE is_outlier = 0;


-- 7. Описательные статистики (по сумме визита amount)

-- Количество, среднее, стандартное отклонение, минимум, максимум
SELECT COUNT(*)                     AS visits_count,
       ROUND(AVG(amount), 2)        AS mean_amount,
       ROUND(STDDEV_SAMP(amount), 2) AS std_amount,
       MIN(amount)                  AS min_amount,
       MAX(amount)                  AS max_amount,
       SUM(amount)                  AS total_amount
FROM v_visits_clean;

-- Мода - самое частое значение. Группируем и берём группу с наибольшим числом строк.
SELECT amount AS mode_amount, COUNT(*) AS frequency
FROM v_visits_clean
GROUP BY amount
ORDER BY frequency DESC, amount
LIMIT 1;

-- Мода по зонам: в какой зоне чаще всего бывают клиенты
SELECT zone_name AS mode_zone, COUNT(*) AS frequency
FROM v_visits_clean
GROUP BY zone_name
ORDER BY frequency DESC
LIMIT 1;

-- Медиана - середина упорядоченного ряда.
-- При нечётном количестве это одно среднее значение, при чётном - среднее двух средних.
SELECT AVG(amount) AS median_amount
FROM (SELECT amount,
             ROW_NUMBER() OVER (ORDER BY amount) AS rn,
             COUNT(*) OVER () AS cnt
      FROM v_visits_clean) ordered
WHERE rn IN (FLOOR((cnt + 1) / 2), CEIL((cnt + 1) / 2));

-- Квартили Q1, Q2, Q3 (метод ближайшего ранга) и межквартильный размах
SELECT MIN(CASE WHEN rn >= 0.25 * cnt THEN amount END) AS q1,
       MIN(CASE WHEN rn >= 0.50 * cnt THEN amount END) AS q2,
       MIN(CASE WHEN rn >= 0.75 * cnt THEN amount END) AS q3,
       MIN(CASE WHEN rn >= 0.75 * cnt THEN amount END)
         - MIN(CASE WHEN rn >= 0.25 * cnt THEN amount END) AS iqr
FROM (SELECT amount,
             ROW_NUMBER() OVER (ORDER BY amount) AS rn,
             COUNT(*) OVER () AS cnt
      FROM v_visits_clean) ordered;

-- Статистика по зонам
SELECT zone_name,
       COUNT(*)                      AS visits_count,
       ROUND(AVG(amount), 2)         AS mean_amount,
       ROUND(STDDEV_SAMP(amount), 2) AS std_amount,
       SUM(amount)                   AS revenue
FROM v_visits_clean
GROUP BY zone_name
ORDER BY revenue DESC;


-- 8. Ранжирование (DENSE_RANK)
-- Рейтинг клиентов по сумме оплат. DENSE_RANK даёт одинаковое место при равных суммах
-- и не пропускает номера (1, 2, 2, 3), в отличие от RANK (1, 2, 2, 4).
SELECT card_num,
       client_name,
       SUM(amount) AS total_paid,
       DENSE_RANK() OVER (ORDER BY SUM(amount) DESC) AS client_rank
FROM v_visits_clean
GROUP BY card_num, client_name;

-- Рейтинг визитов по сумме внутри каждой зоны (PARTITION BY делит на зоны)
SELECT zone_name, session_id, client_name, amount,
       DENSE_RANK() OVER (PARTITION BY zone_name ORDER BY amount DESC) AS rank_in_zone
FROM v_visits_clean
ORDER BY zone_name, rank_in_zone;


-- 9. Разбивка на группы (NTILE)
-- NTILE(3) делит визиты, упорядоченные по сумме, на 3 примерно равные группы:
-- 1 - низкий чек, 2 - средний, 3 - высокий.
SELECT session_id, client_name, amount,
       NTILE(3) OVER (ORDER BY amount) AS amount_group,
       CASE NTILE(3) OVER (ORDER BY amount)
           WHEN 1 THEN 'Низкий чек'
           WHEN 2 THEN 'Средний чек'
           ELSE 'Высокий чек'
       END AS group_name
FROM v_visits_clean
ORDER BY amount;


-- 10. Смещение (LAG)
-- LAG берёт значение из предыдущей строки. Для каждого клиента смотрим дату
-- и сумму его прошлого визита: через сколько дней он вернулся и как изменился чек.
SELECT card_num,
       client_name,
       visit_date,
       amount,
       LAG(visit_date) OVER (PARTITION BY card_num ORDER BY visit_date, session_id) AS prev_visit,
       DATEDIFF(visit_date,
                LAG(visit_date) OVER (PARTITION BY card_num ORDER BY visit_date, session_id)) AS days_between,
       amount - LAG(amount) OVER (PARTITION BY card_num ORDER BY visit_date, session_id) AS amount_change
FROM v_visits_clean
ORDER BY card_num, visit_date, session_id;


-- 11. Фреймы ROWS и скользящее среднее
-- Сначала считаем выручку за каждый день (временное представление WITH),
-- потом для каждого дня - среднее за этот день и два предыдущих
-- (ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) и накопительный итог.
WITH daily AS (
    SELECT visit_date, SUM(amount) AS day_revenue
    FROM v_visits_clean
    GROUP BY visit_date
)
SELECT visit_date,
       day_revenue,
       ROUND(AVG(day_revenue) OVER (ORDER BY visit_date
                                    ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2) AS moving_avg_3days,
       SUM(day_revenue) OVER (ORDER BY visit_date
                              ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_total
FROM daily
ORDER BY visit_date;
