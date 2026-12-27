// Optional lightweight global OpenCode plugin for Obsidian Drive '79.
// Writes ONLY {"state":"busy"|"idle","timestamp":<unix_seconds>} to ~/.cache/obsidian-drive-79/status.json.
// Zero conversation content is ever read, stored, or transmitted. Zero AI tokens are consumed.
//
// To enable, copy to: ~/.config/opencode/plugins/obsidian-drive-79.ts

import { mkdirSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const STATUS_DIR = join(homedir(), ".cache", "obsidian-drive-79");
const STATUS_FILE = join(STATUS_DIR, "status.json");

function writeState(state: "busy" | "idle") {
  try {
    mkdirSync(STATUS_DIR, { recursive: true });
    writeFileSync(
      STATUS_FILE,
      JSON.stringify({ state, timestamp: Math.floor(Date.now() / 1000) }) + "\n",
      "utf8"
    );
  } catch {
    // Non-fatal: companion app falls back to WAL mtime or continuous mode
  }
}

export const ObsidianDrive79Plugin = async () => {
  return {
    event: async ({ event }: { event: { type?: string; status?: { type?: string } } }) => {
      if (event.type === "session.idle") {
        writeState("idle");
      } else if (event.type === "session.status") {
        const st = event.status?.type;
        writeState(st === "idle" ? "idle" : "busy");
      }
    },
  };
};
