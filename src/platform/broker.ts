import { platform, spawn, type ChildProcess } from "process";
import { cleanup } from "nsh";

type Fault = { code: string; message: string };
type Reply = { id: number } & ({ ok: true; data: unknown } | { ok: false; error: Fault });
type Pending = { resolve: (value: any) => void; reject: (error: unknown) => void };

const executable =
  platform === "windows"
    ? "asset:/@hghub/hghub-broker.exe"
    : "asset:/@hghub/hghub-broker";
const pending = new Map<number, Pending>();
let nextId = 0;
let child: ChildProcess | undefined;
let unavailable: Error | undefined;
let sending: Promise<void> = Promise.resolve();

function disconnect(session: ChildProcess, reason: Error) {
  if (session !== child) return;
  child = undefined;
  unavailable = reason;
  for (const call of pending.values()) call.reject(reason);
  pending.clear();
}

// This must be owned by the application, not a reactive page. NSH kills a
// spawned process when its owner is disposed; a navigation must not end HPP.
export function startBroker() {
  if (child) return;
  let session: ChildProcess;
  try {
    session = spawn(executable, [], { stdin: "pipe" });
  } catch (error) {
    unavailable = new Error(
      (platform === "macos"
        ? "无法启动插件服务，请检查应用包是否完整。"
        : "无法启动插件服务，请完整解压免安装包。") + String(error)
    );
    return;
  }
  child = session;
  unavailable = undefined;
  // Stream chunks instead of lines: HPP replies can legitimately exceed the
  // 8 MiB limit of NSH's line reader. Only a complete JSON line is dispatched.
  let tail = "";
  session.on("stdout", (chunk) => {
    if (child !== session) return;
    let start = 0;
    for (;;) {
      const end = chunk.indexOf("\n", start);
      if (end < 0) {
        tail += chunk.slice(start);
        return;
      }
      const line = tail + chunk.slice(start, end);
      start = end + 1;
      tail = "";
      let result: Reply;
      try {
        result = JSON.parse(line);
        if (!Number.isSafeInteger(result?.id) || typeof result.ok !== "boolean") throw new Error();
      } catch {
        disconnect(session, new Error("插件服务返回了无效响应，请重新启动 HGhub。"));
        session.kill();
        return;
      }
      const call = pending.get(result.id);
      if (!call) continue;
      pending.delete(result.id);
      if (result.ok) call.resolve(result.data);
      else call.reject(result.error);
    }
  });
  session.on("exit", ({ code }) => {
    disconnect(session, new Error("插件服务已退出（" + (code ?? "中断") + "），请重新启动 HGhub。"));
  });
  cleanup(() => {
    if (child === session) {
      disconnect(session, new Error("已关闭插件服务。"));
      session.end();
    }
  });
}

// A pasted script can be 2 MiB before JSON escaping. NSH queues at most
// 1 MiB of UTF-8 at once. Serialize *writes*, not calls (cancel must run
// while its parent is pending), and never interleave two JSON lines.
async function writeLine(session: ChildProcess, line: string) {
  let end = 0;
  const start = Date.now();
  while (end < line.length) {
    if (child !== session) throw unavailable;
    let next = Math.min(line.length, end + 128 * 1024);
    const last = line.charCodeAt(next - 1);
    if (last >= 0xd800 && last <= 0xdbff && next < line.length) next--;
    try {
      session.write(line.slice(end, next));
      end = next;
    } catch (error) {
      if ((error as {code?: string}).code !== "ERR_NSH_QUOTA_EXCEEDED" || Date.now() - start > 30000) {
        disconnect(session, new Error("无法将请求写入插件服务，请重新启动 HGhub。"));
        session.kill();
        throw error;
      }
      await new Promise<void>((resolve) => setTimeout(resolve, 4));
    }
  }
}

export function invoke<T = any>(command: string, args: unknown = {}): Promise<T> {
  const session = child;
  if (!session) return Promise.reject(unavailable ?? new Error("插件服务尚未启动。"));
  const id = ++nextId;
  return new Promise<T>((resolve, reject) => {
    const line = JSON.stringify({ id, command, args }) + "\n";
    if (line.length > 4 * 1024 * 1024 && new TextEncoder().encode(line).byteLength > 16 * 1024 * 1024) {
      reject(new Error("本次请求超过 16 MiB，请分批导入。"));
      return;
    }
    pending.set(id, { resolve, reject });
    sending = sending.then(() => writeLine(session, line)).catch((error) => {
      pending.delete(id);
      reject(error);
    });
  });
}
