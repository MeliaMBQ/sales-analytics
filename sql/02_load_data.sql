-- =============================================================
-- 02_load_data.sql · 数据装载与环境校验
-- 推荐方式：python scripts/build_database.py（自动完成建表 + 装载 + 校验）
-- 也可以用 sqlite3 CLI 手工装载，见下方步骤
-- =============================================================

-- -------------------------------------------------------------
-- 方式一：SQLite（推荐，仓库自带 data/sales.db）
-- -------------------------------------------------------------
-- 重新构建：
--   python scripts/build_database.py
--
-- 手工命令（在项目根目录执行）：
--   sqlite3 data/sales.db
--   .read sql/01_schema.sql
--   .mode csv
--   .import --skip 1 --csv data/raw/dim_date.csv            dim_date
--   .import --skip 1 --csv data/raw/dim_group.csv           dim_group
--   .import --skip 1 --csv data/raw/dim_employee.csv        dim_employee
--   .import --skip 1 --csv data/raw/dim_channel.csv         dim_channel
--   .import --skip 1 --csv data/raw/dim_product.csv         dim_product
--   .import --skip 1 --csv data/raw/dim_commission_rule.csv dim_commission_rule
--   .import --skip 1 --csv data/raw/fact_leads.csv          fact_leads
--   .import --skip 1 --csv data/raw/fact_orders.csv         fact_orders
--
-- 注意：CSV 为 UTF-8 with BOM。Python 脚本已自动用 utf-8-sig 处理；
--       用 CLI 导入若首列名带 BOM，可先把 CSV 另存为 UTF-8 无 BOM。

-- -------------------------------------------------------------
-- 方式二：MySQL / PostgreSQL
-- -------------------------------------------------------------
-- 1) 用 sql/01_schema.sql 建表（TEXT → VARCHAR，REAL → DECIMAL(18,2)）
-- 2) 导入 data/raw/*.csv（LOAD DATA INFILE / \copy）
-- 3) 03 ~ 08 分析脚本使用标准 SQL，可直接执行

-- -------------------------------------------------------------
-- 装载后自检（这四行必须对上）
-- -------------------------------------------------------------
SELECT 'fact_orders 行数' AS check_item, COUNT(*) AS actual, 1277 AS expected FROM fact_orders
UNION ALL
SELECT 'fact_leads 行数', COUNT(*), 20360 FROM fact_leads
UNION ALL
SELECT '订单金额合计', CAST(SUM(order_amt) AS INTEGER), 2275517 FROM fact_orders
UNION ALL
SELECT '投放成本合计', CAST(SUM(lead_cost) AS INTEGER), 1528795 FROM fact_leads;
