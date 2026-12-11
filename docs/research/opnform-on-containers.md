# OpnForm 在 Cloudflare Containers 上具体怎么跑

> 回答 [#4](https://github.com/MoGHenry/compu21-forms/issues/4)，map 是 [#2](https://github.com/MoGHenry/compu21-forms/issues/2)。2026-12-11 读的资料；只读文档和本仓代码，没有部署、没有建任何 Cloudflare 资源。文中「估计」的数字都要在 [#6](https://github.com/MoGHenry/compu21-forms/issues/6)（在公司账号上跑通原版）里实测。
>
> 引用记号：`[CF-…]`、`[Neon-…]`、`[Laravel-…]` 见文末「来源」；本仓代码直接写路径（相对仓库根，基于 `origin/main` c2df97ae）。

## 结论一览

1. **一个镜像、一个容器实例。** 镜像里用 supervisord 同时跑 nginx、php-fpm（Laravel）和 Node（Nuxt SSR），nginx 沿用 `docker/nginx.conf` 的分流规则（`/api`、`/open`、`/forms/assets` 等进 PHP，其余进 Nuxt），只把上游地址改成 `127.0.0.1`。Worker 不做路径分流，只把所有请求原样转给这个容器的 80 端口。
2. **调度策略用 `durable_object`（beta）**，Worker 用 Durable Object Container API（`this.ctx.container`）；`default` 策略和 `@cloudflare/containers` 的 `Container` 类都已标为 deprecated。[CF-sched] [CF-migrate]
3. **实例大小：先用 `basic`（1/4 vCPU、1 GiB、4 GB 盘）跑 #6，量内存峰值和冷启动；不够就上 custom（例如 0.5 vCPU / 2 GiB）或 `standard-1`（1/2 vCPU、4 GiB）。** 按「每月醒着约 200 小时」估，容器费用 basic 约 $2、standard-1 约 $8，另加 Workers Paid 的 $5。
4. **冷启动：Cloudflare 说镜像本身「常在 1–3 秒」，但 OpnForm 原版的 entrypoint 每次启动都要跑迁移、生成密钥、清缓存再建缓存，再加上 Neon 休眠后唤醒**，估计十几到几十秒；要改 entrypoint，把迁移和能预建的缓存挪到部署时。[CF-faq]
5. **定时任务：Worker 的 Cron Trigger 每天一次（`0 0 * * *` UTC）叫醒容器，用 `exec()` 在容器里跑 `php artisan schedule:run`**；那一刻 daily、hourly、每 15 分钟的任务全部到期，一次跑完。
6. **队列 `sync`：表单照常能收，但通知邮件在学员提交的那个请求里同步发**，SMTP 慢学员就等；访客国家统计记成 `Unknown`（我们本来就关）；AI 模板生成会 503（不用）。
7. **文件走 R2 的 S3 API，浏览器用预签名 URL 直接 PUT 到 R2**，不经过容器；R2 桶要配 CORS。OpnForm 签名时带 `x-amz-acl`，R2 文档写 PutObject 不支持这个头，**要在 #6 里实测上传能否成功**。
8. **磁盘是临时的**：容器一睡，本地文件、文件缓存、session、本地生成的 Passport 密钥全部丢失；所以文件必须在 R2，缓存丢了无所谓，Passport 密钥要么用环境变量给，要么不启用 OAuth。[CF-faq]

---

## 1. 镜像和进程：一个还是两个

### OpnForm 原版怎么拆

`docker-compose.yml` 有 7 个服务：`api`（php-fpm）、`api-worker`（`php artisan queue:work`）、`api-country-worker`（`queue:work --queue=form-view-country`）、`api-scheduler`（`php artisan schedule:work`）、`ui`（Nuxt，`node ./server/index.mjs`，3000 端口）、`redis`、`db`（postgres:16），前面一个 `ingress`（nginx）做同源分流。`api`、`api-worker`、`api-scheduler` 都用同一个 `jhumanj/opnform-api` 镜像，由 `docker/php-fpm-entrypoint` 按命令判断角色。

- 后端镜像 `docker/Dockerfile.api`：`php:8.3.37-fpm-alpine`，扩展 pdo_pgsql、gd、zip、bcmath、pcntl、redis，CMD `php-fpm`（9000 端口，FastCGI，自己不讲 HTTP）。
- 前端镜像 `docker/Dockerfile.client`：`node:24.22.1-alpine`，只拷 Nuxt 的 `.output/`，CMD `node ./server/index.mjs`。
- 分流 `docker/nginx.conf`：`/` 和 `/api/_nuxt_icon/` 代理到 Nuxt；`~/(api|open|local/temp|forms/assets)/` 走 PHP，并把 `/api` 前缀去掉再交给 Laravel（`map $request_uri $api_uri`）；`/oauth/(authorize|register|token)`、`/.well-known/oauth-*` 和 `/mcp` 的非 HTML 请求也进 PHP。

OpnForm 自己的云版本另有一套 `deploy/scaleway/`：一个 Debian 镜像里用 supervisord 同时跑 php-fpm 和 nginx（`supervisor-api.conf`），用 `APP_ROLE` 切换 api / jobs / scheduler / migrate 角色（`deploy/scaleway/entrypoint.sh`）。这说明「一个镜像里 nginx + php-fpm」是上游自己在用的做法。

### 为什么选一个镜像

php-fpm 只讲 FastCGI，Worker 只能发 HTTP（`getTcpPort(port).fetch()`），所以 PHP 前面必须有 nginx（或换 FrankenPHP/Octane，属于改后端，不选）。[CF-api]

| | 一个镜像（推荐） | 两个镜像（API、UI 各一个 Container 类） |
|---|---|---|
| 分流 | nginx 在容器内，`docker/nginx.conf` 几乎原样用 | Worker 里重写 nginx 的全部路径规则（`/api` 去前缀、`/open`、`/forms/assets`、`/mcp`、OAuth…），和上游一起维护 |
| Nuxt SSR 调 API | `NUXT_PRIVATE_API_BASE=http://127.0.0.1/api`，容器内回环 | 要绕公网回到 Worker 再进 API 容器 |
| 冷启动 | 一次 | 两次，可能先后串行 |
| 费用 | 一份内存、一份磁盘 | 两份，按实例的预配内存计费 [CF-pricing] |
| 进程管理 | 需要 supervisord（参照 `deploy/scaleway/supervisor-api.conf`）加一个 Node 程序 | 各自单进程 |

Nuxt 能不能不进容器、直接跑在 Workers 上？`client/nuxt.config.ts` 用 `@nuxt/content` 的 `sqliteConnector: 'native'`、依赖 `better-sqlite3`（原生模块），部署目标是 Node（`nitro.awsAmplify`），要改前端构建才能上 Workers；不在这张 ticket 的范围，先不选。

### 容器里跑什么

| 进程 | 来源 | 备注 |
|---|---|---|
| nginx（80 端口） | `docker/nginx.conf`，上游改成 `127.0.0.1:9000`、`127.0.0.1:3000` | Worker 转发到这里 |
| php-fpm | `docker/Dockerfile.api` 的运行层 | `PHP_MEMORY_LIMIT` 原版默认 1G（`docker/php-fpm-entrypoint`），小实例上要调低 |
| node（Nuxt SSR，3000 端口） | `docker/Dockerfile.client` 的 `.output/` | |
| ~~queue:work~~ | — | `QUEUE_CONNECTION=sync`，不跑 |
| ~~schedule:work~~ | — | 由 Cron Trigger 触发 `schedule:run`，不跑常驻调度 |
| ~~redis、postgres~~ | — | 缓存用 file，数据库用 Neon |

镜像要 `linux/amd64`，镜像大小上限等于实例磁盘（basic 4 GB）。部署时 `wrangler deploy` 要本机有 Docker 来构建并推送镜像。[CF-arch] [CF-limits] [CF-start]

## 2. Worker 怎么接到容器

Worker 收到所有请求 → 用 Durable Object 绑定取一个固定名字的实例（例如 `getByName("opnform")`）→ DO 里 `this.ctx.container` 负责启动、就绪检查、转发。容器只能经它的 DO 访问，不直接暴露给公网。[CF-concepts] [CF-arch]

要点（都来自 [CF-api]、[CF-sched]、[CF-migrate]）：

- `ctx.container.start({ image: ctx.container.images.base, instance: "basic", enableInternet: true, env: {...} })`。**`enableInternet` 默认 `false`**（旧 `Container` 类默认 `true`），我们要连 Neon（TCP 5432）、R2 的 S3 端点、SMTP，所以必须设 `true`。[CF-api] [CF-migrate] [CF-outbound]
- `start()` 不等应用就绪，`running` 为真时进程未必能接请求；要自己写就绪检查（例如轮询 `getTcpPort(80).fetch("http://container/up")`），并让并发请求共用同一个启动 promise。[CF-sched] [CF-arch] [CF-stateless]
- 转发：`ctx.container.getTcpPort(80).fetch(request)`。
- 休眠：`setInactivityTimeout(ms)`，DO 不再收请求后过这么久停容器；不设就是「DO 一空闲很快就停」。每次 `start()` 后设，DO 重建（例如部署后）时在构造函数里再设一次。[CF-api]
- 镜像更新：`durable_object` 策略下运行中的实例不参与滚动更新，要我们的 Worker 代码比较运行中镜像和配置里的镜像，自己停掉重启。[CF-sched] [CF-arch]
- Worker 转发时要**覆盖**（不是追加）`X-Forwarded-For` 为 `CF-Connecting-IP`，并设 `X-Forwarded-Proto: https`、`X-Forwarded-Host`。原因：OpnForm 的公共上传按 IP 限流（`PUBLIC_UPLOADS_RATE_LIMIT_PER_MINUTE` 默认 30），不传真 IP 所有学员会共用一个限额；而 `App\Http\Middleware\TrustProxies` 在 `TRUSTED_PROXIES` 未设时只信任 `X-Forwarded-Proto`（`api/app/Http/Middleware/TrustProxies.php`、`docs/configuration/environment-variables.mdx`）。容器只能从 DO 进来，所以设 `TRUSTED_PROXIES=*` 是安全的，前提是 Worker 自己写这些头。
- 上传大小：经过 Worker 的请求体上限由域名所在 zone 的套餐决定，Free/Pro 是 100 MB。[CF-wlimits] 学员的证件照走预签名 URL 直传 R2（见第 6 节），不经过 Worker。
- 带容器的 Worker 不生成 Preview URL（Containers 的 Worker 实现了 Durable Object）。[CF-faq]

## 3. 实例大小和月费

### 可选的实例

| 类型 | vCPU | 内存 | 磁盘 |
|---|---|---|---|
| lite | 1/16 | 256 MiB | 2 GB |
| basic | 1/4 | 1 GiB | 4 GB |
| standard-1 | 1/2 | 4 GiB | 8 GB |
| standard-2 | 1 | 6 GiB | 12 GB |

[CF-limits]。`durable_object` 策略下也能给 custom 大小，最小 1/16 vCPU、256 MiB、2 GB。[CF-limits] [CF-sched]（注意：同一篇 Scheduling Policy 的旧索引片段写过「runtime 不接受 `basic`」，现行页面已把 `basic` 列入可用名单；若 #6 里 `basic` 被拒，用等价的 custom `{ vcpu: 0.25, memoryMib: 1024, diskMb: 4000 }`。）

### 内存够不够（估计，待 #6 实测）

- Nuxt SSR 的 Node 进程、php-fpm 的若干 worker、nginx 同时在 1 GiB 里。原版 `PHP_MEMORY_LIMIT` 是 1G（单个请求的上限），在 basic 上要降到 256M 左右，并把 php-fpm 的 `pm.max_children` 调小，否则峰值可能 OOM；容器没有 swap，OOM 后要 DO 重新启动它。[CF-faq]
- CPU 是更可能的瓶颈：1/4 vCPU 跑 Laravel 启动加 Nuxt SSR，冷启动和首屏会慢。

### 计价

Workers Paid（$5/月）含：内存 25 GiB-小时、CPU 375 vCPU-分钟、磁盘 200 GB-小时；超出部分内存 $0.0000025/GiB-秒、CPU $0.000020/vCPU-秒、磁盘 $0.00000007/GB-秒。**内存和磁盘按预配量、醒着就算；CPU 按实际使用。** 睡着不计费。按 10 ms 计。[CF-pricing]

换算：内存 $0.009/GiB-小时，CPU $0.072/vCPU-小时，磁盘 $0.000252/GB-小时。

下表假设醒着时 CPU 平均用到预配的 10%（估计），不含 $5 月费：

| 每月醒着 | basic | custom 0.5 vCPU / 2 GiB / 4 GB | standard-1 |
|---|---|---|---|
| 60 小时（每天约 2 小时） | ≈ $0.33 | ≈ $0.86 | ≈ $2.01 |
| 200 小时（工作日白天大多醒着） | ≈ $1.73 | ≈ $3.80 | ≈ $7.60 |
| 730 小时（从不睡） | ≈ $7.90 | ≈ $15.79 | ≈ $29.66 |

醒着的时长由流量和 `setInactivityTimeout` 共同决定：每个请求都把「再醒 N 分钟」往后推。超时设 10 分钟、学员白天零星来填，实际大概在 200 小时那一行。另有：容器出站流量北美/欧洲每月含 1 TB，之后 $0.025/GB，「容器到 R2 的流量也按这个算」[CF-pricing]；Worker 和 DO 的请求另计，量很小。容器日志 2026-12-01 起按 Observability 计价。[CF-faq]

## 4. 冷启动和休眠

- Cloudflare：冷启动「常在 1–3 秒」，取决于镜像大小和 entrypoint 做的事。[CF-faq] [CF-arch]
- 磁盘临时：容器睡后再起，是从镜像来的全新磁盘。[CF-faq]
- Cloudflare 不保证实例运行多久，主机维护会发 `SIGTERM` 后停掉。[CF-faq] [CF-arch]
- 原版 `docker/php-fpm-entrypoint` 的 api 角色每次启动依次跑：`storage:link`、`wait_for_db`（循环 `migrate:status`）、`migrate --force`、`telemetry:initialize-instance`、Passport 密钥生成（`passport:keys --force`，在没有环境变量给密钥时）、`optimize:clear`、`optimize`。每条都是一次完整的 Laravel 启动；再加 Neon 从休眠唤醒（「几百毫秒」）[Neon-stz] 和 Node 启动。**估计在 1/4 vCPU 上合计十几到几十秒**，这是 #6 要量的数字。
- 建议在我们自己的 entrypoint 里：迁移改成部署步骤（部署后用 `exec()` 跑一次 `php artisan migrate --force`）；`route:cache`、`view:cache`、`event:cache` 在构建镜像时做；只把依赖环境变量的 `config:cache` 留在启动时（`deploy/scaleway/entrypoint.sh` 就是这么分的）；`PASSPORT_PRIVATE_KEY`/`PASSPORT_PUBLIC_KEY` 用密钥给，免得每次生成。
- Neon Free 的库 5 分钟无活动就挂起，不能关；下次查询几百毫秒内恢复。[Neon-stz] [Neon-plans]

## 5. 定时任务和队列：没有常驻进程怎么办

### OpnForm 的定时任务

`api/app/Console/Kernel.php`：

| 命令 | 频率 | 作用 |
|---|---|---|
| `forms:database-cleanup` | hourly | 数据库清理 |
| `forms:purge-expired-submissions` | hourly | 按表单的保留期删提交 |
| `forms:retry-pending-submission-file-deletions` | everyFifteenMinutes | 重试删除已删提交的文件 |
| `forms:integration-events-cleanup` | daily（00:00，`config/app.php` 时区 UTC） | 清理集成事件记录 |
| `agent-drafts:purge-expired` | hourly | AI 草稿清理（我们不用 AI） |
| `app:scheduler-status --mode=record` | everyMinute（仅 self-hosted） | 给 compose 健康检查用，我们用不到 |
| `telemetry:ping` | hourly（仅 self-hosted） | 遥测，`OPNFORM_TELEMETRY_DISABLED=true` 后不发 |

`withoutOverlapping` 靠缓存锁 [Laravel-sched]，用 file 缓存时单容器内有效。

### 怎么触发

Laravel 的做法是每分钟跑一次 `php artisan schedule:run`，它按「当前时间」判断哪些任务到期。[Laravel-sched] 没有常驻进程时：

1. Worker 配 Cron Trigger（UTC 执行 [CF-cron]），`scheduled()` 里调同一个 DO 的方法。
2. DO 方法：容器没在跑就 `start()` 并等就绪（`exec()` **不会**启动已停的容器，只会等正在启动的）[CF-api]，然后 `ctx.container.exec(["php", "artisan", "schedule:run", "--no-interaction"], { cwd: "/usr/share/nginx/html", env })`，等它结束。
3. `exec()` 起的进程**不继承** `start()` 的环境变量（只有 `PATH`）[CF-api] [CF-env]：要么把同一份 `env` 再传给 `exec()`，要么依赖启动时已经 `config:cache` 好的配置——缓存后 Laravel 不再读 env，而 `api/app` 和 `api/routes` 里没有直接调用 `env()` 的地方（`grep` 过）[Laravel-config]。稳妥起见两者都做。
4. 频率建议**每天一次，`0 0 * * *`**：00:00 UTC 时 daily、hourly、每 15 分钟的任务都到期，一次 `schedule:run` 全跑。每次触发都会叫醒容器并唤醒 Neon，按小时触发等于每天多醒 24 次（每次至少一个休眠超时），按 15 分钟触发等于容器几乎不睡。
5. 限制：Cron Trigger 每次最长 15 分钟墙钟时间；间隔 ≥1 小时的触发 CPU 上限 15 分钟（大部分时间在等容器，不算 Worker CPU）。[CF-wlimits] [CF-sched-handler]

### 队列 `sync` 影响什么

`config/queue.php` 默认就是 `sync`；`sync` 驱动在当前进程里立刻执行任务，不需要 worker。[Laravel-queues] 逐个看会派任务的地方：

| 功能 | 用 `sync` 后 | 依据 |
|---|---|---|
| 学员提交表单 | `StoreFormSubmissionJob` 原本对普通表单是 `dispatch()` 异步，`sync` 下在请求里执行；接着 `FormSubmitted` 事件的监听器 `NotifyFormSubmission`（`ShouldQueue`）也同步执行，**通知邮件和确认邮件在学员的提交请求里发**，SMTP 慢学员就等着 | `PublicFormController.php` 的 `answer()`、`EventServiceProvider.php`、`NotifyFormSubmission.php` |
| 邮件发送失败 | 异常被 `AbstractIntegrationHandler` 捕获，记成集成事件 `error` 并写日志，**不会让提交失败**；但没有队列重试 | `api/app/Integrations/Handlers/AbstractIntegrationHandler.php` |
| 访客国家 | `ResolveFormViewCountry` 遇到 `sync` 直接记 `Unknown`；我们本来就设 `IP_LOCATION_PROVIDER=none` | `api/app/Jobs/Form/ResolveFormViewCountry.php`、环境变量文档 |
| 导出 CSV | ≤1000 条本来就同步；>1000 条的「异步导出」在 `sync` 下会在请求里跑完 | `FormExportService::SYNC_EXPORT_THRESHOLD = 1000`、`FormSubmissionController::export()` |
| 忘记密码邮件 | 代码专门判断 `sync`，改用 `dispatchAfterResponse`，响应后再发 | `api/app/Http/Controllers/Auth/ForgotPasswordController.php` |
| 后台生成模板（AI） | 直接 503「需要后台队列」；我们不用 | `api/app/Service/Admin/AdminOperations.php` |
| 删除提交的文件 | `DeletePendingSubmissionFile` 在请求里执行；失败的由每天的 `schedule:run` 重试 | `StageFormSubmissionFileDeletions.php`、`RetryPendingSubmissionFileDeletions.php` |

可选的改进（不改决定，只记下）：Laravel 12 有 `deferred` 和 `background` 队列连接，任务在响应发出之后才在同一进程（或新起的 PHP 进程）里执行，学员不用等邮件。[Laravel-queues] OpnForm 的 `config/queue.php` 没有这两个连接，要加几行配置，而且代码里有几处判断 `driver === 'sync'`，要一起看。

## 6. 文件：R2 的 S3 API

### OpnForm 怎么存文件

- `config/filesystems.php`：默认盘 `FILESYSTEM_DRIVER`（`local`/`s3`）。`s3` 盘读 `S3_*`，没有时回退 `AWS_*`：`S3_ACCESS_KEY_ID`、`S3_SECRET_ACCESS_KEY`、`S3_REGION`、`S3_BUCKET`、`S3_URL`、`S3_ENDPOINT`（回退 `AWS_ENDPOINT`）、`S3_USE_PATH_STYLE_ENDPOINT`（**默认 `true`**，即 path-style）。
- 磁盘是临时的，所以必须 `FILESYSTEM_DRIVER=s3`；`local` 盘上的上传会随容器休眠丢失。[CF-faq]
- `s3` 模式下前端（`client/lib/file-uploads.js`）先请求 `POST /api/vapor/signed-storage-url`，后端（`SignedStorageUrlController`）对 `tmp/<uuid>` 生成 5 分钟有效的预签名 `PUT` URL，浏览器**直接 PUT 到 R2**，文件不经过 Worker 和容器。
- 后台下载附件时，`s3` 模式下重定向到 1 分钟有效的预签名 GET URL（`FormSubmissionController`）。

### R2 侧要配的

| 项 | 值 | 来源 |
|---|---|---|
| 端点 | `S3_ENDPOINT=https://<ACCOUNT_ID>.r2.cloudflarestorage.com` | [R2-s3] |
| 区域 | `S3_REGION=auto`（`us-east-1` 或空值也会当成 `auto`） | [R2-s3] |
| path-style | `S3_USE_PATH_STYLE_ENDPOINT=true`（OpnForm 默认就是） | 本仓 `config/filesystems.php`；R2 预签名示例里的 path-style URL 形如 `${R2_URL}/my-bucket/key` [R2-presign] |
| 凭证 | R2 的 API token 生成的 Access Key ID / Secret（只授这个桶的读写） | [R2-s3] |
| CORS | 浏览器用预签名 URL 跨域 PUT，必须配；`AllowedOrigins` 写 `https://register.sstnyc.com`（#6 时加 workers.dev 地址），`AllowedMethods` 至少 `PUT`、`GET`，`AllowedHeaders` 要包含签名里带的 `Content-Type`、`x-amz-acl` 等 | [R2-cors] |
| 生命周期 | 给 `tmp/` 前缀加规则（例如 1 天后删），清掉学员上传了却没交表的文件 | [R2-lifecycle] |
| 自定义域名 | 预签名 URL 只能用 `r2.cloudflarestorage.com` 域名，不能用自定义域名 | [R2-presign] |

### 要实测的风险：`x-amz-acl`

`SignedStorageUrlController::createCommand()` 给 `putObject` 带了 `'ACL' => $request->input('visibility') ?: 'private'`，签出来的请求头含 `x-amz-acl: private`，浏览器要原样发。R2 的 S3 兼容表把 PutObject 的 `x-amz-acl` 标为不支持（❌）。[R2-s3] 文档没写不支持的头是被忽略还是报错，**#6 上传一张图就能知道**；若报错，要在我们的 fork 里去掉 ACL（只动这一个控制器）。

费用：R2 免费额度每月 10 GB-月存储、100 万次 A 类、1000 万次 B 类操作，出网免费。[R2-pricing]

## 7. Neon

- OpnForm 的 `config/database.php` 的 `pgsql` 连接读 **`DATABASE_URL`**（不是 Neon 指南里 Laravel 13 骨架的 `DB_URL`），`sslmode` 写死 `prefer`、`schema` 写死 `public`。Neon 的 Laravel 指南说 URL 里的 `sslmode=require` 会覆盖配置里的值。[Neon-laravel] 所以设 `DB_CONNECTION=pgsql` 和 `DATABASE_URL=postgresql://<user>:<password>@<endpoint>.<region>.aws.neon.tech/<db>?sslmode=require`。
- **用直连（不带 `-pooler`）**：Neon 的池化是 PgBouncer 事务模式，不支持 `SET`，迁移应走直连；Laravel 每个连接会执行 `SET search_path`（保持 `public` 无害）。[Neon-pool] [Neon-laravel] 我们只有一个容器、几个 php-fpm 子进程，0.25 CU 的 `max_connections` 是 112，远够。[Neon-laravel]
- SNI：Neon 靠 TLS 的 SNI 识别 endpoint，要 libpq ≥ 14。[Neon-errors] Alpine 当前的 libpq 远高于此，#6 连得上即可确认。
- 休眠：Free 套餐 5 分钟无活动挂起，不能关；恢复几百毫秒。[Neon-stz]
- Free 额度（每个项目）：100 CU-小时/月（0.25 CU 可跑 400 小时）、1 GB 存储、5 GB 出网；时间点恢复 6 小时；只有 1 个手动快照、**没有定时备份**。[Neon-plans] 这和 map 里「Neon 怎么备份」那条未定项直接相关。
- 冷启动时原版 entrypoint 用循环 `migrate:status` 等库就绪（`wait_for_db`），会顺带唤醒 Neon。

## 8. 环境变量清单

放法：非密钥写在 wrangler 配置的 `vars`；密钥用 Worker Secrets（`wrangler secret put`）或 Secrets Store。DO 启动容器时把它们拼进 `start({ env })`。[CF-envsec] [CF-faq] 单个变量（名+值）≤16,000 字节，总计 ≤640,000 字节——Passport 的 PEM 私钥放得下。[CF-limits]

### Laravel（`api/`）

| 变量 | 值 | 密钥 |
|---|---|---|
| `APP_ENV` | `production` | |
| `APP_DEBUG` | `false` | |
| `APP_KEY` | `base64:…`（`php artisan key:generate --show`） | **是** |
| `APP_URL`、`FRONT_URL` | `https://register.sstnyc.com`（#6 用 workers.dev 地址） | |
| `SELF_HOSTED` | `true`（默认） | |
| `LOG_CHANNEL` | `stderr` 或 `errorlog`，进 Containers 日志 | |
| `DB_CONNECTION` | `pgsql` | |
| `DATABASE_URL` | Neon 直连串，带 `?sslmode=require` | **是**（含密码） |
| `FILESYSTEM_DRIVER` | `s3` | |
| `S3_ENDPOINT` | `https://<ACCOUNT_ID>.r2.cloudflarestorage.com` | |
| `S3_REGION` | `auto` | |
| `S3_BUCKET` | 桶名 | |
| `S3_USE_PATH_STYLE_ENDPOINT` | `true` | |
| `S3_ACCESS_KEY_ID` | R2 token 的 Access Key ID | **是** |
| `S3_SECRET_ACCESS_KEY` | R2 token 的 Secret | **是** |
| `CACHE_DRIVER` | `file`（丢了无所谓；没有 cache 表的迁移，用 `database` 要加迁移） | |
| `SESSION_DRIVER` | `file` | |
| `QUEUE_CONNECTION` | `sync` | |
| `JWT_SECRET` | 随机串 | **是** |
| `JWT_TTL` | `1440`（默认） | |
| `FRONT_API_SECRET` | 随机串，与 `NUXT_API_SECRET` 相同 | **是** |
| `TRUSTED_PROXIES` | `*`（见第 2 节，前提是 Worker 覆盖转发头） | |
| `MAIL_MAILER`、`MAIL_HOST`、`MAIL_PORT`、`MAIL_ENCRYPTION`、`MAIL_FROM_ADDRESS`、`MAIL_FROM_NAME` | 由 [#5](https://github.com/MoGHenry/compu21-forms/issues/5) 定 | |
| `MAIL_USERNAME`、`MAIL_PASSWORD` | 由 #5 定 | **是** |
| `OPNFORM_TELEMETRY_DISABLED` | `true` | |
| `IP_LOCATION_PROVIDER` | `none` | |
| `MCP_ENABLED` | `false`（默认） | |
| `OAUTH_ENABLED` | `false`（只给 MCP 用；关掉后仍建议给 Passport 密钥或改 entrypoint 跳过生成） | |
| `PASSPORT_PRIVATE_KEY`、`PASSPORT_PUBLIC_KEY` | 若保留 OAuth，必须成对给 | 私钥**是** |
| `SHOW_OFFICIAL_TEMPLATES` | `false` | |
| `PHP_MEMORY_LIMIT` | `256M`（basic 上） | |
| `PHP_UPLOAD_MAX_FILESIZE`、`PHP_POST_MAX_SIZE` | 直传 R2 时用不到，留默认 | |
| `H_CAPTCHA_SECRET_KEY` / `RE_CAPTCHA_SECRET_KEY` | 若启用验证码 | **是** |

来源：`api/.env.example`、`api/.env.docker`、`docs/configuration/environment-variables.mdx`、`config/filesystems.php`、`config/database.php`、`config/queue.php`、`config/cache.php`、`config/session.php`、`docker/php-fpm-entrypoint`。

### Nuxt（`client/`）

| 变量 | 值 | 密钥 |
|---|---|---|
| `NUXT_PUBLIC_APP_URL` | `https://register.sstnyc.com` | |
| `NUXT_PUBLIC_API_BASE` | `https://register.sstnyc.com/api` | |
| `NUXT_PRIVATE_API_BASE` | `http://127.0.0.1/api`（容器内回环到 nginx） | |
| `NUXT_API_SECRET` | 同 `FRONT_API_SECRET` | **是** |
| `NUXT_PUBLIC_ENV` | `production` | |
| `NUXT_PUBLIC_SELF_HOSTED_NAME`、`…_LOGO_URL`、`…_PRIVACY_POLICY_URL`、`…_TERMS_URL` | 学校的名字、logo、链接 | |
| `NUXT_PUBLIC_ROOT_REDIRECT_URL` | 例如 `https://sstnyc.com`，根路径和未知页跳走 | |
| `NUXT_PUBLIC_H_CAPTCHA_SITE_KEY` / `NUXT_PUBLIC_RE_CAPTCHA_SITE_KEY` | 若启用验证码 | |

来源：`client/.env.example`、`client/.env.docker`、`client/runtimeConfig.js`、`docs/configuration/environment-variables.mdx`。

### 容器运行时自带

`CLOUDFLARE_APPLICATION_ID`、`CLOUDFLARE_COUNTRY_A2`、`CLOUDFLARE_LOCATION`、`CLOUDFLARE_REGION`、`CLOUDFLARE_DURABLE_OBJECT_ID`。[CF-env]

## 9. 在 Containers 上不能用或要绕开的

| 项 | 原因 | 处理 |
|---|---|---|
| 本地磁盘存文件、Passport 密钥、session、文件缓存 | 磁盘临时，睡后全新 [CF-faq] | 文件进 R2；密钥用环境变量；缓存和 session 丢了可接受（员工可能偶尔要重新登录？JWT 登录不依赖 session，待 #6 确认） |
| `queue:work`、`schedule:work` 常驻进程 | 容器会睡，没有常驻 | `sync` + Cron Trigger（第 5 节） |
| Redis | 不跑 | `CACHE_DRIVER=file`、`SESSION_DRIVER=file`、`QUEUE_CONNECTION=sync` |
| 多实例、自动扩缩 | 没有内置自动扩缩；`durable_object` 策略不支持 `max_instances` [CF-faq] [CF-sched] | 只用一个命名实例，文件缓存和限流计数才一致 |
| 每次启动跑迁移 | 冷启动慢 | 迁移挪到部署步骤 |
| `x-amz-acl` 预签名上传 | R2 不支持该头 [R2-s3] | #6 实测，必要时去掉 |
| 访客国家统计 | `sync` 下记 `Unknown` | 我们本来就关 |
| AI 模板生成 | `sync` 下 503 | 不用 |
| Preview URL | 带容器的 Worker 不生成 [CF-faq] | 预发环境另起一个 Worker 名，或只用 workers.dev |
| 主机维护停机 | 不保证运行时长，会收 `SIGTERM` [CF-faq] | 请求失败时由 DO 重启；学员那次可能要重交 |

## 需要 Henry 定的

1. **邮件同步发送可以接受吗？** `sync` 下学员点「提交」要等通知和确认邮件发完才看到成功页。可接受就不动；不接受，可以加 Laravel 的 `deferred` 连接（响应后再发），要改 OpnForm 的 `config/queue.php` 几行，偏离「后端不动」。
2. **定时任务每天一次够不够？** 按天跑意味着「按保留期删提交」「重试删文件」最多晚一天；换来容器和 Neon 不被每小时叫醒。
3. **Neon Free 没有定时备份**（只有 6 小时时间点恢复和 1 个手动快照），这条接到 map 的「Neon 和 R2 怎么备份」。

## 来源

Cloudflare（2026-12-11 读，`developers.cloudflare.com/<path>/index.md`）：

- [CF-limits] Containers · Limits and Instance Types — https://developers.cloudflare.com/containers/platform/limits/
- [CF-pricing] Containers · Pricing — https://developers.cloudflare.com/containers/platform/pricing/
- [CF-faq] Containers · FAQ（冷启动、磁盘、OOM、运行时长、日志、Preview URL）— https://developers.cloudflare.com/containers/faq/
- [CF-arch] Containers · Lifecycle of a Container — https://developers.cloudflare.com/containers/concepts/architecture/
- [CF-concepts] Containers · Container Fundamentals — https://developers.cloudflare.com/containers/concepts/
- [CF-sched] Containers · Scheduling Policies — https://developers.cloudflare.com/containers/configuration/scheduling-policy/
- [CF-api] Containers · Durable Object Container API（`start`、`exec`、`setInactivityTimeout`、`getTcpPort`）— https://developers.cloudflare.com/containers/api/durable-object-container/
- [CF-migrate] Migrate from the Container class to the Durable Object Container API — https://developers.cloudflare.com/containers/guides/migrate-to-durable-object-container-api/
- [CF-stateless] Containers · Stateless instances（就绪检查示例）— https://developers.cloudflare.com/containers/examples/stateless/
- [CF-outbound] Containers · Handle outbound traffic — https://developers.cloudflare.com/containers/configuration/outbound-traffic/
- [CF-env] Containers · Environment Variables — https://developers.cloudflare.com/containers/configuration/environment-variables/
- [CF-envsec] Containers · Environment variables and secrets — https://developers.cloudflare.com/containers/examples/env-vars-and-secrets/
- [CF-start] Containers · Get started（部署需本机 Docker）— https://developers.cloudflare.com/containers/get-started/
- [CF-cron] Workers · Cron Triggers — https://developers.cloudflare.com/workers/configuration/cron-triggers/
- [CF-sched-handler] Workers · Scheduled handler — https://developers.cloudflare.com/workers/runtime-apis/handlers/scheduled/
- [CF-wlimits] Workers · Limits（请求体、Cron 时长与 CPU）— https://developers.cloudflare.com/workers/platform/limits/
- [R2-s3] R2 · S3 API compatibility — https://developers.cloudflare.com/r2/api/s3/api/
- [R2-presign] R2 · Presigned URLs — https://developers.cloudflare.com/r2/api/s3/presigned-urls/
- [R2-cors] R2 · CORS — https://developers.cloudflare.com/r2/buckets/cors/
- [R2-lifecycle] R2 · Object lifecycles — https://developers.cloudflare.com/r2/buckets/object-lifecycles/
- [R2-pricing] R2 · Pricing — https://developers.cloudflare.com/r2/pricing/

Neon（2026-12-11 读，`neon.com/docs/<path>.md`）：

- [Neon-laravel] Connect Laravel to Neon — https://neon.com/docs/guides/laravel
- [Neon-pool] Connection pooling — https://neon.com/docs/connect/connection-pooling
- [Neon-errors] Connection errors（SNI）— https://neon.com/docs/connect/connection-errors
- [Neon-stz] Scale to Zero — https://neon.com/docs/introduction/scale-to-zero
- [Neon-plans] Plans — https://neon.com/docs/introduction/plans

Laravel 12.x（`laravel/docs` 仓库 12.x 分支；本仓锁定 `laravel/framework` v12.77.0）：

- [Laravel-sched] Task Scheduling — https://laravel.com/docs/12.x/scheduling
- [Laravel-queues] Queues（`sync`、`deferred`、`background`）— https://laravel.com/docs/12.x/queues
- [Laravel-config] Configuration（`config:cache` 后不再读 `.env`）— https://laravel.com/docs/12.x/configuration
