# 04 — Quality, CI & Deploy

How the two production repos get code from a git push into a running place, and the dev loop
that keeps iteration fast. Sources: `desert-bus-2077` (CI/CD) and `Super-Nostalgia-Zone`
(multi-build publishing, dev tooling).

---

## 1. CI = install pinned tools → build/deploy the place

**Evidence** — `desert-bus-2077/.github/workflows/ci.yml`:

```yaml
- uses: actions/checkout@v1
  with:
    submodules: true
- uses: Roblox/setup-foreman@v1
  with:
    version: "^1.0.0"
- name: Deploy
  run: rojo upload --cookie "$ROBLOSECURITY" --asset_id 4756703682
  env:
    ROBLOSECURITY: ${{ secrets.ROBLOSECURITY }}
```

Push to master = the live place updates. The auth cookie is a GitHub **secret**, never a
file in the repo.

**Why it matters**: this is the whole professional story in six lines — code-reviewed,
git-tracked changes become the game, and the credential lives in the CI vault, not on a
dev's machine. Modern equivalents: Open Cloud APIs (publish via API key), and our
`docs/reference/procedures.md` P1 ships `.github/workflows/ci.yml` + `publish.yml` for
exactly this pipeline.

---

## 2. Scripted, confirmed publishing — multiple builds from one repo

**Evidence** — `Super-Nostalgia-Zone` has **three** Rojo project files in one repo:

| Project file | Produces | Consumed by |
| --- | --- | --- |
| `default.project.json` | the dev place (live-sync target) | Studio session |
| `core.project.json` | `core.lua` → uploaded **MainModule asset** (`rojo upload --asset_id 1011800466`) | `require(1011800466)` at runtime |
| `shared.project.json` | `shared.lua` → uploaded asset (`--asset_id 1027421176`) | required by core at boot |

And `UploadGame.ps1` gates the upload behind a confirmation prompt, then pulls the auth
cookie and pushes both module assets:

```powershell
$confirmation = Read-Host "Are you sure you want to update Super Nostalgia Zone? (y/n)"
...
rojo upload --asset_id 1011800466 --cookie $cookie core.project.json
rojo upload --asset_id 1027421176 --cookie $cookie shared.project.json
```

Wired into the editor via `.vscode/tasks.json` ("Upload Game" as the default build task).

**Why it matters**: one repo, multiple build targets — the place for local dev, module
assets for production. The confirmation prompt is the human gate that stops accidental
live publishes. (Modern practice: prefer CI deploy over personal-machine scripts, keep the
multi-target idea, and use Open Cloud keys instead of registry cookies.)

---

## 3. The inner dev loop: build-watch + open + serve

**Evidence** — `desert-bus-2077/script/build-and-open.sh`:

```sh
rojo build --watch -o Place.rbxlx &
sleep 1s
start Place.rbxlx
rojo serve
```

Three lines that *are* the modern Roblox workflow: continuously build the place file, open
it in Studio, and run the sync server so editor changes and file changes flow both ways.

**Why it matters**: sub-second edit→test cycles without manual place management. Every
"how do teams iterate so fast" answer reduces to this loop plus `$ignoreUnknownInstances`
(doc 01) making it non-destructive.

---

## 4. Fast test configuration built into constants

**Evidence** — `src/packages/Dbs/GameConstants.lua`:

```lua
TripDistance = RunService:IsStudio() and 3 or 8 * 60 * 60,
```

(Also covered in doc 02 §3.) Listed again here because it is a *quality* practice: the test
suite is "play the whole loop in Studio in seconds."

**Why it matters**: games with hour-long loops need an in-code fast path for Studio, or
nobody tests the end state. One ternary per tunable is all it takes.

---

## 5. Debug affordances shipped behind flags

**Evidence** — `Super-Nostalgia-Zone/Server/Scripts/Bevels.server.lua`:

```lua
local debugMode = getFlag("DevTestMode")   -- BoolValue in ServerStorage
if debugMode then
	debugBox = Instance.new("BoxHandleAdornment")
	debugBox.AlwaysOnTop = true
	...
end
```

Plus a Studio-only export path (writes solved meshes to an `ExportBin` folder in
ServerStorage) so generated content can be inspected offline.

**Why it matters**: production bugs in generative/visual systems are undebuggable without
visualization. Ship the debug view *in* the game, toggled by a flag — the code stays honest
and the next incident gets diagnosed in minutes.

---

## 6. Version-control hygiene

**Evidence**:

- `Super-Nostalgia-Zone/.gitignore` → only generated output (`sourcemap.json`).
- `desert-bus-2077/.gitmodules` → third-party libs (Roact, t) pinned by commit as submodules;
  CI checks out with `submodules: true` so builds are reproducible.

**Why it matters**: the repo contains exactly the sources, nothing generated; third-party
code is pinned, not floating. (Modern equivalent: Wally + committed `wally.lock` — same
guarantees, better ergonomics; see `docs/reference/procedures.md` P1: *"commit the lock,
ignore Packages/".*)

---

## 7. License and reuse terms, stated up front

**Evidence** — both repos ship LICENSE files with explicit terms. SNZ's README adds a
personal-use-with-attribution clause and requires derivatives to stay open-source ("keep
the changes in a public fork"). desert-bus is MIT.

**Why it matters**: "professional" means the next team knows what they may legally reuse.
When you extract code from open-source games (as these docs do), record the license in your
project docs — that's what this folder's source map in README.md is doing.
