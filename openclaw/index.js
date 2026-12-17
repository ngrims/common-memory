import path from "node:path";
import { fileURLToPath } from "node:url";
import { definePluginEntry } from "openclaw/plugin-sdk/plugin-entry";
import { ensureMemoryStore, parseConfig, renderMemoryContext } from "./render.js";

const id = "common-memory";
const name = "Common Memory";
const description =
  "Injects shared Markdown memory rules and selected memory files for explicitly configured agents.";
const pluginRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const rulePath = path.join(pluginRoot, "rules", "memory.md");

export default definePluginEntry({
  id,
  name,
  description,
  register(api) {
    const config = parseConfig(api.pluginConfig);
    ensureMemoryStore(config.memoryDir);
    const agents = new Set(config.agents);

    api.on("before_prompt_build", (_event, context) => {
      if (!context.agentId || !agents.has(context.agentId)) {
        return;
      }
      return {
        appendSystemContext: renderMemoryContext({
          rulePath,
          memoryDir: config.memoryDir,
          maxChars: config.maxChars,
        }),
      };
    });
  },
});
