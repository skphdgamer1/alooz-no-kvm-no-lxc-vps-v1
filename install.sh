#!/usr/bin/env bash
set -Eeuo pipefail
APP_DIR="${ALOOZ_DIR:-$HOME/alooz-hosting}"
REPO="${ALOOZ_REPO:-}"
BRANCH="${ALOOZ_BRANCH:-main}"
RAW_BASE="${ALOOZ_RAW_BASE:-}"
BLUE='\033[1;34m'; CYAN='\033[1;36m'; GREEN='\033[1;32m'; RED='\033[1;31m'; RESET='\033[0m'
banner(){ clear 2>/dev/null || true; printf "${CYAN}"; echo '    _    _     ___   ___ ____  '; echo '   / \  | |   / _ \ / _ \___ \ '; echo '  / _ \ | |  | | | | | | |__) |'; echo ' / ___ \| |__| |_| | |_| / __/ '; echo '/_/   \_\_____\___/ \___/_____|'; echo; echo '          ALOOZ HOSTING'; printf "${RESET}"; }
pause(){ read -rp "Press Enter to continue..." _; }
need_root_or_user(){ command -v node >/dev/null 2>&1 || { echo "Node.js 18+ is required. Install Node.js first."; exit 1; }; }
get_repo(){ if [[ -n "$REPO" ]]; then return; fi; read -rp "GitHub repository URL (https://github.com/user/repo): " REPO; [[ "$REPO" =~ ^https://github.com/[^/]+/[^/]+(\.git)?$ ]] || { echo "Invalid GitHub URL"; exit 1; }; }
fetch_code(){ mkdir -p "$APP_DIR"; local url; if [[ -n "$RAW_BASE" ]]; then url="$RAW_BASE/panel.js"; else local slug; slug="${REPO#https://github.com/}"; slug="${slug%.git}"; url="https://raw.githubusercontent.com/$slug/$BRANCH/panel.js"; fi; curl -fL "$url" -o "$APP_DIR/panel.js"; }
write_config(){
 mkdir -p "$APP_DIR"; chmod 700 "$APP_DIR"
 local salt hash
 salt="$(openssl rand -hex 16)"
 hash="$(ADMIN_PASS="$ADMIN_PASS" SALT="$salt" node -e "const c=require('crypto');process.stdout.write(c.scryptSync(process.env.ADMIN_PASS,process.env.SALT,64).toString('hex'))")"
 cat > "$APP_DIR/config.json" <<EOF
{"username":"$ADMIN_USER","passwordHash":"$salt:$hash","domain":"$DOMAIN","port":$PORT}
EOF
 chmod 600 "$APP_DIR/config.json"
}
service_install(){
 if command -v systemctl >/dev/null 2>&1 && [[ "$(id -u)" == 0 ]]; then
 cat >/etc/systemd/system/alooz-panel.service <<EOF
[Unit]
Description=ALOOZ HOSTING Panel
After=network.target
[Service]
Type=simple
WorkingDirectory=$APP_DIR
ExecStart=$(command -v node) $APP_DIR/panel.js
Restart=always
RestartSec=4
Environment=ALOOZ_HOME=$APP_DIR
[Install]
WantedBy=multi-user.target
EOF
 systemctl daemon-reload; systemctl enable --now alooz-panel
 else
 echo "systemd/root not available. Start manually: node $APP_DIR/panel.js"
 fi
}
install_flow(){
 banner; echo "${GREEN}Automatic installation${RESET}"
 get_repo
 read -rp "Panel domain (example: panel.example.com; use IP/localhost if no domain): " DOMAIN
 read -rp "Panel port [3000]: " PORT; PORT="${PORT:-3000}"
 [[ "$PORT" =~ ^[0-9]+$ ]] && ((PORT>0 && PORT<65536)) || { echo "Invalid port"; exit 1; }
 read -rp "Admin username: " ADMIN_USER; [[ "$ADMIN_USER" =~ ^[a-zA-Z0-9_.-]{3,32}$ ]] || { echo "Use 3-32 letters/numbers/._-"; exit 1; }
 read -rsp "Admin password (minimum 12 characters): " ADMIN_PASS; echo; [[ ${#ADMIN_PASS} -ge 12 ]] || { echo "Password too short"; exit 1; }
 echo "Downloading panel code..."; fetch_code
 write_config; service_install
 echo; echo "${GREEN}Installation completed.${RESET}"
 echo "Panel URL: http://${DOMAIN}:${PORT} (configure DNS + HTTPS reverse proxy for public use)"
 echo "Install path: $APP_DIR"
}
menu(){
 while true; do banner; echo " MANAGEMENT MENU"; echo " 1. Reset Admin Password & Username"; echo " 2. Update full system"; echo " 3. Reset panel domain"; echo " 4. Reinstall full panel"; echo " 5. Panel status"; echo " 6. VPS resource"; echo " 7. Uninstall full system"; echo " 8. Exit"; echo
 read -rp "Select option [1-8]: " n
 case "$n" in
 1) read -rp "New admin username: " ADMIN_USER; read -rsp "New admin password: " ADMIN_PASS; echo; [[ "$ADMIN_USER" =~ ^[a-zA-Z0-9_.-]{3,32}$ && ${#ADMIN_PASS} -ge 12 ]] || { echo "Invalid username/password"; pause; continue; }; node - "$APP_DIR/config.json" "$ADMIN_USER" "$ADMIN_PASS" <<'NODE'
const fs=require('fs'),c=require('crypto'),p=process.argv[2],u=process.argv[3],pw=process.argv[4],d=JSON.parse(fs.readFileSync(p));let s=c.randomBytes(16).toString('hex');d.username=u;d.passwordHash=s+':'+c.scryptSync(pw,s,64).toString('hex');fs.writeFileSync(p,JSON.stringify(d,null,2),{mode:0o600});
NODE
 systemctl restart alooz-panel 2>/dev/null || true; echo "Admin credentials updated."; pause;;
 2) [[ -n "$REPO" ]] || get_repo; fetch_code; systemctl restart alooz-panel 2>/dev/null || true; echo "Panel code updated."; pause;;
 3) read -rp "New panel domain: " DOMAIN; [[ -n "$DOMAIN" ]] || { echo "Domain cannot be empty"; pause; continue; }; node - "$APP_DIR/config.json" "$DOMAIN" <<'NODE'
const fs=require('fs'),p=process.argv[2],d=JSON.parse(fs.readFileSync(p));d.domain=process.argv[3];fs.writeFileSync(p,JSON.stringify(d,null,2),{mode:0o600});
NODE
 systemctl restart alooz-panel 2>/dev/null || true; echo "Domain setting updated. Ensure DNS points to this VPS and configure HTTPS proxy."; pause;;
 4) read -rp "This replaces panel.js and config. Server data file is preserved. Continue? [y/N]: " ok; if [[ "$ok" =~ ^[Yy]$ ]]; then fetch_code; systemctl restart alooz-panel 2>/dev/null || true; echo "Panel code reinstalled; credentials/config preserved."; fi; pause;;
 5) if command -v systemctl >/dev/null 2>&1; then systemctl --no-pager status alooz-panel || true; else pgrep -af 'panel.js' || true; fi; pause;;
 6) echo "Hostname: $(hostname)"; echo "OS: $(uname -sr)"; echo "Uptime: $(uptime -p 2>/dev/null || uptime)"; echo "CPU: $(nproc 2>/dev/null || echo unknown) cores"; free -h 2>/dev/null || true; df -h "$APP_DIR" 2>/dev/null || true; pause;;
 7) read -rp "Type DELETE to remove ALOOZ panel, service and data: " ok; if [[ "$ok" == "DELETE" ]]; then systemctl disable --now alooz-panel 2>/dev/null || true; rm -f /etc/systemd/system/alooz-panel.service; systemctl daemon-reload 2>/dev/null || true; rm -rf "$APP_DIR"; echo "ALOOZ Panel removed."; exit 0; fi; pause;;
 8) echo "Goodbye."; exit 0;;
 *) echo "Invalid option."; sleep 1;;
 esac
 done
}
if [[ "${1:-}" == "menu" ]]; then menu; else
 need_root_or_user
 install_flow
 echo
 if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet alooz-panel 2>/dev/null; then echo "Panel service: RUNNING"; fi
 menu
fi
