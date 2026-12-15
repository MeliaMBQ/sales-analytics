-- =============================================================
-- 07_commission.sql · 销售提成核算模型
-- 设计：
--   1) 提点规则全部落到 dim_commission_rule 维表，用「区间 JOIN」匹配，
--      政策调整只改数据、不改 SQL
--   2) 区间约定：tier_min < 业绩 <= tier_max（下界开、上界闭）
--   3) 明细层固化在视图 v_commission_detail，本脚本只做汇总与校验
-- 岗位口径：
--   · 销售专员：个人核算业绩 × 个人阶梯提点
--   · 主管    ：小组核算业绩 × 团队提点（前端 2%，后端 5%）
--   · 经理    ：部门核算业绩 × 0.8%
--   · 总监    ：部门核算业绩 × 0.5%
-- =============================================================

-- -------------------------------------------------------------
-- 7.1 提成总账（按业务线）
-- -------------------------------------------------------------
SELECT
    side                                                            AS 业务线,
    COUNT(*)                                                        AS 核算人数,
    ROUND(SUM(net_perf), 2)                                         AS 核算业绩,
    ROUND(SUM(total_commission), 2)                                 AS 提成合计,
    ROUND(1.0 * SUM(total_commission) / NULLIF(SUM(net_perf), 0), 4) AS 综合提成率,
    ROUND(SUM(personal_commission), 2)                              AS 个人提成,
    ROUND(SUM(team_commission), 2)                                  AS 团队提成,
    ROUND(SUM(dept_commission), 2)                                  AS 部门提成
FROM v_commission_detail
GROUP BY side
UNION ALL
SELECT
    '合计',
    COUNT(*),
    ROUND(SUM(net_perf), 2),
    ROUND(SUM(total_commission), 2),
    ROUND(1.0 * SUM(total_commission) / NULLIF(SUM(net_perf), 0), 4),
    ROUND(SUM(personal_commission), 2),
    ROUND(SUM(team_commission), 2),
    ROUND(SUM(dept_commission), 2)
FROM v_commission_detail;

-- -------------------------------------------------------------
-- 7.2 提成结构（按岗位）
-- -------------------------------------------------------------
SELECT
    post                                                            AS 岗位,
    COUNT(*)                                                        AS 人数,
    ROUND(SUM(net_perf), 2)                                         AS 核算业绩,
    ROUND(SUM(personal_commission), 2)                              AS 个人提成,
    ROUND(SUM(team_commission), 2)                                  AS 团队提成,
    ROUND(SUM(dept_commission), 2)                                  AS 部门提成,
    ROUND(SUM(total_commission), 2)                                 AS 提成合计,
    ROUND(1.0 * SUM(total_commission) / (SELECT SUM(total_commission) FROM v_commission_detail), 4) AS 提成占比
FROM v_commission_detail
GROUP BY post
ORDER BY 提成合计 DESC;

-- -------------------------------------------------------------
-- 7.3 提成金额 TOP 10
-- -------------------------------------------------------------
SELECT
    ROW_NUMBER() OVER (ORDER BY total_commission DESC) AS 排名,
    employee_id                                        AS 工号,
    side                                               AS 业务线,
    group_name                                         AS 小组,
    post                                               AS 岗位,
    ROUND(gross_perf, 2)                               AS 个人业绩,
    ROUND(refund_amt, 2)                               AS 退款扣减,
    ROUND(net_perf, 2)                                 AS 核算业绩,
    COALESCE(ROUND(hit_rate * 100, 1) || '%', '—')     AS 命中提点,
    ROUND(total_commission, 2)                         AS 提成合计,
    ROUND(1.0 * total_commission / NULLIF(net_perf, 0), 4) AS 实际提成率
FROM v_commission_detail
ORDER BY total_commission DESC
LIMIT 10;

-- -------------------------------------------------------------
-- 7.4 阶梯匹配校验：每个销售专员必须且只能命中一档
--     注：核算业绩为 0 的人不进入任何档位（下界开区间）
-- -------------------------------------------------------------
WITH matches AS (
    SELECT
        p.employee_id,
        p.side,
        p.net_perf,
        COUNT(r.rule_id) AS hit_cnt
    FROM v_employee_performance p
    LEFT JOIN dim_commission_rule r
           ON r.role_level = '销售专员'
          AND r.side = p.side
          AND p.net_perf > r.tier_min
          AND p.net_perf <= r.tier_max
    WHERE p.post = '销售专员'
    GROUP BY p.employee_id, p.side, p.net_perf
)
SELECT
    COUNT(*)                                       AS 销售专员数,
    SUM(CASE WHEN hit_cnt = 1 THEN 1 ELSE 0 END)   AS 恰好命中一档,
    SUM(CASE WHEN hit_cnt = 0 AND net_perf > 0 THEN 1 ELSE 0 END) AS 有业绩却未命中,
    SUM(CASE WHEN hit_cnt = 0 AND net_perf = 0 THEN 1 ELSE 0 END) AS 零业绩未命中,
    SUM(CASE WHEN hit_cnt > 1 THEN 1 ELSE 0 END)   AS 同时命中多档
FROM matches;

-- -------------------------------------------------------------
-- 7.5 边界值检查：核算业绩正好落在档位边界的人
-- -------------------------------------------------------------
SELECT
    p.employee_id                                   AS 工号,
    p.side                                          AS 业务线,
    ROUND(p.net_perf, 2)                            AS 核算业绩,
    r.rule_id                                       AS 命中规则,
    r.tier_min                                      AS 档位下界,
    r.tier_max                                      AS 档位上界,
    r.rate                                          AS 提点
FROM v_employee_performance p
JOIN dim_commission_rule r
  ON r.role_level = '销售专员'
 AND r.side = p.side
 AND p.net_perf = r.tier_max
WHERE p.post = '销售专员'
ORDER BY p.net_perf;

-- -------------------------------------------------------------
-- 7.6 提成占成交金额（GMV）比
-- -------------------------------------------------------------
SELECT
    ROUND((SELECT SUM(total_commission) FROM v_commission_detail), 2) AS 提成合计,
    ROUND((SELECT SUM(order_amt) FROM fact_orders), 2)                AS 成交金额,
    ROUND((SELECT SUM(refund_amt) FROM fact_orders), 2)               AS 退款金额,
    ROUND((SELECT SUM(total_commission) FROM v_commission_detail)
          / (SELECT SUM(order_amt) FROM fact_orders), 4)              AS 提成占GMV比;
