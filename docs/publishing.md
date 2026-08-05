# Publishing a finding: which artifact, and in what order

Docs in *this* repo describe how our tooling works. Anything true about
**Vampire Savior itself** — an address, a data structure, a RAM field, a
corrected assumption — belongs in the knowledge base as well, in the same change
that found it.

The expensive part is that **five artifacts in `~/dev/anita/vsav-knowledge` all
look like "the wiki" and hold different content.** Picking the wrong one
publishes nothing, and that has now happened twice, in opposite directions.

| artifact | what it actually is | engine RE? |
|---|---|---|
| **root `index.html` + `data/*.json`** | **the live site.** A hand-maintained shell (30 topics) that `fetch()`es the generated JSON at run time | **yes — this is what a reader sees** |
| `site/out/` + `vsav-knowledge/tools/build_site.py` | a **generated prototype**, 6 of those 30 topics, proving the mechanism before the other 24 migrate | yes, but not the live surface yet |
| `vsavwiki_tiddlywiki.html` | single-file TiddlyWiki, **PalMod / palette data** | no |
| `vsav-wiki-clean/*.md` | scraped Mizuumi mirror | no; editing it does nothing |
| `wiki/*.json` | per-character framedata | no |

**Corrected 2026-08-05.** This table used to name `site/out/` as "the generated,
published site — **yes, this one**". That is wrong, and it matters in both
directions:

- `site/out/index.html` says so itself: *"this is a prototype, not the site. the
  live knowledge base is still the hand-maintained index.html at the repo root
  (30 topics). these six pages exist to show the mechanism end to end on real
  data before the other 24 are migrated."* Nothing links to `site/out/`; it is
  reachable only by typing the path. That is deliberate, not an orphan.
- **But the publication route is the same either way, so the pipeline below
  works.** Both surfaces read `data/memory-map.json`; the root `index.html`
  fetches it at run time (see its `getJSON("./data/…")` calls). Regenerating
  after editing `memory-map.lua` reaches the live site. A previous audit read
  "site/out is linked from nothing" as "publication is broken" — it is not.

The thing to check is therefore **`data/memory-map.json`**, which both surfaces
consume, not one rendered page.

---

## Engine RE publishes through the generator, from phobos

No HTML and no Markdown is ever hand-edited.

```bash
# 1. edit scripts/state/memory-map.lua HERE, and commit HERE first --
#    the generator DELETES what phobos does not yet have.
# 2. then, in vsav-knowledge:
cd ~/dev/anita/vsav-knowledge        # these three tools live THERE, not here
python3 tools/gen_memory_map.py     # memory-map.lua  -> data/memory-map.json
python3 tools/build_site.py         # data/*.json     -> site/out/
python3 tools/check_all.py          # must be 5/5
```

`scripts/state/memory-map.lua` is authoritative; the site mirrors it.

### Both failures, recorded because each invites the other back

- **Writing the mirror is not one incident. It is the single largest engine-RE
  publication route by volume, and every byte of it is stranded.**
  This entry used to describe 2026-08-01 alone — the jump-kinematics table at
  `0x0BDB7A`, the Anakaris outlier and the `+0x140` sub-state machine going into
  `vsav-wiki-clean/*.md` and being reported as "the wiki debt is cleared".
  Measured 2026-08-05, **nine** commits touched `vsav-wiki-clean/` and *nothing
  else*:

  ```bash
  cd ~/dev/anita/vsav-knowledge
  for c in $(git log --format=%h -- vsav-wiki-clean/); do
    [ "$(git show --stat --name-only --format="" $c | grep -cv '^vsav-wiki-clean/')" -le 1 ] \
      && git log -1 --format='%h %s' $c
  done
  ```

  `c46fdf0` ES encoding + move-class box-id ordering · `ad85fea` ES byte
  constraints · `2257e36` class ordering is first-hit-only · `d6274c3` the
  Hitboxes and Hits page · `de14852` near/far mechanism behind the ±1 damage
  discrepancy · `7bb1171` the class-ordering RETRACTION · `fcfbf7d` near/far
  dispatch and per-character thresholds for 13 characters · `ff50d4c` CPS2 video
  registers, the `0x804000` mirror, the RAM shadows · `b1fa9fb` prejump is 4
  ticks for the cast, 3 for Anakaris.

  Confirmed stranded, not merely duplicated — `0x804000`, `prejump` and
  `near/far` each appear in `vsav-wiki-clean/` and in **zero** of
  `index.html`, `data/*.json`, `site/out/*.html`.

  **Two of those nine are retractions**, which is the part that bites hardest:
  a correction published only into a dead end leaves the *original wrong claim*
  as the only version anyone can reach.

  `PROGRESS.md` already flagged this ("three files are original work in a
  directory named like a mirror") and nothing acted on it. Recovering this
  content is real, unscheduled work — it is not a "remember not to do that
  again" item.
- **2026-08-02 — named the TiddlyWiki as the source of truth.** It is not, for
  engine work. Measured before correcting it: a full-text search of all 74
  tiddlers for `Ground-Roll`, `Throw-Tech`, `0xFF84`, `Get-Hit`, `Hitbox`,
  `Player struct` and `Frame Data` returns **zero** hits. It is characters,
  stages, `sGame_PaletteDataset`, `ColMode formats`.

**Name the artifact and confirm the finding is in it before claiming anything is
published. Grep the built page, not your intent.**

## Palette / sprite / stage knowledge goes in the TiddlyWiki

Use `~/dev/anita/vsav-rewiki/twctl.py` (private,
`open-source-arcade/vsav-rewiki`). It routes writes through the official
TiddlyWiki CLI, never writes in place, backs up first, and refuses to write if
any tiddler would be lost. Run `twctl.py roundtrip` before any write.

**Never hand-splice the HTML.** A malformed store corrupts it silently — it
still opens, and tiddlers are just gone.

## `check_all.py` failing is a real signal

On 2026-08-02 vsav-knowledge's `gen_lua_api` check failure was dismissed as another repo's churn.
It was **our own** API surface missing from the published reference —
`spec.*` and `savestate.library*`, 23 → 28 modules and 261 → 340 functions,
purely additive, zero removals. The staleness was our work not reaching the
site, not someone else's noise.

## Amending what is already there is half the job

The wiki carried `0xbce7a | ? animations` for years; it is the master
animation-table pointer array, and it could be named because all sixteen of its
entries matched tables derived from the other direction. **Look for the entry
your finding corrects or completes** before adding a new one — an unnamed table
you can now name, a field documented without the sign convention that makes it
usable.

**Check every address against the ROM before publishing, not after.** Five of
the sixteen rows in that table were wrong on the first pass because they were
transcribed from notes rather than read from the image. Wrong addresses in a
shared wiki are worse than none: they cost someone else a debugging session, and
they carry our name. See `docs/dasm/WORKFLOW.md` for the two mechanical traps
(byte-swapped words; opcode and data views differing below `0x100000`).

---

## Pushing

`open-source-arcade/vsav-knowledge` is **private as of 2026-08-02** (it was
public; one push carried 66 files of scraped Mizuumi assets, an ad script among
them, which is reason enough). Its default branch is `master`, not `main`.

Commit freely. **Do not push without asking** — publishing to a shared repo is
the user's call, not ours, whatever its visibility.

Before any push, state three things and check them:

1. **The branch and its upstream.** Work has sat on a branch whose name did not
   describe it (`unify-checkout-discovery`) with no upstream, and gone out as
   `HEAD:master`.
2. **What rides along.** Diff the file list, not just your own commits — that is
   how 66 files of scraped third-party assets nearly went to a public remote.
3. **Visibility, before the push rather than after.**
