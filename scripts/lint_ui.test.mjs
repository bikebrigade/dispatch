import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { spawnSync } from "node:child_process";

const scanner = resolve("scripts/lint_ui.mjs");
test("scans app JS/CSS and literals, excluding themes and vendor files", () => {
  const cwd = mkdtempSync(join(tmpdir(), "dispatch-lint-"));
  try {
    const fixtures = {
      "lib/example.ex": 'class="bg-gray-100 text-primary"\ncolor: "#123456"\n',
      "assets/js/hook.js": 'el.classList.add("bg-gray-100");\nconst color = "rgba(0, 0, 0, .3)";\n',
      "assets/css/app.css": '@plugin "../vendor/daisyui-theme" {\n --color-base-100: oklch(100% 0 0);\n}\n.bad { color: #abc; }\n.good { color: var(--color-primary); }\n',
      "assets/js/vendor/code.js": 'const ignored = "#ffffff";',
    };
    for (const [file, content] of Object.entries(fixtures)) {
      mkdirSync(join(cwd, file, ".."), { recursive: true });
      writeFileSync(join(cwd, file), content);
    }
    const run = (...args) => spawnSync(process.execPath, [scanner, ...args], { cwd, encoding: "utf8" });
    const summary = run();
    assert.equal(summary.status, 0);
    assert.match(summary.stdout, /5 lines with hard-coded colors in 3 files/);
    assert.equal(run("--strict").status, 1);
    assert.match(run("assets/js/hook.js").stdout, /hook.js:1:/);
    writeFileSync(join(cwd, "assets/js/hook.js"), 'const cls = "bg-base-200 border-neutral text-error";');
    assert.equal(run("--strict", "assets/js/hook.js").status, 0);
    for (const vendor of ["assets/js/vendor/code.js", "assets/js/vendor", resolve(cwd, "assets/js/vendor/code.js")]) {
      const excluded = run("--strict", vendor);
      assert.equal(excluded.status, 0);
      assert.doesNotMatch(excluded.stdout, /#ffffff/);
    }
    assert.equal(run("--strict", "assets/js/vendor", "lib/example.ex").status, 1);
    writeFileSync(join(cwd, "assets/css/app.css"), '@plugin "../vendor/daisyui-theme" {\n --color-primary: #123456;\n}\n');
    for (const css of ["assets/css/app.css", "./assets/css/app.css", resolve(cwd, "assets/css/app.css")]) {
      assert.equal(run("--strict", css).status, 0);
    }
  } finally {
    rmSync(cwd, { recursive: true, force: true });
  }
});
