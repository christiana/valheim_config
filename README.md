# Valheim Dedicated Server (Ubuntu, headless) — BepInEx + ValheimPlus

This server was installed with setup_valheim.sh.  
It runs under your normal user via systemd, with BepInEx + ValheimPlus mods, optional ServerSync, nightly backups, and a UFW firewall.

---

## Paths
- Server folder: `~/valheim-server`
- Worlds: `~/.config/unity3d/IronGate/Valheim/worlds`
- Launch script: `~/valheim-server/launch.sh`
- Env config: `/etc/valheim.env` (single source of truth)
- Systemd unit: `/etc/systemd/system/valheim.service`
- Backups (optional, nightly): `~/backups/`

---

## Day-to-day
Check status:  
```bash
sudo systemctl status valheim
```
Live logs:  
```bash
journalctl -u valheim -f
```
Restart after config change:  
```bash
sudo systemctl restart valheim
```

---

## Change server settings
Edit `/etc/valheim.env`:

```bash
SERVER_NAME="MyServer"
WORLD_NAME="MyWorld"
SERVER_PASS="secret"
SERVER_PORT="2457"
SERVER_PUBLIC="0"   # 0=private, 1=public
```
Then apply changes:  
```bash
sudo systemctl restart valheim
```

---

## Ports
Valheim uses the chosen `SERVER_PORT` and the next two ports (`PORT+1`, `PORT+2`), **UDP only**.  
Forward these on your router to this host.  
UFW is already opened locally (default is 2457–2459/udp).

---

## Joining
From a client PC:  
```
steam://connect/<YOUR-PUBLIC-IP>:<SERVER_PORT>
```
If `SERVER_PUBLIC=0`, it won’t appear on the community list — use direct connect or “Add Favorite”.

---

## Updating Valheim
```bash
sudo systemctl stop valheim
/usr/games/steamcmd +force_install_dir "$HOME/valheim-server" +login anonymous +app_update 896660 validate +quit
sudo systemctl start valheim
```

---

## Updating / adding mods
- Mods live under: `~/valheim-server/BepInEx/`
- ValheimPlus config: `~/valheim-server/BepInEx/config/valheim_plus.cfg`
- After changes:  
  ```bash
  sudo systemctl restart valheim
  ```

---

## Backups

Nightly at **03:00**, if enabled (`ENABLE_BACKUP_CRON="true"` in the installer).  
Copies all worlds to `~/backups/` as compressed archives:

```
world_2025-10-07_03-00.tar.gz
world_2025-10-08_03-00.tar.gz
...
```
Manual backup at any time:  
```bash
~/backup_worlds.sh
```

### Restoring a Backup 🧩

If a world is corrupted, lost, or you just want to roll back:

1. **Stop the server**
   ```bash
   sudo systemctl stop valheim
   ```
2. **Pick a backup**
   ```bash
   ls ~/backups
   # Example: world_2025-10-07_03-00.tar.gz
   ```
3. **Extract it**
   ```bash
   tar xzf ~/backups/world_2025-10-07_03-00.tar.gz -C ~/.config/unity3d/IronGate/Valheim/worlds/
   ```
4. **Start the server again**
   ```bash
   sudo systemctl start valheim
   ```

Valheim automatically loads the world defined in `/etc/valheim.env` (`WORLD_NAME="..."`).  
If you want to restore under a new name, rename the `.db` and `.fwl` files in the worlds folder before starting the server.

---

## Troubleshooting
- **Server won’t start**
  - Check logs:
    ```bash
    journalctl -u valheim -f
    ```
  - Common causes:
    - `/etc/valheim.env` missing or has empty values
    - `start_server_bepinex.sh` missing or not executable
    - Router ports not forwarded

- **Mods not loading**
  - Confirm `~/valheim-server/BepInEx/` exists and logs mention “BepInEx loaded”.

---

## Security
- Use a strong password if `SERVER_PUBLIC=1`.
- Prefer `SERVER_PUBLIC=0` (private) for home networks.
- World backups are kept under `~/backups/`; prune old ones manually if needed:  
  ```bash
  find ~/backups -type f -mtime +30 -delete
  ```

---

## Credits
This setup integrates:
- [BepInExPack for Valheim](https://thunderstore.io/package/denikson/BepInExPack_Valheim/)
- [ValheimPlus (Grantapher fork)](https://thunderstore.io/package/Grantapher/ValheimPlus_Grantapher_Temporary/)
- [ServerSync](https://thunderstore.io/package/blaxxun-boomz/ServerSync/)
- SteamCMD for dedicated server deployment

---

Happy Viking! 🛡️  
_“Keep your mead cool and your backups hot.”_

