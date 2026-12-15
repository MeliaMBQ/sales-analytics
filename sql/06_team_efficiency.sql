-- =============================================================
-- 06_team_efficiency.sql · 组织效能与个人产出集中度
-- 口径：
--   · 人均产出 = 小组成交金额 / 小组编制人数（dim_group.headcount）
--   · 集中度按「有产出员工」排序，分母为其成交金额合计
-- =============================================================

-- -------------------------------------------------------------
-- 6.1 小组综合排名（前端 4 组 / 后端 5 组）
-- -------------------------------------------------------------
WITH o AS (
    SELECT
        group_id,
        COUNT(*) AS orders,
        SUM(order_amt) AS gmv,
        SUM(CASE WHEN order_type = '首购新单' THEN 1 ELSE 0 END) AS first_orders,
        SUM(CASE WHEN order_type = '复购' THEN 1 ELSE 0 END) AS rep_orders
    FROM fact_orders
    GROUP BY group_id
),
l AS (
    SELECT
        group_id,
        COUNT(*) AS leads,
        SUM(is_fans) AS fans,
        SUM(lead_cost) AS cost
    FROM fact_leads
    GROUP BY group_id
)
SELECT
    g.group_name                                                    AS 小组,
    g.side                                                          AS 业务线,
    g.headcount                                                     AS 编制人数,
    COALESCE(l.leads, 0)                                            AS 线索数,
    COALESCE(l.fans, 0)                                             AS 加粉数,
    ROUND(COALESCE(l.cost, 0), 2)                                   AS 投放成本,
    COALESCE(o.orders, 0)                                           AS 成交单数,
    COALESCE(o.first_orders, 0)                                     AS 首购单数,
    COALESCE(o.rep_orders, 0)                                       AS 复购单数,
    ROUND(COALESCE(o.gmv, 0), 2)                                    AS 成交金额,
    ROUND(1.0 * COALESCE(o.gmv, 0) / g.headcount, 0)                AS 人均产出,
    ROUND(1.0 * COALESCE(o.gmv, 0) / NULLIF(o.orders, 0), 0)        AS 客单价,
    ROUND(1.0 * COALESCE(o.gmv, 0) / NULLIF(l.cost, 0), 2)          AS ROI,
    RANK() OVER (PARTITION BY g.side ORDER BY COALESCE(o.gmv, 0) DESC) AS 组内排名
FROM dim_group g
LEFT JOIN o ON o.group_id = g.group_id
LEFT JOIN l ON l.group_id = g.group_id
ORDER BY g.side DESC, 成交金额 DESC;

-- -------------------------------------------------------------
-- 6.2 个人产出集中度（前 10% / 20% / 50% 的人贡献多少）
-- -------------------------------------------------------------
WITH e AS (
    SELECT employee_id, SUM(order_amt) AS amt
    FROM fact_orders
    GROUP BY employee_id
),
ranked AS (
    SELECT
        amt,
        ROW_NUMBER() OVER (ORDER BY amt DESC) AS rn,
        COUNT(*) OVER () AS n,
        SUM(amt) OVER () AS total
    FROM e
),
meta AS (
    SELECT COUNT(*) AS n, SUM(amt) AS total FROM e
)
SELECT
    '前10%' AS 分位,
    CAST(ROUND(m.n * 0.10 + 0.4999) AS INTEGER) AS 人数,
    ROUND((SELECT SUM(amt) FROM ranked WHERE rn <= CAST(ROUND(m.n * 0.10 + 0.4999) AS INTEGER)), 2) AS 贡献金额,
    ROUND((SELECT SUM(amt) FROM ranked WHERE rn <= CAST(ROUND(m.n * 0.10 + 0.4999) AS INTEGER)) / m.total, 4) AS 贡献占比
FROM meta m
UNION ALL
SELECT
    '前20%',
    CAST(ROUND(m.n * 0.20 + 0.4999) AS INTEGER),
    ROUND((SELECT SUM(amt) FROM ranked WHERE rn <= CAST(ROUND(m.n * 0.20 + 0.4999) AS INTEGER)), 2),
    ROUND((SELECT SUM(amt) FROM ranked WHERE rn <= CAST(ROUND(m.n * 0.20 + 0.4999) AS INTEGER)) / m.total, 4)
FROM meta m
UNION ALL
SELECT
    '前50%',
    CAST(ROUND(m.n * 0.50 + 0.4999) AS INTEGER),
    ROUND((SELECT SUM(amt) FROM ranked WHERE rn <= CAST(ROUND(m.n * 0.50 + 0.4999) AS INTEGER)), 2),
    ROUND((SELECT SUM(amt) FROM ranked WHERE rn <= CAST(ROUND(m.n * 0.50 + 0.4999) AS INTEGER)) / m.total, 4)
FROM meta m;

-- -------------------------------------------------------------
-- 6.3 个人产出 TOP 10
-- -------------------------------------------------------------
WITH e AS (
    SELECT
        o.employee_id,
        e.group_name,
        e.side,
        e.post,
        COUNT(*) AS orders,
        SUM(o.order_amt) AS amt
    FROM fact_orders o
    JOIN dim_employee e ON e.employee_id = o.employee_id
    GROUP BY o.employee_id, e.group_name, e.side, e.post
)
SELECT
    ROW_NUMBER() OVER (ORDER BY amt DESC) AS 排名,
    employee_id                           AS 工号,
    side                                  AS 业务线,
    group_name                            AS 小组,
    post                                  AS 岗位,
    orders                                AS 成交单数,
    ROUND(amt, 2)                         AS 成交金额,
    ROUND(amt / orders, 0)                AS 客单价,
    ROUND(1.0 * amt / (SELECT SUM(order_amt) FROM fact_orders), 4) AS 占大盘比
FROM e
ORDER BY amt DESC
LIMIT 10;

-- -------------------------------------------------------------
-- 6.4 组织产能差距：组内最高 / 最低人均产出倍数
-- -------------------------------------------------------------
WITH g AS (
    SELECT
        g.group_id,
        g.group_name,
        g.side,
        g.headcount,
        COALESCE(SUM(o.order_amt), 0) AS gmv,
        1.0 * COALESCE(SUM(o.order_amt), 0) / g.headcount AS per_capita
    FROM dim_group g
    LEFT JOIN fact_orders o ON o.group_id = g.group_id
    GROUP BY g.group_id, g.group_name, g.side, g.headcount
)
SELECT
    side                                            AS 业务线,
    COUNT(*)                                        AS 小组数,
    ROUND(MAX(per_capita), 0)                       AS 最高人均产出,
    ROUND(MIN(CASE WHEN per_capita > 0 THEN per_capita END), 0) AS 最低正产出,
    ROUND(MAX(per_capita) / NULLIF(MIN(CASE WHEN per_capita > 0 THEN per_capita END), 0), 1) AS 极差倍数,
    SUM(CASE WHEN gmv = 0 THEN 1 ELSE 0 END)        AS 零产出小组数
FROM g
GROUP BY side;
