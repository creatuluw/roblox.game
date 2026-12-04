{
  "id": "34ebdfe0",
  "title": "Round-12 #4: district harmony + plaza wall legibility",
  "tags": [
    "leon-tycoon",
    "round-12",
    "A4",
    "A7"
  ],
  "status": "completed",
  "created_at": "2026-12-04T02:22:08.675Z"
}

DONE — gate green (732 passed / 0 failed / 30 files).

A4 (harmony): CityLogic.ownerWorldTint pull 0.30→0.45, world ceiling 0.55→0.50; CitySystem.paintOutline now writes the world tint on OWNED plates (map cell still raw via ownerMapTint). Measured: 0.370..0.500 raw, 0.328..0.439 composite, min pair L1 51 / composite 39.

A7 (walls): CityLogic.PLAZA_WALL + wallRowBudget + wallRowMetrics + wallPlaqueCap + describePlazaWall + lineEm/columnCap/plaqueInkFractions. Row cap is min(band, rank, name, value) — the width bound is what never moved before. Wall 16→24 studs, 4 rows, columns 0.10/0.53/0.35 → 1.03-stud cap (old 16-stud wall = 0.69). Plaque 18×1.9 studs, "BOARDS ON THE MAP", 1.13-stud cap, mounted proud at the wall base.

Tests: 3 added (round-12 world tint, wall rows on both bounds, plaque), 1 updated (harmony constants/ranges), 1 updated (map/legend comment).
