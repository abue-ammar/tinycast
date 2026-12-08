// The app's tile colours, top then bottom, as Theme.IconTile.fill draws them, so the two match.
export const iconTints = {
  gray: ["#a9a9af", "#77777d"],
  graphite: ["#55555b", "#1f1f22"],
  blue: ["#4aa3ff", "#0b6bf5"],
  cyan: ["#5cc8f7", "#1b9be0"],
  mint: ["#56d6c4", "#12b2a0"],
  green: ["#5fdd70", "#2dbb49"],
  yellow: ["#ffd43b", "#f5ab00"],
  orange: ["#ffad42", "#ff8600"],
  red: ["#ff6a60", "#ee3b31"],
  pink: ["#ff6b87", "#f52e57"],
  purple: ["#c96bf7", "#a235db"],
  indigo: ["#8583ff", "#5451e0"],
  brown: ["#c2a07a", "#96744f"],
} as const satisfies Record<string, readonly [string, string]>;

export type IconTint = keyof typeof iconTints;
