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
cleanup adapter; signature-bearing cleanup stops without the reviewed backend
`scripts/qa_signature_objects.py` and `QaSignatureCleanup` worker. Keep
unavailable physical IME, PDF/print, native/store or other required observations
pending unless explicitly waived. Keep only sanitized acceptance/cleanup
reports after private credentials and temporary state have been removed.

## Narrow signature-maintenance exception

The user authorized synthetic main/UAT fixtures and their complete removal.
Encrypted signatures require removal alongside database records, including
older versions whose pointer normal editing cleared. The backend coordinator
holds the shared PostgreSQL maintenance lock and all owned row locks while a
bounded standalone worker removes only authenticated files under exact owned
Visit UUID directories. The worker has no HTTP server, migration or product API.

This maintenance exception allows separate
`pharmnote-prototype-qa-signature-main` and
`pharmnote-prototype-qa-signature-uat` Fargate task definitions and transient
tasks through the existing approved operator profile. It does not authorize
new IAM grants, EFS mounts, DB roles, ports or customer mutations. Reuse existing
execution/runtime roles and network; use only an immutable deployed main image
with a completed zero-high/critical scan and the reviewed worker class.
Main must remain stable at desired/running/pending 1/1/0. UAT must be verified
stopped at 0/0/0 with the exact generation, using its own DB runtime credentials,
encryption key and EFS access point. Main uses `/backend` with UID/GID10001;
UAT uses `/uat/<generation>` with UID/GID10002. Both appear inside their isolated
task at `/var/lib/pharmnote/private-data`; never cross-mount them.

Journal the exact launch request and idempotency token privately before
`RunTask`; reconcile unknown launches read-only before any retry or stop.
Stop only the recorded task after verifying task definition and `startedBy`.
Retain the journal on unavailable/ambiguous status, missing proof, expired
idempotency window, or file/database failure. Require all-file validation before
deletion, live DB row fences, independent post-commit directory absence and
confirmed worker termination. Report blocked cleanup immediately with its
exact recorded task/run and remedy; never disable constraints or discard state.

Clone/start/stop and migration operations remain exclusively on trusted-main
`uat-operations.yml` in `prototype-apply`, sharing workflow concurrency and the
PostgreSQL maintenance lock. This exception does not permit direct ECS service
capacity changes or circumvent the protected lifecycle operator. Preflight the
deployed adapter and exact runtime isolation before the first signed fixture.
The backend's [signature cleanup implementation](https://github.com/ysbc1247/pharmacy_backend/blob/main/docs/implementations/qa-signature-cleanup/README.md)
records its protocol, alternatives, validation and recovery limits. Local tests
do not prove that a cloud file was removed.
