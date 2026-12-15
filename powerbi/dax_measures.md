# DAX 度量值手册

> 配套模型：`powerbi/建模说明.md` · 配套主题：`powerbi/theme.json`
> 所有度量值放在独立空表 `_指标` 中，按文件夹分组，便于在字段窗格中检索。

## 0. 使用说明

1. 导入 8 张表（`powerbi/power_query_m.md`）后，新建表 `_指标 = {1}`（或使用「输入数据」建一张仅含一列空值的表并隐藏），把下面的度量值全部建在这张表上。
2. 每条度量值后面的注释是该度量值的**格式字符串**与**对应 SQL 位置**，Power BI 中需手动设置数字格式。
3. 度量值名称与 `docs/指标口径字典.md` 完全一致，看板文案与报告中的数字均按此口径计算。
4. 全局口径：**渠道分析、前端漏斗均排除内部转单通道 `CH00`**；**成交金额为订单粒度 GMV（含待收货订单，不扣退款）**；综合 ROI 的分母为**全口径投放成本**（含 CH00 转单分摊）。

---

## 1. 订单与金额（文件夹：01 订单）

```dax
成交金额 = SUM(fact_orders[order_amt])
-- 格式：¥#,0.00 ｜ 对应 03_kpi_overview.sql
```

```dax
订单数 = COUNTROWS(fact_orders)
-- 格式：#,0 ｜ 对应 03_kpi_overview.sql
```

```dax
客单价 = DIVIDE([成交金额], [订单数])
-- 格式：¥#,0 ｜ 对应 03_kpi_overview.sql
```

```dax
首购单数 = CALCULATE(COUNTROWS(fact_orders), KEEPFILTERS(fact_orders[order_type] = "首购新单"))
-- 格式：#,0
```

```dax
复购单数 = CALCULATE(COUNTROWS(fact_orders), KEEPFILTERS(fact_orders[order_type] = "复购"))
-- 格式：#,0
```

```dax
复购单占比 = DIVIDE([复购单数], [订单数])
-- 格式：0.0%
```

```dax
首购客单价 = DIVIDE(CALCULATE([成交金额], KEEPFILTERS(fact_orders[order_type] = "首购新单")), [首购单数])
-- 格式：¥#,0
```

```dax
复购客单价 = DIVIDE(CALCULATE([成交金额], KEEPFILTERS(fact_orders[order_type] = "复购")), [复购单数])
-- 格式：¥#,0
```

```dax
退款金额 = SUM(fact_orders[refund_amt])
-- 格式：¥#,0.00
```

```dax
退款率 = DIVIDE([退款金额], [成交金额])
-- 格式：0.00%
```

```dax
签收单数 = SUM(fact_orders[is_signed])
-- 格式：#,0
```

```dax
签收单占比 = DIVIDE([签收单数], [订单数])
-- 格式：0.00% ｜ 73.38%（937 / 1,277，单量口径）
```

```dax
签收金额 = SUM(fact_orders[settled_amt])
-- 格式：¥#,0.00 ｜ 1,676,035.51
```

```dax
签收率 = DIVIDE([签收金额], [成交金额])
-- 格式：0.00% ｜ 73.66%（金额口径，与 03_kpi_overview.sql 及看板一致）
```

```dax
核算业绩 = [成交金额] - [退款金额]
-- 格式：¥#,0.00 ｜ 提成核算基数，SUM = 2,185,639.05
```

---

## 2. 线索与前端漏斗（文件夹：02 获客）

> `KEEPFILTERS` 用于与渠道切片器取交集：当用户在看板中选中 CH00 时，前端指标返回空值而不是把 CH00 过滤掉。

```dax
线索总量 = COUNTROWS(fact_leads)
-- 格式：#,0 ｜ 含 CH00：20,360
```

```dax
前端有效下发 = CALCULATE(SUM(fact_leads[is_valid]), KEEPFILTERS(dim_channel[channel_id] <> "CH00"))
-- 格式：#,0 ｜ 排除 CH00：19,484
```

```dax
加粉数 = CALCULATE(SUM(fact_leads[is_fans]), KEEPFILTERS(dim_channel[channel_id] <> "CH00"))
-- 格式：#,0
```

```dax
加粉率 = DIVIDE([加粉数], [前端有效下发])
-- 格式：0.00% ｜ 45.27%
```

```dax
前端首购单数 = CALCULATE([首购单数], KEEPFILTERS(dim_channel[channel_id] <> "CH00"))
-- 格式：#,0 ｜ 漏斗末环以订单表为准：639
```

```dax
前端首购转化率 = DIVIDE([前端首购单数], [加粉数])
-- 格式：0.00% ｜ 7.24%
```

```dax
漏斗相对首环转化率 = DIVIDE([前端首购单数], [前端有效下发])
-- 格式：0.00% ｜ 3.28%
```

```dax
垂直粉首购转化率 =
VAR _scope = KEEPFILTERS(dim_channel[channel_id] <> "CH00")
VAR _win  = CALCULATE(SUM(fact_leads[is_first_order]), _scope, fact_leads[is_vertical] = 1, fact_leads[is_fans] = 1)
VAR _fan  = CALCULATE(SUM(fact_leads[is_fans]), _scope, fact_leads[is_vertical] = 1)
RETURN DIVIDE(_win, _fan)
-- 格式：0.00% ｜ 13.31%（线索标记口径；仅用于粉丝质量对比，漏斗末环用订单口径）
```

```dax
普通粉首购转化率 =
VAR _scope = KEEPFILTERS(dim_channel[channel_id] <> "CH00")
VAR _win  = CALCULATE(SUM(fact_leads[is_first_order]), _scope, fact_leads[is_vertical] = 0, fact_leads[is_fans] = 1)
VAR _fan  = CALCULATE(SUM(fact_leads[is_fans]), _scope, fact_leads[is_vertical] = 0)
RETURN DIVIDE(_win, _fan)
-- 格式：0.00% ｜ 6.91%
```

```dax
首购转化率提升1pp新增单数 = [加粉数] * 0.01
-- 格式：0.0 ｜ 88.2 单（线性敏感性测算，未计增量投放成本）
```

```dax
首购转化率提升1pp新增金额 = [首购转化率提升1pp新增单数] * [首购客单价]
-- 格式：¥#,0 ｜ 约 8.30 万
```

---

## 3. 成本与 ROI（文件夹：03 投放）

```dax
投放成本（全口径） = SUM(fact_leads[lead_cost])
-- 格式：¥#,0.00 ｜ 1,528,795.17
```

```dax
前端获客成本 = CALCULATE(SUM(fact_leads[lead_cost]), KEEPFILTERS(dim_channel[channel_id] <> "CH00"))
-- 格式：¥#,0.00 ｜ 762,572.71
```

```dax
后端转单分摊成本 = [投放成本（全口径）] - [前端获客成本]
-- 格式：¥#,0.00 ｜ 766,222.46
```

```dax
单粉成本 = DIVIDE([前端获客成本], [加粉数])
-- 格式：¥#,0.00 ｜ 86.46
```

```dax
综合ROI = DIVIDE([成交金额], [投放成本（全口径）])
-- 格式：0.00 ｜ 1.49；成本为 0 时返回空值，不显示无穷大
```

```dax
前端ROI = DIVIDE(
    CALCULATE([成交金额], KEEPFILTERS(dim_channel[channel_id] <> "CH00")),
    [前端获客成本]
)
-- 格式：0.00 ｜ 1.10
```

```dax
后端ROI = DIVIDE(
    CALCULATE([成交金额], KEEPFILTERS(dim_channel[channel_id] = "CH00")),
    [后端转单分摊成本]
)
-- 格式：0.00 ｜ 1.87
```

```dax
净贡献 = [成交金额] - [投放成本（全口径）]
-- 格式：¥#,0.00 ｜ 746,722.05（未扣退款；扣退款后为 656,843.88）
```

---

## 4. 渠道诊断（文件夹：04 渠道）

> 下列度量值用于**渠道粒度的表格 / 散点图**，请给视觉对象加筛选 `dim_channel[channel_id] <> "CH00"`。

```dax
渠道成本中位数 = MEDIANX(ALLSELECTED(dim_channel[channel_id]), CALCULATE([前端获客成本]))
-- 格式：¥#,0.00 ｜ 13 个付费渠道为 35,228.73
```

```dax
渠道分界线ROI = CALCULATE([前端ROI], ALLSELECTED(dim_channel))
-- 格式：0.00 ｜ 前端整体 ROI = 1.10
```

```dax
预算占比 = DIVIDE([前端获客成本], CALCULATE([前端获客成本], ALLSELECTED(dim_channel)))
-- 格式：0.00%
```

```dax
产出占比 = DIVIDE([成交金额], CALCULATE([成交金额], ALLSELECTED(dim_channel)))
-- 格式：0.00%
```

```dax
渠道象限 =
VAR _cost = [前端获客成本]
VAR _roi  = [前端ROI]
VAR _mid  = [渠道成本中位数]
VAR _base = [渠道分界线ROI]
RETURN
SWITCH(
    TRUE(),
    _cost = 0,                         "零成本",
    _roi < _base && _cost >= _mid,     "重点优化·压成本",
    _roi >= _base && _cost >= _mid,    "核心渠道·保预算",
    _roi >= _base && _cost < _mid,     "高潜渠道·可扩量",
                                       "观察·达标再加量"
)
-- 用于渠道表 / 散点图颜色分类；每个渠道行单独取值才有意义
```

**象限级汇总的做法**：象限是渠道的静态属性，"每条象限有多少渠道、占多少预算、产出多少、整体 ROI 多少"属于分组聚合，不建议用度量值叠加 `FILTER(ALL(...))` 硬算（上下文容易出错）。推荐在 Power Query 中按 `sql/05_channel_roi.sql` 第 2 条查询的逻辑生成一张 `渠道象限汇总` 表（列：`象限 / 渠道数 / 占用预算 / 产出金额 / 预算占比 / 产出占比 / 象限ROI`），用于"四象限汇总"卡片组；该表为全周期口径，不随日期切片器变化。需要随切片器联动的逐渠道明细，则用表格视觉对象按 `dim_channel[channel_name]` 逐行展示 `渠道象限 / 前端获客成本 / 成交金额 / 前端ROI / 预算占比 / 产出占比`。

```dax
零成本渠道产出占比 =
VAR _zero = CALCULATETABLE(VALUES(dim_channel[channel_id]), ALLSELECTED(dim_channel), [前端获客成本] = 0)
RETURN DIVIDE(
    CALCULATE([成交金额], KEEPFILTERS(_zero), KEEPFILTERS(dim_channel[channel_id] <> "CH00")),
    CALCULATE([成交金额], ALLSELECTED(dim_channel), KEEPFILTERS(dim_channel[channel_id] <> "CH00"))
)
-- 格式：0.00% ｜ 6.54%（6 个零成本渠道，其中 3 个有产出）
```

---

## 5. 组织与人员（文件夹：05 组织）

```dax
人数 = COUNTROWS(dim_employee)
-- 全员 114；小组切片下等于该组编制人数（经理 / 总监归入「管理层」，不计入小组）
```

```dax
有产出人数 = DISTINCTCOUNT(fact_orders[employee_id])
-- 格式：#,0 ｜ 102
```

```dax
人均产出 = DIVIDE([成交金额], [人数])
-- 格式：¥#,0 ｜ 全员 19,961；前端 14,989；后端 24,761
```

```dax
组内人均产出排名 =
IF(
    HASONEVALUE(dim_group[group_name]),
    RANKX(ALLSELECTED(dim_group[group_name]), [人均产出], , DESC, DENSE)
)
-- 格式：#,0
```

```dax
零产出小组数 =
COUNTROWS(
    FILTER(
        ALLSELECTED(dim_group[group_name]),
        CALCULATE([成交金额]) = 0
    )
)
-- 格式：#,0 ｜ 1（后端第二组）
```

```dax
前10%员工贡献占比 =
VAR _base = FILTER(ALLSELECTED(dim_employee[employee_id]), [成交金额] > 0)
VAR _n    = COUNTROWS(_base)
VAR _k    = ROUNDUP(_n * 0.10, 0)
VAR _rank = ADDCOLUMNS(_base, "@amt", [成交金额])
VAR _top  = TOPN(_k, _rank, [@amt], DESC)
RETURN DIVIDE(SUMX(_top, [@amt]), SUMX(_base, [@amt]))
-- 格式：0.00% ｜ 24.08%（102 人取前 11 人）；前 20% 与 50% 把 0.10 换成 0.20 / 0.50
```

```dax
前20%员工贡献占比 =
VAR _base = FILTER(ALLSELECTED(dim_employee[employee_id]), [成交金额] > 0)
VAR _n    = COUNTROWS(_base)
VAR _k    = ROUNDUP(_n * 0.20, 0)
VAR _rank = ADDCOLUMNS(_base, "@amt", [成交金额])
VAR _top  = TOPN(_k, _rank, [@amt], DESC)
RETURN DIVIDE(SUMX(_top, [@amt]), SUMX(_base, [@amt]))
-- 格式：0.00% ｜ 40.19%（102 人取前 21 人）
```

```dax
前50%员工贡献占比 =
VAR _base = FILTER(ALLSELECTED(dim_employee[employee_id]), [成交金额] > 0)
VAR _n    = COUNTROWS(_base)
VAR _k    = ROUNDUP(_n * 0.50, 0)
VAR _rank = ADDCOLUMNS(_base, "@amt", [成交金额])
VAR _top  = TOPN(_k, _rank, [@amt], DESC)
RETURN DIVIDE(SUMX(_top, [@amt]), SUMX(_base, [@amt]))
-- 格式：0.00% ｜ 72.29%（102 人取前 51 人）
```

```dax
TOP10员工成交金额 =
CALCULATE(
    [成交金额],
    KEEPFILTERS(
        TOPN(
            10,
            ADDCOLUMNS(ALLSELECTED(dim_employee[employee_id]), "@amt", [成交金额]),
            [@amt], DESC
        )
    )
)
-- 用于表格视觉对象的 Top N 筛选器的替代写法；推荐直接用视觉对象筛选器「Top N 按 成交金额」更直观
```

---

## 6. 提成核算（文件夹：06 提成）

> 提成区间匹配在 SQL 中由视图 `v_commission_detail` 完成。Power BI 有两种接法：
> **A（推荐，口径与 SQL 完全一致）**：通过 SQLite ODBC 直连 `data/sales.db`，导入 `v_commission_detail` 与 `v_employee_performance` 两张视图；
> **B（纯 CSV 导入）**：在 Power Query 中对 `dim_employee` 展开 `fact_orders` 汇总出个人 / 团队 / 部门净业绩，再分别按 `dim_commission_rule` 的区间列合并（`tier_min < 业绩 <= tier_max`），生成 `hit_rate / personal_commission / team_commission / dept_commission / total_commission` 五列，命名与视图一致。
> 下面的度量值对 A、B 两种接法都适用。

```dax
提成合计 = SUM(v_commission_detail[total_commission])
-- 格式：¥#,0.00 ｜ 336,934.59
```

```dax
个人提成 = SUM(v_commission_detail[personal_commission])
-- 格式：¥#,0.00 ｜ 238,675.83
```

```dax
团队提成 = SUM(v_commission_detail[team_commission])
-- 格式：¥#,0.00 ｜ 84,891.53
```

```dax
部门提成 = SUM(v_commission_detail[dept_commission])
-- 格式：¥#,0.00 ｜ 13,367.23
```

```dax
综合提成率 = DIVIDE([提成合计], [核算业绩])
-- 格式：0.00% ｜ 15.42%
```

```dax
提成占GMV比 = DIVIDE([提成合计], [成交金额])
-- 格式：0.00% ｜ 14.81%
```

```dax
未命中档位专员数 =
CALCULATE(
    COUNTROWS(FILTER(v_commission_detail, ISBLANK(v_commission_detail[hit_rate]))),
    v_commission_detail[post] = "销售专员",
    v_commission_detail[net_perf] > 0
)
-- 格式：#,0 ｜ 应为 0；> 0 说明规则表区间有缺口
```

```dax
同时命中多档专员数 =
VAR _multi =
    ADDCOLUMNS(
        FILTER(v_commission_detail, v_commission_detail[post] = "销售专员"),
        "@hits",
        COUNTROWS(
            FILTER(
                ALL(dim_commission_rule),
                dim_commission_rule[role_level] = "销售专员"
                    && dim_commission_rule[side] = EARLIER(v_commission_detail[side])
                    && v_commission_detail[net_perf] > dim_commission_rule[tier_min]
                    && v_commission_detail[net_perf] <= dim_commission_rule[tier_max]
            )
        )
    )
RETURN COUNTROWS(FILTER(_multi, [@hits] > 1))
-- 格式：# ｜ 应为 0；> 0 说明规则区间重叠。仅作校验用途，不放入正式报表页
```

---

## 7. 趋势与波动（文件夹：07 趋势）

```dax
覆盖天数 = COUNTROWS(dim_date)
-- 格式：#,0 ｜ 14
```

```dax
日均成交 = AVERAGEX(VALUES(dim_date[full_date]), [成交金额])
-- 格式：¥#,0 ｜ 162,537
```

```dax
累计成交金额 =
CALCULATE(
    [成交金额],
    FILTER(ALL(dim_date[date_key]), dim_date[date_key] <= MAX(dim_date[date_key]))
)
-- 折线图叠加累计曲线时使用
```

```dax
日成交标准差 = STDEVX.S(VALUES(dim_date[full_date]), [成交金额])
-- 格式：¥#,0 ｜ 24,180
```

```dax
日成交变异系数 = DIVIDE([日成交标准差], [日均成交])
-- 格式：0.000 ｜ 0.149（CV < 0.2 视为波动可控）
```

```dax
当日ROI = DIVIDE([成交金额], [投放成本（全口径）])
-- 格式：0.00 ｜ 与日汇总口径一致；也可直接引用卡片度量 [综合ROI]
```

---

## 8. 度量值格式与命名约定

| 约定 | 说明 |
|---|---|
| 命名 | 中文业务名，与看板、报告、口径字典三处一致；不出现缩写与歧义词 |
| 分母 | 一律使用 `DIVIDE`，分母为 0 或空返回 `BLANK()`，不显示 `Infinity` |
| 比率 | 度量值存小数（0.149），格式字符串为 `0.0%` / `0.00%`，不在公式里乘 100 |
| 正负 | 金额用 `¥#,0.00`；万元在卡片中用 `FORMAT([成交金额]/10000, "0.00") & " 万"` 展示（可选） |
| 时间 | 所有趋势类度量值依赖 `dim_date` 已标记为日期表，且与两张事实表通过 `date_key` 关联 |
| 口径 | 凡涉及渠道或漏斗的度量值，都用 `KEEPFILTERS(dim_channel[channel_id] <> "CH00")` 固定口径 |
