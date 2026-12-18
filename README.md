# spring-ai-groq-starter

Spring Boot 3.5 + Spring AI 1.1 starter that talks to **Groq** through Spring AI's OpenAI client
(Groq's API is OpenAI-compatible). Containerised and deployed to **ECS Fargate** by **CodePipeline**.

```
GitHub -> CodePipeline -> CodeBuild (docker build + test, push to ECR) -> ECS Fargate behind an ALB
```

## Endpoints

| Method | Path               | Description                          |
|--------|--------------------|--------------------------------------|
| POST   | `/api/chat`        | `{"message": "..."}` -> `{"reply": "..."}` |
| POST   | `/api/chat/stream` | Same request, streamed as SSE        |
| GET    | `/actuator/health` | Health check (used by ALB and ECS)   |

## Run locally

Requires JDK 21 and a Groq API key (https://console.groq.com/keys).

```bash
export GROQ_API_KEY=your_key
gradle wrapper          # one-time, generates ./gradlew (commit the wrapper files)
./gradlew bootRun

curl -s localhost:8080/api/chat -H 'Content-Type: application/json' \
     -d '{"message":"Explain CAP theorem in two sentences"}'
curl -N localhost:8080/api/chat/stream -H 'Content-Type: application/json' \
     -d '{"message":"Write a haiku about Kafka"}'
```

Or with Docker: `cp .env.example .env`, put your key in `.env`, then `docker compose up --build`.

Change the model with `GROQ_MODEL` (see Groq's model list for current names).

## Deploy to AWS

Prerequisites: AWS CLI configured, a VPC with two public subnets, and this repo pushed to GitHub.

### 1. Store the Groq key in Secrets Manager
```bash
aws secretsmanager create-secret --name spring-ai-groq/groq-api-key \
  --secret-string "YOUR_GROQ_KEY" --query ARN --output text
```

### 2. Deploy the ECS stack (ECR, ALB, cluster, service)
```bash
aws cloudformation deploy --stack-name spring-ai-groq-ecs \
  --template-file infra/ecs.yml --capabilities CAPABILITY_IAM \
  --parameter-overrides \
    VpcId=vpc-xxxx \
    PublicSubnetIds=subnet-aaa,subnet-bbb \
    TaskSubnetIds=subnet-aaa,subnet-bbb \
    GroqApiKeySecretArn=<secret-arn-from-step-1> \
    DesiredCount=0
```
`DesiredCount=0` because the ECR repository is still empty.

### 3. Create the GitHub connection
Console -> Developer Tools -> Settings -> Connections -> Create connection (GitHub).
Complete the authorisation so the status is **Available**, then copy the ARN.

### 4. Deploy the pipeline stack
```bash
aws cloudformation deploy --stack-name spring-ai-groq-pipeline \
  --template-file infra/pipeline.yml --capabilities CAPABILITY_IAM \
  --parameter-overrides \
    GitHubOwner=<your-github-user-or-org> \
    GitHubRepo=spring-ai-groq-starter \
    GitHubBranch=main \
    CodeStarConnectionArn=<connection-arn>
```
The pipeline starts automatically and pushes the first image to ECR.

### 5. Start the service
After the first pipeline run has pushed an image:
```bash
aws cloudformation deploy --stack-name spring-ai-groq-ecs \
  --template-file infra/ecs.yml --capabilities CAPABILITY_IAM \
  --parameter-overrides DesiredCount=1 \
    VpcId=vpc-xxxx PublicSubnetIds=subnet-aaa,subnet-bbb TaskSubnetIds=subnet-aaa,subnet-bbb \
    GroqApiKeySecretArn=<secret-arn>
aws cloudformation describe-stacks --stack-name spring-ai-groq-ecs \
  --query "Stacks[0].Outputs[?OutputKey=='LoadBalancerUrl'].OutputValue" --output text
```

From now on every push to `main` builds, tests, pushes and deploys automatically.

## Notes and hardening ideas

- The ALB listens on HTTP/80 only. For production add an ACM certificate and an HTTPS listener.
- Tasks run in public subnets with a public IP so they can reach Groq without a NAT gateway.
  For production use private subnets plus NAT, and set `AssignPublicIp=DISABLED`.
- `/api/chat` is unauthenticated. Add Spring Security, API Gateway or WAF before exposing it publicly,
  otherwise anyone can spend your Groq quota.
- Re-deploying `infra/ecs.yml` resets the task definition image to `:latest`, which is also what the
  pipeline pushes, so it stays consistent.
- Docker Hub rate limits: `buildspec.yml` already uses the `public.ecr.aws/docker/library` mirrors.
- Spring AI 2.x requires Spring Boot 4.x. To upgrade, bump both versions in `build.gradle` and read the
  Spring AI upgrade notes, as some OpenAI property names changed between milestones.
