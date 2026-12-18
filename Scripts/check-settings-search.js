#!/usr/bin/env node
// Every Settings search result must have somewhere to land.
//
// A `Form` cannot be asked what sections or rows it holds, so `SettingsSearchCatalog` is written by
// hand and its targets are matched to the panes textually. An entry with nothing to scroll to still
// compiles, reads fine, and fails only at runtime — as a result that navigates and then sits there.
//
// Usage: node Scripts/check-settings-search.js   (run by ./Scripts/lint.sh)
"use strict";

const fs = require("fs");
const path = require("path");

const ROOT = path.join(__dirname, "..");
const ANCHORS = "Tinycast/Features/Settings/SettingsAnchor.swift";
const CATALOG = "Tinycast/Features/Settings/SettingsSearchCatalog.swift";

function swiftSources(dir, found = []) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) swiftSources(full, found);
    else if (entry.name.endsWith(".swift")) found.push(full);
  }
  return found;
}

const anchorSource = fs.readFileSync(path.join(ROOT, ANCHORS), "utf8");
const catalog = fs.readFileSync(path.join(ROOT, CATALOG), "utf8");
const source = swiftSources(path.join(ROOT, "Tinycast"))
  .map((f) => fs.readFileSync(f, "utf8"))
  .join("\n");

const problems = [];

// 1. Every anchor is claimed by a section.
for (const [, anchor] of anchorSource.matchAll(/static let (\w+) = Self\(\s*tab: \.\w+, title:/g)) {
  const claimed =
    source.includes(`SettingsSectionHeader(.${anchor})`) ||
    source.includes(`SettingsSectionHeader(anchor: .${anchor})`) ||
    source.includes(`settingsAnchor(.${anchor})`) ||
    source.includes(`anchor: .${anchor}`);
  if (!claimed) problems.push(`anchor .${anchor} — no Section declares it`);
}

// 2. A row and its search entry must use the same literal or shared title.
for (const m of catalog.matchAll(/\.init\(\s*\.(\w+),\s*("(?:[^"\\]|\\.)*"|\w+(?:\.\w+)+)/g)) {
  const [, anchor, resource] = m;
  if (source.includes(`SettingsRowTitle(.${anchor}, ${resource})`)) continue;
  const title = resource.startsWith('"') ? resource.slice(1, -1) : resource;
  const quoted = title.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const marked =
    new RegExp(`SettingsFeatureToggleLabel\\(\\s*anchor: \\.${anchor}, title: "${quoted}"`).test(source) ||
    // A `SettingsRow` renders the pill from its own title.
    new RegExp(`SettingsRow\\(\\s*title: "${quoted}",[\\s\\S]*?anchor: \\.${anchor}`).test(source) ||
    // A feature pane's master switch, rendered by `FeatureSwitchSection`.
    new RegExp(`anchor: \\.${anchor},\\s*\\n\\s*enableTitle: "${quoted}"`).test(source) ||
    // A launcher category's master switch, rendered by `LauncherCategorySwitchSection`.
    new RegExp(`anchor: \\.${anchor},\\s*title: "${quoted}"`).test(source);
  if (!marked) problems.push(`row “${title}” (.${anchor}) — no SettingsRowTitle marks it`);
}

if (problems.length > 0) {
  console.error("\n✗ Settings search targets with nothing to land on:");
  for (const p of problems) console.error(`  ${p}`);
  console.error("  Mark the row with SettingsRowTitle, or make the entry a `group:` one.");
  process.exit(1);
}
