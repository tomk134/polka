# Polka (native)

Polka is a continuation of the VODKA project, taken one step further: instead of a translation layer that runs the console
build of the game, this branch is a native Windows port. The game's own code runs as a Windows program and draws straight on
Direct3D 12 through a renderer written for it, with the PC features built in.

It carries on what VODKA and Polka had (the settings menu, the speed panel, the keys, Reflex and Frame Warp, the tree distance fix)
and is built on the native work of Suspect and Darner.

Latest release: [Polka native v1.0.0](https://github.com/tomk134/polka/releases/tag/v1.0.0-native).

**No game files are in this repository, and none are in any release.** You need your own copy of the game (console build 1.0.2.1).

## What is in it

- Native Direct3D 12 renderer: the game's draws, shaders and ray structures go to the card directly.
- NVIDIA DLSS (DLAA and upscaling), Ray Reconstruction, DLSS frame generation up to 4x, Reflex and Frame Warp.
- VODKA's settings menu (F10), speed panel (F9: off, compact, full) and notices (F11 dismisses one), under Polka's name.
  The full speed panel also says how the picture is made (resolution, DLAA or upscaling, Ray Reconstruction, frame generation, Reflex)
  and how the card's memory stands.
- Trees and plants drawn three times as far, so they do not pop in.
- Mouse and keyboard, Xbox and PlayStation controllers.

## State

- **NVIDIA RTX cards only.** Nothing here was written or tried for AMD or Intel cards.
- Tried on one PC only (Ryzen 7 9800X3D, RTX 5070 Ti, Windows 11). Expect rough edges on anything else.
- The question box, the text box, the menus on the settings' bottom bar and the achievements page still have the older look.
- DLSS upscaling (Quality) crashed once in NVIDIA's driver about a minute into a session; native DLAA has run for longer without that.

## Building

Rust (the toolchain in `native/`), Windows 11, an NVIDIA RTX card.

```
cd native
cargo build --release -p darner-native
```

That makes `darner_native.dll` and `darner-native.exe` in `native/target/release`.

The shader pack (`render.pack`, with `render.pipelines` beside it) holds the game's programs in PC form. They are content of the
game, so nobody can hand them to you: each PC makes its own from its owner's game files. `native/docs/MAKING_THE_PACK.md` says how.

## Starting

Make a folder with:

```
Polka.cmd            (from launcher/)
launch.ps1           (from launcher/)
bin\darner_native.dll
bin\darner-native.exe
bin\render.pack
bin\render.pipelines
bin\D3D12\D3D12Core.dll      (Microsoft's Agility SDK)
dlss\                        (optional: NVIDIA's DLSS files)
streamline\                  (optional: NVIDIA Streamline)
```

Start `Polka.cmd`. The first time it asks for the folder of your copy of the game and remembers it. `Polka.cmd -Prepare` only
compiles the shaders; `Polka.cmd -NoFG` starts without frame generation.

## Keys

| Key | What |
|---|---|
| F9 | speed panel: off, compact, full |
| F10 | settings |
| F11 | dismiss a notice |
| F5 | on-foot controls for a moment |
| F6 | lock or free the cursor |
| F7 | switch views |
| F8 | vehicle camera auto-centre |
| [ and ] | aim sensitivity |

## Credits and licence

GPL-3.0-or-later (see `LICENSE`). Polka stands on the work of these projects, whose code is used here under the same licence:

- **VODKA** (skuza and contributors): the layer Polka began as, its menu and panels (`native/crates/darner-overlay` comes from
  VODKA's `larp-overlay`), Reflex and Frame Warp work, the tree fix.
- **Suspect** (DKSus17): the base this native port was made from.
- **Darner** (TrustNo1): the native engine and renderer.
- **Tequila** (recompdev), **Coroq** (InternalEXE), **Fidelity**, **Nerr**, **Hustler** and **CoinTosser**: fixes and renderer
  work taken from each; the files say where.
- **Beer / larp-more-better**: the Ray Reconstruction hand-off ideas.

The older, VODKA-based Polka is on the `main` branch.
