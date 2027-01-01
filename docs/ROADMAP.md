# RBSB-Tower roadmap

**Platform:** native Linux Mint (x86-64) only (owner decision, 2026-12-19).

Milestones are provisional, quality-gated and may be split when necessary. No release dates are promised.

| Version | Target |
|---|---|
| 0.1.0 | Construction foundation, original cutaway art, camera, budget, reliable saves |
| 0.2.0 | **Living Tower** (integrated): game clock with pause/speed controls; stairs and lift shafts (one car per shaft, collective dispatch, capacity, queues); visible people with deterministic routing (workers, residents, café and shop visitors) arriving from the street and leaving on schedule; occupancy; an original financial dashboard (population/occupancy and income by business type, construction and operating costs, maintenance by structure, net profit or loss, cash balance, daily and weekly history); unreachable rooms flagged; basement floors buildable and reachable; day/night; graphics settings (UI scale, quality presets, frame cap), renderer benchmark and hardware report; native Linux desktop entry |
| 0.3.0 | **Services and Standing:** hotel rooms with a nightly cycle and housekeeping; restaurants and entertainment venues with evening crowds; a tower rating that unlocks room types as population grows (original design and naming); satisfaction overlay (wait times, noise, access) with tenant stress and move-outs; rent setting per unit; quarterly reports with charts |
| 0.4.0 | **Big Tower:** express lifts with transfer floors, service lifts, more cars per shaft and smarter dispatch, escalators; parking and basement services (security, medical, recycling); events; a taller plot |
| 0.5.0 | Utilities, maintenance, emergency planning and room upgrades; weather effects |
| 0.6.0 | Advanced traffic and finance tools, scenario systems, accessibility features |
| 0.7.0 | Original sound design and music, audio settings |
| 0.8.0–0.9.0 | Feature freeze, optimisation, accessibility, stability and Linux Mint hardware validation |
| 1.0.0 | Owner-approved stable release |

Order of 0.2.0–0.4.0 approved by Shano on 2026-12-19 to put the genre's core (clock, people, elevators)
first. The integrated 0.2.0 "Living Tower" scope (people, lifts and stairs moved into 0.2.0) was approved by
Shano on 2026-12-19 after his first Linux Mint playtest; see [GENRE-RESEARCH.md](GENRE-RESEARCH.md). Gameplay matches the genre; art, UI, names and numbers stay original.

Post-preview direction (0.3.0 "Services and Standing", 0.4.0 "Big Tower") approved by Shano on
2026-12-21 after comparing RBSB-Tower with his long-running classic tower-game session: match the genre's
depth (living cutaway, lifts and passengers, mixed uses, basements, a readable ledger) and go beyond it with
original modern presentation. The reference is for gameplay depth and mood only: no files, sprites, traced
art, sounds, title, terminology or interface from any other game. Each milestone's detailed plan still
needs approval before work starts.

## Owner requirements recorded for later milestones (25 December 2026; not started)

Recorded from James's PR #3 comments 8050877460, 8050932360 and 8051150358 at Shano's request.
They are design inputs only. Beta 2 scope is frozen, and each needs a staged design proposal,
benchmarks and Shano's approval before any code.

- **0.4.0 Big Tower: much larger world and sky lobbies.**
  - Evaluation targets, not approved limits: a baseline of 256 bays and floors G–240 with
    optional sky lobbies every 15 floors, and a stretch option of about 512 bays / G–300 with
    deeper basements (e.g. 12).
  - Architecture: scalable, chunked or sparse where profiling supports it, with render culling and
    LOD and no simulation shortcuts.
  - Existing towers must expand in place, with no coordinate changes or data loss.
  - Sky lobbies: public transfer floors (not street exits) with express/local zoning, real
    transfers, queues and wayfinding, and nobody stranded by edits.
  - The inspector shows zones, transfers, queues, waits and accessibility.
  - Report practical supported limits measured on real Mint hardware.
- **Big Tower acceptance case: Shano's old-limit tower (8052797204, 8052829488).**
  - Shano reached the eaaffed limits on day 108: 64 bays, G–29, B1–B3, 657 people.
  - Acceptance: a **copied**, densely occupied old-limit tower migrates **in place** into the
    larger world, with all rooms, people, balance, lifts, routes, time and RNG preserved. It can
    then build above the old roof, beyond the old side boundaries and below B3, without
    restarting.
  - First-class zoom-to-fit and navigation for huge towers.
  - Traffic diagnostics and transport capacity at high population.
  - Telemetry baseline from his finance panel (day 108):
    - average lift wait 52 min, longest 6 h 06 m, ride 2 m 59 s, trip 58 min;
    - 3,398 trips;
    - net about $511k a day at about 98 % margin;
    - the ledger reconciles exactly.
  - A synthetic fixture reproduces these figures (`docs/RETROFIT-PROPOSAL.md` §2). Use it, or an
    explicitly supplied private copy, never the live or a publicly uploaded owner save.
  - Economy, satisfaction and progression tuning are evaluated in those stages, not in Beta 2.
- **Progression and five-star framework.**
  - An original, configurable star rating driven by population, profitability, satisfaction,
    facilities and transport reliability, with sustained evaluation windows and grace periods.
  - Each milestone unlocks opportunities **and** responsibilities.
  - A progress dashboard shows the current score, next requirements and actionable reasons.
  - Placement by milestone: rating, hotels (single/double/luxury, housekeeping, VIP guests),
    restaurants, cinemas and entertainment in 0.3.0; security, parking, recycling, express lifts
    and events in 0.4.0; maintenance and utilities in 0.5.0.
  - A requirement applies only once its facility has shipped. Legacy saves get a defined
    starting rating.

## Owner requirement: stair fatigue, transport preference and complaints (recorded 1 January 2027; design input only, not started)

Recorded from James's PR #3 comment 8268540821 at Shano's request. It belongs with transport, satisfaction
and the manager's reports. Escalators are already planned for 0.4.0 (7903692369, 7903879877). It needs a
staged proposal and approval before any code. It authorises no build, merge, release or change to the
approved animation scope.

- **Owner intent:** people grow tired after climbing several flights and complain when suitable lift or
  escalator service is missing. Shano suggests 3–6 upward flights as the starting range for noticeable
  fatigue. That is a tunable gameplay heuristic, not a physiological rule.
- **Recommended design, for the proposal:**
  - Count real upward floors climbed on actual trips. Keep this separate from individual steps and from
    the existing floor-link object.
  - Keep ascent and descent distinct. Give each person a deterministic tolerance, and let fatigue recover
    with rest.
  - Short stair trips stay attractive. As fatigue grows, people prefer a reachable lift (later an
    escalator), weighing its wait and transfer costs.
  - No hard cutoffs that strand people where stairs are the only route. Show a clear
    accessibility/unserved-transport warning where no suitable route exists instead.
  - Sustained or repeated heavy stair use lowers satisfaction and produces rate-limited, actionable
    complaints tied to real destinations, routes and service availability.
  - Shano's offline manager investigates and reports recurring problem places. It suggests lift or
    escalator improvements but never spends or builds automatically, and checks later whether things
    improved.
- **The proposal must cover:** thresholds, UI, persistence and save migration, deterministic routing and
  performance trade-offs.
- **Tests:**
  - short versus long trips;
  - stairs-only towers;
  - missing, full and busy lifts;
  - multi-tower routes;
  - recovery;
  - complaints that don't spam;
  - save and reload;
  - larger populations.
- The simulation behaviour is kept separate from visible tired animations, which may be staged later
  under their own B4 gate.

## Owner-requested UX improvement: direct lift floor-stop toggles (recorded 1 January 2027; proposal at the next suitable gate)

Recorded from James's PR #3 comment 8273718712 at Shano's request. It is a UI shortcut to the accepted B3.3
served-floor zoning (8148228436), not a new routing design. It waits until the beta 9 pivot-speed
investigation is done, and authorises no merge, release or beta acceptance.

- **Behaviour:** in Select/Inspect mode, clicking the floor number shown inside a lift shaft toggles that
  shaft's stop at that floor. Clicking it again restores the stop.
  - A bypassed floor's number stays clickable.
  - The inspector's "Stops at" controls stay in sync.
- **States:** enabled, bypassed and locked stops must be clearly distinguishable without relying on
  colour alone. Use the existing dim/striped bypass marking, a clear hover tooltip and an easily
  recognised state.
- **Reuse, with no duplicate zoning logic:**
  - the existing authoritative zoning command;
  - the locked ground and end-floor rules;
  - reachability validation;
  - rerouting of queues and riders;
  - free undo/redo and save persistence.
- **Safeguards:**
  - no accidental toggles while panning, building or following;
  - no bypass of existing checks;
  - a rejected toggle shows the existing reason and changes nothing.
- **Tests:**
  - clicks at different zoom levels;
  - independent adjacent shafts;
  - locked and unreachable floors;
  - active riders and queues;
  - undo/redo;
  - save and reload.

## Owner-requested improvement: glass elevators (recorded 1 January 2027; design input only, not started)

Recorded from James's PR #3 comment 8273935979 at Shano's request. It is a future transport and
presentation improvement. It needs its own preview and approval gate, and authorises no build, merge,
release or beta.

- **Owner intent:** glass lifts, so riders are visibly inside the moving car, including between floors.
- **Recommended proposal:**
  - Offer glass cars and transparent shafts as an optional, player-selectable style beside the existing
    enclosed lifts.
  - Its own gate decides whether it is a visual upgrade or a separate buildable type, its price, and
    save compatibility.
- **Drawing rules:**
  - Draw the real passengers and occupancy on board, never decorative duplicates, at sensible places
    in the car.
  - Cover glass tint and reflections, clipping and occlusion, door animation and floor transitions.
  - Keep MakeHuman identities, Shano included.
  - Coordinate with the B4 lift-riding poses, explicit preview fallbacks where needed, and the 2.5D
    perspective.
- **Must stay correct:** car capacity, dispatch, routing, floor-stop toggles and zoning, and saves.
- **QA:**
  - empty and full cars;
  - boarding and exiting;
  - multiple shafts;
  - different zooms and speeds;
  - following named riders;
  - performance at large populations.
- **Before implementation:** preview visually distinct options. No private likeness assets go on GitHub.

## Owner requirement: MakeHuman people keep one identity in every activity (recorded 28 December 2026; acceptance criterion)

Recorded from PR #3 comment 8145681557 (James, at Shano's request, after Shano's B3.2 playtest:
"MakeHuman walking models are not bad, but visibly revert to Classic figures when sitting or
going to bed").

- **Final acceptance of the MakeHuman people style:** each person keeps the same character's
  appearance and identity across **walking, standing, waiting, sitting, café and office work,
  bed and sleep, lift riding and stairs**.
- **No visible swaps to Classic figures** in any activity the finished style supports.
- Until the motion milestone for an activity is approved, its Classic fallback stays, and it stays
  explicitly labelled as a preview (Settings, Help and the package notes already say so).
- The founder keeps his own unique identity and frozen appearance (decisions 8135797501 and
  8138991701) in every one of these activities, with his own sets only.
- This is an acceptance criterion, not approval of any motion work. The B4 raw-preview review
  (decision 8139638309) remains a separate gate, and the six private trials are not retargeted
  before it. Licence gates are unchanged: a live CMU verification before any public release, and
  likeness assets private under G5.

## Owner requirement: built-in upgrades and a `.deb` package at every approved milestone (recorded 26 December 2026; design only)

Recorded from PR #3 comment 8085327396 (Shano's requirement, relayed by James). It does not
interrupt approved work, and it does not make the unsafe or unfinished updater ready.

- **At every approved playable beta or stable milestone, Shano wants:**
  1. a built-in upgrade path, so the installed game updates without unpacking a new build or
     repointing the launcher;
  2. an installable Linux Mint/Ubuntu amd64 `.deb` package.
- **How it fits the plan:**
  - the safe-updates design reconciles it with SU3/SU4 (`docs/SAFE-UPDATES-DESIGN.md` §22);
  - the in-game update flow is built on SU4 (offline: install from file) and SU5 (online check,
    which still needs separate network approval);
  - the `.deb` is a new stage, SU7, after SU4 and before the first packaged milestone.
- **Until those gates pass:** any test beta is labelled manual/test-only and ships with the
  verified manual migration procedure.
- **Not authorised by this record:** no release, merge, signing or deployment.

## Future environmental milestone: dynamic sky, weather, seasons and location (recorded 26 December 2026; not started)
**Status:** future milestone only. Recorded at Shano's request (PR #3, 8080712722); the location
and climate choice was approved for the roadmap in 8080761394. **Neither is permission to start.**
- It does not interrupt SU2b, RL1, the numbered lifts or the current beta scope.
- It advances only with Shano's explicit approval.
- Detailed implementation, location options and performance targets are for later review.

- **Sun and Moon:**
  - smooth movement driven by in-game time, rising in the east and setting in the west on the
    days that applies;
  - physically consistent Moon phases and illuminated side;
  - natural dawn, dusk and night lighting;
  - an explicit viewing direction and geographic/seasonal model, never "screen-left is east";
  - high-latitude exceptions where supported.
- **Weather:**
  - clear, partly cloudy, overcast, rain, thunderstorms, fog and snow, with believable
    probabilities by climate and season;
  - gradual transitions in cloud cover, sky colour, visibility, precipitation and light, never
    abrupt switches.
- **Environmental detail:**
  - realistic layered drifting clouds (not overlapping circles), rainfall, occasional lightning
    and balanced environmental audio;
  - original art direction with CGI-like depth that keeps the tower readable;
  - original or properly licensed audio and assets, with documented provenance and Shano's
    approval for any sample.
- **Seasons:** varying day length and weather patterns.
- **Location and climate (approved for the roadmap, 8080761394):**
  - players choose a geographical location and climate when starting a new tower;
  - daylight, Sun and Moon paths, seasons and weather follow that location;
  - draws on lessons from RBSB-Weather (realistic skies, astronomical accuracy, smooth
    transitions), using only original or appropriately licensed assets and compatible code;
    other RBSB projects are never altered.
- **Approach (James's recommendation):**
  - presentation first, deterministic from in-game time and a seeded weather state where needed;
  - efficient rendering with adjustable weather detail;
  - performance tested on large towers at 1×, 3× and 10×;
  - graceful pause, save and reload;
  - incremental day, night and weather screenshots and video for review.
- **Gameplay effects:** any effect on gameplay (for example visitor demand or utilities) is a
  separate design decision and is never introduced implicitly. The "weather effects" listed
  under 0.5.0 above fall under this rule.

## Future gameplay improvement: flexible stair placement and construction order (recorded 27 December 2026; not started)

Requested by Shano (PR #3 comments 8106804716 and 8106833943). Roadmap only: it does not interrupt the
character-animation pilot, and it does not authorise implementation, save changes, merge or release.
A bounded proposal with tests comes to the PR at the appropriate gameplay milestone.

- **Independent transport layer:** stairs can be placed through compatible existing rooms (apartments,
  offices, cafés, lobbies and future room types) without demolition, and rooms can be built across
  existing stairs.
- **Order-independent:** building stairs first or rooms first gives the same layout, room connectivity,
  occupancy and transport behaviour. Existing rooms stay open and usable.
- **Connections:** stairways between adjacent eligible floors, including stacked connections, with
  accessible landings and correct routing in both directions.
- **Constraints kept:** plot, floor, structural support and genuine transport collisions still apply,
  with clear placement messages for real conflicts (not for ordinary room occupancy).
- **Presentation:** stair graphics and room interiors drawn consistently, with no clipping or hidden
  access.
- **Rechecks:** select/inspect, demolition, undo/redo, and saved-game migration and round trip.
- **Spacing (decided):** the three-bay lift spacing rule stays unchanged for lifts and is **not** applied
  to stairs. Adjacent and stacked stairways and nearby lifts are allowed where valid, checked against
  actual footprints, landings and routing. Any stair-specific spacing rule needs evidence and Shano's
  approval.

For every milestone record decisions, testing, screenshots and actual limitations in GitHub. Shano can adjust the scope in collaboration with the development and review team.
