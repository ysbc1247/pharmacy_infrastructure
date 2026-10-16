## Cost governance

- Treat `docs/operations/infrastructure-costs/README.md` and `README.ko.md` as one bilingual cost ledger. Keep their assumptions, unit prices, formulas, scenario totals, and change history synchronized.
- Update both ledgers in the same change whenever Terraform or deployment behavior changes a billable resource, region, capacity, retention period, runtime task count, domain, certificate mode, backup, storage class, log volume, or data path.
- Refresh affected rates from the AWS Price List API or an official AWS pricing page, date the evidence, distinguish configured estimates from observed runtime and invoiced cost, and append a history row instead of rewriting prior history.
- Inspect runtime-owned ECS desired/running count and RDS autoscaled storage after apply even when Terraform ignores or does not propose those values. Reconcile closed billing periods through Cost Explorer or CUR without committing account-wide billing exports.

