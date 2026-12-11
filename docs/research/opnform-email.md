# OpnForm 的邮件怎么发

研究 ticket：[MoGHenry/compu21-forms#5](https://github.com/MoGHenry/compu21-forms/issues/5)，map [#2](https://github.com/MoGHenry/compu21-forms/issues/2)。查于 2026-12-11。前提照 map 的已定：公司 Cloudflare 账号开 Workers Paid，OpnForm 的 PHP 后端跑在 Containers 上，队列 `sync`，`register.sstnyc.com` 的 DNS 留在 SiteGround，另在 Cloudflare Registrar 买一个便宜域名当 zone。

只读调研：没注册任何服务，没发信，没改 DNS。代码引用指本仓 `origin/main`（c2df97ae）。

## 结论

1. **首选 SiteGround 邮箱的 SMTP**，发件人 `register@sstnyc.com` 这类 sstnyc.com 地址：不加钱，sstnyc.com 现有的 SPF、DKIM 已经覆盖 SiteGround 发出的信，**SiteGround 上不用加任何记录**；上限每小时 400 封（GoGeek 或 Cloud 套餐 800）。OpnForm 不改代码，只设 `MAIL_*` 环境变量。
2. **Cloudflare Email Sending 能用，但发件地址不能是 sstnyc.com**：它要求发件域名用 Cloudflare DNS，sstnyc.com 的 DNS 在 SiteGround；只能用那个便宜 zone 域名发信，学员会在发件人里看到它（与 map 的「学员看不到它」相冲）。Laravel 直接走它的 SMTP（465 端口，用户名 `api_token`），不用 Worker 绑定，不改代码。Paid 每月含 3,000 封，超出 $0.35/千封；仍是 Beta。
3. 第三方服务里 **Resend**（免费 3,000 封/月、100 封/天）和 **Amazon SES**（$0.10/千封，Laravel 驱动已装）最合适；它们都能以 sstnyc.com 或其子域名发信，但要在 SiteGround 加 DKIM 和退信子域名的记录，还要注册账号。
4. 两条可以叠：Laravel 有 `failover` 传输，主用 SiteGround、出错时换 Cloudflare（要改 `api/config/mail.php`，是本 fork 的一处改动）。
5. **要先在建设时实测的一件事**：容器能不能连出 SiteGround 的 465 端口。Cloudflare 文档说 `enableInternet: true` 时「其他端口的连接也直接出到 Internet」，但没写 SMTP 端口是否被限制；Workers 的 TCP socket 只明说封了 25 端口。

## OpnForm 会发哪些信

全部经 Laravel 的邮件系统，默认 mailer 由 `MAIL_MAILER` 决定（`api/config/mail.php:16`，缺省值 `ses`）。

| 信 | 何时发、发给谁 | 代码 | 我们用得到吗 |
|---|---|---|---|
| 表单提交通知（Email Notification 集成） | 每次提交，发给集成里 `send_to` 填的地址；`send_to` 支持提及表单字段，所以**给学员的确认信和给员工的通知信都是这一种**，各建一条集成 | `api/app/Integrations/Handlers/EmailIntegration.php`，`api/app/Integrations/Handlers/TracksEmailIntegration.php:89-92`，`api/app/Notifications/Forms/FormEmailNotification.php` | 是，主力 |
| 重设密码 | 员工点「忘记密码」 | `api/app/Models/User.php:269-272`，`api/app/Notifications/ResetPassword.php` | 是 |
| 邀请用户 | 邀请第二位员工进工作区 | `api/app/Models/UserInvite.php:91`，`api/app/Mail/UserInvitationEmail.php` | 一次 |
| 新建表单确认 | 每建一张表单，发给创建者（排队监听器，`sync` 下当场发） | `api/app/Listeners/Forms/FormCreationConfirmation.php:25` | 是，员工收 |
| 集成出错通知 | 某集成运行出错时发给表单创建者 | `api/app/Listeners/Forms/FormIntegrationsEventListener.php:19-23` | 偶尔 |
| 手机编辑链接 | 员工在后台点了才发 | `api/app/Http/Controllers/Forms/FormController.php:372-376` | 偶尔 |
| 封禁、解封用户 | 管理员操作 | `api/app/Service/UserActionService.php:37,72` | 基本不用 |
| License key、付款失败 | OpnForm 云端计费 | `api/app/Service/License/LicenseKeyService.php:133`，`api/app/Http/Controllers/Webhook/StripeController.php:173` | 不用（付款不在范围） |
| 邮箱验证 | 不会发：`User` 没实现 `MustVerifyEmail` | `api/app/Models/User.php:23` | 否 |

提交通知的细节，选服务时要看：

- 发件地址：自托管时若集成里填了 `sender_email` 就用它，否则用 `MAIL_FROM_ADDRESS`（`FormEmailNotification.php` 的 `getFromEmail()`）。所以每条集成的 `sender_email` 要留空或填所选服务允许的地址，否则服务会拒（Cloudflare 回 `550 5.7.1`，见下）。
- Reply-To：集成里的 `reply_to`（可提及字段），没填就是表单创建者的邮箱（`getReplyToEmail()`）。学员回信能回到员工邮箱，与发件地址无关。
- 附件：最多 3 个 PDF 模板，内嵌图片单张 ≤6 MB，附件合计 ≤15 MB（`FormEmailNotification.php:27-29`）。上传的证件照默认以签名链接出现在信里，勾了 `embed_uploaded_images` 才内嵌。
- 工作区级自定义 SMTP（Workspace Email Settings）是自托管 Enterprise 功能，要 license（`api/config/plans.php:155`，`docs/configuration/email-setup.mdx:17`）；我们不需要它，实例级 `MAIL_*` 就够（同文件 :20-22）。
- 自托管不受免费版「只能发给自己、一表一条集成」的限制（`EmailIntegration.php:44-46`）。
- 队列是 `sync`，所以学员点「提交」时这些信在同一个请求里同步发出，SMTP 往返的时间会加到提交的响应时间上；每位收件人有 try/catch，单封失败不会让提交失败（`TracksEmailIntegration.php:88-92`）。

**和 map 的一个冲突**：map 已定「集成……前端藏起入口」，但 OpnForm 的提交通知信本身就是一种集成（`api/resources/data/forms/integrations.json:2-9`，`"name": "Email Notification"`，section「Notifications」）。藏集成入口时要留下 Email Notification，否则员工配不了确认信和通知信。

## Laravel 支持哪些传输

本仓 Laravel 是 v12.77.0（`api/composer.lock`），PHP 依赖里已有 `symfony/mailer` 和 `aws/aws-sdk-php`。

Laravel 12 文档列的驱动：SMTP、Mailgun、Postmark、Resend、Amazon SES、`sendmail`，另有组合用的 `failover` 和 `roundrobin`（[Laravel 12 Mail](https://laravel.com/docs/12.x/mail)）。各要装的包：

| 驱动 | 要装的包 | 本仓现状 |
|---|---|---|
| `smtp` | 无（`symfony/mailer`） | 可用 |
| `ses` | `aws/aws-sdk-php` | 已装（`api/composer.json:18`） |
| `mailgun` | `symfony/mailgun-mailer`、`symfony/http-client` | 要加 |
| `postmark` | `symfony/postmark-mailer`、`symfony/http-client` | 要加 |
| `resend` | `resend/resend-php` | 要加，且 `config/mail.php` 没有 `resend` 这一项 |
| `failover` | 无 | 要在 `config/mail.php` 加一项 |

SMTP 的加密：OpnForm 的 `config/mail.php` 用的是旧键 `encryption`，Laravel 12 不读它；`MailManager::createSmtpTransport()` 在没配 `scheme` 时，端口 465 用 `smtps`（隐式 TLS），其他端口用 `smtp`，由 Symfony 自动升级 STARTTLS（[MailManager.php v12.77.0 第 189-209 行](https://github.com/laravel/framework/blob/v12.77.0/src/Illuminate/Mail/MailManager.php#L189-L209)）。所以设 `MAIL_PORT=465` 就够，`MAIL_ENCRYPTION` 不起作用。

## 路线一：SiteGround 邮箱的 SMTP

- **服务器**：SiteGround 不给固定主机名，要在 Site Tools > Email > Accounts > 该账号的 Actions > Mail Configuration 的 Manual Settings 页看；SMTP 端口 465（[SiteGround: How to configure my mail client](https://www.siteground.com/kb/how_to_configure_my_mail_client)，2025-06-02 更新）。
- **上限**：StartUp、GrowBig、Ecommerce、Coderick 套餐每个站点每小时最多 400 封，GoGeek 和 Cloud 800 封；一封最多 80 个收件人，每个收件人各算一封（[SiteGround: Acceptable use of email service](https://www.siteground.com/kb/acceptable-use-sitegrounds-email-service)，2026-11-20 更新）。该页没有提到「外部服务器经 SMTP 发信」或「事务邮件」的限制。
- **月费**：0，邮箱含在现有主机套餐里（套餐是哪档我不知道，见「要 Henry 回答的」）。
- **DNS**：不用加。2026-12-11 用 `dig` 查到 sstnyc.com 现状：
  - NS：`ns1.siteground.net`、`ns2.siteground.net`
  - SPF：`v=spf1 +a +mx +ip4:35.215.126.32 include:sstnyc.com.spf.auto.dnssmarthost.net ~all`
  - DKIM：`default._domainkey.sstnyc.com` 是指向 `dnssmarthost.net` 的 CNAME，最终有 `v=DKIM1; k=rsa; p=…`
  - DMARC：`v=DMARC1; p=none; aspf=r; adkim=r;`
  - MX：`mx10/20/30.antispam.mailspamprotection.com`

  SiteGround 默认给域名开 SPF 和 DKIM（[SiteGround: SPF, DKIM, DMARC](https://www.siteground.com/kb/configure-spf-dkim-dmarc-records)，2024-04-24 更新）；选择器 `default` 是上面 `dig` 查到的。从 SiteGround 邮箱发出的信由这两条覆盖。
- **Laravel 设置**：`MAIL_MAILER=smtp`、`MAIL_HOST=<Manual Settings 里的主机名>`、`MAIL_PORT=465`、`MAIL_USERNAME=register@sstnyc.com`、`MAIL_PASSWORD=<密钥，放 Cloudflare secret>`、`MAIL_FROM_ADDRESS=register@sstnyc.com`、`MAIL_FROM_NAME=…`。
- **风险**：
  - 容器出站到 465 未实测（见下节 Containers）。
  - 共享主机的发信 IP 信誉不归我们管；Valimail 的第三方文章说它没见过 SiteGround 自定义域名的信 SPF、DKIM 都对齐（二手，未核实）。上线前的冒烟测试应看一封真信的 `Authentication-Results`。
  - SMTP 往返加在提交请求上（队列 `sync`）。

## 路线二：Cloudflare Email Sending

- **能否从容器用**：能，走 SMTP，不必经 Worker 绑定。主机 `smtp.mx.cloudflare.net`，只有 465 端口隐式 TLS（不支持 587 STARTTLS 和 25 端口中继），AUTH `PLAIN`/`LOGIN`，用户名是字面量 `api_token`，密码是带 **Email Sending: Edit** 权限的 Cloudflare API token（[Cloudflare: Send via SMTP](https://developers.cloudflare.com/email-service/api/send-emails/smtp/)）。另有 REST API 和 Workers 的 `send_email` 绑定（[Limits](https://developers.cloudflare.com/email-service/platform/limits/)），但 Laravel 没有现成驱动，用它们要自己写传输或经 Worker 转发，没必要。
- **能否发给任意收件人**：Workers Paid 加上已接入的发件域名，可以发给任何人；Workers Free 只能发给账号里验证过的地址（[Pricing](https://developers.cloudflare.com/email-service/platform/pricing/)，[Limits](https://developers.cloudflare.com/email-service/platform/limits/)）。
- **发件地址能不能是 sstnyc.com：不能**。「You must be using Cloudflare DNS to use Email Service.」（[Get started: Send emails](https://developers.cloudflare.com/email-service/get-started/send-emails/)）；接入发件域名是「Choose a domain from your Cloudflare account」，由 Cloudflare 自己写 DNS 记录（[Domain configuration](https://developers.cloudflare.com/email-service/configuration/domains/)）；SMTP 的 `MAIL FROM` 用未接入域名会回 `550 5.7.1`（[Send via SMTP](https://developers.cloudflare.com/email-service/api/send-emails/smtp/)）。sstnyc.com 的 DNS 留在 SiteGround（map 已定），子域名单独成 zone 要 Enterprise（map「查到的事实」），所以只剩**那个便宜 zone 域名**（或它的子域名，[Subdomains](https://developers.cloudflare.com/email-service/configuration/subdomains/)）当发件域名。
- **月费**：Workers Paid 每月含 3,000 封，之后 $0.35/千封；硬退信也计数，API 入口就拒掉的（包括抑制名单）不计（[Pricing](https://developers.cloudflare.com/email-service/platform/pricing/)，2026-11-24）。
- **上限**：新账号每天有「保守的」配额，随信誉自动上调，文档不给数字；可填表申请提高。单封含附件 ≤25 MiB，收件人（to+cc+bcc）≤50。超日配额时 SMTP 回 `451 4.7.1`（[Limits](https://developers.cloudflare.com/email-service/platform/limits/)，2026-10-30）。
- **状态**：Email Sending 标着 Beta（[Email Service](https://developers.cloudflare.com/email-service/)）。
- **DNS**：都在 zone 域名上，Cloudflare 自动加，SiteGround 不用动：`cf-bounce.<域名>` 的三条 MX（`route1/2/3.mx.cloudflare.net`）和 SPF `v=spf1 include:_spf.mx.cloudflare.net ~all`，DKIM 在 `cf-bounce._domainkey.<域名>`，没有 DMARC 时加 `_dmarc.<域名>` 的 `v=DMARC1; p=reject;`（[Domain configuration](https://developers.cloudflare.com/email-service/configuration/domains/)）。
- **Laravel 设置**：`MAIL_MAILER=smtp`、`MAIL_HOST=smtp.mx.cloudflare.net`、`MAIL_PORT=465`、`MAIL_USERNAME=api_token`、`MAIL_PASSWORD=<API token，放 secret>`、`MAIL_FROM_ADDRESS=<某地址>@<zone 域名>`。Reply-To 可在每条集成里设成 sstnyc.com 的邮箱。

## 路线三：第三方发信服务

都要注册账号（本次没注册）；都能用 sstnyc.com 或它的子域名发信，记录加在 SiteGround。

| 服务 | 免费额度 | 最便宜付费 | Laravel | 来源 |
|---|---|---|---|---|
| Resend | 3,000 封/月，每天 100 封，3 个域名 | Pro $20/月 50,000 封，超出 $0.90/千封 | `resend` 驱动，要装 `resend/resend-php` | [Resend Pricing](https://resend.com/pricing) |
| Amazon SES | 新 AWS 客户最多 $200 Free Tier 抵扣额，6 个月内 | $0.10/千封，附件另 $0.12/GB | `ses` 驱动，SDK 已装 | [SES Pricing](https://aws.amazon.com/ses/pricing/) |
| Mailgun | 3,000 封/月，每天 100 封，1 个自定义域名 | Basic $15/月 10,000 封 | 要装 `symfony/mailgun-mailer` | [Mailgun Pricing](https://www.mailgun.com/pricing/) |
| Postmark | 100 封/月 | Basic $15/月 10,000 封，超出 $1.80/千封 | 要装 `symfony/postmark-mailer` | [Postmark Pricing](https://postmarkapp.com/pricing) |

- **SES 的沙箱**：新账号只能发给验证过的地址、24 小时 200 封、每秒 1 封；申请生产权限后 AWS 在 96 小时内初次答复（[SES: Request production access](https://docs.aws.amazon.com/ses/latest/dg/request-production-access.html)）。
- **Resend 的 DNS**：要加 DKIM 的 TXT 和 SPF 的 TXT、MX（或 CNAME），值以它控制台 Records 页生成的为准；Return-Path 默认是 `send.<域名>`；建议用子域名（如 `updates.example.com`）隔离信誉（[Resend: Add domain](https://resend.com/docs/dashboard/domains/add-domain)，[Resend: Domains](https://resend.com/docs/dashboard/domains/introduction)）。在 SiteGround 加的就是这几条，不改现有的根域名 SPF。
- 免费档的「每天 100 封」：报名高峰日（每次提交至少 2 封：学员确认 + 员工通知）可能顶到。

## Containers 能不能连出去

- `Container` 类默认允许出站 Internet（`enableInternet` 除非设成 `false`）；用 `ctx.container.start()` 时要显式传 `enableInternet: true`（[Migrate to Durable Object Container API](https://developers.cloudflare.com/containers/guides/migrate-to-durable-object-container-api/)）。
- 「While `enableInternet` is `true`, all other connections reach the Internet directly, including connections on other ports.」出站拦截只管 HTTP/HTTPS（[Handle outbound traffic](https://developers.cloudflare.com/containers/configuration/outbound-traffic/)，2026-11-09）。
- 文档没提容器封 SMTP 端口；Workers 的 TCP socket 只明说默认不能连 25 端口，且不能连 Cloudflare 自己的 IP 段（[TCP sockets](https://developers.cloudflare.com/workers/runtime-apis/tcp-sockets/)）。这条只约束 Worker，不约束容器里的 PHP 进程，但从容器连 `smtp.mx.cloudflare.net` 是否算「Cloudflare IP 段」文档没说。
- 结论：465 端口理论上通，**要在第一次部署时实测**两条路（SiteGround 465、Cloudflare SMTP 465）各一封。

## 发件地址的选择

| 地址 | 走哪条路 | SiteGround 要加的记录 | 学员看到 |
|---|---|---|---|
| `register@sstnyc.com`（新建的 SiteGround 邮箱） | SiteGround SMTP | 无 | sstnyc.com |
| `no-reply@<子域名>.sstnyc.com` 或 sstnyc.com 本身 | Resend / SES 等 | 该服务的 DKIM、退信子域名的 SPF/MX | sstnyc.com |
| `no-reply@<zone 域名>` | Cloudflare Email Sending | 无（记录在 Cloudflare） | 那个 zone 域名 |

三种都可以在每条集成里把 Reply-To 设成员工常用邮箱。sstnyc.com 的 DMARC 是 `p=none`，宽松对齐；即使将来改严，第一、二种也能对齐（DKIM 用 sstnyc.com 或其子域名签）。

## 要 Henry 回答的

1. sstnyc.com 在 SiteGround 是哪档套餐（决定每小时 400 还是 800 封），能不能新建一个 `register@sstnyc.com` 邮箱。
2. 每月大约多少次提交（Jotform 的数字），用来判断免费档「每天 100 封」够不够、Cloudflare 的 3,000 封/月够不够。
3. 发件人出现 zone 域名能不能接受；不能的话 Cloudflare Email Sending 只能当 failover 或不用。
4. 藏「集成」入口时保留 Email Notification（与 map 已定的一条相冲，需要确认）。
