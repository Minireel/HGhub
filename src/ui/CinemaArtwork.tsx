import { Canvas, type CanvasRenderingContext2D, type CanvasSize } from "nsh";
import { View } from "nsh";
import { HppImage } from "./HppImage";
import type { Drama } from "../data/model";

function drawDramaScene(
  cx: CanvasRenderingContext2D,
  size: CanvasSize,
  drama: Drama,
  variant: "stage" | "poster" | "thumb",
): void {
  const { width: w, height: h } = size;
  if (w <= 0 || h <= 0) return;
  const pal = drama.palette;

  // Base atmospheric gradient
  const bg = cx.createLinearGradient(0, 0, w * 0.85, h);
  bg.addColorStop(0, pal.bgFrom);
  bg.addColorStop(0.55, pal.bgMid);
  bg.addColorStop(1, pal.bgTo);
  cx.fillStyle = bg;
  cx.fillRect(0, 0, w, h);

  switch (drama.motif) {
    case "sunlit-atelier": {
      // Atmospheric sunlit magic atelier: volumetric golden window rays + arcane sapphire sigil + bokeh motes
      const sunGlow = cx.createRadialGradient(w * 0.76, h * 0.24, w * 0.02, w * 0.72, h * 0.30, w * 0.72);
      sunGlow.addColorStop(0, "rgba(255, 244, 214, 0.92)");
      sunGlow.addColorStop(0.24, "rgba(232, 198, 136, 0.48)");
      sunGlow.addColorStop(0.58, "rgba(116, 158, 206, 0.16)");
      sunGlow.addColorStop(1, "rgba(14, 16, 22, 0)");
      cx.fillStyle = sunGlow;
      cx.fillRect(0, 0, w, h);

      // Sunbeam diagonal volumetric washes
      const beam = cx.createLinearGradient(w * 0.85, 0, w * 0.16, h * 0.95);
      beam.addColorStop(0, "rgba(255, 238, 198, 0.28)");
      beam.addColorStop(0.45, "rgba(235, 200, 145, 0.09)");
      beam.addColorStop(1, "rgba(0, 0, 0, 0)");
      cx.fillStyle = beam;
      cx.beginPath();
      cx.moveTo(w * 0.44, 0);
      cx.lineTo(w, 0);
      cx.lineTo(w * 0.60, h);
      cx.lineTo(w * 0.04, h);
      cx.closePath();
      cx.fill();

      // Subtle architectural window mullions on the upper-right
      cx.save();
      cx.strokeStyle = "rgba(28, 23, 20, 0.34)";
      cx.lineWidth = Math.max(1.5, w * 0.005);
      for (let i = 0; i < 4; i++) {
        const x0 = w * (0.50 + i * 0.14);
        cx.beginPath();
        cx.moveTo(x0, 0);
        cx.lineTo(x0 + w * 0.09, h * 0.68);
        cx.stroke();
      }
      cx.beginPath();
      cx.moveTo(w * 0.48, h * 0.28);
      cx.lineTo(w, h * 0.16);
      cx.moveTo(w * 0.52, h * 0.54);
      cx.lineTo(w, h * 0.42);
      cx.stroke();
      cx.restore();

      // Floating arcane sapphire-gold inscription sigil (天物刻印)
      const cx0 = w * 0.38;
      const cy0 = h * 0.50;
      const r0 = Math.min(w, h) * 0.23;

      const runeGlow = cx.createRadialGradient(cx0, cy0, 4, cx0, cy0, r0 * 1.9);
      runeGlow.addColorStop(0, "rgba(116, 186, 255, 0.42)");
      runeGlow.addColorStop(0.45, "rgba(223, 192, 128, 0.18)");
      runeGlow.addColorStop(1, "rgba(14, 16, 22, 0)");
      cx.fillStyle = runeGlow;
      cx.fillRect(0, 0, w, h);

      cx.save();
      cx.strokeStyle = "rgba(238, 212, 152, 0.42)";
      cx.lineWidth = Math.max(1.2, w * 0.0022);
      cx.beginPath();
      cx.arc(cx0, cy0, r0, 0, Math.PI * 2);
      cx.stroke();

      cx.strokeStyle = "rgba(136, 198, 255, 0.48)";
      cx.lineWidth = Math.max(1, w * 0.0018);
      cx.beginPath();
      cx.arc(cx0, cy0, r0 * 0.72, 0, Math.PI * 2);
      cx.stroke();

      // Inscribed diamond & star geometry inside sigil
      cx.strokeStyle = "rgba(255, 240, 200, 0.30)";
      cx.beginPath();
      cx.moveTo(cx0, cy0 - r0);
      cx.lineTo(cx0 + r0 * 0.86, cy0 + r0 * 0.5);
      cx.lineTo(cx0 - r0 * 0.86, cy0 + r0 * 0.5);
      cx.closePath();
      cx.stroke();
      cx.beginPath();
      cx.moveTo(cx0, cy0 + r0);
      cx.lineTo(cx0 + r0 * 0.86, cy0 - r0 * 0.5);
      cx.lineTo(cx0 - r0 * 0.86, cy0 - r0 * 0.5);
      cx.closePath();
      cx.stroke();
      cx.restore();

      // Delicate floating golden bokeh light motes
      const motes = [
        [0.24, 0.32, 3.2, 0.55],
        [0.48, 0.26, 2.2, 0.45],
        [0.62, 0.46, 4.0, 0.35],
        [0.30, 0.66, 2.8, 0.48],
        [0.54, 0.68, 3.4, 0.40],
        [0.72, 0.58, 2.4, 0.38],
        [0.18, 0.54, 2.0, 0.32],
      ];
      for (const [mx, my, mr, ma] of motes) {
        cx.fillStyle = `rgba(255, 236, 194, ${ma})`;
        cx.beginPath();
        cx.arc(w * mx, h * my, variant === "stage" ? mr * 1.4 : mr, 0, Math.PI * 2);
        cx.fill();
      }
      break;
    }

    case "sword-moon": {
      // Moon glow
      const moon = cx.createRadialGradient(w * 0.68, h * 0.28, w * 0.02, w * 0.68, h * 0.28, w * 0.44);
      moon.addColorStop(0, "rgba(255, 238, 198, 0.94)");
      moon.addColorStop(0.28, "rgba(244, 196, 126, 0.42)");
      moon.addColorStop(0.65, "rgba(157, 107, 255, 0.16)");
      moon.addColorStop(1, "rgba(11, 11, 16, 0)");
      cx.fillStyle = moon;
      cx.fillRect(0, 0, w, h);

      cx.fillStyle = "rgba(255, 236, 196, 0.88)";
      cx.beginPath();
      cx.arc(w * 0.68, h * 0.28, Math.min(w, h) * 0.11, 0, Math.PI * 2);
      cx.fill();

      // Mountain ridges
      cx.fillStyle = "rgba(18, 16, 28, 0.78)";
      cx.beginPath();
      cx.moveTo(0, h * 0.74);
      cx.quadraticCurveTo(w * 0.26, h * 0.56, w * 0.52, h * 0.68);
      cx.quadraticCurveTo(w * 0.78, h * 0.52, w, h * 0.64);
      cx.lineTo(w, h);
      cx.lineTo(0, h);
      cx.closePath();
      cx.fill();

      // Dramatic sword slash arc
      const blade = cx.createLinearGradient(w * 0.12, h * 0.66, w * 0.9, h * 0.16);
      blade.addColorStop(0, "rgba(255, 255, 255, 0.05)");
      blade.addColorStop(0.55, "rgba(255, 240, 206, 0.92)");
      blade.addColorStop(1, "rgba(244, 196, 126, 0.15)");
      cx.strokeStyle = blade;
      cx.lineWidth = Math.max(2, w * 0.006);
      cx.beginPath();
      cx.moveTo(w * 0.12, h * 0.68);
      cx.quadraticCurveTo(w * 0.48, h * 0.36, w * 0.92, h * 0.14);
      cx.stroke();
      break;
    }

    case "crimson-palace": {
      const lantern = cx.createRadialGradient(w * 0.64, h * 0.36, 4, w * 0.64, h * 0.36, w * 0.48);
      lantern.addColorStop(0, "rgba(245, 193, 123, 0.85)");
      lantern.addColorStop(0.38, "rgba(200, 75, 49, 0.38)");
      lantern.addColorStop(1, "rgba(13, 8, 9, 0)");
      cx.fillStyle = lantern;
      cx.fillRect(0, 0, w, h);

      // Moon window ring
      cx.strokeStyle = "rgba(245, 193, 123, 0.24)";
      cx.lineWidth = 1.5;
      cx.beginPath();
      cx.arc(w * 0.5, h * 0.52, Math.min(w, h) * 0.34, 0, Math.PI * 2);
      cx.stroke();

      // Palace eaves silhouette
      cx.fillStyle = "rgba(17, 7, 9, 0.9)";
      cx.beginPath();
      cx.moveTo(0, h * 0.38);
      cx.quadraticCurveTo(w * 0.5, h * 0.22, w, h * 0.38);
      cx.lineTo(w, h * 0.44);
      cx.quadraticCurveTo(w * 0.5, h * 0.29, 0, h * 0.44);
      cx.closePath();
      cx.fill();

      // Glowing lantern orb
      cx.fillStyle = "#d95b38";
      cx.beginPath();
      cx.ellipse(w * 0.64, h * 0.45, w * 0.032, h * 0.06, 0, 0, Math.PI * 2);
      cx.fill();
      cx.fillStyle = "#ffe9c6";
      cx.beginPath();
      cx.ellipse(w * 0.64, h * 0.45, w * 0.016, h * 0.034, 0, 0, Math.PI * 2);
      cx.fill();
      break;
    }

    case "neon-rain":
    case "cyber-rift": {
      const glowA = cx.createRadialGradient(w * 0.28, h * 0.32, 4, w * 0.28, h * 0.32, w * 0.45);
      glowA.addColorStop(0, "rgba(121, 200, 232, 0.55)");
      glowA.addColorStop(1, "rgba(9, 11, 18, 0)");
      cx.fillStyle = glowA;
      cx.fillRect(0, 0, w, h);

      const glowB = cx.createRadialGradient(w * 0.76, h * 0.52, 4, w * 0.76, h * 0.52, w * 0.42);
      glowB.addColorStop(0, drama.motif === "neon-rain" ? "rgba(230, 107, 140, 0.42)" : "rgba(90, 126, 224, 0.48)");
      glowB.addColorStop(1, "rgba(9, 11, 18, 0)");
      cx.fillStyle = glowB;
      cx.fillRect(0, 0, w, h);

      // Skyline / orbital rings
      if (drama.motif === "cyber-rift") {
        cx.strokeStyle = "rgba(144, 194, 240, 0.32)";
        cx.lineWidth = 1.6;
        cx.beginPath();
        cx.ellipse(w * 0.5, h * 0.46, w * 0.36, h * 0.14, -0.24, 0, Math.PI * 2);
        cx.stroke();
        cx.beginPath();
        cx.arc(w * 0.5, h * 0.46, Math.min(w, h) * 0.14, 0, Math.PI * 2);
        cx.fillStyle = "rgba(228, 240, 255, 0.22)";
        cx.fill();
      } else {
        cx.fillStyle = "rgba(8, 12, 20, 0.72)";
        const bars = [0.08, 0.2, 0.34, 0.58, 0.74, 0.86];
        const heights = [0.46, 0.62, 0.38, 0.54, 0.68, 0.42];
        for (let i = 0; i < bars.length; i++) {
          cx.fillRect(w * bars[i], h * (1 - heights[i]), w * 0.11, h * heights[i]);
        }
        // Rain streaks
        cx.strokeStyle = "rgba(180, 228, 255, 0.18)";
        cx.lineWidth = 1;
        for (let i = 0; i < 12; i++) {
          const rx = w * ((i * 0.089 + 0.05) % 1);
          const ry = h * ((i * 0.17) % 0.7);
          cx.beginPath();
          cx.moveTo(rx, ry);
          cx.lineTo(rx - 8, ry + 34);
          cx.stroke();
        }
      }
      break;
    }

    default: {
      // Lush atmospheric dual-orb wash + ink ridge silhouette for remaining motifs
      const orb1 = cx.createRadialGradient(w * 0.64, h * 0.32, 4, w * 0.64, h * 0.32, w * 0.52);
      orb1.addColorStop(0, pal.accent);
      orb1.addColorStop(0.45, pal.glow);
      orb1.addColorStop(1, "rgba(10, 12, 18, 0)");
      cx.save();
      cx.globalAlpha = 0.55;
      cx.fillStyle = orb1;
      cx.fillRect(0, 0, w, h);
      cx.restore();

      cx.strokeStyle = pal.accent;
      cx.save();
      cx.globalAlpha = 0.25;
      cx.lineWidth = 1.5;
      cx.beginPath();
      cx.arc(w * 0.64, h * 0.32, Math.min(w, h) * 0.22, 0, Math.PI * 2);
      cx.stroke();
      cx.restore();

      cx.fillStyle = "rgba(10, 12, 16, 0.72)";
      cx.beginPath();
      cx.moveTo(0, h * 0.76);
      cx.quadraticCurveTo(w * 0.3, h * 0.60, w * 0.58, h * 0.72);
      cx.quadraticCurveTo(w * 0.82, h * 0.58, w, h * 0.68);
      cx.lineTo(w, h);
      cx.lineTo(0, h);
      cx.closePath();
      cx.fill();
      break;
    }
  }

  // Soft bottom cinema vignette for readable overlays
  const vignette = cx.createLinearGradient(0, h * 0.45, 0, h);
  vignette.addColorStop(0, "rgba(11, 13, 18, 0)");
  vignette.addColorStop(0.7, variant === "stage" ? "rgba(11, 13, 18, 0.55)" : "rgba(11, 13, 18, 0.45)");
  vignette.addColorStop(1, variant === "stage" ? "rgba(11, 13, 18, 0.92)" : "rgba(11, 13, 18, 0.88)");
  cx.fillStyle = vignette;
  cx.fillRect(0, 0, w, h);
}

export function CinemaArtwork(props: {
  drama: Drama;
  variant?: "stage" | "poster" | "thumb";
  borderRadius?: number;
}) {
  return (
    <View style={{position:"absolute",top:0,bottom:0,left:0,right:0,overflow:"hidden",borderRadius:props.borderRadius ?? 0}}>
    <Canvas
      style={{
        position: "absolute",
        top: 0,
        left: 0,
        right: 0,
        bottom: 0,
        borderRadius: props.borderRadius ?? 0,
      }}
      draw={(cx, size) => drawDramaScene(cx, size, props.drama, props.variant ?? "poster")}
    />
    <HppImage id={props.drama.pluginId} asset={props.variant==="stage" ? props.drama.item.backdrop ?? props.drama.cover : props.drama.cover} />
    <If when={props.variant==="stage" && props.drama.cover}><View style={{position:"absolute",top:0,bottom:0,left:0,right:0,backgroundColor:"rgba(0,0,0,0.42)"}}/></If>
    </View>
  );
}
