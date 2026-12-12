# Компьютерный клуб: программная реализация БД на SQL

Лабораторная работа №5 «Программная реализация на SQL».

Тема БД: «Автоматизация учёта заказов на аренду игровых мест в компьютерном клубе (г. Пермь)».
Структура базы построена по даталогической модели из ЛР3 (8 таблиц в 3НФ из ЛР2),
пользователи и их права взяты из анализа требований ЛР1.

СУБД: **MySQL 8** (проверено на MySQL 8.4).

## Структура репозитория

| Файл | Что внутри |
| --- | --- |
| [sql/01_structure.sql](sql/01_structure.sql) | Часть 1: CREATE DATABASE, CREATE TABLE со связями, ALTER TABLE, INSERT, UPDATE, DELETE, CREATE USER и GRANT, DESCRIBE |
| [sql/02_queries.sql](sql/02_queries.sql) | Часть 2: SELECT с неявным и явным JOIN, агрегаты, GROUP BY/HAVING, подзапросы с IN и ALL, IF, VIEW и WITH, EXPLAIN и индексы, транзакции, PREPARE/EXECUTE |
| [sql/03_procedures.sql](sql/03_procedures.sql) | Часть 3: хранимые процедуры, функции, триггеры, курсоры |
| [sql/04_analytics.sql](sql/04_analytics.sql) | Часть 4: загрузка CSV (LOAD DATA), пропуски, дубликаты, унификация, преобразование типов, выбросы, статистики, оконные функции |
| [data/club_visits.csv](data/club_visits.csv) | Датасет посещений клуба (30 строк) с пропусками, выбросами и дубликатами |

## Схема базы данных

```mermaid
erDiagram
    zones ||--|{ places : "НАХОДИТСЯ_В"
    admins ||--o{ shifts : "ДЕЖУРИТ"
    shifts ||--o{ orders : "ОФОРМЛЯЕТСЯ_В"
    clients ||--o{ orders : "ДЕЛАЕТ"
    orders ||--|{ order_items : "СОСТОИТ_ИЗ"
    places ||--o{ order_items : "АРЕНДУЕТСЯ"
    tariffs ||--o{ order_items : "ПРИМЕНЯЕТСЯ"

    zones {
        char zone_code PK
        varchar zone_name
    }
    places {
        char place_num PK
        char zone_code FK
    }
    tariffs {
        char tariff_code PK
        varchar tariff_name
    }
    admins {
        char tab_num PK
        varchar admin_name
    }
    shifts {
        char shift_num PK
        date shift_date
        varchar shift_type
        char tab_num FK
    }
    clients {
        char card_num PK
        varchar client_name
        date birth_date
    }
    orders {
        int order_num PK
        date order_date
        time start_time
        char shift_num FK
        char card_num FK
    }
    order_items {
        int order_num PK, FK
        char place_num PK, FK
        char tariff_code FK
        tinyint hours
        decimal price_per_hour
    }
```

| Таблица | Название в ЛР2 | Поля |
| --- | --- | --- |
| zones | Зона | zone_code, zone_name |
| places | Место | place_num, zone_code |
| tariffs | Тариф | tariff_code, tariff_name |
| admins | Администратор | tab_num, admin_name |
| shifts | Смена | shift_num, shift_date, shift_type, tab_num |
| clients | Клиент | card_num, client_name, birth_date |
| orders | Шапка заказа | order_num, order_date, start_time, shift_num, card_num |
| order_items | Заказ | order_num, place_num, tariff_code, hours, price_per_hour |

## Как запустить

Файлы выполняются по порядку, каждый следующий использует объекты предыдущего.
Запускать нужно из корневой папки репозитория (из неё ищется файл `data/club_visits.csv`).

```bash
mysql -u root -p < sql/01_structure.sql
mysql -u root -p < sql/02_queries.sql
mysql -u root -p < sql/03_procedures.sql
mysql --local-infile=1 -u root -p < sql/04_analytics.sql
```

В MySQL Workbench файлы можно открыть и выполнить целиком (кнопка с молнией).
Для части 4 в настройках подключения на вкладке Advanced нужно добавить
`OPT_LOCAL_INFILE=1`, иначе LOAD DATA LOCAL не сработает.
Если Workbench не находит CSV по относительному пути, укажите в LOAD DATA полный путь к файлу.

## Кратко по частям

### Часть 1. Структура БД
* Таблицы создаются от родительских к дочерним, у каждой есть первичный ключ.
  Внешние ключи соответствуют связям из ЛР3.
* `order_items` имеет составной первичный ключ (order_num, place_num):
  одно место в одном заказе встречается только один раз.
* Ограничения CHECK из ЛР2: часы от 1 до 24, цена не меньше нуля, вид смены только «Дневная» или «Ночная»,
  формат кодов (две заглавные буквы у зоны, три цифры у места и т.д.).
* Пользователи по ЛР1: `club_admin` (администратор), `club_tech` (техник),
  `club_manager` (управляющий), `club_director` (директор, только просмотр).

### Часть 2. Запросы
* Запросы повторяют отчёты из ЛР1: выручка за смену, загрузка зон, популярность тарифов, постоянные клиенты.
* Представление `v_order_lines` собирает полную строку заказа с суммой. На нём строятся отчёты.
* EXPLAIN до и после индекса: без индекса `type = ALL` (полный просмотр таблицы),
  с индексом `type = ref` или `range` (поиск по индексу).
* Транзакции: оформление заказа (COMMIT), отмена заказа (ROLLBACK), точка сохранения (SAVEPOINT).

### Часть 3. Процедуры, функции, триггеры, курсоры
| Объект | Назначение |
| --- | --- |
| `sp_revenue_stats` | среднее, сумма, максимум, минимум по строкам заказов; запись результата с текущей датой в `revenue_stats` |
| `sp_shift_report` | отчёт о выручке за смену, итог возвращается через OUT-параметр |
| `sp_extend_rental` | продление аренды с проверками через SIGNAL |
| `fn_count_places_in_zone` | количество мест в зоне (результат в локальной переменной) |
| `fn_count_client_orders` | количество заказов клиента |
| `fn_order_total` | сумма заказа |
| `fn_client_age` | возраст клиента на дату |
| `trg_places_after_insert/delete/update` | автоматический пересчёт количества мест в зоне (`zones.places_count`) |
| `trg_order_items_before_insert` | запрет ночного тарифа для клиентов младше 18 лет |
| `trg_clients_before_insert` | запрет регистрации клиентов младше 14 лет |
| `sp_backup_clients` | курсор: резервная копия таблицы клиентов |
| `sp_backup_order_items` | курсор: резервная копия строк заказов за период |
| `sp_client_list` | курсор: список клиентов с количеством заказов в одной строке |

### Часть 4. Аналитика
Что специально заложено в `club_visits.csv` и как это обрабатывается:

| Проблема в данных | Пример | Обработка |
| --- | --- | --- |
| Пропуски | пустые ФИО, зона, часы, цена | ISNULL для подсчёта, COALESCE для замены |
| Дубликаты | визиты 9 и 20 записаны дважды | GROUP BY + HAVING для поиска, ROW_NUMBER для удаления |
| Разное написание | «vip», «Вип», «Standard», «Буткемп», «Ночь» | CASE + LOWER + TRIM, сверка со справочниками |
| Текстовые даты и числа | «05/10/2026», «120,00» | REPLACE, STR_TO_DATE, CONVERT |
| Выбросы | цена 9999,00 и 5,00, 48 часов | бизнес-правило 1–24 часа, межквартильный размах, правило трёх сигм |

Затем считаются среднее, стандартное отклонение, мода, медиана, квартили,
рейтинг клиентов (DENSE_RANK), группы чеков (NTILE), интервал между визитами (LAG)
и скользящее среднее выручки за 3 дня (ROWS BETWEEN 2 PRECEDING AND CURRENT ROW).
