# Notion Task Release Contract

## Decision and scope

A leading `<notion-task>` command with named QA identifiers is one implementation, merge, and release batch. The 2026-10-01 user instruction extends completion beyond merged code: after every named job and task is implemented, validated, and merged, deliver TestFlight, UAT, and production through the existing protected release paths. A second release request is unnecessary. Ordinary source/design proof authorization remains limited to proof gathering.

The previous command excluded native store submission and allowed ending at release invocation. Those rules left delivery unfinished. Releasing after each shard would publish partial work and duplicate native builds, so the batch has one final cross-repository release barrier.

## Final merge barrier

Inventory all named issues, jobs, repositories, PR stacks, and acceptance rows. Implement and validate each milestone, merge every in-scope stack tip to base with immediate-parent targets and full head-SHA guards, then record each repository's final `origin/main` SHA. Defer manual release dispatch until the whole batch is merged. Existing automatic main delivery may run as repository stacks integrate; verify the final artifact for each repository after the barrier, never count an intermediate deployment as the batch's delivery.

## Release ownership and order

1. Production backend and web: verify final-main CI and the existing backend `deploy-ecs.yml`, frontend `deploy-amplify.yml`, and mobile production OTA `deploy-eas.yml` results. Record exact source SHA, backend image digest, web artifact, and OTA group/runtime. Use existing manual triggers only where automatic delivery did not run; do not invent a deployment route.
2. UAT backend: publish the final backend main through `publish-uat.yml`, record its scanned image digest, and use infrastructure's trusted-main `uat-operations.yml` to start the existing verified generation with its bounded stop schedule. If schema changes are required, use the dedicated stopped-generation migration path first. Release authorization does not authorize an implicit production clone/refresh, generation promotion, copied-user changes, or destructive data cleanup.
3. UAT web: dispatch frontend `deploy-uat.yml` from final main and verify the hosted `release.json` source SHA, `uat` environment, and exact `https://uat-api.pharm-note.com` API. Verify UAT API readiness, restricted-role/database/generation isolation, tester admission, and the scheduled stop.
4. Main iOS/TestFlight and production App Store: invoke mobile's canonical `npm run release:ios` exactly once for the batch, from a clean checkout of final main. Keep quota-aware cloud/local selection, source/archive verification, signing, version reservation, one upload, and protected App Store workflow. Use the exact uploaded build for TestFlight and App Review with automatic release after approval; do not build separately for main TestFlight. A user instruction limiting delivery to TestFlight takes precedence and selects `--testflight-only`.
5. Separate UAT TestFlight: dispatch mobile `deploy-uat.yml` from final main with `action=build-and-submit`. Preserve the separate UAT app/project/bundle/API/runtime/storage and tester group. Verify exact build linkage, Apple processing, and internal tester availability. UAT never enters the main App Review path.

Run existing quota, security, configuration, signing, and protected-environment gates. Do not bypass a required check or protection, change billing, replace an active review, mutate credentials, or retry an ambiguous build/upload automatically. Reuse confirmed build/run identifiers for deliberate recovery rather than creating duplicates.

## Completion evidence

Maintain per-channel rows for source SHA, artifact/version/build/runtime, workflow/run ID, live status, verification time, and blocker. Monitor dispatched work through its actual outcome. A started command, successful upload, green CI, simulator capture, or submitted review does not prove the next stage.

Keep implementation, merge, production API/web/OTA, UAT API/web, main TestFlight, separate UAT TestFlight, App Review, and public App Store availability separate. Report Apple review as pending until Apple confirms approval and public release; report protected-environment approval, unavailable quota/credentials, failed jobs, or missing required evidence as concrete blockers. Do not mark a required release row complete or claim the whole batch delivered while it is pending or blocked. Do not require physical installation evidence unless the acceptance contract calls for it.

Update each tracker issue to `완료` / `통과` only after its required implementation and acceptance evidence pass. Keep the batch release ledger open until all requested channels are verified. Append PR/merge/artifact provenance and current pending or failed release rows to the tracker; never replace observed status with an intended outcome.
