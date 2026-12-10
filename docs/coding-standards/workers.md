# Coding standards: Worker code

Judgement calls for code this fork runs in a Worker: the deploy Worker in front of OpnForm's container, its Cron Trigger and anything else under `deploy/`. The rules a check enforces are in [checks.md](checks.md). The entries came from `MoGHenry/compu21-web`'s standards on 2026-12-10; their sources point there.

### A response waits for every write it reports as done

`await` the work a response depends on: an enrollment, a ledger entry, a saved form, a webhook's record. `ctx.waitUntil()` takes the work a response does not report, such as a cache write or a log line; it runs after the response is sent, for at most 30 seconds. Work in `waitUntil()` can fail or run out of time after the user has been told it worked.

Source: [Cloudflare, Workers best practices L297–303](https://github.com/cloudflare/cloudflare-docs/blob/ec32a21c71d1aa8747ef270e180ef0d31e5231f6/src/content/docs/workers/best-practices/workers-best-practices.mdx?plain=1#L297-L303), [L769–779](https://github.com/cloudflare/cloudflare-docs/blob/ec32a21c71d1aa8747ef270e180ef0d31e5231f6/src/content/docs/workers/best-practices/workers-best-practices.mdx?plain=1#L769-L779).

### Module scope holds only what belongs to no request

A Worker reuses its isolate across requests, so whatever a module keeps at its top level is shared by every request the isolate serves. A `const` Map, array or object that one request writes into leaks to the next request as surely as a variable does. Per-request data travels in arguments: `event.locals` in SvelteKit, the context in Hono. The planned exception is the legacy module's Google access token: it belongs to the service account, not to a request, and ADR 0102 reuses it for the hour it is valid.

Source: [Cloudflare, Workers best practices L721–725](https://github.com/cloudflare/cloudflare-docs/blob/ec32a21c71d1aa8747ef270e180ef0d31e5231f6/src/content/docs/workers/best-practices/workers-best-practices.mdx?plain=1#L721-L725); ADR 0102 [L26](https://github.com/MoGHenry/compu21-web/blob/main/docs/adr/0102-technology-stack.md#legacy-seams-one-thin-rest-module).

### A request body has a size limit before it is read whole

A Worker has 128 MB of memory, and buffering a large body crashes it. Each endpoint that reads a whole body, a form post or a JSON payload, sets a maximum for it and enforces that before reading. A photo on its way to Firebase Storage streams through the Worker instead of being buffered.

Source: [Cloudflare, Workers best practices L225–231](https://github.com/cloudflare/cloudflare-docs/blob/ec32a21c71d1aa8747ef270e180ef0d31e5231f6/src/content/docs/workers/best-practices/workers-best-practices.mdx?plain=1#L225-L231); ADR 0102 [L26](https://github.com/MoGHenry/compu21-web/blob/main/docs/adr/0102-technology-stack.md#legacy-seams-one-thin-rest-module).

### A secret is compared in constant time

`===` returns sooner the earlier two strings differ, which lets an attacker guess a secret a piece at a time. Webhook signatures, shared keys and tokens are compared with `crypto.subtle.timingSafeEqual()`: hash both values to a fixed size first, and compare in full even when the lengths differ.

Source: [Cloudflare, Workers best practices L856–880](https://github.com/cloudflare/cloudflare-docs/blob/ec32a21c71d1aa8747ef270e180ef0d31e5231f6/src/content/docs/workers/best-practices/workers-best-practices.mdx?plain=1#L856-L880).

### A Workers-runtime test sets the env values it relies on

The Vitest groups that run in the Workers runtime take env from `wrangler.jsonc`, and from a `.dev.vars` beside it or, failing that, `.env` and `.env.local`. Those files are each developer's own, and `.dev.vars.example` sets `SITE_ORIGIN`, so a test that relies on a value from `wrangler.jsonc` can pass on one machine and fail on the next. A test sets each value it relies on: around a direct call, with `withEnv` from `cloudflare:workers`; for a request through the built Worker's default export, which `withEnv` does not reach, in its group's `miniflare.bindings` in `vite.config.ts`.

What happened in compu21-web: in #72, the first test that `siteOrigin()` throws relied on the empty `SITE_ORIGIN` in `wrangler.jsonc`, and failed beside a `.dev.vars` that set it as `.dev.vars.example` does; and a request through the built Worker, with `withEnv` around it, still got the 500 of an empty origin.

Source: [#72's resolution](https://github.com/MoGHenry/compu21-web/issues/72#issuecomment-6507858310) and its pull request, [#89](https://github.com/MoGHenry/compu21-web/pull/89); Henry's choice at the /retro of 2026-10-29, in the pull request that added this entry.
