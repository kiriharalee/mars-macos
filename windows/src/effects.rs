// Only the focused editor draws a caret. Scintilla still owns text, IME,
// selection and scrolling. The overlay never edits the document.
use super::*;
use std::{cell::RefCell, time::Instant};
#[derive(Clone)]
struct Fx {
    shape: i32,
    blink: i32,
    trail: i32,
    burst: i32,
    glow: i32,
    bg: u32,
    fg: u32,
    adaptive: bool,
    from: (i32, i32),
    to: (i32, i32),
    started: Instant,
    typed: bool,
}
thread_local! {static EFFECTS:RefCell<std::collections::HashMap<usize,Fx>>=RefCell::new(Default::default());}
const TIMER: usize = 0x4341;
pub(super) fn configure(ed: Editor, s: &State) {
    let mut motion = 1i32;
    unsafe {
        SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &mut motion as *mut _ as _, 0);
    }
    let enabled = |k| s.flag(k) && motion != 0;
    let select = |k| num(&s.options[k]);
    let shape = select("cursor");
    let blink = select("blink");
    let fx = Fx {
        shape,
        blink,
        trail: if enabled("trail") {
            select("trailKind") + 1
        } else {
            0
        },
        burst: if enabled("flash") {
            select("effect") + 1
        } else {
            0
        },
        glow: if s.flag("glow") {
            s.options["intensity"].as_i64().unwrap_or(2).clamp(0, 3) as i32
        } else {
            0
        },
        bg: s.color("canvas"),
        fg: s.color("caret"),
        adaptive: s.flag("adaptive"),
        from: (0, 0),
        to: (0, 0),
        started: Instant::now(),
        typed: false,
    };
    let custom =
        shape >= 3 || blink == 2 || fx.trail > 0 || fx.burst > 0 || fx.glow > 0 || fx.adaptive;
    unsafe {
        KillTimer(ed.0, TIMER);
        if !custom {
            RemoveWindowSubclass(ed.0, Some(paint), 1);
            EFFECTS.with_borrow_mut(|map| map.remove(&(ed.0 as usize)));
            return;
        }
        ed.send(SCI_SETCARETSTYLE, 0, 0);
        EFFECTS.with_borrow_mut(|map| map.insert(ed.0 as usize, fx));
        SetWindowSubclass(ed.0, Some(paint), 1, 0);
        InvalidateRect(ed.0, null(), 0);
    }
}
unsafe extern "system" fn paint(
    hwnd: HWND,
    msg: u32,
    w: usize,
    l: isize,
    _: usize,
    _: usize,
) -> isize {
    let key = hwnd as usize;
    if msg == WM_TIMER && w == TIMER {
        KillTimer(hwnd, TIMER);
        if GetFocus() == hwnd {
            InvalidateRect(hwnd, null(), 0);
        }
        return 0;
    }
    if msg == WM_NCDESTROY {
        EFFECTS.with_borrow_mut(|map| map.remove(&key));
    }
    if msg == WM_CHAR {
        EFFECTS.with_borrow_mut(|map| {
            if let Some(f) = map.get_mut(&key) {
                f.typed = true
            }
        });
    }
    let result = DefSubclassProc(hwnd, msg, w, l);
    if msg != WM_PAINT || GetFocus() != hwnd || IsWindowVisible(hwnd) == 0 {
        return result;
    }
    let ed = Editor(hwnd);
    let pos = ed.get(SCI_GETCURRENTPOS);
    let x = ed.send(SCI_POINTXFROMPOSITION, 0, pos) as i32;
    let y = ed.send(SCI_POINTYFROMPOSITION, 0, pos) as i32;
    let h = ed.send(SCI_TEXTHEIGHT, ed.line(), 0) as i32;
    let width = ed.send(SCI_TEXTWIDTH, 32, c"M".as_ptr() as _) as i32;
    let Some(f) = EFFECTS.with_borrow_mut(|map| {
        let f = map.get_mut(&key)?;
        if f.to != (x, y) {
            f.from = if f.to.1 == y && f.to.0.abs_diff(x) < 140 {
                f.to
            } else {
                (x, y)
            };
            f.to = (x, y);
            f.started = Instant::now();
        }
        if f.started.elapsed().as_millis() > 260 {
            f.typed = false;
        }
        Some(f.clone())
    }) else {
        return result;
    };
    let age = f.started.elapsed().as_millis() as i32;
    let fg = if f.adaptive {
        let style = ed.send(SCI_GETSTYLEAT, pos.saturating_sub(1), 0);
        (ed.send(SCI_STYLEGETFORE, style, 0) as u32).swap_bytes() >> 8
    } else {
        f.fg
    };
    let dc = GetDC(hwnd);
    let rect = |a, b, w, h, c: u32| {
        let brush = CreateSolidBrush(c.swap_bytes() >> 8);
        FillRect(
            dc,
            &RECT {
                left: a,
                top: b,
                right: a + w,
                bottom: b + h,
            },
            brush,
        );
        DeleteObject(brush);
    };
    let blend = |p: i32| shell::mix(f.bg, fg, p.clamp(0, 100) as _);
    let moving = age < 240 && (f.trail > 0 || f.burst > 0);
    if moving {
        let k = 240 - age;
        if f.trail > 0 {
            for i in 1..=6 {
                let a = x + (f.from.0 - x) * i * k / 1440;
                let thick = if f.trail == 4 { 2 } else { h * i / 10 };
                rect(
                    a,
                    y + h / 2 - thick / 2,
                    if f.trail == 3 { 1 } else { 3 },
                    thick,
                    blend((7 - i) * k / 25),
                );
            }
        }
        if f.burst > 0 && f.typed {
            let r = age / 13 + 2;
            for (dx, dy) in [(1, 1), (-1, 1), (1, -1), (-1, -1)] {
                let (u, v) = (x + dx * r, y + h / 2 + dy * r / 2);
                match f.burst {
                    2 => rect(u, v, 4, 1, blend(k / 3)),
                    3 => rect(u, v, 3, 3, if dx == dy { fg } else { 0x64dcff }),
                    4 => {
                        SetBkMode(dc, TRANSPARENT as _);
                        SetTextColor(dc, blend(k / 3).swap_bytes() >> 8);
                        TextOutW(dc, u, v, if dx == dy { w!("1") } else { w!("0") }, 1);
                    }
                    _ => rect(u, v, 2, 2, blend(k / 3)),
                }
            }
        }
    }
    let intensity = match f.blink {
        0 if age % 1060 > 530 => 0,
        2 => 70 + ((age as f32 / 260.).cos() * 30.) as i32,
        _ => 100,
    };
    if intensity > 0 {
        let color = blend(intensity);
        let x = if moving && age < 65 {
            x + (f.from.0 - x) * (65 - age) / 65
        } else {
            x
        };
        for n in (1..=f.glow).rev() {
            rect(x - n, y, 2 * n + 2, h, blend(intensity / (n * 4)));
        }
        match f.shape {
            2 => {
                InvertRect(
                    dc,
                    &RECT {
                        left: x,
                        top: y,
                        right: x + width,
                        bottom: y + h,
                    },
                );
            }
            3 => {
                rect(x, y, width, 1, color);
                rect(x, y + h - 1, width, 1, color);
                rect(x, y, 1, h, color);
                rect(x + width - 1, y, 1, h, color);
            }
            4 => rect(x, y + h - 2, width, 2, color),
            _ => rect(x, y, if f.shape == 1 { 4 } else { 2 }, h, color),
        }
    }
    ReleaseDC(hwnd, dc);
    if moving || f.blink != 1 {
        SetTimer(
            hwnd,
            TIMER,
            if moving {
                16
            } else if f.blink == 2 {
                55
            } else {
                531
            },
            None,
        );
    }
    result
}
