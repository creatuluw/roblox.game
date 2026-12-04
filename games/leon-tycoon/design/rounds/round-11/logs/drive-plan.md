# round-11 critic drive plan

- Playtest: pre-running fresh boot on studio c863953b (placeId 130801253090344), verified by THIS session
  through get_console_output before any judging (boot lines + pose-beat PASS lines + canary).
- Every QA command driven from the CLIENT datamodel via
  `game:GetService("ReplicatedStorage").Remotes.QACommand:InvokeServer(name, args)` (server-side
  execute_luau require = sandbox COPY trap, never used).
- Capture hygiene: window keeper (ShowWindow/SetForegroundWindow, then MoveWindow toward 1690x1080;
  landed 1399x864 client - docked panels; Camera.session re-anchored, live-as-canonical since round-10)
  -> scrim baseline probe (all four Visible=false) -> back-fire between phases -> pose hold -> capture -> md5.
- Street poses are LifePlan geometry held by an epoch-attribute RenderStepped Scriptable hold
  (avenue-a eye 352,14,140 -> 300,6,208 | business-row 66,11,130 -> 220,6,220 |
   bakery-corner 60,11,60 -> 76,6,76 | old-town 30,11,136 -> 200,6,136); Camera.spec used only for
  aerial/plaza/street (its own 30s CameraRig hold); custom holds and CameraRig holds never mixed in
  the same window (40s auto-release between phases).
- Night phase: Clock.set {hour=22}; day phase: Clock.set {hour=12}; lighting tween given ~10s to settle
  before judging (one mid-transition frame caught and discarded).
- FTUE completed through the real remotes before any evidence shot (starter card contamination):
  FtueRequest("place","Bakery") [capitalized!] -> walk lever (character_navigation, 119 studs measured)
  -> StaffRequest("B23:S77","hire",2) -> FtueRequest("step","done"). One contaminated frame kept at
  logs/contaminated-avenue-ftue-card.jpg.
- Blind A/B: pairs copied to ab/ as X/Y by a seeded random shuffle, key sealed in ab/.key_secret before
  any image was read; rubric identical per side (composition / facade / street-paint / life / palette,
  12 pts each, 60 total); reveal only after all four verdicts were written down.
- Motion judged by POSITION sampling over 4.5s (actors are anchored, server CFrame-driven; velocity is
  always 0) and by limb-angle sampling (RightArm/LeftArm/LeftLeg relative to Torso, ToOrientation rx).
