import { colorScheme, computed, setColorScheme, signal } from "nsh";

export type ThemePref = "dark" | "light" | "system";

export interface Palette {
  isDark: boolean;
  bgVoid: string;
  bgStage: string;
  bgSurface: string;
  bgSurfaceHover: string;
  bgSurfaceAlt: string;
  bgElevated: string;
  bgSubtle: string;
  bgSubtleHover: string;
  bgChip: string;
  bgTrack: string;
  bgGlass: string;
  bgGlassStrong: string;
  bgTitleBar: string;
  borderSubtle: string;
  borderStrong: string;
  inkPrimary: string;
  inkStrong: string;
  inkSecondary: string;
  inkMuted: string;
  accentMist: string;
  accentMistSoft: string;
  accentGold: string;
  accentGoldSoft: string;
  accentSwitch: string;
  accentKnob: string;
  btnPrimaryBg: string;
  btnPrimaryBgHover: string;
  btnPrimaryInk: string;
  pillActiveBg: string;
  pillActiveInk: string;
  success: string;
  successSoft: string;
  warning: string;
  warningSoft: string;
  danger: string;
  dangerSoft: string;
  heart: string;
  star: string;
  shadowCard: string;
  shadowCinema: string;
  scrollThumb: string;
}

export const DARK_PALETTE: Palette = {
  isDark: true,
  bgVoid: "#0d0e12",
  bgStage: "#111319",
  bgSurface: "#151720",
  bgSurfaceHover: "#1b1e2a",
  bgSurfaceAlt: "#11131a",
  bgElevated: "#1f2330",
  bgSubtle: "#1a1d27",
  bgSubtleHover: "#232736",
  bgChip: "#202431",
  bgTrack: "#282c3a",
  bgGlass: "#191c25",
  bgGlassStrong: "#1c202b",
  bgTitleBar: "#0d0e12",
  borderSubtle: "rgba(255, 255, 255, 0.04)",
  borderStrong: "rgba(255, 255, 255, 0.085)",
  inkPrimary: "#eceef2",
  inkStrong: "#f6f7fa",
  inkSecondary: "#949aa6",
  inkMuted: "#626875",
  accentMist: "#9cb2cf",
  accentMistSoft: "#222a38",
  accentGold: "#dfc080",
  accentGoldSoft: "#29241b",
  accentSwitch: "#8fa8c8",
  accentKnob: "#111319",
  btnPrimaryBg: "#f1f3f6",
  btnPrimaryBgHover: "#ffffff",
  btnPrimaryInk: "#111318",
  pillActiveBg: "#282c3a",
  pillActiveInk: "#f8f9fb",
  success: "#9cb2cf",
  successSoft: "#1f2633",
  warning: "#b8c0cf",
  warningSoft: "#242834",
  danger: "#d47580",
  dangerSoft: "#291b20",
  heart: "#eb6f84",
  star: "#e3c072",
  shadowCard: "0 12px 28px -12px rgba(0, 0, 0, 0.48)",
  shadowCinema: "0 22px 54px -16px rgba(0, 0, 0, 0.68)",
  scrollThumb: "#2d3242",
};

export const LIGHT_PALETTE: Palette = {
  isDark: false,
  bgVoid: "#eeece6",
  bgStage: "#12141b",
  bgSurface: "#f7f5f0",
  bgSurfaceHover: "#efece5",
  bgSurfaceAlt: "#eae7df",
  bgElevated: "#e6e3db",
  bgSubtle: "#e7e4dc",
  bgSubtleHover: "#dedad0",
  bgChip: "#e8e5dd",
  bgTrack: "#d8d4ca",
  bgGlass: "#f6f4ee",
  bgGlassStrong: "#faf8f4",
  bgTitleBar: "#eeece6",
  borderSubtle: "rgba(24, 27, 36, 0.05)",
  borderStrong: "rgba(24, 27, 36, 0.10)",
  inkPrimary: "#22252d",
  inkStrong: "#151820",
  inkSecondary: "#5c616e",
  inkMuted: "#868b98",
  accentMist: "#516d90",
  accentMistSoft: "#dfe5ed",
  accentGold: "#b58d46",
  accentGoldSoft: "#ece5d5",
  accentSwitch: "#516d90",
  accentKnob: "#f8f7f3",
  btnPrimaryBg: "#22252f",
  btnPrimaryBgHover: "#303442",
  btnPrimaryInk: "#f8f7f3",
  pillActiveBg: "#faf9f6",
  pillActiveInk: "#181b22",
  success: "#516d90",
  successSoft: "#e2e6ec",
  warning: "#5c616e",
  warningSoft: "#e4e1d9",
  danger: "#b84f5b",
  dangerSoft: "#efe1e2",
  heart: "#df586f",
  star: "#c99a3c",
  shadowCard: "0 10px 24px -12px rgba(26, 29, 40, 0.09)",
  shadowCinema: "0 18px 44px -16px rgba(26, 29, 40, 0.13)",
  scrollThumb: "#cbc7bd",
};

export const themePref = signal<ThemePref>("dark");

export const effectiveTheme = computed<"dark" | "light">(() => {
  const pref = themePref();
  if (pref === "system") return colorScheme();
  return pref;
});

export const palette = computed<Palette>(() =>
  effectiveTheme() === "dark" ? DARK_PALETTE : LIGHT_PALETTE,
);

export function applyThemePref(pref: ThemePref): void {
  themePref.set(pref);
  setColorScheme(pref);
}

export function toggleQuickTheme(): "dark" | "light" {
  const next = effectiveTheme() === "dark" ? "light" : "dark";
  applyThemePref(next);
  return next;
}
