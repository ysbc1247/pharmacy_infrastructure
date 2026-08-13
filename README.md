# PharmNote prototype infrastructure

Terraform and deployment documentation for the PharmNote pharmacy B2B sales and inventory prototype.

The target platform is intentionally small:

- Vite web application on AWS Amplify Hosting
- Spring Boot API on Amazon ECS Fargate registered in AWS Cloud Map
- public HTTPS API endpoint on Amazon API Gateway with a private VPC Link
- PostgreSQL on Amazon RDS
- private signature storage on Amazon EFS
- container images in Amazon ECR
- optional Route 53 DNS and regional ACM certificates when a domain is supplied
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

The default plan creates no public hosted zone or certificate. Domain resources activate only after `domain_name` is supplied. The current implementation has been validated without contacting an AWS account. Begin with the [prototype operations runbook](docs/implementations/prototype-deployment/README.md) when an apply is authorized, and review the [infrastructure cost ledger](docs/operations/infrastructure-costs/README.md) before changing billable capacity or enabling a domain.
Terraform and deployment automation for the PharmNote prototype
