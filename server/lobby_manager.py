#!/usr/bin/env python3
"""INCOGNITO room directory and isolated Godot server process manager.

Run on the Raspberry Pi. Each room gets its own Godot dedicated-server process
and UDP port, so rooms never share a SceneTree or ENet peer.
"""
from __future__ import annotations

import json
import os
import secrets
import signal
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

HOST = os.environ.get("INCOGNITO_LOBBY_HOST", "0.0.0.0")
HTTP_PORT = int(os.environ.get("INCOGNITO_LOBBY_PORT", "12501"))
GAME_HOST = os.environ.get("INCOGNITO_GAME_HOST", "incognito-game.duckdns.org")
GAME_PORT_BASE = int(os.environ.get("INCOGNITO_GAME_PORT_BASE", "12600"))
GAME_PORT_COUNT = int(os.environ.get("INCOGNITO_GAME_PORT_COUNT", "50"))
MAX_ROOMS = int(os.environ.get("INCOGNITO_MAX_ROOMS", "20"))
MAX_PLAYERS = 20
SERVER_BIN = os.environ.get("INCOGNITO_SERVER_BIN", "/home/chougan2/godot-server-arm64/bin/godot_server.x11.opt.64")
MAIN_PACK = os.environ.get("INCOGNITO_MAIN_PACK", "/home/chougan2/INCOGNITO/INCOGNITO.pck")
ROOMS: dict[str, dict[str, Any]] = {}
LOCK = threading.RLock()
RATE_LIMIT: dict[str, list[float]] = {}


def _clean_dead_rooms() -> None:
    with LOCK:
        dead = [code for code, room in ROOMS.items()
                if room["process"].poll() is not None]
        for code in dead:
            ROOMS.pop(code, None)


def _allocate_port() -> int | None:
    used = {room["port"] for room in ROOMS.values()}
    for port in range(GAME_PORT_BASE, GAME_PORT_BASE + GAME_PORT_COUNT):
        if port not in used:
            return port
    return None


def _new_code() -> str:
    alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    while True:
        code = "".join(secrets.choice(alphabet) for _ in range(6))
        if code not in ROOMS:
            return code


def _rate_allowed(ip: str) -> bool:
    now = time.time()
    entries = [stamp for stamp in RATE_LIMIT.get(ip, []) if now - stamp < 60]
    if len(entries) >= 5:
        RATE_LIMIT[ip] = entries
        return False
    entries.append(now)
    RATE_LIMIT[ip] = entries
    return True


class Handler(BaseHTTPRequestHandler):
    server_version = "INCOGNITO-Lobby/1.0"

    def log_message(self, fmt: str, *args: Any) -> None:
        print("%s - %s" % (self.address_string(), fmt % args), flush=True)

    def _send(self, status: int, payload: dict[str, Any]) -> None:
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.end_headers()
        self.wfile.write(body)

    def _body(self) -> dict[str, Any]:
        length = min(int(self.headers.get("Content-Length", "0")), 4096)
        if length <= 0:
            return {}
        value = json.loads(self.rfile.read(length).decode("utf-8"))
        return value if isinstance(value, dict) else {}

    def do_OPTIONS(self) -> None:
        self._send(204, {})

    def do_GET(self) -> None:
        _clean_dead_rooms()
        path = urlparse(self.path).path
        if path == "/health":
            self._send(200, {"ok": True, "service": "incognito-lobby"})
            return
        if path == "/api/rooms":
            with LOCK:
                rooms = [{
                    "code": code,
                    "name": room["name"],
                    "host": GAME_HOST,
                    "port": room["port"],
                    "players_max": MAX_PLAYERS,
                    "public": room["public"],
                    "status": "running",
                } for code, room in ROOMS.items() if room["public"]]
            self._send(200, {"rooms": rooms})
            return
        if path.startswith("/api/rooms/"):
            code = path.rsplit("/", 1)[-1].upper()
            with LOCK:
                room = ROOMS.get(code)
                if room is None or room["process"].poll() is not None:
                    self._send(404, {"error": "room_not_found"})
                    return
                self._send(200, {
                    "code": code, "name": room["name"], "host": GAME_HOST,
                    "port": room["port"], "players_max": MAX_PLAYERS,
                    "public": room["public"], "status": "running",
                })
            return
        self._send(404, {"error": "not_found"})

    def do_POST(self) -> None:
        _clean_dead_rooms()
        path = urlparse(self.path).path
        if path != "/api/rooms":
            self._send(404, {"error": "not_found"})
            return
        if not _rate_allowed(self.client_address[0]):
            self._send(429, {"error": "rate_limited"})
            return
        try:
            data = self._body()
        except (ValueError, UnicodeDecodeError):
            self._send(400, {"error": "invalid_json"})
            return
        name = str(data.get("name", "")).strip()
        public = bool(data.get("public", True))
        if not name or len(name) > 32 or any(ord(c) < 32 for c in name):
            self._send(400, {"error": "invalid_room_name"})
            return
        with LOCK:
            if len(ROOMS) >= MAX_ROOMS:
                self._send(503, {"error": "server_at_capacity"})
                return
            port = _allocate_port()
            if port is None:
                self._send(503, {"error": "no_game_ports_available"})
                return
            code = _new_code()
            command = [
                SERVER_BIN, "--main-pack", MAIN_PACK, "--",
                "--incognito-server", "--port=%d" % port,
                "--name=" + name,
            ]
            log_path = Path(MAIN_PACK).parent / ("room-%s.log" % code)
            try:
                with open(str(log_path), "ab", buffering=0) as log_file:
                    process = subprocess.Popen(
                        command, stdin=subprocess.DEVNULL,
                        stdout=log_file, stderr=subprocess.STDOUT,
                        start_new_session=True,
                    )
            except OSError as exc:
                self._send(503, {"error": "server_start_failed", "detail": str(exc)})
                return
            # Give Godot a moment to initialize ENet before returning the room.
            time.sleep(1.0)
            if process.poll() is not None:
                self._send(503, {"error": "game_server_failed_to_start"})
                return
            ROOMS[code] = {
                "name": name, "port": port, "public": public,
                "process": process, "created": time.time(),
            }
        # The client receives the port and joins this isolated process as player 1.
        self._send(201, {
            "code": code, "name": name, "host": GAME_HOST,
            "port": port, "players_max": MAX_PLAYERS, "public": public,
        })


def shutdown(*_: Any) -> None:
    with LOCK:
        for room in ROOMS.values():
            process = room["process"]
            if process.poll() is None:
                process.terminate()
        deadline = time.time() + 5
        for room in ROOMS.values():
            process = room["process"]
            if process.poll() is None:
                try:
                    process.wait(timeout=max(0.1, deadline - time.time()))
                except subprocess.TimeoutExpired:
                    process.kill()
        ROOMS.clear()


if __name__ == "__main__":
    if not Path(SERVER_BIN).is_file():
        raise SystemExit("INCOGNITO_SERVER_BIN does not exist: " + SERVER_BIN)
    if not Path(MAIN_PACK).is_file():
        raise SystemExit("INCOGNITO_MAIN_PACK does not exist: " + MAIN_PACK)
    if GAME_PORT_BASE < 1 or GAME_PORT_BASE + GAME_PORT_COUNT > 65536:
        raise SystemExit("Invalid UDP room port range")
    signal.signal(signal.SIGTERM, shutdown)
    signal.signal(signal.SIGINT, shutdown)
    httpd = ThreadingHTTPServer((HOST, HTTP_PORT), Handler)
    print("INCOGNITO lobby directory listening on %s:%d" % (HOST, HTTP_PORT), flush=True)
    print("Game UDP ports: %d-%d" % (GAME_PORT_BASE, GAME_PORT_BASE + GAME_PORT_COUNT - 1), flush=True)
    try:
        httpd.serve_forever()
    finally:
        shutdown()
        httpd.server_close()
