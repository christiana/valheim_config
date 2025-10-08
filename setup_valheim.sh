#!/usr/bin/env bash
set -euo pipefail

###############################################################################
# CONFIG — adjust as you like
###############################################################################
SERVER_NAME="AskotopiaServer"
WORLD_NAME="Askotopia"
SERVER_PASS="mandag"
SERVER_PORT="2457"      # Valheim uses PORT, PORT+1, PORT+2
SERVER_PUBLIC="0"       # 0 = private, 1 = public

# Thunderstore package PAGES (we'll resolve the current version at runtime)
BEPINEX_URL="https://thunderstore.io/c/valheim/p/denikson/BepInExPack_Valheim/"
VALHEIMPLUS_URL="https://thunderstore.io/c/valheim/p/Grantapher/ValheimPlus_Grantapher_Temporary/"

# ServerSync is optional; you can enable later by setting to "true"
INSTALL_SERVERSYNC="false"
SERVERSYNC_URL_PRIMARY="https://thunderstore.io/c/valheim/p/blaxxun-boomz/ServerSync/"
SERVERSYNC_URL_FALLBACK="https://thunderstore.io/c/valheim/p/DrakeMods/ServerSync/"

# Paths / ownership
SERVICE_USER="$(whoami)"                 # run the server as THIS user
HOME_DIR="$HOME"
INSTALL_DIR="${HOME_DIR}/valheim-server"
STEAMCMD="/usr/games/steamcmd"

# System toggles
SETUP_UFW="true"
ENABLE_BACKUP_CRON="true"                # nightly 03:00 backup
###############################################################################

echo "==> Installing as user: ${SERVICE_USER}"
echo "==> Server folder will be: ${INSTALL_DIR}"

###############################################################################
# SUDO warm-up (cached for subsequent calls)
###############################################################################
sudo -v

###############################################################################
# Helpers
###############################################################################
# Follow redirects & fail loudly (used for ZIP downloads)
dl() {
  # usage: dl "URL" "outfile.zip"
  curl -fL --retry 3 --retry-delay 2 -o "$2" "$1"
}

# Resolve the latest version from a Thunderstore package page by reading the
# "Dependency string <owner>-<package>-<version>" shown on that page.
resolve_dep_version() {
  # usage: resolve_dep_version "PAGE_URL" "owner" "package"
  local page_url="$1" owner="$2" pkg="$3"
  local ver
  ver="$(curl -fsSL "$page_url"         | grep -Eo "Dependency string[[:space:]]+${owner}-${pkg}-[0-9.]+"         | sed -E "s/.*${owner}-${pkg}-//"         | head -n1)"
  if [[ -z "${ver}" ]]; then
    # Fallback: scan for owner-package-version anywhere on page
    ver="$(curl -fsSL "$page_url"         | grep -Eo "${owner}-${pkg}-[0-9.]+"         | sed -E "s/.*${owner}-${pkg}-//"         | head -n1)"
  fi
  printf '%s' "${ver}"
}

# Strip CRs/whitespace and any trailing punctuation from a version string
sanitize_ver() {
  # usage: sanitize_ver "5.4.2333."  -> "5.4.2333"
  printf '%s' "$1"     | tr -d '
'     | sed -E 's/[[:space:]]+$//'     | sed -E 's/[^0-9.]*$//'     | sed -E 's/[.]+$//'
}

# Resolve ServerSync with fallback (returns "owner pkg ver" or nonzero)
resolve_serversync() {
  local ver
  ver="$(sanitize_ver "$(resolve_dep_version "$SERVERSYNC_URL_PRIMARY" "blaxxun-boomz" "ServerSync")")"
  if [[ -n "$ver" ]]; then
    echo "blaxxun-boomz ServerSync $ver"
    return 0
  fi
  ver="$(sanitize_ver "$(resolve_dep_version "$SERVERSYNC_URL_FALLBACK" "DrakeMods" "ServerSync")")"
  if [[ -n "$ver" ]]; then
    echo "DrakeMods ServerSync $ver"
    return 0
  fi
  return 1
}

###############################################################################
# 1) System packages (root)
###############################################################################
sudo add-apt-repository -y multiverse || true
sudo dpkg --add-architecture i386 || true
sudo apt-get update -y
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y steamcmd unzip curl wget jq ufw cron rsync
sudo systemctl enable --now cron

###############################################################################
# 2) Prepare server folder (user)
###############################################################################
mkdir -p "${INSTALL_DIR}"
cd "${INSTALL_DIR}"

###############################################################################
# 3) Environment file (single source of truth)
###############################################################################
sudo tee /etc/valheim.env >/dev/null <<EOF
SERVER_NAME="${SERVER_NAME}"
WORLD_NAME="${WORLD_NAME}"
SERVER_PASS="${SERVER_PASS}"
SERVER_PORT="${SERVER_PORT}"
SERVER_PUBLIC="${SERVER_PUBLIC}"
EOF
sudo chmod 0644 /etc/valheim.env

###############################################################################
# 4) Download Valheim Dedicated Server (user)
###############################################################################
echo "==> Downloading Valheim Dedicated Server from Steam (AppID 896660)"
"${STEAMCMD}" +force_install_dir "${INSTALL_DIR}" +login anonymous +app_update 896660 validate +quit

###############################################################################
# 5) Mods from Thunderstore — resolve version -> build concrete download URL
###############################################################################
# --- BepInEx ---
echo "==> Resolving BepInEx version from ${BEPINEX_URL}"
BEPINEX_OWNER="denikson"
BEPINEX_PKG="BepInExPack_Valheim"
BEPINEX_VER="$(sanitize_ver "$(resolve_dep_version "$BEPINEX_URL" "$BEPINEX_OWNER" "$BEPINEX_PKG")")"
if [[ -z "$BEPINEX_VER" ]]; then
  echo "ERROR: Could not resolve BepInEx version from ${BEPINEX_URL}" >&2
  exit 20
fi
echo "    -> ${BEPINEX_VER}"
BEPINEX_DL="https://thunderstore.io/package/download/${BEPINEX_OWNER}/${BEPINEX_PKG}/${BEPINEX_VER}/"
echo "==> Installing BepInEx (${BEPINEX_DL})"
dl "${BEPINEX_DL}" "bepinex.zip"
unzip -o bepinex.zip
rm -f bepinex.zip

# Normalize BepInEx pack extraction (sync out of BepInExPack_Valheim/)
if [ -d "${INSTALL_DIR}/BepInExPack_Valheim" ]; then
  rsync -a --ignore-existing "${INSTALL_DIR}/BepInExPack_Valheim"/ "${INSTALL_DIR}/"
  rm -rf "${INSTALL_DIR}/BepInExPack_Valheim"
fi
chmod +x "${INSTALL_DIR}/start_server_bepinex.sh" 2>/dev/null || true

# --- ValheimPlus (Grantapher fork) ---
echo "==> Resolving ValheimPlus version from ${VALHEIMPLUS_URL}"
VPLUS_OWNER="Grantapher"
VPLUS_PKG="ValheimPlus_Grantapher_Temporary"
VPLUS_VER="$(sanitize_ver "$(resolve_dep_version "$VALHEIMPLUS_URL" "$VPLUS_OWNER" "$VPLUS_PKG")")"
if [[ -z "$VPLUS_VER" ]]; then
  echo "ERROR: Could not resolve ValheimPlus version from ${VALHEIMPLUS_URL}" >&2
  exit 21
fi
echo "    -> ${VPLUS_VER}"
VPLUS_DL="https://thunderstore.io/package/download/${VPLUS_OWNER}/${VPLUS_PKG}/${VPLUS_VER}/"
echo "==> Installing ValheimPlus (${VPLUS_DL})"
dl "${VPLUS_DL}" "valheimplus.zip"
unzip -o valheimplus.zip -d BepInEx
rm -f valheimplus.zip

# Normalize ValheimPlus nested path (collapse BepInEx/BepInEx/ → BepInEx/)
if [ -d "${INSTALL_DIR}/BepInEx/BepInEx" ]; then
  rsync -a --ignore-existing "${INSTALL_DIR}/BepInEx/BepInEx"/ "${INSTALL_DIR}/BepInEx/"
  rm -rf "${INSTALL_DIR}/BepInEx/BepInEx"
fi

# --- ServerSync (optional with fallback) ---
if [[ "${INSTALL_SERVERSYNC}" == "true" ]]; then
  echo "==> Resolving ServerSync (primary: blaxxun-boomz, fallback: DrakeMods)"
  if read -r SS_OWNER SS_PKG SS_VER < <(resolve_serversync); then
    echo "    -> ${SS_OWNER}/${SS_PKG} ${SS_VER}"
    SS_DL="https://thunderstore.io/package/download/${SS_OWNER}/${SS_PKG}/${SS_VER}/"
    echo "==> Installing ServerSync (${SS_DL})"
    dl "${SS_DL}" "serversync.zip"
    unzip -o serversync.zip -d BepInEx
    rm -f serversync.zip
  else
    echo "WARNING: Could not resolve ServerSync from either:"
    echo "  - ${SERVERSYNC_URL_PRIMARY}"
    echo "  - ${SERVERSYNC_URL_FALLBACK}"
    echo "Skipping ServerSync."
  fi
fi

chmod +x "${INSTALL_DIR}/valheim_server.x86_64" 2>/dev/null || true
[[ -f "${INSTALL_DIR}/start_server_bepinex.sh" ]] && chmod +x "${INSTALL_DIR}/start_server_bepinex.sh"

###############################################################################
# 6) Launch wrapper (strict env validation; no inline defaults)
###############################################################################
cat > "${INSTALL_DIR}/launch.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

if [[ -f /etc/valheim.env ]]; then
  # shellcheck disable=SC1091
  source /etc/valheim.env
else
  echo "ERROR: /etc/valheim.env not found." >&2
  exit 1
fi

require() { local n="$1"; if [[ -z "${!n:-}" ]]; then echo "Missing ${n}" >&2; exit 2; fi; }
for v in SERVER_NAME SERVER_PORT WORLD_NAME SERVER_PASS SERVER_PUBLIC; do require "$v"; done

if ! [[ "$SERVER_PORT" =~ ^[0-9]+$ ]] || (( SERVER_PORT < 1 || SERVER_PORT > 65535 )); then
  echo "Invalid port: $SERVER_PORT" >&2; exit 3
fi

if [[ "$SERVER_PUBLIC" != "0" && "$SERVER_PUBLIC" != "1" ]]; then
  echo "SERVER_PUBLIC must be 0 or 1" >&2; exit 4
fi

if [[ ! -x "./start_server_bepinex.sh" ]]; then
  echo "start_server_bepinex.sh not found or not executable." >&2
  exit 5
fi

exec bash ./start_server_bepinex.sh   -nographics -batchmode   -name "$SERVER_NAME"   -port "$SERVER_PORT"   -world "$WORLD_NAME"   -password "$SERVER_PASS"   -public "$SERVER_PUBLIC"
EOF
chmod +x "${INSTALL_DIR}/launch.sh"

###############################################################################
# 7) systemd unit (root) — runs AS YOUR USER
###############################################################################
sudo tee /etc/systemd/system/valheim.service >/dev/null <<EOF
[Unit]
Description=Valheim Dedicated Server (BepInEx + Mods)
After=network.target

[Service]
Type=simple
User=${SERVICE_USER}
WorkingDirectory=${INSTALL_DIR}
EnvironmentFile=/etc/valheim.env
ExecStart=${INSTALL_DIR}/launch.sh
Restart=on-failure
RestartSec=15
LimitNOFILE=65535
Environment="PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/usr/games"

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload

###############################################################################
# 8) UFW firewall
###############################################################################
if [[ "${SETUP_UFW}" == "true" ]]; then
  sudo ufw allow "${SERVER_PORT}:$((SERVER_PORT+2))"/udp || true
  sudo ufw allow OpenSSH || true
  sudo ufw --force enable || true
fi

###############################################################################
# 9) Optional nightly backups (03:00)
###############################################################################
if [[ "${ENABLE_BACKUP_CRON}" == "true" ]]; then
  mkdir -p "${HOME_DIR}/backups"
  cat > "${HOME_DIR}/backup_worlds.sh" <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
STAMP="$(date +%F_%H-%M)"
SRC="${HOME}/.config/unity3d/IronGate/Valheim/worlds"
DST="${HOME}/backups"
mkdir -p "${DST}"
tar czf "${DST}/world_${STAMP}.tar.gz" -C "${SRC}" . || true
EOS
  chmod +x "${HOME_DIR}/backup_worlds.sh"

  # Add cron entry once (avoid duplicates)
  if ! crontab -l 2>/dev/null | grep -Fq "${HOME}/backup_worlds.sh"; then
    ( crontab -l 2>/dev/null; echo "0 3 * * * ${HOME}/backup_worlds.sh" ) | crontab -
  fi
fi


###############################################################################
# 10) Enable & start service
###############################################################################
sudo systemctl enable valheim
sudo systemctl restart valheim

echo
echo "=== DONE ==="
echo "Service:   sudo systemctl status valheim"
echo "Logs:      journalctl -u valheim -f"
echo "Folder:    ${INSTALL_DIR}"
echo "Worlds:    ${HOME_DIR}/.config/unity3d/IronGate/Valheim/worlds"
echo "UFW:       UDP ${SERVER_PORT}–$((SERVER_PORT+2))"
echo "Join:      steam://connect/<YOUR-PUBLIC-IP>:${SERVER_PORT}"
