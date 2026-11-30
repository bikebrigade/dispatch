import fs from "node:fs";
import path from "node:path";

// Semantic theme classes (e.g. bg-neutral) are allowed; numbered palettes are not.
const palette = "slate|gray|zinc|neutral|stone|red|orange|amber|yellow|lime|green|emerald|teal|cyan|sky|blue|indigo|violet|purple|fuchsia|pink|rose";
const utility = "text|bg|border(?:-[trblxy])?|ring|ring-offset|divide|outline|fill|stroke|placeholder|from|via|to|decoration|accent|caret|shadow";
const colors = new RegExp(`(?:^|[^\\w-])(?:(?:${utility})-(?:${palette})-\\d{2,3}|(?:${utility})-(?:white|black))(?![\\w-])|#[\\da-fA-F]{8}(?![\\da-zA-Z_-])|#[\\da-fA-F]{6}(?![\\da-zA-Z_-])|#[\\da-fA-F]{4}(?![\\da-zA-Z_-])|#[\\da-fA-F]{3}(?![\\da-zA-Z_-])|\\b(?:rgba?|hsla?|oklch|oklab|lab|lch|color)\\(\\s*(?:[\\d.]|srgb\\b|display-p3\\b)|--color-(?:${palette})-\\d{2,3}\\b`);
const extensions = new Set([".ex", ".exs", ".heex", ".eex", ".js", ".mjs", ".ts", ".css"]);
const ignored = new Set(["vendor", "node_modules", ".git"]);
function filesUnder(file) {
  const relative = path.relative(process.cwd(), path.resolve(file));
  if (relative.split(path.sep).some(component => ignored.has(component))) return [];
  if (fs.statSync(file).isDirectory()) {
    return fs.readdirSync(file).filter(name => !ignored.has(name)).sort()
      .flatMap(name => filesUnder(path.join(file, name)));
  }
  return extensions.has(path.extname(file)) ? [file] : [];
}

const args = process.argv.slice(2);
const strict = args.includes("--strict");
const requested = args.filter(arg => arg !== "--strict");
const files = [...new Set((requested.length ? requested : ["lib", "assets/js", "assets/css"]).flatMap(filesUnder))];
const findings = [];
const themeFile = fs.existsSync("assets/css/app.css") ? fs.realpathSync("assets/css/app.css") : null;
for (const file of files) {
  const themeDefinitions = themeFile && fs.realpathSync(file) === themeFile;
  let theme = false;
  for (const [index, line] of fs.readFileSync(file, "utf8").split(/\r?\n/).entries()) {
    // Literal colors belong in theme definitions; do not exempt the rest of app.css.
    if (themeDefinitions && /^@plugin "\.\.\/vendor\/daisyui-theme" \{/.test(line)) theme = true;
    if (!theme && colors.test(line)) findings.push({ file, line: index + 1, text: line });
    if (theme && /^\}/.test(line)) theme = false;
  }
}
if (requested.length) {
  for (const finding of findings) console.log(`${finding.file}:${finding.line}:${finding.text}`);
} else if (findings.length) {
  const counts = new Map();
  for (const { file } of findings) counts.set(file, (counts.get(file) || 0) + 1);
  for (const [file, count] of [...counts].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))) console.log(`${file}:${count}`);
  console.log(`\n${findings.length} lines with hard-coded colors in ${counts.size} files.`);
  console.log("Use daisyUI theme colors (see AGENTS.md). Theme definitions and vendored code are excluded.");
} else {
  console.log("No hard-coded colors found.");
}
process.exitCode = strict && findings.length ? 1 : 0;
