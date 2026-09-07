# CI scheduling

Automatic validation runs on `main` integration, not every pull-request update or intermediate stack merge. Documentation-only changes (`**/*.md` and `docs/**`) do not start CI or automatic delivery. Manual dispatch remains available for deliberate troubleshooting.

The former PR trigger repeatedly ran the same expensive checks as code and evidence moved through a stack. The main-only policy retains every existing validation job while moving the remote feedback point to the integrated commit. Agents perform proportionate local checks before merging, inspect the final main run, and fix failures immediately through a scoped follow-up PR. Missing PR checks are expected and must not be manufactured by repeated manual dispatches.

Main-triggered delivery keeps its existing deployment validation and permissions. Store and infrastructure operations remain separately controlled; this change does not introduce automatic store submission or Terraform apply.

Validation: all affected workflow files pass local actionlint; event inspection confirms automatic main-only triggers, documentation exclusions and manual dispatch.
