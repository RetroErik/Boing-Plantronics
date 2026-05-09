# Boing Ball — Plantronics ColorPlus / Tandy

A 320×200×16-color port of the classic Amiga Boing Ball demo for the
Plantronics ColorPlus video adapter (and Plantronics-compatible machines like
the Amstrad PC1640 and Schneider EuroPC), with an optional Tandy 1000 / PCjr
build path for easy emulation in DOSBox.

![PLAN-BNG running on 86Box (Plantronics ColorPlus)](Screenshots/plan-bng%20from%2086box.png)

## Hardware preview (real EuroPC 1)

The build was tested on real hardware — a Schneider EuroPC 1 — and runs as
expected:

![EuroPC 1 hardware capture](Screenshots/PLAN-BNG.gif)

A higher-quality video capture is available at
[Screenshots/PLAN-BNG.mp4](Screenshots/PLAN-BNG.mp4).

## Why two build paths?

Plantronics ColorPlus emulation in standard DOSBox is unreliable for the
extended-plane writes this demo depends on. To shorten the iteration loop,
the demo was first developed against **Tandy 1000 mode 9 (320×200×16)**,
which DOSBox emulates faithfully. Once geometry, motion, and color encoding
were correct on Tandy, the same source was conditionally compiled for the
real Plantronics two-plane VRAM layout.

Later, **86Box** turned out to provide accurate Plantronics ColorPlus
emulation, so the Plantronics build can now be tested without real hardware
as well. Both targets share one source file: [PLAN-BNG.asm](PLAN-BNG.asm).

## Tandy mode 9 vs Plantronics ColorPlus — what's actually different?

Both modes give 320×200 with 16 simultaneous colors from the standard CGA
IRGB palette, but the way bits reach the screen is completely different.
That's the entire reason this source has `%ifdef TANDY` paths — geometry,
bounce, sphere LUTs, and timing are shared; only the byte encoding changes.

| Aspect                 | Tandy 1000 / PCjr mode 9                                                                                                                                              | Plantronics ColorPlus                                                                                                                                              |
| ---------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **Resolution**         | 320×200                                                                                                                                                               | 320×200                                                                                                                                                            |
| **Colors on screen**   | 16 simultaneous                                                                                                                                                       | 16 simultaneous                                                                                                                                                    |
| **Palette**            | CGA IRGB, **remappable** — 16 entries can be reassigned to any of the 16 IRGB colors via PCjr/Tandy palette regs (BIOS `INT 10h AH=10h`)                              | CGA IRGB, **hardwired** — exactly the standard 16 colors in their fixed positions                                                                                  |
| **Bits per pixel**     | 4 bpp (one nibble per pixel)                                                                                                                                          | 2 bpp per *plane*, 2 planes → 4 effective bpp                                                                                                                       |
| **VRAM size**          | 32 KB                                                                                                                                                                 | 32 KB                                                                                                                                                              |
| **VRAM segment**       | B800h                                                                                                                                                                 | B800h                                                                                                                                                              |
| **Memory layout**      | Single plane, 4 bpp packed (high nibble = left pixel, low = right). **4-bank scanline interleave**: bank = `row & 3`, base = `bank × 0x2000`, intra-bank offset = `(row/4) × 160`. 160 bytes/row. | Two parallel planes. **Standard plane** (RG bits) at B800:0000–3FFF; **extended plane** (IB bits) at B800:4000–7FFF. Each plane: 4 px/byte, 80 bytes/row, classic CGA even/odd-row interlace (even at +0000, odd at +2000). |
| **Pixel encoding**     | The IRGB nibble of the color, written to the correct nibble of one byte                                                                                                | Color split across two bytes 0x4000 apart: standard byte holds `(color>>1) & 3` per pixel (R,G); extended byte holds `((color>>2)&2) \| (color&1)` per pixel (I,B) |
| **Mode enable**        | BIOS-standard: `INT 10h AX=0009h`                                                                                                                                     | Hardware port sequence (no BIOS support). On Amstrad PC1640 / EuroPC: read `3D8h` twice (PC1640 unlock), `OUT 3DBh, 40h`, `OUT 3DDh, 10h` (enable extended plane), `OUT 3D9h, 0` (border off) |
| **Standard CGA compat**| None — Tandy/PCjr-only mode                                                                                                                                           | Full backward compatibility — with the extended plane disabled, the standard plane behaves exactly like CGA mode 4                                                 |
| **Hardware**           | Tandy 1000 (TX/SX/HX/RL/SL/TL with ≥32 KB video RAM), IBM PCjr with 64 KB sidecar                                                                                     | Plantronics ColorPlus ISA cards, Amstrad PC1640 (built-in IGA), Schneider EuroPC                                                                                   |
| **DOSBox emulation**   | Solid (`machine=tandy`)                                                                                                                                               | Unreliable for the extended plane — the reason this demo was developed against Tandy first                                                                         |
| **86Box emulation**    | Solid (Tandy 1000 machine type)                                                                                                                                       | Solid with **Generic XT + ColorPlus ISA card** (`EuroPC` + ColorPlus currently won't boot)                                                                         |
| **Per-frame cost on 8088** | One byte write per 2 pixels; nibble masking for partial writes; 4-way bank lookup                                                                                 | One byte write per 4 pixels — but **two** writes (one per plane). Net throughput similar to Tandy, with more setup per byte                                         |

In this demo, that difference shows up as one extra accumulator: the
Plantronics inner loop carries `DH` (RG plane) **and** `[ib_acc]` (IB plane)
through the 4-pixel pack, while the Tandy path carries one accumulator
plus a second-byte pair for the next two pixels.

## Building

The default VS Code build task is **Build & Run Tandy (DOSBox)** (Ctrl+Shift+B).

Manual builds:

```cmd
:: Plantronics (ColorPlus / PC1640 / EuroPC):
nasm -f bin PLAN-BNG.asm -o bin\PLAN-BNG.COM -l bin\PLAN-BNG.lst

:: Tandy 1000 / PCjr (BIOS mode 9), for DOSBox testing:
nasm -f bin -DTANDY PLAN-BNG.asm -o bin\tandy\PLAN-BNG.COM -l bin\tandy\PLAN-BNG.lst
```

Output:

| Target               | Binary                       | Notes                                         |
| -------------------- | ---------------------------- | --------------------------------------------- |
| Plantronics ColorPlus | `bin\PLAN-BNG.COM`          | Real Amstrad PC1640 / EuroPC / 86Box (Colorplus) |
| Tandy 1000 / PCjr    | `bin\tandy\PLAN-BNG.COM`    | DOSBox `machine=tandy`, real Tandy 1000 ≥32KB |

## Running

- **86Box (Plantronics)**: configure a **Generic XT** machine with the
  **ColorPlus** ISA video card, then run `PLAN-BNG.COM`. (Note: 86Box's
  "EuroPC" machine type currently doesn't boot with the ColorPlus video
  card selected, so the generic XT class is the working setup.)
- **DOSBox (Tandy)**: `Ctrl+Shift+B` → builds and launches via the bundled
  `dosbox-tandy.conf`.
- **Real hardware (EuroPC 1, Amstrad PC1640)**: copy `bin\PLAN-BNG.COM` to a floppy
  or XT-IDE drive and run from DOS prompt.

## Controls

- **ESC** — exit (restores original video mode)
- **SPACE** — toggle grid background
- **S** — toggle vertical-retrace sync
- **D** — toggle motion trail

## How this differs from the original Amiga Boing demo (1984)

The original Amiga "Boing!" demo by Dale Luck and R.J. Mical at the 1984
CES is famous because it looked like real-time 3D rendering on a machine
that absolutely could not afford to render 3D in real time. It didn't —
it cheated brilliantly:

| Trick                              | Original Amiga Boing                                                                                                                                                            | This Plantronics/Tandy port                                                                                                                                |
| ---------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Ball "rotation"**                | Two pre-shaded ball bitmaps were drawn once into off-screen bitplanes. Rotation was faked by **scrolling the bitplane horizontally and switching the bitplane palette per frame** via the Copper. Zero rendering per frame. | The ball is **rasterized from scratch every frame** with a sphere LUT (`sphere_angle`, `span_half`, `recip_R`) and incremental rotation accumulators (`rx_acc`/`ry_acc`).  |
| **Color cycling**                  | The Copper changed the two ball-color registers each frame, making the checker pattern appear to spin. The bitmap itself never moved relative to itself.                       | Each pixel's checker parity is computed live from longitude+latitude, then OR'd into a 2-plane (or Tandy 4-bank) byte accumulator. Rotation is a real angle increment per frame. |
| **Bouncing**                       | A simple Y offset applied via Copper-driven sprite/bitplane positioning — essentially a hardware `BPLxPT` change per scanline. Free.                                            | Half-sine `bounce_table` LUT (64 entries) sets `ball_y` each frame; the entire ball is redrawn at the new Y. No hardware sprite, no scroll register.       |
| **Background grid**                | A static playfield bitplane drawn once. Hardware dual-playfield mode let it sit behind the ball with no per-frame work.                                                          | Pre-rendered into an off-screen 32 KB grid buffer at startup (`prerender_grid`), then copied into the back buffer each frame as the "clear" pass.          |
| **Shadow**                         | A second sprite/bitplane offset and recolored. Hardware compositing did the rest.                                                                                              | Not implemented (yet).                                                                                                                                     |
| **Sound (the famous "boing")**     | Played through Paula's DMA channels at the moment of impact, triggered by Copper.                                                                                              | PC speaker via `play_boing` — short 8253 channel-2 tone at the bounce frame.                                                                               |
| **CPU load**                       | The 68000 was almost idle. The Copper, Blitter, and Denise/Agnus did virtually all visible work.                                                                                | The 8088 in the EuroPC / PC1640 does **everything** in software — no DMA copro, no sprites, no playfield scroll. Every visible pixel is a `MOV [es:bx], al`. |

So the Amiga demo is a beautiful **hardware composition trick**; this port
is a small **software 3D rasterizer** that happens to look the same.

### Demoscene-style optimizations actually used here

To keep it usable on a stock 8088, the inner ball loop borrows a handful
of well-worn demoscene tricks rather than going for arithmetic purity:

- **Sphere LUTs** — `sphere_angle[r]`, `span_half[r]`, and `recip_R[r]`
  pre-bake the trigonometry. No `MUL`/`DIV` per pixel — the only multiply
  in the longitude path uses the precomputed `1/r` reciprocal.
- **Incremental rotation accumulators** — `rx_acc`/`ry_acc` step by
  ±237 / ±96 per pixel (cosine and sine of one tilt angle, scaled).
  Per-pixel rotation costs an `ADD` + `SUB`, no `IMUL`.
- **Half-sine bounce LUT** — gravity is a 64-entry table read; no physics
  step, no overshoot correction.
- **Dual-buffer plane writes packed 4-up** — the Plantronics path
  accumulates 4 pixels into one RG byte and one IB byte (`DH` + `[ib_acc]`)
  before touching VRAM, so each visible pixel costs ~¼ of a memory cycle
  instead of one.
- **Per-pixel-position color tables** (`ball_rg_p0..3`, `ball_ib_p0..3`) —
  the 2-bit field is pre-shifted into its final bit position; no runtime
  `SHL` chain inside the hot loop.
- **Scanline clipping by precomputed span** — `span_half[r]` gives the
  exact horizontal extent of the sphere at each row, so the X loop walks
  only the visible interval, not the full 320-pixel width.
- **Off-screen back buffer + bulk `REP MOVSW` flip** — full 32 KB blit
  instead of dirty-rectangle bookkeeping; simpler and on 8088 the copy
  is bandwidth-bound either way.
- **Conditional assembly for two video targets** — same source, two byte
  encodings (Plantronics two-plane vs Tandy 4-bank nibble), selected by
  `%ifdef TANDY`. No runtime branching in the hot loop.

What's deliberately **not** here: no self-modifying inner loop, no fixed
function tables for whole scanline spans, no precomputed sphere bitmap
atlas. Those would all be faster, but they'd also push the demo past the
"raw real-time renderer" character that makes it interesting on this class
of hardware.
