# Genre research: vertical tower-management games

Created By Shane BlackbuRn

Shano asked for RBSB-Tower to play as close to SimTower (Maxis/OPeNBooK, 1994) as possible. This note
records what makes that game and its successors work, and how RBSB-Tower will match the
**gameplay depth** of the genre while staying an original game, as CLAUDE.md requires.

## Originality boundary (applies to every milestone)

Game mechanics and genre conventions can be shared; a game's expression cannot. So:

| We will match (genre mechanics) | We will not copy (expression) |
|---|---|
| Side-on cutaway tower on a floor/bay grid, ground-floor lobby, floors stacked on support | The name, logo, characters or any wording from SimTower, Yoot Tower or The Tower |
| People who travel between floors; elevators and stairs as the core challenge | Their sprites, pixel art, palettes, UI layout, icons, toolbars or window designs |
| Waiting/noise causing tenant dissatisfaction and move-outs | Sounds, music, jingles |
| Daily schedule: offices fill by day, residents come home at night, rent paid periodically | Exact facility list, prices, thresholds, rating formulas or event scripts |
| Population-based progression that unlocks new facilities | The 1–5 star + "Tower" rating presentation (we design our own progression and naming, for Shano to approve) |
| Hotels needing housekeeping, shops/food needing customers, maintenance and emergencies | Signature set pieces (for example a cathedral on top, specific disasters) |

All numbers will be our own and live in `data/*.json`, tuned by testing.

## What the research shows

1. **Elevators are the heart of the genre.** SimTower grew out of its designer's elevator-traffic
   simulation. Players balance standard elevators (limited span) against express elevators
   (serving sky lobbies) and set operating modes for rush hours. Long waits raise stress.
2. **Stress drives everything.** Waiting, crowding and noise (for example homes next to hotels) make
   tenants unhappy. Unhappy tenants leave, and stressed visitors spend less.
3. **A daily rhythm.** Businesses open in the morning, everyone goes home at night, and rent or income
   arrives on a fixed cycle. Watching the morning rush is a large part of the appeal.
4. **Population gates progression.** Reaching population tiers unlocks new facility types, giving
   long-term goals.
5. **Maintenance and services.** Hotel rooms must be cleaned, and pest or emergency events punish
   neglect. Later games added electricity (Yoot Tower) and contracts and services (Project Highrise).
6. **Liveliness matters.** Reviewers rated Yoot Tower's crowds of visible people as more charming
   than sparser successors. Lots of visible, animated people is a quality target for us.

## How RBSB-Tower already fits (v0.1.0)

Already genre-aligned: cutaway view, bay/floor grid, lobby restricted to the ground floor, rooms of
different widths that need support below, offices, apartments (resident housing), a café, a
construction budget and demolition. Deliberately absent so far and **not implied by the UI**: people,
transport, time, income, stress.

## Roadmap adjustment (approved by Shano, 2026-12-19, applied to ROADMAP.md)

The current roadmap puts finance/tenancy in 0.2.0, people and elevators in 0.3.0 and time in 0.4.0.
Elevators and people are what make a tower game feel like this genre, and they all depend on a clock.
Suggested order:

| Version | Proposed focus |
|---|---|
| 0.2.0 | Game clock and speeds, day/night, daily schedule; rent/income and running costs; occupancy (tenants move in/out); stairs |
| 0.3.0 | Visible people with deterministic routing; elevators (shafts, cars, capacity, standard vs express, sky lobbies, operating modes); waiting-time analytics; stress and move-outs |
| 0.4.0 | Population progression tiers unlocking facilities; noise; hotels with housekeeping; shops/restaurants with customer demand |
| 0.5.0+ | Services, maintenance, utilities, emergencies, events, then audio, polish and validation as already planned |

Other genre features to consider: basement levels (parking, utilities, transit link) and taller
plots. The current plot is 30 floors; the data format allows up to 100.

## Sources

- [SimTower on Wikipedia](https://en.wikipedia.org/wiki/SimTower)
- [The Tower / SimTower on StrategyWiki](https://strategywiki.org/wiki/The_Tower)
- [SimTower on Giant Bomb](https://www.giantbomb.com/games/3030-2447/)
- [SimTower: The Vertical Empire (Medium retrospective)](https://medium.com/shinkretro/simtower-the-vertical-empire-23a1d1b5f71b)
- [TidBITS review, 1995](https://tidbits.com/1995/01/16/simtower-the-fun-of-trump-without-the-bankruptcy/)
- [Yoot Tower on Wikipedia](https://en.wikipedia.com/wiki/Yoot_Tower)
- [Project Highrise on Wikipedia](https://en.wikipedia.com/wiki/Project_Highrise)
- [Capturing the essence of skyscraper management in Project Highrise (Game Developer)](https://gamedeveloper.com/design/capturing-the-essence-of-skyscraper-management-in-i-project-highrise-i-)
- [Project Highrise review (GameWatcher)](https://www.gamewatcher.com/reviews/project-highrise-review/12679)

Secondary sources disagree on some exact numbers (for example population thresholds). That does
not matter here, because RBSB-Tower uses its own values.
