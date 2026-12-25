# Lift shaft floor numbering (owner-approved design; next beta)

**Status:** recorded 26 Dec 2026, not started.
- Shano approved the concept (PR #3, 8075448700: "Perfect… exactly what I want in the next beta
  version").
- The original request is 8075203996.
- It is planned as the next UI slice after SU1. It does not interrupt SU1, and it gets no
  separate build of its own.

**Visual target:**
[approved concept image](https://github.com/shanebl030-glitch/RBSB-Tower/blob/4c2378148e6e669ab16fb4670d74487c53315227/approved-elevator-shaft-concept.png),
on a design-only branch. It is a reference only: it is never used as an in-game background or
shipped asset, and the game's art stays procedural and original.

## Requirements (from 8075203996 and 8075448700)
1. **Shaft interior:** dark and understated, industrial, with subtle steel detail.
2. **Floor numbers:**
   - large, grey, centred on the shaft's rear panel at every landing;
   - aligned with that floor;
   - named with the existing convention: `G`, `1`, `2`… and `B1`, `B2`….
3. **The moving car:**
   - covers the number as it passes and reveals it again;
   - keeps its compact, lit current-floor indicator;
   - passengers, doors and queues stay readable.
4. **Readability:**
   - at close, normal and distant zoom, with level of detail that avoids clutter;
   - day and night contrast;
   - native 2560×1600 and 4K.
5. **Where it applies:**
   - all shaft heights, extensions and basements, and the expanded plot to come;
   - floors where rooms are crossed;
   - express non-stop floors, with stop status distinguished;
   - future lift types.
6. **Inspector:** may show a shaft's own floor span and count, kept distinct from the tower's
   height.
7. **What does not change:** routing, capacity, construction rules and save compatibility. This
   is drawing only.
8. **If the design cannot be met:** any technical compromise is presented before it is
   implemented.

## Evidence for review
- Real in-game screenshots:
  - close-up, normal zoom, a zoomed-out large tower;
  - ground and basements;
  - day and night.
- A short clip of a moving car, showing the numbers stay aligned.
- Layout and zoom tests.
- Loading existing saves.
- A performance check before packaging.

Created By Shane BlackbuRn
