# Power Query 取数脚本（M）

> 适用路线：**CSV 直连**（不依赖本地数据库）。所有查询只读 `data/raw/*.csv`，UTF-8 编码、逗号分隔。
> 接法：Power BI Desktop →「获取数据」→「空查询」→ 高级编辑器，逐个粘贴下方查询；或把整段保存为 `.pq` 文本备查。

## 1. 参数

在「管理参数」中新建文本参数：

| 参数名 | 值（示例） | 说明 |
|---|---|---|
| `数据目录` | `C:\Repos\sales-analytics\data\raw` | 指向仓库内的 `data\raw` 文件夹；换机器只需改这一处 |

## 2. 通用加载函数 `fnLoadCsv`

新建空白查询，命名为 `fnLoadCsv`，打开高级编辑器粘贴：

```m
// fnLoadCsv(文件名 as text, 列类型 as any) as table
// 读取 data\raw 下的单个 CSV：UTF-8、去 BOM、提升标题、删全空行、按声明类型转换
(文件名 as text, 列类型 as any) as table =>
let
    源     = Csv.Document(
                 File.Contents(数据目录 & "\" & 文件名),
                 [Delimiter = ",", Encoding = 65001, QuoteStyle = QuoteStyle.Csv]
             ),
    标题   = Table.PromoteHeaders(源, [PromoteAllScalars = true]),
    去空行 = Table.SelectRows(
                 标题,
                 each not List.IsEmpty(
                     List.RemoveMatchingItems(Record.FieldValues(_), {"", null})
                 )
             ),
    转类型 = Table.TransformColumnTypes(去空行, 列类型)
in
    转类型
```

## 3. 八张表的加载查询

### 3.1 `dim_date`（14 行）

```m
let
    表 = fnLoadCsv("dim_date.csv", {
        {"date_key", Int64.Type},
        {"full_date", type text},
        {"year", Int64.Type},
        {"quarter", Int64.Type},
        {"month", Int64.Type},
        {"month_name", type text},
        {"day", Int64.Type},
        {"day_of_week", Int64.Type},
        {"day_name", type text},
        {"week_of_year", Int64.Type},
        {"is_weekend", Int64.Type},
        {"period", type text}
    })
in
    表
```

> 加载后在模型视图中选中 `dim_date` →「标记为日期表」→ 日期列选 `full_date`。`date_key` 保持整数类型，用于与事实表建立一对多关系。

### 3.2 `dim_group`（9 行）

```m
let
    表 = fnLoadCsv("dim_group.csv", {
        {"group_id", type text},
        {"group_name", type text},
        {"side", type text},
        {"headcount", Int64.Type},
        {"leader_id", type text}
    })
in
    表
```

### 3.3 `dim_employee`（114 行）

```m
let
    表 = fnLoadCsv("dim_employee.csv", {
        {"employee_id", type text},
        {"employee_name", type text},
        {"post", type text},
        {"side", type text},
        {"group_id", type text},
        {"group_name", type text},
        {"hire_date", type text},
        {"is_active", Int64.Type}
    })
in
    表
```

> 经理、总监归属「管理层」，其 `group_id` 为空串（M 中保留为空串，写入 SQLite 时为 NULL）；`group_id` 与 `dim_group` 的关系允许空值，不影响筛选。

### 3.4 `dim_channel`（20 行）

```m
let
    表 = fnLoadCsv("dim_channel.csv", {
        {"channel_id", type text},
        {"channel_name", type text},
        {"platform", type text},
        {"channel_type", type text},
        {"is_paid", Int64.Type}
    })
in
    表
```

> `CH00`（前端转单，内部转单通道）在前端漏斗与渠道分析中必须排除，规则见 `dax_measures.md`。

### 3.5 `dim_product`（8 行）

```m
let
    表 = fnLoadCsv("dim_product.csv", {
        {"product_id", type text},
        {"product_name", type text},
        {"category", type text},
        {"list_price", type number}
    })
in
    表
```

### 3.6 `dim_commission_rule`（17 行）

```m
let
    表 = fnLoadCsv("dim_commission_rule.csv", {
        {"rule_id", type text},
        {"side", type text},
        {"role_level", type text},
        {"base_type", type text},
        {"tier_min", type number},
        {"tier_max", type number},
        {"rate", type number}
    })
in
    表
```

### 3.7 `fact_leads`（20,360 行）

```m
let
    表 = fnLoadCsv("fact_leads.csv", {
        {"lead_id", type text},
        {"lead_date", type text},
        {"date_key", Int64.Type},
        {"channel_id", type text},
        {"group_id", type text},
        {"employee_id", type text},
        {"is_valid", Int64.Type},
        {"is_fans", Int64.Type},
        {"is_vertical", Int64.Type},
        {"is_first_order", Int64.Type},
        {"lead_cost", type number}
    })
in
    表
```

> 20,360 行仅用于汇总指标，不需要在报表中展示明细，建议在字段窗格中对 `lead_id` 关闭「求和」（设为「不汇总」），减少模型体积。

### 3.8 `fact_orders`（1,277 行）

```m
let
    表 = fnLoadCsv("fact_orders.csv", {
        {"order_id", type text},
        {"order_date", type text},
        {"date_key", Int64.Type},
        {"channel_id", type text},
        {"group_id", type text},
        {"employee_id", type text},
        {"product_id", type text},
        {"order_type", type text},
        {"order_amt", type number},
        {"settled_amt", type number},
        {"order_status", type text},
        {"is_signed", Int64.Type},
        {"refund_amt", type number}
    })
in
    表
```

> 保留 `order_id` 粒度即保留了下钻能力（日期 / 渠道 / 商品 / 员工四个方向），不要提前汇总。

## 4. 可选：`v_commission_detail` 的 CSV 复刻

若不走 SQLite 直连、希望完全用 CSV 在 Power Query 中算出提成，可新建查询 `提成明细`。逻辑与 `sql/01_schema.sql` 中视图 `v_commission_detail` 一致：

- 核算业绩 = `max(成交金额 − 退款金额, 0)`；
- 个人（销售专员）用个人净业绩、主管用小组净业绩、经理 / 总监 / 首席总监用业务线净业绩；
- 区间匹配条件 `tier_min < 基数 <= tier_max`，同一岗位只命中一档；
- 每笔提成保留两位小数。

```m
let
    源员工 = dim_employee,
    源订单 = fact_orders,
    源规则 = dim_commission_rule,

    // 1) 个人毛业绩与退款
    个人汇总 = Table.Group(源订单, {"employee_id"}, {
        {"个人毛业绩", each List.Sum([order_amt]), type number},
        {"个人退款", each List.Sum([refund_amt]), type number}
    }),
    并入个人 = Table.NestedJoin(源员工, {"employee_id"}, 个人汇总, {"employee_id"}, "个人", JoinKind.LeftOuter),
    展开个人 = Table.ExpandTableColumn(并入个人, "个人", {"个人毛业绩", "个人退款"}),
    补零个人 = Table.TransformColumns(展开个人, {
        {"个人毛业绩", each if _ = null then 0 else _, type number},
        {"个人退款", each if _ = null then 0 else _, type number}
    }),
    加净业绩 = Table.AddColumn(补零个人, "个人净业绩", each Number.Max([个人毛业绩] - [个人退款], 0), type number),

    // 2) 小组（团队）与业务线（部门）净业绩
    团队净表 = Table.Group(加净业绩, {"group_id"}, {{"团队净业绩", each List.Sum([个人净业绩]), type number}}),
    部门净表 = Table.Group(加净业绩, {"side"}, {{"部门净业绩", each List.Sum([个人净业绩]), type number}}),
    并团队   = Table.NestedJoin(加净业绩, {"group_id"}, 团队净表, {"group_id"}, "团队", JoinKind.LeftOuter),
    展团队   = Table.ExpandTableColumn(并团队, "团队", {"团队净业绩"}),
    补零团队 = Table.TransformColumns(展团队, {{"团队净业绩", each if _ = null then 0 else _, type number}}),
    并部门   = Table.NestedJoin(补零团队, {"side"}, 部门净表, {"side"}, "部门", JoinKind.LeftOuter),
    展部门   = Table.ExpandTableColumn(并部门, "部门", {"部门净业绩"}),

    // 3) 区间匹配函数：下界开、上界闭；全盘规则对所有业务线生效
    查提点 = (业务线 as text, 岗位 as text, 基数 as number) as nullable number =>
        let
            候选 = Table.SelectRows(源规则, each
                [role_level] = 岗位
                and ([side] = 业务线 or [side] = "全盘")
                and 基数 > [tier_min]
                and 基数 <= [tier_max]
            )
        in
            if Table.IsEmpty(候选) then null else 候选{0}[rate],

    // 4) 命中档位
    加个人提点 = Table.AddColumn(展部门, "个人提点",
        each if [post] = "销售专员" then 查提点([side], "销售专员", [个人净业绩]) else null, type number),
    加团队提点 = Table.AddColumn(加个人提点, "团队提点",
        each if [post] = "主管" then 查提点([side], "主管", [团队净业绩]) else null, type number),
    加部门提点 = Table.AddColumn(加团队提点, "部门提点",
        each if [post] = "经理" then 查提点([side], "经理", [部门净业绩])
             else if [post] = "总监" or [post] = "首席总监" then 查提点([side], [post], [部门净业绩])
             else null, type number),

    // 5) 提成金额（保留两位小数）
    加个人提成 = Table.AddColumn(加部门提点, "个人提成",
        each if [个人提点] = null then 0 else Number.Round([个人净业绩] * [个人提点], 2), type number),
    加团队提成 = Table.AddColumn(加个人提成, "团队提成",
        each if [团队提点] = null then 0 else Number.Round([团队净业绩] * [团队提点], 2), type number),
    加部门提成 = Table.AddColumn(加团队提成, "部门提成",
        each if [部门提点] = null then 0 else Number.Round([部门净业绩] * [部门提点], 2), type number),
    加提成合计 = Table.AddColumn(加部门提成, "提成合计",
        each [个人提成] + [团队提成] + [部门提成], type number),

    取列 = Table.SelectColumns(加提成合计, {
        "employee_id", "side", "group_name", "post",
        "个人毛业绩", "个人退款", "个人净业绩", "团队净业绩", "部门净业绩",
        "个人提点", "团队提点", "部门提点",
        "个人提成", "团队提成", "部门提成", "提成合计"
    })
in
    取列
```

校验：`提成合计` 求和应为 **336,934.59**，与 `outputs/metrics.json` 中 `commission_ratio.提成合计` 一致（分位差 ≤ 0.01 属正常的四舍五入差异）。

## 5. 刷新与维护

- 数据更新时，只需替换 `data\raw` 下的 8 个同名 CSV，然后在 Power BI 中「刷新」。列名与列顺序不要改动。
- 若把仓库移到其他目录，在「管理参数」中修改 `数据目录` 即可，查询无需改动。
- 首次加载后，在「数据模型」中逐一核对行数（14 / 9 / 114 / 20 / 8 / 17 / 20,360 / 1,277），与 `docs/数据字典.md` 一致。
- 该站点数据仅 21,637 行的事实规模，Power Query 加载耗时通常在 2 秒内；如时间偏长，优先检查 `数据目录` 是否指向了含大量文件的目录。
