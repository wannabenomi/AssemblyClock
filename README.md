# COAL Final Project – Analog Clock

## Requirements Covered
| Requirement | Implementation |
|---|---|
| System Date & Time | `GetLocalTime` (Windows API) |
| Display Day, Month, Year, Time | Text drawn below clock face |
| Graphical Clock | Win32 GDI window with `Ellipse`, `LineTo` |
| Timer Interrupts | `SetTimer` → `WM_TIMER` fires every 1 second |

## Setup

### 1. Install MASM32 SDK
- Download: http://www.masm32.com/masmdl.htm
- Run installer → install to **C:\masm32** (use default path)

### 2. Build & Run
Open a Command Prompt in this folder and run:
```
build.bat
```
This assembles `clock.asm` → `clock.obj` → `clock.exe` and launches it.

## File Structure
```
clock.asm    ← x86 assembly source (MASM32)
build.bat    ← assembles and links to clock.exe
README.md    ← this file
```

## Key Assembly Concepts Used
- **x87 FPU** (`FSIN`, `FCOS`) for hand angle calculations
- **WIN32 API** via `invoke` macro (MASM32 style)
- **`SetTimer`** for 1-second timer interrupt (`WM_TIMER`)
- **`GetLocalTime`** for system date & time
- **GDI**: `CreatePen`, `Ellipse`, `LineTo`, `TextOut`, `CreateFont`
- **Message loop**: `GetMessage` / `DispatchMessage`
