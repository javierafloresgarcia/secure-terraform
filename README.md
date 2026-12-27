# secure-terraform

[![terraform](https://github.com/javierafloresgarcia20-png/secure-terraform/actions/workflows/terraform.yml/badge.svg?branch=main)](https://github.com/javierafloresgarcia20-png/secure-terraform/actions/workflows/terraform.yml)

A pipeline that scans Terraform before it merges, then deploys to Azure after I approve it. No Azure password is stored in GitHub.

![All five jobs passing: three checks, then plan, then apply](docs/pipeline.png)

## How it works

1. A pull request runs three checks. If one fails, GitHub blocks the merge.
2. After the merge, the checks run again and Terraform shows what will change.
3. The deploy waits for my approval, then creates a virtual network and a network security group.

| Check | Tool | What it catches |
| --- | --- | --- |
| Secret scan | Gitleaks | Passwords and keys committed to the repo |
| IaC scan | Checkov | Insecure settings, like SSH open to the internet |
| Validate | Terraform | Broken code, like a misspelled provider name |

## Logging in without a password

GitHub gives each job a signed, short-lived token that says which repo and branch or environment it is running from. Azure compares it to the trust I set up and gives back temporary access. The values saved as GitHub secrets are IDs and a storage account name, not passwords.

Pull requests can't log in to Azure. Only the `main` branch and the `azure-lab` environment can.

## Proof it blocks bad code

In [pull request #2](https://github.com/javierafloresgarcia20-png/secure-terraform/pull/2) I opened SSH to the whole internet on purpose. The IaC scan failed and the merge was blocked. The real rule only allows SSH from Azure's `VirtualNetwork` tag.

![The IaC scan failing while the other two checks pass](docs/blocked.png)

## What broke

- **The old Terraform kept running after I upgraded.** `where.exe terraform` showed an old copy in System32 that Windows was finding first. I renamed it.
- **A typo in the provider name.** I wrote `hasicorp` instead of `hashicorp`, so Terraform couldn't find the provider.
- **YAML indentation.** I indented the `plan` job too far, which put it inside `validate`.

## What I'd change for production

- **Separation of duties.** A second person would approve, so nobody deploys their own change. I'm the only reviewer here because it's a personal lab.
- **Apply the reviewed plan.** The apply job makes a fresh plan, so I'd save the plan file and apply exactly that.
