"""A synchronous client of the repository's HPP JSON-lines host."""
import json
from pathlib import Path
import subprocess
import threading


class Host:
    def __init__(self, executable, state, plugin):
        self.lock = threading.Lock()
        self.seq = 0
        self.process = subprocess.Popen(
            [executable, str(state)], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            text=True, encoding="utf-8", bufsize=1)
        try:
            if not self.read()["ready"]:
                raise RuntimeError("HPP host not ready")
            source = self.send("import", code=Path(plugin).read_text(encoding="utf-8"))
            if source["status"] != "ready" or source["meta"]["kind"] != "source":
                raise RuntimeError("Expected an enabled HPP source")
            self.id = source["meta"]["id"]
            self.methods = set(source["methods"])
        except BaseException:
            self.close()
            raise

    def read(self):
        line = self.process.stdout.readline()
        if not line:
            raise RuntimeError("HPP host exited")
        return json.loads(line)

    def send(self, action, **params):
        with self.lock:
            self.seq += 1
            if action not in ("import", "media.release", "media.refresh"):
                params["id"] = self.id
            params["requestId"] = f"xtream-{self.seq}"
            print(json.dumps(dict(id=self.seq, action=action, params=params)),
                  file=self.process.stdin, flush=True)
            reply = self.read()
            if reply["id"] != self.seq or not reply["ok"]:
                raise RuntimeError(f"HPP request failed: {action}")
            return reply["value"]

    def call(self, method, **args):
        return self.send("call", method=method, args=args)

    def close(self):
        self.process.terminate()
        self.process.wait()
        self.process.stdin.close()
        self.process.stdout.close()
