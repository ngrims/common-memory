import { execFileSync } from "node:child_process";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { definePluginEntry } from "openclaw/plugin-sdk/plugin-entry";

const root = path.dirname(fileURLToPath(import.meta.url));

export default definePluginEntry({
  id: "common-memory",
  name: "Common Memory",
  description: "Shared Markdown memory for agents, consolidated by nightly dreaming.",
  register(api) {
    api.on("before_prompt_build", () => ({
      appendSystemContext: execFileSync(path.join(root, "scripts", "session-start.sh"), {
        encoding: "utf8",
      }),
    }));
  },
});
