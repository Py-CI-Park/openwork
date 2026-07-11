import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import path from "node:path";

const usage = `Usage:
  node .opencode/skills/document-convert/scripts/convert.mjs to-md <input> [output.md] [--from <fmt>]
  node .opencode/skills/document-convert/scripts/convert.mjs to-docx <input.md> [output.docx] [--to <fmt>] [--reference-doc <template.docx>]`;

function printUsage(message) {
  if (message) console.error(message);
  console.error(usage);
}

function checkPandoc() {
  const probe = spawnSync("pandoc", ["--version"], { stdio: "ignore", shell: true });
  if (probe.error || probe.status !== 0) {
    console.error("pandoc was not found on PATH. Install it first (see SKILL.md 'Setup').");
    return false;
  }
  return true;
}

function parseFlags(argv) {
  const positional = [];
  const flags = {};
  for (let index = 0; index < argv.length; index += 1) {
    const arg = argv[index];
    if (arg.startsWith("--")) {
      const key = arg.slice(2);
      const value = argv[index + 1];
      if (value === undefined || value.startsWith("--")) {
        flags[key] = true;
      } else {
        flags[key] = value;
        index += 1;
      }
      continue;
    }
    positional.push(arg);
  }
  return { positional, flags };
}

function withDefaultExt(inputPath, outputPath, ext) {
  if (outputPath) return outputPath;
  const parsed = path.parse(inputPath);
  return path.join(parsed.dir, `${parsed.name}${ext}`);
}

function runPandoc(args) {
  const result = spawnSync("pandoc", args, { stdio: "inherit", shell: true });
  if (result.error) {
    console.error(`Failed to run pandoc: ${result.error.message}`);
    return 1;
  }
  return result.status ?? 1;
}

function toMarkdown(positional, flags) {
  const [input, output] = positional;
  if (!input) {
    printUsage("Missing <input> file.");
    return 1;
  }
  if (!existsSync(input)) {
    console.error(`File not found: ${input}`);
    return 1;
  }

  const outPath = withDefaultExt(input, output, ".md");
  const mediaDir = withDefaultExt(input, null, ".media");
  // gfm (GitHub Flavored Markdown) keeps compact pipe tables instead of
  // pandoc's default grid tables, and reads closer to hand-written markdown.
  const args = [input, "-o", outPath, `--extract-media=${mediaDir}`, "--to", "gfm"];
  if (flags.from) args.push("--from", flags.from);

  const status = runPandoc(args);
  if (status === 0) {
    console.log(`Wrote ${outPath}${existsSync(mediaDir) ? ` (media: ${mediaDir}/)` : ""}`);
  }
  return status;
}

function toDocx(positional, flags) {
  const [input, output] = positional;
  if (!input) {
    printUsage("Missing <input> file.");
    return 1;
  }
  if (!existsSync(input)) {
    console.error(`File not found: ${input}`);
    return 1;
  }

  const toFmt = typeof flags.to === "string" ? flags.to : "docx";
  const ext = toFmt === "docx" ? ".docx" : `.${toFmt}`;
  const outPath = withDefaultExt(input, output, ext);
  const args = [input, "-o", outPath, "--to", toFmt];
  if (flags["reference-doc"]) args.push("--reference-doc", flags["reference-doc"]);

  const status = runPandoc(args);
  if (status === 0) console.log(`Wrote ${outPath}`);
  return status;
}

async function main() {
  const [command, ...rest] = process.argv.slice(2);
  if (!command || !["to-md", "to-docx"].includes(command)) {
    printUsage();
    return 1;
  }
  if (!checkPandoc()) return 1;

  const { positional, flags } = parseFlags(rest);
  if (command === "to-md") return toMarkdown(positional, flags);
  return toDocx(positional, flags);
}

process.exitCode = await main();
