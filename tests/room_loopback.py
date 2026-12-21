"""Windows integration check. Two isolated helpers, real loopback relay, fake Steam and game files."""
import asyncio
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "RelayServer"))
from server import Relay
from websockets.asyncio.server import serve


def read(path):
    try:
        return path.read_text(encoding="utf-8").strip()
    except (OSError, UnicodeError):
        return ""


class Helper:
    def __init__(self, root, name, url):
        self.dir = root / name
        self.saves = self.dir / "LightUpTheTown/Saved/SaveGames"
        self.slots = self.saves / "LUTTSlots"
        self.slots.mkdir(parents=True, exist_ok=True)
        self.name = name
        self.write("room_url.txt", url)
        self.live("menu")
        source = (ROOT / "MultiplayerMod/RoomClient.cs").read_text(encoding="utf-8")
        home = "Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData)"
        assert source.count(home) == 2
        source = source.replace(home, "Directory.GetCurrentDirectory()")
        source = source.replace("name=Persona();", 'name="' + name + '";')
        assert "name=Persona();" not in source
        self.write("RoomClient.cs", source)
        cmd = ("$ErrorActionPreference='Stop';"
               "Add-Type -Path '.\\RoomClient.cs' -ReferencedAssemblies System.dll,System.Core.dll,System.Windows.Forms.dll;"
               "[RoomClient]::Run((Get-Location).Path)")
        self.proc = subprocess.Popen(["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", cmd],
                                     cwd=self.dir, creationflags=subprocess.CREATE_NO_WINDOW)

    def write(self, file, data):
        (self.dir / file).write_text(data, encoding="utf-8")

    def live(self, state):
        self.write("room.live", self.name + "\t" + state)

    def command(self, command):
        self.write("pending", self.name + "\t" + command)
        (self.dir / "pending").replace(self.dir / "room.command")

    async def wait(self, phase, world=None):
        for _ in range(240):
            if self.proc.poll() is not None:
                raise RuntimeError("helper exited early")
            status = read(self.dir / "room.status").split("\t")
            if len(status) == 14 and status[1] == phase and (world is None or status[12] == world):
                return status
            await asyncio.sleep(.05)
        raise AssertionError((phase, status, read(self.dir / "room_error.txt")))

    async def join(self, host, code):
        self.command("join\tprivate\t" + code)
        ticket = (await host.wait("lobby"))[10]
        assert (await self.wait("lobby"))[10] == ticket
        host.command("GO\t" + ticket)
        return ticket

    def stop(self):
        if self.proc.poll() is None:
            self.proc.terminate()
            self.proc.wait(timeout=5)


async def exercise(root, relay, url):
    helpers = []
    try:
        h = Helper(root, "Host", url)
        helpers.append(h)
        g = Helper(root, "Guest", url)
        helpers.append(g)
        await asyncio.gather(h.wait("idle"), g.wait("idle"))
        h.command("host\tpublic\t-")
        code = (await h.wait("room"))[3]
        ticket = await g.join(h, code)
        world = (await h.wait("loading"))[12]
        assert world != "-" and (await g.wait("loading", world))[13] == "new"
        g.live("play\t" + world)
        await asyncio.sleep(.7)
        assert not (g.dir / "luttnet_in.txt").exists()
        h.live("play\t" + world)
        await asyncio.gather(h.wait("playing"), g.wait("playing"))
        for src, dst in ((h, g), (g, h)):
            packets = ["WORLD\tTutHome", "P\t1\t2\t3\t4", "WORLD\tMidtown",
                       "CAMP2\tpresence\tMidtown\taway", "CAMP2\tpresence\tMidtown\tback",
                       "CAMP2\thello\tMidtown\t1", "T\t1\t1.000",
                       "T\t2\t1.250\t-314.1\t155.5\t20.0",
                       "H\tK\t/Game/Meshes/Decorations/HeldCableSK.HeldCableSK"
                       "\t0.639\t0.639\t0.639\tObjectLeft\tNone\t0\t0\t0\t0\t0\t0"
                       "\t\tWarmWhite\t1:2:3:4\t-314.10\t155.50\t20.00",
                       "P\t20\t40\t50\t90", "H\t-"]
            if src is h:
                packets.append("CAMP2\tburst\tMidtown\t1:2:3:4,10,20,30,0,0,0,1")
            src.write("luttnet_out.txt", "\n".join(packets) + "\n")
            for _ in range(80):
                rows = read(dst.dir / "luttnet_in.txt").splitlines()
                if len(rows) == len(packets) + 1:
                    break
                await asyncio.sleep(.05)
            assert rows[0].startswith("HELLO\t") and rows[1:] == packets, rows
        print("PASS fresh world, empty save folder, guest first and two-way transport")
        g.stop()
        await h.wait("solo")
        assert read(h.dir / "luttnet_in.txt") == "BYE"
        assert read(h.dir / "luttnet_out.txt") == ""
        g = Helper(root, "Guest", url)
        helpers.append(g)
        await g.wait("idle")
        for client in (h, g):
            (client.saves / "test.sav").write_bytes(b"synthetic profile")
        assert await g.join(h, code) != ticket
        await asyncio.sleep(.8)
        assert (await g.wait("loading"))[12] == "-"
        progress = "TutHome|" + "00"*24 + "|Intro|TutHome"
        (h.slots / "room.export").write_text(f"{int(time.time())}\t{world}\t{progress}")
        assert (await g.wait("loading", world))[13] == progress
        g.live("play\t" + world)
        await asyncio.gather(h.wait("playing"), g.wait("playing"))
        for client in (h, g):
            assert len(read(client.dir / "luttnet_in.txt").splitlines()) == 1
            backups = list(client.saves.parent.glob("LUTTNet-backup-*/test.sav"))
            assert len(backups) == 1 and backups[0].read_bytes() == b"synthetic profile"
        print("PASS guest process loss, reconnect, delayed checkpoint, backup and clean session")
        h.stop()
        state = await g.wait("solo")
        assert state[2] == "host" and state[11] == "private"
        assert not relay.rooms[code].public
        g.command("DISBAND\t-")
        await g.wait("idle")
        assert code not in relay.rooms
        print("PASS host process loss, private promotion and disband")
        g.live("menu")
        h = Helper(root, "Host", url)
        helpers.append(h)
        await h.wait("idle")
        h.command("host\tpublic\t" + world)
        code = (await h.wait("room"))[3]
        await g.join(h, code)
        await h.wait("loading", world)
        (h.slots / "room.initial").write_text(f"{int(time.time())}\t{'a'*32}\tnew")
        h.live("opened\t" + world)
        await asyncio.sleep(.8)
        assert (await g.wait("loading"))[12] == "-"
        (h.slots / "room.initial").write_text(f"{int(time.time())}\t{world}\t{progress}")
        assert (await g.wait("loading", world))[13] == progress
        h.live("play\t" + world)
        await asyncio.sleep(.8)
        assert (await h.wait("loading"))[12] == world
        g.live("play\t" + world)
        await asyncio.gather(h.wait("playing"), g.wait("playing"))
        h.command("DISBAND\t-")
        await asyncio.gather(h.wait("idle"), g.wait("idle"))
        assert code not in relay.rooms
        print("PASS resumed game, wrong-world checkpoint rejected, host first and clean exit")
    finally:
        for client in helpers:
            client.stop()


async def main():
    if os.name != "nt":
        raise SystemExit("Windows PowerShell is required")
    relay = Relay()
    async with serve(relay.handle, "127.0.0.1", 0, compression=None) as sock:
        with tempfile.TemporaryDirectory() as tmp:
            await exercise(Path(tmp), relay, f"ws://127.0.0.1:{sock.sockets[0].getsockname()[1]}/rooms")


if __name__ == "__main__":
    asyncio.run(main())

