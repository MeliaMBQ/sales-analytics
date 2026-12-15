-- =============================================================
-- 04_funnel.sql · 前端获客转化漏斗
-- 目的：把「有效下发 → 加粉 → 首购」拆开，定位损耗发生在哪一环
-- 注意：
--   1) 漏斗只看前端获客链路，线索不含 CH00（后端内部转单）
--   2) 首购单数采用订单表口径（639 单）；线索表 is_first_order 标记为 641，
--      差 2 条见 docs/数据质量报告.md
-- =============================================================

-- -------------------------------------------------------------
-- 4.1 整体漏斗（三层，严格递减）
-- -------------------------------------------------------------
WITH s AS (
    SELECT
        (SELECT COUNT(*) FROM fact_leads WHERE channel_id <> 'CH00') AS leads,
        (SELECT SUM(is_fans) FROM fact_leads WHERE channel_id <> 'CH00') AS fans,
        (SELECT COUNT(*)
           FROM fact_orders o JOIN dim_group g ON o.group_id = g.group_id
          WHERE g.side = '前端' AND o.order_type = '首购新单') AS first_orders,
        (SELECT COUNT(*)
           FROM fact_orders o JOIN dim_group g ON o.group_id = g.group_id
          WHERE g.side = '前端') AS all_orders,
        (SELECT SUM(order_amt)
           FROM fact_orders o JOIN dim_group g ON o.group_id = g.group_id
          WHERE g.side = '前端' AND o.order_type = '首购新单') AS first_gmv
)
SELECT 1 AS 顺序, '有效下发' AS 环节, leads AS 数量, NULL AS 环节转化率, NULL AS 相对首环转化率 FROM s
UNION ALL
SELECT 2, '成功加粉', fans,
       ROUND(1.0 * fans / NULLIF(leads, 0), 4),
       ROUND(1.0 * fans / NULLIF(leads, 0), 4) FROM s
UNION ALL
SELECT 3, '首购成交', first_orders,
       ROUND(1.0 * first_orders / NULLIF(fans, 0), 4),
       ROUND(1.0 * first_orders / NULLIF(leads, 0), 4) FROM s;

-- -------------------------------------------------------------
-- 4.2 垂直粉 vs 普通粉：首购转化率对比（线索表 is_first_order 标记）
-- -------------------------------------------------------------
SELECT
    CASE WHEN is_vertical = 1 THEN '垂直粉' ELSE '普通粉' END AS 粉丝类型,
    COUNT(*)                        AS 线索数,
    SUM(is_fans)                    AS 加粉数,
    ROUND(1.0 * SUM(is_fans) / COUNT(*), 4) AS 加粉率,
    SUM(is_first_order)             AS 首购标记数,
    ROUND(1.0 * SUM(is_first_order) / SUM(is_fans), 4) AS 首购转化率
FROM fact_leads
WHERE channel_id <> 'CH00'
GROUP BY is_vertical
ORDER BY is_vertical;

-- -------------------------------------------------------------
-- 4.3 敏感性测算：首购转化率每提升 1pp、提升到 10% 的增量
--     假设：加粉数不变，首购客单价取当前前端首购均值
-- -------------------------------------------------------------
WITH base AS (
    SELECT
        SUM(is_fans) AS fans,
        (SELECT COUNT(*)
           FROM fact_orders o JOIN dim_group g ON o.group_id = g.group_id
          WHERE g.side = '前端' AND o.order_type = '首购新单') AS first_orders,
        (SELECT SUM(order_amt)
           FROM fact_orders o JOIN dim_group g ON o.group_id = g.group_id
          WHERE g.side = '前端' AND o.order_type = '首购新单') AS first_gmv
    FROM fact_leads
    WHERE channel_id <> 'CH00'
)
SELECT
    fans                                                        AS 加粉数,
    first_orders                                                AS 当前首购单数,
    ROUND(1.0 * first_orders / fans, 4)                         AS 当前首购转化率,
    ROUND(first_gmv / first_orders, 2)                          AS 首购客单价,
    ROUND(fans * 0.01, 1)                                       AS 每提升1pp新增单数,
    ROUND(fans * 0.01 * first_gmv / first_orders, 0)            AS 每提升1pp新增金额,
    ROUND(fans * (0.10 - 1.0 * first_orders / fans), 1)         AS 提升到10pct新增单数,
    ROUND(fans * (0.10 - 1.0 * first_orders / fans) * first_gmv / first_orders, 0) AS 提升到10pct新增金额
FROM base;

-- -------------------------------------------------------------
-- 4.4 前端各小组漏斗（定位问题组）
-- -------------------------------------------------------------
WITH l AS (
    SELECT
        group_id,
        COUNT(*)       AS leads,
        SUM(is_fans)   AS fans
    FROM fact_leads
    WHERE channel_id <> 'CH00'
    GROUP BY group_id
),
o AS (
    SELECT
        o.group_id,
        COUNT(*) AS orders,
        SUM(CASE WHEN o.order_type = '首购新单' THEN 1 ELSE 0 END) AS first_orders,
        SUM(CASE WHEN o.order_type = '首购新单' THEN o.order_amt ELSE 0 END) AS first_gmv
    FROM fact_orders o
    JOIN dim_group g ON o.group_id = g.group_id
    WHERE g.side = '前端'
    GROUP BY o.group_id
)
SELECT
    g.group_name                                                    AS 小组,
    g.headcount                                                     AS 人数,
    l.leads                                                         AS 有效下发,
    l.fans                                                          AS 加粉数,
    ROUND(1.0 * l.fans / NULLIF(l.leads, 0), 4)                     AS 加粉率,
    COALESCE(o.first_orders, 0)                                     AS 首购单数,
    ROUND(1.0 * COALESCE(o.first_orders, 0) / NULLIF(l.fans, 0), 4) AS 首购转化率,
    COALESCE(o.orders, 0)                                           AS 全部成交单数,
    ROUND(COALESCE(o.first_gmv, 0), 2)                              AS 首购金额
FROM dim_group g
JOIN l ON l.group_id = g.group_id
LEFT JOIN o ON o.group_id = g.group_id
WHERE g.side = '前端'
ORDER BY 首购转化率 DESC;
