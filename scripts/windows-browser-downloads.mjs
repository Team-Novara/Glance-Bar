// Exercise two browser-owned downloads and read the installed app through Windows UI Automation.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { randomUUID } from "node:crypto";
import { mkdir, mkdtemp, readFile, readdir, rm, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import path from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { chromium } from "playwright";
import { startFirefoxDownloads } from "./fixtures/windows-firefox-downloads.mjs";

const [productId, channel, candidateCommit, installerSha256] = process.argv.slice(2);
const selfTest = productId === "--self-test";
if (!selfTest) {
  assert.equal(process.platform, "win32");
  assert.match(productId, /^\d+$/);
  assert.ok(["chrome", "msedge", "firefox"].includes(channel));
}

const work = await mkdtemp(path.join(tmpdir(), "glance-browser-"));
const downloads = selfTest ? path.join(work, "Downloads") : path.join(process.env.USERPROFILE, "Downloads");
await mkdir(downloads, { recursive: true });
const prefix = `glance-validation-${randomUUID()}`;
const filenames = [`${prefix}-a.txt`, `${prefix}-b.txt`];
const content = Buffer.from("Glance Bar browser transfer validation.\r\n".repeat(8192));
const held = new Map();
const observations = [];
const suffix = channel === "firefox" ? ".part" : ".crdownload";

async function waitFor(description, condition, timeout = 20000) {
  const end = Date.now() + timeout;
  while (Date.now() < end) {
    if (await condition()) return;
    await delay(200);
  }
  throw new Error(`Timed out waiting for ${description}.`);
}

async function observe(state) {
  if (selfTest) return; // Self-test covers browser/HTTP/disk only.
  await new Promise((resolve, reject) => {
    const process = spawn("powershell.exe", [
      "-NoProfile", "-NonInteractive", "-STA",
      "-File", "scripts/observe-windows-download-card.ps1", "-ProductId", productId, "-Expected", state,
    ], { stdio: "inherit" });
    process.on("error", reject);
    process.on("exit", code => code === 0 ? resolve() : reject(new Error(`UI Automation ${state}: ${code}`)));
  });
  observations.push({ state, utc: new Date().toISOString() });
}

const server = createServer((request, response) => {
  if (request.url === "/") {
    response.writeHead(200, { "Content-Type": "text/html" });
    response.end(filenames.map((name, i) => `<a href="/${name}">Download ${i + 1}</a>`).join(" "));
    return;
  }
  const name = request.url.slice(1);
  if (!filenames.includes(name) || held.has(name)) {
    response.writeHead(404).end();
    return;
  }
  response.writeHead(200, {
    "Content-Type": "text/plain", "Content-Disposition": `attachment; filename="${name}"`,
    "Content-Length": content.length, "Cache-Control": "no-store",
  });
  held.set(name, response);
  response.write(content.subarray(0, content.length / 2));
});

async function startChromiumDownloads(url) {
  const context = await chromium.launchPersistentContext(path.join(work, "profile"), {
    ...(selfTest ? { executablePath: process.env.CHROMIUM_PATH, headless: true } : { channel, headless: false }),
  });
  try {
    const version = context.browser().version();
    const pages = [await context.newPage(), await context.newPage()];
    // Configure only the test browser. Use real filenames in the directory
    // that the installed candidate watches, instead of Playwright's GUID store.
    const cdp = await context.newCDPSession(pages[0]);
    const { targetInfo } = await cdp.send("Target.getTargetInfo");
    await cdp.send("Browser.setDownloadBehavior", {
      behavior: "allow", downloadPath: downloads, browserContextId: targetInfo.browserContextId,
    });
    for (const [i, page] of pages.entries()) {
      await page.goto(url);
      await page.getByRole("link", { name: `Download ${i + 1}` }).click();
    }
    return { version, close: () => context.close() };
  } catch (error) {
    await context.close();
    throw error;
  }
}

let browser;
let ownsFixtureNames = false;
try {
  // The product counts all browser temporary files. A clean baseline makes
  // its count attributable to these downloads without touching other files.
  const before = await readdir(downloads);
  assert.ok(!before.some(name => /\.(part|crdownload|tmp|download|opdownload)$/i.test(name)), "Existing active download on runner");
  assert.ok(!filenames.some(name => before.includes(name)), "Fixture name is already in use");
  ownsFixtureNames = true;
  await observe("resident");
  await new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(0, "127.0.0.1", resolve);
  });
  const url = `http://127.0.0.1:${server.address().port}/`;
  browser = channel === "firefox"
    ? await startFirefoxDownloads({ root: work, directory: downloads, url, headless: selfTest })
    : await startChromiumDownloads(url);
  const { version } = browser;
  await waitFor("two open responses and two browser partial files", async () =>
    held.size === 2 && (await readdir(downloads)).filter(name => name.toLowerCase().endsWith(suffix)).length === 2);
  console.log(`Verified two browser-created partial downloads with ${channel ?? "Chromium"} ${version}.`);
  await observe("active");
  for (const response of held.values()) response.end(content.subarray(content.length / 2));
  await observe("ended");
  await waitFor("both completed browser downloads", async () => {
    const names = await readdir(downloads);
    return filenames.every(name => names.includes(name)) && !names.some(name => name.toLowerCase().endsWith(suffix));
  });
  for (const name of filenames) assert.ok((await readFile(path.join(downloads, name))).equals(content), "Browser file content differs");
  console.log("Verified the completed contents of both fixture downloads.");
  await observe("resident");
  if (!selfTest) {
    await writeFile(`output/windows-browser-${channel}.json`, JSON.stringify({
      candidateCommit, installerSha256, browser: channel, version, observations,
      browserFilesVerified: 2, run: process.env.GITHUB_RUN_ID, attempt: process.env.GITHUB_RUN_ATTEMPT,
    }, null, 2) + "\n");
  }
} finally {
  // Release any held sockets even if UI verification timed out.
  for (const response of held.values()) response.destroy();
  server.closeAllConnections();
  if (server.listening) await new Promise(resolve => server.close(resolve));
  await browser?.close();
  if (ownsFixtureNames) {
    for (const name of filenames) {
      await rm(path.join(downloads, name), { force: true });
      await rm(path.join(downloads, name + suffix), { force: true });
    }
  }
  await rm(work, { recursive: true, force: true });
}
