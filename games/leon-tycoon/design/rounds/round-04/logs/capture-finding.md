== ROUND-04 CAPTURE FINDING (blocks the visual half of the protocol) ==

1. screen_capture { camera_position, look_at_position } was IGNORED: captures at the aerial
   pose (636,420,508 -> 336,0,208) and street poses (352,14,140 -> 300,8,208) came out
   BYTE-IDENTICAL (md5 271f21... and 1598df...). The recipe that worked in round-01..03
   (logs/camera-pose-log.txt) silently no-ops in this playtest.
2. Manual override also ignored: workspace.CurrentCamera set to Scriptable with an explicit
   aerial CFrame, verified HELD for 1.5s in the Client datamodel (pos=636,420,508) — the very
   next capture was still hash-identical to the previous one.
3. Unbinding CameraRig's RenderStep ("LeonTycoonCameraRig") did not change the result.
4. The viewport DOES render live content: Clock.set 22 changed the captured image, and
   character_navigation to (76,3,60) changed the image (shots/street-bakery-corner-...).
   So the capture is live but pinned to the default character-follow camera; only camera
   MOVEMENT is broken.
5. Boot log also shows: "[Roblox][Assistant plugin version changed ... Please restart Roblox
   Studio to fix." — a stale Assistant plugin build is the prime suspect for the capture
   regression.

Consequence: every pose-capture claim (aerial composition, signage at 25 studs, facade bands,
roof hues, plaza, night clustering, UI framing) is UNVERIFIED this round. The five files in
shots/ are honest but degraded: three are the default viewport at three times of day, one is a
real street view reached by character navigation, one is the blocked aerial attempt.
