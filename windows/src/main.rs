#![windows_subsystem = "windows"]
mod editor;
mod engine;
mod icons;
mod shell;
mod source;
mod workspace;
use editor::*;
use serde_json::{json, Value};
use std::{
    collections::BTreeSet,
    path::{Path, PathBuf},
    ptr::{null, null_mut},
};
use windows_sys::{
    core::w,
    Win32::{
        Foundation::*,
        Graphics::{
            Dwm::{DwmSetWindowAttribute, DWMWA_CAPTION_COLOR, DWMWA_USE_IMMERSIVE_DARK_MODE},
            Gdi::*,
        },
        System::{LibraryLoader::GetModuleHandleW, Ole::*},
        UI::{HiDpi::*, Input::KeyboardAndMouse::*, Shell::*, WindowsAndMessaging::*},
    },
};
use workspace::Workspace;

const ACTION: u32 = WM_APP + 100;
const ENGINE: u32 = ACTION + 1;
const REFRESH: u32 = ACTION + 2;
const EDITED: u32 = ACTION + 3;
const MARGIN: u32 = ACTION + 4;
const TYPED: u32 = ACTION + 5;
const EXIT: usize = 999;
fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain([0]).collect()
}
fn alert(hwnd: HWND, msg: &str, flags: u32) -> i32 {
    unsafe { MessageBoxW(hwnd, wide(msg).as_ptr(), w!("MARS for Windows"), flags) }
}

// Never borrow the workspace in a Win32 callback. SendMessage, menus and
// the system file picker all reenter this procedure synchronously.
unsafe extern "system" fn window(hwnd: HWND, msg: u32, w: usize, l: isize) -> isize {
    match msg {
        WM_CLOSE => {
            PostMessageW(hwnd, ACTION, EXIT, 0);
        }
        WM_DESTROY => PostQuitMessage(0),
        WM_ACTIVATEAPP if w != 0 => {
            PostMessageW(hwnd, REFRESH, 2, 0);
        }
        WM_SIZE => {
            PostMessageW(hwnd, REFRESH, 0, 0);
        }
        WM_GETMINMAXINFO => {
            let scale = GetDpiForWindow(hwnd) as i32;
            (*(l as *mut MINMAXINFO)).ptMinTrackSize = POINT {
                x: 840 * scale / 96,
                y: 580 * scale / 96,
            };
        }
        WM_DPICHANGED => {
            let r = &*(l as *const RECT);
            SetWindowPos(
                hwnd,
                null_mut(),
                r.left,
                r.top,
                r.right - r.left,
                r.bottom - r.top,
                SWP_NOZORDER | SWP_NOACTIVATE,
            );
            PostMessageW(hwnd, REFRESH, 1, 0);
        }
        WM_NOTIFY if w >= 1000 => {
            let n = &*(l as *const Notification);
            let id = n.hdr.hwndFrom as usize;
            match n.hdr.code {
                SCN_MODIFIED if n.modification & 3 != 0 => {
                    PostMessageW(hwnd, EDITED, id, 0);
                }
                SCN_CHARADDED => {
                    PostMessageW(hwnd, TYPED, id, n.ch as _);
                }
                SCN_MARGINCLICK => {
                    PostMessageW(hwnd, MARGIN, id, n.position);
                }
                SCN_UPDATEUI => {
                    PostMessageW(hwnd, REFRESH, 0, 0);
                }
                _ => {}
            }
        }
        WM_COMMAND if l == 0 => {
            PostMessageW(hwnd, ACTION, w & 65535, 0);
        }
        _ => return DefWindowProcW(hwnd, msg, w, l),
    }
    0
}
unsafe fn run() -> Result<(), String> {
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    OleInitialize(null());
    let instance = GetModuleHandleW(null());
    Scintilla_RegisterClasses(instance);
    let class = WNDCLASSW {
        lpfnWndProc: Some(window),
        hInstance: instance,
        hIcon: LoadIconW(instance, 1 as _),
        hCursor: LoadCursorW(null_mut(), IDC_ARROW),
        lpszClassName: w!("MarsWindows"),
        ..Default::default()
    };
    RegisterClassW(&class);
    let scale = GetDpiForSystem() as i32;
    let hwnd = CreateWindowExW(
        0,
        class.lpszClassName,
        w!("MARS for Windows"),
        WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN,
        CW_USEDEFAULT,
        0,
        (1400 * scale / 96).min(GetSystemMetrics(SM_CXSCREEN)),
        (940 * scale / 96).min(GetSystemMetrics(SM_CYSCREEN) - 52),
        null_mut(),
        null_mut(),
        instance,
        null(),
    );
    if hwnd.is_null() {
        return Err(std::io::Error::last_os_error().to_string());
    }
    DwmSetWindowAttribute(
        hwnd,
        DWMWA_USE_IMMERSIVE_DARK_MODE as u32,
        &1i32 as *const _ as _,
        4,
    );
    let (surface, tx) = shell::attach(hwnd as usize)?;
    let home = std::env::current_exe()
        .map_err(|e| e.to_string())?
        .parent()
        .unwrap()
        .to_owned();
    let engine=engine::Engine::start(hwnd,&home).map_err(|e|format!("Could not start the bundled MARS engine. Extract the complete ZIP before running MARS.exe.\n\n{e}"))?;
    let mut app = Workspace::new(hwnd, home, engine, tx);
    DragAcceptFiles(hwnd, 1);
    ShowWindow(hwnd, SW_SHOW);
    let mut m = MSG::default();
    let mut last = (0, 0);
    let mut dirty = true;
    loop {
        if dirty {
            let mut r = RECT::default();
            GetClientRect(hwnd, &mut r);
            if r.right > 0 && r.bottom > 0 {
                if last != (r.right, r.bottom) {
                    MoveWindow(surface.hwnd().0, 0, 0, r.right, r.bottom, 1);
                    last = (r.right, r.bottom);
                }
                app.render(r.right, r.bottom, GetDpiForWindow(hwnd) as f32 / 96.0);
            }
            dirty = false;
        }
        if GetMessageW(&mut m, null_mut(), 0, 0) <= 0 {
            break;
        }
        if m.hwnd == hwnd && (ACTION..=TYPED).contains(&m.message) {
            dirty = app.event(m.message, m.wParam, m.lParam);
        } else if app.intercept(&m) {
            dirty = true
        } else {
            TranslateMessage(&m);
            DispatchMessageW(&m);
        }
    }
    drop(app);
    drop(surface);
    OleUninitialize();
    Ok(())
}
fn main() {
    if let Err(err) = unsafe { run() } {
        alert(null_mut(), &err, MB_ICONERROR);
    }
}
