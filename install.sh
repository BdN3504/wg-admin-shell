#!/bin/bash
# Installation script for WireGuard Admin Shell
# Run this on your PiVPN server as root or with sudo

set -e  # Exit on error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo "=== WireGuard Admin Shell Installation ==="
echo ""

# Check if running as root
if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}Error: Please run as root or with sudo${NC}"
    exit 1
fi

# Check if PiVPN is installed
PIVPN_CONFIG="/etc/pivpn/wireguard/setupVars.conf"
if [ ! -f "$PIVPN_CONFIG" ]; then
    echo -e "${RED}Error: PiVPN configuration not found at $PIVPN_CONFIG${NC}"
    echo "Please install PiVPN first: https://pivpn.io/"
    exit 1
fi

# Auto-detect PiVPN configuration
echo -e "${GREEN}✓${NC} Found PiVPN installation"
source <(grep -E "^(install_user|install_home|pivpnHOST)=" "$PIVPN_CONFIG")
PIVPN_USER="$install_user"
PIVPN_HOME="$install_home"
WG_HOSTNAME="$pivpnHOST"

echo "  PiVPN User: $PIVPN_USER"
echo "  PiVPN Home: $PIVPN_HOME"
echo "  WG Hostname: $WG_HOSTNAME"
echo ""

# Ask about reverse proxy configuration
echo "The QR code server will be accessible from the tunnel and local network only."
echo ""
read -p "Do you have a reverse proxy (e.g., Caddy/Nginx) for HTTPS access? [y/N]: " HAS_PROXY

if [[ "$HAS_PROXY" =~ ^[Yy]$ ]]; then
    read -p "Enter HTTPS domain for QR access (e.g., codes.example.com): " QR_DOMAIN_INPUT
    QR_DOMAIN="${QR_DOMAIN_INPUT}"
    QR_URL_SCHEME="https"
    QR_PORT=""
    echo "QR codes will be accessible via: https://${QR_DOMAIN}"
else
    echo "Without reverse proxy, QR codes will be accessible via HTTP on port 8888"
    read -p "Enter IP address or hostname [default: $(hostname)]: " QR_DOMAIN_INPUT
    QR_DOMAIN="${QR_DOMAIN_INPUT:-$(hostname)}"
    QR_URL_SCHEME="http"
    QR_PORT="8888"
    echo "QR codes will be accessible via: http://${QR_DOMAIN}:8888"
fi
echo ""

# Create wgadmin user
echo "Creating wgadmin user..."
if id "wgadmin" &>/dev/null; then
    echo -e "${YELLOW}⚠${NC} User wgadmin already exists, skipping"
else
    useradd -m -s /bin/bash -c "WireGuard Admin User" wgadmin
    echo -e "${GREEN}✓${NC} Created wgadmin user"
fi

# Add wgadmin to PiVPN user's group
echo "Adding wgadmin to $PIVPN_USER group..."
usermod -a -G "$PIVPN_USER" wgadmin
echo -e "${GREEN}✓${NC} Added to group"

# Set up group permissions
echo "Setting up group permissions..."
chmod 750 "$PIVPN_HOME"
chmod 750 "$PIVPN_HOME/configs"
chmod 640 "$PIVPN_HOME/configs"/*.conf 2>/dev/null || true
echo -e "${GREEN}✓${NC} Permissions configured"

# Create .ssh directory
echo "Setting up SSH directory..."
mkdir -p /home/wgadmin/.ssh
chmod 700 /home/wgadmin/.ssh
chown wgadmin:wgadmin /home/wgadmin/.ssh
echo -e "${GREEN}✓${NC} SSH directory ready"

# Install restricted shell
echo "Installing restricted shell..."
cp scripts/restricted-shell.sh /home/wgadmin/restricted-shell.sh
chmod +x /home/wgadmin/restricted-shell.sh
chown wgadmin:wgadmin /home/wgadmin/restricted-shell.sh

# Set QR configuration as environment variables for wgadmin
mkdir -p /home/wgadmin/.config
cat > /home/wgadmin/.config/environment << EOF
export QR_DOMAIN="$QR_DOMAIN"
export QR_URL_SCHEME="$QR_URL_SCHEME"
export QR_PORT="$QR_PORT"
EOF
chown wgadmin:wgadmin /home/wgadmin/.config/environment
chmod 644 /home/wgadmin/.config/environment

# Update .bashrc to source environment
if ! grep -q ".config/environment" /home/wgadmin/.bashrc 2>/dev/null; then
    echo "[ -f ~/.config/environment ] && source ~/.config/environment" >> /home/wgadmin/.bashrc
fi

echo -e "${GREEN}✓${NC} Restricted shell installed"

# Install QR HTTP server script
echo "Installing QR HTTP server script..."
cp scripts/qr-http-server.py /usr/local/bin/qr-http-server.py
chmod +x /usr/local/bin/qr-http-server.py
echo -e "${GREEN}✓${NC} QR HTTP server script installed"

# Configure sudo permissions
echo "Configuring sudo permissions..."
sed "s|PIVPN_USER|$PIVPN_USER|g" sudoers-wgadmin > /tmp/sudoers-wgadmin.tmp
cp /tmp/sudoers-wgadmin.tmp /etc/sudoers.d/wgadmin
chmod 440 /etc/sudoers.d/wgadmin
rm /tmp/sudoers-wgadmin.tmp

# Validate sudoers
if ! visudo -c -f /etc/sudoers.d/wgadmin; then
    echo -e "${RED}Error: Sudoers validation failed${NC}"
    rm /etc/sudoers.d/wgadmin
    exit 1
fi
echo -e "${GREEN}✓${NC} Sudo permissions configured"

# Create QR codes directory
echo "Creating QR codes directory..."
mkdir -p /var/lib/wg-qrcodes
chown wgadmin:wgadmin /var/lib/wg-qrcodes
chmod 755 /var/lib/wg-qrcodes
echo -e "${GREEN}✓${NC} QR codes directory created"

# Install HTTP server service
echo "Installing QR code HTTP server..."
cp systemd/wg-qr-server.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable wg-qr-server.service
systemctl start wg-qr-server.service
echo -e "${GREEN}✓${NC} HTTP server installed and started"

# Install cleanup service and timer
echo "Installing automatic cleanup..."
cp systemd/wg-qr-cleanup.service /etc/systemd/system/
cp systemd/wg-qr-cleanup.timer /etc/systemd/system/
systemctl daemon-reload
systemctl enable wg-qr-cleanup.timer
systemctl start wg-qr-cleanup.timer
echo -e "${GREEN}✓${NC} Automatic cleanup configured"

echo ""
echo -e "${GREEN}Installation complete!${NC}"
echo ""
echo "Next steps:"
echo "1. Add SSH public key to /home/wgadmin/.ssh/authorized_keys"
echo "   with command restriction: command=\"/home/wgadmin/restricted-shell.sh\" ssh-ed25519 ..."
echo ""
echo "2. Optional: Configure reverse proxy for external HTTPS access"
echo "   See caddy/Caddyfile.example for configuration"
echo "   Domain to configure: $QR_DOMAIN"
echo ""
echo "3. Test the connection:"
echo "   ssh wgadmin@localhost"
echo ""
echo "Configuration summary:"
echo "  PiVPN User: $PIVPN_USER"
echo "  QR Domain: $QR_DOMAIN"
echo "  QR Server: http://localhost:8888"
echo "  QR Directory: /var/lib/wg-qrcodes"
echo "  Auto-cleanup: Every 5 minutes (files older than 10 minutes)"
