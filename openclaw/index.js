import path from "node:path";
import { fileURLToPath } from "node:url";
import { definePluginEntry } from "openclaw/plugin-sdk/plugin-entry";
import { ensureMemoryStore, parseConfig, renderMemoryContext } from "./render.js";

const id = "common-memory";
const name = "Common Memory";
const description =
  "Adds shared Markdown memory alongside OpenClaw's existing workspace memory.";
const pluginRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const rulePath = path.join(pluginRoot, "rules", "memory.md");

export default definePluginEntry({
  id,
  name,
  description,
  register(api) {
    const config = parseConfig(api.pluginConfig);
    ensureMemoryStore(config.memoryDir);

    api.on("before_prompt_build", () => ({
      appendSystemContext: renderMemoryContext({
        rulePath,
        memoryDir: config.memoryDir,
        maxChars: config.maxChars,
      }),
    }));
  },
});
