"""Exercise the real relay handler with queued WebSocket messages, no port required."""
import asyncio
import unittest
from server import Relay
import test_relay


class Channel:
    request = type("Request", (), {"path": "/rooms", "headers": {}})()
    remote_address = ("127.0.0.1", 4321)

    def __init__(self):
        self.incoming, self.outgoing = asyncio.Queue(), asyncio.Queue()

    async def recv(self):
        return await self.incoming.get()

    async def send(self, value):
        await self.outgoing.put(value)


class Local:
    def __init__(self, relay):
        self.channel = Channel()
        self.task = asyncio.create_task(relay.handle(self.channel))

    async def send(self, value):
        await self.channel.incoming.put(value)

    async def recv(self):
        return await self.channel.outgoing.get()

    async def close(self):
        await self.send("EXIT")
        await asyncio.wait_for(self.task, 2)


class HandlerCases(test_relay.Rooms):
    async def asyncSetUp(self):
        self.relay = Relay(max_rooms=2)
        self.clients = []

    async def open(self, name, code="-"):
        client = Local(self.relay)
        self.clients.append(client)
        role = "host" if code == "-" else "join"
        await client.send(f"OPEN\t1\t{role}\t{name}\t{code}")
        return client

    async def asyncTearDown(self):
        await asyncio.gather(*(c.close() for c in self.clients))


if __name__ == "__main__":
    unittest.main(defaultTest="HandlerCases")
