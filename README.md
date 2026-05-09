# PLAN-BNG — Amiga Boing Ball

A 320×200 16-color real-time port of the classic Amiga "Boing!" ball demo
for **Plantronics ColorPlus** machines — Schneider EuroPC, Schneider EuroPC II,
Amstrad PC1640 (and any other PC with a Plantronics-compatible CGA adapter).

By **Retro Erik** — [YouTube: Retro Hardware and Software](https://www.youtube.com/@RetroErik)

![Platform](https://img.shields.io/badge/Platform-Plantronics%20ColorPlus-blue)
![Also](https://img.shields.io/badge/Also-Tandy%201000%20%2F%20PCjr-yellow)
![CPU](https://img.shields.io/badge/CPU-8086%2F8088-orange)
![License](https://img.shields.io/badge/License-MIT-green)

## About

PLAN-BNG renders the Amiga "Boing!" ball — including the spin, the gravity
bounce, and the famous PC-speaker "boing" — on a stock 8088 in **320×200×16**
colors using the Plantronics ColorPlus two-plane VRAM layout. There is no
hardware sprite, no Copper, no blitter; every visible pixel is computed and
written by the CPU each frame.

A second build target (`-DTANDY`) produces a Tandy 1000 / PCjr mode 9 binary
intended for DOSBox testing — the demo was originally developed against
Tandy because that mode emulates faithfully in DOSBox, then ported to the
real Plantronics two-plane layout once geometry and color encoding were
correct. Later, **86Box** turned out to provide accurate Plantronics
ColorPlus emulation as well, so today both targets can be tested without
hardware on hand.

PLAN-BNG has been verified on a real **Schneider EuroPC** (the GIF in the
gallery below is a direct video capture of the EuroPC monitor output, not
an emulator screenshot) and cross-checked in 86Box.

> **Not yet tested on a real Amstrad PC1640.** The PC1640 path (the extra
> `3D8h` / `3DBh` unlock pokes shared with the rest of the Plantronics
> family) is included on the basis of the Sierra `PCPLUS.DRV` reference and
> 86Box behaviour, but has not been confirmed on physical PC1640 hardware.
> Reports from PC1640 owners are very welcome.

> **Capture chain.** EuroPC TTL RGBI → [MCE2VGA / MCE2HDMI](https://www.serdashop.com/)
> from Serdashop → Elgato 4K S capture card → MP4 → animated GIF.

## Real EuroPC hardware

<p>
<em>PLAN-BNG running on a real Schneider EuroPC (TTL RGBI output).</em><br>
<img src="Screenshots/PLAN-BNG.gif" width="60%" alt="PLAN-BNG running on real EuroPC">
</p>

A higher-quality video capture is available at
[Screenshots/PLAN-BNG.mp4](Screenshots/PLAN-BNG.mp4).

## 86Box reference

<p>
<em>PLAN-BNG in 86Box — Generic XT machine + ColorPlus ISA video card.</em><br>
<img src="Screenshots/plan-bng%20from%2086box.png" width="60%" alt="PLAN-BNG running in 86Box (ColorPlus)">
</p>

## Controls

| Key | Action |
|---|---|
| **ESC** | Exit (restores original video mode) |
| **SPACE** | Toggle grid background |
| **S** | Toggle vertical-retrace sync |
| **D** | Toggle motion trail |

## How Plantronics 320×200×16 works

Two 16 KB planes share segment `B800h`. The standard plane (offset `0000h`)
holds the **R+G** bits of each pixel; the extended plane (offset `4000h`)
holds the **I+B** bits. Both planes use the normal CGA interlace (even rows
at offset `0000h`, odd rows at `+2000h`) and pack 4 pixels per byte, 2 bits
per pixel. To enable the second plane the code unlocks the Plantronics mode
register at port `3DDh` (and on PC1640 also pokes `3D8h` and `3DBh`). On
EuroPC the extra writes are harmless, so a single binary works on both
machines.

| Plane | VRAM range | Bits | Encoding (per pixel) |
|-------|-----------|------|----------------------|
| 0 (standard) | `B800:0000`–`B800:3FFF` | R, G | `(R << 1) \| G` |
| 1 (extended) | `B800:4000`–`B800:7FFF` | I, B | `((color >> 2) & 2) \| (color & 1)` |

To draw a single visible pixel, two bytes 0x4000 apart must be touched. To
draw the ball, this demo pre-shifts the 2-bit colour fields into their final
positions in per-pixel-position LUTs (`ball_rg_p0..3`, `ball_ib_p0..3`) and
accumulates 4 pixels into one RG byte and one IB byte before writing to
VRAM.

## Tandy mode 9 vs Plantronics ColorPlus

Both modes give 320×200 with 16 simultaneous colors from the standard CGA
IRGB palette, but the way bits reach the screen is completely different.
That is the entire reason this source has `%ifdef TANDY` paths — geometry,
bounce, sphere LUTs, and timing are shared; only the byte encoding changes.

| Aspect | Tandy 1000 / PCjr mode 9 | Plantronics ColorPlus |
|---|---|---|
| **Resolution** | 320×200 | 320×200 |
| **Colors on screen** | 16 simultaneous | 16 simultaneous |
| **Palette** | CGA IRGB, **remappable** via PCjr/Tandy palette regs (BIOS `INT 10h AH=10h`) | CGA IRGB, **hardwired** to the standard 16 colors |
| **Bits per pixel** | 4 bpp (one nibble per pixel) | 2 bpp per *plane*, 2 planes → 4 effective bpp |
| **VRAM size** | 32 KB | 32 KB |
| **VRAM segment** | `B800h` | `B800h` |
| **Memory layout** | Single plane, 4 bpp packed (high nibble = left). 4-bank scanline interleave: bank = `row & 3`, base = `bank × 0x2000`, intra-bank offset = `(row/4) × 160`. 160 bytes/row. | Two parallel planes (RG / IB), 80 bytes/row each, classic CGA even/odd-row interlace inside each plane. |
| **Pixel encoding** | IRGB nibble of color, written to the correct nibble of one byte | Color split across two bytes 0x4000 apart |
| **Mode enable** | BIOS-standard: `INT 10h AX=0009h` | Hardware port sequence — read `3D8h` twice (PC1640 unlock), `OUT 3DBh, 40h`, `OUT 3DDh, 10h`, `OUT 3D9h, 0` |
| **CGA backward compat** | None — Tandy/PCjr-only mode | Full — extended plane disabled = ordinary CGA mode 4 |
| **Hardware** | Tandy 1000 (TX/SX/HX/RL/SL/TL with ≥32 KB VRAM), IBM PCjr w/ 64 KB sidecar | Plantronics ColorPlus ISA cards, Amstrad PC1640 IGA, Schneider EuroPC |
| **DOSBox** | Solid (`machine=tandy`) | Unreliable for the extended plane |
| **86Box** | Solid (Tandy 1000 machine type) | Solid with **Generic XT + ColorPlus ISA card** |

## How this differs from the original Amiga "Boing!" demo (1984)

The original Amiga "Boing!" demo by Dale Luck and R.J. Mical at the 1984
CES is famous because it looked like real-time 3D rendering on a machine
that absolutely could not afford to render 3D in real time. It didn't —
it cheated brilliantly:

| Trick | Original Amiga Boing | This Plantronics / Tandy port |
|---|---|---|
| **Ball "rotation"** | Two pre-shaded ball bitmaps drawn once into off-screen bitplanes. Rotation faked by **scrolling the bitplane horizontally and switching the bitplane palette per frame** via the Copper. Zero rendering per frame. | The ball is **rasterized from scratch every frame** with a sphere LUT (`sphere_angle`, `span_half`, `recip_R`) and incremental rotation accumulators (`rx_acc`/`ry_acc`). |
| **Color cycling** | Copper changed two ball-color registers each frame, making the checker pattern appear to spin. Bitmap itself never moved. | Each pixel's checker parity is computed live from longitude+latitude, then OR'd into a 2-plane (or Tandy 4-bank) byte accumulator. Rotation is a real angle increment per frame. |
| **Bouncing** | A simple Y offset applied via Copper-driven sprite/bitplane positioning — essentially a hardware `BPLxPT` change per scanline. Free. | Half-sine `bounce_table` LUT (64 entries) sets `ball_y` each frame; the entire ball is redrawn at the new Y. No hardware sprite, no scroll register. |
| **Background grid** | Static playfield bitplane drawn once. Hardware dual-playfield mode let it sit behind the ball with no per-frame work. | Pre-rendered into an off-screen 32 KB grid buffer at startup (`prerender_grid`), then copied into the back buffer each frame as the "clear" pass. |
| **Shadow** | Second sprite/bitplane offset and recolored. Hardware compositing did the rest. | Not implemented (yet). |
| **Sound (the famous "boing")** | Played through Paula's DMA channels at the moment of impact, triggered by Copper. | PC speaker via `play_boing` — short 8253 channel-2 tone at the bounce frame. |
| **CPU load** | The 68000 was almost idle. The Copper, Blitter, and Denise/Agnus did virtually all visible work. | The 8088 in the EuroPC / PC1640 does **everything** in software — no DMA copro, no sprites, no playfield scroll. Every visible pixel is a `MOV [es:bx], al`. |

So the Amiga demo is a beautiful **hardware composition trick**; this port
is a small **software 3D rasterizer** that happens to look the same.

### Demoscene-style optimizations actually used here

To keep it usable on a stock 8088, the inner ball loop borrows a handful of
well-worn demoscene tricks rather than going for arithmetic purity:

- **Sphere LUTs** — `sphere_angle[r]`, `span_half[r]`, and `recip_R[r]`
  pre-bake the trigonometry. No `MUL`/`DIV` per pixel — the only multiply
  in the longitude path uses the precomputed `1/r` reciprocal.
- **Incremental rotation accumulators** — `rx_acc`/`ry_acc` step by
  ±237 / ±96 per pixel (cosine and sine of one tilt angle, scaled).
  Per-pixel rotation costs an `ADD` + `SUB`, no `IMUL`.
- **Half-sine bounce LUT** — gravity is a 64-entry table read; no physics
  step, no overshoot correction.
- **Dual-plane writes packed 4-up** — the Plantronics path accumulates 4
  pixels into one RG byte and one IB byte (`DH` + `[ib_acc]`) before
  touching VRAM, so each visible pixel costs ~¼ of a memory cycle instead
  of one.
- **Per-pixel-position color tables** (`ball_rg_p0..3`, `ball_ib_p0..3`) —
  the 2-bit field is pre-shifted into its final bit position; no runtime
  `SHL` chain inside the hot loop.
- **Scanline clipping by precomputed span** — `span_half[r]` gives the
  exact horizontal extent of the sphere at each row, so the X loop walks
  only the visible interval, not the full 320-pixel width.
- **Off-screen back buffer + bulk `REP MOVSW` flip** — full 32 KB blit
  instead of dirty-rectangle bookkeeping; on 8088 the copy is
  bandwidth-bound either way.
- **Conditional assembly for two video targets** — same source, two byte
  encodings (Plantronics two-plane vs Tandy 4-bank nibble), selected by
  `%ifdef TANDY`. No runtime branching in the hot loop.

What's deliberately **not** here: no self-modifying inner loop, no fixed
function tables for whole scanline spans, no precomputed sphere bitmap
atlas. Those would all be faster, but they'd also push the demo past the
"raw real-time renderer" character that makes it interesting on this class
of hardware.

## Building

The default VS Code build task is **Build & Run Tandy (DOSBox)** (Ctrl+Shift+B).

Manual builds (NASM):

```cmd
:: Plantronics (ColorPlus / PC1640 / EuroPC):
nasm -f bin PLAN-BNG.asm -o bin\PLAN-BNG.COM -l bin\PLAN-BNG.lst

:: Tandy 1000 / PCjr (BIOS mode 9), for DOSBox testing:
nasm -f bin -DTANDY PLAN-BNG.asm -o bin\tandy\PLAN-BNG.COM -l bin\tandy\PLAN-BNG.lst
```

| Target | Binary | Notes |
|---|---|---|
| Plantronics ColorPlus | `bin\PLAN-BNG.COM` | Real Amstrad PC1640 / EuroPC / 86Box (ColorPlus) |
| Tandy 1000 / PCjr | `bin\tandy\PLAN-BNG.COM` | DOSBox `machine=tandy`, real Tandy 1000 ≥32 KB |

## Running

- **86Box (Plantronics)** — configure a **Generic XT** machine with the
  **ColorPlus** ISA video card, then run `PLAN-BNG.COM`. (86Box's "EuroPC"
  machine type currently doesn't boot with the ColorPlus video card
  selected, so the generic XT class is the working setup.)
- **DOSBox (Tandy)** — `Ctrl+Shift+B` → builds and launches via the bundled
  `dosbox-tandy.conf`.
- **Real hardware (EuroPC 1, Amstrad PC1640)** — copy `bin\PLAN-BNG.COM` to a
  floppy or XT-IDE drive and run from the DOS prompt.

## License

MIT — see [LICENSE](LICENSE).

## Credits

Geometry and ball geometry derived from the Amiga Boing Ball CGA
reproduction in `CGABoing.asm`; inner-loop optimization patterns from
the PC1 hidden-mode port `PC1-Boing.asm`.
