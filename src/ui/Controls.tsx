import { reduceMotion, Text, View, type JSX } from "nsh";
import { Button, Switch } from "nsh/base";
import { motionMs, motionTime, settle } from "./Motion";
import { palette } from "../theme/tokens";
import { HGhubMark, Icon, type IconName } from "./Icon";

export function HGhubLogo(props: { size?: number; compact?: boolean }) {
  return (
    <View style={{ flexDirection: "row", alignItems: "center", gap: 9 }}>
      <HGhubMark size={props.size ?? 24} />
      <If when={!props.compact}>
        <Text
          style={{
            fontSize: 17,
            fontWeight: "600",
            letterSpacing: 0.4,
            color: palette().accentGold,
          }}
        >
          HGhub
        </Text>
      </If>
    </View>
  );
}

export function CinemaSwitch(props: {
  checked: boolean;
  onChange: (next: boolean) => void;
  accessibilityLabel?: string;
  disabled?: boolean;
}) {
  return (
    <Switch
      checked={props.checked}
      disabled={props.disabled}
      accessibilityLabel={props.accessibilityLabel}
      onChange={(e) => props.onChange(e.checked)}
      trackStyle={{
        width: 42,
        height: 24,
        borderRadius: 12,
        padding: 3,
        justifyContent: "center",
        backgroundColor: props.checked ? palette().accentSwitch : palette().bgTrack,
        transitionProperty: "background-color",
        transitionDuration: motionMs(motionTime.selection),
        transitionTimingFunction: settle,
      }}
      thumbStyle={{
        width: 18,
        height: 18,
        borderRadius: 9,
        backgroundColor: props.checked ? palette().accentKnob : palette().inkStrong,
        transform: [{ translateX: props.checked ? 18 : 0 }],
        transitionProperty: "transform",
        transitionDuration: motionMs(motionTime.selection),
        transitionTimingFunction: settle,
      }}
    />
  );
}

export function CinemaButton(props: {
  label?: string;
  icon?: IconName;
  variant?: "primary" | "subtle" | "ghost" | "mist" | "danger";
  size?: "sm" | "md";
  disabled?: boolean;
  onPress: () => void;
  rightBadge?: string;
  accessibilityLabel?: string;
}) {
  const variant = () => props.variant ?? "subtle";
  const size = () => props.size ?? "md";

  const bg = () => {
    const p = palette();
    switch (variant()) {
      case "primary":
        return p.btnPrimaryBg;
      case "mist":
        return p.accentMistSoft;
      case "danger":
        return p.dangerSoft;
      case "ghost":
        return "transparent";
      default:
        return p.bgSubtle;
    }
  };

  const hoverBg = () => {
    const p = palette();
    switch (variant()) {
      case "primary":
        return p.btnPrimaryBgHover;
      case "mist":
        return p.bgSubtleHover;
      case "danger":
        return p.dangerSoft;
      default:
        return p.bgSubtleHover;
    }
  };

  const fg = () => {
    const p = palette();
    switch (variant()) {
      case "primary":
        return p.btnPrimaryInk;
      case "mist":
        return p.accentMist;
      case "danger":
        return p.danger;
      default:
        return p.inkPrimary;
    }
  };

  return (
    <Button
      disabled={props.disabled}
      accessibilityLabel={props.accessibilityLabel ?? props.label}
      onPress={props.onPress}
      style={{
        flexDirection: "row",
        alignItems: "center",
        justifyContent: "center",
        gap: 6,
        height: size() === "sm" ? 30 : 36,
        paddingHorizontal: size() === "sm" ? 13 : 16,
        borderRadius: 999,
        backgroundColor: bg(),
        opacity: props.disabled ? 0.45 : 1,
        transitionProperty: "background-color, opacity, transform",
        transitionDuration: motionMs(motionTime.press),
        transitionTimingFunction: settle,
      }}
      hoverStyle={{ backgroundColor: hoverBg() }}
      activeStyle={{ scale: reduceMotion()?1:0.96 }}
    >
      <If when={props.icon}>
        {(name) => <Icon name={name()} size={size() === "sm" ? 13 : 15} color={fg()} />}
      </If>
      <If when={props.label}>
        {(text) => (
          <Text
            style={{
              fontSize: size() === "sm" ? 12 : 13,
              fontWeight: variant() === "primary" ? "600" : "500",
              color: fg(),
            }}
          >
            {text()}
          </Text>
        )}
      </If>
      <If when={props.rightBadge}>
        {(badge) => (
          <Text style={{ fontSize: 11, fontWeight: "600", color: fg(), opacity: 0.8 }}>
            {badge()}
          </Text>
        )}
      </If>
    </Button>
  );
}

export function PillTab(props: {
  label: string;
  active: boolean;
  onPress: () => void;
  icon?: IconName;
  count?: number;
  size?: "sm" | "md";
  segmentWidth?: number;
}) {
  const size = () => props.size ?? "md";
  return (
    <Button
      onPress={props.onPress}
      accessibilityState={{selected:props.active}}
      style={{
        flexDirection: "row",
        alignItems: "center",
        justifyContent: "center",
        gap: 6,
        height: size() === "sm" ? 28 : 32,
        width: props.segmentWidth,
        paddingHorizontal: props.segmentWidth ? 0 : size() === "sm" ? 12 : 15,
        borderRadius: 999,
        backgroundColor: props.active && !props.segmentWidth ? palette().pillActiveBg : "transparent",
        boxShadow: props.active && !props.segmentWidth && !palette().isDark ? "0 2px 6px rgba(20,24,34,0.07)" : undefined,
        transitionProperty: "background-color, transform",
        transitionDuration: motionMs(motionTime.selection),
        transitionTimingFunction: settle,
      }}
      hoverStyle={{
        backgroundColor: props.active ? (props.segmentWidth ? "transparent" : palette().pillActiveBg) : palette().bgSubtleHover,
      }}
      activeStyle={{ scale: reduceMotion()?1:0.96 }}
    >
      <If when={props.icon}>
        {(name) => (
          <Icon
            name={name()}
            size={size() === "sm" ? 13 : 14}
            color={props.active ? palette().pillActiveInk : palette().inkSecondary}
          />
        )}
      </If>
      <Text
        style={{
          fontSize: size() === "sm" ? 12 : 13,
          fontWeight: props.active ? "600" : "500",
          color: props.active ? palette().pillActiveInk : palette().inkSecondary,
        }}
      >
        {props.label}
      </Text>
      <If when={props.count !== undefined}>
        <Text
          style={{
            fontSize: 11,
            fontWeight: "500",
            color: props.active ? palette().inkSecondary : palette().inkMuted,
          }}
        >
          {props.count}
        </Text>
      </If>
    </Button>
  );
}

export function Chip(props: {
  label: string;
  active?: boolean;
  tone?: "default" | "mist";
  onPress?: () => void;
}) {
  const tone = () => props.tone ?? "default";
  const bg = () => {
    const p = palette();
    if (props.active) return p.btnPrimaryBg;
    if (tone() === "mist") return p.accentMistSoft;
    return p.bgChip;
  };
  const fg = () => {
    const p = palette();
    if (props.active) return p.btnPrimaryInk;
    if (tone() === "mist") return p.accentMist;
    return p.inkSecondary;
  };

  if (props.onPress) {
    return (
      <Button
        onPress={props.onPress}
        style={{
          paddingHorizontal: 11,
          paddingVertical: 5,
          borderRadius: 999,
          backgroundColor: bg(),
          transitionProperty: "background-color, transform",
          transitionDuration: motionMs(motionTime.selection),
          transitionTimingFunction: settle,
        }}
        hoverStyle={{
          backgroundColor: props.active ? palette().btnPrimaryBgHover : palette().bgSubtleHover,
        }}
        activeStyle={{ scale: reduceMotion()?1:0.96 }}
      >
        <Text style={{ fontSize: 12, fontWeight: props.active ? "600" : "500", color: fg() }}>
          {props.label}
        </Text>
      </Button>
    );
  }

  return (
    <View
      style={{
        paddingHorizontal: 8,
        paddingVertical: 3,
        borderRadius: 999,
        backgroundColor: bg(),
      }}
    >
      <Text style={{ fontSize: 11, fontWeight: "500", color: fg() }}>{props.label}</Text>
    </View>
  );
}

export function Kbd(props: { label: string }) {
  return (
    <View
      style={{
        paddingHorizontal: 6,
        paddingVertical: 2,
        borderRadius: 5,
        backgroundColor: palette().bgElevated,
      }}
    >
      <Text style={{ fontSize: 10, fontWeight: "600", color: palette().inkMuted }}>
        {props.label}
      </Text>
    </View>
  );
}

export function SurfaceCard(props: {
  children?: JSX.Element;
  padding?: number;
  radius?: number;
  style?: Record<string, unknown>;
}) {
  return (
    <View
      style={{
        backgroundColor: palette().bgSurface,
        borderRadius: props.radius ?? 22,
        borderCurve: "continuous",
        padding: props.padding ?? 18,
        boxShadow: palette().shadowCard,
        ...(props.style ?? {}),
      }}
    >
      {props.children}
    </View>
  );
}

export function EqualizerBars(props: { color: string; active?: boolean }) {
  return (
    <View style={{ flexDirection: "row", alignItems: "flex-end", gap: 2, height: 12 }}>
      <View
        style={{
          width: 2.5,
          height: props.active ? 7 : 5,
          borderRadius: 1.5,
          backgroundColor: props.color,
        }}
      />
      <View
        style={{
          width: 2.5,
          height: props.active ? 12 : 8,
          borderRadius: 1.5,
          backgroundColor: props.color,
        }}
      />
      <View
        style={{
          width: 2.5,
          height: props.active ? 9 : 6,
          borderRadius: 1.5,
          backgroundColor: props.color,
        }}
      />
    </View>
  );
}
