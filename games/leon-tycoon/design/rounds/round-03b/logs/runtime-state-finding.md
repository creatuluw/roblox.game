== ROUND-03B RUNTIME-STATE FINDING (process note — no game bug found) ==

The Studio MCP execute_luau tool runs its script in an ISOLATED VM with its own module require
cache. Calling QA module functions directly (require(...Server.systems.QACommands).invoke)
mutates a COPY of the game state: the real server's systems (LightingSystem cycle, CityLife,
SettlementSystem, the real DataSystem profile) never see those calls.

Symptoms observed before the cause was found (all sandbox artifacts, NOT game bugs):
- "profile not loaded" from every QA command => my VM's DataSystem had no session (the real
  server's profile loaded fine at join, proven by the real digest print + a working State.dump
  through the remote).
- Lighting.ClockTime ignoring Clock.set => my VM's QACommands.state.timeOffset was set but the
  real LightingSystem cycle reads the real state (real Clock.set works, verified below).

CRITIC PROTOCOL FIX (used from here on): every QA command goes through the REAL remote:
  datamodel_type "Client": ReplicatedStorage.Remotes.QACommand:InvokeServer(cmd, args)
This crosses the real client-server boundary and drives the real server state. Server-side
execute_luau is only used to READ shared instances (Lighting properties, workspace) and to print.

CORRECTION: earlier draft of this file alleged a DataSystem profile-session bug. That allegation
was wrong — it was the sandbox isolation. Retracted.
