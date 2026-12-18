import { hpp } from "../bridge";
let sequence = 0;
export const requestId = () => "ui-" + Date.now() + "-" + (++sequence);
export function request<T>(action:string, payload: Record<string,unknown> = {}) {
  return hpp<T>(action, { ...payload, requestId: requestId() });
}
export function call<T>(id:string, method:string, args: Record<string,unknown> = {}) {
  return request<T>("call", { id, method, args });
}

// Scope paged/browse requests to the mounted screen. Discard late responses even
// when cancellation races the previous plugin's promise resolution.
export class RequestGroup {
  private ids = new Set<string>();
  private dead = false;
  get cancelled() { return this.dead; }
  async call<T>(id:string, method:string, args:Record<string,unknown> = {}) {
    if (this.dead) throw new Error("已取消");
    const rid = requestId();
    this.ids.add(rid);
    try { return await hpp<T>("call", { id, method, args, requestId: rid }); }
    finally { this.ids.delete(rid); }
  }
  cancel() {
    this.dead = true;
    for (const rid of this.ids) void hpp("cancel", { requestId: rid }).catch(() => {});
    this.ids.clear();
  }
}
