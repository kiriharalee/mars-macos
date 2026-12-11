// The Win32 host owns document HWNDs. NSH owns the workspace chrome and
// debugger, rendered by Direct2D on the same native window thread.
use nsh_core::prelude::*;
use nsh_platform_windows::{windows::Win32::Foundation::HWND, App, AppOptions, AppView, Root};
use std::{rc::Rc, sync::OnceLock};
use windows_sys::Win32::UI::WindowsAndMessaging::PostMessageW;

#[derive(Clone, Default, PartialEq)]
pub struct Cell {
    pub pixels: Vec<u32>,
    pub bounds: [i32; 4],
    pub label: String,
    pub fg: u32,
    pub bg: u32,
    pub action: usize,
    pub font: u8,
    pub size: i32,
    pub center: bool,
    pub radius: i32,
}
#[derive(Clone, Default, PartialEq)]
pub struct Frame {
    pub scale: f32,
    pub panels: [Vec<Cell>; 6],
}
pub type Output = async_channel::Sender<Frame>;
static BRIDGE: OnceLock<(usize, async_channel::Receiver<Frame>)> = OnceLock::new();

fn control(host: usize, c: Cell, z: f32) -> AnyElement {
    let [x, y, w, h] = c.bounds;
    let unit = |v: i32| px(v as f32 * z);
    if !c.pixels.is_empty() {
        let n = (c.pixels.len() as f32).sqrt() as usize;
        let side = w as f32 * z / n as f32;
        let mut paint = Painter::new();
        for (i, color) in c.pixels.into_iter().enumerate() {
            paint = paint.fill_color(rgb(color)).fill_rect(
                (i % n) as f32 * side,
                (i / n) as f32 * side,
                side + 0.3,
                side + 0.3,
            );
        }
        return canvas(paint)
            .absolute()
            .left(unit(x))
            .top(unit(y))
            .w(unit(w))
            .h(unit(h))
            .into_element();
    }
    let mut el = view()
        .absolute()
        .left(unit(x))
        .top(unit(y))
        .w(unit(w))
        .h(unit(h))
        .justify_center()
        .overflow_hidden();
    if c.bg != 0 {
        el = el.bg(rgb(c.bg));
    }
    if c.radius > 0 {
        el = el.rounded(unit(c.radius));
    }
    if c.action != 0 {
        let cmd = c.action;
        el = el
            .cursor_pointer()
            .role(AccessibilityRole::Button)
            .label(c.label.clone())
            .hover(|s| {
                s.bg(rgb(if c.bg == 0 {
                    0x39404f
                } else {
                    mix(c.bg, 0xffffff, 12)
                }))
            })
            .active(|s| s.opacity(0.72))
            .on_press(move || unsafe {
                PostMessageW(host as _, super::ACTION, cmd, 0);
            });
    }
    if !c.label.is_empty() {
        let mut t = text(c.label)
            .text_color(rgb(c.fg))
            .text_size(unit(c.size))
            .truncate()
            .font_family(match c.font {
                2 => "Consolas",
                3 => "Segoe MDL2 Assets",
                _ => "Segoe UI",
            });
        if c.font == 1 {
            t = t.font_weight(FontWeight::SEMIBOLD)
        }
        if c.center {
            t = t.text_center()
        }
        el = el.child(t);
    }
    el.into_element()
}

pub fn mix(a: u32, b: u32, f: u32) -> u32 {
    [0, 8, 16].iter().fold(0, |v, &i| {
        v | (((((a >> i) & 255) * (100 - f) + ((b >> i) & 255) * f) / 100) << i)
    })
}

#[component]
fn Workspace() -> impl IntoElement {
    let (host, rx) = BRIDGE.get().unwrap().clone();
    let regions = [(); 6].map(|_| signal((1.0f32, Vec::<Cell>::new())));
    spawn(async move {
        while let Ok(frame) = rx.recv().await {
            for (s, panel) in regions.iter().zip(frame.panels) {
                s.set((frame.scale, panel));
            }
        }
    });
    view().flex_1().bg(rgb(0x15171d)).children(regions.map(|s| {
        dynamic(move || {
            let (z, nodes) = s.get();
            nodes
                .into_iter()
                .map(|c| control(host, c, z))
                .collect::<Vec<_>>()
        })
    }))
}
pub fn attach(host: usize) -> Result<(Rc<AppView>, Output), String> {
    let (tx, rx) = async_channel::bounded(1);
    BRIDGE
        .set((host, rx))
        .map_err(|_| "Workspace already loaded")?;
    let opts = AppOptions {
        appearance: Appearance::Dark,
        app_id: "MARS.Windows".into(),
        title: "MARS".into(),
        ..Default::default()
    };
    let surface = AppView::new(Some(HWND(host as _)), opts).map_err(|e| e.to_string())?;
    surface.load(App::Rust(Root::new::<Workspace>(|| ())));
    Ok((surface, tx))
}
