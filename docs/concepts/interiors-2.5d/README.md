# RBSB-Tower — 2.5D interactive interior visual references
**Prepared for Shano and Claude by James (QA/design), 2 January 2027. Concept only.**

These four original AI-generated illustrations are visual direction, not game-ready sprites or pixel-exact construction drawings. Their near-front-facing architectural views are intentionally similar, but framing, perspective and apparent room heights vary slightly. Use the existing grid, floor height, atlas tiers and a fixed orthographic projection to normalize all production art. Do not copy the illustrative people into game textures; the executive is an anonymous placeholder, not Shano's likeness. Preserve the actual private founder assets and approvals.

| Room | Design direction | Interaction reference |
|---|---|---|
| [Executive manager's office](executive-office.png) | Refined walnut, charcoal executive furniture, skyline, warm shelf/task lighting, visitor seating, clear floor | Approach desk, turn, sit, align knees under desk and hands at keyboard, work/typing/mouse, seated idle, rise and leave; visitor seating/meeting |
| [Residential apartment](apartment.png) | Neutral natural fabrics, oak, sleeping alcove, lounge, dining and kitchenette | Sit/read/rest, stand, prepare food at counter; walk to bed, sit/lie down, sleep, get up; dining seating. |
| [Contemporary workplace office](workplace.png) | Warm neutrals, acoustic finishes, ergonomic workstations, breakout/collaboration furniture and greenery | Approach/turn/sit at assigned desk; type/use mouse, pause/idle; meeting seating, get up, depart; retain breaks/work task coherence |
| [Stylish café](cafe.png) | Fluted wood and stone counter, espresso equipment, pendant lights, dining and clear queue | Queue, approach counter, receive drink/food, carry to a table, sit, eat/drink, stand and leave. Barista prep/handoff is optional if supported by current simulation; any new role/task requires a separate proposal. |

## Asset and camera contract
- Same fixed orthographic front-facing view throughout, horizontal slabs, vertical walls, consistent shallow visible floor-depth band, no per-room perspective zoom or scale by depth row. Use existing person scale and room footprint, not image pixel dimensions; adapt layouts to room variants and entrances/shaft openings.
- Two depth rows (back and front) with continuous clear circulation and reachable approach points. Furniture should have consistent heights, side faces, material palette, readable shape and contrast at normal gameplay zoom. Suggested palette: oak/walnut, greige/charcoal, warm white, muted green; each room type has a distinct identity.
- Build art as separable assets, not flattened room photos. Back wall/sky/window glazing and rear fixed furniture; rear-row characters; intervening furniture fronts/occlusion masks; front-row characters and relevant front masks; transparent room dimming and structure/UI per the audited Stage 1 contract. Within each row use a stable depth order and avoid blanket occlusion. Window glass must never cover indoor people.
- Separate animated people, movable props (cup, plate, book, keyboard/mouse), chair/desk/bed/counter fronts, shadows, lighting and window views. No generated characters, daylight skyline, opaque shadows or lights baked into permanent incompatible composites. Day/dusk/night lighting should be layered, consistent and correctly dim people.
- Illustrative adults are all generic. Founder keeps his private unique likeness and separate motion-asset approval.

## Contact geometry and animation
For every usable furniture item, record physical/projected coordinates and facing, approach point(s), seat/hip and backrest, foot line, knee clearance, hand reach/grip, interaction target, and occlusion mask as relevant. Beds need mattress surface, head end, lying axis, approach and blanket layer. Counters need service/customer sides and handoff points. Derive all from the existing layout and future pose bake; use a consistent scale and test contacts to the agreed tolerance.

Illustrate transition chains at true 1×: approach → orient → sit/use/lie → task-specific idle/loop → stand/get up → depart. Preserve believable foot contact, joint alignment, hand/prop attachment, no floating/clipping, and continuity of poses. Where a current simulation task does not support a depicted activity, treat it as a design idea rather than changing behaviour now. No decorative motion should fabricate a task not represented by the simulation.

## Gates and validation
- Stage 1: existing audited layer contract remains the basis, no new design implementation approved here.
- Stage 2: furniture anchors and representative contact overlays; include desk/chair, bed, couch, dining and café counters.
- Stage 3: two-row layer/occlusion and lighting prototype first; compare two-floor private previews, day/dusk/night, 100/200/300% zoom, 1280×720 and 2560×1600; no simulation changes.
- Stage 4: specifically include working/typing, dining/eating/drinking, seated transitions, sleeping/getting up. Founder separately reviewed in private at his desk. True-speed in-game clips; no Classic fallback for newly accepted MakeHuman motions except declared cases. Confirm task identity, pause/reload continuity and short-wait safeguards.
- Stage 5: appearance variety and memory/frame-time benchmarks (600/1000 people) on owner hardware before release.
- Preserve save compatibility and deterministic simulation, accepted animations, performance targets and existing privacy rules. New activities or scheduling mechanics require an explicit scope proposal.
- Reference art only, not approval of Stages 2–5, TI3 visual acceptance, private beta, merge or release. Each stage remains subject to QA and Shano's explicit approval.

These original concept images are shared for RBSB-Tower development reference at Shano's request. No screenshots, private founder likeness, sprites, motion files, or other private assets are included. 

## Concept gallery

### Executive manager’s office

![Executive manager’s office](executive-office.png)

### Residential apartment

![Apartment](apartment.png)

### Contemporary workplace

![Workplace](workplace.png)

### Café

![Café](cafe.png)
