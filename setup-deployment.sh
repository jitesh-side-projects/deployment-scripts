#!/bin/bash

# =============================================================================
# Deployment Setup Script
# =============================================================================
# This script automates the setup of GitHub Actions deployment for a new project.
# It will:
#   1. Verify/create deploy user on VPS
#   2. Generate or use existing SSH deploy key
#   3. Copy public key to deploy user's authorized_keys
#   4. Set all required GitHub secrets
#   5. Verify the setup works
# =============================================================================

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Functions
print_step() { echo -e "\n${BLUE}==>${NC} $1"; }
print_success() { echo -e "${GREEN}✓${NC} $1"; }
print_warning() { echo -e "${YELLOW}!${NC} $1"; }
print_error() { echo -e "${RED}✗${NC} $1"; }

# =============================================================================
# CONFIGURATION - Edit these values for each project
# =============================================================================

# GitHub Repository (format: owner/repo)
GITHUB_REPO=""

# VPS Configuration
SERVER_IP=""
SSH_USER="deploy"
DEPLOY_PATH=""

# SSH Key Configuration
SSH_KEY_NAME="github_deploy_key"
SSH_KEY_PATH="$HOME/.ssh/$SSH_KEY_NAME"

# Telegram Notifications (optional - leave empty to skip)
TELEGRAM_BOT_TOKEN=""
TELEGRAM_CHAT_ID=""

# =============================================================================
# Interactive Configuration
# =============================================================================

configure_interactively() {
    echo -e "${BLUE}"
    echo "=============================================="
    echo "  GitHub Actions Deployment Setup"
    echo "=============================================="
    echo -e "${NC}"

    # GitHub Repo
    if [ -z "$GITHUB_REPO" ]; then
        # Try to detect from git remote
        DETECTED_REPO=$(git remote get-url origin 2>/dev/null | sed -E 's/.*github\.com[:/]([^/]+\/[^/.]+)(\.git)?$/\1/' || echo "")
        if [ -n "$DETECTED_REPO" ]; then
            read -p "GitHub Repository [$DETECTED_REPO]: " input
            GITHUB_REPO="${input:-$DETECTED_REPO}"
        else
            read -p "GitHub Repository (owner/repo): " GITHUB_REPO
        fi
    fi

    # Server IP
    if [ -z "$SERVER_IP" ]; then
        read -p "Server IP: " SERVER_IP
    fi

    # Deploy Path
    if [ -z "$DEPLOY_PATH" ]; then
        DEFAULT_PATH="/var/www/$(echo $GITHUB_REPO | cut -d'/' -f2)"
        read -p "Deploy Path [$DEFAULT_PATH]: " input
        DEPLOY_PATH="${input:-$DEFAULT_PATH}"
    fi

    # SSH Key
    read -p "SSH Key Name [$SSH_KEY_NAME]: " input
    SSH_KEY_NAME="${input:-$SSH_KEY_NAME}"
    SSH_KEY_PATH="$HOME/.ssh/$SSH_KEY_NAME"

    # Telegram (optional)
    read -p "Telegram Bot Token (press Enter to skip): " TELEGRAM_BOT_TOKEN
    if [ -n "$TELEGRAM_BOT_TOKEN" ]; then
        read -p "Telegram Chat ID: " TELEGRAM_CHAT_ID
    fi

    echo ""
    echo -e "${YELLOW}Configuration Summary:${NC}"
    echo "  GitHub Repo:  $GITHUB_REPO"
    echo "  Server IP:    $SERVER_IP"
    echo "  SSH User:     $SSH_USER"
    echo "  Deploy Path:  $DEPLOY_PATH"
    echo "  SSH Key:      $SSH_KEY_PATH"
    echo ""
    read -p "Continue with this configuration? (y/n): " confirm
    if [ "$confirm" != "y" ]; then
        echo "Aborted."
        exit 1
    fi
}

# =============================================================================
# Pre-flight Checks
# =============================================================================

preflight_checks() {
    print_step "Running pre-flight checks..."

    # Check gh CLI
    if ! command -v gh &> /dev/null; then
        print_error "GitHub CLI (gh) is not installed. Install it: brew install gh"
        exit 1
    fi
    print_success "GitHub CLI installed"

    # Check gh auth
    if ! gh auth status &> /dev/null; then
        print_error "Not authenticated with GitHub. Run: gh auth login"
        exit 1
    fi
    print_success "GitHub CLI authenticated"

    # Check ssh
    if ! command -v ssh &> /dev/null; then
        print_error "SSH is not installed"
        exit 1
    fi
    print_success "SSH installed"

    # Check repo exists
    if ! gh repo view "$GITHUB_REPO" &> /dev/null; then
        print_error "Repository $GITHUB_REPO not found or no access"
        exit 1
    fi
    print_success "Repository $GITHUB_REPO accessible"
}

# =============================================================================
# SSH Key Setup
# =============================================================================

setup_ssh_key() {
    print_step "Setting up SSH deploy key..."

    if [ -f "$SSH_KEY_PATH" ]; then
        print_success "SSH key already exists at $SSH_KEY_PATH"
        read -p "Use existing key? (y/n): " use_existing
        if [ "$use_existing" != "y" ]; then
            SSH_KEY_NAME="${SSH_KEY_NAME}_$(date +%s)"
            SSH_KEY_PATH="$HOME/.ssh/$SSH_KEY_NAME"
            ssh-keygen -t ed25519 -f "$SSH_KEY_PATH" -N "" -C "deploy@$GITHUB_REPO"
            print_success "New SSH key generated: $SSH_KEY_PATH"
        fi
    else
        ssh-keygen -t ed25519 -f "$SSH_KEY_PATH" -N "" -C "deploy@$GITHUB_REPO"
        print_success "SSH key generated: $SSH_KEY_PATH"
    fi
}

# =============================================================================
# VPS Setup
# =============================================================================

setup_vps() {
    print_step "Setting up VPS..."

    # Test root SSH access
    print_step "Testing root SSH access..."
    if ! ssh -o BatchMode=yes -o ConnectTimeout=5 root@$SERVER_IP "echo 'SSH OK'" &> /dev/null; then
        print_warning "Cannot connect as root automatically. You may need to enter password."
    fi

    # Create setup script to run on server
    REMOTE_SCRIPT=$(cat <<'REMOTE_EOF'
#!/bin/bash
set -e

DEPLOY_USER="deploy"
DEPLOY_PATH="__DEPLOY_PATH__"
PUBLIC_KEY="__PUBLIC_KEY__"

echo "==> Checking deploy user..."
if id "$DEPLOY_USER" &>/dev/null; then
    echo "✓ User $DEPLOY_USER exists"
else
    echo "Creating user $DEPLOY_USER..."
    useradd -m -s /bin/bash $DEPLOY_USER
    echo "✓ User $DEPLOY_USER created"
fi

echo "==> Setting up SSH for $DEPLOY_USER..."
mkdir -p /home/$DEPLOY_USER/.ssh
chmod 700 /home/$DEPLOY_USER/.ssh

# Add public key if not already present
if grep -q "$PUBLIC_KEY" /home/$DEPLOY_USER/.ssh/authorized_keys 2>/dev/null; then
    echo "✓ Public key already in authorized_keys"
else
    echo "$PUBLIC_KEY" >> /home/$DEPLOY_USER/.ssh/authorized_keys
    echo "✓ Public key added to authorized_keys"
fi

chmod 600 /home/$DEPLOY_USER/.ssh/authorized_keys
chown -R $DEPLOY_USER:$DEPLOY_USER /home/$DEPLOY_USER/.ssh
echo "✓ SSH permissions set"

echo "==> Setting up deploy directory..."
mkdir -p $DEPLOY_PATH
chown -R $DEPLOY_USER:www-data $DEPLOY_PATH 2>/dev/null || chown -R $DEPLOY_USER:$DEPLOY_USER $DEPLOY_PATH
chmod -R 775 $DEPLOY_PATH
echo "✓ Deploy directory ready: $DEPLOY_PATH"

echo "==> Adding deploy user to www-data group..."
usermod -aG www-data $DEPLOY_USER 2>/dev/null || true
echo "✓ User added to www-data group"

echo "==> Setting up sudoers for supervisorctl..."
if [ -f /etc/sudoers.d/deploy ]; then
    echo "✓ Sudoers file already exists"
else
    echo "$DEPLOY_USER ALL=(ALL) NOPASSWD: /usr/bin/supervisorctl" > /etc/sudoers.d/deploy
    chmod 440 /etc/sudoers.d/deploy
    echo "✓ Sudoers configured for supervisorctl"
fi

echo ""
echo "==> VPS setup complete!"
REMOTE_EOF
)

    # Replace placeholders
    PUBLIC_KEY=$(cat "${SSH_KEY_PATH}.pub")
    REMOTE_SCRIPT="${REMOTE_SCRIPT/__DEPLOY_PATH__/$DEPLOY_PATH}"
    REMOTE_SCRIPT="${REMOTE_SCRIPT/__PUBLIC_KEY__/$PUBLIC_KEY}"

    # Execute on server
    echo "$REMOTE_SCRIPT" | ssh root@$SERVER_IP "bash -s"

    print_success "VPS setup complete"

    # Test deploy user access
    print_step "Testing deploy user SSH access..."
    if ssh -i "$SSH_KEY_PATH" -o BatchMode=yes -o ConnectTimeout=5 $SSH_USER@$SERVER_IP "echo 'Deploy SSH OK'"; then
        print_success "Deploy user SSH access working"
    else
        print_error "Cannot connect as deploy user. Please check manually."
        exit 1
    fi
}

# =============================================================================
# GitHub Secrets Setup
# =============================================================================

setup_github_secrets() {
    print_step "Setting up GitHub secrets..."

    # SSH_PRIVATE_KEY
    echo "Setting SSH_PRIVATE_KEY..."
    gh secret set SSH_PRIVATE_KEY --repo "$GITHUB_REPO" < "$SSH_KEY_PATH"
    print_success "SSH_PRIVATE_KEY set"

    # SSH_USER
    echo "Setting SSH_USER..."
    echo "$SSH_USER" | gh secret set SSH_USER --repo "$GITHUB_REPO"
    print_success "SSH_USER set"

    # SERVER_IP
    echo "Setting SERVER_IP..."
    echo "$SERVER_IP" | gh secret set SERVER_IP --repo "$GITHUB_REPO"
    print_success "SERVER_IP set"

    # DEPLOY_PATH
    echo "Setting DEPLOY_PATH..."
    echo "$DEPLOY_PATH" | gh secret set DEPLOY_PATH --repo "$GITHUB_REPO"
    print_success "DEPLOY_PATH set"

    # Telegram (optional)
    if [ -n "$TELEGRAM_BOT_TOKEN" ]; then
        echo "Setting TELEGRAM_BOT_TOKEN..."
        echo "$TELEGRAM_BOT_TOKEN" | gh secret set TELEGRAM_BOT_TOKEN --repo "$GITHUB_REPO"
        print_success "TELEGRAM_BOT_TOKEN set"

        echo "Setting TELEGRAM_CHAT_ID..."
        echo "$TELEGRAM_CHAT_ID" | gh secret set TELEGRAM_CHAT_ID --repo "$GITHUB_REPO"
        print_success "TELEGRAM_CHAT_ID set"
    fi

    print_success "All GitHub secrets configured"
}

# =============================================================================
# Verification
# =============================================================================

verify_setup() {
    print_step "Verifying setup..."

    echo ""
    echo -e "${GREEN}=============================================="
    echo "  Setup Complete!"
    echo "==============================================${NC}"
    echo ""
    echo "GitHub Secrets configured for: $GITHUB_REPO"
    echo ""
    echo "To test manually:"
    echo "  ssh -i $SSH_KEY_PATH $SSH_USER@$SERVER_IP"
    echo ""
    echo "Your deploy.yml workflow should now work!"
    echo ""
    echo -e "${YELLOW}Next steps:${NC}"
    echo "  1. Copy deploy.yml to .github/workflows/"
    echo "  2. Push to main branch"
    echo "  3. Create and merge a PR to trigger deployment"
    echo ""
}

# =============================================================================
# List Secrets (useful for verification)
# =============================================================================

list_secrets() {
    print_step "Current secrets for $GITHUB_REPO:"
    gh secret list --repo "$GITHUB_REPO"
}

# =============================================================================
# Main
# =============================================================================

main() {
    echo ""

    # Parse arguments
    case "${1:-}" in
        --list)
            if [ -z "$GITHUB_REPO" ]; then
                read -p "GitHub Repository (owner/repo): " GITHUB_REPO
            fi
            list_secrets
            exit 0
            ;;
        --help|-h)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --list     List current secrets for a repository"
            echo "  --help     Show this help message"
            echo ""
            echo "Run without arguments for interactive setup."
            exit 0
            ;;
    esac

    configure_interactively
    preflight_checks
    setup_ssh_key
    setup_vps
    setup_github_secrets
    verify_setup
}

main "$@"
