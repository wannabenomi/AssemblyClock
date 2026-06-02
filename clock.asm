;===========================================================
; COAL Assembly Clock - Final Project
; Assembler : MASM32  (ml.exe)
; Build     : run build.bat
;
; [1] File Handling    - CreateFile, WriteFile, CloseHandle
;                        writes clock_log.txt on start/exit
; [2] Color+Text Mode  - GDI brushes/pens (Ellipse, LineTo),
;                        SetTextColor + TextOut for info panel
; [3] Interrupts/BIOS  - INT 21h AH=2Ch (DOS Get Time) and
;                        INT 10h AH=0Fh (BIOS Video Mode)
;                        called inside a raw SEH frame;
;                        IntExHandler catches the fault,
;                        advances EIP past the 2-byte INT,
;                        returns ExceptionContinueExecution.
;                        Timer interrupt via timeSetEvent
;                        (winmm): TimerProc posts WM_USER
;                        every second to drive repaints.
; [4] Procedures       - CalcHandPt, DrawHand, DrawClock,
;                        WriteLog, IntExHandler, TimerProc,
;                        WndProc, WinMain
; [5] Conditions       - .if / .elseif / .else throughout
; [6] Loops            - tickLoop (60 ticks), numLoop (12
;                        labels), msgLoop (message pump)
; [7] Text Mode UI     - TextOut/wsprintf for date + time
;                        info panel at bottom of window
;===========================================================
.386
.model flat, stdcall
option casemap:none

include C:\masm32\include\windows.inc
include C:\masm32\include\kernel32.inc
include C:\masm32\include\user32.inc
include C:\masm32\include\gdi32.inc
include C:\masm32\include\winmm.inc

includelib C:\masm32\lib\kernel32.lib
includelib C:\masm32\lib\user32.lib
includelib C:\masm32\lib\gdi32.lib
includelib C:\masm32\lib\winmm.lib

;-----------------------------------------------------------
; Constants
;-----------------------------------------------------------
WIN_W         equ 540
WIN_H         equ 620
TIME_PERIODIC equ 1        ; [3] timeSetEvent periodic flag

;-----------------------------------------------------------
; .data  -  initialized
;-----------------------------------------------------------
.data
szClass    db "COALClock",0
szTitle    db "Analog Clock  -  COAL Final Project",0

; [1] File-handling strings
szLogFile  db "clock_log.txt",0
szLogStart db "Clock session started.",13,10,0
szLogStop  db "Clock session ended.",13,10,0

; Day names  (wDayOfWeek: 0=Sun..6=Sat)
pDays      dd offset szSun,offset szMon,offset szTue,offset szWed
           dd offset szThu,offset szFri,offset szSat
szSun      db "Sunday",0
szMon      db "Monday",0
szTue      db "Tuesday",0
szWed      db "Wednesday",0
szThu      db "Thursday",0
szFri      db "Friday",0
szSat      db "Saturday",0

; Month names  (1-based; index 0 = placeholder)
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

; Clock face numerals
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
pNums      dd offset sz1, offset sz2, offset sz3, offset sz4
           dd offset sz5, offset sz6, offset sz7, offset sz8
           dd offset sz9, offset sz10,offset sz11,offset sz12

szDateFmt  db "%s  %02d %s %04d",0
szTimeFmt  db "  %02d : %02d : %02d",0

; FPU helpers - must live outside any proc
i100  dd 100
i180  dd 180

;-----------------------------------------------------------
; .data?  -  uninitialized
;-----------------------------------------------------------
.data?
hInst      HINSTANCE ?
hWnd       HWND      ?
szDateBuf  db 80 dup(?)
szTimeBuf  db 40 dup(?)
cxCli      DWORD ?
cyCli      DWORD ?
fAngle     REAL8 ?        ; FPU scratch
ptX        DWORD ?        ; CalcHandPt result X
ptY        DWORD ?        ; CalcHandPt result Y
gWc        WNDCLASSEX <>
gMsg       MSG <>
gTsz       POINT <>       ; GetTextExtentPoint32 result
; [1] file handle
hLog       HANDLE ?
dwWritten  DWORD  ?
; [3] timer interrupt handle
hTimerID   DWORD  ?

;-----------------------------------------------------------
; Prototypes
;-----------------------------------------------------------
WndProc    proto :HWND,:UINT,:WPARAM,:LPARAM
DrawClock  proto :HDC
DrawHand   proto :HDC,:DWORD,:DWORD,:DWORD,:DWORD,:DWORD,:COLORREF
CalcHandPt proto :DWORD,:DWORD,:DWORD,:DWORD
WriteLog   proto :DWORD
TimerProc  proto :DWORD,:DWORD,:DWORD,:DWORD,:DWORD

;===========================================================
.code
;===========================================================

;-----------------------------------------------------------
; [4] CalcHandPt  clkX, clkY, radius, ang100
;     ang100 = angle*100 in integer degrees (0=12 o'clock cw)
;     Uses x87 FPU sin/cos.  Result -> globals ptX, ptY.
;     NOTE: parameter names use clkX/clkY (not cx/cy which
;           are x86 register names and cause MASM errors).
;-----------------------------------------------------------
CalcHandPt proc clkX:DWORD, clkY:DWORD, radius:DWORD, ang100:DWORD

    fild    DWORD PTR [ang100]
    fidiv   DWORD PTR [i100]   ; ST0 = degrees (float)
    fldpi                      ; ST0=PI  ST1=deg
    fmulp   st(1),st(0)        ; ST0 = deg*PI
    fidiv   DWORD PTR [i180]   ; ST0 = radians
    fst     fAngle             ; save for cos pass

    ; ptX = clkX + int(radius * sin(angle))
    fsin
    fild    DWORD PTR [radius]
    fmulp   st(1),st(0)
    fistp   ptX
    mov     eax, ptX
    add     eax, clkX
    mov     ptX, eax

    ; ptY = clkY - int(radius * cos(angle))
    fld     fAngle
    fcos
    fild    DWORD PTR [radius]
    fmulp   st(1),st(0)
    fistp   ptY
    mov     eax, clkY
    sub     eax, ptY
    mov     ptY, eax

    ret
CalcHandPt endp

;-----------------------------------------------------------
; [4] DrawHand  hDC, clkX, clkY, radius, ang100, penW, clr
; [2] Creates a GDI pen, draws a line from centre to tip
;-----------------------------------------------------------
DrawHand proc hDC:HDC, clkX:DWORD, clkY:DWORD, radius:DWORD, \
              ang100:DWORD, penW:DWORD, clr:COLORREF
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
; [4] DrawClock  hDC
;     Main paint routine.
; [2] GDI color drawing throughout
; [5] Conditions for major/minor ticks, font size clamp
; [6] tickLoop (60 marks), numLoop (12 labels)
; [7] TextOut for date/time = text-mode UI inside GUI window
;-----------------------------------------------------------
DrawClock proc uses ebx esi edi hDC:HDC
    LOCAL clkX:DWORD, clkY:DWORD, radius:DWORD, innerR:DWORD
    LOCAL hBr:HBRUSH, hOld:HGDIOBJ
    LOCAL hPen:HPEN, hFont:HFONT
    LOCAL rc:RECT
    LOCAL ang100:DWORD
    LOCAL tX:DWORD, tY:DWORD
    LOCAL tm:SYSTEMTIME

    invoke  GetLocalTime, addr tm

    ; ---- clock centre ----
    mov     eax, cxCli
    shr     eax, 1
    mov     clkX, eax

    mov     eax, cyCli
    sub     eax, 100
    shr     eax, 1
    add     eax, 10
    mov     clkY, eax

    ; ---- radius = min(clientW, clientH-100) / 4 ----
    mov     eax, cxCli
    mov     ebx, cyCli
    sub     ebx, 100
    .if eax > ebx              ; [5]
        mov eax, ebx
    .endif
    shr     eax, 2
    mov     radius, eax

    ; innerR = radius - radius/16
    mov     eax, radius
    mov     ebx, eax
    shr     ebx, 4
    sub     eax, ebx
    mov     innerR, eax

    ; [2] Fill background - warm cream
    invoke  GetClientRect, hWnd, addr rc
    invoke  CreateSolidBrush, 0CDE2F0h
    mov     hBr, eax
    invoke  FillRect, hDC, addr rc, hBr
    invoke  DeleteObject, hBr

    ; [2] Outer gold ring
    invoke  CreateSolidBrush, 00F78C3h
    mov     hBr, eax
    invoke  CreatePen, PS_SOLID, 3, 00A5A8Ah
    mov     hPen, eax
    invoke  SelectObject, hDC, hBr
    invoke  SelectObject, hDC, hPen
    mov     eax, clkX
    sub     eax, radius
    mov     esi, eax
    mov     eax, clkY
    sub     eax, radius
    mov     edi, eax
    mov     ebx, clkX
    add     ebx, radius
    mov     ecx, clkY
    add     ecx, radius
    invoke  Ellipse, hDC, esi, edi, ebx, ecx
    invoke  DeleteObject, hBr
    invoke  DeleteObject, hPen

    ; [2] Inner dark-maroon face
    invoke  CreateSolidBrush, 00A0A34h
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

    ; [6] tickLoop - 60 tick marks on clock face
    xor     esi, esi
tickLoop:
    .if esi >= 60              ; [5] loop guard
        jmp tickDone
    .endif

    mov     eax, esi
    imul    eax, 600           ; ang100 = tick * 600
    mov     ang100, eax

    mov     eax, esi
    xor     edx, edx
    mov     ebx, 5
    div     ebx
    .if edx == 0               ; [5] major tick (hour position)
        ; inner point at 90% of innerR
        mov     eax, innerR
        imul    eax, 90
        xor     edx, edx
        mov     ebx, 100
        div     ebx
        invoke  CalcHandPt, clkX, clkY, eax, ang100
        mov     esi, ptX       ; save inner tip
        mov     edi, ptY
        invoke  CalcHandPt, clkX, clkY, innerR, ang100
        invoke  CreatePen, PS_SOLID, 3, 0D8D0C0h
        mov     hPen, eax
        invoke  SelectObject, hDC, hPen
        invoke  MoveToEx, hDC, esi, edi, 0
        invoke  LineTo,   hDC, ptX, ptY
        invoke  SelectObject, hDC, hPen
        invoke  DeleteObject, hPen
    .else                      ; [5] minor tick
        mov     eax, innerR
        imul    eax, 95
        xor     edx, edx
        mov     ebx, 100
        div     ebx
        invoke  CalcHandPt, clkX, clkY, eax, ang100
        mov     esi, ptX
        mov     edi, ptY
        invoke  CalcHandPt, clkX, clkY, innerR, ang100
        invoke  CreatePen, PS_SOLID, 1, 0907868h
        mov     hPen, eax
        invoke  SelectObject, hDC, hPen
        invoke  MoveToEx, hDC, esi, edi, 0
        invoke  LineTo,   hDC, ptX, ptY
        invoke  SelectObject, hDC, hPen
        invoke  DeleteObject, hPen
    .endif

    ; recover loop counter: esi = ang100/600
    mov     eax, ang100
    xor     edx, edx
    mov     ebx, 600
    div     ebx
    mov     esi, eax
    inc     esi
    jmp     tickLoop
tickDone:

    ; [6][7] numLoop - draw 12 hour numerals with TextOut
    invoke  SetBkMode,    hDC, TRANSPARENT
    invoke  SetTextColor, hDC, 0E8F5FAh   ; warm near-white

    mov     eax, radius
    xor     edx, edx
    mov     ebx, 5
    div     ebx
    .if eax < 12               ; [5] clamp minimum font size
        mov eax, 12
    .endif
    invoke  CreateFont, eax,0,0,0,FW_BOLD,0,0,0,DEFAULT_CHARSET,
                        OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,
                        CLEARTYPE_QUALITY,DEFAULT_PITCH,0
    mov     hFont, eax
    invoke  SelectObject, hDC, hFont

    xor     esi, esi
numLoop:
    .if esi >= 12              ; [5] loop guard
        jmp numDone
    .endif

    mov     eax, esi
    inc     eax
    imul    eax, 3000          ; ang100 = (n+1)*3000
    mov     ang100, eax

    ; position at 80% of innerR
    mov     eax, innerR
    imul    eax, 80
    xor     edx, edx
    mov     ebx, 100
    div     ebx
    invoke  CalcHandPt, clkX, clkY, eax, ang100

    mov     ebx, esi
    mov     ebx, [pNums + ebx*4]   ; numeral string ptr

    invoke  lstrlen, ebx
    invoke  GetTextExtentPoint32, hDC, ebx, eax, addr gTsz

    ; centre the glyph on the computed point
    mov     eax, gTsz.x
    sar     eax, 1
    mov     ecx, ptX
    sub     ecx, eax
    mov     tX, ecx

    mov     eax, gTsz.y
    sar     eax, 1
    mov     ecx, ptY
    sub     ecx, eax
    mov     tY, ecx

    invoke  lstrlen, ebx
    invoke  TextOut, hDC, tX, tY, ebx, eax   ; [7] TextOut

    inc     esi
    jmp     numLoop
numDone:
    invoke  DeleteObject, hFont

    ; [2] Hour hand - warm white, thick
    movzx   eax, tm.wHour
    xor     edx, edx
    mov     ebx, 12
    div     ebx
    imul    edx, 3000
    movzx   eax, tm.wMinute
    imul    eax, 50
    add     edx, eax
    mov     ang100, edx
    mov     eax, innerR
    imul    eax, 55
    xor     edx, edx
    mov     ebx, 100
    div     ebx
    invoke  DrawHand, hDC, clkX, clkY, eax, ang100, 6, 0F0EADCh

    ; [2] Minute hand - warm white, medium
    movzx   eax, tm.wMinute
    imul    eax, 600
    movzx   ebx, tm.wSecond
    imul    ebx, 10
    add     eax, ebx
    mov     ang100, eax
    mov     eax, innerR
    imul    eax, 80
    xor     edx, edx
    mov     ebx, 100
    div     ebx
    invoke  DrawHand, hDC, clkX, clkY, eax, ang100, 4, 0F0EADCh

    ; [2] Second hand - warm orange, thin
    movzx   eax, tm.wSecond
    imul    eax, 600
    mov     ang100, eax
    mov     eax, innerR
    imul    eax, 85
    xor     edx, edx
    mov     ebx, 100
    div     ebx
    invoke  DrawHand, hDC, clkX, clkY, eax, ang100, 2, 00A82DCh

    ; [2] Centre dot - warm orange
    invoke  CreateSolidBrush, 00A82DCh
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

    ; [7] Build date string  e.g. "Friday  15 May 2026"
    movzx   eax, tm.wDayOfWeek
    mov     eax, [pDays   + eax*4]
    movzx   ebx, tm.wDay
    movzx   ecx, tm.wMonth
    mov     ecx, [pMonths + ecx*4]
    movzx   edx, tm.wYear
    invoke  wsprintf, addr szDateBuf, addr szDateFmt, eax, ebx, ecx, edx

    ; [7] Build time string  e.g. "  18 : 20 : 53"
    movzx   eax, tm.wHour
    movzx   ebx, tm.wMinute
    movzx   ecx, tm.wSecond
    invoke  wsprintf, addr szTimeBuf, addr szTimeFmt, eax, ebx, ecx

    ; [2][7] Dark info panel strip at bottom
    invoke  GetClientRect, hWnd, addr rc
    mov     eax, cyCli
    sub     eax, 95
    mov     rc.top, eax
    invoke  CreateSolidBrush, 00A0A34h   ; same dark maroon
    mov     hBr, eax
    invoke  FillRect, hDC, addr rc, hBr
    invoke  DeleteObject, hBr

    ; [7] Date line - warm gold TextOut
    invoke  CreateFont, 22,0,0,0,FW_BOLD,0,0,0,DEFAULT_CHARSET,
                        OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,
                        CLEARTYPE_QUALITY,DEFAULT_PITCH,0
    mov     hFont, eax
    invoke  SelectObject, hDC, hFont
    invoke  SetTextColor, hDC, 00F91DCh   ; warm gold
    invoke  SetBkMode,    hDC, TRANSPARENT

    invoke  lstrlen, addr szDateBuf
    mov     ecx, eax
    invoke  GetTextExtentPoint32, hDC, addr szDateBuf, ecx, addr gTsz
    mov     eax, cxCli
    sub     eax, gTsz.x
    sar     eax, 1
    mov     tX, eax
    mov     ebx, cyCli
    sub     ebx, 82
    invoke  lstrlen, addr szDateBuf
    invoke  TextOut, hDC, tX, ebx, addr szDateBuf, eax   ; [7]
    invoke  DeleteObject, hFont

    ; [7] Time line - warm white TextOut
    invoke  CreateFont, 34,0,0,0,FW_BOLD,0,0,0,DEFAULT_CHARSET,
                        OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,
                        CLEARTYPE_QUALITY,DEFAULT_PITCH,0
    mov     hFont, eax
    invoke  SelectObject, hDC, hFont
    invoke  SetTextColor, hDC, 0E1F5FFh   ; warm near-white
    invoke  SetBkMode,    hDC, TRANSPARENT

    invoke  lstrlen, addr szTimeBuf
    mov     ecx, eax
    invoke  GetTextExtentPoint32, hDC, addr szTimeBuf, ecx, addr gTsz
    mov     eax, cxCli
    sub     eax, gTsz.x
    sar     eax, 1
    mov     tX, eax
    mov     ebx, cyCli
    sub     ebx, 52
    invoke  lstrlen, addr szTimeBuf
    invoke  TextOut, hDC, tX, ebx, addr szTimeBuf, eax   ; [7]
    invoke  DeleteObject, hFont

    ret
DrawClock endp

;-----------------------------------------------------------
; [1][4] WriteLog  flag  (0=start, 1=stop)
;        FILE HANDLING: CreateFile / WriteFile / CloseHandle
; [5]    Condition on flag
;-----------------------------------------------------------
WriteLog proc flag:DWORD
    .if flag == 0              ; [5] open + write start
        invoke CreateFile, addr szLogFile,
               GENERIC_WRITE, 0, NULL,
               CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL
        mov  hLog, eax
        invoke WriteFile, hLog, addr szLogStart,
               LENGTHOF szLogStart - 1, addr dwWritten, NULL
    .else                      ; [5] write stop + close
        invoke WriteFile, hLog, addr szLogStop,
               LENGTHOF szLogStop - 1, addr dwWritten, NULL
        invoke CloseHandle, hLog
    .endif
    ret
WriteLog endp

;-----------------------------------------------------------
; [3][4] IntExHandler  (C calling convention = cdecl)
;
;   Raw SEH handler placed on the fs:[0] chain before each
;   INT 21h / INT 10h call.  Win32 protected mode cannot
;   dispatch these through the real-mode IDT; the CPU raises
;   an exception instead.  This handler:
;     1. Receives the faulting CONTEXT via pContext.
;     2. Adds 2 to CONTEXT.Eip (INT xx = 2 bytes: CD + n).
;     3. Returns 0 (ExceptionContinueExecution) so the OS
;        resumes at the instruction after the INT.
;
;   cdecl is required: the Windows exception dispatcher
;   uses __cdecl (caller cleans the 4-argument stack).
;   CONTEXT.Eip is at offset 0xB8 in the x86 CONTEXT struct.
;-----------------------------------------------------------
IntExHandler proc C pRecord:DWORD, pFrame:DWORD, pContext:DWORD, pDispatch:DWORD
    mov  esi, pContext
    add  dword ptr [esi + 0B8h], 2   ; skip 2-byte INT opcode
    xor  eax, eax                    ; ExceptionContinueExecution
    ret
IntExHandler endp

;-----------------------------------------------------------
; [3][4] TimerProc
;
;   winmm timer-interrupt callback (fires every 1000 ms on a
;   dedicated OS timer-interrupt thread).  Calls PostMessage
;   so all GDI work stays on the main thread.
;-----------------------------------------------------------
TimerProc proc uTimerID:DWORD, uMsg:DWORD, dwUser:DWORD, dw1:DWORD, dw2:DWORD
    invoke PostMessage, hWnd, WM_USER, 0, 0
    ret
TimerProc endp

;-----------------------------------------------------------
; [4][5] WndProc - window procedure
;-----------------------------------------------------------
WndProc proc hW:HWND, uMsg:UINT, wParam:WPARAM, lParam:LPARAM
    LOCAL ps:PAINTSTRUCT
    LOCAL hDC:HDC

    .if uMsg == WM_SIZE                ; [5] track client size
        mov     eax, lParam
        movzx   ecx, ax
        mov     cxCli, ecx
        shr     eax, 16
        movzx   ecx, ax
        mov     cyCli, ecx

    .elseif uMsg == WM_ERASEBKGND     ; [5] suppress flicker
        mov eax, 1
        ret

    .elseif uMsg == WM_USER            ; [3] timer-interrupt tick
        invoke  InvalidateRect, hW, NULL, TRUE

    .elseif uMsg == WM_PAINT           ; [5]
        invoke  BeginPaint, hW, addr ps
        mov     hDC, eax
        invoke  DrawClock, hDC         ; [4] call procedure
        invoke  EndPaint,  hW, addr ps

    .elseif uMsg == WM_DESTROY         ; [5]
        ; [3] stop timer interrupt
        .if hTimerID != 0
            invoke  timeKillEvent, hTimerID
            invoke  timeEndPeriod, 1
            mov     hTimerID, 0
        .endif
        ; [1] close log file
        invoke  WriteLog, 1
        invoke  PostQuitMessage, 0

    .else
        invoke  DefWindowProc, hW, uMsg, wParam, lParam
        ret
    .endif

    xor eax, eax
    ret
WndProc endp

;-----------------------------------------------------------
; [4][6] WinMain - entry point
;-----------------------------------------------------------
WinMain proc
    invoke  GetModuleHandle, NULL
    mov     hInst, eax

    ; -------------------------------------------------------
    ; [3] INTERRUPT & BIOS DEMONSTRATION
    ;
    ;   INT 21h  AH=2Ch  DOS  - Get System Time
    ;     Real-mode: CH=hours, CL=minutes, DH=seconds
    ;   INT 10h  AH=0Fh  BIOS - Get Current Video Mode
    ;     Real-mode: AL=mode, AH=columns, BH=active page
    ;
    ;   In Win32 protected mode these faults are caught by
    ;   IntExHandler (raw SEH on fs:[0] chain).  The handler
    ;   advances EIP past each 2-byte INT instruction and
    ;   returns ExceptionContinueExecution (0), so execution
    ;   continues normally at the next statement.
    ; -------------------------------------------------------
    assume fs:nothing

    push    offset IntExHandler        ; install SEH handler
    push    dword ptr fs:[0]           ; push previous chain head
    mov     dword ptr fs:[0], esp      ; fs:[0] -> our frame

    mov     ah, 2Ch
    int     21h                        ; [3] INT 21h: DOS interrupt

    mov     ah, 0Fh
    int     10h                        ; [3] INT 10h: BIOS interrupt

    pop     dword ptr fs:[0]           ; restore previous handler
    add     esp, 4

    ; [1] Open log file (file handling)
    invoke  WriteLog, 0

    ; Register window class
    mov     gWc.cbSize,       sizeof WNDCLASSEX
    mov     gWc.style,        CS_HREDRAW or CS_VREDRAW
    mov     gWc.lpfnWndProc,  offset WndProc
    mov     gWc.cbClsExtra,   0
    mov     gWc.cbWndExtra,   0
    push    hInst
    pop     gWc.hInstance
    invoke  LoadIcon,   NULL, IDI_APPLICATION
    mov     gWc.hIcon,   eax
    mov     gWc.hIconSm, eax
    invoke  LoadCursor, NULL, IDC_ARROW
    mov     gWc.hCursor, eax
    invoke  CreateSolidBrush, 0CDE2F0h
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

    ; [3] Start timer interrupt (timeSetEvent = winmm)
    invoke  timeBeginPeriod, 1
    invoke  timeSetEvent, 1000, 1, addr TimerProc, 0, TIME_PERIODIC
    mov     hTimerID, eax

    ; [6] Message pump loop
msgLoop:
    invoke  GetMessage, addr gMsg, NULL, 0, 0
    test    eax, eax
    jz      msgDone                    ; [5] WM_QUIT -> exit
    invoke  TranslateMessage, addr gMsg
    invoke  DispatchMessage,  addr gMsg
    jmp     msgLoop                    ; [6] loop back
msgDone:
    invoke  ExitProcess, 0
WinMain endp

start:
    call    WinMain
end start
