;===========================================================
; ANALOG CLOCK  -  COAL Final Project
; Assembler : MASM32  (ml.exe)
; Build     : run build.bat
; Requires  : C:\masm32 installed
;===========================================================
.386
.model flat, stdcall
option casemap:none

include \masm32\include\windows.inc
include \masm32\include\kernel32.inc
include \masm32\include\user32.inc
include \masm32\include\gdi32.inc

includelib \masm32\lib\kernel32.lib
includelib \masm32\lib\user32.lib
includelib \masm32\lib\gdi32.lib

;-----------------------------------------------------------
; Constants
;-----------------------------------------------------------
TIMER_ID       equ 1
TIMER_MS       equ 1000      ; 1-second timer interrupt

WIN_W          equ 540
WIN_H          equ 620

;-----------------------------------------------------------
; Initialized data
;-----------------------------------------------------------
.data
szClass    db "COALClock",0
szTitle    db "Analog Clock  -  COAL Final Project",0

; Day names (wDayOfWeek: 0=Sun .. 6=Sat)
pDays      dd offset szSun,offset szMon,offset szTue,offset szWed
           dd offset szThu,offset szFri,offset szSat
szSun      db "Sunday",0
szMon      db "Monday",0
szTue      db "Tuesday",0
szWed      db "Wednesday",0
szThu      db "Thursday",0
szFri      db "Friday",0
szSat      db "Saturday",0

; Month names (1-based; index 0 = placeholder)
pMonths    dd 0
           dd offset szJan,offset szFeb,offset szMar
           dd offset szApr,offset szMay,offset szJun
           dd offset szJul,offset szAug,offset szSep
           dd offset szOct,offset szNov,offset szDec
szJan      db "January",0
szFeb      db "February",0
szMar      db "March",0
szApr      db "April",0
szMay      db "May",0
szJun      db "June",0
szJul      db "July",0
szAug      db "August",0
szSep      db "September",0
szOct      db "October",0
szNov      db "November",0
szDec      db "December",0

; Clock hour labels
pNums      dd offset sz1,offset sz2,offset sz3,offset sz4
           dd offset sz5,offset sz6,offset sz7,offset sz8
           dd offset sz9,offset sz10,offset sz11,offset sz12
sz1   db "1",0
sz2   db "2",0
sz3   db "3",0
sz4   db "4",0
sz5   db "5",0
sz6   db "6",0
sz7   db "7",0
sz8   db "8",0
sz9   db "9",0
sz10  db "10",0
sz11  db "11",0
sz12  db "12",0

szDateFmt  db "%s  %02d %s %04d",0
szTimeFmt  db "  %02d : %02d : %02d",0

; FPU integer helpers (must be outside proc/endp)
i100   dd 100
i180   dd 180

;-----------------------------------------------------------
; Uninitialized data
;-----------------------------------------------------------
.data?
hInst      HINSTANCE ?
hWnd       HWND ?
gSysTime   SYSTEMTIME <>     ; 'st' is a reserved FPU keyword - renamed
szDateBuf  db 80 dup(?)
szTimeBuf  db 40 dup(?)
cxCli      DWORD ?
cyCli      DWORD ?
; FPU scratch globals (shared between CalcHandPt calls)
fAngle     REAL8 ?
ptX        DWORD ?
ptY        DWORD ?
; Entry-point globals (LOCAL not allowed outside PROC in MASM 6)
gWc        WNDCLASSEX <>
gMsg       MSG <>
gTsz       POINT <>          ; SIZE-compatible (cx=x, cy=y); avoid SIZE keyword

;-----------------------------------------------------------
; Prototypes
; NOTE: parameter names 'cx'/'cy' are x86 register names -
;       we use 'clkX'/'clkY' throughout to avoid assembler errors
;-----------------------------------------------------------
WndProc      proto :HWND,:UINT,:WPARAM,:LPARAM
DrawClock    proto :HDC
DrawHand     proto :HDC,:DWORD,:DWORD,:DWORD,:DWORD,:DWORD,:COLORREF
CalcHandPt   proto :DWORD,:DWORD,:DWORD,:DWORD

;===========================================================
.code
;===========================================================

;-----------------------------------------------------------
; CalcHandPt  clkX, clkY, radius, ang100
;   clkX, clkY = clock centre  (NOT 'cx'/'cy' - register names in MASM)
;   radius     = hand length in pixels
;   ang100     = angle*100 in integer degrees (0=12 o'clock, cw)
; Result: globals ptX, ptY updated
;-----------------------------------------------------------
CalcHandPt proc clkX:DWORD, clkY:DWORD, radius:DWORD, ang100:DWORD

    ; angle_rad = (ang100 / 100) * PI / 180
    fild    DWORD PTR [ang100]
    fidiv   DWORD PTR [i100]   ; ST0 = degrees
    fldpi                      ; ST0=pi, ST1=deg
    fmulp   st(1), st(0)       ; ST0 = deg * PI
    fidiv   DWORD PTR [i180]   ; ST0 = radians
    fst     fAngle             ; save for cos pass

    ; ptX = cX + (int)(radius * sin(angle))
    fsin                       ; ST0 = sin(angle)
    fild    DWORD PTR [radius] ; ST0 = radius, ST1 = sin
    fmulp   st(1), st(0)       ; ST0 = radius * sin
    fistp   ptX
    mov     eax, ptX
    add     eax, clkX
    mov     ptX, eax

    ; ptY = clkY - (int)(radius * cos(angle))
    fld     fAngle
    fcos                       ; ST0 = cos(angle)
    fild    DWORD PTR [radius]
    fmulp   st(1), st(0)       ; ST0 = radius * cos
    fistp   ptY
    mov     eax, clkY
    sub     eax, ptY
    mov     ptY, eax

    ret
CalcHandPt endp

;-----------------------------------------------------------
; DrawHand  hDC, clkX, clkY, radius, ang100, penW, clr
;   clkX, clkY = centre  (NOT 'cx'/'cy' - register names in MASM)
;   radius     = hand length
;   ang100     = angle*100 (degrees, 0=12 o'clock cw)
;   penW       = pen width
;   clr        = COLORREF
;-----------------------------------------------------------
DrawHand proc hDC:HDC, clkX:DWORD, clkY:DWORD, radius:DWORD, ang100:DWORD, penW:DWORD, clr:COLORREF
    LOCAL hPen:HPEN, hOld:HPEN

    invoke  CreatePen, PS_SOLID, penW, clr
    mov     hPen, eax
    invoke  SelectObject, hDC, hPen
    mov     hOld, eax

    invoke  CalcHandPt, clkX, clkY, radius, ang100

    invoke  MoveToEx, hDC, clkX, clkY, 0
    invoke  LineTo,   hDC, ptX, ptY

    invoke  SelectObject, hDC, hOld
    invoke  DeleteObject, hPen
    ret
DrawHand endp

;-----------------------------------------------------------
; DrawClock - main drawing routine called on WM_PAINT
;-----------------------------------------------------------
DrawClock proc uses ebx esi edi hDC:HDC
    ; NOTE: locals named clkX/clkY (NOT cx/cy - register names in MASM)
    LOCAL clkX:DWORD, clkY:DWORD, radius:DWORD
    LOCAL hBr:HBRUSH, hOld:HGDIOBJ
    LOCAL hPen:HPEN
    LOCAL hFont:HFONT
    LOCAL rc:RECT
    LOCAL ang100:DWORD
    LOCAL tX:DWORD, tY:DWORD
    ; tszCX/tszCY removed - use global gTsz (POINT) for GetTextExtentPoint32
    LOCAL innerR:DWORD
    LOCAL tm:SYSTEMTIME

    ; ---- get current system date/time ----
    invoke  GetLocalTime, addr tm

    ; ---- compute centre ----
    mov     eax, cxCli
    shr     eax, 1
    mov     clkX, eax

    mov     eax, cyCli
    sub     eax, 100          ; leave 100px for text at bottom
    shr     eax, 1
    add     eax, 10           ; shift clock slightly upward
    mov     clkY, eax

    ; ---- compute radius = min(clientW, clientH-100) / 4 ----
    mov     eax, cxCli
    mov     ebx, cyCli
    sub     ebx, 100
    .if eax > ebx
        mov eax, ebx
    .endif
    shr     eax, 2
    mov     radius, eax

    ; ---- fill background ----
    invoke  GetClientRect, hWnd, addr rc
    invoke  CreateSolidBrush, 0D0E8F0h
    mov     hBr, eax
    invoke  FillRect, hDC, addr rc, hBr
    invoke  DeleteObject, hBr

    ; ---- outer rim (dark navy) ----
    invoke  CreateSolidBrush, 01A1A3Ah
    mov     hBr, eax
    invoke  CreatePen, PS_SOLID, 4, 04488CCh
    mov     hPen, eax
    invoke  SelectObject, hDC, hBr
    invoke  SelectObject, hDC, hPen

    mov     eax, clkX
    sub     eax, radius
    mov     esi, eax           ; left
    mov     eax, clkY
    sub     eax, radius
    mov     edi, eax           ; top
    mov     ebx, clkX
    add     ebx, radius        ; right
    mov     ecx, clkY
    add     ecx, radius        ; bottom
    invoke  Ellipse, hDC, esi, edi, ebx, ecx

    invoke  DeleteObject, hBr
    invoke  DeleteObject, hPen

    ; ---- inner face ----
    mov     eax, radius
    mov     ebx, eax
    shr     ebx, 4
    sub     eax, ebx
    mov     innerR, eax

    invoke  CreateSolidBrush, 020203Ch
    mov     hBr, eax
    invoke  SelectObject, hDC, hBr

    mov     eax, clkX
    sub     eax, innerR
    mov     esi, eax
    mov     eax, clkY
    sub     eax, innerR
    mov     edi, eax
    mov     ebx, clkX
    add     ebx, innerR
    mov     ecx, clkY
    add     ecx, innerR
    invoke  Ellipse, hDC, esi, edi, ebx, ecx
    invoke  DeleteObject, hBr

    ; ---- 60 tick marks ----
    xor     esi, esi
tickLoop:
    .if esi >= 60
        jmp tickDone
    .endif

    mov     eax, esi
    imul    eax, 600
    mov     ang100, eax

    ; test esi % 5 == 0  (major tick)
    mov     eax, esi
    xor     edx, edx
    mov     ebx, 5
    div     ebx
    .if edx == 0
        ; major tick: 90%..100% radius
        mov     eax, radius
        imul    eax, 90
        xor     edx, edx
        mov     ebx, 100
        div     ebx
        invoke  CalcHandPt, clkX, clkY, eax, ang100
        mov     esi, ptX
        mov     edi, ptY
        invoke  CalcHandPt, clkX, clkY, radius, ang100

        invoke  CreatePen, PS_SOLID, 3, 088BBDDh
        mov     hPen, eax
        invoke  SelectObject, hDC, hPen
        invoke  MoveToEx, hDC, esi, edi, 0
        invoke  LineTo,   hDC, ptX, ptY
        invoke  SelectObject, hDC, hPen
        invoke  DeleteObject, hPen
    .else
        ; minor tick: 95%..100% radius
        mov     eax, radius
        imul    eax, 95
        xor     edx, edx
        mov     ebx, 100
        div     ebx
        invoke  CalcHandPt, clkX, clkY, eax, ang100
        mov     esi, ptX
        mov     edi, ptY
        invoke  CalcHandPt, clkX, clkY, radius, ang100

        invoke  CreatePen, PS_SOLID, 1, 055778Bh
        mov     hPen, eax
        invoke  SelectObject, hDC, hPen
        invoke  MoveToEx, hDC, esi, edi, 0
        invoke  LineTo,   hDC, ptX, ptY
        invoke  SelectObject, hDC, hPen
        invoke  DeleteObject, hPen
    .endif

    ; restore esi = loop counter (was clobbered for ptX save)
    mov     eax, ang100
    xor     edx, edx
    mov     ebx, 600
    div     ebx
    mov     esi, eax
    inc     esi
    jmp     tickLoop
tickDone:

    ; ---- clock numbers 1-12 ----
    invoke  SetBkMode, hDC, TRANSPARENT
    invoke  SetTextColor, hDC, 0EEEEFFh

    mov     eax, radius
    xor     edx, edx
    mov     ebx, 5
    div     ebx
    .if eax < 12
        mov eax, 12
    .endif
    invoke  CreateFont, eax,0,0,0,FW_BOLD,0,0,0,DEFAULT_CHARSET,
                        OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,
                        CLEARTYPE_QUALITY,DEFAULT_PITCH,0
    mov     hFont, eax
    invoke  SelectObject, hDC, hFont

    xor     esi, esi
numLoop:
    .if esi >= 12
        jmp numDone
    .endif
    ; ang100 = (esi+1) * 3000
    mov     eax, esi
    inc     eax
    imul    eax, 3000
    mov     ang100, eax

    ; position at 80% radius
    mov     eax, radius
    imul    eax, 80
    xor     edx, edx
    mov     ebx, 100
    div     ebx
    invoke  CalcHandPt, clkX, clkY, eax, ang100

    ; get string pointer
    mov     ebx, esi
    mov     ebx, [pNums + ebx*4]   ; ebx = ptr to numeral string

    invoke  lstrlen, ebx
    invoke  GetTextExtentPoint32, hDC, ebx, eax, addr gTsz

    ; tX = ptX - textWidth/2   (centre the glyph on the calculated point)
    mov     eax, gTsz.x
    sar     eax, 1              ; eax = textWidth / 2
    mov     ecx, ptX
    sub     ecx, eax
    mov     tX, ecx

    ; tY = ptY - textHeight/2
    mov     eax, gTsz.y
    sar     eax, 1              ; eax = textHeight / 2
    mov     ecx, ptY
    sub     ecx, eax
    mov     tY, ecx

    invoke  lstrlen, ebx
    invoke  TextOut, hDC, tX, tY, ebx, eax

    inc     esi
    jmp     numLoop
numDone:
    invoke  DeleteObject, hFont

    ; ---- hour hand ----
    ; angle = (hour%12)*3000 + minute*50  (degrees*100)
    movzx   eax, tm.wHour
    xor     edx, edx
    mov     ebx, 12
    div     ebx
    imul    edx, 3000          ; edx = (hour%12)*3000
    movzx   eax, tm.wMinute
    imul    eax, 50
    add     edx, eax
    mov     ang100, edx

    mov     eax, radius
    imul    eax, 55
    xor     edx, edx
    mov     ebx, 100
    div     ebx
    invoke  DrawHand, hDC, clkX, clkY, eax, ang100, 6, 0FFFFFFh

    ; ---- minute hand ----
    ; angle = minute*600 + second*10
    movzx   eax, tm.wMinute
    imul    eax, 600
    movzx   ebx, tm.wSecond
    imul    ebx, 10
    add     eax, ebx
    mov     ang100, eax

    mov     eax, radius
    imul    eax, 80
    xor     edx, edx
    mov     ebx, 100
    div     ebx
    invoke  DrawHand, hDC, clkX, clkY, eax, ang100, 4, 0AADDFFh

    ; ---- second hand ----
    ; angle = second*600
    movzx   eax, tm.wSecond
    imul    eax, 600
    mov     ang100, eax

    mov     eax, radius
    imul    eax, 85
    xor     edx, edx
    mov     ebx, 100
    div     ebx
    invoke  DrawHand, hDC, clkX, clkY, eax, ang100, 2, 000AAFFh

    ; ---- centre dot ----
    invoke  CreateSolidBrush, 000AAFFh
    mov     hBr, eax
    invoke  SelectObject, hDC, hBr
    mov     eax, clkX
    sub     eax, 6
    mov     esi, eax
    mov     eax, clkY
    sub     eax, 6
    mov     edi, eax
    mov     ebx, clkX
    add     ebx, 6
    mov     ecx, clkY
    add     ecx, 6
    invoke  Ellipse, hDC, esi, edi, ebx, ecx
    invoke  DeleteObject, hBr

    ; ---- build date string  e.g. "Thursday  15 May 2026" ----
    movzx   eax, tm.wDayOfWeek
    mov     eax, [pDays + eax*4]
    movzx   ebx, tm.wDay
    movzx   ecx, tm.wMonth
    mov     ecx, [pMonths + ecx*4]
    movzx   edx, tm.wYear
    invoke  wsprintf, addr szDateBuf, addr szDateFmt, eax, ebx, ecx, edx

    ; ---- build time string  e.g. "  16 : 42 : 07" ----
    movzx   eax, tm.wHour
    movzx   ebx, tm.wMinute
    movzx   ecx, tm.wSecond
    invoke  wsprintf, addr szTimeBuf, addr szTimeFmt, eax, ebx, ecx

    ; ---- draw bottom info panel (dark strip for readability) ----
    invoke  GetClientRect, hWnd, addr rc
    mov     eax, cyCli
    sub     eax, 95
    mov     rc.top, eax         ; panel starts 95px from bottom
    invoke  CreateSolidBrush, 01C2030h   ; dark navy-green panel
    mov     hBr, eax
    invoke  FillRect, hDC, addr rc, hBr
    invoke  DeleteObject, hBr

    ; ---- draw date text  (warm gold on dark panel) ----
    invoke  CreateFont, 22,0,0,0,FW_BOLD,0,0,0,DEFAULT_CHARSET,
                        OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,
                        CLEARTYPE_QUALITY,DEFAULT_PITCH,0
    mov     hFont, eax
    invoke  SelectObject, hDC, hFont
    invoke  SetTextColor, hDC, 040C8FFh  ; warm gold  (R=FF G=C8 B=40)
    invoke  SetBkMode, hDC, TRANSPARENT

    invoke  lstrlen, addr szDateBuf
    mov     ecx, eax
    invoke  GetTextExtentPoint32, hDC, addr szDateBuf, ecx, addr gTsz
    ; centreX = (cxCli - textWidth) / 2
    mov     eax, cxCli
    sub     eax, gTsz.x
    sar     eax, 1
    mov     tX, eax             ; save x before lstrlen clobbers eax
    mov     ebx, cyCli
    sub     ebx, 82             ; date line: 82px from bottom
    invoke  lstrlen, addr szDateBuf   ; re-fetch length (ecx was volatile)
    invoke  TextOut, hDC, tX, ebx, addr szDateBuf, eax
    invoke  DeleteObject, hFont

    ; ---- draw time text  (bright cyan-white on dark panel) ----
    invoke  CreateFont, 34,0,0,0,FW_BOLD,0,0,0,DEFAULT_CHARSET,
                        OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,
                        CLEARTYPE_QUALITY,DEFAULT_PITCH,0
    mov     hFont, eax
    invoke  SelectObject, hDC, hFont
    invoke  SetTextColor, hDC, 0FFE8C0h  ; bright cyan-white (R=C0 G=E8 B=FF)
    invoke  SetBkMode, hDC, TRANSPARENT

    invoke  lstrlen, addr szTimeBuf
    mov     ecx, eax
    invoke  GetTextExtentPoint32, hDC, addr szTimeBuf, ecx, addr gTsz
    mov     eax, cxCli
    sub     eax, gTsz.x
    sar     eax, 1
    mov     tX, eax             ; save x before lstrlen clobbers eax
    mov     ebx, cyCli
    sub     ebx, 52             ; time line: 52px from bottom
    invoke  lstrlen, addr szTimeBuf   ; re-fetch length (ecx was volatile)
    invoke  TextOut, hDC, tX, ebx, addr szTimeBuf, eax
    invoke  DeleteObject, hFont

    ret
DrawClock endp

;-----------------------------------------------------------
; Window Procedure
;-----------------------------------------------------------
WndProc proc hW:HWND, uMsg:UINT, wParam:WPARAM, lParam:LPARAM
    LOCAL ps:PAINTSTRUCT
    LOCAL hDC:HDC

    .if uMsg == WM_CREATE
        invoke  SetTimer, hW, TIMER_ID, TIMER_MS, NULL

    .elseif uMsg == WM_SIZE
        mov     eax, lParam
        movzx   ecx, ax
        mov     cxCli, ecx
        shr     eax, 16
        movzx   ecx, ax
        mov     cyCli, ecx

    .elseif uMsg == WM_TIMER
        invoke  InvalidateRect, hW, NULL, TRUE

    .elseif uMsg == WM_PAINT
        invoke  BeginPaint, hW, addr ps
        mov     hDC, eax
        invoke  DrawClock, hDC
        invoke  EndPaint, hW, addr ps

    .elseif uMsg == WM_DESTROY
        invoke  KillTimer, hW, TIMER_ID
        invoke  PostQuitMessage, 0

    .else
        invoke  DefWindowProc, hW, uMsg, wParam, lParam
        ret
    .endif

    xor eax, eax
    ret
WndProc endp

;-----------------------------------------------------------
; Entry Point  (wrapped in a proc so LOCAL is valid in MASM 6)
;-----------------------------------------------------------
WinMain proc
    invoke  GetModuleHandle, NULL
    mov     hInst, eax

    ; gWc and gMsg are .data? globals (LOCAL not legal outside proc in MASM 6)
    mov     gWc.cbSize,        sizeof WNDCLASSEX
    mov     gWc.style,         CS_HREDRAW or CS_VREDRAW
    mov     gWc.lpfnWndProc,   offset WndProc
    mov     gWc.cbClsExtra,    0
    mov     gWc.cbWndExtra,    0
    push    hInst
    pop     gWc.hInstance
    invoke  LoadIcon,   NULL, IDI_APPLICATION
    mov     gWc.hIcon,   eax
    mov     gWc.hIconSm, eax
    invoke  LoadCursor, NULL, IDC_ARROW
    mov     gWc.hCursor, eax
    invoke  CreateSolidBrush, 0D0E8F0h
    mov     gWc.hbrBackground, eax
    mov     gWc.lpszMenuName,  NULL
    mov     gWc.lpszClassName, offset szClass
    invoke  RegisterClassEx, addr gWc

    invoke  CreateWindowEx,
            WS_EX_APPWINDOW,
            addr szClass, addr szTitle,
            WS_OVERLAPPEDWINDOW,
            CW_USEDEFAULT, CW_USEDEFAULT,
            WIN_W, WIN_H,
            NULL, NULL, hInst, NULL
    mov     hWnd, eax

    invoke  ShowWindow,  hWnd, SW_SHOWDEFAULT
    invoke  UpdateWindow, hWnd

msgLoop:
    invoke  GetMessage, addr gMsg, NULL, 0, 0
    test    eax, eax
    jz      msgDone
    invoke  TranslateMessage, addr gMsg
    invoke  DispatchMessage,  addr gMsg
    jmp     msgLoop
msgDone:
    invoke  ExitProcess, 0
WinMain endp

start:
    call    WinMain

end start
