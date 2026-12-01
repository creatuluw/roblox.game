# 01 — Project Structure & Toolchain

Practices for laying out a Roblox game repo so it builds, syncs, and survives a team.
Primary sources: `desert-bus-2077` (official Rojo demo) and `Super-Nostalgia-Zone` (shipped game).

---

## 1. Pin the toolchain in a committed manifest

**Evidence** — `desert-bus-2077/foreman.toml`:

```toml
[tools]
rojo = { source = "rojo-rbx/rojo", version = "7.0.0-alpha.4" }
tarmac = { source = "Roblox/tarmac", version = "0.4.0" }
```

CI installs tools from this file (`Roblox/setup-foreman@v1`), so every machine and the build
server use identical versions. Super-Nostalgia-Zone has no pin, and its README warns you must
already know Rojo to run it — that friction is what pinning removes.

**Modern equivalent in this project**: `rokit.toml` (Rokit) — same idea, current tool; see
`docs/reference/procedures.md` P1, which pins Rojo, Wally, Selene, StyLua, and luau-lsp.

**Why it matters**: "works on my machine" breaks are the #1 time sink in Roblox teams. Studio
updates constantly; pinned CLI tools are the stable half of the pipeline.

---

## 2. Map the repo to the DataModel with one project file

**Evidence** — `desert-bus-2077/default.project.json`:

```json
{
  "tree": {
    "$className": "DataModel",
    "ReplicatedStorage": {
      "Models":   { "$path": "models" },
      "Packages": { "$path": "src/packages" }
    },
    "ServerScriptService": { "Server": { "$path": "src/server" } },
    "StarterPlayer": {
      "StarterPlayerScripts": { "Client": { "$path": "src/client" } }
    }
  }
}
```

Three standard source roots, each mapped to its canonical container:

| Repo path | DataModel home | Contents |
| --- | --- | --- |
| `src/shared` / `src/packages` | `ReplicatedStorage` | Modules both sides require |
| `src/server` | `ServerScriptService` | Server-only logic |
| `src/client` | `StarterPlayerScripts` | Player session code |

Super-Nostalgia-Zone uses the same mapping plus two extras worth stealing:

- `ReplicatedFirst` gets the join/loading script (runs before anything else renders).
- `Player` folder → `StarterCharacterScripts` (per-character scripts), separate from
  `Client` → `StarterPlayerScripts` (per-player session scripts). Knowing which layer a script
  belongs in is a real skill; this layout makes it explicit.

**Why it matters**: the file tree becomes the single source of truth for where code lives.
Nobody asks "which script is this?" — the path answers.

---

## 3. Pin engine properties in the project file, never hand-edit Studio settings

**Evidence** — `desert-bus-2077/default.project.json`:

```json
"Workspace":   { "$properties": { "FilteringEnabled": true } },
"SoundService": { "$properties": { "RespectFilteringEnabled": true } },
"Lighting":    { "$properties": { "GlobalShadows": true, "Technology": "ShadowMap" } }
```

`Super-Nostalgia-Zone/default.project.json` does the same for gameplay-critical player
settings:

```json
"Players": { "$properties": { "CharacterAutoLoads": false } },
"StarterPlayer": { "$properties": {
  "DevComputerMovementMode": "KeyboardMouse",
  "GameSettingsAvatar": "R6",
  "LoadCharacterAppearance": false
} }
```

**Why it matters**: anything hand-toggled in Studio is invisible to git and dies with the
place file. Properties that affect security or gameplay (FilteringEnabled! CharacterAutoLoads!)
must be reviewable in diffs. SNZ even hard-enforces this at runtime (see doc 04, game-locking).

---

## 4. Protect synced folders from Studio-managed content with `$ignoreUnknownInstances`

**Evidence** — `Super-Nostalgia-Zone/default.project.json`:

```json
"ReplicatedStorage": { "$ignoreUnknownInstances": true, "$path": "Shared" },
"ServerScriptService": { "$ignoreUnknownInstances": true, "$path": "Server/Scripts" }
```

**Why it matters**: without this flag, a Rojo sync can delete instances created at runtime or
by teammates working in Studio. Set it on every container that holds both synced code and
live content — it's the difference between live-sync being safe and being destructive.

---

## 5. Folder-as-script: entry points named by convention

**Evidence** — both repos use Rojo's script-suffix conventions everywhere:

- `desert-bus-2077/src/client/init.client.lua` — folder acts as one client Script
- `desert-bus-2077/src/server/init.server.lua` — folder acts as one server Script
- `Super-Nostalgia-Zone/Server/Scripts/Bevels.server.lua` — plain feature script
- `Super-Nostalgia-Zone/Client/Camera/init.client.lua` — folder feature (Camera) with submodules
  (`Main.lua`, `Popper.lua`, `Opacity.lua`)

Pattern: a *feature* is a folder; the folder's `init.server.lua`/`init.client.lua` is its
entry point; sibling plain `.lua` files are private modules of that feature.

**Why it matters**: reviewers and agents can navigate by convention. `Bevels.server.lua` next
to `CaptureTheFlag.server.lua` reads like a feature index of the whole game (it is: see
`Server/Scripts/` — Badges, Characters, Explosions, ForceFields, Leaderboard, Time, …).

---

## 6. Keep models as versioned text next to code

**Evidence**:

- `desert-bus-2077/models/` — `Bus.rbxmx`, `Lobby.rbxmx`, `RoadSegment.rbxmx` (XML), mapped to
  `ReplicatedStorage.Models`, cloned into `Workspace` at runtime by the server.
- `Super-Nostalgia-Zone/Client/Sky/Star.rbxmx`, `Tools/GravityHammer/Handle.model.json` —
  asset fragments live *beside the code that uses them*.
- `.model.json` single-instance declarations, e.g. SNZ's
  `Server/Resources/InputGateway/Gateway.model.json`:

```json
{"ClassName": "RemoteEvent"}
```

**Why it matters**: binary `.rbxl` place files are unreviewable blobs. `.rbxmx`/.model.json
fragments are text — they diff, merge, and get reviewed like code, and small ones (like
declaring a RemoteEvent) replace "draw it in Studio and hope" with a committed file.

---

## 7. Never commit build artifacts

**Evidence** — `Super-Nostalgia-Zone/.gitignore` ignores `sourcemap.json` (generated by
Rojo); `desert-bus-2077/.gitignore` exists for the same purpose. Generated places
(`Place.rbxlx`) and sourcemaps are build outputs, not sources.

**Why it matters**: committed build artifacts create merge conflicts and stale-state bugs.
The place file is an *output* of `rojo build`, so it must not be an input to anyone's work.

---

## Summary layout (what a professional skeleton looks like)

```
repo/
├── rokit.toml                 # pinned tools (Foreman/rokit.toml pattern)
├── default.project.json       # repo→DataModel mapping + pinned properties
├── .gitignore                 # build outputs only
├── src/
│   ├── shared/                # → ReplicatedStorage
│   ├── server/                # → ServerScriptService
│   └── client/                # → StarterPlayerScripts
├── models/                    # → ReplicatedStorage.Models (rbxmx)
└── script/                    # build/deploy helpers
```
