## Architecture documentation

- Treat `docs/architecture/infrastructure-topology/README.md` and `README.ko.md` as one bilingual topology contract. Keep every Mermaid node, edge, label, inventory row, and stated omission synchronized.
- Update both topology documents in the same change whenever a resource, region, trust relationship, network or security-group path, port, data flow, persistence boundary, deployment target, runtime ownership rule, or public-domain path changes.
- Derive diagrams from committed Terraform and workflows. Distinguish always-created, conditional, runtime-owned, external, and explicitly absent components; do not add inferred services merely to make a diagram look complete.
- Keep complex views split by concern and validate Mermaid syntax and relative source links before publishing.

