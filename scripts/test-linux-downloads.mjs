import assert from "node:assert/strict";
import { execFile, spawn } from "node:child_process";
import { chmod, mkdtemp, mkdir, rename, rm, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { setTimeout as delay } from "node:timers/promises";
import { promisify } from "node:util";
import { chromium } from "playwright";

// The browser and native reader share only a test-owned download directory.
// Browser filenames, URLs, GUIDs and paths can never appear in native output.
const root = await mkdtemp(join(tmpdir(), "glance-chromium-downloads-"));
const config = join(root, "config");
const target = join(root, "Custom downloads");
const streams = new Map();
const block = Buffer.alloc(4096);
const server = createServer((request, response) => {
  const id = request.url.slice(1);
  if (!["first", "second", "recovery"].includes(id)) {
    response.writeHead(200, { "Content-Type": "text/html" });
    response.end(
      '<a href="/first">first</a><a href="/second">second</a><a href="/recovery">recovery</a>',
    );
    return;
  }
  response.writeHead(200, {
    "Content-Disposition": `attachment; filename="private-${id}.bin"`,
    "Content-Length": block.length * 2,
    "Content-Type": "application/octet-stream",
  });
  response.write(block);
  streams.set(id, response);
});
let browser;
let native;
try {
  await mkdir(config);
  await mkdir(target);
  // An unrelated marker in the conventional directory must not be counted.
  const home = join(root, "home");
  await mkdir(join(home, "Downloads"), { recursive: true });
  await writeFile(join(home, "Downloads", "decoy.crdownload"), "");
  const settings = join(config, "user-dirs.dirs");
  await writeFile(settings, `XDG_DOWNLOAD_DIR="${target}"\n`);
  const { stdout } = await promisify(execFile)(
    "cargo",
    [
      "test",
      "--locked",
      "--manifest-path",
      "src-tauri/Cargo.toml",
      "--lib",
      "--features",
      "linux-downloads-validation",
      "--no-run",
      "--message-format=json",
    ],
    { timeout: 600_000, maxBuffer: 16 * 1024 * 1024 },
  );
  const test = stdout
    .trim()
    .split("\n")
    .map((line) => JSON.parse(line))
    .find(
      (result) => result.target?.name === "app_lib" && result.profile.test && result.executable,
    );
  assert.ok(test, "Cargo did not emit the native test executable");
  const environment = {
    ...process.env,
    HOME: home,
    XDG_CONFIG_HOME: config,
    GLANCE_DOWNLOAD_TEST_CONFIG: config,
  };
  native = spawn(
    test.executable,
    ["monitoring::downloads::tests::browser_observations", "--exact", "--ignored", "--nocapture"],
    { env: environment, stdio: ["pipe", "pipe", "inherit"] },
  );
  const lines = createInterface({ input: native.stdout })[Symbol.asyncIterator]();
  async function read(prefix, timeoutMs) {
    let timer;
    try {
      return await Promise.race([
        (async () => {
          for (;;) {
            const { value, done } = await lines.next();
            if (done) throw new Error("Native reader exited before reporting its observation");
            if (value.includes(prefix)) return value.slice(value.indexOf(prefix) + prefix.length);
          }
        })(),
        new Promise((_, reject) => {
          timer = setTimeout(() => reject(new Error("Native reader timed out")), timeoutMs);
        }),
      ]);
    } finally {
      clearTimeout(timer);
    }
  }
  await read("DOWNLOAD_TEST_READY", 10_000);
  async function expect(status, active, code = "available", command = "next") {
    let observation;
    const deadline = Date.now() + 12_000;
    do {
      native.stdin.write(`${command}\n`);
      observation = JSON.parse(await read("DOWNLOAD_OBSERVATION ", 3_000));
      assert.deepEqual(Object.keys(observation).sort(), [
        "activeDownloads",
        "checkedAt",
        "code",
        "controllable",
        "progress",
        "progressAccuracy",
        "status",
      ]);
      assert.equal(observation.controllable, false);
      assert.equal(observation.progress, null);
      assert.equal(observation.progressAccuracy, "none");
      if (
        observation.status === status &&
        observation.activeDownloads === active &&
        observation.code === code
      ) {
        console.log(`${command}: ${status} (${active}), ${code}`);
        return;
      }
      await delay(100);
    } while (Date.now() < deadline);
    throw new Error(
      `Expected ${status} (${active}), ${code}; observed ${JSON.stringify(observation)}`,
    );
  }

  await new Promise((resolve, reject) =>
    server.once("error", reject).listen(0, "127.0.0.1", resolve),
  );
  browser = await chromium.launch({
    env: environment,
    executablePath: process.env.GLANCE_CHROMIUM || undefined,
  });
  const context = await browser.newContext();
  const page = await context.newPage();
  const origin = `http://127.0.0.1:${server.address().port}`;
  await page.goto(origin);
  const session = await browser.newBrowserCDPSession();
  const { browserContextId } = (
    await (await context.newCDPSession(page)).send("Target.getTargetInfo")
  ).targetInfo;
  await session.send("Browser.setDownloadBehavior", {
    behavior: "allow",
    browserContextId,
    downloadPath: target,
    eventsEnabled: true,
  });
  console.log(`Testing Chromium ${browser.version()} on a loopback server`);
  async function start(id) {
    const started = page.waitForEvent("download", { timeout: 8_000 });
    await page.getByRole("link", { name: id }).click();
    return started;
  }
  await expect("idle", 0);
  await start("first");
  await expect("active", 1);
  const second = await start("second");
  await expect("active", 2);
  await expect("active", 2, "available", "snapshot");
  streams.get("first").end(block);
  await expect("active", 1);
  await second.cancel();
  await expect("ended_unknown", 0);
  await expect("idle", 0);
  if (process.getuid() !== 0) {
    await chmod(target, 0);
    try {
      await expect("error", 0, "permission-denied");
    } finally {
      await chmod(target, 0o700);
    }
    await expect("idle", 0);
  }
  await rename(target, join(root, "previous"));
  await expect("error", 0, "error");
  await mkdir(target);
  await expect("idle", 0);
  await start("recovery");
  await expect("active", 1);
  streams.get("recovery").end(block);
  await expect("ended_unknown", 0);
  await writeFile(settings, 'XDG_DOWNLOAD_DIR="$HOME/"\n');
  await expect("idle", 0, "unsupported");
  native.stdin.end("quit\n");
  assert.equal(await new Promise((resolve) => native.once("exit", resolve)), 0);
} finally {
  if (native?.exitCode === null) native.kill();
  await browser?.close();
  server.closeAllConnections();
  server.close();
  await rm(root, { recursive: true, force: true });
}
