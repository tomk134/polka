# Polka

Polka is a native Windows port of the game. The game's own code runs as a Windows program and draws straight on Direct3D 12
through a renderer written for it. There is no translation layer in between.

Release candidate: [Polka v1.1.8-rc5](https://github.com/tomk134/polka/releases/tag/v1.1.8-rc5-native) (not everything in it has been run yet). Latest full release: [Polka v1.1.7](https://github.com/tomk134/polka/releases/tag/v1.1.7-native).

Community: [Fluxer](https://fluxer.gg/9Ef1mNl0).

**No game files are in this repository, and none are in any release.** You need your own copy of the game (console build 1.0.2.1).

## What is in it

- Native Direct3D 12 renderer: the game's draws, shaders and ray structures go to the card directly.
- NVIDIA DLSS (DLAA and upscaling), Ray Reconstruction, DLSS frame generation up to 4x, Reflex and Frame Warp.
- Settings menu (F10), speed panel (F9: off, compact, full) and notices (F11 dismisses one).
  The full speed panel also says how the picture is made (resolution, DLAA or upscaling, Ray Reconstruction, frame generation, Reflex)
  and how the card's memory stands.
- Trees and plants drawn three times as far, so they do not pop in.
- Raw reflections for Ray Reconstruction: a ray for every pixel, mirrored light as bright as the engine makes it, and glass.
- Mouse and keyboard, Xbox and PlayStation controllers.

## State

- **NVIDIA RTX cards only.** Nothing here was written or tried for AMD or Intel cards.
- Tried on one PC only (Ryzen 7 9800X3D, RTX 5070 Ti, Windows 11). Expect rough edges on anything else.
- The launcher is new. Its pages for mods, the benchmark and the PC checks come from VODKA's launcher and have not all been gone
  through for this port yet.
- Making the shader pack and the first start were tried on one PC.

## Starting

Unpack the release into a folder of its own and start `Polka.exe`. That is the launcher. It needs nothing else beside it but your
copy of the game:

1. It asks for the folder of your copy of the game.
2. It downloads Microsoft's Direct3D library and NVIDIA's DLSS file from their own pages (System, Runtimes shows them; Streamline for
   frame generation is installed from there too).
3. **Prepare shaders** makes the shader pack from your game files (once, a few minutes) and compiles the pipelines, with a bar that says
   how far it is. **Play** does the same on its own if you skip that.
4. **Play** starts the game.

Settings, the console quality (Series S, Series X, PS5 Pro), saves (with import from another install), key bindings and logs are all
pages of the launcher. Settings, saves and caches go to `%APPDATA%\app.polka.launcher` unless you choose other folders
(Settings, Launcher, Folders).

What is in the release:

```
Polka.exe                the launcher
polka-core.exe           what the launcher starts: makes the pack and the game's Windows program, starts the game
bin\darner_native.dll    the port
bin\darner-native.exe    makes the game's Windows program from your copy
bin\make-pack.exe        makes the shader pack from your copy
```

The shader pack holds the game's programs in PC form. They are content of the game, so nobody can hand them to you: each PC makes
its own from its owner's game files. `native/docs/MAKING_THE_PACK.md` says how it is made.

## Building

Rust (the toolchain in `native/`), Node.js, Windows 11, an NVIDIA RTX card.

```
cd native
cargo build --release -p darner-native -p darner-pack

cd ../launcher
npm install
npx tauri build --no-bundle
```

The first makes `darner_native.dll`, `darner-native.exe`, `polka-core.exe` and `make-pack.exe` in `native/target/release`; the second
makes the launcher (`polka-launcher.exe`, which the release calls `Polka.exe`).

## Developer overrides

Put a file named `overrides.ini` beside your `settings.ini`, a line for each switch:

```
[overrides]
POLKA_LIGHT = "off"
POLKA_RAYS_ON_SCREEN = "1"
POLKA_OWN_RAYS = "0"
```

Each line counts as if the game had been started with that variable; the log lists them. Only names that begin with `POLKA_` or `DARNER_`
are taken. `POLKA_LIGHT=off`: bounced light as the game has it. `POLKA_LIGHT=crisp`: the faster bounced light at any render size (below
1080 rows it is the game's own by itself). `POLKA_SHADOW_REACH=20`: the sun's sharp shadows reach 20 m further, and are coarser near you.
`POLKA_RAW_FROM_1080=1`: raw reflections only when the picture is drawn with 1080 rows or more (below that the game's own filters stay).
`POLKA_RAW_FINEST=0`: the game's reflection quality stays as it is while raw reflections are on (they hold it at Ultra, which costs the card more).
`POLKA_KEEP_RAYS=0`: while reflections are raw the game deals their rays out by its own budget again (fewer rays, faster, reflections
can come and go). `POLKA_RR_SPECULAR_MOTION=1`: Ray Reconstruction is told again how mirrored things moved (off since rc3: grain on glass
and metal while moving). `POLKA_PATH_TRACING=1`: the first step of path traced light after VIPT: the game's passes it needs are looked for and written in the
log; nothing is drawn with them yet. `POLKA_PINS_FOLLOW=1`: markers pinned to the world go along with it in generated pictures (texts on the screen may stand double).
`POLKA_RAYS_ON_SCREEN=1`: reflections look in the picture first (a little faster, worse mirrors). `POLKA_OWN_RAYS=0`: glass and water without
the pass that gives each point its own ray. `POLKA_RR_TRIAL=1`: for finding faults: every six seconds one part of what is done for mirrored
light is left out, and the log says which.

## Keys

| Key | What |
|---|---|
| F9 | speed panel: off, compact, full |
| F10 | settings |
| F11 | dismiss a notice |
| F12 | raw reflections on and off |
| F5 | on-foot controls for a moment |
| F6 | lock or free the cursor |
| F7 | switch views |
| F8 | vehicle camera auto-centre |
| [ and ] | aim sensitivity |

## Team

- **tomk134**: lead developer.
- **GASBOGAMES** ([GASBO-web](https://github.com/GASBO-web)): co-lead developer.

## Credits and licence

GPL-3.0-or-later (see `LICENSE`). Polka uses code from these projects under the same licence:

- **Suspect** (DKSus17): the base this port was made from.
- **Darner** (TrustNo1): the native engine and renderer.
- **VODKA** (skuza and contributors): the launcher (`launcher/`), the menu and panels (`native/crates/darner-overlay`), Reflex and
  Frame Warp work, the tree fix.
- **Tequila** (recompdev), **Coroq** (InternalEXE), **Fidelity**, **Nerr**, **Hustler** and **CoinTosser**: fixes and renderer
  work taken from each; the files say where.
- **LarpSandwich Native** (MochaMishu) and **Clyxly Native** (tikD1337): the driver's background threads kept off the game's cores,
  the profile build switch.
- **Beer / larp-more-better**: the Ray Reconstruction hand-off ideas.
- **VIPT** (noasden): the list of the game's lighting passes that the first step of path tracing looks for (`render/pt.rs`).
