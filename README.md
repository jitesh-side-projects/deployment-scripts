# GitHub Actions VPS Deployment Scripts

Automated setup for deploying Laravel/PHP projects to VPS using GitHub Actions.

## What's Included

| File | Description |
|------|-------------|
| `setup-deployment.sh` | Interactive script to configure everything |
| `deploy.yml` | GitHub Actions workflow template |

## Quick Start

### 1. Clone this repo (or copy the files)

```bash
git clone https://github.com/jitesh-side-projects/deployment-scripts.git
```

### 2. Copy files to your project

```bash
# Copy workflow file
mkdir -p your-project/.github/workflows
cp deploy.yml your-project/.github/workflows/

# Copy setup script
mkdir -p your-project/scripts
cp setup-deployment.sh your-project/scripts/
```

### 3. Run setup script

```bash
cd your-project
./scripts/setup-deployment.sh
```

The script will interactively:
- Detect your GitHub repository
- Ask for your VPS IP and deploy path
- Generate SSH deploy keys (or use existing)
- SSH to your VPS and set up the `deploy` user
- Configure all GitHub secrets automatically
- Verify everything works

## Prerequisites

- **GitHub CLI** (`gh`) installed and authenticated
  ```bash
  brew install gh
  gh auth login
  ```
- **SSH access** to your VPS as `root`
- A GitHub repository for your project

## Required GitHub Secrets

The script sets these automatically, but for reference:

| Secret | Description | Example |
|--------|-------------|---------|
| `SSH_PRIVATE_KEY` | Private SSH key for deploy user | Contents of `~/.ssh/github_deploy_key` |
| `SSH_USER` | Username on VPS | `deploy` |
| `SERVER_IP` | VPS IP address | `109.123.253.23` |
| `DEPLOY_PATH` | Absolute path to project | `/var/www/myproject` |
| `TELEGRAM_BOT_TOKEN` | (Optional) Telegram bot token | `123456:ABC-DEF...` |
| `TELEGRAM_CHAT_ID` | (Optional) Telegram chat ID | `-1001234567890` |

## Manual Secret Setup

If you prefer to set secrets manually:

```bash
# Required secrets
gh secret set SSH_PRIVATE_KEY --repo owner/repo < ~/.ssh/github_deploy_key
echo "deploy" | gh secret set SSH_USER --repo owner/repo
echo "YOUR_SERVER_IP" | gh secret set SERVER_IP --repo owner/repo
echo "/var/www/your-project" | gh secret set DEPLOY_PATH --repo owner/repo

# Optional: Telegram notifications
echo "YOUR_BOT_TOKEN" | gh secret set TELEGRAM_BOT_TOKEN --repo owner/repo
echo "YOUR_CHAT_ID" | gh secret set TELEGRAM_CHAT_ID --repo owner/repo

# Verify
gh secret list --repo owner/repo
```

## How the Workflow Works

The `deploy.yml` workflow triggers when a PR is merged to `main`:

1. **Test** - Runs PHPUnit tests
2. **Build** - Builds frontend assets (npm)
3. **Deploy** - rsync files to VPS, runs migrations, clears cache
4. **Notify** - Sends Telegram notification (if configured)

## Customizing deploy.yml

Edit the workflow for your project:

```yaml
# Change PHP version (line 21)
php-version: '8.4'

# Change Node version (line 70)
node-version: '20'

# Add/remove rsync excludes (lines 119-129)
--exclude 'custom-folder'
```

## Troubleshooting

### "Permission denied (publickey,password)"

SSH key not recognized. Check:
```bash
# Test locally
ssh -i ~/.ssh/github_deploy_key deploy@YOUR_SERVER_IP

# Verify key is in authorized_keys on server
cat /home/deploy/.ssh/authorized_keys
```

### "Load key: error in libcrypto"

Private key is malformed. Re-set using file redirection:
```bash
gh secret set SSH_PRIVATE_KEY --repo owner/repo < ~/.ssh/github_deploy_key
```

### "Test directory not found"

Add placeholder tests to your project:
```bash
mkdir -p tests/Unit tests/Feature
# Add at least one test file to each
```

### Deploy user can't write to directory

Fix ownership on server:
```bash
ssh root@YOUR_SERVER_IP
chown -R deploy:www-data /var/www/your-project
chmod -R 775 /var/www/your-project
```

## New Project Checklist

- [ ] Copy `deploy.yml` to `.github/workflows/`
- [ ] Run `./scripts/setup-deployment.sh`
- [ ] Verify: `gh secret list --repo owner/repo`
- [ ] Test SSH: `ssh -i ~/.ssh/github_deploy_key deploy@SERVER_IP`
- [ ] Add placeholder tests if needed
- [ ] Merge a PR to trigger deployment

## License

MIT
