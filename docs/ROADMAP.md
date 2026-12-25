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

For every milestone record decisions, testing, screenshots and actual limitations in GitHub. Shano can adjust the scope in collaboration with the development and review team.
