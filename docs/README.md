# Documentation

- [Export response metadata](implementations/export-response-metadata/README.md) — authorized browser access to server-authored UTF-8 download filenames.

- [Permanent UAT retirement](implementations/uat-retirement/README.md) — current main-only 0.5 vCPU / 2 GiB runtime, retained data, blocked UAT lifecycle and deployment evidence.

- [Disposable QA accounts and data](operations/disposable-qa/README.md) — private synthetic testers, ownership, cleanup and credential rejection.

- [Notion task release contract](architecture/notion-task-release/README.md) — final-batch production, UAT, TestFlight and Apple delivery ownership and verification.

- [UAT platform operations](implementations/uat-platform/README.md): isolated operator, snapshot parity, role cutover, bounded start/stop, recovery and retained-generation rollback; includes the dated live acceptance record and aggregate evidence.

- [UAT environment implementation plan](architecture/uat-environment/README.md): design for the exact logical clone on the existing RDS, on-demand isolated API, UAT subdomain, separate TestFlight app, cost model, dependency stacks, and acceptance gates; deployed results are in the implementation record.

- [Prototype platform architecture](architecture/prototype-platform/README.md): low-cost service choices, trust boundaries, ECR delivery, `pharm-note.com` plus `dapharm.pharm-note.com` Route 53/ACM boundaries, and deliberate omissions.
- [Complete infrastructure topology](architecture/infrastructure-topology/README.md) ([한국어](architecture/infrastructure-topology/README.ko.md)): Mermaid views of runtime/data flow, VPC and security boundaries, bootstrap/deployment identity, DNS/TLS, and the full Terraform resource inventory.
- [PharmNote domain plan](implementations/pharmnote-domain/README.md): applied apex/API evidence, the planned Dapharm company hostname, Route 53 versus registrar ownership, annual cost, and the explicit apply boundary.
- [Invitation email platform](implementations/invitation-email-platform/README.md): SES identity and authentication DNS, least-privilege ECS delivery, conditional runtime values, CORS compatibility, validation, and production proof boundaries.
- [Optional SMTP invitation operations](operations/invitation-smtp/README.md): private Gmail app-password provisioning, exact Standard SSM references, review-only plan, ordered service cutover, acceptance and rollback. Preparation does not establish delivery.
- [QA-55 invitation delivery remediation](operations/invitation-delivery/README.md): read-only sandbox/IAM diagnosis, operator preflight, approval-ready remediation choices and an unsubmitted production-access request draft.
- [Prototype deployment runbook](implementations/prototype-deployment/README.md): bootstrap, validation, protected environments, domain activation, deployment order, verification, rollback, and teardown controls.
- [Infrastructure cost ledger](operations/infrastructure-costs/README.md) ([한국어](operations/infrastructure-costs/README.ko.md)): dated AWS unit prices, idle and active scenarios, RDS upgrade costs, Route 53/domain/ACM lifecycle, variable-cost formulas, and mandatory change history.
- [Private RDS access](operations/rds-access/README.md): exact local connection settings and the ECS Exec/Session Manager tunnel workflow that keeps PostgreSQL private.
- [Teammate private RDS setup](operations/rds-access/teammate/README.md): first-time GitHub clone, MFA enrollment, temporary AWS login, and database-client steps for the invited operator.

- [CI scheduling](architecture/ci-scheduling/README.md) — main integration checks, documentation exclusions and immediate failure repair.

- [GitHub Actions efficiency and reliability](implementations/github-actions-efficiency/README.md)

- [UAT implementation merge ledger](implementations/uat-platform/evidence/implementation-merges.json): guarded PR heads, immediate stack bases and merge commits.

- [Shared main/UAT task](implementations/uat-shared-task/README.md) — permanent UAT within the existing Fargate allocation, routing, isolation tradeoffs and guarded rollout.

- [Task performance and host workload budget](implementations/task-performance/README.md)

- [Binding agent rule directory](agent-rules/README.md) — scoped working-agreement sections and migration provenance.

## Shared agent workflows

- [Installed skill routing, portable procedure and source mapping](architecture/agent-guidance/README.md)
