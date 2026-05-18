;===========================================================
; COAL Clock - Fullscreen Screensaver - Final Project
; [1] File Handling   [2] Color+Text Mode  [3] Interrupts/BIOS
; [4] Procedures      [5] Conditions       [6] Loops
; [7] Text Mode UI
;===========================================================
.386
.model flat, stdcall
option casemap:none

include C:\masm32\include\windows.inc
include C:\masm32\include\kernel32.inc
include C:\masm32\include\user32.inc
include C:\masm32\include\gdi32.inc
includelib C:\masm32\lib\kernel32.lib
includelib C:\masm32\lib\user32.lib
includelib C:\masm32\lib\gdi32.lib

; [2] Colors  COLORREF = R | (G<<8) | (B<<16)
CLR_BG     equ 000000h
CLR_BORDER equ 00FFFF00h
CLR_TITLE  equ 00FFFFFFh
CLR_NUM    equ 0000FFFFh
CLR_INFO   equ 0000FF00h
CLR_HINT   equ 00808080h
CLR_HANDH  equ 00FFFFFFh
CLR_HANDM  equ 00FFFF00h
CLR_HANDS  equ 000000FFh
TIMER_ID   equ 1

.data
szClass  db "CoalClockScr",0
szTitle  db "COAL Clock",0
szFont   db "Courier New",0

; [1] FILE HANDLING strings
szLogFile  db "clock_log.txt",0
szLogStart db "Session started.",13,10,0
szLogStop  db "Session ended.",  13,10,0

; [3] BIOS/DOS INTERRUPT REFERENCE
; Real-mode DOS equivalents (cannot execute in Win32 protected mode):
;   INT 21h AH=09h : mov ah,09h | mov dx,offset str | int 21h
;   INT 10h AH=0Fh : mov ah,0Fh | int 10h  (get video mode)
; Win32 uses SYSENTER/INT 2Eh internally for all API calls.

szTimeHdr db "Time : ",0
szDateHdr db "Date : ",0
szHint    db "[ Move mouse or press any key to exit ]",0

pDays dd offset szSun,offset szMon,offset szTue,offset szWed
      dd offset szThu,offset szFri,offset szSat
szSun  db "Sunday",0
szMon  db "Monday",0
szTue  db "Tuesday",0
szWed  db "Wednesday",0
szThu  db "Thursday",0
szFri  db "Friday",0
szSat  db "Saturday",0

pMonths dd 0
        dd offset szJan
        dd offset szFeb
        dd offset szMar
        dd offset szApr
        dd offset szMayM
        dd offset szJun
        dd offset szJul
        dd offset szAug
        dd offset szSep
        dd offset szOct
        dd offset szNov
        dd offset szDec
szJan  db "January",0
szFeb  db "February",0
szMar  db "March",0
szApr  db "April",0
szMayM db "May",0
szJun  db "June",0
szJul  db "July",0
szAug  db "August",0
szSep  db "September",0
szOct  db "October",0
szNov  db "November",0
szDec  db "December",0

; Index 0=12 o'clock ... 11=11 o'clock
pNums  dd offset szN12
       dd offset szN1
       dd offset szN2
       dd offset szN3
       dd offset szN4
       dd offset szN5
       dd offset szN6
       dd offset szN7
       dd offset szN8
       dd offset szN9
       dd offset szN10
       dd offset szN11
szN1   db "1",0
szN2   db "2",0
szN3   db "3",0
szN4   db "4",0
szN5   db "5",0
szN6   db "6",0
szN7   db "7",0
szN8   db "8",0
szN9   db "9",0
szN10  db "10",0
szN11  db "11",0
szN12  db "12",0

; Outer ring: number positions (virtual grid 80 cols x 40 rows)
; Center (38,10)  R_col=14  R_row=7
;         12   1   2   3   4   5   6   7   8   9  10  11
hourRow db  3,  4,  7, 10, 13, 16, 17, 16, 13, 10,  7,  4
hourCol db 37, 45, 51, 53, 51, 45, 37, 29, 23, 21, 23, 29

; Inner ring: hand tip positions
;         12   1   2   3   4   5   6   7   8   9  10  11
handRow db  6,  6,  8, 10, 12, 13, 14, 13, 12, 10,  8,  6
handCol db 38, 42, 45, 46, 45, 42, 38, 34, 31, 30, 31, 34

.data?
hInst     DWORD ?
hWnd      HWND  ?
hFont     DWORD ?
hLog      HANDLE ?
dwWritten DWORD ?
gSysTime  SYSTEMTIME <>
scrW      DWORD ?
scrH      DWORD ?
charW     DWORD ?
charH     DWORD ?
oldMX     DWORD ?
oldMY     DWORD ?
ignMov    DWORD ?
; Shared buffer for single-char and number output
buf       db 16 dup(?)

WndProc   proto :HWND,:UINT,:WPARAM,:LPARAM
DrawClock proto :HDC
WriteLog  proto :DWORD
ParseArgs proto

;===========================================================
.code
;===========================================================

;-----------------------------------------------------------
; [4] WriteLog  flag (0=start,1=stop)
; [1] FILE HANDLING
;-----------------------------------------------------------
WriteLog proc flag:DWORD
    .if flag == 0                    ; [5] Condition
        invoke CreateFile,
               addr szLogFile,GENERIC_WRITE,0,NULL,
               CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,NULL
        mov  hLog, eax
        invoke WriteFile, hLog,
               addr szLogStart,LENGTHOF szLogStart-1,
               addr dwWritten,NULL
    .else                            ; [5] Condition
        invoke WriteFile, hLog,
               addr szLogStop,LENGTHOF szLogStop-1,
               addr dwWritten,NULL
        invoke CloseHandle, hLog
    .endif
    ret
WriteLog endp

;-----------------------------------------------------------
; [4] ParseArgs - check /s /c /p screensaver flags
; [5] Conditions  [6] Loop over cmdline string
; Returns eax=1 run, eax=0 exit
;-----------------------------------------------------------
ParseArgs proc
    invoke GetCommandLine
    mov  esi, eax
    ; [6] Loop: skip past executable name
skipExe:
    movzx eax, byte ptr [esi]
    .if eax == 0                     ; [5] no args
        mov eax, 1
        ret
    .endif
    inc  esi
    .if eax == ' '                   ; [5] found space
        jmp  findArg
    .endif
    jmp  skipExe
findArg:
    movzx eax, byte ptr [esi]
    .if eax == 0
        mov eax, 1
        ret
    .endif
    .if eax == ' '
        inc esi
        jmp findArg
    .endif
    .if eax == '/'
        inc  esi
        movzx eax, byte ptr [esi]
        .if eax == 's' || eax == 'S' ; [5] /s -> start
            mov eax, 1
            ret
        .elseif eax == 'c' || eax == 'C' ; [5] /c -> config
            mov eax, 0
            ret
        .elseif eax == 'p' || eax == 'P' ; [5] /p -> preview
            mov eax, 0
            ret
        .endif
    .endif
    mov eax, 1
    ret
ParseArgs endp

;-----------------------------------------------------------
; [4] DrawClock  hdc
; [2] Draws colored text clock using GDI TextOut
; [5] Conditions for hand overlaps
; [6] Loops for numbers and string lengths
;-----------------------------------------------------------
DrawClock proc hdc:HDC
    LOCAL hPos:DWORD,mPos:DWORD,sPos:DWORD
    LOCAL idx:DWORD,px:DWORD,py:DWORD,sLen:DWORD
    LOCAL yr1:DWORD,yr2:DWORD,yr3:DWORD,yr4:DWORD
    LOCAL rc:RECT
    LOCAL hBr:DWORD,hPen:DWORD,hOld:DWORD,hOldBr:DWORD

    ; [2] Fill background black
    invoke SetRect, addr rc, 0, 0, scrW, scrH
    invoke CreateSolidBrush, CLR_BG
    mov  hBr, eax
    invoke FillRect, hdc, addr rc, hBr
    invoke DeleteObject, hBr

    invoke SelectObject, hdc, hFont
    invoke SetBkMode,    hdc, TRANSPARENT

    ; [2] Cyan border pen + black fill brush
    invoke CreatePen, PS_SOLID, 3, CLR_BORDER
    mov  hPen, eax
    invoke SelectObject, hdc, hPen
    mov  hOld, eax
    invoke CreateSolidBrush, CLR_BG
    mov  hBr, eax
    invoke SelectObject, hdc, hBr
    mov  hOldBr, eax

    ; Border rectangle 1 char inset
    mov  eax, scrW
    sub  eax, charW
    mov  px, eax
    mov  eax, scrH
    sub  eax, charH
    mov  py, eax
    invoke Rectangle, hdc, charW, charH, px, py

    ; Separator at virtual row 21
    mov  eax, 21
    imul eax, scrH
    xor  edx, edx
    mov  ebx, 40
    div  ebx
    mov  py, eax
    invoke MoveToEx, hdc, charW, py, NULL
    mov  eax, scrW
    sub  eax, charW
    invoke LineTo, hdc, eax, py

    invoke SelectObject, hdc, hOld
    invoke SelectObject, hdc, hOldBr
    invoke DeleteObject, hPen
    invoke DeleteObject, hBr

    ; [2] White title
    invoke SetTextColor, hdc, CLR_TITLE
    mov  eax, scrW
    shr  eax, 1
    sub  eax, 50
    invoke TextOut, hdc, eax, 0, addr szTitle, 10

    ; [6] Loop: draw clock number labels
    invoke SetTextColor, hdc, CLR_NUM    ; [2] Yellow
    mov  idx, 0
numLoop:
    .if idx >= 12                        ; [5] done
        jmp numDone
    .endif
    mov  esi, idx
    movzx eax, hourCol[esi]
    imul eax, scrW
    xor  edx, edx
    mov  ebx, 80
    div  ebx
    mov  px, eax
    movzx eax, hourRow[esi]
    imul eax, scrH
    xor  edx, edx
    mov  ebx, 40
    div  ebx
    mov  py, eax
    mov  edi, [pNums + esi*4]
    ; [6] Measure string length
    mov  ebx, 0
lenLoop:
    movzx eax, byte ptr [edi + ebx]
    .if eax == 0                         ; [5] null
        jmp  lenDone
    .endif
    inc  ebx
    jmp  lenLoop
lenDone:
    invoke TextOut, hdc, px, py, edi, ebx
    inc  idx
    jmp  numLoop
numDone:

    ; Center dot
    invoke SetTextColor, hdc, CLR_HANDH
    mov  eax, 38
    imul eax, scrW
    xor  edx, edx
    mov  ebx, 80
    div  ebx
    mov  px, eax
    mov  eax, 10
    imul eax, scrH
    xor  edx, edx
    mov  ebx, 40
    div  ebx
    mov  py, eax
    mov  buf[0], 249
    invoke TextOut, hdc, px, py, addr buf, 1

    ; Get current time
    invoke GetLocalTime, addr gSysTime

    ; Hand positions 0..11
    movzx eax, gSysTime.wHour
    xor  edx, edx
    mov  ebx, 12
    div  ebx
    mov  hPos, edx

    movzx eax, gSysTime.wMinute
    xor  edx, edx
    mov  ebx, 5
    div  ebx
    mov  mPos, eax

    movzx eax, gSysTime.wSecond
    xor  edx, edx
    mov  ebx, 5
    div  ebx
    mov  sPos, eax

    ; Helper macro: load hand pixel position into px,py
    ; Second hand [2] red
    invoke SetTextColor, hdc, CLR_HANDS
    mov  esi, sPos
    movzx eax, handCol[esi]
    imul eax, scrW
    xor  edx, edx
    mov  ebx, 80
    div  ebx
    mov  px, eax
    movzx eax, handRow[esi]
    imul eax, scrH
    xor  edx, edx
    mov  ebx, 40
    div  ebx
    mov  py, eax
    mov  buf[0], 'o'
    invoke TextOut, hdc, px, py, addr buf, 1

    ; Minute hand [2] cyan  [5] overlap check
    invoke SetTextColor, hdc, CLR_HANDM
    mov  esi, mPos
    movzx eax, handCol[esi]
    imul eax, scrW
    xor  edx, edx
    mov  ebx, 80
    div  ebx
    mov  px, eax
    movzx eax, handRow[esi]
    imul eax, scrH
    xor  edx, edx
    mov  ebx, 40
    div  ebx
    mov  py, eax
    mov  eax, mPos
    mov  ebx, sPos
    .if eax == ebx                       ; [5] overlaps second
        mov buf[0], 'X'
    .else
        mov buf[0], '+'
    .endif
    invoke TextOut, hdc, px, py, addr buf, 1

    ; Hour hand [2] white  [5] 4 overlap cases
    invoke SetTextColor, hdc, CLR_HANDH
    mov  esi, hPos
    movzx eax, handCol[esi]
    imul eax, scrW
    xor  edx, edx
    mov  ebx, 80
    div  ebx
    mov  px, eax
    movzx eax, handRow[esi]
    imul eax, scrH
    xor  edx, edx
    mov  ebx, 40
    div  ebx
    mov  py, eax
    mov  eax, hPos
    mov  ebx, mPos
    mov  ecx, sPos
    .if eax == ebx && eax == ecx         ; [5] all three
        mov buf[0], '*'
    .elseif eax == ebx                   ; [5] hour+minute
        mov buf[0], '#'
    .elseif eax == ecx                   ; [5] hour+second
        mov buf[0], '@'
    .else
        mov buf[0], 254
    .endif
    invoke TextOut, hdc, px, py, addr buf, 1

    ; --- Info panel ---
    ; [2] Green time display
    invoke SetTextColor, hdc, CLR_INFO
    mov  eax, 22
    imul eax, scrH
    xor  edx, edx
    mov  ebx, 40
    div  ebx
    mov  py, eax
    mov  eax, 28
    imul eax, scrW
    xor  edx, edx
    mov  ebx, 80
    div  ebx
    mov  px, eax
    invoke TextOut, hdc, px, py, addr szTimeHdr, 7

    ; Build HH:MM:SS string, save digits before invoke clobbers edx
    movzx eax, gSysTime.wHour
    xor  edx, edx
    mov  ebx, 10
    div  ebx
    add  eax, '0'
    mov  buf[0], al
    add  edx, '0'
    mov  buf[1], dl
    mov  buf[2], ':'
    movzx eax, gSysTime.wMinute
    xor  edx, edx
    mov  ebx, 10
    div  ebx
    add  eax, '0'
    mov  buf[3], al
    add  edx, '0'
    mov  buf[4], dl
    mov  buf[5], ':'
    movzx eax, gSysTime.wSecond
    xor  edx, edx
    mov  ebx, 10
    div  ebx
    add  eax, '0'
    mov  buf[6], al
    add  edx, '0'
    mov  buf[7], dl
    mov  eax, charW
    imul eax, 7
    add  px, eax
    invoke TextOut, hdc, px, py, addr buf, 8

    ; [2] Green date display
    mov  eax, 25
    imul eax, scrH
    xor  edx, edx
    mov  ebx, 40
    div  ebx
    mov  py, eax
    mov  eax, 28
    imul eax, scrW
    xor  edx, edx
    mov  ebx, 80
    div  ebx
    mov  px, eax
    invoke TextOut, hdc, px, py, addr szDateHdr, 7

    mov  eax, charW
    imul eax, 7
    add  px, eax

    ; Day name
    movzx eax, gSysTime.wDayOfWeek
    mov  esi, [pDays + eax*4]
    ; [6] measure day name
    mov  ebx, 0
dayLen:
    movzx eax, byte ptr [esi + ebx]
    .if eax == 0                         ; [5]
        jmp dayLenDone
    .endif
    inc  ebx
    jmp  dayLen
dayLenDone:
    invoke TextOut, hdc, px, py, esi, ebx
    mov  eax, ebx
    imul eax, charW
    add  px, eax
    mov  buf[0], ' '
    invoke TextOut, hdc, px, py, addr buf, 1
    mov  eax, charW
    add  px, eax

    ; Day number
    movzx eax, gSysTime.wDay
    xor  edx, edx
    mov  ebx, 10
    div  ebx
    add  eax, '0'
    mov  buf[0], al
    add  edx, '0'
    mov  buf[1], dl
    mov  buf[2], ' '
    invoke TextOut, hdc, px, py, addr buf, 3
    mov  eax, charW
    imul eax, 3
    add  px, eax

    ; Month name
    movzx eax, gSysTime.wMonth
    mov  esi, [pMonths + eax*4]
    mov  ebx, 0
monLen:                                  ; [6] Loop
    movzx eax, byte ptr [esi + ebx]
    .if eax == 0                         ; [5]
        jmp monLenDone
    .endif
    inc  ebx
    jmp  monLen
monLenDone:
    invoke TextOut, hdc, px, py, esi, ebx
    mov  eax, ebx
    imul eax, charW
    add  px, eax
    mov  buf[0], ' '
    invoke TextOut, hdc, px, py, addr buf, 1
    mov  eax, charW
    add  px, eax

    ; Year - compute all 4 digits before any invoke (edx clobbered)
    movzx eax, gSysTime.wYear
    xor  edx, edx
    mov  ebx, 1000
    div  ebx
    add  eax, '0'
    mov  yr1, eax
    mov  eax, edx
    xor  edx, edx
    mov  ebx, 100
    div  ebx
    add  eax, '0'
    mov  yr2, eax
    mov  eax, edx
    xor  edx, edx
    mov  ebx, 10
    div  ebx
    add  eax, '0'
    mov  yr3, eax
    add  edx, '0'
    mov  yr4, edx
    mov  eax, yr1
    mov  buf[0], al
    mov  eax, yr2
    mov  buf[1], al
    mov  eax, yr3
    mov  buf[2], al
    mov  eax, yr4
    mov  buf[3], al
    invoke TextOut, hdc, px, py, addr buf, 4

    ; Hint at bottom
    invoke SetTextColor, hdc, CLR_HINT
    mov  eax, scrW
    shr  eax, 1
    sub  eax, 150
    mov  px, eax
    mov  eax, 38
    imul eax, scrH
    xor  edx, edx
    mov  ebx, 40
    div  ebx
    invoke TextOut, hdc, px, eax, addr szHint, LENGTHOF szHint-1

    ret
DrawClock endp

;-----------------------------------------------------------
; [4] WndProc - window message handler
; [5] Conditions on each message type
;-----------------------------------------------------------
WndProc proc hW:HWND, uMsg:UINT, wParam:WPARAM, lParam:LPARAM
    LOCAL ps:PAINTSTRUCT
    LOCAL pt:POINT

    .if uMsg == WM_CREATE                ; [5]
        invoke SetTimer, hW, TIMER_ID, 500, NULL
        invoke GetCursorPos, addr pt
        mov  eax, pt.x
        mov  oldMX, eax
        mov  eax, pt.y
        mov  oldMY, eax
        mov  ignMov, 8
        mov  eax, 0
        ret

    .elseif uMsg == WM_TIMER             ; [5] 500ms tick
        invoke InvalidateRect, hW, NULL, FALSE
        mov  eax, 0
        ret

    .elseif uMsg == WM_PAINT             ; [5] draw
        invoke BeginPaint, hW, addr ps
        invoke DrawClock, eax
        invoke EndPaint, hW, addr ps
        mov  eax, 0
        ret

    .elseif uMsg == WM_KEYDOWN           ; [5] any key exits
        invoke PostQuitMessage, 0
        mov  eax, 0
        ret

    .elseif uMsg == WM_LBUTTONDOWN       ; [5] click exits
        invoke PostQuitMessage, 0
        mov  eax, 0
        ret

    .elseif uMsg == WM_MOUSEMOVE         ; [5] movement exits
        .if ignMov > 0
            dec ignMov
        .else
            invoke GetCursorPos, addr pt
            mov  eax, pt.x
            .if eax != oldMX             ; [5]
                invoke PostQuitMessage, 0
            .else
                mov  eax, pt.y
                .if eax != oldMY         ; [5]
                    invoke PostQuitMessage, 0
                .endif
            .endif
        .endif
        mov  eax, 0
        ret

    .elseif uMsg == WM_DESTROY           ; [5] cleanup
        invoke KillTimer, hW, TIMER_ID
        invoke WriteLog, 1
        invoke PostQuitMessage, 0
        mov  eax, 0
        ret
    .endif

    invoke DefWindowProc, hW, uMsg, wParam, lParam
    ret
WndProc endp

;-----------------------------------------------------------
; Entry point - WinMain
; [6] Message loop
;-----------------------------------------------------------
WinMain proc
    LOCAL wc:WNDCLASSEX
    LOCAL msg:MSG
    LOCAL fontH:DWORD

    invoke GetModuleHandle, NULL
    mov  hInst, eax

    ; [5] Check screensaver flag
    invoke ParseArgs
    .if eax == 0
        invoke ExitProcess, 0
    .endif

    ; [1] Open log file
    invoke WriteLog, 0

    ; Screen dimensions
    invoke GetSystemMetrics, SM_CXSCREEN
    mov  scrW, eax
    invoke GetSystemMetrics, SM_CYSCREEN
    mov  scrH, eax

    ; Character cell size for virtual 80x40 grid
    mov  eax, scrW
    xor  edx, edx
    mov  ebx, 80
    div  ebx
    mov  charW, eax
    mov  eax, scrH
    xor  edx, edx
    mov  ebx, 40
    div  ebx
    mov  charH, eax
    mov  fontH, eax

    ; [2] Create Courier New bold font scaled to screen
    invoke CreateFont,
           fontH, 0, 0, 0, 700,
           FALSE, FALSE, FALSE,
           0, 0, 0, 0, 49,
           addr szFont
    mov  hFont, eax

    ; Register window class
    mov  wc.cbSize,        sizeof WNDCLASSEX
    mov  wc.style,         CS_HREDRAW OR CS_VREDRAW
    mov  wc.lpfnWndProc,   offset WndProc
    mov  wc.cbClsExtra,    0
    mov  wc.cbWndExtra,    0
    mov  eax, hInst
    mov  wc.hInstance,     eax
    invoke LoadCursor, NULL, IDC_ARROW
    mov  wc.hCursor,       eax
    invoke CreateSolidBrush, CLR_BG
    mov  wc.hbrBackground, eax
    mov  wc.lpszMenuName,  NULL
    mov  wc.lpszClassName, offset szClass
    invoke LoadIcon, NULL, IDI_APPLICATION
    mov  wc.hIcon,         eax
    mov  wc.hIconSm,       eax
    invoke RegisterClassEx, addr wc

    ; [7] Create fullscreen borderless window
    invoke CreateWindowEx,
           WS_EX_TOPMOST,
           addr szClass, addr szTitle,
           WS_POPUP OR WS_VISIBLE,
           0, 0, scrW, scrH,
           NULL, NULL, hInst, NULL
    mov  hWnd, eax

    invoke ShowWindow,  hWnd, SW_SHOWMAXIMIZED
    invoke UpdateWindow, hWnd
    invoke ShowCursor,  FALSE

    ; [6] MAIN MESSAGE LOOP
msgLoop:
    invoke GetMessage, addr msg, NULL, 0, 0
    .if eax == 0                         ; [5] WM_QUIT
        jmp  msgDone
    .endif
    invoke TranslateMessage, addr msg
    invoke DispatchMessage,  addr msg
    jmp  msgLoop
msgDone:

    invoke ShowCursor,   TRUE
    invoke DeleteObject, hFont
    invoke ExitProcess,  0
WinMain endp

start:
    call WinMain
end start
