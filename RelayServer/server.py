"""LUTTNet v1. Run behind Caddy, on loopback only."""
import asyncio
import json
import logging
import re
import secrets
import time
from collections import defaultdict, deque
from pathlib import Path

from websockets.asyncio.server import serve
from websockets.exceptions import ConnectionClosed

LOG = logging.getLogger("luttnet")
ALLOWED = {"WORLD", "OWN", "COAT", "ACK", "H", "P", "T", "CAMP2", "EDIT2"}
ROLE_ONLY = {"host": {"BEGIN2", "ROW2", "END2"}, "join": {"REQUEST2"}}


def valid_batch(role, data):
    if not data or len(data) > 65536 or "\r" in data or "\0" in data:
        return False
    rows = data.split("\n")
    if len(rows) > 256:
        return False
    for row in rows:
        kind, sep, body = row.partition("\t")
        if not sep or not body or len(row) > 32768:
            return False
        if kind == "TOWN2":
            if body != role:
                return False
        elif kind not in ALLOWED and kind not in ROLE_ONLY[role]:
            return False
    return True


class Player:
    def __init__(self, ws, role, name):
        self.ws, self.role, self.name = ws, role, name
        self.room = None
        self.out = asyncio.Queue(maxsize=96)
        self.ready = False
        self.v2 = False
        self.manual = False
        self.disband = False
        self.ip = ""
        self.world = "-"
        self.last_seen = time.monotonic()

    def send(self, *parts):
        try:
            self.out.put_nowait("\t".join(parts))
        except asyncio.QueueFull:
            self.ws.transport.abort()

    async def writer(self):
        while True:
            msg = await self.out.get()
            try:
                if msg is None:
                    return
                await asyncio.wait_for(self.ws.send(msg), 8)
            finally:
                self.out.task_done()


class Room:
    def __init__(self, code, host):
        self.code, self.host = code, host
        self.guest = None
        self.state = "open"
        self.since = time.monotonic()
        self.ticket = ""
        self.public = False
        self.banned = set()
        host.room = self
        host.send("ROOM", code)

    def request(self, guest):
        if guest.v2 != self.host.v2 or guest.manual != self.host.manual:
            guest.send("END", "version")
            return
        if guest.ip in self.banned:
            guest.send("END", "banned")
            return
        if self.guest:
            guest.send("END", "full")
            return
        self.ticket = secrets.token_hex(8)
        self.guest, guest.room = guest, self
        self.state, self.since = "pending", time.monotonic()
        if self.public and self.host.manual:
            self.admit_guest()
            return
        self.host.send("ASK", guest.name, self.ticket)
        guest.send("WAIT", self.code)

    def admit_guest(self):
        if not self.host.manual:
            self.launch()
            return
        self.state, self.since = "lobby", time.monotonic()
        self.host.send("LOBBY", self.guest.name, self.ticket)
        self.guest.send("LOBBY", self.host.name, self.ticket)

    def launch(self):
        self.state, self.since = "paired", time.monotonic()
        for p, other in ((self.host, self.guest), (self.guest, self.host)):
            if p.v2:
                p.send("WORLDID", self.host.world)
            p.send("PAIR", other.name, self.ticket)

    def detach(self, reason):
        guest = self.guest
        if not guest:
            return
        guest.room = None
        self.guest = None
        self.host.ready = False
        self.state, self.since = "open", time.monotonic()
        self.host.send("LEFT", reason)
        guest.send("END", reason)

    def message(self, player, msg):
        other = self.guest if player is self.host else self.host
        cmd, _, body = msg.partition("\t")
        if cmd == "PING":
            stamp, _, ms = body.partition("\t")
            if not re.fullmatch("[0-9]{1,19}", stamp) or not re.fullmatch("[0-9]{1,6}", ms):
                return False
            player.send("PONG", stamp)
            if other and self.state in ("lobby", "paired", "playing"):
                other.send("PEERPING", ms)
            return True
        if player.manual and cmd == "GO":
            if player is self.host:
                if self.state == "lobby" and body == self.ticket:
                    self.launch()
                elif self.state == "open" and body == "-":
                    self.since = time.monotonic()
                    player.send("SOLO", self.code)
            return True
        if player.manual and cmd == "READY" and self.state != "paired":
            return True
        if player is self.host and player.v2:
            if cmd == "DISBAND":
                player.disband = True
                return False
            if cmd == "VIS" and body in ("public", "private"):
                self.public = body == "public"
                player.send("VIS", body)
                if self.public and self.state == "pending" and player.manual:
                    self.admit_guest()
                return True
            if cmd == "BAN" and other and body == self.ticket:
                self.banned.add(other.ip)
                self.detach("banned")
                return True
        if cmd == "EXIT":
            return False
        if not other:
            return True  # in-flight packets from the previous pair
        if player is self.host and body == self.ticket:
            if cmd == "KICK":
                self.detach("kicked")
                return True
            if self.state == "pending":
                if cmd == "DENY":
                    self.detach("declined")
                    return True
                if cmd == "ACCEPT":
                    self.admit_guest()
                    return True
        if cmd == "READY" and body == self.ticket and self.state == "paired":
            player.ready = True
            if other.ready:
                self.state = "playing"
                self.host.send("START", self.ticket)
                self.guest.send("START", self.ticket)
            return True
        if cmd == "DATA":
            ticket, _, data = body.partition("\t")
            if ticket != self.ticket or self.state != "playing":
                return True
            if not valid_batch(player.role, data):
                return False
            other.send("DATA", ticket, data)
            return True
        return cmd in {"KICK", "ACCEPT", "DENY", "READY"} and body != self.ticket


class Relay:
    def __init__(self, max_rooms=50, idle_seconds=600, attempts_per_minute=24):
        self.rooms = {}
        self.limit, self.idle, self.attempts = max_rooms, idle_seconds, attempts_per_minute
        self.recent = defaultdict(deque)
        self.connections = 0
        self.bytes_in = 0

    def admit(self, ip):
        now = time.monotonic()
        times = self.recent[ip]
        while times and times[0] < now-60:
            times.popleft()
        if len(times) >= self.attempts:
            return False
        times.append(now)
        return True

    def open(self, p, code):
        if p.role == "host":
            if len(self.rooms) >= self.limit:
                p.send("END", "capacity")
                return
            while True:
                code = f"{secrets.randbelow(1000000):06d}"
                if code not in self.rooms:
                    break
            self.rooms[code] = Room(code, p)
        elif code in self.rooms:
            self.rooms[code].request(p)
        else:
            p.send("END", "invalid")

    def remove(self, p):
        room = p.room
        if room is None:
            return
        if p is room.host:
            if p.v2 and not p.disband and room.guest and room.state == "playing":
                successor = room.guest
                successor.role, successor.ready, successor.world = "host", False, p.world
                room.host, room.guest, p.room = successor, None, None
                room.state, room.since, room.ticket = "open", time.monotonic(), ""
                # A promoted player hasn't opted to advertise their own room.
                if successor.manual:
                    room.public = False
                successor.send("PROMOTE", room.code, "public" if room.public else "private")
                return
            self.rooms.pop(room.code, None)
            room.detach("ended")
            p.room = None
        else:
            room.detach("left")

    def expire(self, now):
        for room in list(self.rooms.values()):
            age = now-room.since
            if room.host.manual and now-room.host.last_seen >= 12:
                room.host.send("END", "offline")
                self.remove(room.host)
            elif room.guest and room.guest.manual and now-room.guest.last_seen >= 12:
                room.detach("left")
            elif room.state == "pending" and age >= 45:
                room.detach("timeout")
            elif room.state != "playing" and age >= self.idle:
                room.host.send("END", "expired")
                self.remove(room.host)
        for ip, times in list(self.recent.items()):
            if not times or times[-1] < now-60:
                del self.recent[ip]

    async def maintain(self):
        while True:
            await asyncio.sleep(1)
            self.expire(time.monotonic())

    async def handle(self, ws):
        if ws.request.path != "/rooms":
            await ws.close(1008)
            return
        # Caddy overwrites this header. Keep the listener on loopback.
        ip = ws.request.headers.get("X-Real-IP", ws.remote_address[0])
        if self.connections >= self.limit*2+12 or not self.admit(ip):
            await ws.send("END\tbusy")
            return
        self.connections += 1
        player = writer = None
        try:
            first = await asyncio.wait_for(ws.recv(), 8)
            self.expire(time.monotonic())
            if first in ("LIST\t2", "LIST\t3"):
                rows = [r.code+"\t"+r.host.name for r in self.rooms.values()
                        if r.host.manual == first.endswith("3") and r.public and r.state == "open" and ip not in r.banned]
                await ws.send("LIST\t"+"\n".join(rows[:100]))
                return
            v2 = isinstance(first, str) and re.fullmatch(
                r"OPEN\t[23]\t(host|join)\t([^\x00-\x1f\x7f]{1,32})\t(-|[0-9]{6})\t(-|[0-9a-f]{32})", first)
            match = v2 or isinstance(first, str) and re.fullmatch(
                r"OPEN\t1\t(host|join)\t([A-Za-z0-9 _-]{1,18})\t(-|[0-9]{6})", first)
            if not match or not match[2].strip():
                await ws.send("END\tversion")
                return
            player = Player(ws, match[1], match[2].strip())
            player.ip = ip
            player.manual = first.startswith("OPEN\t3\t")
            if v2:
                if (player.role == "host") != (v2[4] != "-") or player.name == "-":
                    await ws.send("END\tversion")
                    player = None
                    return
                player.v2, player.world = True, v2[4]
            writer = asyncio.create_task(player.writer())
            self.open(player, match[3])
            window, count, size = time.monotonic(), 0, 0
            while player.room and not writer.done():
                msg = await asyncio.wait_for(ws.recv(), 20)
                if not isinstance(msg, str):
                    break
                if time.monotonic()-window >= 1:
                    window, count, size = time.monotonic(), 0, 0
                count += 1
                size += len(msg)
                self.bytes_in += len(msg)
                if count > 120 or size > 2_097_152:
                    player.send("END", "busy")
                    break
                if not player.room or not player.room.message(player, msg):
                    break
                player.last_seen = time.monotonic()
        except (ConnectionClosed, asyncio.TimeoutError):
            pass
        finally:
            self.connections -= 1
            if player:
                self.remove(player)
                try:
                    await asyncio.wait_for(player.out.put(None), 1)
                    await asyncio.wait_for(writer, 2)
                except (ConnectionClosed, asyncio.TimeoutError, OSError):
                    writer.cancel()


async def main():
    cfg = json.loads(Path(__file__).with_name("config.json").read_text())
    port = cfg.pop("port")
    relay = Relay(**cfg)
    async with serve(relay.handle, "127.0.0.1", port, max_size=262144,
                     max_queue=16, origins=[None], compression=None,
                     ping_interval=15, ping_timeout=15, close_timeout=3):
        LOG.info("Listening on 127.0.0.1 port %d", port)
        task = asyncio.create_task(relay.maintain())
        try:
            while True:
                await asyncio.sleep(60)
                LOG.info("rooms=%d connections=%d received_chars=%d",
                         len(relay.rooms), relay.connections, relay.bytes_in)
        finally:
            task.cancel()


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO)
    logging.getLogger("websockets").setLevel(logging.WARNING)
    asyncio.run(main())
