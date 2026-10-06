# Infrastructure QA with disposable accounts and data

The user authorized this default on2026-10-06: create fresh test accounts/data
in approved main/UAT targets, exercise the actual clients, and discard the
run-owned data afterwards. Preserve the task scope and all customer records.

Use the [backend operator and canonical runbook](https://github.com/ysbc1247/pharmacy_backend/blob/main/docs/operations/disposable-qa/README.md).
The owner checks fixed database OIDs/UAT generation, journals pre-write
baselines, seeds fresh BCrypt Admin/SalesRep identities, requires an independent
bounded watcher, and follows full owned foreign keys for atomic cleanup.
Credentials/journal stay outside Git in a private0700 directory; no passwords,
tokens or customer content in logs, screenshots, build artifacts or Notion.

Infrastructure acceptance must retain exact deployed source/client identity and
ordinary tester login. Create only fresh business objects, prefix synthetic
names with the run ID and record API-returned roots/correlation IDs. Preserve
role/tenant scope, loading/error/conflict/retry states and actual committed
effects. Never use a mock, export or browser request as native transport proof.

Register cleanup before testing. Log out/clear owned client sessions, stop only
the run-owned UAT session through its trusted bounded operator, preserve main
capacity, and invoke the exact journal's cleanup. It removes only temporary
UAT tester UUIDs and preserves concurrent legitimate additions. Record
committed absence and old-login/refresh/access rejection separately: row
cleanup does not immediately expire an issued access JWT. The private watcher
records its conservative expiry and failures; lost host/tunnel/login requires
recovery, not a completion claim. Notify the user immediately, keep the
journal, restore approved access and rerun cleanup against that same run.

Required external signature/email/file effects need an exact authorized
cleanup adapter; current signature-bearing cleanup stops without one. Keep
unavailable physical IME, PDF/print, native/store or other required observations
pending unless explicitly waived. Keep only sanitized acceptance/cleanup
reports after private credentials and temporary state have been removed.

No new cloud resources, permissions, local ports, clone refresh or customer
mutations are introduced by this documentation.
