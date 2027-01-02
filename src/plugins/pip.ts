type PipDoc = Document & { pictureInPictureElement?: Element | null; webkitPictureInPictureElement?: Element | null };
type PipVideo = HTMLVideoElement & { webkitPresentationMode?: string };

/** True while this video is presented in a macOS/iOS Picture-in-Picture window. */
export function videoInPictureInPicture(v: HTMLVideoElement | null | undefined) {
  if (!v) return false;
  const d = document as PipDoc;
  return (v as PipVideo).webkitPresentationMode === "picture-in-picture" || d.pictureInPictureElement === v || d.webkitPictureInPictureElement === v;
}

/** True when any on-page video is currently playing in Picture-in-Picture. */
export function pictureInPictureActive() {
  const d = document as PipDoc;
  if (d.pictureInPictureElement || d.webkitPictureInPictureElement) return true;
  for (const v of Array.from(document.querySelectorAll("video"))) {
    if (videoInPictureInPicture(v)) return true;
  }
  return false;
}
