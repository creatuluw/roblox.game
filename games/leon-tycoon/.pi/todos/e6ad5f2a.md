{
  "id": "e6ad5f2a",
  "title": "Round-10 Aerial composition: void separation, altitude landmarks, pose tighten",
  "tags": [
    "leon-tycoon",
    "round-10",
    "aerial"
  ],
  "status": "completed",
  "created_at": "2026-12-03T19:45:38.954Z"
}

DONE — gate GREEN, 668 specs / 26 files.

1. Void separation: 4-band harbour water ring (120 studs wide, gap 24, top y 0.95, deep blue-green 26/62/66, Glass) around the island + 5 static cloud shadows (260-480 studs, 62% transparent, y 1.35, centres 120+ studs clear of the city, all in frame at both poses). New tags HarbourWater / CloudShadow.
2. Altitude scale: ridge heights 60-120 -> 80-140 (90+ px tall on the capture vs 33 px); 5 skyline towers 120-150 studs OUTSIDE the city (bases px 242..1412, crowns py 29..125); 3 jib cranes on the pier heads; the canal now opens into the 120-stud harbour mouth (3.75x widening).
3. Pose: AERIAL_EYE (520,300,430) -> (336,0,208); viewport constants moved to the 1690x1080 capture contract. Fill: city core 34.2% (was 15.5%), island 54.5%, plate incl. harbour water 73.1% (was 52.3%), 420-stud probe plate 67.8%.
4. Specs: aerialGroundFill / aerialGroundFillAt / aerialViewAt added; new tests for frustum fill at 300 and 420 studs, the surround (water hue family, ring closure, shadows, skyline, cranes in pixels), ridge re-derived for the new pose.
