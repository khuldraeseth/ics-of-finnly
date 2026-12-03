import { build } from "esbuild";
import { readFileSync } from "node:fs";

const pkg = JSON.parse(readFileSync("package.json", "utf8"));

await build({
  entryPoints: ["src/handler.ts"],
  bundle: true,
  platform: "node",
  target: "node26",
  format: "cjs",
  outfile: "build/index.js",
  define: {
    APP_NAME: JSON.stringify(pkg.name),
    AUTHOR: JSON.stringify(pkg.author.name),
    VERSION: JSON.stringify(pkg.version),
  },
});
