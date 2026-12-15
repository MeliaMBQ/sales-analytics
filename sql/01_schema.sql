-- =============================================================
-- 01_schema.sql · 星型模型建表脚本（SQLite 3）
-- 统计周期：2026-03-01 ~ 2026-03-14
-- 结构：2 张事实表 + 6 张维度表 + 2 个分析视图
-- 说明：
--   1) 金额单位均为「元」，比率字段以小数存储（0.14 = 14%）
--   2) 本脚本可直接重复执行：DROP → CREATE → INDEX → VIEW
--   3) MySQL / PostgreSQL 迁移时把 TEXT 改为 VARCHAR，REAL 改为 DECIMAL 即可
-- =============================================================

PRAGMA foreign_keys = OFF;

-- -------------------------------------------------------------
-- 清理旧对象
-- -------------------------------------------------------------
DROP VIEW  IF EXISTS v_daily_summary;
DROP VIEW  IF EXISTS v_commission_detail;
DROP VIEW  IF EXISTS v_employee_performance;
DROP TABLE IF EXISTS fact_orders;
DROP TABLE IF EXISTS fact_leads;
DROP TABLE IF EXISTS dim_date;
DROP TABLE IF EXISTS dim_group;
DROP TABLE IF EXISTS dim_employee;
DROP TABLE IF EXISTS dim_channel;
DROP TABLE IF EXISTS dim_product;
DROP TABLE IF EXISTS dim_commission_rule;

-- -------------------------------------------------------------
-- 一、维度表
-- -------------------------------------------------------------

-- 日期维：2026-03-01 ~ 2026-03-14
CREATE TABLE dim_date (
    date_key     INTEGER PRIMARY KEY,   -- YYYYMMDD
    full_date    TEXT    NOT NULL,
    year         INTEGER NOT NULL,
    quarter      INTEGER NOT NULL,
    month        INTEGER NOT NULL,
    month_name   TEXT,
    day          INTEGER NOT NULL,
    day_of_week  INTEGER,               -- 1=周一 … 7=周日
    day_name     TEXT,
    week_of_year INTEGER,
    is_weekend   INTEGER,               -- 1=周末
    period       TEXT                   -- 上半月 / 下半月
);

-- 组织维：9 个业务小组，分属前端 / 后端
CREATE TABLE dim_group (
    group_id   TEXT PRIMARY KEY,
    group_name TEXT NOT NULL,
    side       TEXT NOT NULL,           -- 前端 / 后端
    headcount  INTEGER NOT NULL,
    leader_id  TEXT
);

-- 员工维：114 人（前端 56 / 后端 58），姓名已替换为工号
CREATE TABLE dim_employee (
    employee_id   TEXT PRIMARY KEY,
    employee_name TEXT,                 -- 与工号一致的脱敏名
    post          TEXT NOT NULL,        -- 销售专员 / 主管 / 经理 / 总监
    side          TEXT NOT NULL,        -- 前端 / 后端
    group_id      TEXT,                 -- 经理 / 总监为管理层，不隶属小组（NULL）
    group_name    TEXT NOT NULL,        -- 业务小组名 / 管理层
    hire_date     TEXT,
    is_active     INTEGER NOT NULL DEFAULT 1
);

-- 渠道维：19 个投放渠道 + 1 个内部转单通道 CH00
CREATE TABLE dim_channel (
    channel_id   TEXT PRIMARY KEY,
    channel_name TEXT NOT NULL,         -- 平台-编号，合作方名称已剔除
    platform     TEXT NOT NULL,
    channel_type TEXT NOT NULL,         -- 付费投放 / 自然流量
    is_paid      INTEGER NOT NULL       -- 1=付费
);

-- 商品维：8 个品类，仅保留代号
CREATE TABLE dim_product (
    product_id   TEXT PRIMARY KEY,
    product_name TEXT NOT NULL,
    category     TEXT NOT NULL,
    list_price   REAL
);

-- 提成规则维：阶梯提成政策，用区间 JOIN 匹配，不写死在 SQL 里
CREATE TABLE dim_commission_rule (
    rule_id    TEXT PRIMARY KEY,
    side       TEXT NOT NULL,           -- 前端 / 后端 / 全盘
    role_level TEXT NOT NULL,           -- 销售专员 / 主管 / 经理 / 总监 / 首席总监
    base_type  TEXT NOT NULL,           -- 个人业绩 / 团队业绩 / 部门业绩
    tier_min   REAL NOT NULL,           -- 下界（开区间）
    tier_max   REAL NOT NULL,           -- 上界（闭区间）
    rate       REAL NOT NULL            -- 提点，0.14 = 14%
);

-- -------------------------------------------------------------
-- 二、事实表
-- -------------------------------------------------------------

-- 线索事实表：20,360 条，粒度为「一条线索」
CREATE TABLE fact_leads (
    lead_id        TEXT PRIMARY KEY,
    lead_date      TEXT    NOT NULL,
    date_key       INTEGER NOT NULL,
    channel_id     TEXT    NOT NULL,
    group_id       TEXT    NOT NULL,
    employee_id    TEXT    NOT NULL,
    is_valid       INTEGER NOT NULL,    -- 1=有效下发
    is_fans        INTEGER NOT NULL,    -- 1=成功加粉
    is_vertical    INTEGER NOT NULL,    -- 1=垂直粉
    is_first_order INTEGER NOT NULL,    -- 1=该线索标记为首购
    lead_cost      REAL    NOT NULL     -- 线索分摊投放成本
);

-- 订单事实表：1,277 笔，粒度为「一笔订单」
CREATE TABLE fact_orders (
    order_id     TEXT PRIMARY KEY,
    order_date   TEXT    NOT NULL,
    date_key     INTEGER NOT NULL,
    channel_id   TEXT    NOT NULL,
    group_id     TEXT    NOT NULL,
    employee_id  TEXT    NOT NULL,
    product_id   TEXT    NOT NULL,
    order_type   TEXT    NOT NULL,      -- 首购新单 / 复购
    order_amt    REAL    NOT NULL,      -- 订单金额（业绩口径）
    settled_amt  REAL    NOT NULL,      -- 已签收金额（回款口径）
    order_status TEXT    NOT NULL,      -- 已签收 / 待收货 / 退货
    is_signed    INTEGER NOT NULL,
    refund_amt   REAL    NOT NULL       -- 退款金额
);

-- -------------------------------------------------------------
-- 三、索引（覆盖事实表高频过滤 / 关联列）
-- -------------------------------------------------------------
CREATE INDEX idx_orders_date    ON fact_orders (date_key);
CREATE INDEX idx_orders_group   ON fact_orders (group_id);
CREATE INDEX idx_orders_emp     ON fact_orders (employee_id);
CREATE INDEX idx_orders_channel ON fact_orders (channel_id);
CREATE INDEX idx_orders_product ON fact_orders (product_id);
CREATE INDEX idx_orders_type    ON fact_orders (order_type);

CREATE INDEX idx_leads_date     ON fact_leads (date_key);
CREATE INDEX idx_leads_group    ON fact_leads (group_id);
CREATE INDEX idx_leads_emp      ON fact_leads (employee_id);
CREATE INDEX idx_leads_channel  ON fact_leads (channel_id);

-- -------------------------------------------------------------
-- 四、视图
-- -------------------------------------------------------------

-- 4.1 员工业绩视图：把「个人业绩 / 团队业绩 / 部门业绩」一次算清
--     核算业绩 = max(订单金额 - 退款金额, 0)
CREATE VIEW v_employee_performance AS
WITH emp AS (
    SELECT
        e.employee_id,
        e.post,
        e.side,
        e.group_id,
        e.group_name,
        COALESCE(SUM(o.order_amt), 0)  AS gross_perf,
        COALESCE(SUM(o.refund_amt), 0) AS refund_amt
    FROM dim_employee e
    LEFT JOIN fact_orders o ON o.employee_id = e.employee_id
    GROUP BY e.employee_id, e.post, e.side, e.group_id, e.group_name
),
net AS (
    SELECT *, MAX(gross_perf - refund_amt, 0) AS net_perf
    FROM emp
)
SELECT
    n.employee_id,
    n.post,
    n.side,
    n.group_id,
    n.group_name,
    ROUND(n.gross_perf, 2)  AS gross_perf,
    ROUND(n.refund_amt, 2)  AS refund_amt,
    ROUND(n.net_perf, 2)    AS net_perf,
    ROUND(COALESCE((SELECT SUM(x.net_perf) FROM net x WHERE x.group_id = n.group_id), 0), 2) AS team_net_perf,
    ROUND(COALESCE((SELECT SUM(x.net_perf) FROM net x WHERE x.side     = n.side),     0), 2) AS dept_net_perf
FROM net n;

-- 4.2 提成明细视图：所有岗位都通过 dim_commission_rule 区间匹配命中规则
--     区间约定：tier_min < 业绩 <= tier_max，下界开、上界闭，保证只命中一档
--     - 销售专员：个人核算业绩 × 个人阶梯提点
--     - 主管    ：小组核算业绩 × 团队提点（前端 2%，后端 5%）
--     - 经理    ：部门核算业绩 × 部门提点（0.8%）
--     - 总监    ：部门核算业绩 × 部门提点（0.5%，规则 side = 全盘）
CREATE VIEW v_commission_detail AS
SELECT
    p.employee_id,
    p.side,
    p.group_name,
    p.post,
    p.gross_perf,
    p.refund_amt,
    p.net_perf,
    p.team_net_perf,
    p.dept_net_perf,
    CASE WHEN p.post = '销售专员' THEN r_p.rate END AS hit_rate,
    CASE
        WHEN p.post = '销售专员' THEN ROUND(p.net_perf * COALESCE(r_p.rate, 0), 2)
        ELSE 0
    END AS personal_commission,
    CASE
        WHEN p.post = '主管' THEN ROUND(p.team_net_perf * COALESCE(r_t.rate, 0), 2)
        ELSE 0
    END AS team_commission,
    CASE
        WHEN p.post = '经理'     THEN ROUND(p.dept_net_perf * COALESCE(r_m.rate, 0), 2)
        WHEN p.post IN ('总监', '首席总监') THEN ROUND(p.dept_net_perf * COALESCE(r_d.rate, 0), 2)
        ELSE 0
    END AS dept_commission,
    CASE
        WHEN p.post = '销售专员' THEN ROUND(p.net_perf * COALESCE(r_p.rate, 0), 2)
        WHEN p.post = '主管'     THEN ROUND(p.team_net_perf * COALESCE(r_t.rate, 0), 2)
        WHEN p.post = '经理'     THEN ROUND(p.dept_net_perf * COALESCE(r_m.rate, 0), 2)
        WHEN p.post IN ('总监', '首席总监') THEN ROUND(p.dept_net_perf * COALESCE(r_d.rate, 0), 2)
        ELSE 0
    END AS total_commission
FROM v_employee_performance p
LEFT JOIN dim_commission_rule r_p
       ON r_p.role_level = '销售专员'
      AND r_p.side = p.side
      AND p.net_perf > r_p.tier_min
      AND p.net_perf <= r_p.tier_max
LEFT JOIN dim_commission_rule r_t
       ON r_t.role_level = '主管'
      AND r_t.side = p.side
      AND p.team_net_perf > r_t.tier_min
      AND p.team_net_perf <= r_t.tier_max
LEFT JOIN dim_commission_rule r_m
       ON r_m.role_level = '经理'
      AND r_m.side = p.side
      AND p.dept_net_perf > r_m.tier_min
      AND p.dept_net_perf <= r_m.tier_max
LEFT JOIN dim_commission_rule r_d
       ON r_d.role_level = p.post
      AND r_d.side IN ('全盘', p.side)
      AND p.dept_net_perf > r_d.tier_min
      AND p.dept_net_perf <= r_d.tier_max;

-- 4.3 每日汇总视图：订单侧 + 线索侧合并到日粒度
--     leads / fans / front_cost 为前端获客口径（排除 CH00 内部转单）
--     total_cost 为全口径投放成本（含后端转单分摊），用于计算公司级 ROI
CREATE VIEW v_daily_summary AS
WITH o AS (
    SELECT
        date_key,
        COUNT(*)                                   AS orders,
        SUM(order_amt)                             AS gmv,
        SUM(settled_amt)                           AS settled,
        SUM(refund_amt)                            AS refund,
        SUM(CASE WHEN order_type = '复购' THEN 1 ELSE 0 END) AS rep_orders,
        SUM(CASE WHEN order_type = '复购' THEN order_amt ELSE 0 END) AS rep_gmv
    FROM fact_orders
    GROUP BY date_key
),
l AS (
    SELECT
        date_key,
        COUNT(*)                                                         AS all_leads,
        SUM(is_fans)                                                     AS fans,
        SUM(lead_cost)                                                   AS total_cost,
        SUM(CASE WHEN channel_id <> 'CH00' THEN 1 ELSE 0 END)            AS front_leads,
        SUM(CASE WHEN channel_id <> 'CH00' THEN lead_cost ELSE 0 END)    AS front_cost
    FROM fact_leads
    GROUP BY date_key
)
SELECT
    d.date_key,
    d.full_date,
    COALESCE(o.orders, 0)     AS orders,
    ROUND(COALESCE(o.gmv, 0), 2)      AS gmv,
    ROUND(COALESCE(o.settled, 0), 2)  AS settled,
    ROUND(COALESCE(o.refund, 0), 2)   AS refund,
    COALESCE(o.rep_orders, 0) AS rep_orders,
    ROUND(COALESCE(o.rep_gmv, 0), 2)  AS rep_gmv,
    COALESCE(l.front_leads, 0) AS leads,
    COALESCE(l.all_leads, 0)   AS all_leads,
    COALESCE(l.fans, 0)        AS fans,
    ROUND(COALESCE(l.front_cost, 0), 2) AS front_cost,
    ROUND(COALESCE(l.total_cost, 0), 2) AS total_cost
FROM dim_date d
LEFT JOIN o ON o.date_key = d.date_key
LEFT JOIN l ON l.date_key = d.date_key
ORDER BY d.date_key;
