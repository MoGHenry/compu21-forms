# Robots.txt Reference

## Crawl vs Index

Robots.txt controls **crawling**, not **indexing**. To keep a page out of Google's search results, use `noindex` meta tags or the `X-Robots-Tag` HTTP header — never robots.txt alone.

**Blocked-but-linked URLs can still be indexed.** If another site links to a URL you've disallowed, Google may index the URL anyway — without a description, because Googlebot never read the page. The fix is to allow crawl AND add `noindex` on the page, then let Google recrawl.

**Crawlability prerequisite for `noindex`.** For `noindex` to work, Googlebot MUST be able to crawl the page. Blocking via robots.txt prevents Googlebot from ever seeing the `noindex` directive. For non-HTML files (PDFs, images, videos), use the `X-Robots-Tag: noindex` HTTP header instead of a meta tag.

**CMS exception.** If your site runs on a CMS (Wix, Blogger, Shopify, etc.), you may not need to — or be able to — edit robots.txt directly; these platforms typically expose a search-settings UI that manages crawling for you.

## File-Type Behavior

Robots.txt behaves differently depending on what type of file you're trying to control:

| File type | What robots.txt CAN do | What it CANNOT do |
|-----------|------------------------|-------------------|
| Web page (HTML, PDF, non-media text) | Manage crawl traffic, reduce server load | Prevent indexing — URL may still appear via external links, without a description |
| Media file (image, video, audio) | Prevent appearance in Google Search results | Stop other sites from linking to or embedding the file |
| Resource file (CSS, JS, image used in rendering) | Block crawl IF absence won't affect page understanding | Should not be blocked if Google needs it to render the page correctly |

**Image-bot specificity:** `User-agent: Googlebot-Image` blocks images from Google Images only. `User-agent: Googlebot` (without `-Image`) removes images from ALL Google surfaces, including web-search image thumbnails.

## Directives

| Directive | Use | Notes |
|-----------|-----|-------|
| `User-agent: *` | All bots | Group consecutive user-agent lines before rules |
| `Disallow: /path/` | Block crawl path | `/admin/` is safer than `/admin` for directories |
| `Allow: /path/` | Override a broader block | Supported by Google, Bing, most major crawlers |
| `Sitemap: https://example.com/sitemap.xml` | Declare XML sitemap | Absolute URL; multiple lines allowed |
| `Crawl-delay: 10` | Slow some crawlers | Googlebot ignores it; use Search Console for Google |

## Rule Precedence & Pattern Matching

**When rules conflict**, Google applies the **most-specific rule** (by path length). If two rules tie on specificity, **Allow beats Disallow** (least-restrictive wins). Example: with `Disallow: /products/` and `Allow: /products/featured`, the URL `/products/featured/item-1` is allowed.

**Wildcards:**

| Pattern | Meaning |
|---------|---------|
| `*` | Matches zero or more characters |
| `$` | Anchors the rule to the end of the URL |

**Gotcha:** trailing `*` is silently ignored — `/fish*` is identical to `/fish`. Use `$` for exact-match (e.g., `/fish$` matches only `/fish`, not `/fishing`). Paths are case-sensitive — `/Admin/` and `/admin/` are different rules.

## Common User Agents

`Googlebot`, `Googlebot-Image`, `Bingbot`, `DuckDuckBot`, `OAI-SearchBot`, `GPTBot`, `ChatGPT-User`, `ClaudeBot`, `anthropic-ai`, `PerplexityBot`, `Perplexity-User`, `CCBot`, `Google-Extended`.

## AI Crawler Patterns (2026)

robots.txt must now make explicit decisions about AI engines. Block AI training and broad dataset crawlers while allowing search indexing and selected AI retrieval bots:

```txt
User-agent: GPTBot
User-agent: ClaudeBot
User-agent: anthropic-ai
User-agent: CCBot
User-agent: Google-Extended
Disallow: /

User-agent: OAI-SearchBot
Disallow:

User-agent: ChatGPT-User
Disallow:

User-agent: PerplexityBot
User-agent: Perplexity-User
Disallow:

User-agent: Googlebot
Disallow:

User-agent: Bingbot
Disallow:

Sitemap: https://example.com/sitemap.xml
```

**Three stances:**
- **Default-open** — allow everything; only block training-specific bots (`GPTBot`, `Google-Extended`, `CCBot`, `anthropic-ai`).
- **Default-closed** — block `User-agent: *`, then explicitly allow `Googlebot`, `Bingbot`, `DuckDuckBot`, and any required commercial crawlers.
- **Split** — block training, allow retrieval. The template above is the split pattern. Recommended for most sites that want AI search visibility (ChatGPT, Perplexity citations) without contributing to model training.

## SEO-Critical Configs

| Scenario | Starter rules |
|----------|---------------|
| Parameter crawl waste | `Disallow: /*?` then `Allow: /?` only if homepage/search needs it |
| Ecommerce | Block account/cart/checkout/admin, parameter filters/sort/search; allow `/products/` |
| WordPress | Block `/wp-admin/`, allow `/wp-admin/admin-ajax.php`, allow uploads, block feeds/search/trackbacks when needed |
| Staging | `Disallow: /` plus noindex/auth; remove via Search Console if indexed |
| Local business / brochure site | `User-agent: *` + empty `Disallow:` + `Sitemap:` line — keep simple |

## Common Mistakes

| Mistake | Risk | Fix |
|---------|------|-----|
| Blocking CSS/JS | Google cannot render pages | Allow asset paths explicitly |
| Relative sitemap URL | May not parse | Use absolute sitemap URL |
| Spaces before colons | Invalid syntax | `User-agent: Googlebot` |
| Missing trailing slash | Over-blocks similar paths | Use `/admin/` for directory only |
| Using robots.txt for de-indexing | URL can still be indexed if linked | Use `noindex` meta/header instead |
| Case mismatch | Paths are case-sensitive | Cover real URL variants |
| Cloudflare edge override | Worker/page rules may rewrite robots.txt response | Verify the live `/robots.txt` response matches the source file |
| Trailing wildcard like `/fish*` | Assumed precision; trailing `*` is ignored — no effect | Drop the `*`, or use `$` for exact-match (`/fish$`) |
| Putting `noindex` inside robots.txt | Unsupported by Google; silently ignored | Use `noindex` meta tag (HTML) or `X-Robots-Tag` header (non-HTML) |
| `Disallow:` + `noindex` on same page | Googlebot never crawls, never sees `noindex`; URL may stay indexed via external links | Allow crawl; rely on `noindex` alone for de-indexing |
| Non-UTF-8 encoding | Characters silently dropped; rules may break without warning | Save as UTF-8 (no BOM); verify in Search Console robots.txt Tester |

## File Requirements

- HTTP 200 response
- Plain text, UTF-8 encoding (enforced silently — non-UTF-8 chars may be dropped without warning)
- Located at `/robots.txt` (root), lowercase filename
- Under 500 KiB (content beyond the limit is ignored)
- HTTP status handling: 2xx normal; 3xx follows ≤5 redirects (else treated as 404); 4xx = no file (full-allow); 5xx = Google pauses crawl ~12h and caches last-good version up to 30 days
- Not a security control — respectable crawlers obey, others may ignore robots.txt entirely; use password protection or auth for private data
- Tested in Google Search Console robots.txt Tester

## Monitoring

- **Monthly:** accessibility, blocked URLs, crawl stats in Search Console.
- **Quarterly:** review blocked paths, private sections, AI crawler list changes.
- **After migrations:** retest URL structures and sitemap references.

## Emergency Fixes

If the site is accidentally blocked:
1. Change to `User-agent: *` + empty `Disallow:` + `Sitemap:` line
2. Deploy
3. Test in Search Console robots.txt Tester
4. Request recrawl on priority URLs

If CSS/JS is blocked: add explicit `Allow:` rules for asset paths and re-render key URLs in the URL Inspection tool.

## Source

Merged from `technical-seo-checker/references/robots-txt-reference.md` and `llm-crawler-handling.md` (skill by aaron-he-zhu, 4.2K installs as of 2026-05). Conceptual framing — crawl vs index, file-type behavior, rule precedence, wildcard semantics, status-code handling, and `noindex` interactions — aligned with Google Search Central, the authoritative source:

- Introduction to robots.txt — https://developers.google.com/search/docs/crawling-indexing/robots/intro
- Formal spec (How Google interprets robots.txt) — https://developers.google.com/search/docs/crawling-indexing/robots/robots_txt
- Block indexing (`noindex`) — https://developers.google.com/search/docs/crawling-indexing/block-indexing
