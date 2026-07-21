# scripts/vendor — third-party pure-Lua libraries

Libraries cherry-picked from the LÖVE / Lua ecosystem and vendored here.
FBNeo has no luarocks and can't load C rocks at runtime, so pure-Lua files
are dropped in and `require`d directly — the same model as
`scripts/rx-lua`. All target **Lua 5.1**, which is what FBNeo's interpreter
(LuaJIT, a 5.1 superset) runs. Every module below was load-tested under
Lua 5.1.5.

Require as: `local X = require './scripts/vendor/X'`
(multi-file: `require './scripts/vendor/hump/signal'`, etc.)

## Usable (load clean on 5.1)

| Module | Source | Purpose |
|---|---|---|
| `inspect` | kikito/inspect.lua | pretty-print tables (debug / the ImGui console) |
| `serpent` | pkulchenko/serpent | serialize tables to readable **and** loadable Lua |
| `lume` | rxi/lume | general utility helpers |
| `moses` | Yonaba/Moses | functional / collection library |
| `classic` | rxi/classic | tiny class system |
| `middleclass` | kikito/middleclass | class system with mixins |
| `binser` | bakpakin/binser | binary table serialization |
| `flux` | rxi/flux | tweening (drive with a frame delta, see caveat) |
| `tick` | rxi/tick | fixed-timestep helper |
| `batteries/*` | 1bardesign/batteries | stdlib extensions: `tablex`, `stringx`, `mathx`, `sequence`, `set`, `functional`, `pretty`, `vec2`, `state_machine`, `pubsub`, … |
| `cpml/*` | excessive/cpml | vectors, matrices, intersection tests |
| `hump/{signal,timer,vector-light,class}` | vrld/hump | signal (pubsub), timer, 2D vector, class |
| `knife/{chain,event,serialize,system,bind,gun,timer,memoize,convoke}` | airstruck/knife | microlibs: promises (`chain`), events, ECS-lite (`system`), … |

## NOT usable as-is

- **`hump/gamestate.lua`** — references the `love` global; won't run in
  FBNeo. Use `batteries/state_machine.lua` for scene/mode FSMs instead.

## Overlaps RxLua — do NOT wire into the reactive state bus

`hump/signal`, `knife/event`, and `batteries/pubsub` are bare event
emitters that duplicate what RxLua already does — and they lack
value-holding, history buffering, and `combineLatest`, which the tracker /
delta layer depends on. Fine for one-off UI/event needs; not a replacement
for the reactive layer.

## Time-based caveat

Any timer/tween lib (`flux`, `tick`, `hump.timer`, `knife.timer`) assumes a
wall-clock delta. Under FBNeo frameskip/turbo, drive them from a **frame or
tick count**, never `os.clock`.

Upstream test/spec directories were stripped when vendoring.
