// Tests of capture/scripts/deploy.sh: what it refuses and the calls it makes. The
// script runs for real in a temporary Git repository, with a bare repository as its
// `origin`; stand-ins for `npm`, `npx` and `node` come first on the PATH and record how
// they were called, so no test installs packages or reaches the network (d013, Tests).
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  copyFileSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { delimiter, join } from "node:path";
import { fileURLToPath } from "node:url";
import { afterEach, beforeEach, describe, expect, test } from "vitest";

const SCRIPT = fileURLToPath(new URL("../../../scripts/deploy.sh", import.meta.url));

const CREDENTIALS = {
  CLOUDFLARE_API_TOKEN: "secret-api-token",
  CAPTURE_SMOKE_R2_ACCESS_KEY_ID: "secret-access-key-id",
  CAPTURE_SMOKE_R2_SECRET_ACCESS_KEY: "secret-access-key",
};

/** Every variable the script requires; the account's ID is not a secret. */
const VARIABLES = { ...CREDENTIALS, CLOUDFLARE_ACCOUNT_ID: "test-account-id" };

// Appends one line per call to the file `STAND_IN_CALLS` names. `npm` exits with
// `NPM_EXIT`; `npx` answers each `deployments status` with the next entry of the file
// `STATUS_QUEUE` names: its output and its exit status.
const STAND_IN = `
const { appendFileSync, readFileSync, writeFileSync } = require("node:fs");
const [tool, ...argv] = process.argv.slice(2);
appendFileSync(process.env.STAND_IN_CALLS, JSON.stringify({ tool, argv, cwd: process.cwd() }) + "\\n");
if (tool === "npm") process.exitCode = Number(process.env.NPM_EXIT ?? 0);
if (tool === "npx" && argv.includes("status")) {
  const [answer, ...rest] = JSON.parse(readFileSync(process.env.STATUS_QUEUE, "utf8"));
  if (!answer) throw new Error("no answer queued for deployments status");
  writeFileSync(process.env.STATUS_QUEUE, JSON.stringify(rest));
  process.stdout.write(answer.stdout);
  process.exitCode = answer.exit;
}
`;

/**
 * The answer of `deployments status --json` for a deployment of these versions.
 * @param {...[string, number]} versions Each version's ID and percentage of traffic
 */
const activeDeployment = (...versions) => ({
  stdout: JSON.stringify({ versions: versions.map(([version_id, percentage]) => ({ version_id, percentage })) }),
  exit: 0,
});

/** A clean repository whose HEAD is the main of its `origin`, with the stand-ins. */
function createRepo() {
  const dir = realpathSync(mkdtempSync(join(tmpdir(), "capture-deploy-")));
  const root = join(dir, "work");
  const origin = join(dir, "origin.git");
  const bin = join(dir, "bin");
  const callsFile = join(dir, "calls.jsonl");
  const statusQueue = join(dir, "status-queue.json");
  // Built from nothing, so no real credential of the caller reaches the script; the
  // developer's own Git configuration (signing, hooks) must not reach it either.
  const env = {
    PATH: `${bin}${delimiter}${process.env.PATH}`,
    HOME: join(dir, "home"),
    GIT_CONFIG_GLOBAL: "/dev/null",
    GIT_CONFIG_NOSYSTEM: "1",
    GIT_AUTHOR_NAME: "Test",
    GIT_AUTHOR_EMAIL: "test@example.com",
    GIT_COMMITTER_NAME: "Test",
    GIT_COMMITTER_EMAIL: "test@example.com",
    STAND_IN_CALLS: callsFile,
    STATUS_QUEUE: statusQueue,
    ...VARIABLES,
  };

  const git = (args, cwd = root) => {
    const result = spawnSync("git", args, { cwd, env, encoding: "utf8" });
    if (result.status !== 0) throw new Error(`git ${args.join(" ")}: ${result.stderr}`);
    return result.stdout.trim();
  };
  const commit = (name, cwd = root) => {
    writeFileSync(join(cwd, name), name);
    git(["add", name], cwd);
    git(["commit", "--message", name], cwd);
  };
  const queueStatus = (...answers) => writeFileSync(statusQueue, JSON.stringify(answers));

  mkdirSync(bin);
  const standIn = join(dir, "stand-in.cjs");
  writeFileSync(standIn, STAND_IN);
  for (const tool of ["npm", "npx", "node"]) {
    // A shell wrapper, since a shebang cannot hold a Node path with spaces.
    writeFileSync(join(bin, tool), `#!/bin/sh\nexec '${process.execPath}' '${standIn}' ${tool} "$@"\n`);
    chmodSync(join(bin, tool), 0o755);
  }
  queueStatus(activeDeployment(["previous-version", 100]));

  mkdirSync(origin);
  git(["init", "--bare", "--initial-branch=main"], origin);
  mkdirSync(root);
  git(["init", "--initial-branch=main"]);
  git(["remote", "add", "origin", origin]);
  mkdirSync(join(root, "capture", "scripts"), { recursive: true });
  copyFileSync(SCRIPT, join(root, "capture", "scripts", "deploy.sh"));
  writeFileSync(join(root, "capture", "wrangler.jsonc"), "{}");
  writeFileSync(join(root, ".gitignore"), ".env\n");
  git(["add", "."]);
  git(["commit", "--message", "initial"]);
  git(["push", "--set-upstream", "origin", "main"]);

  return {
    dir,
    root,
    origin,
    bin,
    git,
    commit,
    queueStatus,
    /**
     * Runs the script with `/bin/bash`, which on macOS is bash 3.2.
     * @param {Record<string, string | undefined>} [extraEnv] `undefined` unsets a variable
     * @param {string} [cwd]
     */
    deploy: (extraEnv = {}, cwd = root) =>
      spawnSync("/bin/bash", [join(root, "capture", "scripts", "deploy.sh")], {
        cwd,
        env: { ...env, ...extraEnv },
        encoding: "utf8",
        input: "",
      }),
    /** @returns {{ tool: string, argv: string[], cwd: string }[]} */
    calls: () =>
      existsSync(callsFile) ? readFileSync(callsFile, "utf8").trim().split("\n").map((line) => JSON.parse(line)) : [],
  };
}

let repo;

beforeEach(() => {
  repo = createRepo();
});

afterEach(() => {
  rmSync(repo.dir, { recursive: true, force: true });
});

// Each of these makes the script refuse; those that need it return the environment to add.

function editTrackedFile() {
  writeFileSync(join(repo.root, "capture", "wrangler.jsonc"), "edited");
}

function addUntrackedFile() {
  writeFileSync(join(repo.root, "capture", "notes.txt"), "untracked");
}

function advanceOrigin() {
  const other = join(repo.dir, "other");
  repo.git(["clone", repo.origin, other], repo.dir);
  repo.commit("upstream.txt", other);
  repo.git(["push", "origin", "main"], other);
}

/** Leaves a FETCH_HEAD equal to HEAD behind, then makes `origin` unreachable. */
function loseOrigin() {
  repo.git(["fetch", "origin", "main"]);
  repo.git(["remote", "set-url", "origin", join(repo.dir, "missing.git")]);
}

/** A PATH with the stand-ins and the other tools the script uses, but no `jq`. */
function hideJq() {
  const tools = join(repo.dir, "tools");
  mkdirSync(tools);
  for (const tool of ["git", "dirname", "grep"]) {
    const found = process.env.PATH.split(delimiter)
      .map((folder) => join(folder, tool))
      .find((path) => existsSync(path));
    symlinkSync(found, join(tools, tool));
  }
  return { PATH: `${repo.bin}${delimiter}${tools}` };
}

function failStatus() {
  repo.queueStatus({ ...activeDeployment(["previous-version", 100]), exit: 1 });
}

function splitTraffic() {
  repo.queueStatus(activeDeployment(["version-a", 90], ["version-b", 10]));
}

/** The script refused for `reason`, and deployed nothing. */
function expectRefusal(result, reason) {
  expect(result.status, result.stderr).toBe(1);
  expect(result.stderr).toContain(`error: refusing to deploy: ${reason}`);
  expect(repo.calls().filter((call) => call.argv.includes("deploy"))).toEqual([]);
}

describe("the working tree", () => {
  // Verifies d013 R2
  test("an uncommitted change is refused, listing its file", () => {
    editTrackedFile();

    const result = repo.deploy();

    expectRefusal(result, "the working tree has uncommitted changes:");
    expect(result.stderr).toContain("capture/wrangler.jsonc");
    expect(repo.calls()).toEqual([]);
  });

  // Verifies d013 R2
  test("an untracked file is refused, listing it", () => {
    addUntrackedFile();

    const result = repo.deploy();

    expectRefusal(result, "the working tree has untracked files:");
    expect(result.stderr).toContain("capture/notes.txt");
    expect(repo.calls()).toEqual([]);
  });
});

describe("the commit", () => {
  // Verifies d013 R3
  test("a HEAD behind the main of origin is refused", () => {
    advanceOrigin();

    const result = repo.deploy();

    expectRefusal(result, "HEAD (");
    expect(result.stderr).toContain("is not origin/main");
    expect(repo.calls()).toEqual([]);
  });

  // Verifies d013 R3
  test("a HEAD behind origin is refused when the clone's fetch leaves the origin/main ref stale", () => {
    repo.git(["config", "remote.origin.fetch", "+refs/heads/other:refs/remotes/origin/other"]);
    advanceOrigin();

    const result = repo.deploy();

    expectRefusal(result, "HEAD (");
    expect(repo.calls()).toEqual([]);
  });
});

describe("the configuration", () => {
  const cases = Object.keys(VARIABLES).flatMap((name) => [
    [name, "missing", undefined],
    [name, "empty", ""],
  ]);

  // Verifies d013 R4
  test.each(cases)("%s %s is refused by its name", (name, _state, value) => {
    const result = repo.deploy({ [name]: value });

    expectRefusal(result, `${name} is not set or is empty.`);
    expect(repo.calls()).toEqual([]);
  });

  test("the variables are read from .env when it exists", () => {
    const lines = Object.entries(VARIABLES).map(([name, value]) => `${name}=${value}\n`);
    writeFileSync(join(repo.root, ".env"), lines.join(""));
    const unset = Object.fromEntries(Object.keys(VARIABLES).map((name) => [name, undefined]));

    const result = repo.deploy(unset);

    expect(result.status, result.stderr).toBe(0);
  });
});

describe("the locked dependencies", () => {
  // Verifies d013 R5
  test("once guards 1 to 4 pass, they are installed before wrangler reads the deployment from capture/", () => {
    const result = repo.deploy({}, repo.dir);

    expect(result.status, result.stderr).toBe(0);
    expect(repo.calls().slice(0, 2)).toEqual([
      { tool: "npm", argv: ["ci", "--prefix", "capture"], cwd: repo.root },
      { tool: "npx", argv: ["--no", "wrangler", "deployments", "status", "--json"], cwd: join(repo.root, "capture") },
    ]);
  });

  // Verifies d013 R5
  test("a failed installation is refused before wrangler is called", () => {
    const result = repo.deploy({ NPM_EXIT: "3" });

    expectRefusal(result, "npm ci failed.");
    expect(repo.calls().map((call) => call.tool)).toEqual(["npm"]);
  });
});

describe("the active deployment", () => {
  // Verifies d013 R21
  test("traffic split between two versions is refused, naming each with its percentage", () => {
    splitTraffic();

    const result = repo.deploy();

    expectRefusal(result, "capture's active deployment is not a single version at 100%:");
    expect(result.stderr).toContain("version-a at 90%");
    expect(result.stderr).toContain("version-b at 10%");
  });
});

describe("a guard that cannot be evaluated", () => {
  // Verifies d013 R23
  test("an unreachable origin is refused", () => {
    loseOrigin();

    const result = repo.deploy();

    expectRefusal(result, "could not fetch main from origin.");
    expect(repo.calls()).toEqual([]);
  });

  // Verifies d013 R23
  test("a missing jq is refused", () => {
    const result = repo.deploy(hideJq());

    expectRefusal(result, "jq is not installed.");
    expect(repo.calls()).toEqual([]);
  });

  // Verifies d013 R23
  test.each([
    ["exits with an error", { ...activeDeployment(["previous-version", 100]), exit: 1 }],
    ["prints nothing", { stdout: "", exit: 0 }],
    ["prints no JSON", { stdout: "not json", exit: 0 }],
    ["returns no version", activeDeployment()],
    ["returns a version with no percentage", { stdout: '{"versions":[{"version_id":"version-a"}]}', exit: 0 }],
  ])("a deployments status that %s is refused", (_case, answer) => {
    repo.queueStatus(answer);

    const result = repo.deploy();

    expectRefusal(result, "could not read capture's active deployment.");
  });
});

describe("the output of a refusal", () => {
  // Verifies d013 R20
  test.each([
    ["an uncommitted change", editTrackedFile],
    ["an untracked file", addUntrackedFile],
    ["a HEAD behind origin", advanceOrigin],
    ["an unreachable origin", loseOrigin],
    ["a missing jq", hideJq],
    ["a missing variable", () => ({ CLOUDFLARE_ACCOUNT_ID: undefined })],
    ["a failed installation", () => ({ NPM_EXIT: "1" })],
    ["a failed deployments status", failStatus],
    ["split traffic", splitTraffic],
  ])("holds no credential value after %s", (_case, arrange) => {
    const result = repo.deploy(arrange());

    expect(result.status, result.stderr).toBe(1);
    for (const value of Object.values(CREDENTIALS)) {
      expect(result.stdout + result.stderr).not.toContain(value);
    }
  });
});
