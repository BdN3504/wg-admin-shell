# WireGuard Admin Shell

A secure, restricted SSH shell for managing WireGuard VPN clients remotely via PiVPN. Designed to allow safe client management from mobile devices while away from home.

## Features

- **Restricted SSH Access**: Limited shell with only whitelisted WireGuard management commands
- **QR Code Generation**: Generate QR codes for easy mobile client setup
- **Web-Accessible QR Codes**: HTTPS access to QR codes via reverse proxy
- **Automatic Cleanup**: QR codes auto-delete after 10 minutes for security
- **Group-Based Permissions**: Secure file access without world-readable permissions
- **Interactive Mode**: Works with mobile SSH clients like ConnectBot

## Architecture

```
[Mobile Device] --> SSH --> [WG Server] --> [Restricted Shell]
                       |
                       +--> [QR HTTP Server] <-- [Reverse Proxy]
                              (port 8888)           (HTTPS)
```

## Prerequisites

- Linux server with PiVPN already installed and configured
- WireGuard VPN server running
- Root/sudo access for setup
- Optional: Reverse proxy server (e.g., Caddy) for external HTTPS access

## Installation

### 1. Create Restricted User

```bash
# Create wgadmin user
sudo useradd -m -s /bin/bash -c "WireGuard Admin User" wgadmin

# Create SSH directory
sudo mkdir -p /home/wgadmin/.ssh
sudo chmod 700 /home/wgadmin/.ssh
```

### 2. Add User to PiVPN User's Group

Replace `PIVPN_USER` with the user that installed PiVPN (usually the default user):

```bash
sudo usermod -a -G PIVPN_USER wgadmin
```

### 3. Set Up Group Permissions

```bash
# Make configs accessible to the group
sudo chmod 750 /home/PIVPN_USER
sudo chmod 750 /home/PIVPN_USER/configs
sudo chmod 640 /home/PIVPN_USER/configs/*.conf
```

### 4. Install Restricted Shell

```bash
# Copy the script
sudo cp scripts/restricted-shell.sh /home/wgadmin/restricted-shell.sh
sudo chmod +x /home/wgadmin/restricted-shell.sh
sudo chown wgadmin:wgadmin /home/wgadmin/restricted-shell.sh

# Edit the script to replace placeholders
sudo nano /home/wgadmin/restricted-shell.sh
# Replace: PIVPN_USER, WG_SERVER_HOSTNAME, QR_DOMAIN
```

### 5. Configure Sudo Permissions

```bash
# Copy sudoers file
sudo cp sudoers-wgadmin /etc/sudoers.d/wgadmin

# Edit to replace PIVPN_USER
sudo nano /etc/sudoers.d/wgadmin

# Set correct permissions
sudo chmod 440 /etc/sudoers.d/wgadmin

# Validate
sudo visudo -c
```

### 6. Set Up SSH Key Authentication

Generate an SSH key for the mobile device or copy an existing one:

```bash
# Configure authorized_keys with command restriction
sudo tee /home/wgadmin/.ssh/authorized_keys << EOF
command="/home/wgadmin/restricted-shell.sh" ssh-ed25519 YOUR_PUBLIC_KEY user@device
EOF

sudo chmod 600 /home/wgadmin/.ssh/authorized_keys
sudo chown -R wgadmin:wgadmin /home/wgadmin/.ssh
```

### 7. Create QR Codes Directory

```bash
sudo mkdir -p /var/lib/wg-qrcodes
sudo chown wgadmin:wgadmin /var/lib/wg-qrcodes
sudo chmod 755 /var/lib/wg-qrcodes
```

### 8. Install QR Code HTTP Server

```bash
# Copy service file
sudo cp systemd/wg-qr-server.service /etc/systemd/system/

# Enable and start
sudo systemctl daemon-reload
sudo systemctl enable wg-qr-server.service
sudo systemctl start wg-qr-server.service

# Verify
sudo systemctl status wg-qr-server.service
```

### 9. Install Automatic Cleanup

```bash
# Copy service and timer
sudo cp systemd/wg-qr-cleanup.service /etc/systemd/system/
sudo cp systemd/wg-qr-cleanup.timer /etc/systemd/system/

# Enable and start timer
sudo systemctl daemon-reload
sudo systemctl enable wg-qr-cleanup.timer
sudo systemctl start wg-qr-cleanup.timer

# Verify
sudo systemctl status wg-qr-cleanup.timer
systemctl list-timers wg-qr-cleanup.timer
```

### 10. Configure Reverse Proxy (Optional)

For external HTTPS access to QR codes:

```bash
# Add to your Caddyfile (on reverse proxy server)
codes.example.com {
    reverse_proxy http://WG_SERVER_IP:8888
}

# Reload Caddy
sudo systemctl reload caddy
```

Don't forget to:
- Add DNS record for `codes.example.com` pointing to your reverse proxy
- Update the `QR_DOMAIN` in `restricted-shell.sh`

## Usage

### Connecting

From your mobile device (e.g., using ConnectBot):

```bash
ssh wgadmin@your-wg-server
```

### Available Commands

Once connected, you'll see an interactive shell:

```
=== WireGuard Admin Shell ===
Available commands:
  add <name>           - Add a new WireGuard client
  remove               - Remove a WireGuard client (interactive)
  list                 - List all WireGuard clients
  qr <name>            - Show QR code for a client (terminal)
  qrpng <name>         - Generate QR code PNG file for a client
  qrlist               - List available QR code PNG files
  qrclean <name>       - Delete a QR code PNG file
  clients              - Show connected clients
  status               - Show WireGuard server status
  config <name>        - View client config file
  configs              - List available config files
  help                 - Show this help message
  exit                 - Exit the shell
```

### Example Workflow

1. **Connect** via SSH to wgadmin@server
2. **Add client**: `add laptop`
3. **Generate QR**: `qrpng laptop`
4. **Access QR**: Open browser to `https://codes.example.com/wg-laptop-qr.png`
5. **Scan QR** with WireGuard mobile app
6. **Cleanup**: QR auto-deletes after 10 minutes (or use `qrclean laptop`)

## Security Features

### Restricted Shell
- Only whitelisted commands allowed
- No shell access or system commands
- Prevents command injection
- Path traversal protection

### File Permissions
- Group-based access (not world-readable)
- Restricted user cannot access other system files
- Configs only accessible via sudo with specific paths

### QR Code Security
- Stored in dedicated directory (`/var/lib/wg-qrcodes`)
- Auto-deleted after 10 minutes
- Can be manually cleaned with `qrclean`
- No mixing with system temp files

### SSH Security
- Key-based authentication only
- Command forced via `authorized_keys`
- No direct shell access
- Interactive loop within restricted environment

## Troubleshooting

### SSH Connection Issues

```bash
# Check SSH service
sudo systemctl status sshd

# Test SSH key
ssh -i /path/to/key wgadmin@server

# Check authorized_keys
sudo cat /home/wgadmin/.ssh/authorized_keys
```

### Sudo Permission Errors

```bash
# Validate sudoers
sudo visudo -c

# Check sudoers file
sudo cat /etc/sudoers.d/wgadmin

# Test sudo as wgadmin
sudo -u wgadmin sudo /usr/local/bin/pivpn list
```

### QR Code Server Not Working

```bash
# Check service status
sudo systemctl status wg-qr-server.service

# Check port
sudo netstat -tlnp | grep 8888

# Test locally
curl -I http://localhost:8888/
```

### Cleanup Timer Not Running

```bash
# Check timer status
systemctl list-timers wg-qr-cleanup.timer

# Check last run
sudo journalctl -u wg-qr-cleanup.service -n 20

# Manually trigger
sudo systemctl start wg-qr-cleanup.service
```

### Permission Denied on Configs

```bash
# Check group membership
id wgadmin

# Check directory permissions
ls -ld /home/PIVPN_USER/configs
ls -l /home/PIVPN_USER/configs/

# Verify wgadmin in correct group
sudo usermod -a -G PIVPN_USER wgadmin
```

## Customization

### Change Cleanup Interval

Edit `/etc/systemd/system/wg-qr-cleanup.timer`:

```ini
[Timer]
OnBootSec=5min
OnUnitActiveSec=5min  # Change this value
```

### Change QR Code Lifetime

Edit `/etc/systemd/system/wg-qr-cleanup.service`:

```ini
ExecStart=/usr/bin/find /var/lib/wg-qrcodes -name "wg-*-qr.png" -type f -mmin +10 -delete
# Change +10 to desired minutes
```

Then reload systemd:

```bash
sudo systemctl daemon-reload
sudo systemctl restart wg-qr-cleanup.timer
```

### Change HTTP Server Port

Edit `/etc/systemd/system/wg-qr-server.service`:

```ini
ExecStart=/usr/bin/python3 -m http.server 8888 --directory /var/lib/wg-qrcodes
# Change 8888 to desired port
```

Then:

```bash
sudo systemctl daemon-reload
sudo systemctl restart wg-qr-server.service
```

Don't forget to update:
- `restricted-shell.sh` (help message and qrpng output)
- Reverse proxy configuration
- Firewall rules if applicable

## File Structure

```
wg-admin-shell/
├── README.md                           # This file
├── scripts/
│   └── restricted-shell.sh             # Main restricted shell script
├── systemd/
│   ├── wg-qr-server.service           # QR code HTTP server
│   ├── wg-qr-cleanup.service          # Cleanup service
│   └── wg-qr-cleanup.timer            # Cleanup timer
├── caddy/
│   └── Caddyfile.example              # Example reverse proxy config
└── sudoers-wgadmin                    # Sudo permissions file
```

## License

MIT License - Feel free to use and modify as needed.

## Contributing

Contributions welcome! Please ensure:
- Security best practices are maintained
- Code is well-documented
- Changes are tested on a clean PiVPN installation

## Acknowledgments

- Built for PiVPN (https://pivpn.io/)
- Designed for use with WireGuard VPN
- Tested with ConnectBot SSH client on Android
