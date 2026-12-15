-- =============================================================
-- 08_trend.sql · 日趋势、前后半程对比与波动度量
-- 口径：
--   · 每日 GMV / 订单 / 退款来自订单表
--   · 每日 ROI = 当日 GMV / 当日全口径投放成本（含后端转单分摊）
--   · 后半程 = 3 月 8 日 ~ 14 日；前半程 = 3 月 1 日 ~ 7 日
-- =============================================================

-- -------------------------------------------------------------
-- 8.1 每日经营明细 + 累计值
-- -------------------------------------------------------------
SELECT
    full_date                                                       AS 日期,
    orders                                                          AS 订单数,
    ROUND(gmv, 2)                                                   AS 成交金额,
    ROUND(gmv / orders, 0)                                          AS 客单价,
    rep_orders                                                      AS 复购单数,
    ROUND(1.0 * rep_orders / orders, 4)                             AS 复购单占比,
    ROUND(refund, 2)                                                AS 退款金额,
    leads                                                           AS 前端有效下发,
    fans                                                            AS 加粉数,
    ROUND(total_cost, 2)                                            AS 投放成本,
    ROUND(1.0 * gmv / NULLIF(total_cost, 0), 2)                     AS 当日ROI,
    ROUND(SUM(gmv) OVER (ORDER BY date_key ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW), 2) AS 累计成交金额
FROM v_daily_summary
ORDER BY date_key;

-- -------------------------------------------------------------
-- 8.2 前半程 vs 后半程
-- -------------------------------------------------------------
WITH d AS (
    SELECT
        *,
        CASE WHEN date_key <= 20260307 THEN '前半程(3.1-3.7)' ELSE '后半程(3.8-3.14)' END AS half
    FROM v_daily_summary
)
SELECT
    half                                                            AS 阶段,
    COUNT(*)                                                        AS 天数,
    SUM(orders)                                                     AS 订单数,
    ROUND(SUM(gmv), 2)                                              AS 成交金额,
    ROUND(SUM(gmv) / SUM(orders), 0)                                AS 客单价,
    SUM(leads)                                                      AS 前端有效下发,
    SUM(fans)                                                       AS 加粉数,
    ROUND(1.0 * SUM(fans) / SUM(leads), 4)                          AS 加粉率,
    ROUND(SUM(total_cost), 2)                                       AS 投放成本,
    ROUND(SUM(gmv) / SUM(total_cost), 2)                            AS 阶段ROI
FROM d
GROUP BY half
ORDER BY half;

-- -------------------------------------------------------------
-- 8.3 后半程环比变化率
-- -------------------------------------------------------------
WITH d AS (
    SELECT
        CASE WHEN date_key <= 20260307 THEN 'first' ELSE 'second' END AS half,
        SUM(gmv) AS gmv,
        SUM(orders) AS orders,
        SUM(total_cost) AS cost,
        SUM(rep_orders) AS rep_orders
    FROM v_daily_summary
    GROUP BY half
),
p AS (
    SELECT
        MAX(CASE WHEN half = 'first'  THEN gmv        END) AS gmv1,
        MAX(CASE WHEN half = 'second' THEN gmv        END) AS gmv2,
        MAX(CASE WHEN half = 'first'  THEN orders     END) AS ord1,
        MAX(CASE WHEN half = 'second' THEN orders     END) AS ord2,
        MAX(CASE WHEN half = 'first'  THEN cost       END) AS cost1,
        MAX(CASE WHEN half = 'second' THEN cost       END) AS cost2,
        MAX(CASE WHEN half = 'first'  THEN rep_orders END) AS rep1,
        MAX(CASE WHEN half = 'second' THEN rep_orders END) AS rep2
    FROM d
)
SELECT
    ROUND((gmv2 - gmv1) / gmv1, 4)       AS 成交金额环比,
    ROUND((ord2 - ord1) * 1.0 / ord1, 4) AS 订单数环比,
    ROUND((cost2 - cost1) / cost1, 4)    AS 投放成本环比,
    ROUND((rep2 - rep1) * 1.0 / rep1, 4) AS 复购单数环比,
    ROUND(gmv1 / cost1, 2)               AS 前半程ROI,
    ROUND(gmv2 / cost2, 2)               AS 后半程ROI
FROM p;

-- -------------------------------------------------------------
-- 8.4 日波动度量（均值 / 极值 / 变异系数）
--     方差 = E[x²] - (E[x])²
-- -------------------------------------------------------------
WITH s AS (
    SELECT
        gmv,
        AVG(gmv) OVER () AS avg_gmv,
        AVG(gmv * gmv) OVER () AS avg_sq
    FROM v_daily_summary
)
SELECT
    ROUND(AVG(gmv), 0)                                              AS 日均成交,
    ROUND(MIN(gmv), 0)                                              AS 单日最低,
    ROUND(MAX(gmv), 0)                                              AS 单日最高,
    ROUND(MAX(gmv) / MIN(gmv), 2)                                   AS 极值比,
    ROUND(SQRT(MAX(avg_sq) - MAX(avg_gmv) * MAX(avg_gmv)), 0)       AS 日标准差,
    ROUND(1.0 * SQRT(MAX(avg_sq) - MAX(avg_gmv) * MAX(avg_gmv)) / MAX(avg_gmv), 4) AS 变异系数
FROM s;
