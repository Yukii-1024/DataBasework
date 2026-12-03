# 无人机低空物流运营管理系统
1
数据库课程项目：Spring Boot 3.5、Thymeleaf、JdbcTemplate、MySQL 8.4。前后端同一项目，无需 Node.js。Java 源码目标版本为17。

## 业务边界

固定站点到站点配送，一张订单对应一个包裹；一个任务使用一架无人机、一条有向航线，可携带多张同起终点订单。飞行状态由人员模拟录入，不连接真实飞控、支付、天气或遥测服务。电量至少30%、距离不超过标称航程仅为课程调度规则，不构成真实飞行安全判断。

已提供登录和角色权限、基础资料、订单审核和取消、批量调度、任务撤销、起飞到达、签收与时间线、异常处置、维修、统计、账号管理和审计页面。

## 本机启动（Linux x86_64）

需要 Java 17 或更高版本、Maven、curl、tar，以及首次下载依赖时的网络连接。

```sh
bash scripts/start-local.sh
```

脚本在 `.runtime` 下载并启动独立 MySQL 8.4.7，监听 `127.0.0.1:3307`，不会修改系统数据库或使用 sudo；数据保存在 `.runtime/mysql-data`。首次下载数据库约63 MiB。然后编译应用、执行 Flyway 迁移、配置运行账号权限并启动网页。

访问 <http://127.0.0.1:8080>。修改网页端口可在启动前设置 `APP_PORT`。数据库端口3307需空闲。

演示账号：`admin`（管理员）、`dispatch`（调度员）、`operator`（运维）、`customer`、`customer2`（客户）。初始密码均为 `Drone@2026!`。可通过 `DEMO_PASSWORD` 修改首次创建时的密码；已存在账号不会被启动脚本重置。数据库只存 BCrypt 密码哈希。

默认演示模式会在登录页展示演示密码。仅用于本机虚构数据；任何共享部署前需修改数据库凭据和账号密码、关闭 `APP_DEMO`，并配置 HTTPS。`APP_DEMO=false` 只停止创建演示账号和展示密码，不会删除已有账号。

停止网页：在启动终端按 Ctrl+C。数据库保留运行；停止数据库：

```sh
LD_LIBRARY_PATH="$PWD/.runtime/lib" .runtime/mysql/bin/mysqladmin --defaults-extra-file="$PWD/.runtime/root.cnf" shutdown
```

再次运行启动脚本会保留已有数据。不要删除 `.runtime/mysql-data`，除非明确需要丢弃所有本地业务数据。

## 使用已有 MySQL

管理员先创建空库 `drone_logistics` 和迁移账号。迁移账号需拥有该库建表、视图、过程、触发器等权限；运行账号单独配置，参考 `scripts/runtime-grants.sql`，按实际连接来源修改账户的 host。

开启二进制日志的 MySQL 可能限制普通迁移账号创建触发器；应由数据库管理员审核迁移并执行，或在可信教学环境启用 `log_bin_trust_function_creators`。本地脚本只对项目独立实例启用此设置，不向运行账号授予系统管理权限。

配置环境变量：

- `DB_URL`：JDBC URL，包含库名；推荐配置 `connectionTimeZone=%2B08:00&forceConnectionTimeZoneToSession=true&characterEncoding=UTF-8`。应用统一使用北京时间；固定时区偏移无需预先加载 MySQL 时区表。
- `DB_MIGRATION_USER` / `DB_MIGRATION_PASSWORD`：数据库迁移账号。
- `DB_USER` / `DB_PASSWORD`：应用运行账号。
- `APP_HOST`：默认仅监听 `127.0.0.1`。
- `APP_PORT`：默认8080。
- `APP_DEMO` / `DEMO_PASSWORD`：演示模式和初始密码。

执行 `mvn -DskipTests package flyway:migrate`，在数据库中给运行账号授权后，运行 `java -jar target/drone-logistics-1.0.0.jar`。Flyway（数据库版本迁移工具）在启动时验证并应用尚未执行的版本脚本；已执行脚本不可直接修改，应追加新版本。

## 演示操作顺序

1. 用 `customer` 登录，选择“中心 → 东区”创建订单。
2. 用 `dispatch` 在订单详情审核通过。
3. 在任务调度中选航线、同向订单和起点站设备，确认计划时间并提交。
4. 任务详情确认起飞、确认到达并卸货。
5. 用原客户登录，确认签收；查询轨迹与历史分配。
6. 用管理员查看报表和审计。

补充流程：起飞前撤销任务会释放资源；延误需先处理后再继续操作；故障/货损进入异常状态并保持设备占用。处理故障需人工确认实际落地卸货地点和设备检查结果。未起飞任务只能在起点恢复；飞行异常可在本航线起点恢复待调度，或终点恢复待取件。故障设备必须完成维修后恢复。

任务完成与订单签收独立：到站卸货即释放无人机，客户取件后再签收。历史订单费率不会随航线调价改变；报表中的运费为已签收订单报价合计，不表示实际收款。

## 数据库结构与核心实现

- `src/main/resources/db/migration/V1__schema.sql`：13张业务表、外键、检查约束、索引、3个视图。
- `V2__workflow.sql`：4个事件/审计触发器、8个业务存储过程。
- `V3__seed.sql`：虚构站点、机型、无人机和双向航线；不伪造运输结果。
- `V4__performance_integrity.sql`：报表日期索引；同一任务仅一条未处理异常、同一设备仅一条未完成维修的唯一约束。
- `src/main/java/cn/edu/drone`：身份权限、页面控制器、基础资料事务和过程调用。
- `src/main/resources/templates`、`static`：中文后台页面与本地样式，无外部 CDN。
- `scripts/queries.sql`：课程综合查询示例。

核心订单和任务变更统一调用存储过程，过程自身管理事务，异常回滚后抛出业务错误。应用调用过程时不再嵌套 Spring 事务。角色与所有权同时在页面后端和业务过程中检查；基础资料由 Spring 事务更新。客户查询必须限定本人订单。

调度先锁设备，再按编号锁订单，并重新校验状态与载重。生成列唯一约束分别限制无人机同时存在一个有效任务、订单同时存在一个未释放分配。历史关联不会删除。发生死锁或锁等待超时会提示刷新重试，不做无条件自动重复提交。

应用账号没有订单、任务、事件等表的直接写权限，没有业务删除权限，也没有修改或删除审计日志的权限。基础资料写入仅允许后端授权功能；运行账号不用于人工业务操作。迁移账号与备份管理员账号不能交给普通用户。

## 备份和独立恢复

```sh
bash scripts/backup-local.sh
bash scripts/restore-local.sh .runtime/backups/具体备份文件.sql drone_restore_demo
```

备份包含数据、视图、存储过程、触发器和事件。恢复脚本只允许创建新的 `drone_restore_` 前缀数据库，目标已存在就拒绝，不覆盖业务库。备份包含用户密码哈希与收件信息，应妥善保管；`.runtime` 已排除出版本控制。

此处实现完整逻辑备份；生产级二进制日志增量恢复、异地备份和真实物流接入不在当前教学系统范围内。
