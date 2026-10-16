## Prototype application assumptions

- Start the ECS service at desired count zero so the first Terraform apply does not require a pre-existing image. The backend deployment workflow publishes the first image and raises desired count to one.
- Use Liquibase `dev` contexts only for this prototype so the approved demonstration accounts and sample data exist. This must not become a production default.
- Enable the backend tenant header for the prototype. The public `dapharm.pharm-note.com` hostname resolves to the internal `demo` workspace in the frontend, while native mobile and compatibility clients continue to send that workspace key explicitly.
- Keep API Gateway and backend CORS aligned for `Authorization`, `Content-Type`, `Idempotency-Key`, `If-Match`, `X-Correlation-Id`, and `X-Tenant-Subdomain`; expose `X-Correlation-Id`. Conditional-write clients must be able to send `If-Match` through both layers.
- Enable `AUTH_PROTOTYPE_ADMIN_SHORTCUT_ENABLED` only in the prototype and isolated UAT task definitions. UAT must additionally admit the configured administrator through its explicit tester UUID allowlist. It exposes a passwordless demonstration-admin session only through the backend's fixed tenant/user, exact CORS origin, rate limit, and security-audit controls; never copy the flag into a production environment.
- Persist `/var/lib/pharmnote/private-data` on EFS. Do not place private signature content in the container layer or a public object store.

