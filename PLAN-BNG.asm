; ============================================================================
; Amiga Boing Ball Demo - Plantronics ColorPlus 320x200x16
; By Retro Erik - 2026 using VS Code with GitHub Copilot
;
; Direct port of CGABoing.asm + PC1Boing.asm to Plantronics ColorPlus.
; Targets: Schneider EuroPC / EuroPC II, Amstrad PC1640 (sw5=ON),
;          and any other Plantronics-compatible CGA adapter.
;
; Design choices:
;   - Resolution and grid/ball geometry come from CGABoing.asm
;     (320x200, ball radius 40, grid 62..257 - same as Plantronics).
;   - Inner ball-rendering loop uses PC1-Boing's incremental rotation
;     optimization (no per-pixel IMUL - only 2 IMULs per row of init).
;   - Plantronics two-plane VRAM encoding:
;       Standard plane (RG bits) at B800:0000 - B800:3FFF
;       Extended plane (IB bits) at B800:4000 - B800:7FFF
;       CGA-style interlace per plane: even rows at +0000, odd rows at +2000
;   - Ball uses colors 12 (light red) and 15 (white).
;     For both, RG = IB, so the same packed byte goes to both planes -
;     ball pixel writes touch two locations but share one computation.
;   - Grid uses color 13 (light magenta = Amiga purple). RG and IB differ,
;     so the slow per-pixel draw_pixel handles it (called once at startup).
;
; Controls: ESC = quit, SPACE = grid on/off,
;           S = vsync on/off, D = trail on/off
;
; Build (Plantronics, real hardware):
;   nasm -f bin PLAN-BNG.asm -o bin/PLAN-BNG.COM -l bin/PLAN-BNG.lst
;
; Build (Tandy/PCjr, for DOSBox testing with machine=tandy):
;   nasm -f bin -DTANDY PLAN-BNG.asm -o bin/tandy/PLAN-BNG.COM -l bin/tandy/PLAN-BNG.lst
;
; The Tandy build uses INT 10h mode 9 (320x200x16). VRAM is single-plane,
; 4 bits/pixel, 4-bank interleave (rows mod 4 -> banks at +0000/+2000/+4000/+6000).
; Same 16 colors and same grid/ball geometry as the Plantronics build.
;
; CPU TARGET: 8086/8088 only (no 80186 instructions).
; This binary must run on plain 8088 (EuroPC) and 8086-2 (PC1640).
; ============================================================================

[BITS 16]
CPU 8086
[ORG 0x0100]

; --- Screen geometry ---
SCREEN_WIDTH    equ 320
SCREEN_HEIGHT   equ 200
VRAM_SEG        equ 0xB800
ODD_BANK        equ 0x2000      ; Per-plane odd-row interlace offset
EXT_PLANE       equ 0x4000      ; Extended (IB) plane offset within B800

; --- Plantronics ports ---
PORT_MODE       equ 0x3D8
PORT_COLOR      equ 0x3D9
PORT_STATUS     equ 0x3DA
PORT_PLAN_EXT   equ 0x3DB
PORT_PLAN       equ 0x3DD

; --- Plantronics RGBI palette indices ---
COLOR_BG        equ 0           ; Black
COLOR_GRID      equ 13          ; Light Magenta (Amiga purple grid)
COLOR_RED       equ 12          ; Light Red (Amiga red)
COLOR_WHITE     equ 15          ; White

; --- Ball parameters (320-wide, from CGABoing) ---
BALL_RADIUS     equ 40
BALL_START_X    equ 160
BALL_GROUND_Y   equ 124
BOUNCE_HEIGHT   equ 55

; --- Grid layout (from CGABoing) ---
GRID_LEFT       equ 62
GRID_RIGHT      equ 257
WALL_COL_SP     equ 13
WALL_ROW_SP     equ 11
WALL_BOTTOM     equ 165
FLOOR_DEPTH     equ 25
FLOOR_LEFT      equ 8
FLOOR_RIGHT     equ 308
FLOOR_COL_SP    equ 20

; ============================================================================
; Entry Point
; ============================================================================
start:
    ; Move stack down so we can shrink resident memory and allocate two
    ; 32 KB buffers (won't fit alongside the 64 KB COM segment).
    cli
    mov sp, 0x4000              ; Stack top at 16 KB mark within COM segment
    sti

    ; Shrink resident memory to 16 KB (0x400 paragraphs)
    mov ah, 0x4A
    mov bx, 0x0400
    int 0x21
    jc .alloc_fail

    ; Allocate back buffer (32 KB = 0x800 paragraphs)
    mov ah, 0x48
    mov bx, 0x0800
    int 0x21
    jc .alloc_fail
    mov [buffer_seg], ax

    ; Allocate grid buffer
    mov ah, 0x48
    mov bx, 0x0800
    int 0x21
    jc .alloc_fail
    mov [grid_seg], ax

    ; Save current video mode for restore on exit
    mov ah, 0x0F
    int 0x10
    mov [saved_video_mode], al

    ; Set CGA mode 4 then unlock Plantronics extended plane
    call enable_plantronics

    ; Pre-render the grid into grid_seg (one-time)
    call prerender_grid

    ; Initial state
    mov word [ball_x], BALL_START_X
    mov word [ball_y], BALL_GROUND_Y - BOUNCE_HEIGHT
    mov word [ball_dx], 5
    mov word [frame], 0
    mov word [rotation], 0

    jmp main_loop

.alloc_fail:
    mov ax, 0x4C01
    int 0x21

; ============================================================================
; Main Loop
; ============================================================================
main_loop:
    cmp byte [trail_on], 0
    jne .skip_restore
    cmp byte [grid_on], 0
    je .clear_black
    call restore_grid
    jmp .bg_done
.clear_black:
    call clear_buffer
.bg_done:
.skip_restore:
    call calculate_bounce
    call draw_ball
    cmp byte [vsync_on], 0
    je .no_vsync
    call wait_vsync
.no_vsync:
    call flip_buffer

    inc word [frame]
    add word [rotation], 4

    mov ax, [ball_x]
    add ax, [ball_dx]
    mov [ball_x], ax

    cmp ax, BALL_RADIUS + 20
    jg .no_left
    mov word [ball_dx], 5
    call play_boing
.no_left:
    mov ax, [ball_x]
    cmp ax, SCREEN_WIDTH - BALL_RADIUS - 20
    jl .no_right
    mov word [ball_dx], -5
    call play_boing
.no_right:

    mov ah, 1
    int 0x16
    jz main_loop
    mov ah, 0
    int 0x16
    cmp al, 27
    je .do_exit
    cmp al, ' '
    jne .not_space
    xor byte [grid_on], 1
    jmp main_loop
.not_space:
    or al, 0x20
    cmp al, 's'
    jne .not_s
    xor byte [vsync_on], 1
    jmp main_loop
.not_s:
    cmp al, 'd'
    jne main_loop
    xor byte [trail_on], 1
    jmp main_loop

.do_exit:
    in al, 0x61
    and al, 0xFC
    out 0x61, al

    call disable_plantronics

    xor ah, ah
    mov al, [saved_video_mode]
    cmp al, 0
    jne .have_mode
    mov al, 0x03
.have_mode:
    int 0x10

    mov ax, 0x4C00
    int 0x21

; ============================================================================
; Video Mode Enable / Disable
;   Plantronics: portable PC1640 + EuroPC unlock sequence.
;   Tandy:       INT 10h mode 9 - BIOS handles everything.
; ============================================================================
enable_plantronics:
    push ax
    push dx

%ifdef TANDY
    mov ax, 0x0009              ; Tandy/PCjr 320x200x16
    int 0x10
%else
    mov ax, 0x0004              ; CGA mode 4 (320x200x4)
    int 0x10

    mov dx, PORT_MODE           ; Arm PC1640 IGA ext-mode reg (no-op EuroPC)
    in al, dx
    in al, dx

    mov dx, PORT_PLAN_EXT       ; PC1640: enable 6845-compat (no-op EuroPC)
    mov al, 0x40
    out dx, al

    mov dx, PORT_PLAN           ; Enable Plantronics extended plane
    mov al, 0x10
    out dx, al

    mov dx, PORT_COLOR          ; Border = black
    xor al, al
    out dx, al
%endif

    pop dx
    pop ax
    ret

disable_plantronics:
%ifndef TANDY
    push ax
    push dx
    mov dx, PORT_PLAN
    xor al, al
    out dx, al
    pop dx
    pop ax
%endif
    ret

; ============================================================================
; draw_pixel - write one 16-color pixel into ES buffer.
; SI = x (0-319), DI = y (0-199), CL = color (0-15).
; Pure 8086. Slow path - only used by prerender_grid.
;
; Plantronics: writes both planes (RG @ offset, IB @ offset+0x4000),
;              80 bytes/row, 4 pixels/byte, even/odd row interlace.
; Tandy mode 9: writes single nibble (high=even-x, low=odd-x), 160 bytes/row,
;               4-bank interleave (row & 3 -> bank * 0x2000).
; ============================================================================
draw_pixel:
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    mov bh, cl                  ; Stash color in BH (Tandy path uses CL directly)
    mov [pix_color], cl         ; Plantronics path: BH is clobbered by addr calc

%ifdef TANDY
    ; --- Tandy byte addr BX = (y/4)*160 + (y&3)*0x2000 + x/2 ---
    ; NOTE: keep color in CL - BH is destroyed by the address calc below.
    mov ax, di
    shr ax, 1
    shr ax, 1                   ; AX = y/4
    mov dx, 160
    mul dx                      ; DX:AX = (y/4)*160 (fits in AX)
    mov bx, di
    and bx, 3
    shl bx, 1
    add ax, [bank_offset + bx]  ; AX = row base
    mov bx, si
    shr bx, 1                   ; BX = x/2
    add bx, ax                  ; BX = byte address

    mov al, [es:bx]
    test si, 1
    jnz .tandy_low

    ; x even -> high nibble
    and al, 0x0F
    mov ah, cl
    shl ah, 1
    shl ah, 1
    shl ah, 1
    shl ah, 1
    or al, ah
    jmp .tandy_write
.tandy_low:
    ; x odd -> low nibble
    and al, 0xF0
    or al, cl
.tandy_write:
    mov [es:bx], al
%else
    ; --- Plane byte offset BX = (y/2)*80 + x/4 ( + ODD_BANK if y odd) ---
    mov ax, di
    shr ax, 1                   ; AX = y/2
    mov dx, ax
    shl ax, 1
    shl ax, 1
    shl ax, 1
    shl ax, 1
    shl ax, 1
    shl ax, 1                   ; AX = (y/2)*64
    shl dx, 1
    shl dx, 1
    shl dx, 1
    shl dx, 1                   ; DX = (y/2)*16
    add ax, dx                  ; AX = (y/2)*80
    test di, 1
    jz .even
    add ax, ODD_BANK
.even:
    mov bx, si
    shr bx, 1
    shr bx, 1                   ; BX = x/4
    add bx, ax                  ; BX = byte offset (standard plane)

    ; --- Shift count CH = 6 - 2*(x & 3) ---
    mov ax, si
    and al, 3
    mov cl, al
    shl cl, 1                   ; CL = 2*pos
    mov ch, 6
    sub ch, cl                  ; CH = 6 - 2*pos

    ; --- Clear mask DL = ~(3 << CH) ---
    mov dl, 3
    mov cl, ch
    jcxz .mask_done
.mask_shift:
    shl dl, 1
    dec cl
    jnz .mask_shift
.mask_done:
    not dl                      ; DL = AND mask (used for both planes)

    ; --- RG bits AH = ((color>>1) & 3) << CH ---
    mov ah, [pix_color]
    shr ah, 1
    and ah, 3
    mov cl, ch
    jcxz .rg_done
.rg_shift:
    shl ah, 1
    dec cl
    jnz .rg_shift
.rg_done:
    mov al, [es:bx]
    and al, dl
    or  al, ah
    mov [es:bx], al

    ; --- IB bits AH = (((color>>2) & 2) | (color & 1)) << CH ---
    mov ah, [pix_color]
    shr ah, 1
    shr ah, 1
    and ah, 2
    mov al, [pix_color]
    and al, 1
    or ah, al
    mov cl, ch
    jcxz .ib_done
.ib_shift:
    shl ah, 1
    dec cl
    jnz .ib_shift
.ib_done:
    add bx, EXT_PLANE
    mov al, [es:bx]
    and al, dl
    or  al, ah
    mov [es:bx], al
%endif

    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ============================================================================
; calculate_bounce - half-sine arc bounce table lookup
; ============================================================================
calculate_bounce:
    push ax
    push bx

    mov bx, [frame]
    shl bx, 1
    and bx, 0x7E
    mov ax, [bounce_table + bx]

    mov bx, BOUNCE_HEIGHT
    mul bx
    mov al, ah
    xor ah, ah

    mov bx, BALL_GROUND_Y
    sub bx, ax
    mov [ball_y], bx

    mov bx, [frame]
    and bx, 0x1F
    cmp bx, 0
    jne .no_boing
    call play_boing
.no_boing:
    pop bx
    pop ax
    ret

; ============================================================================
; draw_ball - sphere-mapped checker ball, ONE row per iy.
;
; Uses incremental rotation (rx_acc, ry_acc) advanced per pixel - no
; per-pixel IMUL. Ball uses colors 12/15 where RG bits == IB bits, so the
; same packed byte is written to both Plantronics planes.
; ============================================================================
draw_ball:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push bp
    push es

    mov ax, [buffer_seg]
    mov es, ax

    mov word [ball_iy], -BALL_RADIUS

.y_loop:
    mov bx, [ball_iy]
    test bx, bx
    jns .iy_pos
    neg bx
.iy_pos:
    cmp bx, BALL_RADIUS
    jg .next_y
    xor bh, bh
    mov al, [span_half + bx]
    test al, al
    jz .next_y
    xor ah, ah
    mov [span_w], ax

    ; Screen Y bounds check
    mov di, [ball_y]
    add di, [ball_iy]
    cmp di, 0
    jl .next_y
    cmp di, SCREEN_HEIGHT
    jge .next_y

%ifdef TANDY
    ; Tandy mode 9 row base = (y/4)*160 + (y&3)*0x2000
    mov ax, di
    shr ax, 1
    shr ax, 1                   ; AX = y/4
    mov bx, 160
    mul bx                      ; AX = (y/4)*160
    mov bx, di
    and bx, 3
    shl bx, 1
    add ax, [bank_offset + bx]
    mov [row_base], ax
%else
    ; Plane byte row base = (y/2)*80, odd rows +0x2000
    mov ax, di
    shr ax, 1
    mov bx, ax
    shl bx, 1
    shl bx, 1
    shl bx, 1
    shl bx, 1
    shl bx, 1
    shl bx, 1                   ; *64
    shl ax, 1
    shl ax, 1
    shl ax, 1
    shl ax, 1                   ; *16
    add bx, ax                  ; *80
    test di, 1
    jz .row_even
    add bx, ODD_BANK
.row_even:
    mov [row_base], bx
%endif

    ; Pre-compute tilt constants for this row
    mov ax, [ball_iy]
    mov bx, 237
    imul bx                     ; iy * 237
    mov [iy_cos], ax
    mov ax, [ball_iy]
    mov bx, 96
    imul bx                     ; iy * 96
    mov [iy_sin], ax

    ; Visible X range, clipped
    mov ax, [ball_x]
    mov bx, ax
    sub ax, [span_w]
    add bx, [span_w]
    cmp ax, 0
    jge .l_ok
    xor ax, ax
.l_ok:
    cmp bx, SCREEN_WIDTH - 1
    jle .r_ok
    mov bx, SCREEN_WIDTH - 1
.r_ok:
    cmp ax, bx
    jg .next_y
    mov [scan_left], ax
    mov [scan_right], bx

    ; Align scan start to 4-pixel byte boundary
    and ax, 0xFFFC
    mov si, ax                  ; SI = current screen x

    ; --- Initialize incremental rotation accumulators ---
    sub ax, [ball_x]            ; AX = ix_start (signed)
    mov bx, 237
    imul bx                     ; AX = ix_start*237
    add ax, [iy_sin]
    mov [rx_acc], ax
    mov ax, si
    sub ax, [ball_x]
    mov bx, -96
    imul bx
    add ax, [iy_cos]
    mov [ry_acc], ax

.byte_loop:
    cmp si, [scan_right]
    jg .next_y

%ifdef TANDY
    ; Tandy: byte_off = row_base + si/2 (160 bytes/row, 2 px/byte)
    mov ax, si
    shr ax, 1
    add ax, [row_base]
    mov [byte_off], ax
%else
    ; Plantronics: byte_off = row_base + si/4 (80 bytes/row, 4 px/byte)
    mov ax, si
    shr ax, 1
    shr ax, 1
    add ax, [row_base]
    mov [byte_off], ax
%endif

%ifdef TANDY
    ; Two bytes (p0|p1) and (p2|p3). DH/DL = byte0 acc/mask;
    ; tandy_b1_acc / tandy_b1_msk = byte1 acc/mask.
    xor dh, dh
    mov dl, 0xFF
    mov byte [tandy_b1_acc], 0
    mov byte [tandy_b1_msk], 0xFF
%else
    ; Plantronics: DH = RG-plane accumulator, [ib_acc] = IB-plane accumulator,
    ;              DL = shared clear-mask (which pixel slots are ball pixels)
    xor dh, dh
    mov byte [ib_acc], 0
    mov dl, 0xFF
%endif

    ; --- Pixel 0 ---
    mov ax, si
    cmp ax, [scan_left]
    jl .skip_p0
    cmp ax, [scan_right]
    jg .skip_p0
    push si
    push dx
    call get_checker_inc
    pop dx
    pop si
%ifdef TANDY
    mov bx, ax
    and bx, 1
    mov al, [ball_color_tab + bx]
    shl al, 1
    shl al, 1
    shl al, 1
    shl al, 1                   ; AL = color << 4 (high nibble of byte0)
    or dh, al
    and dl, 0x0F
%else
    ; AL = parity 0/1 -> ball_rg_p0 / ball_ib_p0 (already shifted to bits 7-6)
    mov bx, ax
    and bx, 1
    mov al, [ball_rg_p0 + bx]
    or dh, al
    mov al, [ball_ib_p0 + bx]
    or [ib_acc], al
    and dl, 0x3F
%endif
.skip_p0:
    add word [rx_acc], 237
    sub word [ry_acc], 96

    ; --- Pixel 1 ---
    mov ax, si
    inc ax
    cmp ax, [scan_left]
    jl .skip_p1
    cmp ax, [scan_right]
    jg .skip_p1
    push si
    push dx
    call get_checker_inc
    pop dx
    pop si
%ifdef TANDY
    mov bx, ax
    and bx, 1
    mov al, [ball_color_tab + bx] ; low nibble of byte0
    or dh, al
    and dl, 0xF0
%else
    mov bx, ax
    and bx, 1
    mov al, [ball_rg_p1 + bx]
    or dh, al
    mov al, [ball_ib_p1 + bx]
    or [ib_acc], al
    and dl, 0xCF
%endif
.skip_p1:
    add word [rx_acc], 237
    sub word [ry_acc], 96

    ; --- Pixel 2 ---
    mov ax, si
    add ax, 2
    cmp ax, [scan_left]
    jl .skip_p2
    cmp ax, [scan_right]
    jg .skip_p2
    push si
    push dx
    call get_checker_inc
    pop dx
    pop si
%ifdef TANDY
    mov bx, ax
    and bx, 1
    mov al, [ball_color_tab + bx]
    shl al, 1
    shl al, 1
    shl al, 1
    shl al, 1                   ; AL = color << 4 (high nibble of byte1)
    or [tandy_b1_acc], al
    and byte [tandy_b1_msk], 0x0F
%else
    mov bx, ax
    and bx, 1
    mov al, [ball_rg_p2 + bx]
    or dh, al
    mov al, [ball_ib_p2 + bx]
    or [ib_acc], al
    and dl, 0xF3
%endif
.skip_p2:
    add word [rx_acc], 237
    sub word [ry_acc], 96

    ; --- Pixel 3 ---
    mov ax, si
    add ax, 3
    cmp ax, [scan_left]
    jl .skip_p3
    cmp ax, [scan_right]
    jg .skip_p3
    push si
    push dx
    call get_checker_inc
    pop dx
    pop si
%ifdef TANDY
    mov bx, ax
    and bx, 1
    mov al, [ball_color_tab + bx] ; low nibble of byte1
    or [tandy_b1_acc], al
    and byte [tandy_b1_msk], 0xF0
%else
    mov bx, ax
    and bx, 1
    mov al, [ball_rg_p3 + bx]
    or dh, al
    mov al, [ball_ib_p3 + bx]
    or [ib_acc], al
    and dl, 0xFC
%endif
.skip_p3:
    add word [rx_acc], 237
    sub word [ry_acc], 96

%ifdef TANDY
    ; --- Tandy: write byte0, then byte1 ---
    mov bx, [byte_off]
    cmp dl, 0xFF
    je .t_skip_b0
    cmp dl, 0
    jne .t_b0_part
    mov [es:bx], dh
    jmp .t_skip_b0
.t_b0_part:
    mov al, [es:bx]
    and al, dl
    or  al, dh
    mov [es:bx], al
.t_skip_b0:
    inc bx
    mov dh, [tandy_b1_acc]
    mov dl, [tandy_b1_msk]
    cmp dl, 0xFF
    je .byte_next
    cmp dl, 0
    jne .t_b1_part
    mov [es:bx], dh
    jmp .byte_next
.t_b1_part:
    mov al, [es:bx]
    and al, dl
    or  al, dh
    mov [es:bx], al
%else
    ; --- Plantronics: DH -> RG plane, [ib_acc] -> IB plane ---
    cmp dl, 0xFF
    je .byte_next
    mov bx, [byte_off]
    mov ah, [ib_acc]
    cmp dl, 0
    jne .partial
    mov [es:bx], dh
    add bx, EXT_PLANE
    mov [es:bx], ah
    jmp .byte_next
.partial:
    mov al, [es:bx]
    and al, dl
    or  al, dh
    mov [es:bx], al
    add bx, EXT_PLANE
    mov al, [es:bx]
    and al, dl
    or  al, ah
    mov [es:bx], al
%endif

.byte_next:
    add si, 4
    jmp .byte_loop

.next_y:
    inc word [ball_iy]
    cmp word [ball_iy], BALL_RADIUS + 1
    jl .y_loop

    pop es
    pop bp
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ============================================================================
; get_checker_inc - returns checker parity from incremental rotation state.
; Output: AL = 0 (red parity) or 1 (white parity)
; Trashes: AX, BX, CX, DX
; ============================================================================
get_checker_inc:
    mov ax, [rx_acc]
    mov cl, 8
    sar ax, cl
    mov cx, ax                  ; CX = rx (signed)

    mov ax, [ry_acc]
    push cx
    mov cl, 8
    sar ax, cl
    pop cx
    mov dx, ax                  ; DX = ry (signed)

    push cx                     ; Save rx for longitude

    ; --- Latitude from |ry| ---
    mov ax, dx
    mov cx, ax
    test ax, ax
    jns .ry_pos
    neg ax
.ry_pos:
    cmp ax, BALL_RADIUS
    jle .ry_ok
    mov ax, BALL_RADIUS
.ry_ok:
    mov bx, ax

    xor ah, ah
    mov al, [span_half + bx]
    mov [rot_span], ax

    mov al, [sphere_angle + bx]
    xor ah, ah
    test cx, cx
    jns .lat_pos
    neg ax
.lat_pos:
    mov cl, 5
    sar ax, cl
    mov [rot_lat], ax

    ; --- Longitude from |rx| ---
    pop ax
    mov cx, ax
    test ax, ax
    jns .rx_pos
    neg ax
.rx_pos:
    cmp ax, BALL_RADIUS
    jle .rx_ok
    mov ax, BALL_RADIUS
.rx_ok:
    cmp word [rot_span], 0
    je .edge

    mov bx, [rot_span]
    shl bx, 1
    mul word [recip_R + bx]
    mov al, ah
    mov ah, dl                  ; AX = (DX:AX) >> 8
    cmp ax, BALL_RADIUS
    jle .norm_ok
    mov ax, BALL_RADIUS
.norm_ok:
    mov bx, ax
    xor ah, ah
    mov al, [sphere_angle + bx]
    test cx, cx
    jns .lon_pos
    neg ax
.lon_pos:
    add ax, [rotation]
    mov cl, 5
    sar ax, cl
    add ax, [rot_lat]
    and al, 1
    ret

.edge:
    xor al, al
    ret

; ============================================================================
; prerender_grid - draw back wall + perspective floor into grid_seg.
; ============================================================================
prerender_grid:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push bp
    push es

    ; Clear grid buffer to black (32 KB)
    mov ax, [grid_seg]
    mov es, ax
    xor di, di
    xor ax, ax
    mov cx, 16384
    cld
    rep stosw

    ; --- Back wall vertical lines (16 columns) ---
    mov word [g_idx], 0
.wall_v_loop:
    cmp word [g_idx], 16
    jge .wall_h_start
    mov ax, [g_idx]
    mov bx, WALL_COL_SP
    mul bx
    add ax, GRID_LEFT
    mov [g_x], ax
    mov di, 0
.wall_v_y:
    cmp di, WALL_BOTTOM
    jg .wall_v_next
    mov si, [g_x]
    mov cl, COLOR_GRID
    call draw_pixel
    inc di
    jmp .wall_v_y
.wall_v_next:
    inc word [g_idx]
    jmp .wall_v_loop

.wall_h_start:
    ; --- Back wall horizontal lines (16 rows) ---
    mov word [g_idx], 0
.wall_h_loop:
    cmp word [g_idx], 16
    jge .floor_vlines
    mov ax, [g_idx]
    mov bx, WALL_ROW_SP
    mul bx
    mov di, ax
    mov si, GRID_LEFT
.wall_h_x:
    cmp si, GRID_RIGHT + 1
    jge .wall_h_next
    mov cl, COLOR_GRID
    call draw_pixel
    inc si
    jmp .wall_h_x
.wall_h_next:
    inc word [g_idx]
    jmp .wall_h_loop

.floor_vlines:
    mov word [g_idx], 0
.fv_col_loop:
    cmp word [g_idx], 16
    jge .floor_hlines

    mov ax, [g_idx]
    mov bx, WALL_COL_SP
    mul bx
    add ax, GRID_LEFT
    mov [g_x], ax

    mov ax, [g_idx]
    mov bx, FLOOR_COL_SP
    mul bx
    add ax, FLOOR_LEFT
    mov [g_base], ax

    mov di, WALL_BOTTOM + 1
.fv_y_loop:
    cmp di, 191
    jge .fv_col_next
    mov ax, di
    sub ax, WALL_BOTTOM
    mov bx, [g_base]
    sub bx, [g_x]
    imul bx
    mov bx, FLOOR_DEPTH
    idiv bx
    add ax, [g_x]
    cmp ax, 0
    jl .fv_y_skip
    cmp ax, SCREEN_WIDTH - 1
    jg .fv_y_skip
    mov si, ax
    mov cl, COLOR_GRID
    call draw_pixel
.fv_y_skip:
    inc di
    jmp .fv_y_loop
.fv_col_next:
    inc word [g_idx]
    jmp .fv_col_loop

.floor_hlines:
    mov word [g_idx], 0
.fh_loop:
    cmp word [g_idx], 3
    jge .grid_done

    mov bx, [g_idx]
    shl bx, 1
    mov di, [floor_ytab + bx]

    mov ax, di
    sub ax, WALL_BOTTOM
    mov bx, FLOOR_LEFT - GRID_LEFT
    imul bx
    mov bx, FLOOR_DEPTH
    idiv bx
    add ax, GRID_LEFT
    mov [g_base], ax

    mov ax, di
    sub ax, WALL_BOTTOM
    mov bx, FLOOR_RIGHT - GRID_RIGHT
    imul bx
    mov bx, FLOOR_DEPTH
    idiv bx
    add ax, GRID_RIGHT
    mov [g_right], ax

    mov si, [g_base]
.fh_x_loop:
    cmp si, [g_right]
    jg .fh_next
    cmp si, 0
    jl .fh_skip
    cmp si, SCREEN_WIDTH - 1
    jg .fh_next
    mov cl, COLOR_GRID
    call draw_pixel
.fh_skip:
    inc si
    jmp .fh_x_loop
.fh_next:
    inc word [g_idx]
    jmp .fh_loop

.grid_done:
    pop es
    pop bp
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ============================================================================
; clear_buffer - clear back buffer (32 KB: both planes incl. odd banks)
; ============================================================================
clear_buffer:
    push ax
    push cx
    push di
    push es

    mov ax, [buffer_seg]
    mov es, ax
    xor di, di
    xor ax, ax
    mov cx, 16384
    cld
    rep stosw

    pop es
    pop di
    pop cx
    pop ax
    ret

; ============================================================================
; restore_grid - copy 32 KB grid buffer to back buffer
; ============================================================================
restore_grid:
    push ax
    push cx
    push si
    push di
    push ds
    push es

    mov ax, [grid_seg]
    mov ds, ax
    mov ax, [cs:buffer_seg]
    mov es, ax
    xor si, si
    xor di, di
    mov cx, 16384
    cld
    rep movsw

    pop es
    pop ds
    pop di
    pop si
    pop cx
    pop ax
    ret

; ============================================================================
; flip_buffer - copy back buffer to VRAM (B800), 32 KB total
; ============================================================================
flip_buffer:
    push ax
    push cx
    push si
    push di
    push ds
    push es

    mov ax, [buffer_seg]
    mov ds, ax
    mov ax, VRAM_SEG
    mov es, ax
    xor si, si
    xor di, di
    mov cx, 16384
    cld
    rep movsw

    pop es
    pop ds
    pop di
    pop si
    pop cx
    pop ax
    ret

; ============================================================================
; wait_vsync - wait for CGA vertical retrace
; ============================================================================
wait_vsync:
    push ax
    push dx
    mov dx, PORT_STATUS
.w1:
    in al, dx
    test al, 8
    jnz .w1
.w2:
    in al, dx
    test al, 8
    jz .w2
    pop dx
    pop ax
    ret

; ============================================================================
; play_boing - rising-pitch chirp via PC speaker
; ============================================================================
play_boing:
    push ax
    push bx
    push cx
    push dx

    mov al, 0xB6
    out 0x43, al

    mov ax, 2386
    out 0x42, al
    mov al, ah
    out 0x42, al

    in al, 0x61
    or al, 0x03
    out 0x61, al

    mov bx, 2386
.boing_loop:
    mov ax, bx
    out 0x42, al
    mov al, ah
    out 0x42, al
    mov cx, 500
.delay:
    loop .delay
    add bx, 200
    cmp bx, 8000
    jl .boing_loop

    in al, 0x61
    and al, 0xFC
    out 0x61, al

    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ============================================================================
; Data Section
; ============================================================================
buffer_seg:         dw 0
grid_seg:           dw 0
saved_video_mode:   db 0x03

ball_x:     dw BALL_START_X
ball_y:     dw BALL_GROUND_Y
ball_dx:    dw 5
frame:      dw 0
rotation:   dw 0
grid_on:    db 1
vsync_on:   db 1
trail_on:   db 0

; --- draw_ball working variables ---
ball_iy:    dw 0
span_w:     dw 0
row_base:   dw 0
iy_cos:     dw 0
iy_sin:     dw 0
rot_span:   dw 0
rot_lat:    dw 0
scan_left:  dw 0
scan_right: dw 0
byte_off:   dw 0
rx_acc:     dw 0
ry_acc:     dw 0

; --- Tandy mode 9 helpers ---
bank_offset:    dw 0, 0x2000, 0x4000, 0x6000   ; row & 3 -> bank base
ball_color_tab: db 4, 15                        ; Tandy: parity 0/1 -> red/white
tandy_b1_acc:   db 0
tandy_b1_msk:   db 0xFF
pix_color:      db 0     ; draw_pixel color stash (Plantronics path)
ib_acc:         db 0     ; Plantronics draw_ball IB-plane accumulator

; --- Plantronics ball-color LUTs ---
; Each entry = 2-bit field for one pixel position, already shifted into place.
; Index: parity (0 = red=4, 1 = white=15).
;   Standard (RG) plane bits = (color >> 1) & 3  -> red:10b=2  white:11b=3
;   Extended (IB) plane bits = ((color>>2)&2)|(color&1) -> red:00b=0  white:11b=3
ball_rg_p0:     db 0x80, 0xC0   ; pixel 0 in bits 7-6
ball_rg_p1:     db 0x20, 0x30   ; pixel 1 in bits 5-4
ball_rg_p2:     db 0x08, 0x0C   ; pixel 2 in bits 3-2
ball_rg_p3:     db 0x02, 0x03   ; pixel 3 in bits 1-0
ball_ib_p0:     db 0x00, 0xC0
ball_ib_p1:     db 0x00, 0x30
ball_ib_p2:     db 0x00, 0x0C
ball_ib_p3:     db 0x00, 0x03

; --- Grid working variables ---
floor_ytab: dw 171, 180, 190
g_x:        dw 0
g_idx:      dw 0
g_base:     dw 0
g_right:    dw 0

; --- Bounce table (64 entries, half-sine arc) ---
bounce_table:
    dw 0, 13, 25, 37, 50, 62, 74, 86
    dw 98, 109, 120, 131, 142, 152, 162, 171
    dw 180, 189, 197, 205, 212, 219, 225, 231
    dw 236, 240, 244, 247, 250, 252, 254, 255
    dw 255, 255, 254, 252, 250, 247, 244, 240
    dw 236, 231, 225, 219, 212, 205, 197, 189
    dw 180, 171, 162, 152, 142, 131, 120, 109
    dw 98, 86, 74, 62, 50, 37, 25, 13

; --- Sphere mapping LUTs (R = 40, from CGABoing) ---
; sphere_angle[x] = asin(x/R) * 128 / (pi/2)
sphere_angle:
    db 0, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24, 26, 29, 31
    db 33, 35, 38, 40, 42, 45, 47, 49, 52, 54, 57, 60, 63, 66, 69, 72
    db 75, 79, 82, 86, 91, 95, 102, 109, 128

; span_half[iy] = floor(sqrt(R^2 - iy^2))
span_half:
    db 40, 39, 39, 39, 39, 39, 39, 39, 39, 38
    db 38, 38, 38, 37, 37, 37, 36, 36, 35, 35
    db 34, 34, 33, 32, 32, 31, 30, 29, 28, 27
    db 26, 25, 24, 22, 21, 19, 17, 15, 12, 8
    db 0

; recip_R[s] = round(R * 256 / s)
recip_R:
    dw 0
    dw 10240, 5120, 3413, 2560, 2048, 1707, 1463, 1280
    dw 1138, 1024, 931, 853, 788, 731, 683, 640
    dw 602, 569, 539, 512, 488, 465, 445, 427
    dw 410, 394, 379, 366, 353, 341, 330, 320
    dw 310, 301, 293, 284, 277, 269, 263, 256
