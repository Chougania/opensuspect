# INCOGNITO multi-room server manager

This branch adds the first server-side building block for simultaneous rooms.

## Architecture

- One lightweight Python lobby directory listens on TCP 12501.
- Each room is a separate Godot dedicated-server process.
- Each process has its own SceneTree, ENet peer, player list and game state.
- Room UDP ports are allocated from 12600-12649.
- Room codes are six characters; public rooms appear in GET /api/rooms.
- A room is removed from the directory when its process exits.
- Each game process writes a diagnostic log to `/home/chougan2/INCOGNITO/room-CODE.log`.
- The manager starts with a maximum of 20 rooms; each Godot process currently accepts up to 20 players.

This process isolation is intentional: the current Godot game uses global autoloads and a single SceneTree. Running multiple rooms inside one process would mix player state unless the game were refactored around per-room instances.

## Raspberry Pi installation

Copy `server/lobby_manager.py` to `/home/chougan2/INCOGNITO/lobby_manager.py`, then copy `server/incognito-lobby.service` to `/etc/systemd/system/incognito-lobby.service`.

Check that the paths in the service match the actual Godot server binary and PCK. Then:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now incognito-lobby
sudo systemctl status incognito-lobby
journalctl -u incognito-lobby -f
```

Health check (from the Pi):

```bash
curl http://127.0.0.1:12501/health
curl http://127.0.0.1:12501/api/rooms
```

## Network requirements

On the router/firewall, forward:
- TCP 12501 to the Pi for the lobby directory API.
- UDP 12600-12649 to the Pi for game instances.

The hostname `incognito-game.duckdns.org` must resolve to the public IP. DuckDNS only updates DNS; it does not tunnel TCP/UDP traffic and does not bypass CGNAT. If the ISP uses CGNAT, public port forwarding will not work without a suitable public ingress/VPN solution.

## API

- `GET /health`
- `GET /api/rooms` — public rooms only
- `GET /api/rooms/CODE` — room lookup
- `POST /api/rooms` with JSON `{"name":"Room name","public":true}` — starts a dedicated Godot process and returns `code`, `host`, `port`.

The Godot 3.5 main menu now calls this API to create rooms, join by six-character code, and list public rooms. The room creator automatically connects to the new instance; the existing server-side first-player logic makes that player the lobby owner. The public list currently shows room names, codes and maximum capacity; live player counts are not yet reported by each game process.
