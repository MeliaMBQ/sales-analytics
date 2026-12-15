# 销售数据分析 · 双引擎销售运营分析

一套面向**前端获客 + 后端转单**双业务线的销售运营分析项目：8 张脱敏业务表 → SQLite 数据仓库 → 25 条 SQL 分析查询 → 结构化指标 → 单文件交互看板与完整分析报告，全流程只用 Python 标准库即可复现。

- **数据规模**：20,360 条线索、1,277 笔订单、114 名员工、20 个渠道、8 个商品、17 条提成规则，统计周期 2026-03-01 ~ 2026-03-14
- **数据质量**：61 项检查全部通过（规模与主键、缺失、取值域、业务逻辑、外键、跨表对账）
- **交付物**：可离线打开的单文件看板（`dashboard/index.html`，零外部依赖）、分析报告、指标口径字典、数据字典、Power BI 主题与度量值手册
- **自动化**：GitHub Actions 每次推送重新建库 → 跑 SQL → 校验 → 重算看板，并校验产出与仓库版本完全一致

![看板首屏](docs/images/dashboard-overview.png)

> 其他截图：[渠道诊断](docs/images/dashboard-channels.png) · [明细与行动](docs/images/dashboard-actions.png)

---

## 核心结论

| # | 结论 | 关键数字 |
|---|---|---|
| 1 | **前端负责获客、后端负责变现，两条线赚钱方式完全不同** | 前端 76.0% 订单量 / 36.9% 金额、客单价 864 元、ROI 1.10、人均产出 14,989 元；后端 24.0% 订单量 / 63.1% 金额、客单价 4,693 元、ROI 1.87、人均产出 24,761 元 |
| 2 | **渠道预算错配是最大的确定性机会** | 「其他-CH01」「抖音-CH01」占前端 62.73% 预算，ROI 仅 0.49 / 0.86；6 个高潜渠道用 9.13% 预算做出 18.85% 产出（ROI 2.27）。释放低效预算 30% 测算净增 23.07 万元，综合 ROI 1.49 → 1.64 |
| 3 | **前端漏斗的瓶颈在「加粉 → 首购」** | 19,484 有效下发 → 8,820 加粉（45.27%）→ 639 首购（7.24%）；转化率每 +1pp 约 +88 单 / +8.30 万元；垂直粉转化率 13.31% 是普通粉（6.91%）的 1.93 倍 |
| 4 | **组织产能存在断层** | 前 10% 员工贡献 24.08%、前 20% 贡献 40.19%；后端第一组人均 40,822 元，后端第二组 5 人零成交，前端第二组人均 1,016 元、ROI 0.19；提成合计 33.69 万元、占 GMV 14.81% |
| 5 | **后半程「量增价减、效率回落」** | 后半程对前半程：订单 +2.38%、复购单 +5.37%，但客单价 1,838 → 1,727 元（−6.04%），成交金额 −3.85%，阶段 ROI 1.54 → 1.44 |

完整推导、行动建议与测算假设见 [`docs/分析报告.md`](docs/分析报告.md)。

---

## 分析框架

| 模块 | 回答的问题 | 关键产出 | SQL |
|---|---|---|---|
| 经营总览 | 整体规模、利润与双引擎结构 | 成交金额 2,275,517.22、综合 ROI 1.49、签收率 73.66%、退款率 3.95% | `03_kpi_overview.sql` |
| 前端漏斗 | 哪一跳损耗最大 | 19484 → 8820 → 639；垂直粉 13.31% vs 普通粉 6.91%；转化率敏感性 | `04_funnel.sql` |
| 渠道诊断 | 哪些渠道吃预算不出活 | 成本中位数 × ROI 四象限、平台对比、预算再分配测算 | `05_channel_roi.sql` |
| 组织效能 | 产能断层在哪里 | 9 个小组人均产出、集中度 24.08% / 40.19% / 72.29%、TOP10 员工 | `06_team_efficiency.sql` |
| 提成核算 | 激励怎么发、是否合理 | 提成合计 336,934.59、综合提成率 15.42%、阶梯命中校验 94/103 | `07_commission.sql` |
| 趋势波动 | 节奏是否健康 | 日均 162,537、CV 0.1488、前后半程对比 | `08_trend.sql` |

---

## 数据模型

```mermaid
erDiagram
    dim_date ||--o{ fact_orders : "date_key"
    dim_date ||--o{ fact_leads : "date_key"
    dim_channel ||--o{ fact_orders : "channel_id"
    dim_channel ||--o{ fact_leads : "channel_id"
    dim_employee ||--o{ fact_orders : "employee_id"
    dim_employee ||--o{ fact_leads : "employee_id"
    dim_product ||--o{ fact_orders : "product_id"
    dim_group ||--o{ dim_employee : "group_id"
    dim_group ||--o{ fact_orders : "group_id"
    dim_group ||--o{ fact_leads : "group_id"

    fact_orders {
        text order_id PK
        int date_key FK
        text channel_id FK
        text group_id FK
        text employee_id FK
        text product_id FK
        text order_type "首购新单 / 复购"
        real order_amt "成交金额"
        real settled_amt "签收金额"
        text order_status "已签收 / 待收货 / 退货"
        real refund_amt "退款金额"
    }
    fact_leads {
        text lead_id PK
        int date_key FK
        text channel_id FK
        text group_id FK
        text employee_id FK
        int is_valid "有效下发"
        int is_fans "加粉"
        int is_vertical "垂直粉"
        int is_first_order "首购标记"
        real lead_cost "线索分摊成本"
    }
    dim_commission_rule {
        text rule_id PK
        text side "前端 / 后端 / 全盘"
        text role_level "岗位"
        real tier_min "下界（开）"
        real tier_max "上界（闭）"
        real rate "提点"
    }
```

- **3 个视图**：`v_employee_performance`（个人 / 团队 / 部门净业绩）、`v_commission_detail`（提成区间匹配）、`v_daily_summary`（日汇总）。
- **提成规则不写死在 SQL 里**：`dim_commission_rule` 用区间 JOIN 匹配（`tier_min < 业绩 <= tier_max`，下界开、上界闭），新增档位只改维表。
- **渠道 `CH00`**（前端转单，内部转单通道）不计入前端漏斗与渠道效率分析；其 766,222.46 元成本计入全口径投放成本，详见 [`docs/指标口径字典.md`](docs/指标口径字典.md)。

---

## 目录结构

```
销售数据分析/
├── .github/workflows/ci.yml      CI：建库 → 分析 → 校验 → 建看板 → 一致性检查
├── dashboard/
│   ├── template.html             看板模板（样式 + 手写 SVG 图表 + 交互脚本）
│   └── index.html                构建产物：单文件看板（直接双击打开）
├── data/
│   ├── raw/                      8 张原始 CSV（UTF-8 with BOM）
│   └── sales.db                  SQLite 数据库（由脚本生成，不纳入版本管理）
├── docs/
│   ├── 分析报告.md               完整分析报告：结论、测算、行动建议
│   ├── 指标口径字典.md           唯一口径来源：每个指标的定义、公式、取值、SQL 位置
│   ├── 数据字典.md               8 张表 + 3 个视图的字段、约束、取值域
│   ├── 数据质量报告.md           61 项检查结果（由 verify.py 自动生成）
│   ├── 看板设计说明.md           视觉规范、八个分区职责、渲染机制、Power BI 对应
│   └── images/                   看板截图
├── outputs/
│   ├── metrics.json              全部指标结果（25 个区块，供看板 / 报告 / 二次开发）
│   └── quality_report.json       质量检查的结构化结果
├── powerbi/
│   ├── 建模说明.md               关系模型、4 页报表布局、RLS、发布前核对清单
│   ├── dax_measures.md           63 条 DAX 度量值（与 SQL 口径一一对应）
│   ├── power_query_m.md          8 张表的 M 取数脚本 + 提成明细的 CSV 复刻
│   └── theme.json                Power BI 主题（深绿 + 米色 + 橙）
├── scripts/
│   ├── build_database.py         CSV → SQLite（建表、装载、硬校验）
│   ├── run_analysis.py           执行 sql/03 ~ 08 → outputs/metrics.json
│   ├── verify.py                 61 项质量检查 → 质量报告（有 FAIL 时退出码 1）
│   ├── build_dashboard.py        SQLite → dashboard/index.html
│   └── run_all.py                一键串行执行以上四步
├── sql/
│   ├── 01_schema.sql             建表、索引、3 个视图
│   ├── 02_load_data.sql          装载说明与自检查询
│   ├── 03_kpi_overview.sql       全局 KPI、双引擎对比、订单结构
│   ├── 04_funnel.sql             三层漏斗、粉丝质量、敏感性、小组漏斗
│   ├── 05_channel_roi.sql        渠道明细与象限、象限汇总、平台、预算再分配
│   ├── 06_team_efficiency.sql    小组排名、集中度、TOP10、组间极差
│   ├── 07_commission.sql         提成总账、岗位、TOP10、档位校验
│   └── 08_trend.sql              日度明细、前后半程、环比、波动
├── .gitattributes                统一 LF 行尾
├── .gitignore
├── LICENSE                       MIT
└── README.md
```

---

## 快速开始

环境要求：**Python 3.9+**，无第三方依赖；任意现代浏览器。

```bash
# 1. 重建数据库、跑 SQL、做质量校验、生成看板（约 2 秒）
python scripts/run_all.py

# 2. 打开看板
#    直接双击 dashboard/index.html，或：
python -m http.server 8000
#    浏览器访问 http://localhost:8000/dashboard/index.html
```

分步执行：

```bash
python scripts/build_database.py    # data/raw/*.csv → data/sales.db
python scripts/run_analysis.py      # 执行 sql/03~08 → outputs/metrics.json
python scripts/verify.py            # 61 项检查 → outputs/quality_report.json、docs/数据质量报告.md
python scripts/build_dashboard.py   # 注入数据 → dashboard/index.html
```

- 每个脚本支持 `--help`；`build_database.py` 可用 `--db` / `--raw` 指定输入输出路径，`run_analysis.py` 可用 `--db` / `--out`。
- 仓库中**未提交** `data/sales.db`（`.gitignore` 已排除），首次运行会自动创建；`dashboard/index.html` 已提交，克隆后即可打开。

---

## 交付物一览

| 文件 | 内容 | 更新方式 |
|---|---|---|
| `dashboard/index.html` | 8 个分区、3 个筛选维度（日期区间 × 业务线 × 小组）全页联动的单文件看板；手写 SVG 图表，离线可用 | `build_dashboard.py` |
| `docs/分析报告.md` | 摘要 + 6 章分析 + 行动建议 + 口径局限 | 手工维护（数字取 `metrics.json`） |
| `docs/指标口径字典.md` | 每个指标的定义、公式、取值、SQL 来源、边界处理 | 手工维护 |
| `docs/数据字典.md` | 8 表 3 视图字段级说明、取值域 | 手工维护 |
| `docs/数据质量报告.md` | 61 项检查明细与 3 条口径提示 | `verify.py` 自动生成 |
| `outputs/metrics.json` | 25 个区块的结构化指标（看板与报告的统一数据源） | `run_analysis.py` |
| `powerbi/*` | 主题、度量值、M 脚本、建模与 4 页布局说明 | 手工维护 |

---

## 看板说明

- **八个分区**：01 全局筛选 → 02 核心指标 → 03 趋势走势 → 04 转化漏斗 → 05 渠道诊断 → 06 组织效能 → 07 商品结构 → 08 明细与行动。
- **交互**：日期起止、业务线（全部 / 前端 / 后端）、小组三个筛选项一处修改、全页联动；侧栏导航滚动高亮；支持打印 / 导出 PDF。
- **做法**：不使用 Chart.js 等外部库，所有图表为模板内手写 SVG；`build_dashboard.py` 只负责把 SQLite 的订单明细与「日期 × 渠道 × 员工」汇总的线索注入模板，聚合与渲染全部在浏览器完成。
- **设计细节**：配色变量、栅格、图表约定、空态处理、如何新增分区见 [`docs/看板设计说明.md`](docs/看板设计说明.md)。

---

## Power BI 资产

项目同时提供把看板落到 Power BI 所需的全部资产（不包含 `.pbix` 二进制，按说明 30 分钟内可复刻）：

1. 按 [`powerbi/power_query_m.md`](powerbi/power_query_m.md) 导入 8 张 CSV 与可选的提成明细；
2. 按 [`powerbi/建模说明.md`](powerbi/建模说明.md) 建 11 条单向关系、标记日期表、按 4 页布局排布视觉对象；
3. 视图 → 主题 → 浏览主题 → 导入 [`powerbi/theme.json`](powerbi/theme.json)；
4. 按 [`powerbi/dax_measures.md`](powerbi/dax_measures.md) 新建 `_指标` 表并录入度量值；
5. 按建模说明第 8 节的 12 项清单核对关键数字（如成交金额 2,275,517.22、综合 ROI 1.49、提成合计 336,934.59）。

---

## 数据质量

`python scripts/verify.py` 的输出（节选）：

- **61 项检查，61 项通过，0 项失败**：8 张表行数与主键、关键字段缺失、16 项一致性规则、10 项外键关联、14 项跨表金额对账。
- **14 项对账**覆盖：GMV、签收金额、退款金额、投放成本、线索 / 加粉 / 订单总数、GMV = 前端 + 后端、前端 GMV = 外部渠道产出、全口径成本 = 前端获客 + CH00 转单分摊、日汇总 = 总账、GMV − 退款 = 核算业绩、提成合计。
- **3 条口径提示**（不影响可用性）：① 线索表 `is_first_order` 标记 858 vs 订单表首购 856（前端 641 vs 639），漏斗以订单表为准；② 12 名员工有编制无产出（含 9 名零业绩销售专员），属数据事实；③ 金额为脱敏缩放口径，比率与结构保持真实。

完整报告见 [`docs/数据质量报告.md`](docs/数据质量报告.md)。

---

## 自定义与扩展

| 想做的事 | 改哪里 |
|---|---|
| 换一批数据 | 替换 `data/raw/*.csv`（列名、列顺序、UTF-8 编码不变）→ `python scripts/run_all.py` |
| 调整提成政策 | 改 `data/raw/dim_commission_rule.csv`（区间下界开、上界闭，档位不能重叠），重跑即可 |
| 新增一条分析查询 | 在 `sql/` 追加查询，并在 `scripts/run_analysis.py` 的 `PLAN` 中登记输出键 |
| 调整看板样式 / 增加分区 | 编辑 `dashboard/template.html` → `python scripts/build_dashboard.py`（说明见看板设计说明 5.4） |
| 调整校验规则 | 编辑 `scripts/verify.py` 的 `CHECKS` / `WARNINGS` |
| 改看板标题与周期文案 | `scripts/build_dashboard.py` 的 `meta` 字段（标题、周期由 `dim_date` 自动读取） |

---

## 许可与数据说明

- 代码与文档采用 [MIT License](LICENSE)。
- 数据为**脱敏后的合成业务数据**：员工姓名以工号替代、渠道与商品仅保留代号、不含任何客户个人信息；金额经过统一系数缩放，绝对体量不代表真实业务，比率、结构与相对关系保持真实业务特征。
- 分析结论仅基于 2026-03-01 ~ 2026-03-14 这 14 天，不构成对真实经营的预测或建议。
