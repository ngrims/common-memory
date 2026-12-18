import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import {
  ensureMemoryStore,
  parseConfig,
  renderMemoryContext,
} from "../openclaw/render.js";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const rulePath = path.join(root, "rules", "memory.md");

test("declares the OpenClaw capability required for prompt injection", () => {
  const manifest = JSON.parse(fs.readFileSync(path.join(root, "openclaw.plugin.json"), "utf8"));
  assert.deepEqual(manifest.contracts?.conversationAccess, ["read"]);
});

test("defaults to ~/.memory and accepts simple overrides", () => {
  const defaults = parseConfig();
  assert.equal(defaults.memoryDir, path.join(os.homedir(), ".memory"));
  assert.equal(defaults.maxChars, 9000);

  const custom = parseConfig({ memoryDir: "/tmp/common-memory-test", maxChars: 4000 });
  assert.equal(custom.memoryDir, "/tmp/common-memory-test");
  assert.equal(custom.maxChars, 4000);
  assert.throws(() => parseConfig({ memoryDir: "relative" }), /absolute path/);
  assert.throws(() => parseConfig({ agents: ["test-agent"] }), /unknown configuration field/);
});

test("initializes and expands pinned memory and index for OpenClaw", () => {
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "common-memory-"));
  try {
    const memoryDir = path.join(temporary, "store");
    ensureMemoryStore(memoryDir);
    fs.writeFileSync(path.join(memoryDir, "PINNED.md"), "- marker: PINNED_OPENCLAW_OK\n");
    fs.writeFileSync(path.join(memoryDir, "INDEX.md"), "- [marker](marker.md)\n");
    const context = renderMemoryContext({ rulePath, memoryDir });

    assert.match(context, /PINNED_OPENCLAW_OK/);
    assert.match(context, /\[marker\]\(marker\.md\)/);
    assert.ok(!context.includes("trigger: always_on"));
    assert.ok(!context.includes("@[Pinned]"));
    assert.ok(!context.includes("~/.memory"));
    assert.ok(context.includes(`${memoryDir}/PINNED.md`));
  } finally {
    fs.rmSync(temporary, { recursive: true, force: true });
  }
});

test("caps expanded context at the configured size", () => {
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "common-memory-"));
  try {
    const memoryDir = path.join(temporary, "store");
    ensureMemoryStore(memoryDir);
    fs.writeFileSync(path.join(memoryDir, "PINNED.md"), `- ${"x".repeat(5000)}\n`);
    const context = renderMemoryContext({ rulePath, memoryDir, maxChars: 1000 });

    assert.ok(context.length <= 1000);
    assert.match(context, /Truncated:/);
  } finally {
    fs.rmSync(temporary, { recursive: true, force: true });
  }
});


test("tightens store permissions and rejects unsafe memory files", () => {
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "common-memory-"));
  try {
    const memoryDir = path.join(temporary, "store");
    fs.mkdirSync(memoryDir, { mode: 0o755 });
    fs.writeFileSync(path.join(memoryDir, "PINNED.md"), "", { mode: 0o644 });
    fs.writeFileSync(path.join(memoryDir, "INDEX.md"), "", { mode: 0o644 });
    ensureMemoryStore(memoryDir);
    assert.equal(fs.statSync(memoryDir).mode & 0o777, 0o700);
    assert.equal(fs.statSync(path.join(memoryDir, "PINNED.md")).mode & 0o777, 0o600);

    fs.unlinkSync(path.join(memoryDir, "PINNED.md"));
    fs.symlinkSync(path.join(memoryDir, "INDEX.md"), path.join(memoryDir, "PINNED.md"));
    assert.throws(() => ensureMemoryStore(memoryDir), /regular file with one link/);
  } finally {
    fs.rmSync(temporary, { recursive: true, force: true });
  }
});

test("rejects hard-linked, oversized, and invalid UTF-8 memory", () => {
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "common-memory-"));
  try {
    const memoryDir = path.join(temporary, "store");
    ensureMemoryStore(memoryDir);
    const pinned = path.join(memoryDir, "PINNED.md");
    const extra = path.join(temporary, "extra.md");

    fs.linkSync(pinned, extra);
    assert.throws(() => renderMemoryContext({ rulePath, memoryDir }), /one link/);
    fs.unlinkSync(extra);

    fs.writeFileSync(pinned, Buffer.alloc(32 * 1024 + 1, 0x78));
    assert.throws(() => renderMemoryContext({ rulePath, memoryDir }), /exceeds 32768 bytes/);

    fs.writeFileSync(pinned, Buffer.from([0xc3, 0x28]));
    assert.throws(() => renderMemoryContext({ rulePath, memoryDir }), /valid UTF-8/);
  } finally {
    fs.rmSync(temporary, { recursive: true, force: true });
  }
});
