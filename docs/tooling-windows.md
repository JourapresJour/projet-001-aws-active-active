# Outils sur Windows

Le projet se déploie depuis **Git Bash** (fourni avec Git for Windows) ou WSL.
PowerShell fonctionne aussi pour les commandes Terraform, mais les scripts
`.sh` doivent être lancés dans Git Bash.

## Installation via winget

```powershell
winget install --id HashiCorp.Terraform -e
winget install --id Kubernetes.kubectl -e
winget install --id Amazon.AWSCLI -e
winget install --id Docker.DockerDesktop -e
winget install --id Python.Python.3.13 -e
```

Redémarrer le terminal après l'installation, puis vérifier :

```bash
terraform version
kubectl version --client
aws --version
docker version
python --version
```

## Alternative : binaires portables

Terraform et kubectl peuvent être téléchargés en zip et placés dans un dossier
du `PATH`. C'est ce qui a servi à valider ce projet (Terraform 1.17.2, Go
1.27.4) sans installation système.

## Docker Desktop

- démarrer Docker Desktop avant `deploy-app.sh` ;
- vérifier `docker info` ;
- sur Windows, le moteur Linux est requis (WSL 2).

## AWS CLI

```bash
aws configure
# ou utiliser un profil :
aws configure --profile sandbox
export AWS_PROFILE=sandbox
```

Le compte doit autoriser EC2/VPC, EKS, IAM, ECR, ElastiCache, DSQL, Route 53,
CloudFront, ACM et CloudWatch. `./scripts/preflight.sh` le vérifie.
