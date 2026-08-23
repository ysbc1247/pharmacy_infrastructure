# PharmNote prototype infrastructure

Terraform and deployment documentation for the PharmNote pharmacy B2B sales and inventory prototype.

The target platform is intentionally small:

- Vite web application on AWS Amplify Hosting
- Spring Boot API on Amazon ECS Fargate registered in AWS Cloud Map
- public HTTPS API endpoint on Amazon API Gateway with a private VPC Link
- PostgreSQL on Amazon RDS
- private signature storage on Amazon EFS
- container images in Amazon ECR
- Route 53 DNS for `pharm-note.com`, with the web app at the zone apex and `dapharm.pharm-note.com`, and the API at `api.pharm-note.com`
- non-exportable ACM certificates in `us-east-1` for Amplify and `ap-northeast-2` for API Gateway
- GitHub Actions authentication to AWS through OpenID Connect
- Expo EAS Build, Update, and Submit for the React Native application

Terraform is split into a one-time bootstrap and a prototype environment. No infrastructure is applied automatically from a pull request. See [the architecture decision](docs/architecture/prototype-platform/README.md) and [complete Mermaid topology](docs/architecture/infrastructure-topology/README.md) before changing the platform.

## Repository map

- `bootstrap/`: remote-state and GitHub OIDC bootstrap resources
- `environments/prototype/`: the deployable prototype AWS environment
- `docs/architecture/`: durable architecture decisions and boundaries
- `docs/implementations/`: deployment and operations runbooks
- `docs/operations/`: bilingual infrastructure cost ledger and operational accounting procedures

## Safety boundary

Run formatting and validation freely. Do not run `terraform apply`, create cloud resources, or configure repository secrets unless the operator explicitly authorizes it.

`pharm-note.com` is registered through Route 53 Domains, and its approved apex/API DNS/TLS plan has been applied by reusing the automatically created hosted zone. The current reviewed configuration additionally prepares `dapharm.pharm-note.com` on the same Amplify branch and certificate, but that additive change still requires an explicitly authorized Terraform apply and application deployment before it is live. Registration and renewal remain outside Terraform, no apply is automatic, and the explicit empty-domain fallback still creates no public hosted zone or certificate. No email or mail DNS records are configured. Begin with the [PharmNote domain rollout](docs/implementations/pharmnote-domain/README.md) and [prototype operations runbook](docs/implementations/prototype-deployment/README.md) before a future domain change or apply.
Terraform and deployment automation for the PharmNote prototype
