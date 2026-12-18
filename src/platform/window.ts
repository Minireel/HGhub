import { cleanup, effect } from "nsh";
import { Application, Tray, Window, type WindowPlacement } from "nsh/desktop";
import icon from "../assets/hghub-mark.svg";
import { settings, isPlaying, miniPlayerMode, playerFullscreen, remember, reportError } from "../state/store";
import { invoke, startBroker } from "./broker";

function restoreDesktop() {
  Window.get("main")?.focus();
}

export function closeDesktop() {
  if (settings().closeBehavior === "tray") {
    isPlaying.set(false);
    Window.get("main")?.hide();
  } else {
    Application.quit();
  }
}

export function setupDesktop() {
  startBroker();
  let delay: ReturnType<typeof setTimeout> | undefined;
  let flush: (() => Promise<unknown> | undefined) | undefined;
  cleanup(() => { if (delay) clearTimeout(delay); });
  Application.on("quit", async () => {
    if (delay) {
      clearTimeout(delay);
      await flush?.();
    }
  });
  // NSH reads restoreBounds synchronously at mount. The portable profile
  // arrives on the broker pipe; save and apply the normal bounds explicitly.
  void invoke<{ desktop?: { restoreBounds?: boolean }, placement?: WindowPlacement }>("prefs_get")
    .then(({ desktop, placement }) => {
      const main = Window.get("main");
      if (!main) return;
      if (desktop?.restoreBounds !== false && placement) main.setPlacement(placement);
      const save = () => {
        const state = main.state();
        if (!settings().restoreBounds || !state || state.minimized || !state.visible ||
            playerFullscreen() || miniPlayerMode() || state.mode === "fullScreen") return;
        delay = undefined;
        return remember("placement", state.placement);
      };
      flush = save;
      const onMove = () => {
        // The broker atomically persists preferences with fsync. Avoid an
        // entire disk write for every pixel of a drag or window animation.
        if (delay) clearTimeout(delay);
        delay = setTimeout(save, 240);
      };
      main.on("boundsChange", onMove);
      main.on("modeChange", onMove);
    }).catch(reportError);
  Application.on("reopen", restoreDesktop);
  effect(() => {
    Tray.set(settings().closeBehavior === "tray" ? {
      icon,
      tooltip: "HGhub",
      onClick: restoreDesktop,
      menu: [
        { label: "显示 HGhub", onSelect: restoreDesktop },
        { type: "separator" },
        { label: "退出 HGhub", onSelect: () => Application.quit() },
      ],
    } : null);
  });
  cleanup(() => Tray.set(null));
}
