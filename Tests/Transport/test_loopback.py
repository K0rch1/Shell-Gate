"""Black-box HTTP observations on 127.0.0.1 only. No proxy, DNS or external service."""
import http.client
import socket
import socketserver
import threading
import unittest

HEAD = b"first "
TAIL = b"second"


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        self.connection.settimeout(2)
        request = self.rfile.readline(512)
        if request not in (b"POST /original HTTP/1.1\r\n", b"POST /separate HTTP/1.1\r\n"):
            return
        for _ in range(16):
            if self.rfile.readline(1024) == b"\r\n":
                break
        else:
            return
        command = request.split()[1][1:].decode("ascii")
        # The only side effect is an entry in this in-memory list. It occurs
        # before the response, even if the response never finishes.
        self.server.commands.append(command)
        body_length = len(HEAD) + len(TAIL)
        headers = ("HTTP/1.1 200 OK\r\nConnection: close\r\n"
                   f"Content-Length: {body_length}\r\n\r\n")
        self.wfile.write(headers.encode("ascii") + HEAD)
        if command == "original" and self.server.mode != "complete":
            if self.server.mode == "silent":
                self.server.release.wait(3)
            return
        self.wfile.write(TAIL)


class Lab:
    def __init__(self, mode):
        self.mode = mode
        self.commands = []
        self.server = socketserver.TCPServer(("127.0.0.1", 0), Handler)
        self.server.mode = mode
        self.server.commands = self.commands
        self.server.release = threading.Event()
        self.thread = threading.Thread(target=self.server.serve_forever, args=(0.02,), daemon=True)
        self.thread.start()

    def close(self):
        self.server.release.set()
        self.server.shutdown()
        self.thread.join(timeout=2)
        self.server.server_close()

    def run(self, command):
        conn = http.client.HTTPConnection(*self.server.server_address, timeout=2)
        try:
            conn.request("POST", "/" + command, body=b"")
            response = conn.getresponse()
            if response.status != 200:
                raise RuntimeError(response.status)
            prefix = response.read(len(HEAD))
            try:
                return "ok", prefix + response.read()
            except http.client.IncompleteRead as error:
                return "incomplete", prefix + error.partial
            except socket.timeout:
                return "timeout", prefix
            finally:
                response.close()
        finally:
            self.server.release.set()
            conn.close()


class LoopbackTests(unittest.TestCase):
    def check_result(self, mode, status, content):
        lab = Lab(mode)
        try:
            result = lab.run("original")
            self.assertEqual(lab.commands, ["original"])
            self.assertEqual(result, (status, content))
            self.assertEqual(lab.run("separate"), ("ok", HEAD + TAIL))
            self.assertEqual(lab.commands, ["original", "separate"])
        finally:
            lab.close()

    def test_complete(self):
        self.check_result("complete", "ok", HEAD + TAIL)

    def test_closed_after_accept(self):
        self.check_result("close", "incomplete", HEAD)

    def test_silent_after_accept(self):
        self.check_result("silent", "timeout", HEAD)


if __name__ == "__main__":
    unittest.main(verbosity=2)
