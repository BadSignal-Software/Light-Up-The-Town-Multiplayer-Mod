import asyncio
import time
import unittest
from unittest.mock import patch

from websockets.asyncio.client import connect
from websockets.asyncio.server import serve
from server import Relay, valid_batch


class Rooms(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.relay = Relay(max_rooms=2)
        self.server = await serve(self.relay.handle, "127.0.0.1", 0, compression=None)
        self.url = "ws://127.0.0.1:%d/rooms" % self.server.sockets[0].getsockname()[1]
        self.clients = []

    async def asyncTearDown(self):
        await asyncio.gather(*(c.close() for c in self.clients))
        self.server.close()
        await self.server.wait_closed()

    async def client(self):
        client = await connect(self.url, proxy=None)
        self.clients.append(client)
        return client

    async def open(self, name, code="-"):
        client = await self.client()
        role = "host" if code == "-" else "join"
        await client.send(f"OPEN\t1\t{role}\t{name}\t{code}")
        return client

    async def expect(self, client, command):
        parts = (await asyncio.wait_for(client.recv(), 2)).split("\t")
        self.assertEqual(parts[0], command)
        return parts[1:]

    async def pair(self):
        host = await self.open("Toby")
        code, = await self.expect(host, "ROOM")
        guest = await self.open("Bean", code)
        name, ticket = await self.expect(host, "ASK")
        self.assertEqual(name, "Bean")
        await self.expect(guest, "WAIT")
        await host.send("ACCEPT\t"+ticket)
        await self.expect(host, "PAIR")
        await self.expect(guest, "PAIR")
        await host.send("READY\t"+ticket)
        await host.send("PING\t12\t34")
        await self.expect(host, "PONG")
        await self.expect(guest, "PEERPING")
        await guest.send("READY\t"+ticket)
        for c in (guest, host):
            self.assertEqual(await self.expect(c, "START"), [ticket])
        return host, guest, ticket, code

    async def test_play_kick_approval_and_stale_packets(self):
        host, guest, ticket, code = await self.pair()
        other = await self.open("Other", code)
        self.assertEqual(await self.expect(other, "END"), ["full"])
        for src, dst, role in [(host, guest, "host"), (guest, host, "join")]:
            message = f"DATA\t{ticket}\tTOWN2\t{role}\nWORLD\tMidtown"
            await src.send(message)
            self.assertEqual(await asyncio.wait_for(dst.recv(), 2), message)
        await host.send("KICK\t"+ticket)
        self.assertEqual(await self.expect(guest, "END"), ["kicked"])
        await self.expect(host, "LEFT")
        new = await self.open("New", code)
        _, new_ticket = await self.expect(host, "ASK")
        await self.expect(new, "WAIT")
        await host.send("DATA\t"+ticket+"\tP\tlate")
        await host.send("DENY\t"+new_ticket)
        self.assertEqual(await self.expect(new, "END"), ["declined"])

    async def test_leading_zero_invalid_capacity_expiry(self):
        with patch("server.secrets.randbelow", return_value=42):
            h = await self.open("H")
            self.assertEqual(await self.expect(h, "ROOM"), ["000042"])
        g = await self.open("G", "123456")
        self.assertEqual(await self.expect(g, "END"), ["invalid"])
        h2 = await self.open("H2")
        await self.expect(h2, "ROOM")
        h3 = await self.open("H3")
        self.assertEqual(await self.expect(h3, "END"), ["capacity"])
        self.relay.expire(time.monotonic()+601)
        self.assertEqual(await self.expect(h, "END"), ["expired"])
        self.assertFalse(self.relay.rooms)

    async def test_host_disconnect_and_guest_leave(self):
        host, guest, _, code = await self.pair()
        await guest.close()
        await self.expect(host, "LEFT")
        new = await self.open("G2", code)
        await self.expect(new, "WAIT")
        await host.close()
        self.assertEqual(await self.expect(new, "END"), ["ended"])
        self.assertNotIn(code, self.relay.rooms)

    async def test_host_controlled_lobby(self):
        h = await self.client()
        world = "a"*32
        await h.send("OPEN\t3\thost\tHost\t-\t"+world)
        code, = await self.expect(h, "ROOM")
        await h.send("GO\t-")
        await self.expect(h, "SOLO")
        async def join():
            g = await self.client()
            await g.send("OPEN\t3\tjoin\tGuest\t"+code+"\t-")
            return g
        first = await join()
        _, old = await self.expect(h, "ASK")
        await self.expect(first, "WAIT")
        await h.send("ACCEPT\t"+old)
        await self.expect(h, "LOBBY")
        await self.expect(first, "LOBBY")
        await h.send("KICK\t"+old)
        await self.expect(first, "END")
        await self.expect(h, "LEFT")
        await h.send("VIS\tpublic")
        await self.expect(h, "VIS")
        g = await join()
        _, ticket = await self.expect(h, "LOBBY")
        self.assertEqual(await self.expect(g, "LOBBY"), ["Host", ticket])
        await g.send("GO\t"+ticket)
        await g.send("READY\t"+ticket)
        await g.send("PING\t5\t1")
        await self.expect(g, "PONG")
        await self.expect(h, "PEERPING")
        await h.send("GO\t"+old)
        await h.send("PING\t6\t1")
        await self.expect(h, "PONG")
        await self.expect(g, "PEERPING")
        await h.send("GO\t"+ticket)
        for p in (h, g):
            self.assertEqual(await self.expect(p, "WORLDID"), [world])
            await self.expect(p, "PAIR")
            await p.send("READY\t"+ticket)
        for p in (h, g):
            await self.expect(p, "START")

    async def test_stale_public_host_is_not_listed_or_joinable(self):
        h = await self.client()
        await h.send("OPEN\t3\thost\tHost\t-\t"+"b"*32)
        code, = await self.expect(h, "ROOM")
        await h.send("VIS\tpublic")
        await self.expect(h, "VIS")
        self.relay.rooms[code].host.last_seen -= 13
        browser = await self.client()
        await browser.send("LIST\t3")
        self.assertEqual(await self.expect(browser, "LIST"), [""])
        self.assertEqual(await self.expect(h, "END"), ["offline"])
        g = await self.client()
        await g.send("OPEN\t3\tjoin\tGuest\t"+code+"\t-")
        self.assertEqual(await self.expect(g, "END"), ["invalid"])

    async def test_directory_migration_ban_and_disband(self):
        world = "a"*32
        async def listing():
            c = await self.client()
            await c.send("LIST\t2")
            return await asyncio.wait_for(c.recv(), 2)

        async def pair_guest(host, code):
            g = await self.client()
            await g.send("OPEN\t2\tjoin\tGuest\t"+code+"\t-")
            _, t = await self.expect(host, "ASK")
            await self.expect(g, "WAIT")
            await host.send("ACCEPT\t"+t)
            for c in (host, g):
                self.assertEqual(await self.expect(c, "WORLDID"), [world])
                await self.expect(c, "PAIR")
                await c.send("READY\t"+t)
            for c in (host, g):
                await self.expect(c, "START")
            return g, t

        h = await self.client()
        await h.send("OPEN\t2\thost\tToby\t-\t"+world)
        code, = await self.expect(h, "ROOM")
        self.assertEqual(await listing(), "LIST\t")
        await h.send("VIS\tpublic")
        await self.expect(h, "VIS")
        self.assertEqual(await listing(), "LIST\t"+code+"\tToby")
        g, t = await pair_guest(h, code)
        self.assertEqual(await listing(), "LIST\t")
        await h.send("EXIT")
        self.assertEqual(await self.expect(g, "PROMOTE"), [code, "public"])
        other, t = await pair_guest(g, code)
        await g.send("BAN\t"+t)
        self.assertEqual(await self.expect(other, "END"), ["banned"])
        await self.expect(g, "LEFT")
        blocked = await self.client()
        await blocked.send("OPEN\t2\tjoin\tOther\t"+code+"\t-")
        self.assertEqual(await self.expect(blocked, "END"), ["banned"])
        await g.send("DISBAND")
        await asyncio.sleep(.05)
        self.assertNotIn(code, self.relay.rooms)

    def test_control_and_role_boundaries(self):
        for data in ["HELLO\thost", "BYE", "KICK\t1", "P\tx\nEND2\t1",
                     "TOWN2\thost", "ROW2\tA", "P\tbad\rline", "H\t"+"x"*32768]:
            self.assertFalse(valid_batch("join", data))
        self.assertTrue(valid_batch("join", "P\t1\t2\nEDIT2\tA\tdata"))
        self.assertTrue(all(self.relay.admit("test") for _ in range(24)))
        self.assertFalse(self.relay.admit("test"))


if __name__ == "__main__":
    unittest.main()
