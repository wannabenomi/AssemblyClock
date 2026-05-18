;===========================================================
; COAL Assembly Clock - Final Project
; Assembler : MASM32
;
; [1] File Handling   - CreateFile, WriteFile, CloseHandle
; [2] Color+Text Mode - FillConsoleOutputCharacter/Attribute
; [3] Interrupts/BIOS - INT 21h & INT 10h shown in comments
;                       (DOS interrupts unavailable in Win32
;                        protected mode; Win32 API used instead)
; [4] Procedures      - PutCh, PrintStr, Print2, ClearScreen,
;                       DrawBorder, GetTime, DrawClock, WriteLog
; [5] Conditions      - .if / .elseif / .else throughout
; [6] Loops           - border, clear, labels, main loop
; [7] Text Mode UI    - 80x25 color console interface
;===========================================================

.386
.model flat, stdcall
option casemap:none

include C:\masm32\include\windows.inc
include C:\masm32\include\kernel32.inc
include C:\masm32\include\user32.inc
includelib C:\masm32\lib\kernel32.lib
includelib C:\masm32\lib\user32.lib

;-----------------------------------------------------------
; [2] Color attributes (foreground, black background)
;-----------------------------------------------------------
COL_BORDER  equ 03h   ; Cyan
COL_TITLE   equ 0Fh   ; Bright White
COL_NUM     equ 0Eh   ; Yellow
COL_INFO    equ 0Ah   ; Green
COL_PANEL   equ 00h   ; Black fill
COL_HINT    equ 08h   ; Dark Grey
COL_HAND_H  equ 0Fh   ; Bright White (hour)
COL_HAND_M  equ 0Bh   ; Light Cyan   (minute)
COL_HAND_S  equ 0Ch   ; Light Red    (second)

;-----------------------------------------------------------
; .data
;-----------------------------------------------------------
.data

; [1] File handling strings
szLogFile   db "clock_log.txt", 0
szLogStart  db "Clock session started.", 13, 10, 0
szLogStop   db "Clock session ended.",   13, 10, 0

; Intro shown via WriteConsole (Win32 replacement for INT 21h)
; NOTE [3]: In real-mode DOS this would use:
;   mov  ah, 09h
;   mov  dx, offset szIntro
;   int  21h          ; DOS interrupt - print string
; INT 10h AH=0Fh would get current video mode.
; In Win32 protected mode these interrupts are unavailable.
szIntro     db "  COAL Assembly Clock - Starting...", 13, 10
            db "  File, Color, Interrupts, Procedures,", 13, 10
            db "  Conditions, Loops, Text UI all present.", 13, 10, 0

szTitle     db " COAL ASSEMBLY CLOCK ", 0
szTimeLabel db "Time : ", 0
szDateLabel db "Date : ", 0
szHint      db "[ Press ESC to Exit ]", 0

; Day names
pDays  dd offset szSun, offset szMon, offset szTue, offset szWed
       dd offset szThu, offset szFri, offset szSat
szSun  db "Sunday",    0
szMon  db "Monday",    0
szTue  db "Tuesday",   0
szWed  db "Wednesday", 0
szThu  db "Thursday",  0
szFri  db "Friday",    0
szSat  db "Saturday",  0

; Month names (slot 0 unused)
pMonths dd 0
        dd offset szJan, offset szFeb, offset szMar
        dd offset szApr, offset szMayM, offset szJun
        dd offset szJul, offset szAug, offset szSep
        dd offset szOct, offset szNov, offset szDec
szJan  db "January",   0
szFeb  db "February",  0
szMar  db "March",     0
szApr  db "April",     0
szMayM db "May",       0
szJun  db "June",      0
szJul  db "July",      0
szAug  db "August",    0
szSep  db "September", 0
szOct  db "October",   0
szNov  db "November",  0
szDec  db "December",  0

; Clock face number strings
; Index 0 = 12 o'clock, index 1 = 1 o'clock, ..., index 11 = 11 o'clock
pNums  dd offset szN12, offset szN1,  offset szN2
       dd offset szN3,  offset szN4,  offset szN5
       dd offset szN6,  offset szN7,  offset szN8
       dd offset szN9,  offset szN10, offset szN11
szN1   db "1",  0
szN2   db "2",  0
szN3   db "3",  0
szN4   db "4",  0
szN5   db "5",  0
szN6   db "6",  0
szN7   db "7",  0
szN8   db "8",  0
szN9   db "9",  0
szN10  db "10", 0
szN11  db "11", 0
szN12  db "12", 0

; Outer ring: number label positions (proper circle)
; Center = (row 10, col 38)  R_row=7  R_col=14
;         12   1   2   3   4   5   6   7   8   9  10  11
hourRow db  3,  4,  7, 10, 13, 16, 17, 16, 13, 10,  7,  4
hourCol db 37, 45, 51, 53, 51, 45, 37, 29, 23, 21, 23, 29

; Inner ring: hand tip positions (at ~55% radius)
; Hands drawn HERE so they never overlap numbers
;         12   1   2   3   4   5   6   7   8   9  10  11
handRow db  6,  6,  8, 10, 12, 13, 14, 13, 12, 10,  8,  6
handCol db 38, 42, 45, 46, 45, 42, 38, 34, 31, 30, 31, 34

;-----------------------------------------------------------
; .data?
;-----------------------------------------------------------
.data?
hLog        HANDLE ?
dwWritten   DWORD  ?
gSysTime    SYSTEMTIME <>
hConsole    HANDLE ?
hConIn      HANDLE ?

;-----------------------------------------------------------
; Prototypes
;-----------------------------------------------------------
PutCh       proto :DWORD, :DWORD, :DWORD, :DWORD
PrintStr    proto :DWORD, :DWORD, :DWORD, :DWORD
Print2      proto :DWORD, :DWORD, :DWORD, :DWORD
ClearScreen proto
DrawBorder  proto
GetTime     proto
DrawClock   proto
WriteLog    proto :DWORD

;===========================================================
.code
;===========================================================

;-----------------------------------------------------------
; [4] PROCEDURE: PutCh
;     Draw one colored character at (row, col)
; [2] Uses Win32 console color API
;-----------------------------------------------------------
PutCh proc pChar:DWORD, pAttr:DWORD, pRow:DWORD, pCol:DWORD
    LOCAL coord:DWORD
    LOCAL written:DWORD
    LOCAL charBuf:DWORD

    ; COORD: low word = col (X), high word = row (Y)
    mov  eax, pRow
    shl  eax, 16
    mov  ax, word ptr pCol
    mov  coord, eax

    mov  eax, pChar
    mov  charBuf, eax
    invoke WriteConsoleOutputCharacter,
           hConsole, addr charBuf, 1, coord, addr written

    ; [2] Write color attribute
    invoke FillConsoleOutputAttribute,
           hConsole, pAttr, 1, coord, addr written
    ret
PutCh endp

;-----------------------------------------------------------
; [4] PROCEDURE: PrintStr  pStr, pAttr, pRow, pCol
; [6] LOOP through every character until null
;-----------------------------------------------------------
PrintStr proc pStr:DWORD, pAttr:DWORD, pRow:DWORD, pCol:DWORD
    LOCAL curCol:DWORD

    mov  eax, pCol
    mov  curCol, eax
    mov  esi, pStr

strLoop:                        ; [6] Loop
    movzx eax, byte ptr [esi]
    .if eax == 0                ; [5] Condition: stop at null
        jmp strDone
    .endif
    invoke PutCh, eax, pAttr, pRow, curCol
    inc  esi
    inc  curCol
    jmp  strLoop
strDone:
    ret
PrintStr endp

;-----------------------------------------------------------
; [4] PROCEDURE: Print2  num, pAttr, pRow, pCol
;     Print 2-digit number with leading zero
;-----------------------------------------------------------
Print2 proc num:DWORD, pAttr:DWORD, pRow:DWORD, pCol:DWORD
    LOCAL tens:DWORD, units:DWORD

    mov  eax, num
    xor  edx, edx
    mov  ebx, 10
    div  ebx
    add  eax, '0'
    mov  tens, eax
    add  edx, '0'
    mov  units, edx

    invoke PutCh, tens,  pAttr, pRow, pCol
    mov  eax, pCol
    inc  eax
    invoke PutCh, units, pAttr, pRow, eax
    ret
Print2 endp

;-----------------------------------------------------------
; [4] PROCEDURE: ClearScreen
; [2] Fill 80x25 with background color
;-----------------------------------------------------------
ClearScreen proc
    LOCAL written:DWORD
    LOCAL topLeft:DWORD
    LOCAL ci:CONSOLE_CURSOR_INFO

    mov  topLeft, 0    ; COORD(0,0)

    invoke FillConsoleOutputCharacter,
           hConsole, ' ', 2000, topLeft, addr written
    invoke FillConsoleOutputAttribute,
           hConsole, COL_PANEL, 2000, topLeft, addr written

    ; Hide cursor for clean UI [7]
    mov  ci.dwSize,   1
    mov  ci.bVisible, FALSE
    invoke SetConsoleCursorInfo, hConsole, addr ci
    ret
ClearScreen endp

;-----------------------------------------------------------
; [4] PROCEDURE: DrawBorder
; [6] LOOPS draw all four edges + separator
; [7] TEXT MODE UI - full 80x25 frame
;-----------------------------------------------------------
DrawBorder proc
    LOCAL idx:DWORD

    ; [6] Loop: top + bottom horizontal lines
    mov  idx, 1
horzLoop:
    .if idx >= 79              ; [5] Condition
        jmp horzDone
    .endif
    invoke PutCh, 0C4h, COL_BORDER,  0, idx
    invoke PutCh, 0C4h, COL_BORDER, 24, idx
    inc  idx
    jmp  horzLoop
horzDone:

    ; [6] Loop: left + right vertical lines
    mov  idx, 1
vertLoop:
    .if idx >= 24              ; [5] Condition
        jmp vertDone
    .endif
    invoke PutCh, 0B3h, COL_BORDER, idx,  0
    invoke PutCh, 0B3h, COL_BORDER, idx, 79
    inc  idx
    jmp  vertLoop
vertDone:

    ; Corners
    invoke PutCh, 0DAh, COL_BORDER,  0,  0
    invoke PutCh, 0BFh, COL_BORDER,  0, 79
    invoke PutCh, 0C0h, COL_BORDER, 24,  0
    invoke PutCh, 0D9h, COL_BORDER, 24, 79

    ; [7] Title
    invoke PrintStr, offset szTitle, COL_TITLE, 0, 29

    ; [6] Loop: separator at row 19
    mov  idx, 1
sepLoop:
    .if idx >= 79              ; [5] Condition
        jmp sepDone
    .endif
    invoke PutCh, 0C4h, COL_BORDER, 19, idx
    inc  idx
    jmp  sepLoop
sepDone:
    invoke PutCh, 0C3h, COL_BORDER, 19,  0
    invoke PutCh, 0B4h, COL_BORDER, 19, 79

    ; [7] Info panel static labels
    invoke PrintStr, offset szTimeLabel, COL_INFO, 20, 25
    invoke PrintStr, offset szDateLabel, COL_INFO, 22, 25
    invoke PrintStr, offset szHint,      COL_HINT, 23, 29
    ret
DrawBorder endp

;-----------------------------------------------------------
; [4] PROCEDURE: GetTime
;-----------------------------------------------------------
GetTime proc
    invoke GetLocalTime, addr gSysTime
    ret
GetTime endp

;-----------------------------------------------------------
; [4] PROCEDURE: DrawClock
; [2] Colored ASCII clock face
; [5] Conditions for hand overlaps
; [6] Nested loops for clear + label drawing
;-----------------------------------------------------------
DrawClock proc
    LOCAL hPos:DWORD, mPos:DWORD, sPos:DWORD
    LOCAL idx:DWORD,  curCol:DWORD
    LOCAL rr:DWORD,   cc:DWORD
    LOCAL rIdx:DWORD, cIdx:DWORD
    LOCAL yr1:DWORD,  yr2:DWORD,  yr3:DWORD, yr4:DWORD

    ; [6] Nested loops: clear clock area rows 1..18
    mov  rIdx, 1
clearRow:
    .if rIdx >= 19             ; [5] Condition
        jmp clearRowDone
    .endif
    mov  cIdx, 1
clearCol:
    .if cIdx >= 79             ; [5] Condition
        jmp clearColDone
    .endif
    invoke PutCh, ' ', COL_PANEL, rIdx, cIdx
    inc  cIdx
    jmp  clearCol
clearColDone:
    inc  rIdx
    jmp  clearRow
clearRowDone:

    invoke GetTime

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

    ; [6] Loop: draw hour labels 1..12
    mov  idx, 0
numLoop:
    .if idx >= 12              ; [5] Condition
        jmp numDone
    .endif
    mov  esi, idx
    mov  edi, [pNums + esi*4]
    movzx eax, hourRow[esi]
    mov  rr, eax
    movzx eax, hourCol[esi]
    mov  cc, eax
    movzx eax, byte ptr [edi]
    invoke PutCh, eax, COL_NUM, rr, cc
    movzx eax, byte ptr [edi+1]
    .if eax != 0               ; [5] Condition: two-digit?
        inc  cc
        invoke PutCh, eax, COL_NUM, rr, cc
    .endif
    inc  idx
    jmp  numLoop
numDone:

    ; Center dot
    invoke PutCh, 249, COL_HAND_H, 10, 38

    ; --- Hands drawn at INNER ring (handRow/handCol) ---
    ; Numbers are on the OUTER ring (hourRow/hourCol)
    ; so hands and numbers never overlap.

    ; [5] Second hand at inner ring  ('o' = tip)
    mov  esi, sPos
    movzx eax, handRow[esi]
    mov  rr, eax
    movzx eax, handCol[esi]
    mov  cc, eax
    invoke PutCh, 'o', COL_HAND_S, rr, cc

    ; [5] Minute hand - 'X' if overlaps second, '+' otherwise
    mov  esi, mPos
    movzx eax, handRow[esi]
    mov  rr, eax
    movzx eax, handCol[esi]
    mov  cc, eax
    mov  eax, mPos
    mov  ebx, sPos
    .if eax == ebx
        invoke PutCh, 'X', COL_HAND_M, rr, cc
    .else
        invoke PutCh, '+', COL_HAND_M, rr, cc
    .endif

    ; [5] Hour hand - 4 cases: all-overlap, H+M, H+S, alone
    mov  esi, hPos
    movzx eax, handRow[esi]
    mov  rr, eax
    movzx eax, handCol[esi]
    mov  cc, eax
    mov  eax, hPos
    mov  ebx, mPos
    mov  ecx, sPos
    .if eax == ebx && eax == ecx
        invoke PutCh, '*', COL_HAND_H, rr, cc
    .elseif eax == ebx
        invoke PutCh, '#', COL_HAND_H, rr, cc
    .elseif eax == ecx
        invoke PutCh, '@', COL_HAND_H, rr, cc
    .else
        invoke PutCh, 254, COL_HAND_H, rr, cc
    .endif

    ; Digital time HH:MM:SS
    movzx eax, gSysTime.wHour
    invoke Print2, eax, COL_INFO, 20, 32
    invoke PutCh, ':', COL_INFO, 20, 34
    movzx eax, gSysTime.wMinute
    invoke Print2, eax, COL_INFO, 20, 35
    invoke PutCh, ':', COL_INFO, 20, 37
    movzx eax, gSysTime.wSecond
    invoke Print2, eax, COL_INFO, 20, 38

    ; Date: DayName DD MonthName YYYY
    movzx eax, gSysTime.wDayOfWeek
    mov  esi, [pDays + eax*4]
    invoke PrintStr, esi, COL_INFO, 22, 32

    movzx eax, gSysTime.wDayOfWeek
    mov  esi, [pDays + eax*4]
    mov  curCol, 32
dayLen:                        ; [6] Loop: measure day name
    mov  al, [esi]
    .if al == 0                ; [5] Condition
        jmp dayLenDone
    .endif
    inc  esi
    inc  curCol
    jmp  dayLen
dayLenDone:
    invoke PutCh, ' ', COL_INFO, 22, curCol
    inc  curCol

    movzx eax, gSysTime.wDay
    invoke Print2, eax, COL_INFO, 22, curCol
    add  curCol, 3

    movzx eax, gSysTime.wMonth
    mov  esi, [pMonths + eax*4]
    invoke PrintStr, esi, COL_INFO, 22, curCol

    movzx eax, gSysTime.wMonth
    mov  esi, [pMonths + eax*4]
monLen:                        ; [6] Loop: measure month name
    mov  al, [esi]
    .if al == 0                ; [5] Condition
        jmp monLenDone
    .endif
    inc  esi
    inc  curCol
    jmp  monLen
monLenDone:
    invoke PutCh, ' ', COL_INFO, 22, curCol
    inc  curCol

    ; Year 4 digits
    ; IMPORTANT: all year digits saved before any invoke call,
    ; because invoke clobbers edx between divisions.
    movzx eax, gSysTime.wYear
    xor  edx, edx
    mov  ebx, 1000
    div  ebx              ; eax=thousands, edx=remainder
    add  eax, '0'
    mov  yr1, eax
    mov  eax, edx
    xor  edx, edx
    mov  ebx, 100
    div  ebx              ; eax=hundreds, edx=remainder
    add  eax, '0'
    mov  yr2, eax
    mov  eax, edx
    xor  edx, edx
    mov  ebx, 10
    div  ebx              ; eax=tens, edx=units
    add  eax, '0'
    mov  yr3, eax
    add  edx, '0'
    mov  yr4, edx         ; all digits saved, safe to invoke now
    invoke PutCh, yr1, COL_INFO, 22, curCol
    inc  curCol
    invoke PutCh, yr2, COL_INFO, 22, curCol
    inc  curCol
    invoke PutCh, yr3, COL_INFO, 22, curCol
    inc  curCol
    invoke PutCh, yr4, COL_INFO, 22, curCol
    ret
DrawClock endp

;-----------------------------------------------------------
; [4] PROCEDURE: WriteLog
; [1] FILE HANDLING - CreateFile, WriteFile, CloseHandle
; [5] Condition on flag (0=open/start, 1=stop/close)
;-----------------------------------------------------------
WriteLog proc flag:DWORD

    .if flag == 0              ; [5] Condition: session start
        invoke CreateFile,
               addr szLogFile,
               GENERIC_WRITE, 0, NULL,
               CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL
        mov  hLog, eax
        invoke WriteFile, hLog,
               addr szLogStart, LENGTHOF szLogStart - 1,
               addr dwWritten, NULL
    .else                      ; [5] Condition: session end
        invoke WriteFile, hLog,
               addr szLogStop, LENGTHOF szLogStop - 1,
               addr dwWritten, NULL
        invoke CloseHandle, hLog
    .endif
    ret
WriteLog endp

;-----------------------------------------------------------
; Entry point
;-----------------------------------------------------------
WinMain proc
    LOCAL ci:CONSOLE_CURSOR_INFO
    LOCAL written:DWORD

    ; Get console handles first
    invoke GetStdHandle, STD_OUTPUT_HANDLE
    mov  hConsole, eax
    invoke GetStdHandle, STD_INPUT_HANDLE
    mov  hConIn, eax
    invoke SetConsoleMode, hConIn, 0

    ; -------------------------------------------------------
    ; [3] INTERRUPT & BIOS REFERENCE
    ;
    ; In 16-bit real-mode DOS, these interrupts would run here:
    ;
    ;   INT 21h  AH=09h  (DOS - Print String)
    ;   ----------------------------------------
    ;   mov  ah, 09h
    ;   mov  dx, offset szIntro   ; string ends with '$'
    ;   int  21h
    ;
    ;   INT 10h  AH=0Fh  (BIOS - Get Video Mode)
    ;   ----------------------------------------
    ;   mov  ah, 0Fh
    ;   int  10h
    ;   ; AL = video mode, AH = columns, BH = active page
    ;
    ; Win32 protected mode does not support these; we use
    ; WriteConsole (which internally calls Windows syscall
    ; INT 2Eh / SYSENTER - the Win32 kernel interrupt).
    ; -------------------------------------------------------
    invoke WriteConsole, hConsole,
           addr szIntro, LENGTHOF szIntro - 1,
           addr written, NULL
    invoke Sleep, 1200

    ; [1] FILE HANDLING - open log, write start entry
    invoke WriteLog, 0

    ; [7] TEXT MODE UI - draw full 80x25 interface
    invoke ClearScreen
    invoke DrawBorder

    ; [6] MAIN LOOP - update every 200ms, exit on ESC
mainLoop:
    invoke DrawClock          ; [4] Call procedure
    invoke Sleep, 200
    invoke GetAsyncKeyState, 1Bh   ; VK_ESCAPE
    test  eax, 8000h
    jz    mainLoop            ; [5] Condition: not pressed -> loop

    ; ESC pressed: close log and exit
    invoke WriteLog, 1        ; [1] Write stop + CloseHandle

    mov  ci.dwSize,   10
    mov  ci.bVisible, TRUE
    invoke SetConsoleCursorInfo, hConsole, addr ci
    invoke ExitProcess, 0
WinMain endp

start:
    call WinMain
end start
