#!/usr/bin/env node
// MCP server that lets an AI agent inspect and test the FiveM/ESX server
// through the ai_bridge resource (POST http://127.0.0.1:30120/ai_bridge/rpc).
//
// Environment:
//   FIVEM_BRIDGE_URL    default http://127.0.0.1:30120/ai_bridge/rpc
//   FIVEM_SECRETS_PATH  secrets.cfg that contains `set ai_bridge_token "..."`
//   FIVEM_BRIDGE_TOKEN  token (overrides FIVEM_SECRETS_PATH)
//   FIVEM_LOG_PATH      fxserver.log path for read_log

import { readFileSync, existsSync, statSync, openSync, readSync, closeSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { z } from "zod";

const BRIDGE_URL = process.env.FIVEM_BRIDGE_URL || "http://127.0.0.1:30120/ai_bridge/rpc";
const LOG_PATH = process.env.FIVEM_LOG_PATH || "";
const CLIENT_LOG_DIR =
  process.env.FIVEM_CLIENT_LOG_DIR ||
  (process.env.LOCALAPPDATA ? join(process.env.LOCALAPPDATA, "FiveM", "FiveM.app", "logs") : "");
const TIMEOUT_MS = 15000;

function loadToken() {
  if (process.env.FIVEM_BRIDGE_TOKEN) return process.env.FIVEM_BRIDGE_TOKEN;

  const path = process.env.FIVEM_SECRETS_PATH;
  if (!path || !existsSync(path)) return "";

  const match = readFileSync(path, "utf8").match(/^\s*setr?\s+ai_bridge_token\s+"([^"]+)"/m);
  return match ? match[1] : "";
}

async function callBridge(action, params = {}) {
  const token = loadToken();
  if (!token) {
    throw new Error("No bridge token: set FIVEM_SECRETS_PATH or FIVEM_BRIDGE_TOKEN");
  }

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), TIMEOUT_MS);

  let response;
  try {
    response = await fetch(BRIDGE_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` },
      body: JSON.stringify({ action, params }),
      signal: controller.signal,
    });
  } catch (err) {
    throw new Error(`Cannot reach FiveM bridge at ${BRIDGE_URL} (is the server running and ai_bridge started?): ${err.message}`);
  } finally {
    clearTimeout(timer);
  }

  const text = await response.text();
  let body;
  try {
    body = JSON.parse(text);
  } catch {
    throw new Error(`Bridge returned HTTP ${response.status}: ${text.slice(0, 300)}`);
  }

  if (!body.ok) {
    throw new Error(body.error || `Bridge error (HTTP ${response.status})`);
  }

  return body.result;
}

function asText(value) {
  return { content: [{ type: "text", text: typeof value === "string" ? value : JSON.stringify(value, null, 2) }] };
}

function asError(err) {
  return { isError: true, content: [{ type: "text", text: String(err?.message || err) }] };
}

const server = new McpServer({ name: "fivem-esx", version: "1.0.0" });

/** Registers a tool that forwards its arguments to a bridge action. */
function bridgeTool(name, description, inputSchema, { action = name, readOnly = false, destructive = false } = {}) {
  server.registerTool(
    name,
    {
      description,
      inputSchema,
      annotations: { readOnlyHint: readOnly, destructiveHint: destructive, openWorldHint: false },
    },
    async (args) => {
      try {
        return asText(await callBridge(action, args ?? {}));
      } catch (err) {
        return asError(err);
      }
    },
  );
}

const player = z.number().int().positive().describe("Player server id (see list_players)");
const account = z.string().default("money").describe("ESX account: money, bank or black_money");

// ---- Read-only -------------------------------------------------------------
bridgeTool("server_status", "FiveM/ESX server status: players online, resources, ESX version, locale.", {}, { readOnly: true });
bridgeTool("list_players", "List online players with job, group, money and death state.", {}, { readOnly: true });
bridgeTool("get_player", "Full detail of one player: accounts, inventory, weight, loadout, coords, metadata.", { player }, { readOnly: true });
bridgeTool("get_client_state", "Ask the player's game client for live state: health, armor, vehicle, weapon, NUI focus, FPS.", { player }, { readOnly: true });
bridgeTool("list_items", "List registered ESX items with weight and per-item limit (-1 = unlimited), optionally filtered by name/label.", { search: z.string().optional() }, { readOnly: true });
bridgeTool("list_jobs", "List ESX jobs and their grades.", {}, { readOnly: true });
bridgeTool("list_resources", "List server resources and their state (optionally filtered).", { search: z.string().optional() }, { readOnly: true });
bridgeTool(
  "get_events",
  "Recent in-game events (joins, drops, deaths, chat, money/item/job changes, bridge calls). Pass `since` = lastId from a previous call to get only new events.",
  { since: z.number().int().nonnegative().optional(), limit: z.number().int().positive().max(300).optional() },
  { readOnly: true },
);

// ---- Economy / inventory ---------------------------------------------------
bridgeTool("give_money", "Add money to a player's account.", { player, account, amount: z.number().int().positive() });
bridgeTool("remove_money", "Remove money from a player's account (fails if balance would go negative).", { player, account, amount: z.number().int().positive() });
bridgeTool("set_money", "Set a player's account balance.", { player, account, amount: z.number().int().nonnegative() }, { destructive: true });
bridgeTool(
  "give_item",
  "Give an item to a player. Checks the per-item limit (items.limit) and total carry weight; ignoreWeight=true skips the weight check, ignoreLimit=true skips both.",
  { player, item: z.string(), count: z.number().int().positive().default(1), ignoreWeight: z.boolean().optional(), ignoreLimit: z.boolean().optional() },
);
bridgeTool("remove_item", "Remove an item from a player's inventory.", { player, item: z.string(), count: z.number().int().positive().default(1) });
bridgeTool("clear_inventory", "Remove ALL items from a player's inventory.", { player }, { destructive: true });
bridgeTool("give_weapon", "Give a weapon (e.g. WEAPON_PISTOL). Adds ammo if the player already has it.", { player, weapon: z.string(), ammo: z.number().int().nonnegative().default(100) });
bridgeTool("remove_weapon", "Remove a weapon from a player.", { player, weapon: z.string() });

// ---- Player management -----------------------------------------------------
bridgeTool("set_job", "Set a player's job and grade.", { player, job: z.string(), grade: z.number().int().nonnegative().default(0) });
bridgeTool("set_group", "Set a player's permission group (must be in Config.ValidGroups).", { player, group: z.string() }, { destructive: true });
bridgeTool(
  "teleport",
  "Teleport a player to coordinates, or to another player with toPlayer.",
  { player, x: z.number().optional(), y: z.number().optional(), z: z.number().optional(), heading: z.number().optional(), toPlayer: z.number().int().positive().optional() },
);
bridgeTool("revive", "Revive a dead player (esx_death).", { player });
bridgeTool("heal", "Restore a player's health to max.", { player });
bridgeTool("save_player", "Force-save a player's data to the database now.", { player });
bridgeTool("kick", "Kick a player from the server.", { player, reason: z.string().optional() }, { destructive: true });

// ---- Messaging / client UI -------------------------------------------------
bridgeTool("notify", "Show a notification to one player.", { player, message: z.string(), type: z.enum(["info", "success", "error"]).optional() });
bridgeTool("announce", "Broadcast a chat announcement to everyone.", { message: z.string() });
bridgeTool(
  "client_action",
  "Run a UI/test action on the player's game client: open_inventory, close_ui, run_client_command (args.command, e.g. 'e dance'), console_marker (args.text, prints a marker line to F8 for read_client_log).",
  {
    player,
    action: z.enum(["open_inventory", "close_ui", "run_client_command", "console_marker"]),
    args: z.object({ command: z.string().optional(), text: z.string().optional() }).optional(),
  },
);

// ---- Server console --------------------------------------------------------
bridgeTool(
  "run_command",
  "Execute a server console command (e.g. 'refresh', 'say hi', 'ensure esx_shops'). Output goes to the server log; use read_log afterwards.",
  { command: z.string().max(512) },
  { destructive: true },
);
bridgeTool("restart_resource", "Restart (ensure) a resource by name.", { resource: z.string() }, { destructive: true });

// ---- Logs (read directly from disk, work even when the bridge is down) ----

/** Reads the tail of a text file and returns cleaned lines. */
function tailLines(path, lines, grep, filter) {
  const size = statSync(path).size;
  const chunk = Math.min(size, 4 * 1024 * 1024);
  const buffer = Buffer.alloc(chunk);
  const fd = openSync(path, "r");
  readSync(fd, buffer, 0, chunk, size - chunk);
  closeSync(fd);

  let all = buffer
    .toString("utf8")
    .replace(/\x1b\[[0-9;]*m/g, "")
    .replace(/\^\d/g, "")
    .split(/\r?\n/);

  if (filter) all = all.filter(filter);

  if (grep) {
    const needle = grep.toLowerCase();
    all = all.filter((line) => line.toLowerCase().includes(needle));
  }

  return all.slice(-lines).join("\n");
}

server.registerTool(
  "read_log",
  {
    description: "Read the last lines of the FiveM SERVER log (fxserver.log), with color codes removed. Optional `grep` filters lines (case-insensitive substring).",
    inputSchema: { lines: z.number().int().positive().max(2000).default(100), grep: z.string().optional() },
    annotations: { readOnlyHint: true, openWorldHint: false },
  },
  async ({ lines, grep }) => {
    try {
      if (!LOG_PATH || !existsSync(LOG_PATH)) {
        return asError(`Log file not found: ${LOG_PATH || "(FIVEM_LOG_PATH not set)"}`);
      }

      return asText(tailLines(LOG_PATH, lines, grep));
    } catch (err) {
      return asError(err);
    }
  },
);

const ERROR_PATTERN = /SCRIPT ERROR|Uncaught|Error:|error|stack traceback|failed|warning/i;

server.registerTool(
  "read_client_log",
  {
    description:
      "Read the local FiveM GAME CLIENT log (everything shown in the F8 console, incl. NUI/browser errors) from the newest CitizenFX_log file on this PC. " +
      "Only works for a player running the game on this same machine; the game writes this file in real time. " +
      "Tip: client_action console_marker prints a marker line you can grep for to find where a test started. " +
      "errorsOnly=true keeps error/warning lines; `grep` filters by substring; `session` 0 = newest log, 1 = previous, ...",
    inputSchema: {
      lines: z.number().int().positive().max(2000).default(100),
      grep: z.string().optional(),
      errorsOnly: z.boolean().default(false),
      session: z.number().int().nonnegative().default(0),
    },
    annotations: { readOnlyHint: true, openWorldHint: false },
  },
  async ({ lines, grep, errorsOnly, session }) => {
    try {
      if (!CLIENT_LOG_DIR || !existsSync(CLIENT_LOG_DIR)) {
        return asError(`Client log folder not found: ${CLIENT_LOG_DIR || "(set FIVEM_CLIENT_LOG_DIR)"}`);
      }

      const files = readdirSync(CLIENT_LOG_DIR)
        .filter((name) => /^CitizenFX_log_.*\.log$/i.test(name))
        .map((name) => ({ name, path: join(CLIENT_LOG_DIR, name), mtime: statSync(join(CLIENT_LOG_DIR, name)).mtimeMs }))
        .sort((a, b) => b.mtime - a.mtime);

      const file = files[session];
      if (!file) return asError(`No client log #${session} (found ${files.length})`);

      const header = `# ${file.name} (last written ${new Date(file.mtime).toLocaleString()})\n`;
      const body = tailLines(file.path, lines, grep, errorsOnly ? (line) => ERROR_PATTERN.test(line) : undefined);

      return asText(header + body);
    } catch (err) {
      return asError(err);
    }
  },
);

await server.connect(new StdioServerTransport());
