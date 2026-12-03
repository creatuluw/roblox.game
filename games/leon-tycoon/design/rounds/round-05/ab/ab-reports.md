ROUND-05 BLIND A/B — per-side reports (zai MCP analyze_image, one IDENTICAL rubric prompt per
side; sides randomized before judging; key in KEY_after_judging.txt). Verdicts computed after
both sides were scored.

SUMMARY
| pair | ours | ref | ours sum | ref sum | winner | fidelity (ours vs ref) |
|------|------|-----|----------|---------|--------|------------------------|
| p1 avenue-a × mt_09 | after-street-avenue-a | mt_09_oldgames_9 | 17 | 16 | OURS (narrow) | ~80% |
| p2 business-row × mt_10 | after-street-business-row | mt_10_oldgames_10 | 16 | 16 | TIE | ~70% |
| p3 bakery-corner × mt_11 | after-street-bakery-corner | mt_11_pcgames_97991 | 17 | 15 | OURS | ~90% |
| p4 aerial × mt_12 | after-aerial-45deg | mt_12_nexusmods_full | 15 | 13 | OURS (narrow) | ~75% |

Ours wins 2, ties 1 of 4 — the first round where the remake does not lose every pair. Honest
asterisks: every our-frame carries ~20-25% Roblox Studio chrome (capture defect), and ours
loses the text/signage aspect on 3 of 4 pairs (in-world fascia text is illegible/absent while
the refs carry big readable street-name banners).

--- p1 avenue-a: X=REF(mt_09) 16 vs Y=OURS 17 ---
REF (X): comp 3, read 4, material 2, life 2, text 3, color 2 = 16. "Isometric city-builder
viewport ... Indiana/Illinois/LaSalle Avenues ... ~10 vehicles, zero discernible pedestrians;
garish scarlet street-name ribbons; dated flat lighting."
OURS (Y): comp 3, read 4, material 2, life 3, text 2, color 3 = 17. "Good depth recession
(park lawn → crosswalked road → mid-rise blocks → clock-tower focal point) but upper ~40%
empty sky ... 4 cars + 6-8 pedestrians ... garish magenta/purple road-and-sidewalk strip on
the left edge ... in-world signage weak: brick billboard blank, only road-marking text
('ALLEN…') not confidently legible."
Judge note: ours wins life + color-harmony, loses text. Fidelity ~80% (bones + palette there;
no era signage, toy materials, Studio chrome in frame).

--- p2 business-row: X=REF(mt_10) 16 vs Y=OURS 16 — TIE ---
REF (X): comp 3, read 4, material 2, life 1, text 3, color 3 = 16. "Yellow MARVIN GARDENS
strips transcribable twice ... 2-3 tiny vehicles, no pedestrians; flat pre-baked shading."
OURS (Y): comp 3, read 4, material 3, life 2, text 1, color 3 = 16. "Diagonal main street with
genuine depth recession ... brick chimneys, glazed storefronts ... fascias are BLANK colored
panels (yellow, green, teal) with no legible lettering; garbled white scribble on the pink
pavement ... 3-4 cars + 2-3 tiny NPCs; magenta/fuchsia ownership plots flooding the lower-left."
Judge note: exact tie — ours better material + life, ref better signage. Fidelity ~70%.

--- p3 bakery-corner: X=OURS 17 vs Y=REF(mt_11) 15 ---
OURS (X): comp 3, read 4, material 3, life 2, text 3, color 2 = 17. "Tidy low-poly corner
block of three brick-and-plaster shopfronts ... crisp diegetic UI ... flat lighting, sparse
street life, magenta boundary glow."
REF (Y): comp 3, read 3, material 2, life 2, text 3, color 2 = 15. "Street recedes toward a
mountain backdrop ... red-vs-green collision ... 3 vehicles, 2-3 pedestrians ... HAT ALDI /
BOOK STORE legible."
Judge note: ours ahead on readability + material; in-world fascia words were NOT transcribable
on our side this round (reader read only UI text as our "signage"). Fidelity ~90%.

--- p4 aerial: X=REF(mt_12) 13 vs Y=OURS 15 ---
REF (X): comp 2, read 3, material 2, life 1, text 3, color 2 = 13. "Heavy HUD obstruction,
flat shadowless lighting, sparse life, rainbow property outlines ... quasi-rim quay."
OURS (Y): comp 2.5, read 3.5, material 2, life 0, text 3.5, color 3.5 = 15. "Disciplined
readable grid, crosswalk striping ... ZERO visible life ... featureless flat teal field, city
floats on an untextured void ... magenta plots buzz; plot-teal vs water-teal too close."
Judge note: ours wins on harmony + readability, loses life entirely. Fidelity ~75%. (mt_12 is
itself a Reshade-test capture with heavy HUD — a weak reference; do not over-read this win.)

FIDELITY TREND vs round-03b: p1 70→80%, p2 65→70%, p3 90→90%, p4 60→75%. Aerial is the
fastest-improving composition; none reaches the 90% ACCEPT bar except p3 (~90%).
