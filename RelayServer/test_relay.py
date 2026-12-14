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

    async def open(self, name, code="-"):
        client = await connect(self.url, proxy=None)
        self.clients.append(client)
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

    def test_control_and_role_boundaries(self):
        for data in ["HELLO\thost", "BYE", "KICK\t1", "P\tx\nEND2\t1",
                     "TOWN2\thost", "ROW2\tA", "P\tbad\rline", "H\t"+"x"*32768]:
            self.assertFalse(valid_batch("join", data))
        self.assertTrue(valid_batch("join", "P\t1\t2\nEDIT2\tA\tdata"))
        self.assertTrue(all(self.relay.admit("test") for _ in range(24)))
        self.assertFalse(self.relay.admit("test"))


if __name__ == "__main__":
    unittest.main()
