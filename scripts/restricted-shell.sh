#!/bin/bash
# Restricted shell for WireGuard administration

# Get the original SSH command
ORIG_CMD="$SSH_ORIGINAL_COMMAND"

# QR codes directory
QR_DIR="/var/lib/wg-qrcodes"

# Load environment variables if present
if [ -f ~/.config/environment ]; then
    source ~/.config/environment
fi

# Auto-detect PiVPN configuration
PIVPN_CONFIG="/etc/pivpn/wireguard/setupVars.conf"
if [ -f "$PIVPN_CONFIG" ]; then
    # Source the config to get variables
    source <(grep -E "^(install_user|install_home|pivpnHOST|pivpnNET|subnetClass)=" "$PIVPN_CONFIG")
    PIVPN_USER="$install_user"
    PIVPN_HOME="$install_home"
    WG_HOSTNAME="$pivpnHOST"
    PIVPN_NET="$pivpnNET"
    SUBNET_CLASS="$subnetClass"
else
    # Fallback if config not found
    PIVPN_USER="${PIVPN_USER:-pivpn}"
    PIVPN_HOME="${PIVPN_HOME:-/home/$PIVPN_USER}"
    WG_HOSTNAME="${WG_HOSTNAME:-$(hostname -f)}"
    PIVPN_NET="${PIVPN_NET:-10.0.0.0}"
    SUBNET_CLASS="${SUBNET_CLASS:-24}"
fi

# QR code URL configuration - use hostname by default for local/tunnel access
QR_DOMAIN="${QR_DOMAIN:-$(hostname)}"
QR_URL_SCHEME="${QR_URL_SCHEME:-http}"
QR_PORT="${QR_PORT:-8888}"

# Build QR URL
if [ "$QR_URL_SCHEME" = "https" ]; then
    # HTTPS always without port (reverse proxy handles it)
    QR_BASE_URL="https://${QR_DOMAIN}"
else
    # HTTP needs explicit port
    QR_BASE_URL="http://${QR_DOMAIN}:${QR_PORT}"
fi

# Function to show help
show_help() {
    echo "=== WireGuard Admin Shell ==="
    echo "Available commands:"
    echo "  add <name>           - Add a new WireGuard client"
    echo "  remove               - Remove a WireGuard client (interactive)"
    echo "  list                 - List all WireGuard clients"
    echo "  qr <name>            - Show QR code for a client (terminal)"
    echo "  qrpng <name>         - Generate QR code PNG file for a client"
    echo "  qrlist               - List available QR code PNG files"
    echo "  qrclean <name>       - Delete a QR code PNG file"
    echo "  share <name>         - Display config for copy/paste (for Bitwarden Send)"
    echo "  clients              - Show connected clients"
    echo "  status               - Show WireGuard server status"
    echo "  config <name>        - View client config file"
    echo "  configs              - List available config files"
    echo "  help                 - Show this help message"
    echo "  exit                 - Exit the shell"
    echo ""
    echo "QR codes: ${QR_BASE_URL}/wg-<name>-qr.png"
    echo "(Only accessible from tunnel or local network, auto-deleted after 10 min)"
}

# Function to execute command
execute_cmd() {
    local CMD=$(echo "$1" | awk '{print $1}')
    local ARGS=$(echo "$1" | cut -d' ' -f2-)
    
    case "$CMD" in
        add)
            if [ -z "$ARGS" ] || [ "$ARGS" = "$CMD" ]; then
                echo "Error: Client name required"
                echo "Usage: add <name>"
                return 1
            fi
            sudo /usr/local/bin/pivpn add -n "$ARGS"
            ;;
        remove)
            sudo /usr/local/bin/pivpn remove
            ;;
        list)
            sudo /usr/local/bin/pivpn list
            ;;
        qr)
            if [ -z "$ARGS" ] || [ "$ARGS" = "$CMD" ]; then
                echo "Error: Client name required"
                echo "Usage: qr <name>"
                return 1
            fi
            sudo /usr/local/bin/pivpn -qr "$ARGS"
            ;;
        qrpng)
            if [ -z "$ARGS" ] || [ "$ARGS" = "$CMD" ]; then
                echo "Error: Client name required"
                echo "Usage: qrpng <name>"
                return 1
            fi
            CLEAN_NAME=$(basename "$ARGS")
            CONFIG_PATH="${PIVPN_HOME}/configs/${CLEAN_NAME}.conf"
            if sudo test -f "$CONFIG_PATH"; then
                OUTPUT_FILE="${QR_DIR}/wg-${CLEAN_NAME}-qr.png"
                sudo /usr/bin/qrencode -t PNG -o "$OUTPUT_FILE" -r "$CONFIG_PATH"
                sudo chown wgadmin:wgadmin "$OUTPUT_FILE"
                sudo chmod 644 "$OUTPUT_FILE"
                echo "QR code generated successfully! (will auto-delete in 10 minutes)"
                echo ""
                echo "Access via browser (tunnel/local network only):"
                echo "  ${QR_BASE_URL}/wg-${CLEAN_NAME}-qr.png"
                echo ""
                echo "Note: QR codes are only accessible from:"
                echo "  - WireGuard tunnel (${PIVPN_NET}/${SUBNET_CLASS})"
                echo "  - Local network"
                echo ""
                echo "Or use 'share ${CLEAN_NAME}' to get the config for Bitwarden Send"
            else
                echo "Error: Config file not found: ${CLEAN_NAME}.conf"
                return 1
            fi
            ;;
        qrlist)
            echo "Available QR code PNG files:"
            if ls "${QR_DIR}"/*.png 1>/dev/null 2>&1; then
                ls -1h "${QR_DIR}"/*.png | xargs -n1 basename
            else
                echo "No QR codes found"
            fi
            ;;
        qrclean)
            if [ -z "$ARGS" ] || [ "$ARGS" = "$CMD" ]; then
                echo "Error: Client name required"
                echo "Usage: qrclean <name>"
                return 1
            fi
            CLEAN_NAME=$(basename "$ARGS")
            QR_FILE="${QR_DIR}/wg-${CLEAN_NAME}-qr.png"
            if [ -f "$QR_FILE" ]; then
                rm "$QR_FILE"
                echo "QR code deleted: wg-${CLEAN_NAME}-qr.png"
            else
                echo "Error: QR code not found: wg-${CLEAN_NAME}-qr.png"
                return 1
            fi
            ;;
        share)
            if [ -z "$ARGS" ] || [ "$ARGS" = "$CMD" ]; then
                echo "Error: Client name required"
                echo "Usage: share <name>"
                return 1
            fi
            CLEAN_NAME=$(basename "$ARGS")
            CONFIG_PATH="${PIVPN_HOME}/configs/${CLEAN_NAME}.conf"
            if sudo test -f "$CONFIG_PATH"; then
                echo "========================================"
                echo "WireGuard Config: ${CLEAN_NAME}"
                echo "========================================"
                echo ""
                sudo /bin/cat "$CONFIG_PATH"
                echo ""
                echo "========================================"
                echo ""
                echo "Instructions:"
                echo "1. Long-press in ConnectBot to select text"
                echo "2. Select all config text above"
                echo "3. Copy to clipboard"
                echo "4. Create Bitwarden Send with the config"
                echo "5. Share the Send link with your friend"
                echo ""
                echo "Security: Use Bitwarden Send with:"
                echo "  - Password protection (optional)"
                echo "  - 1-hour expiration"
                echo "  - Max 1-2 access count"
            else
                echo "Error: Config file not found: ${CLEAN_NAME}.conf"
                return 1
            fi
            ;;
        clients)
            sudo /usr/local/bin/pivpn clients
            ;;
        status)
            sudo /usr/bin/wg show wg0
            ;;
        config)
            if [ -z "$ARGS" ] || [ "$ARGS" = "$CMD" ]; then
                echo "Error: Client name required"
                echo "Usage: config <name>"
                return 1
            fi
            # Only allow reading from configs directory, prevent path traversal
            CLEAN_NAME=$(basename "$ARGS")
            CONFIG_PATH="${PIVPN_HOME}/configs/${CLEAN_NAME}.conf"
            if sudo test -f "$CONFIG_PATH"; then
                sudo /bin/cat "$CONFIG_PATH"
            else
                echo "Error: Config file not found: ${CLEAN_NAME}.conf"
                return 1
            fi
            ;;
        configs)
            local configs=$(sudo /usr/bin/find "${PIVPN_HOME}/configs/" -maxdepth 1 -name "*.conf" -type f 2>/dev/null)
            if [ -n "$configs" ]; then
                echo "$configs" | xargs -n1 basename | sed 's/.conf$//'
            else
                echo "No config files found"
            fi
            ;;
        help|"")
            show_help
            ;;
        exit|quit|logout)
            echo "Goodbye!"
            exit 0
            ;;
        *)
            echo "Error: Unknown command '$CMD'"
            echo "Type 'help' to see available commands"
            return 1
            ;;
    esac
}

# If no command specified (interactive mode)
if [ -z "$ORIG_CMD" ]; then
    show_help
    # Interactive loop
    while true; do
        echo -n "wg> "
        read -r INPUT
        
        # Check if read failed (connection closed)
        if [ $? -ne 0 ]; then
            exit 0
        fi
        
        # Skip empty lines
        [ -z "$INPUT" ] && continue
        
        # Check for exit commands
        case "$INPUT" in
            exit|quit|logout)
                echo "Goodbye!"
                exit 0
                ;;
        esac
        
        # Execute the command
        execute_cmd "$INPUT"
    done
else
    # Non-interactive mode (command passed via SSH)
    execute_cmd "$ORIG_CMD"
fi
