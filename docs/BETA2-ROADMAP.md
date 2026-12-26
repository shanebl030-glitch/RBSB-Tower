# Beta 2 roadmap (owner-approved, scope frozen)

Recorded from PR #3 comment 8027904531 (24 Dec). Shano: "100% agree bro. no more request
updates from me until this road map is complete." This approves the Beta 2 scope and freezes new
feature requests until it is delivered. Progress reports, QA and review continue.
Created By Shane BlackbuRn

## Stages, in order (each gated by its own review; issues found are fixed before moving on)
1. **U1** docked UI and camera: cleared (James 8024432000). Its regressions stay in the suite.
2. **U2** lift-shaft end handles: the click-only charge is fixed; gate cleared (James 8028010396).
3. **L** connected lobbies (8026795012), approved L1–L3 (8028307342), **before U3**:
   - seamless merge;
   - whole-group demolition;
   - refusal while anything stands on or hangs from any part, or an overlapping lift or stairs
     is inside it;
   - atomic money, history and support;
   - routes reconnect.
   Design: `docs/CONSTRUCTION-UX-PROPOSAL.md` §11.
4. **U3** interior lobby lift placement and extension: a layer design review first, then
   implementation. It covers structural integrity, routing and save compatibility, and has no
   destructive overlap with offices, flats or cafés.
5. **P3.2** occupancy and activity lighting, with a real day/night cycle and public/safety
   lighting (`docs/P3-PROPOSAL.md` §6). Café hours, activities and P3.3–P3.6 stay separate
   staged work.
5b. **U4 lift retrofits through occupied rooms** (owner priority, 8053243112): design in
   `docs/RETROFIT-PROPOSAL.md` (revision 2: R1 = 3 clear bays approved by Shano; R7 withdrawn),
   awaiting review and decisions R2–R6, R8, R9. Proposed to run
   before the updater implementation stages, followed by **T1** (transport diagnostics and
   queue-aware lift choice, separate design). Measurements showed today's route choice is
   load-blind: added lifts sit idle.
6. **Safe beta updates** (8027620091; design proposal in `docs/SAFE-UPDATES-DESIGN.md` (revision 2), awaiting
   Shano's decisions D1–D8 and approval; nothing implemented):
   - a design for review first, covering update, backup, migration and rollback;
   - a stable user-owned launcher location and CGI icon continuity, with no root access;
   - Shano's saves and settings always preserved and backed up before any migration;
   - only verified, approved release artifacts, with atomic switch and rollback;
   - tested upgrade from the `eaaffed7d29f` candidate.
   Open point for that design review: the update check is the game's first network feature.
   CLAUDE.md requires no network *requirement* at runtime, so it must stay optional, user
   initiated or clearly consented, with offline play unaffected.
7. **Final integrated QA:**
   - regression and stress at 1×, 3× and 10×, with 100, 500 and 1,000+ occupants where
     feasible;
   - native 2560×1600 and 4K;
   - RTX 4060 and Intel Arc when available;
   - CPU, GPU and fan profiling (owner thermal baseline and plan recorded in
     HARDWARE-TESTING.md, 25 December 2026).
   60 FPS is a target, not an established result, and no quality reduction is made without
   review.
8. **Candidate package:**
   - full test evidence and real screenshots and clips;
   - tested preservation of Shano's existing `eaaffed7d29f` tower;
   - final owner acceptance before any merge, tag or release.

## Not in Beta 2 unless separately approved
CGI-quality art and licensed immersive audio (separate quality gates), and further P3 routines and
business systems. No promised date. Owner approval of the roadmap is not approval to publish or
install a draft build.
