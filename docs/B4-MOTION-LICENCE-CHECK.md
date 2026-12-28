# B4: per-trial licence check for the six T1 motion trials

Created By Shane BlackbuRn

Approval: decision 8116446218 (G4/B4) on PR #3. It covers six CMU/Hahne trials, each conditional on
exact source and licence compatibility, checked individually: no purchase, no Mixamo, no public raw
or stand-alone derived motion, no bulk acquisition or substitution, and a stop on any licensing or
access uncertainty.

This is not legal advice. It records what was checked, where, and what remains open.

## Source checked
- **Mirror:** GitHub `meshula/cmu-mocap`, commit `09a07f54f3bbb58797325f009282d0b2048a2871`. This is the
  same commit as 35_01 (see `B1-SPRITE-LICENSING.md` section 2) and is still the mirror's head.
- **Conversion:** Bruce Hahne's BVH conversion, licence text in the mirror's `READMEFIRST.txt`
  (SHA-256 prefix `8e6fe2e640b3728e`, lines 169-183):
  - "CMU places no restrictions on the use of the original dataset, and I (Bruce) place no
    additional restrictions on the use of this particular BVH conversion."
  - It quotes CMU: "free for use in research and commercial projects worldwide", with the requested
    acknowledgement "The data used in this project was obtained from mocap.cs.cmu.edu. The database
    was created with funding from NSF EIA-0196217."
- **CMU's own site (primary source):** not reachable on 28 December 2026 (04:28-04:31 UTC). HTTP
  returned 503 "upstream connect error ... connection timeout" and HTTPS reset the connection. The
  host is allowed by this environment's network policy, so this is the site's side. CMU's FAQ wording
  on resale could therefore **not** be re-read at the source.

## Per-trial result
| Trial | Index wording (mirror index, CMU descriptions) | Present at pinned commit | Same licence statement | Primary source re-read |
|---|---|---|---|---|
| 16_33 | "slow walk, stop" (subject 16) | yes, blob `8c63417a`, 216,222 bytes | yes | blocked (site down) |
| 82_08 | "stand still; casual walk forward" (subject 82) | yes, blob `4eac8de4`, 1,276,110 bytes | yes | blocked |
| 69_20 | "walk forward 90 degree right turn" (subject 69) | yes, blob `b5a7cca4`, 413,852 bytes | yes | blocked |
| 69_24 | "walk forward 90 degree left turn" (subject 69) | yes, blob `d3015137`, 323,046 bytes | yes | blocked |
| 69_16 | "turn in place" (subject 69) | yes, blob `c2f67a15`, 845,153 bytes | yes | blocked |
| 69_01 | "walk forward" (subject 69) | yes, blob `14421823`, 354,890 bytes | yes | blocked |

Every trial matches the T1 proposal (8113206162) exactly; nothing was substituted.

## CMU's own terms, as indexed (James, 8139284975)
James retrieved recently indexed content (crawled about a week before 28 December 2026) of:
- **CMU's homepage** (https://mocap.cs.cmu.edu/): it permits including the motion data in
  commercial products, but **prohibits direct resale of the data, including converted forms**.
- **CMU's resources page** (https://mocap.cs.cmu.edu/resources.php): it names Bruce Hahn(e)'s BVH
  conversions.

This is **indexed content, not verification of the live licence page today**: the live site was
down when this check ran. The indexed wording matches the stricter reading the project already
applies. **A live-source check of the licence pages remains required before any public release.**

## Verdict
- **Compatible with the 35_01 source and terms:** yes, for all six.
- **Primary-source confirmation:** open, because CMU's site was down. Under "stop on licensing/access
  uncertainty", acquisition is **paused** until either CMU's terms can be re-read or Shano decides
  that the mirror check suffices, as it did for the 35_01 pilot.
- **Project rule, unchanged:** the stricter reading (no resale, even converted). Raw BVH, retargeted
  animation and any stand-alone motion file are never published or sold; only rendered pictures
  inside private packages, with the acknowledgement in the credits.

## Acquisition under B4-A (decision 8139284975, 28 December 2026)
Approved for private development and evaluation of exactly these six trials. Each was fetched on its
own from the pinned commit (`raw.githubusercontent.com/meshula/cmu-mocap/09a07f5.../data/...`). Each
was checked against the Git blob hash in the pinned tree listing, so it is byte-identical to the
reviewed source. Each was parsed as plain text (no code from a file is run): 31 joints, 96 channels,
120 fps, no NaN or infinite values. No other file was fetched.

| Trial | Bytes | SHA-256 | Git blob | Source URL |
|---|---|---|---|---|
| 16_33 | 216,222 | `e4600cd3ab9bc61ce24d15fd40d07bcd1e8782c0bccc5899a4e8bdc12c97d240` | `8c63417a00cd`, matches the pinned tree | `https://raw.githubusercontent.com/meshula/cmu-mocap/09a07f54f3bbb58797325f009282d0b2048a2871/data/016/16_33.bvh` |
| 82_08 | 1,276,110 | `5f3e7cbbd18456914f94f1e87d2da8515361e325467f86e06b0011ba201045de` | `4eac8de44c89`, matches the pinned tree | `https://raw.githubusercontent.com/meshula/cmu-mocap/09a07f54f3bbb58797325f009282d0b2048a2871/data/082/82_08.bvh` |
| 69_20 | 413,852 | `282a6aa34d5653ace7968654e6b62055f8ccd701a593b37aae98a6a29e17c0db` | `b5a7cca49ea8`, matches the pinned tree | `https://raw.githubusercontent.com/meshula/cmu-mocap/09a07f54f3bbb58797325f009282d0b2048a2871/data/069/69_20.bvh` |
| 69_24 | 323,046 | `2d458760199178370f6f34b949659d7daf458b2801abc7041597aa968ddc1046` | `d30151374043`, matches the pinned tree | `https://raw.githubusercontent.com/meshula/cmu-mocap/09a07f54f3bbb58797325f009282d0b2048a2871/data/069/69_24.bvh` |
| 69_16 | 845,153 | `a4c6eb92819e35f052ee9180f238e72d4dcc6b58e455d8e7e1e15b70275e3d54` | `c2f67a150a98`, matches the pinned tree | `https://raw.githubusercontent.com/meshula/cmu-mocap/09a07f54f3bbb58797325f009282d0b2048a2871/data/069/69_16.bvh` |
| 69_01 | 354,890 | `064de16c17a154c88b73eadecd4614e59d04ef3f8460d58785e20ceb9f4b807b` | `144218239043`, matches the pinned tree | `https://raw.githubusercontent.com/meshula/cmu-mocap/09a07f54f3bbb58797325f009282d0b2048a2871/data/069/69_01.bvh` |

- **Storage:** private working storage outside the repository, never committed. Raw skeleton
  previews are private review material as well.
- **Terms that apply to each file:** the Hahne conversion statement and CMU's terms quoted above:
  - use in commercial products is allowed;
  - no direct resale of the data, even converted;
  - the CMU/NSF acknowledgement goes in the credits.
- **Next gate:** Shano's review of the raw previews. No retargeting before that review.

## Incident: motion files fetched before the check finished (28 December 2026)
To read file names and sizes without downloading motion, the check used a blobless, no-checkout
clone (`git clone --filter=blob:none --no-checkout`). The command `git ls-tree -l` then asked for
file sizes, and in a blobless clone git fetches each named file to work out its size. The seven
named files were fetched automatically: the six approved trials, plus 35_01, which the project
already holds. They were not opened, read, converted or used. Within minutes the clone was deleted.
A search of the whole machine found no other copy.

**Corrective action (taken):** the clone and its fetched files were deleted the same minute. The
files were re-acquired only after decision 8139284975, individually and checked against their
hashes (above). The six files are exactly the approved ones, with no bulk or substitute files, but they arrived
before their check had finished, contrary to the rule. **Prevention:** future metadata checks use
`git ls-tree` without `-l` (names and hashes only), or read sizes from the server without a local
object store. Acquisition, when cleared, will fetch each file individually and record its SHA-256
here.
