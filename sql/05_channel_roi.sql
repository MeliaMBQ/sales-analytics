-- =============================================================
-- 05_channel_roi.sql · 渠道投入产出诊断（核心分析）
-- 目标：用「成本 × ROI」二维矩阵找出吃掉预算却不产出的渠道
-- 口径：
--   · 仅统计 19 个外部渠道（排除 CH00 内部转单）
--   · 成本 = 渠道线索 lead_cost 合计；产出 = 该渠道订单金额合计
--   · 预算分界线 = 付费渠道成本中位数；ROI 分界线 = 付费渠道整体 ROI
-- =============================================================

-- -------------------------------------------------------------
-- 5.1 渠道级明细 + 四象限打标
-- -------------------------------------------------------------
WITH ch_base AS (
    SELECT
        c.channel_id,
        c.channel_name,
        c.platform,
        c.channel_type,
        COALESCE(l.leads, 0) AS leads,
        COALESCE(l.fans, 0)  AS fans,
        COALESCE(l.cost, 0)  AS cost,
        COALESCE(o.orders, 0) AS orders,
        COALESCE(o.first_orders, 0) AS first_orders,
        COALESCE(o.amt, 0)   AS amt
    FROM dim_channel c
    LEFT JOIN (
        SELECT channel_id, COUNT(*) AS leads, SUM(is_fans) AS fans, SUM(lead_cost) AS cost
        FROM fact_leads
        WHERE channel_id <> 'CH00'
        GROUP BY channel_id
    ) l ON l.channel_id = c.channel_id
    LEFT JOIN (
        SELECT
            channel_id,
            COUNT(*) AS orders,
            SUM(CASE WHEN order_type = '首购新单' THEN 1 ELSE 0 END) AS first_orders,
            SUM(order_amt) AS amt
        FROM fact_orders
        GROUP BY channel_id
    ) o ON o.channel_id = c.channel_id
    WHERE c.channel_id <> 'CH00'
),
bench AS (
    SELECT
        (SELECT AVG(cost) FROM (
            SELECT cost FROM ch_base WHERE cost > 0 ORDER BY cost
            LIMIT 2 - (SELECT COUNT(*) FROM ch_base WHERE cost > 0) % 2
            OFFSET (SELECT (COUNT(*) - 1) / 2 FROM ch_base WHERE cost > 0)
        )) AS median_cost,
        (SELECT 1.0 * SUM(amt) / NULLIF(SUM(cost), 0) FROM ch_base) AS overall_roi
),
tagged AS (
    SELECT
        b.*,
        1.0 * b.amt / NULLIF(b.cost, 0) AS roi,
        bn.median_cost,
        bn.overall_roi,
        CASE
            WHEN b.cost = 0 THEN '零成本'
            WHEN 1.0 * b.amt / b.cost >= bn.overall_roi AND b.cost >= bn.median_cost THEN '核心渠道·保预算'
            WHEN 1.0 * b.amt / b.cost >= bn.overall_roi AND b.cost <  bn.median_cost THEN '高潜渠道·可扩量'
            WHEN 1.0 * b.amt / b.cost <  bn.overall_roi AND b.cost >= bn.median_cost THEN '重点优化·压成本'
            ELSE '观察·达标再加量'
        END AS quadrant
    FROM ch_base b CROSS JOIN bench bn
)
SELECT
    channel_name                                                   AS 渠道,
    platform                                                       AS 平台,
    ROUND(cost, 2)                                                 AS 投入成本,
    leads                                                          AS 线索数,
    fans                                                           AS 加粉数,
    ROUND(1.0 * fans / NULLIF(leads, 0), 4)                        AS 加粉率,
    ROUND(1.0 * cost / NULLIF(fans, 0), 1)                         AS 单粉成本,
    orders                                                         AS 成交单数,
    first_orders                                                   AS 首购单数,
    ROUND(amt, 2)                                                  AS 成交金额,
    ROUND(1.0 * amt / NULLIF(orders, 0), 0)                        AS 客单价,
    ROUND(roi, 2)                                                  AS ROI,
    ROUND(1.0 * cost / NULLIF(SUM(cost) OVER (), 0), 4)            AS 预算占比,
    ROUND(1.0 * amt  / NULLIF(SUM(amt)  OVER (), 0), 4)            AS 产出占比,
    ROUND(1.0 * SUM(cost) OVER (ORDER BY cost DESC
          ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
          / NULLIF(SUM(cost) OVER (), 0), 4)                       AS 累计预算占比,
    RANK() OVER (ORDER BY 1.0 * amt / NULLIF(cost, 0) DESC)        AS ROI排名,
    quadrant                                                       AS 象限
FROM tagged
ORDER BY cost DESC, amt DESC;

-- -------------------------------------------------------------
-- 5.2 四象限汇总：预算错配程度
-- -------------------------------------------------------------
WITH ch_base AS (
    SELECT
        c.channel_id,
        COALESCE(l.cost, 0) AS cost,
        COALESCE(o.amt, 0)  AS amt
    FROM dim_channel c
    LEFT JOIN (SELECT channel_id, SUM(lead_cost) AS cost FROM fact_leads
               WHERE channel_id <> 'CH00' GROUP BY channel_id) l ON l.channel_id = c.channel_id
    LEFT JOIN (SELECT channel_id, SUM(order_amt) AS amt FROM fact_orders
               GROUP BY channel_id) o ON o.channel_id = c.channel_id
    WHERE c.channel_id <> 'CH00'
),
bench AS (
    SELECT
        (SELECT AVG(cost) FROM (
            SELECT cost FROM ch_base WHERE cost > 0 ORDER BY cost
            LIMIT 2 - (SELECT COUNT(*) FROM ch_base WHERE cost > 0) % 2
            OFFSET (SELECT (COUNT(*) - 1) / 2 FROM ch_base WHERE cost > 0)
        )) AS median_cost,
        (SELECT 1.0 * SUM(amt) / NULLIF(SUM(cost), 0) FROM ch_base) AS overall_roi
),
q AS (
    SELECT
        CASE
            WHEN b.cost = 0 THEN '零成本'
            WHEN 1.0 * b.amt / b.cost >= bn.overall_roi AND b.cost >= bn.median_cost THEN '核心渠道·保预算'
            WHEN 1.0 * b.amt / b.cost >= bn.overall_roi AND b.cost <  bn.median_cost THEN '高潜渠道·可扩量'
            WHEN 1.0 * b.amt / b.cost <  bn.overall_roi AND b.cost >= bn.median_cost THEN '重点优化·压成本'
            ELSE '观察·达标再加量'
        END AS quadrant,
        b.cost, b.amt
    FROM ch_base b CROSS JOIN bench bn
)
SELECT
    quadrant                                                        AS 象限,
    COUNT(*)                                                        AS 渠道数,
    ROUND(SUM(cost), 2)                                             AS 占用预算,
    ROUND(SUM(amt), 2)                                              AS 产出金额,
    ROUND(1.0 * SUM(cost) / NULLIF((SELECT SUM(cost) FROM q), 0), 4) AS 预算占比,
    ROUND(1.0 * SUM(amt)  / NULLIF((SELECT SUM(amt)  FROM q), 0), 4) AS 产出占比,
    ROUND(1.0 * SUM(amt) / NULLIF(SUM(cost), 0), 2)                 AS 象限ROI
FROM q
GROUP BY quadrant
ORDER BY 占用预算 DESC;

-- -------------------------------------------------------------
-- 5.3 平台汇总：从平台视角看预算与产出
-- -------------------------------------------------------------
WITH l AS (
    SELECT channel_id, COUNT(*) AS leads, SUM(is_fans) AS fans, SUM(lead_cost) AS cost
    FROM fact_leads WHERE channel_id <> 'CH00' GROUP BY channel_id
),
o AS (
    SELECT channel_id, COUNT(*) AS orders, SUM(order_amt) AS amt
    FROM fact_orders GROUP BY channel_id
),
p AS (
    SELECT
        c.platform,
        COUNT(*) AS channel_cnt,
        SUM(CASE WHEN COALESCE(o.orders, 0) > 0 THEN 1 ELSE 0 END) AS active_cnt,
        SUM(COALESCE(l.cost, 0))   AS cost,
        SUM(COALESCE(l.leads, 0))  AS leads,
        SUM(COALESCE(l.fans, 0))   AS fans,
        SUM(COALESCE(o.orders, 0)) AS orders,
        SUM(COALESCE(o.amt, 0))    AS amt
    FROM dim_channel c
    LEFT JOIN l ON l.channel_id = c.channel_id
    LEFT JOIN o ON o.channel_id = c.channel_id
    WHERE c.channel_id <> 'CH00'
    GROUP BY c.platform
)
SELECT
    platform                                                       AS 平台,
    channel_cnt                                                    AS 渠道数,
    active_cnt                                                     AS 有产出渠道数,
    ROUND(cost, 2)                                                 AS 投入成本,
    leads                                                          AS 线索数,
    fans                                                           AS 加粉数,
    orders                                                         AS 成交单数,
    ROUND(amt, 2)                                                  AS 成交金额,
    ROUND(1.0 * amt / NULLIF(cost, 0), 2)                          AS ROI,
    ROUND(1.0 * amt / NULLIF(orders, 0), 0)                        AS 客单价,
    ROUND(1.0 * cost / NULLIF((SELECT SUM(cost) FROM p), 0), 4)    AS 预算占比,
    ROUND(1.0 * amt  / NULLIF((SELECT SUM(amt)  FROM p), 0), 4)    AS 产出占比
FROM p
ORDER BY amt DESC;

-- -------------------------------------------------------------
-- 5.4 预算再分配压力测试（静态测算）
--     假设：从「重点优化」渠道释放 x% 预算，转投「高潜渠道」，
--           边际产出按两类渠道当前平均 ROI 计，不考虑放量衰减
-- -------------------------------------------------------------
WITH ch_base AS (
    SELECT
        c.channel_id,
        COALESCE(l.cost, 0) AS cost,
        COALESCE(o.amt, 0)  AS amt
    FROM dim_channel c
    LEFT JOIN (SELECT channel_id, SUM(lead_cost) AS cost FROM fact_leads
               WHERE channel_id <> 'CH00' GROUP BY channel_id) l ON l.channel_id = c.channel_id
    LEFT JOIN (SELECT channel_id, SUM(order_amt) AS amt FROM fact_orders
               GROUP BY channel_id) o ON o.channel_id = c.channel_id
    WHERE c.channel_id <> 'CH00'
),
bench AS (
    SELECT
        (SELECT AVG(cost) FROM (
            SELECT cost FROM ch_base WHERE cost > 0 ORDER BY cost
            LIMIT 2 - (SELECT COUNT(*) FROM ch_base WHERE cost > 0) % 2
            OFFSET (SELECT (COUNT(*) - 1) / 2 FROM ch_base WHERE cost > 0)
        )) AS median_cost,
        (SELECT 1.0 * SUM(amt) / NULLIF(SUM(cost), 0) FROM ch_base) AS overall_roi
),
tagged AS (
    SELECT b.*,
           1.0 * b.amt / NULLIF(b.cost, 0) AS roi,
           bn.median_cost, bn.overall_roi
    FROM ch_base b CROSS JOIN bench bn
),
buckets AS (
    SELECT
        SUM(CASE WHEN cost > 0 AND roi < overall_roi THEN cost ELSE 0 END) AS bad_cost,
        SUM(CASE WHEN cost > 0 AND roi < overall_roi THEN amt  ELSE 0 END) AS bad_amt,
        SUM(CASE WHEN cost > 0 AND roi >= overall_roi AND cost < median_cost THEN cost ELSE 0 END) AS good_cost,
        SUM(CASE WHEN cost > 0 AND roi >= overall_roi AND cost < median_cost THEN amt  ELSE 0 END) AS good_amt,
        (SELECT SUM(lead_cost) FROM fact_leads) AS total_cost,
        (SELECT SUM(order_amt) FROM fact_orders) AS total_amt
    FROM tagged
),
scenarios AS (
    SELECT 0.30 AS release_ratio
    UNION ALL SELECT 0.50
),
calc AS (
    SELECT
        s.release_ratio,
        b.total_cost,
        b.total_amt,
        b.bad_cost * s.release_ratio AS released,
        b.bad_cost * s.release_ratio * (b.bad_amt / b.bad_cost) AS lost,
        b.bad_cost * s.release_ratio * (b.good_amt / b.good_cost) AS added
    FROM buckets b CROSS JOIN scenarios s
)
SELECT
    CAST(release_ratio * 100 AS INTEGER) || '%'      AS 释放比例,
    ROUND(released, 2)                                AS 释放预算,
    ROUND(lost, 2)                                    AS 减少产出,
    ROUND(added, 2)                                   AS 新增产出,
    ROUND(added - lost, 2)                            AS 净增产出,
    ROUND(total_amt + added - lost, 2)                AS 调整后总产出,
    ROUND((total_amt + added - lost) / total_cost, 2) AS 调整后综合ROI
FROM calc;
