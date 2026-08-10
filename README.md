# PharmNote prototype infrastructure

Terraform and deployment documentation for the PharmNote pharmacy B2B sales and inventory prototype.

The target platform is intentionally small:

- Vite web application on AWS Amplify Hosting
- Spring Boot API on Amazon ECS Fargate behind an Application Load Balancer
- public HTTPS API endpoint on Amazon API Gateway with a private ALB VPC Link
- PostgreSQL on Amazon RDS
- private signature storage on Amazon EFS
- container images in Amazon ECR
- GitHub Actions authentication to AWS through OpenID Connect
- Expo EAS Build, Update, and Submit for the React Native application

Terraform is split into a one-time bootstrap and a prototype environment. No infrastructure is applied automatically from a pull request. See [the architecture decision](docs/architecture/prototype-platform/README.md) before changing the platform.

## Repository map

- `bootstrap/`: remote-state and GitHub OIDC bootstrap resources
- `environments/prototype/`: the deployable prototype AWS environment
- `docs/architecture/`: durable architecture decisions and boundaries
- `docs/implementations/`: deployment and operations runbooks

## Safety boundary

Run formatting and validation freely. Do not run `terraform apply`, create cloud resources, or configure repository secrets unless the operator explicitly authorizes it.

The current implementation has been validated without contacting an AWS account. Begin with the [prototype operations runbook](docs/implementations/prototype-deployment/README.md) when an apply is authorized.
Terraform and deployment automation for the PharmNote prototype
