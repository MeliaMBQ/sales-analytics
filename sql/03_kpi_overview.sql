-- =============================================================
-- 03_kpi_overview.sql · 核心经营 KPI 与前后端对比
-- 口径约定：
--   · 成交金额（GMV）= SUM(order_amt)，订单粒度
--   · 投放成本 = SUM(lead_cost)（fact_leads 已按线索分摊）
--   · 综合 ROI = 成交金额 / 投放成本（总产出 ÷ 总成本）
--   · 前端有效下发不含 CH00（后端内部转单）
-- =============================================================

-- -------------------------------------------------------------
-- 3.1 全局核心指标（单行）
-- -------------------------------------------------------------
WITH o AS (
    SELECT
        COUNT(*)            AS orders,
        SUM(order_amt)      AS gmv,
        SUM(settled_amt)    AS settled,
        SUM(refund_amt)     AS refund,
        SUM(CASE WHEN order_type = '首购新单' THEN 1 ELSE 0 END) AS first_orders,
        SUM(CASE WHEN order_type = '复购'     THEN 1 ELSE 0 END) AS rep_orders
    FROM fact_orders
),
l AS (
    SELECT
        COUNT(*)                                                      AS all_leads,
        SUM(CASE WHEN channel_id <> 'CH00' THEN 1 ELSE 0 END)         AS front_leads,
        SUM(is_fans)                                                  AS fans,
        SUM(lead_cost)                                                AS total_cost,
        SUM(CASE WHEN channel_id <> 'CH00' THEN lead_cost ELSE 0 END) AS front_cost
    FROM fact_leads
),
e AS (
    SELECT
        COUNT(*) AS heads,
        SUM(CASE WHEN employee_id IN (SELECT DISTINCT employee_id FROM fact_orders)
                 THEN 1 ELSE 0 END) AS productive
    FROM dim_employee
)
SELECT
    o.orders                                                        AS 订单数,
    ROUND(o.gmv, 2)                                                 AS 成交金额,
    ROUND(o.gmv / o.orders, 0)                                      AS 客单价,
    o.first_orders                                                  AS 首购单数,
    o.rep_orders                                                    AS 复购单数,
    l.all_leads                                                     AS 线索总量,
    l.front_leads                                                   AS 前端有效下发,
    l.fans                                                          AS 加粉数,
    ROUND(1.0 * l.fans / l.front_leads, 4)                          AS 加粉率,
    ROUND(1.0 * (SELECT COUNT(*)
                   FROM fact_orders o2 JOIN dim_group g2 ON o2.group_id = g2.group_id
                  WHERE g2.side = '前端' AND o2.order_type = '首购新单') / l.fans, 4) AS 前端首购转化率,
    ROUND(l.total_cost, 2)                                          AS 投放成本,
    ROUND(l.front_cost, 2)                                          AS 前端获客成本,
    ROUND(1.0 * o.gmv / l.total_cost, 2)                            AS 综合ROI,
    ROUND(o.gmv - l.total_cost, 2)                                  AS 净贡献,
    ROUND(o.refund, 2)                                              AS 退款金额,
    ROUND(1.0 * o.refund / o.gmv, 4)                                AS 退款率,
    ROUND(1.0 * o.settled / o.gmv, 4)                               AS 签收率,
    e.heads                                                         AS 员工数,
    e.productive                                                    AS 有产出人数,
    ROUND(1.0 * o.gmv / e.heads, 0)                                 AS 人均产出
FROM o CROSS JOIN l CROSS JOIN e;

-- -------------------------------------------------------------
-- 3.2 前后端双引擎对比
-- -------------------------------------------------------------
WITH heads AS (
    SELECT
        side,
        COUNT(*) AS heads,
        SUM(CASE WHEN employee_id IN (SELECT DISTINCT employee_id FROM fact_orders)
                 THEN 1 ELSE 0 END) AS productive
    FROM dim_employee
    GROUP BY side
),
o AS (
    SELECT
        g.side,
        COUNT(*)                                                           AS orders,
        SUM(o.order_amt)                                                   AS gmv,
        SUM(o.settled_amt)                                                 AS settled,
        SUM(o.refund_amt)                                                  AS refund,
        SUM(CASE WHEN o.order_type = '首购新单' THEN 1 ELSE 0 END)         AS first_orders,
        SUM(CASE WHEN o.order_type = '复购'     THEN 1 ELSE 0 END)         AS rep_orders,
        SUM(CASE WHEN o.order_type = '首购新单' THEN o.order_amt ELSE 0 END) AS first_gmv,
        SUM(CASE WHEN o.order_type = '复购'     THEN o.order_amt ELSE 0 END) AS rep_gmv
    FROM fact_orders o
    JOIN dim_group g ON o.group_id = g.group_id
    GROUP BY g.side
),
l AS (
    SELECT
        g.side,
        COUNT(*)          AS leads,
        SUM(l.is_fans)    AS fans,
        SUM(l.lead_cost)  AS cost
    FROM fact_leads l
    JOIN dim_group g ON l.group_id = g.group_id
    GROUP BY g.side
),
tot AS (
    SELECT SUM(gmv) AS total_gmv, SUM(orders) AS total_orders FROM o
)
SELECT
    h.side                                                      AS 业务线,
    h.heads                                                     AS 人数,
    h.productive                                                AS 有产出人数,
    l.leads                                                     AS 线索数,
    l.fans                                                      AS 加粉数,
    ROUND(1.0 * l.fans / NULLIF(l.leads, 0), 4)                 AS 加粉率,
    ROUND(l.cost, 2)                                            AS 投放成本,
    o.orders                                                    AS 成交单数,
    o.first_orders                                              AS 首购单数,
    o.rep_orders                                                AS 复购单数,
    ROUND(o.gmv, 2)                                             AS 成交金额,
    ROUND(o.gmv / o.orders, 0)                                  AS 客单价,
    ROUND(o.first_gmv / NULLIF(o.first_orders, 0), 0)           AS 首购客单价,
    ROUND(o.rep_gmv / NULLIF(o.rep_orders, 0), 0)               AS 复购客单价,
    ROUND(1.0 * o.gmv / t.total_gmv, 4)                         AS 金额占比,
    ROUND(1.0 * o.orders / t.total_orders, 4)                   AS 单量占比,
    ROUND(1.0 * o.gmv / NULLIF(l.cost, 0), 2)                   AS ROI,
    ROUND(1.0 * o.gmv / h.heads, 0)                             AS 人均产出,
    ROUND(1.0 * o.refund / o.gmv, 4)                            AS 退款率
FROM o
JOIN l     ON l.side = o.side
JOIN heads h ON h.side = o.side
CROSS JOIN tot t
ORDER BY o.gmv DESC;

-- -------------------------------------------------------------
-- 3.3 订单结构：首购 vs 复购、订单状态
-- -------------------------------------------------------------
SELECT
    '订单类型' AS 维度,
    order_type AS 分组,
    COUNT(*)   AS 订单数,
    ROUND(SUM(order_amt), 2) AS 成交金额,
    ROUND(AVG(order_amt), 0) AS 客单价,
    ROUND(1.0 * COUNT(*) / (SELECT COUNT(*) FROM fact_orders), 4) AS 单量占比,
    ROUND(1.0 * SUM(order_amt) / (SELECT SUM(order_amt) FROM fact_orders), 4) AS 金额占比
FROM fact_orders
GROUP BY order_type
UNION ALL
SELECT
    '订单状态',
    order_status,
    COUNT(*),
    ROUND(SUM(order_amt), 2),
    ROUND(AVG(order_amt), 0),
    ROUND(1.0 * COUNT(*) / (SELECT COUNT(*) FROM fact_orders), 4),
    ROUND(1.0 * SUM(order_amt) / (SELECT SUM(order_amt) FROM fact_orders), 4)
FROM fact_orders
GROUP BY order_status
ORDER BY 1, 3 DESC;
