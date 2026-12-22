# Deploy LinkUp to AWS

This folder creates LinkUp's whole AWS setup with Terraform. After the one-time
setup below, every `git push` to `main` tests, builds and deploys the app on its own.

## How it fits together

```
git push ──> GitHub Actions
              1. tests (pytest) + Terraform checks + Flutter build
              2. builds 2 Docker images ──push──> Amazon ECR
              3. asks AWS SSM to run /opt/linkup/deploy.sh on the server
              4. smoke test: GET /health
                                │
Phone / browser ──http──> EC2 (Elastic IP) in linkup-vpc, security group: 80/443 only
                           ├─ web container (Nginx: rate limits, /app/ web version)
                           └─ api container (FastAPI) ── volume: database + photos
```

GitHub never holds AWS keys: it gets short-lived credentials through **OIDC** and an IAM
role that can only push these two images and run the deploy script on this one server.
The server has **no SSH port**; open a shell from the AWS console with **Session Manager**.

## One-time setup (about 20 minutes)

**1. Install tools on Windows** (PowerShell):

```powershell
winget install Amazon.AWSCLI
winget install Hashicorp.Terraform
```

Close and reopen PowerShell, then check: `aws --version` and `terraform version`.

**2. Give the AWS CLI access to your account.**
In the AWS console: IAM → Users → Create user `admin-cli` → attach `AdministratorAccess`
→ open the user → Security credentials → Create access key → "Command Line Interface".
Then run `aws configure`, paste the two keys, region `ap-south-1`, output `json`.
Keep these keys only on your PC. Never put them in Git or a chat.

**3. Create the infrastructure:**

```powershell
cd C:\Users\ayush\Documents\linkUP
git pull
cd infra\aws
terraform init
terraform plan
terraform apply
```

Type `yes`. It takes about 3 minutes and prints `app_url` and `github_role_arn`.

**4. Let GitHub deploy.** On GitHub: repo → Settings → Secrets and variables → Actions →
**Variables** tab → New repository variable: name `AWS_ROLE_ARN`, value = `github_role_arn`.

**5. Point the Android app at the server and deploy:**

```powershell
cd C:\Users\ayush\Documents\linkUP
Set-Content deploy\SERVER_URL "http://<the app_url IP>"
git add deploy\SERVER_URL
git commit -m "Point app at AWS server"
git push
```

Watch the Actions tab. When the `deploy` job is green, open `http://<IP>/health`
and `http://<IP>/app/`, and download the new APK from the run's Artifacts.

## Everyday commands

| What | Command |
| --- | --- |
| Shell on the server | AWS console → EC2 → instance `linkup` → Connect → Session Manager |
| See containers | `sudo docker compose -f /opt/linkup/compose.yml ps` |
| Live logs | `cd /opt/linkup && sudo docker compose logs -f api` |
| Redeploy by hand | `sudo /opt/linkup/deploy.sh` |
| Deploy history | `cat /var/log/linkup-deploys.log` |
| Delete everything | `terraform destroy` (database and photos are deleted too) |

## Cost

On the AWS Free plan you are not charged; usage comes out of your credits. This setup uses
a t3.micro server, a 20 GB disk, an Elastic IP (public IPv4 addresses are billed by the hour)
and a few hundred MB in ECR, a small fraction of the credits each month. Run
`terraform destroy` when you don't need it running for a while.

## Next steps (course weeks 5 to 8)

- Week 5: second subnet + Application Load Balancer + Auto Scaling Group
- Week 6: photos to S3, database to RDS PostgreSQL (`DATABASE_URL`), CloudWatch alarms, HTTPS
- Week 7: Jenkins pipeline, Kubernetes (k3s/kind) manifests, remote Terraform state in S3
- Week 8: Lambda thumbnails on S3 upload
