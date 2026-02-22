#!/usr/bin/env python3
"""
Restricted HTTP server for WireGuard QR codes
Only allows access from WireGuard tunnel subnet and local network
"""

import os
import sys
import ipaddress
from http.server import SimpleHTTPRequestHandler, HTTPServer
from socketserver import ThreadingMixIn

# Auto-detect allowed networks from PiVPN config
PIVPN_CONFIG = "/etc/pivpn/wireguard/setupVars.conf"
ALLOWED_NETWORKS = []

def load_pivpn_config():
    """Load allowed networks from PiVPN configuration"""
    global ALLOWED_NETWORKS

    if not os.path.exists(PIVPN_CONFIG):
        print(f"Error: PiVPN config not found at {PIVPN_CONFIG}", file=sys.stderr)
        sys.exit(1)

    config = {}
    with open(PIVPN_CONFIG, 'r') as f:
        for line in f:
            line = line.strip()
            if '=' in line and not line.startswith('#'):
                key, value = line.split('=', 1)
                config[key] = value.strip('"')

    # Get tunnel networks
    if 'pivpnNET' in config and 'subnetClass' in config:
        tunnel_net = f"{config['pivpnNET']}/{config['subnetClass']}"
        ALLOWED_NETWORKS.append(ipaddress.ip_network(tunnel_net))
        print(f"Allowing IPv4 tunnel network: {tunnel_net}")

    if 'pivpnNETv6' in config and 'subnetClassv6' in config:
        tunnel_net_v6 = f"{config['pivpnNETv6']}/{config['subnetClassv6']}"
        ALLOWED_NETWORKS.append(ipaddress.ip_network(tunnel_net_v6))
        print(f"Allowing IPv6 tunnel network: {tunnel_net_v6}")

    # Get local network from server's IP
    if 'IPv4addr' in config:
        local_ip = config['IPv4addr'].split('/')[0]
        local_subnet = config['IPv4addr'].split('/')[1] if '/' in config['IPv4addr'] else '24'
        # Calculate network from IP and subnet
        local_net = ipaddress.ip_network(f"{local_ip}/{local_subnet}", strict=False)
        ALLOWED_NETWORKS.append(local_net)
        print(f"Allowing local network: {local_net}")

    if not ALLOWED_NETWORKS:
        print("Error: No allowed networks configured", file=sys.stderr)
        sys.exit(1)

class RestrictedHTTPRequestHandler(SimpleHTTPRequestHandler):
    """HTTP handler that restricts access based on client IP"""

    def is_allowed(self, client_ip):
        """Check if client IP is in allowed networks"""
        try:
            client_addr = ipaddress.ip_address(client_ip)
            for network in ALLOWED_NETWORKS:
                if client_addr in network:
                    return True
            return False
        except ValueError:
            return False

    def do_GET(self):
        """Handle GET request with IP filtering"""
        # Get client IP (handle IPv4-mapped IPv6 addresses)
        client_ip = self.client_address[0]
        if client_ip.startswith('::ffff:'):
            client_ip = client_ip[7:]  # Strip ::ffff: prefix

        if not self.is_allowed(client_ip):
            self.send_error(403, f"Forbidden: Access denied from {client_ip}")
            self.log_message("Access denied from %s", client_ip)
            return

        # Allow access
        super().do_GET()

    def log_message(self, format, *args):
        """Log requests with timestamp"""
        sys.stdout.write("%s - - [%s] %s\n" %
                         (self.address_string(),
                          self.log_date_time_string(),
                          format % args))

class ThreadedHTTPServer(ThreadingMixIn, HTTPServer):
    """Handle requests in separate threads"""
    daemon_threads = True

def main():
    # Load configuration
    load_pivpn_config()

    # Change to QR codes directory
    qr_dir = "/var/lib/wg-qrcodes"
    if not os.path.exists(qr_dir):
        print(f"Error: QR codes directory not found: {qr_dir}", file=sys.stderr)
        sys.exit(1)

    os.chdir(qr_dir)

    # Start server
    port = int(os.environ.get('QR_HTTP_PORT', '8888'))
    server_address = ('', port)

    httpd = ThreadedHTTPServer(server_address, RestrictedHTTPRequestHandler)

    print(f"Starting QR code server on port {port}")
    print(f"Serving directory: {qr_dir}")
    print(f"Allowed networks: {[str(net) for net in ALLOWED_NETWORKS]}")
    print("Ready to accept connections...\n")

    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        print("\nShutting down server...")
        httpd.shutdown()

if __name__ == '__main__':
    main()
