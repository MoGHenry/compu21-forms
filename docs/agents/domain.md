# Domain docs

本仓有一份术语表、一处 ADR。所有技能都按这份文件读写它们。

|        | 本仓                                     |
| ------ | ---------------------------------------- |
| 术语表 | `CONTEXT.md`：业务词和 coding 词都在这里 |
| ADR    | `docs/adr/`：从 0001 起编号              |

本仓是 OpnForm 的 fork（上游 `OpnForm/OpnForm`）；学校网站和报名业务的背景在 `MoGHenry/compu21-web`，那边的术语表本仓不写。

## 读

开工前读 `CONTEXT.md`，再读和手上这块相关的 ADR。哪个文件还不存在，就跳过它，不用提。OpnForm 自己的概念（Form、Submission、Workspace 等）以它的代码和 `.cursor/rules/opnform-overview.mdc` 为准，不另抄进术语表。

## 哪个词写哪

- **业务词**：员工、学员会说的，比如「报名表」「提交」。写在 `CONTEXT.md` 的正文。
- **coding 词**：只在本仓的代码里才有的，比如部署 Worker 里的概念。也写在正文。
- 和 OpnForm 里同名却意思不同的词，写明两边的差别。

词条写它是什么，可以带上代码里用的名字；文件路径留在代码里。格式见 `domain-modeling` 技能的 `CONTEXT-FORMAT.md`。`CONTEXT.md` 在定下第一个词时再建。

## 用术语表里的词

输出里提到领域概念时（issue 标题、重构提议、假设、测试名），用术语表里的词。术语表里找不到的概念，按上面「哪个词写哪」补上。

## ADR 冲突要说出来

输出和已有 ADR 冲突时，明说出来：

> _和 ADR-0001（部署在 Cloudflare Containers）冲突，但值得重开，因为……_
