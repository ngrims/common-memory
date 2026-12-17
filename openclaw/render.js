import fs from "node:fs";
import path from "node:path";
import { TextDecoder } from "node:util";

const MEMORY_FILES = ["PINNED.md", "INDEX.md"];
const MAX_MEMORY_FILE_BYTES = 32 * 1024;
const DEFAULT_MAX_CHARS = 9000;
const NO_FOLLOW = fs.constants.O_NOFOLLOW ?? 0;

function invalid(message, cause) {
  return new Error(`common-memory: ${message}`, cause ? { cause } : undefined);
}

export function parseConfig(value) {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw invalid("configuration must be an object");
  }
  if (Object.keys(value).some((key) => !["memoryDir", "agents", "maxChars"].includes(key))) {
    throw invalid("unknown configuration field");
  }
  if (
    typeof value.memoryDir !== "string" ||
    !path.isAbsolute(value.memoryDir) ||
    value.memoryDir.includes("\0")
  ) {
    throw invalid("memoryDir must be an absolute path");
  }
  if (
    !Array.isArray(value.agents) ||
    value.agents.length === 0 ||
    value.agents.length > 64 ||
    !value.agents.every(
      (agent) =>
        typeof agent === "string" &&
        agent.length > 0 &&
        agent.length <= 128 &&
        agent === agent.trim(),
    ) ||
    new Set(value.agents).size !== value.agents.length
  ) {
    throw invalid("agents must contain 1 to 64 distinct exact agent IDs");
  }
  const maxChars = value.maxChars ?? DEFAULT_MAX_CHARS;
  if (!Number.isInteger(maxChars) || maxChars < 1000 || maxChars > DEFAULT_MAX_CHARS) {
    throw invalid("maxChars must be an integer from 1000 to 9000");
  }
  return {
    memoryDir: path.normalize(value.memoryDir),
    agents: [...value.agents],
    maxChars,
  };
}

function openRegularMemoryFile(file, flags, mode) {
  let handle;
  try {
    handle = fs.openSync(file, flags | NO_FOLLOW, mode);
    const stat = fs.fstatSync(handle);
    const link = fs.lstatSync(file);
    if (
      !stat.isFile() ||
      stat.nlink !== 1 ||
      link.isSymbolicLink() ||
      !link.isFile() ||
      link.dev !== stat.dev ||
      link.ino !== stat.ino
    ) {
      throw invalid(`${path.basename(file)} must be a regular file with one link`);
    }
    return handle;
  } catch (error) {
    if (handle !== undefined) {
      fs.closeSync(handle);
    }
    if (error?.message?.startsWith("common-memory:")) {
      throw error;
    }
    throw invalid(`${path.basename(file)} must be a regular file with one link`, error);
  }
}

export function ensureMemoryStore(memoryDir) {
  fs.mkdirSync(memoryDir, { recursive: true, mode: 0o700 });
  const directory = fs.lstatSync(memoryDir);
  if (!directory.isDirectory() || directory.isSymbolicLink()) {
    throw invalid("memoryDir must be a real directory, not a symbolic link");
  }
  fs.chmodSync(memoryDir, 0o700);
  for (const name of MEMORY_FILES) {
    const file = path.join(memoryDir, name);
    const handle = openRegularMemoryFile(
      file,
      fs.constants.O_WRONLY | fs.constants.O_APPEND | fs.constants.O_CREAT,
      0o600,
    );
    try {
      fs.fchmodSync(handle, 0o600);
    } finally {
      fs.closeSync(handle);
    }
  }
}

function readMemoryFile(memoryDir, name) {
  const file = path.join(memoryDir, name);
  const handle = openRegularMemoryFile(file, fs.constants.O_RDONLY);
  try {
    const stat = fs.fstatSync(handle);
    if (stat.size > MAX_MEMORY_FILE_BYTES) {
      throw invalid(`${name} exceeds ${MAX_MEMORY_FILE_BYTES} bytes`);
    }
    const content = fs.readFileSync(handle);
    try {
      return new TextDecoder("utf-8", { fatal: true }).decode(content);
    } catch {
      throw invalid(`${name} must be valid UTF-8`);
    }
  } finally {
    fs.closeSync(handle);
  }
}

function stripFrontmatter(text) {
  return text.replace(/^---\r?\n[\s\S]*?\r?\n---\r?\n/, "");
}

function capContext(text, maxChars, memoryDir) {
  if (text.length <= maxChars) {
    return text;
  }
  const notice = `\n\n(Truncated: read ${memoryDir}/PINNED.md and ${memoryDir}/INDEX.md directly.)\n`;
  const available = Math.max(0, maxChars - notice.length);
  const prefix = text.slice(0, available);
  const lastLine = prefix.lastIndexOf("\n");
  return `${lastLine > 0 ? prefix.slice(0, lastLine) : prefix}${notice}`.slice(0, maxChars);
}

export function renderMemoryContext({ rulePath, memoryDir, maxChars = DEFAULT_MAX_CHARS }) {
  let rendered = stripFrontmatter(fs.readFileSync(rulePath, "utf8"));
  rendered = rendered.replace(
    /^@\[[^\]]*\]\(~\/\.memory\/(PINNED\.md|INDEX\.md)\)\s*$/gm,
    (_match, name) => readMemoryFile(memoryDir, name).replace(/\s+$/, ""),
  );
  rendered = rendered.replaceAll("~/.memory", memoryDir);
  return capContext(rendered, maxChars, memoryDir);
}
