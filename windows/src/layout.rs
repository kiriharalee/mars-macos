use super::*;
use crate::icons::Icon;
use shell::{mix, Cell, Frame};
#[path = "chrome.rs"]
mod chrome;
const WHITE: u32 = 0xeff2f8;
const MUTED: u32 = 0xaeb6c5;
const DIM: u32 = 0x8892a4;
const GREEN: u32 = 0x72dfa9;
const BLUE: u32 = 0x92bdff;
const CYAN: u32 = 0x73d7de;
const RED: u32 = 0xff687d;
const GOLD: u32 = 0xf8c777;
const Y: i32 = 86;
const SEARCH_Y: i32 = Y + 43;
struct Panel {
    cells: Vec<Cell>,
    bg: u32,
    bar: u32,
    raised: u32,
    edge: u32,
    accent: u32,
    tint: u32,
}
// Uniform bounds, type and action fields make the drawing calls comparable.
#[allow(clippy::too_many_arguments)]
impl Panel {
    fn new(s: &State) -> Self {
        let (bg, accent) = (s.color("canvas"), s.color("accent"));
        Self {
            cells: vec![],
            bg,
            bar: mix(s.color("surface"), WHITE, 2),
            raised: mix(s.color("elevated"), WHITE, 5),
            edge: mix(bg, WHITE, 12),
            accent,
            tint: mix(s.color("surface"), accent, 16),
        }
    }
    fn surface(&mut self, bounds: [i32; 4], bg: u32, radius: i32, border: u32) {
        self.cells.push(Cell {
            bounds,
            bg,
            radius,
            border,
            ..Default::default()
        });
    }
    fn tool(
        &mut self,
        bounds: [i32; 4],
        icon: Icon,
        label: impl Into<String>,
        tip: &'static str,
        action: usize,
        fg: u32,
        bg: u32,
    ) -> &mut Cell {
        self.cells.push(Cell {
            bounds,
            label: label.into(),
            tip: tip.into(),
            action,
            fg,
            bg,
            icon: Some(icon),
            center: true,
            font: 1,
            size: 13,
            radius: 6,
            ..Default::default()
        });
        self.cells.last_mut().unwrap()
    }
    fn fill(&mut self, x: i32, y: i32, w: i32, h: i32, bg: u32) {
        if w > 0 && h > 0 {
            self.cells.push(Cell {
                bounds: [x, y, w, h],
                bg,
                ..Default::default()
            });
        }
    }
    fn label(
        &mut self,
        x: i32,
        y: i32,
        w: i32,
        h: i32,
        label: impl Into<String>,
        fg: u32,
        font: u8,
        size: i32,
        action: usize,
    ) {
        if w > 0 && h > 0 {
            self.cells.push(Cell {
                bounds: [x, y, w, h],
                label: label.into(),
                fg,
                font,
                size,
                action,
                ..Default::default()
            });
        }
    }
    fn btn(
        &mut self,
        x: i32,
        y: i32,
        w: i32,
        h: i32,
        label: impl Into<String>,
        action: usize,
        fg: u32,
        bg: u32,
    ) {
        if w > 0 {
            self.cells.push(Cell {
                bounds: [x, y, w, h],
                label: label.into(),
                fg,
                bg,
                font: 1,
                size: 13,
                action,
                center: true,
                radius: 7,
                ..Default::default()
            });
        }
    }
    fn tab(&mut self, x: i32, y: i32, w: i32, label: &str, action: usize, sel: bool) {
        let fg = if sel { WHITE } else { MUTED };
        let bg = if sel { mix(self.bar, WHITE, 5) } else { 0 };
        if matches!(action, 55 | 56) {
            let icon = if action == 55 {
                Icon::Messages
            } else {
                Icon::Terminal
            };
            let ink = if sel { self.accent } else { MUTED };
            let c = self.tool([x, y, w, 35], icon, label, "", action, fg, bg);
            c.radius = 0;
            c.icon_color = ink;
        } else {
            self.cells.push(Cell {
                bounds: [x, y, w, 35],
                label: label.into(),
                action,
                fg,
                bg,
                center: true,
                font: u8::from(sel),
                size: 13,
                ..Default::default()
            });
        }
        if sel {
            self.fill(x, y + 33, w, 2, self.accent);
        }
    }
    fn rule(&mut self, x: i32, y: i32, w: i32) {
        self.fill(x, y, w, 1, self.edge)
    }
    fn caption(&mut self, x: i32, y: i32, w: i32, t: &str) {
        self.label(x, y, w, 25, t, MUTED, 1, 12, 0);
    }
    fn mono(&mut self, x: i32, y: i32, w: i32, h: i32, t: impl Into<String>, fg: u32, id: usize) {
        self.label(x, y, w, h, t, fg, 2, 14, id);
    }
    fn flush(&mut self, f: &mut Frame, i: usize) {
        f.panels[i] = std::mem::take(&mut self.cells);
    }
}
impl Workspace {
    pub fn render(&mut self, width: i32, height: i32, dpi: f32) {
        let bp = self.breaks();
        let s = &mut self.s;
        let zoom = (1. + s.zoom as f32 * 0.05)
            .min(width as f32 / dpi / 840.)
            .min(height as f32 / dpi / 530.)
            .max(0.6);
        s.scale = dpi * zoom;
        let w = (width as f32 / s.scale).round() as i32;
        let h = (height as f32 / s.scale).round() as i32;
        let mut f = Frame {
            scale: zoom,
            ..Default::default()
        };
        let mut p = Panel::new(s);
        let (bg, bar, accent) = (p.bg, p.bar, p.accent);
        let doc = &s.docs[s.tab];
        let title = format!(
            "{}{}  —  MARS  ·  {}",
            if doc.dirty() { "*" } else { "" },
            doc.name,
            s.status
        );
        unsafe {
            let mut buf = [0; 512];
            let len = GetWindowTextW(self.host, buf.as_mut_ptr(), 512);
            if String::from_utf16_lossy(&buf[..len as usize]) != title {
                SetWindowTextW(self.host, wide(&title).as_ptr());
            }
        }
        let inspector = s.regs_visible && s.page.has_inspector(w);
        let right = w - if inspector {
            if w >= 1180 {
                292
            } else {
                264
            }
        } else {
            0
        };
        let left = if s.page == Page::Edit && s.sidebar {
            (w / 5).clamp(182, 238)
        } else {
            0
        };
        if left == 0 {
            s.filtering = false;
        }
        let task = s.task != 0;
        let console = (s.console && s.page.has_console()) || task;
        // The window can limit UI zoom independently of the editor's point size.
        let prompt_height = if task {
            let line = (self.input.get(SCI_TEXTHEIGHT) as f32 / s.scale).ceil() as i32;
            line.max(26) + 10
        } else {
            0
        };
        let floor = h - 28;
        let bottom = floor
            - if console {
                (h / 5).clamp(120, 208).max(84 + prompt_height)
            } else {
                0
            };
        s.reg_x = right;
        s.body_left = left;
        p.fill(0, 0, w, h, bg);
        p.toolbar(s, w);
        p.flush(&mut f, 0);
        if s.page == Page::Edit {
            p.files(s, left, right, floor);
        }
        p.flush(&mut f, 1);
        match s.page {
            Page::Edit => {}
            Page::Execute => debugger(&mut p, s, right, bottom, &bp),
            Page::Reference => reference(&mut p, s, w, bottom),
            Page::Analysis => stats(&mut p, s, w, bottom),
            Page::Tour => tour(&mut p, s, w, bottom),
            Page::Studio => studio(&mut p, s, w, bottom),
            Page::Hardware => lab(&mut p, s, w, bottom),
            Page::Appearance => appearance(&mut p, s, w, bottom),
        }
        p.flush(&mut f, 2);
        if inspector {
            registers(&mut p, s, right, w, floor);
        }
        p.flush(&mut f, 3);

        // The console lives under the editor, between the full-height side panes.
        let center_width = right - left;
        let prompt_width = if center_width < 520 { 126 } else { 184 };
        if console {
            p.fill(left, bottom, center_width, 36, bar);
            p.rule(left, bottom, center_width);
            p.tab(left, bottom + 1, 151, "MARS Messages", 55, !s.io);
            p.tab(left + 151, bottom + 1, 104, "Run I/O", 56, s.io);
            for (x, icon, tip, id) in [
                (right - 111, Icon::Copy, "Copy output", 58),
                (right - 76, Icon::Clear, "Clear output", 57),
                (right - 41, Icon::Close, "Close console  Ctrl+J", 43),
            ] {
                p.tool([x, bottom + 4, 32, 28], icon, "", tip, id, MUTED, 0)
                    .icon_size = if id == 43 { 14 } else { 16 };
            }
            if task {
                let row = floor - prompt_height;
                p.fill(left, row, center_width, prompt_height, p.tint);
                if matches!(s.task, 65..=67) {
                    if let Some(n) = source::number(&self.input.value()) {
                        p.label(
                            left + 266,
                            bottom + 1,
                            center_width - 382,
                            35,
                            format!("{n}    0x{n:08X}    {n:032b}"),
                            CYAN,
                            2,
                            13,
                            0,
                        );
                    }
                }
                p.label(
                    left + 12,
                    row,
                    prompt_width - 18,
                    prompt_height,
                    &s.prompt,
                    accent,
                    1,
                    13,
                    0,
                );
                let button_y = row + (prompt_height - 28) / 2;
                p.btn(right - 134, button_y, 62, 28, "Enter", 91, bg, accent);
                p.btn(right - 70, button_y, 67, 28, "Cancel", 92, WHITE, 0);
            }
        }
        p.flush(&mut f, 4);
        p.status_bar(s, w, floor);
        p.flush(&mut f, 5);
        let _ = self.tx.force_send(f);
        let io = s.io as usize;
        let edit = s.page == Page::Edit;
        let filtering = s.filtering;
        let tab = s.tab;
        let editor = s.docs[tab].edit;
        for (n, d) in self.s.docs.iter().enumerate() {
            self.resize(
                d.edit,
                [left, Y + 46, right - left - 1, bottom - Y - 50],
                n == tab && edit,
            );
        }
        for (n, c) in self.logs.iter().enumerate() {
            self.resize(
                *c,
                [
                    left,
                    bottom + 44,
                    center_width - 1,
                    floor - bottom - prompt_height - 45,
                ],
                console && n == io,
            );
        }
        self.resize(
            self.input,
            [
                left + prompt_width,
                floor - prompt_height + 5,
                center_width - prompt_width - 141,
                prompt_height - 10,
            ],
            task,
        );
        let search_h = (self.file_search.get(SCI_TEXTHEIGHT) as f32 / self.s.scale).ceil() as i32;
        self.resize(
            self.file_search,
            [38, SEARCH_Y + (30 - search_h) / 2, left - 78, search_h],
            filtering,
        );
        unsafe {
            if filtering {
                if GetFocus() != self.file_search.0 {
                    SetFocus(self.file_search.0);
                }
            } else if task && GetFocus() != self.input.0 {
                SetFocus(self.input.0);
            } else if edit && !task && GetFocus() != editor.0 && GetFocus() != self.logs[io].0 {
                SetFocus(editor.0);
            }
        }
    }
}
fn registers(p: &mut Panel, s: &mut State, x: i32, w: i32, end: i32) {
    let width = w - x;
    p.fill(x, Y, width, end - Y, p.bar);
    p.fill(x, Y, 1, end - Y, p.edge);
    for (i, title) in ["Registers", "Coproc 1", "Coproc 0"].iter().enumerate() {
        p.tab(
            x + 1 + i as i32 * (width / 3),
            Y,
            width / 3,
            title,
            120 + i,
            i == s.bank,
        );
    }
    p.rule(x, Y + 35, width);
    let filter = if !s.reg_filter.is_empty() {
        &s.reg_filter
    } else if width >= 285 {
        "Filter registers"
    } else {
        "Filter"
    };
    let edge = p.edge;
    let search = p.tool(
        [x + 9, Y + 43, width - 136, 30],
        Icon::Search,
        filter,
        "Filter registers",
        61,
        MUTED,
        p.bg,
    );
    search.border = edge;
    search.center = false;
    search.font = 0;
    search.icon_size = 14;
    p.btn(
        w - 125,
        Y + 44,
        67,
        27,
        ["All", "Changed", "Nonzero"][s.reg_mode],
        60,
        if s.reg_mode == 0 { MUTED } else { p.accent },
        0,
    );
    let hex = s.settings["displayValuesInHex"] == true;
    p.btn(
        w - 57,
        Y + 44,
        48,
        27,
        if s.bank == 1 {
            ["Float", "Pair"][s.dis_mode]
        } else if hex {
            "Hex"
        } else {
            "Dec"
        },
        if s.bank == 1 { 73 } else { 59 },
        WHITE,
        p.raised,
    );
    let bank = BANKS[s.bank];
    let changed = list(&s.regs[["changedGpr", "changedCp1", "changedCp0"][s.bank]]);
    let mut y = Y + 81;
    if s.bank == 1 {
        for i in 0..8 {
            let on = s.regs["cp1Flags"][i] == true;
            p.btn(
                x + 8 + i as i32 * ((width - 16) / 8),
                y,
                (width - 16) / 8 - 2,
                24,
                format!("{i}"),
                6100 + i,
                if on { p.bg } else { MUTED },
                if on { p.accent } else { p.raised },
            );
        }
        y += 30;
    }
    let vx = if s.bank == 1 { x + 94 } else { w - 106 };
    let number_x = if s.bank == 2 { vx - 30 } else { x + 66 };
    p.fill(x + 1, y, width - 1, 25, mix(p.bar, WHITE, 3));
    p.rule(x, y, width);
    p.caption(x + 13, y, 52, "Name");
    p.caption(number_x + 5, y, 18, "#");
    if s.bank == 0 {
        p.caption(x + 93, y, 60, "Role");
    }
    p.cells.push(Cell {
        bounds: [vx, y, w - vx - 12, 25],
        label: "Value".into(),
        right: true,
        fg: MUTED,
        font: 1,
        size: 12,
        ..Default::default()
    });
    y += 25;
    p.rule(x, y, width);
    let roles = [
        "Zero",
        "Asm temp",
        "Result 0",
        "Result 1",
        "Arg 0",
        "Arg 1",
        "Arg 2",
        "Arg 3",
        "Temp 0",
        "Temp 1",
        "Temp 2",
        "Temp 3",
        "Temp 4",
        "Temp 5",
        "Temp 6",
        "Temp 7",
        "Saved 0",
        "Saved 1",
        "Saved 2",
        "Saved 3",
        "Saved 4",
        "Saved 5",
        "Saved 6",
        "Saved 7",
        "Temp 8",
        "Temp 9",
        "Kernel 0",
        "Kernel 1",
        "Global ptr",
        "Stack ptr",
        "Frame ptr",
        "Return",
        "PC",
        "High",
        "Low",
    ];
    let rows = list(&s.regs[bank])
        .iter()
        .filter(|r| {
            let n = num(&r["number"]) as usize;
            let role = if s.bank == 0 { roles[n] } else { "" };
            let val = if s.bank == 1 {
                &r["rawInt"]
            } else {
                &r["value"]
            };
            (s.bank != 1 || s.dis_mode == 0 || n.is_multiple_of(2))
                && (s.reg_mode == 0
                    || (s.reg_mode == 1 && changed.contains(&r["number"]))
                    || (s.reg_mode == 2 && num(val) != 0))
                && (strv(&r["name"]).to_lowercase().contains(&s.reg_filter)
                    || role.to_lowercase().contains(&s.reg_filter))
        })
        .collect::<Vec<_>>();
    // Fit the full bank at common desktop heights. Reserve the pager only
    // when it is needed, without shrinking small displays to illegible rows.
    let room = end - y;
    let full_bank = room >= 19 * rows.len() as i32;
    let visible = if full_bank {
        rows.len()
    } else {
        ((room - 28) / 22).max(1) as usize
    };
    // Distribute spare pixels across the bank instead of leaving a gap under lo.
    let table_height = if full_bank {
        room.min(26 * visible as i32)
    } else {
        22 * visible as i32
    };
    let first = y;
    let highlight = s.color("regChange");
    s.reg_top = s.reg_top.min(rows.len().saturating_sub(visible));
    for (i, r) in rows.iter().enumerate().skip(s.reg_top).take(visible) {
        let n = num(&r["number"]) as usize;
        let rh = first + table_height * (i - s.reg_top + 1) as i32 / visible as i32 - y;
        let hot = s.assembled
            && changed.contains(&r["number"])
            && s.settings["registersHighlighting"] != false;
        let value = if s.bank == 1 {
            strv(
                &r[if s.dis_mode == 0 {
                    "floatValue"
                } else {
                    "doubleValue"
                }],
            )
            .to_string()
        } else {
            word(num(&r["value"]), hex)
        };
        if hot {
            p.fill(x + 1, y, width - 1, rh, mix(p.bar, highlight, 14));
            p.fill(x + 1, y, 3, rh, highlight);
        } else if s.bank == 0 && n == 32 {
            p.fill(x + 1, y, width - 1, rh, mix(p.bar, p.accent, 7));
        }
        if s.bank == 0 && i > s.reg_top && matches!(n, 2 | 4 | 8 | 16 | 24 | 26 | 28 | 32) {
            p.rule(x + 12, y, width - 24);
        }
        let cmd = if s.bank == 0 && n == 0 { 0 } else { 6000 + n };
        p.label(
            x + 13,
            y,
            number_x - x - 15,
            rh,
            strv(&r["name"]),
            if hot {
                highlight
            } else if s.bank == 0 && n == 32 {
                p.accent
            } else {
                WHITE
            },
            4,
            14,
            cmd,
        );
        p.label(number_x, y, 25, rh, format!("{n:>2}"), DIM, 2, 13, 0);
        if s.bank == 0 {
            p.label(x + 93, y, vx - x - 93, rh, roles[n], MUTED, 0, 12, 0);
        }
        let ink = if hot {
            highlight
        } else if value == "0x00000000" || value == "0" {
            MUTED
        } else {
            WHITE
        };
        p.cells.push(Cell {
            bounds: [vx, y, w - vx - 12, rh],
            label: value,
            fg: ink,
            font: if hot { 4 } else { 2 },
            size: 14,
            right: true,
            action: cmd,
            ..Default::default()
        });
        y += rh;
    }
    if rows.is_empty() {
        p.caption(x + 15, y + 14, width - 30, "No matching registers");
    } else if visible < rows.len() {
        p.rule(x, end - 28, width);
        p.caption(
            x + 13,
            end - 27,
            150,
            &format!(
                "{} – {}   of   {}",
                s.reg_top + 1,
                (s.reg_top + visible).min(rows.len()),
                rows.len()
            ),
        );
        p.tool(
            [w - 77, end - 26, 34, 23],
            Icon::Up,
            "",
            "Previous registers",
            76,
            MUTED,
            0,
        )
        .icon_size = 14;
        p.tool(
            [w - 40, end - 26, 34, 23],
            Icon::Down,
            "",
            "Next registers",
            77,
            MUTED,
            0,
        )
        .icon_size = 14;
    }
}

// Keep punctuation, registers and immediates in one line of DirectWrite text.
// Independent columns for each token lose alignment at fractional DPI.
fn operands(text: &str, register: u32, number: u32) -> Vec<(String, u32)> {
    let mut spans = vec![];
    for part in text.split_inclusive([',', '(', ')']) {
        let token = part.trim_end_matches([',', '(', ')']);
        if !token.is_empty() {
            spans.push((
                token.to_owned(),
                if token.trim_start().starts_with('$') {
                    register
                } else {
                    number
                },
            ));
        }
        if token.len() < part.len() {
            spans.push((part[token.len()..].to_owned(), MUTED));
        }
    }
    spans
}

fn symbols(p: &mut Panel, s: &mut State, x: i32, width: i32, end: i32, rh: i32, hex: bool) {
    p.fill(x, Y, width, end - Y, mix(p.bg, p.bar, 26));
    p.fill(x, Y, width, 71, p.bar);
    p.fill(x, Y, 1, end - Y, p.edge);
    p.tool(
        [x + 2, Y, 83, 35],
        Icon::Tag,
        "Labels",
        "Hide labels",
        72,
        WHITE,
        0,
    )
    .center = false;
    let part = (width - 93) / 3;
    p.surface([x + 83, Y + 5, part * 3 + 2, 26], p.raised, 7, 0);
    for (i, title) in ["All", "Data", "Text"].into_iter().enumerate() {
        let active = s.label_group == i;
        p.btn(
            x + 84 + i as i32 * part,
            Y + 6,
            part,
            24,
            title,
            123 + i,
            if active { p.bg } else { MUTED },
            if active { p.accent } else { 0 },
        );
    }
    let edge = p.edge;
    let search = p.tool(
        [x + 9, Y + 37, width - 18, 27],
        Icon::Search,
        if s.label_filter.is_empty() {
            "Filter labels…"
        } else {
            &s.label_filter
        },
        "Filter labels",
        94,
        MUTED,
        p.bg,
    );
    search.center = false;
    search.icon_size = 14;
    search.font = 0;
    search.border = edge;
    let address = x + width - 101;
    p.fill(x + 1, Y + 71, width - 1, 25, mix(p.bg, p.bar, 82));
    p.rule(x, Y + 71, width);
    p.rule(x, Y + 95, width);
    p.label(
        x + 13,
        Y + 71,
        width - 116,
        25,
        if s.label_sort { "Symbol ↑" } else { "Symbol" },
        MUTED,
        1,
        12,
        95,
    );
    p.label(
        address,
        Y + 71,
        96,
        25,
        if s.label_sort {
            "Address"
        } else {
            "Address ↑"
        },
        MUTED,
        1,
        12,
        95,
    );
    let rows = s
        .labels
        .iter()
        .enumerate()
        .filter(|(_, v)| {
            (s.label_group == 0 || (s.label_group == 1) == (v["isData"] == true))
                && strv(&v["name"]).to_lowercase().contains(&s.label_filter)
        })
        .collect::<Vec<_>>();
    let visible = ((end - Y - 96) / rh).max(1) as usize;
    if rows.is_empty() {
        p.caption(x + 14, Y + 99, width - 24, "No matching labels");
    }
    s.label_top = s.label_top.min(rows.len().saturating_sub(visible));
    for (n, (i, r)) in rows.into_iter().skip(s.label_top).take(visible).enumerate() {
        let row = Y + 96 + n as i32 * rh;
        let (icon, ink) = if r["isData"] == true {
            (Icon::Table, s.color("label"))
        } else {
            (Icon::Code, s.color("opcode"))
        };
        let name = strv(&r["name"]);
        let c = p.tool(
            [x + 2, row, width - 104, rh],
            icon,
            name,
            "",
            JUMP_LABEL + i,
            WHITE,
            0,
        );
        c.center = false;
        c.icon_size = 15;
        c.icon_color = ink;
        c.font = 2;
        c.size = 14;
        c.tip = name.into();
        p.mono(
            address,
            row,
            98,
            rh,
            word(num(&r["address"]), hex),
            MUTED,
            JUMP_LABEL + i,
        );
    }
}

fn debugger(p: &mut Panel, s: &mut State, right: i32, end: i32, breaks: &BTreeSet<i32>) {
    let split = Y + (end - Y) * 55 / 100;
    s.split = split;
    let label_width = s.label_width();
    let labels = label_width > 0;
    let width = right - label_width;
    p.fill(0, Y, right, 35, p.bar);
    p.tool([3, Y, 140, 35], Icon::Chip, "Text segment", "", 0, WHITE, 0)
        .center = false;
    if width >= 670 {
        p.label(
            145,
            Y,
            width - 515,
            35,
            format!("{} instructions", s.instructions.len()),
            MUTED,
            0,
            12,
            0,
        );
    }
    p.btn(
        width - 360,
        Y + 4,
        102,
        27,
        if s.args.is_empty() {
            "Arguments"
        } else {
            &s.args
        },
        50,
        if s.args.is_empty() { MUTED } else { WHITE },
        p.raised,
    );
    p.tool(
        [width - 254, Y + 4, 92, 27],
        Icon::Target,
        "Go to PC",
        "",
        69,
        MUTED,
        0,
    )
    .icon_size = 14;
    p.tool(
        [width - 160, Y + 4, 82, 27],
        Icon::Tag,
        "Labels",
        if right < 880 {
            "Widen the window or hide Registers to show labels"
        } else {
            "Show or hide labels"
        },
        if right < 880 { 0 } else { 72 },
        if labels {
            p.accent
        } else if right < 880 {
            DIM
        } else {
            MUTED
        },
        if labels { p.tint } else { 0 },
    )
    .icon_size = 14;
    p.tool(
        [width - 73, Y + 4, 31, 27],
        Icon::Up,
        "",
        "Previous instructions",
        74,
        MUTED,
        0,
    )
    .icon_size = 14;
    p.tool(
        [width - 40, Y + 4, 31, 27],
        Icon::Down,
        "",
        "Next instructions",
        75,
        MUTED,
        0,
    )
    .icon_size = 14;
    p.fill(0, Y + 35, right, 25, mix(p.bg, p.bar, 82));
    p.rule(0, Y + 35, right);
    p.rule(0, Y + 59, right);
    let source_x = 490;
    for (x, t) in [
        (11, "BP"),
        (49, "Address"),
        (155, "Code"),
        (264, "Basic"),
        (source_x, "Source"),
    ] {
        p.caption(x, Y + 35, 91, t);
    }
    let mut y = Y + 60;
    let rh = if end - Y < 535 { 22 } else { 26 };
    s.rows = ((split - y) / rh).max(1) as usize;
    s.top = s.top.min(s.instructions.len().saturating_sub(s.rows));
    let ah = s.settings["displayAddressesInHex"] != false;
    let opcode = s.color("opcode");
    let register = s.color("register");
    let number = s.color("number");
    for (i, r) in s.instructions.iter().enumerate().skip(s.top).take(s.rows) {
        let addr = num(&r["address"]);
        let hot = addr == num(&s.regs["pc"]);
        if hot {
            p.fill(0, y, width, rh, mix(p.bg, s.color("pcHighlight"), 20));
            p.fill(0, y, 3, rh, p.accent);
        } else if i % 2 == 0 {
            p.fill(0, y, width, rh, mix(p.bg, p.bar, 46));
        }
        let bp = breaks.contains(&addr);
        let mark = if bp {
            if s.muted {
                DIM
            } else {
                RED
            }
        } else {
            mix(p.bg, DIM, 52)
        };
        p.tool(
            [4, y, 23, rh],
            if bp { Icon::Dot } else { Icon::Breakpoint },
            "",
            "Toggle breakpoint",
            10000 + i,
            mark,
            0,
        )
        .icon_size = if bp { 17 } else { 11 };
        if hot {
            if s.regs["inDelaySlot"] == true {
                p.btn(27, y, 18, rh, "D", 0, p.accent, 0);
            } else {
                p.tool(
                    [27, y, 18, rh],
                    Icon::Play,
                    "",
                    "Next instruction",
                    0,
                    p.accent,
                    0,
                )
                .icon_size = 13;
            }
        }
        p.label(
            49,
            y,
            104,
            rh,
            word(addr, ah),
            if hot { WHITE } else { MUTED },
            if hot { 4 } else { 2 },
            14,
            10000 + i,
        );
        p.mono(
            155,
            y,
            104,
            rh,
            word(num(&r["code"]), true),
            MUTED,
            300000 + i,
        );
        let basic = strv(&r["basic"]).trim();
        let (op, rest) = basic.split_once(char::is_whitespace).unwrap_or((basic, ""));
        p.label(264, y, 62, rh, op, opcode, 4, 14, 0);
        if !rest.is_empty() {
            p.cells.push(Cell {
                bounds: [327, y, source_x - 333, rh],
                spans: operands(rest.trim(), register, number),
                fg: MUTED,
                font: 2,
                size: 14,
                ..Default::default()
            });
        }
        let line = num(&r["sourceLine"]);
        let mut source = strv(&r["source"]).trim();
        // Continuations of an expanded pseudo-instruction can have an empty source field.
        if (hot || i == s.top) && line > 0 && source.is_empty() {
            source = s.instructions[..i]
                .iter()
                .rev()
                .take_while(|prev| {
                    prev["sourceLine"] == r["sourceLine"] && prev["sourceFile"] == r["sourceFile"]
                })
                .map(|prev| strv(&prev["source"]).trim())
                .find(|text| !text.is_empty())
                .unwrap_or("");
        }
        let action = if line > 0 { 600000 + i } else { 0 };
        if line > 0 {
            p.label(
                source_x,
                y,
                36,
                rh,
                format!("{line:>3}"),
                if hot { WHITE } else { DIM },
                2,
                13,
                action,
            );
        }
        if !source.is_empty() {
            p.cells.push(Cell {
                bounds: [source_x + 36, y, width - source_x - 42, rh],
                label: source.into(),
                tip: source.into(),
                fg: if hot { WHITE } else { MUTED },
                font: if hot { 4 } else { 2 },
                size: 14,
                action,
                ..Default::default()
            });
        }
        y += rh;
    }
    if labels {
        symbols(p, s, width, label_width, split, rh, ah);
    }
    p.fill(0, split, right, 36, p.bar);
    p.rule(0, split, right);
    p.tool(
        [3, split, 140, 36],
        Icon::Memory,
        "Data segment",
        "",
        0,
        WHITE,
        0,
    )
    .center = false;
    p.tool(
        [142, split + 4, 30, 28],
        Icon::Left,
        "",
        "Previous memory block",
        63,
        MUTED,
        0,
    )
    .icon_size = 14;
    let region = BASES
        .iter()
        .find(|(_, key)| s.regs["currentMemoryConfig"][key].as_i64() == Some(s.base as i64))
        .map_or("Base", |(name, _)| *name);
    p.btn(
        174,
        split + 4,
        79,
        28,
        format!("{region}  ▾"),
        9,
        WHITE,
        p.raised,
    );
    p.tool(
        [255, split + 4, 30, 28],
        Icon::Right,
        "",
        "Next memory block",
        64,
        MUTED,
        0,
    )
    .icon_size = 14;
    p.tool(
        [299, split + 4, 142, 28],
        Icon::Target,
        word(s.base, ah),
        "Go to address",
        65,
        MUTED,
        p.bg,
    )
    .font = 2;
    for (i, mode) in ["Hex", "Decimal", "ASCII"].into_iter().enumerate() {
        let active = i == s.mem_mode;
        p.btn(
            right - 215 + i as i32 * 68,
            split + 5,
            67,
            26,
            mode,
            290 + i,
            if active { WHITE } else { MUTED },
            if active { mix(p.raised, WHITE, 9) } else { 0 },
        );
    }
    p.fill(0, split + 36, right, 25, mix(p.bg, p.bar, 82));
    p.rule(0, split + 36, right);
    p.rule(0, split + 60, right);
    s.cols = if right >= 892 { 8 } else { 4 };
    let cw = (right - 121) / s.cols as i32;
    p.caption(15, split + 36, 101, "Address");
    for c in 0..s.cols {
        p.caption(
            120 + c as i32 * cw,
            split + 36,
            cw,
            &format!("+{:02X}", c * 4),
        );
    }
    let cell_h = if end - Y < 535 { 22 } else { 25 };
    let count = ((end - split - 62) / cell_h).max(1) as usize;
    for (row, words) in s.mem.chunks(s.cols).take(count).enumerate() {
        let y = split + 61 + row as i32 * cell_h;
        if row % 2 == 0 {
            p.fill(0, y, right, cell_h, mix(p.bg, p.bar, 55));
        }
        p.mono(
            15,
            y,
            99,
            cell_h,
            word(num(&words[0]["address"]), ah),
            MUTED,
            0,
        );
        for (c, r) in words.iter().enumerate() {
            let n = num(&r["value"]);
            let addr = &r["address"];
            let x = 120 + c as i32 * cw;
            let v = if s.mem_mode == 2 {
                n.to_le_bytes()
                    .into_iter()
                    .map(|c| {
                        if c.is_ascii_graphic() {
                            c as char
                        } else {
                            '·'
                        }
                    })
                    .collect()
            } else {
                word(n, s.mem_mode == 0)
            };
            let changed = *addr == s.regs["lastWrittenDataAddress"]
                && s.settings["dataSegmentHighlighting"] != false;
            if changed {
                p.surface(
                    [x - 4, y + 1, cw - 4, cell_h - 2],
                    mix(p.bg, s.color("dataChange"), 17),
                    4,
                    0,
                );
            }
            p.mono(
                x,
                y,
                cw - 1,
                cell_h,
                v,
                if changed {
                    s.color("dataChange")
                } else if n == 0 {
                    DIM
                } else {
                    WHITE
                },
                5000 + row * s.cols + c,
            );
        }
    }
}
fn reference(p: &mut Panel, s: &mut State, w: i32, end: i32) {
    let items =
        list(&s.info[["basicInstructions", "extendedInstructions", "directives"][s.help_group]]);
    let rows = items
        .iter()
        .enumerate()
        .filter(|(_, r)| {
            ["name", "example", "description"]
                .iter()
                .any(|&k| strv(&r[k]).to_lowercase().contains(&s.help_filter))
        })
        .collect::<Vec<_>>();
    p.label(26, Y + 11, 360, 42, "MIPS reference", WHITE, 1, 24, 0);
    p.tool(
        [w - 379, Y + 15, 238, 35],
        Icon::Search,
        if s.help_filter.is_empty() {
            "Search instructions…"
        } else {
            &s.help_filter
        },
        "Search reference",
        62,
        MUTED,
        p.raised,
    )
    .center = false;
    p.btn(
        w - 125,
        Y + 15,
        100,
        35,
        "Syscalls ↗",
        500,
        p.accent,
        p.tint,
    );
    for (i, title) in ["Basic", "Extended", "Directives"].iter().enumerate() {
        p.tab(
            24 + i as i32 * 114,
            Y + 63,
            112,
            title,
            130 + i,
            i == s.help_group,
        );
    }
    let rh = 42;
    let count = ((end - Y - 143) / rh).max(1) as usize;
    s.help_top = s.help_top.min(rows.len().saturating_sub(count));
    p.btn(389, Y + 63, 121, 32, "Operand key", 96, CYAN, 0);
    p.label(
        w - 299,
        Y + 63,
        191,
        35,
        format!("{} results", rows.len()),
        MUTED,
        0,
        13,
        0,
    );
    p.btn(w - 108, Y + 66, 38, 27, "↑", 78, WHITE, p.bar);
    p.btn(w - 65, Y + 66, 38, 27, "↓", 79, WHITE, p.bar);
    p.fill(22, Y + 105, w - 44, 29, p.bar);
    for (x, title) in [(37, "Instruction"), (191, "Example"), (457, "Description")] {
        p.caption(x, Y + 107, 146, title);
    }
    for (n, (index, r)) in rows.into_iter().skip(s.help_top).take(count).enumerate() {
        let y = Y + 134 + n as i32 * rh;
        p.mono(37, y, 146, rh, strv(&r["name"]), p.accent, 0);
        p.mono(191, y, 260, rh, strv(&r["example"]), CYAN, 0);
        p.label(
            457,
            y,
            w - 487,
            rh,
            strv(&r["description"]),
            WHITE,
            0,
            14,
            900000 + index,
        );
        p.rule(22, y + rh, w - 44);
    }
}
fn stats(p: &mut Panel, s: &State, w: i32, end: i32) {
    let t = if s.snapshot["totalInstructions"] == s.regs["telemetry"]["totalInstructions"] {
        &s.snapshot
    } else {
        &s.regs["telemetry"]
    };
    let total = t["totalInstructions"].as_u64().unwrap_or_default();
    let cache = num(&t["cacheAccesses"]).max(1);
    let side = (w - 70) / 2;
    p.label(28, Y + 14, 380, 42, "Execution statistics", WHITE, 1, 24, 0);
    p.btn(
        w - 181,
        Y + 18,
        151,
        34,
        "Back to program",
        if s.assembled { 41 } else { 40 },
        p.accent,
        p.tint,
    );
    p.btn(
        w - 503,
        Y + 18,
        149,
        34,
        "Cache settings",
        97,
        MUTED,
        p.raised,
    );
    p.btn(w - 347, Y + 18, 153, 34, "Hardware lab", 800, CYAN, p.bar);
    let h = (end - Y - 126).clamp(301, 488);
    for (i, label) in [
        "Direct mapped",
        "Fully associative",
        "4-way set associative",
    ]
    .iter()
    .enumerate()
    {
        p.btn(
            25 + i as i32 * 185,
            Y + 79 + h,
            178,
            29,
            *label,
            870 + i,
            if s.cache == i { CYAN } else { MUTED },
            p.bar,
        );
    }
    for i in 0..2 {
        let x = 25 + i * (side + 20);
        p.surface([x, Y + 72, side, h], p.bar, 14, p.edge);
        p.label(
            x + 24,
            Y + 85,
            side - 42,
            32,
            if i == 0 {
                "Instructions executed"
            } else {
                "Data cache hit rate"
            },
            MUTED,
            1,
            15,
            0,
        );
        p.label(
            x + 24,
            Y + 119,
            side - 50,
            55,
            if i == 0 {
                format!("{total}")
            } else {
                format!("{:.1}%", num(&t["cacheHits"]) as f64 * 100. / cache as f64)
            },
            if i == 0 { p.accent } else { CYAN },
            1,
            38,
            0,
        );
        let metrics = if i == 0 {
            [
                ("ALU", "catAlu"),
                ("Memory", "catMemory"),
                ("Branch", "catBranch"),
                ("Jump", "catJump"),
                ("Other", "catOther"),
            ]
        } else {
            [
                ("Cache hits", "cacheHits"),
                ("Cache misses", "cacheMisses"),
                ("R format", "countR"),
                ("I format", "countI"),
                ("J format", "countJ"),
            ]
        };
        for (j, (title, key)) in metrics.iter().enumerate() {
            let n = t[*key].as_u64().unwrap_or_default();
            let divisor = if i == 1 && j < 2 {
                cache as u64
            } else {
                total.max(1)
            };
            let y = Y + 184 + j as i32 * ((h - 145) / 5);
            p.label(x + 24, y, 175, 22, *title, WHITE, 1, 14, 0);
            p.mono(x + side - 104, y, 90, 22, n.to_string(), MUTED, 0);
            p.surface([x + 24, y + 27, side - 48, 6], p.raised, 3, 0);
            p.fill(
                x + 24,
                y + 27,
                ((side - 48) as f64 * (n as f64 / divisor as f64).min(1.)) as i32,
                6,
                [p.accent, CYAN, BLUE, GOLD, GREEN][j],
            );
        }
    }
}
fn appearance(p: &mut Panel, s: &State, w: i32, end: i32) {
    let side = (w - 70) / 2;
    let x = side + 46;
    p.label(28, Y + 14, 380, 42, "Appearance", WHITE, 1, 24, 0);
    p.btn(w - 128, Y + 17, 102, 34, "Done", 40, p.bg, p.accent);
    p.btn(
        w - 458,
        Y + 17,
        153,
        34,
        "Theme Studio",
        86,
        p.accent,
        p.tint,
    );
    p.btn(
        w - 294,
        Y + 17,
        151,
        34,
        "All themes   ▾",
        84,
        WHITE,
        p.raised,
    );
    p.label(29, Y + 65, 240, 31, "Color theme", MUTED, 1, 15, 0);
    let rh = ((end - Y - 112) / 7).clamp(40, 61);
    for (i, t) in s.palettes.iter().take(7).enumerate() {
        let y = Y + 101 + i as i32 * rh;
        let h = rh - 5;
        let active = s.theme == i;
        p.surface(
            [27, y, side, h],
            if active { p.tint } else { p.bar },
            9,
            if active { p.accent } else { 0 },
        );
        for (j, k) in ["accentHex", "labelHex", "registerHex", "directiveHex"]
            .into_iter()
            .enumerate()
        {
            let c = num(&t[k]) as u32;
            p.surface(
                [43 + j as i32 * 16, y + (h - 14) / 2, 12, 14],
                c.max(1),
                4,
                0,
            );
        }
        p.label(120, y, side - 140, h, strv(&t["name"]), WHITE, 1, 14, 0);
        if active {
            p.tool([side - 14, y, 32, h], Icon::Check, "", "", 0, p.accent, 0);
        }
        p.cells.push(Cell {
            bounds: [27, y, side, h],
            action: 140 + i,
            tip: "Apply theme".into(),
            radius: 9,
            ..Default::default()
        });
    }
    p.label(
        x,
        Y + 65,
        side - 30,
        31,
        format!(
            "Editor font   ·   {}   ▾",
            s.options["typeface"].as_str().unwrap_or(FONTS[s.font])
        ),
        MUTED,
        1,
        15,
        246,
    );
    let third = side / 3;
    for (i, font) in FONTS.iter().enumerate() {
        p.btn(
            x + i as i32 * third,
            Y + 101,
            third - 5,
            35,
            *font,
            150 + i,
            if i == s.font { p.accent } else { MUTED },
            if i == s.font { p.tint } else { p.bar },
        );
    }
    p.surface([x, Y + 151, side - 5, 135], p.bar, 10, p.edge);
    for (i, (line, c)) in [
        ("# Sum two registers", s.color("comment")),
        ("main:", s.color("label")),
        ("    addu  $t2, $t0, $t1", s.color("opcode")),
        ("    jr    $ra", s.color("register")),
    ]
    .iter()
    .enumerate()
    {
        p.label(
            x + 20,
            Y + 163 + i as i32 * 27,
            side - 36,
            28,
            *line,
            *c,
            2,
            16,
            0,
        );
    }
    p.label(
        x,
        Y + 306,
        side - 197,
        36,
        format!("Editor size   ·   {} pt", 12 + s.zoom),
        WHITE,
        1,
        14,
        0,
    );
    for (i, label) in ["+", "−", "Reset"].iter().enumerate() {
        p.btn(
            x + side - 194 + i as i32 * 63,
            Y + 306,
            59,
            34,
            *label,
            46 + i,
            MUTED,
            p.raised,
        );
    }
    p.btn(
        x + side / 2,
        Y + 362,
        side / 2 - 5,
        36,
        "Cursor and effects   ▾",
        83,
        WHITE,
        p.raised,
    );
    p.btn(
        x,
        Y + 362,
        side / 2 - 9,
        36,
        if s.smart {
            "✓   Smart suggestions"
        } else {
            "Classic suggestions"
        },
        26,
        p.accent,
        p.tint,
    );
}
fn lab(p: &mut Panel, s: &State, w: i32, end: i32) {
    let snap = &s.snapshot;
    for (i, label) in ["Bitmap", "Memory map", "Digital lab", "IEEE 754"]
        .iter()
        .enumerate()
    {
        p.tab(19 + i as i32 * 123, Y + 9, 120, label, 800 + i, s.tool == i);
    }
    p.btn(
        w - 245,
        Y + 11,
        119,
        31,
        if s.connected { "Disconnect" } else { "Connect" },
        804,
        if s.connected { GREEN } else { MUTED },
        p.bar,
    );
    p.btn(w - 115, Y + 11, 97, 31, "Refresh", 809, WHITE, p.raised);
    let y = Y + 67;
    let unit = ((end - y - 25) / 16).clamp(10, 38).min((w - 450) / 16);
    let x = unit * 16 + 64;
    if s.tool < 2 {
        let bitmap = s.tool == 0;
        let cells = list(
            &snap[if bitmap {
                "bitmapPixels"
            } else {
                "memVisCounts"
            }],
        );
        let max = cells.iter().map(num).max().unwrap_or(1).max(1);
        if bitmap {
            let pixels = (0..s.grid * s.grid)
                .map(|i| cells.get(i).map_or(0, |v| num(v) as u32 & 0xffffff))
                .collect();
            p.cells.push(Cell {
                bounds: [25, y, unit * 16, unit * 16],
                pixels,
                ..Default::default()
            });
        }
        for (i, n) in cells.iter().take(if bitmap { 0 } else { 256 }).enumerate() {
            let c = if bitmap {
                (num(n) as u32 & 0xffffff).max(1)
            } else {
                mix(
                    p.raised,
                    p.accent,
                    (num(n).max(0) as f64 / max as f64 * 100.) as _,
                )
            };
            let size = if bitmap { unit } else { unit - 2 };
            p.fill(
                25 + i as i32 % 16 * unit,
                y + i as i32 / 16 * unit,
                size,
                size,
                c,
            );
        }
        p.label(
            x,
            y,
            w - x - 30,
            44,
            if bitmap {
                "Bitmap display"
            } else {
                "Memory references"
            },
            WHITE,
            1,
            25,
            0,
        );
        p.label(
            x,
            y + 51,
            w - x - 30,
            34,
            if bitmap {
                format!("{} × {} pixels   ·   0x00RRGGBB", s.grid, s.grid)
            } else {
                "16 × 16 words   ·   accesses per address".into()
            },
            MUTED,
            0,
            15,
            0,
        );
        p.mono(
            x,
            y + 105,
            190,
            35,
            word(
                if bitmap {
                    s.bitmap
                } else {
                    num(&snap["memVisBase"])
                },
                true,
            ),
            CYAN,
            0,
        );
        if bitmap {
            p.btn(
                x + 140,
                y + 105,
                151,
                35,
                "Change base…",
                805,
                WHITE,
                p.raised,
            );
            for (i, n) in [8, 16, 32, 64].into_iter().enumerate() {
                p.btn(
                    x + 76 * i as i32,
                    y + 161,
                    71,
                    32,
                    n.to_string(),
                    880 + i,
                    if n == s.grid { p.accent } else { WHITE },
                    if n == s.grid { p.tint } else { p.raised },
                );
            }
            p.btn(x, y + 220, 158, 37, "Gradient example", 103, p.bg, p.accent);
            p.btn(
                x + 168,
                y + 220,
                152,
                37,
                "Sunset example",
                105,
                WHITE,
                p.raised,
            );
        } else {
            p.label(
                x,
                y + 153,
                220,
                35,
                format!("Peak count    {max}"),
                p.accent,
                1,
                16,
                0,
            );
            p.btn(x, y + 211, 166, 36, "Change base…", 884, p.accent, p.tint);
            p.btn(x + 180, y + 211, 101, 36, "Reset", 885, WHITE, p.raised);
        }
    } else if s.tool == 2 {
        let left = w / 2;
        p.label(28, y, left - 30, 37, "Digital lab", WHITE, 1, 23, 0);
        for (j, key) in ["sevenSegLeft", "sevenSegRight"].iter().enumerate() {
            let bits = num(&snap[*key]);
            let ox = 36 + 93 * j as i32;
            for (bit, (dx, dy, sw, sh)) in [
                (9, 0, 49, 7),
                (59, 8, 7, 42),
                (59, 60, 7, 42),
                (9, 103, 49, 7),
                (1, 60, 7, 42),
                (1, 8, 7, 42),
                (9, 51, 49, 7),
                (72, 103, 7, 7),
            ]
            .into_iter()
            .enumerate()
            {
                p.fill(
                    ox + dx,
                    y + 58 + dy,
                    sw,
                    sh,
                    if bits & (1 << bit) != 0 {
                        RED
                    } else {
                        p.raised
                    },
                );
            }
        }
        for i in 0..16 {
            p.btn(
                28 + 48 * (i % 4),
                y + 191 + (i / 4) * 40,
                44,
                36,
                format!("{i:X}"),
                810 + i as usize,
                WHITE,
                p.raised,
            );
        }
        p.label(
            left,
            y,
            left - 20,
            37,
            "Keyboard and display",
            WHITE,
            1,
            23,
            0,
        );
        p.surface([left, y + 52, left - 30, 144], p.bar, 10, p.edge);
        for (n, line) in strv(&snap["mmioDisplayText"])
            .lines()
            .rev()
            .take(5)
            .enumerate()
        {
            p.mono(
                left + 10,
                y + 161 - n as i32 * 23,
                left - 45,
                23,
                line,
                GREEN,
                0,
            );
        }
        p.btn(left, y + 215, 142, 34, "Send key…", 806, p.bg, p.accent);
        p.btn(left + 152, y + 215, 95, 34, "Clear", 807, MUTED, p.raised);
    } else {
        p.label(30, y, 370, 34, "Single precision", MUTED, 1, 18, 0);
        p.label(
            30,
            y + 38,
            w - 245,
            65,
            format!("{:?}", f32::from_bits(s.float)),
            WHITE,
            2,
            38,
            0,
        );
        p.btn(w - 207, y + 51, 174, 39, "Edit value…", 808, p.bg, p.accent);
        let col = (w - 60) / 32;
        for i in 0..32 {
            let on = s.float & (1 << (31 - i)) != 0;
            let c = if i == 0 {
                RED
            } else if i < 9 {
                GOLD
            } else {
                CYAN
            };
            p.btn(
                30 + i * col,
                y + 138,
                col - 2,
                44,
                if on { "1" } else { "0" },
                830 + i as usize,
                if on { p.bg } else { c },
                if on { c } else { p.raised },
            );
        }
        let exp = (s.float >> 23) & 255;
        for (i, (title, val, c)) in [
            ("Sign", s.float >> 31, RED),
            ("Exponent", exp, GOLD),
            ("Fraction", s.float & 0x7fffff, CYAN),
        ]
        .into_iter()
        .enumerate()
        {
            p.label(
                30 + i as i32 * (w / 3),
                y + 221,
                w / 3 - 30,
                32,
                format!("{title}     {val}"),
                c,
                1,
                17,
                0,
            );
        }
        p.mono(30, y + 282, 240, 26, word(s.float as i32, true), WHITE, 0);
    }
}
fn tour(p: &mut Panel, s: &State, w: i32, end: i32) {
    let width = (w - 52).min(928);
    let x = (w - width) / 2;
    let y = Y + ((end - Y - 388) / 2).max(8);
    let side = width / 2;
    let code = x + side;
    let cw = side - 24;
    let left = x + 28;
    p.surface([x, y, width, 388], p.bar, 20, mix(p.bar, WHITE, 14));
    p.label(
        left,
        y + 21,
        side - 40,
        44,
        "Welcome to MARS",
        WHITE,
        1,
        29,
        0,
    );
    p.label(
        left,
        y + 67,
        side - 40,
        26,
        "Print your first number in MIPS.",
        MUTED,
        0,
        16,
        0,
    );
    for (i, (icon, title, hint)) in [
        (
            Icon::File,
            "Choose a number",
            "Use − or + to change the value in $a0.",
        ),
        (
            Icon::Assemble,
            "Assemble   F3",
            "Translate Print.asm into machine code.",
        ),
        (Icon::Play, "Run   F5", "Find your number in Run I/O."),
        (
            Icon::Step,
            "Step   F7     Backstep   F8",
            "Follow each change in Registers.",
        ),
    ]
    .into_iter()
    .enumerate()
    {
        let row = y + 108 + i as i32 * 53;
        p.tool([left, row + 5, 32, 32], icon, "", "", 0, p.accent, p.tint)
            .radius = 9;
        p.label(left + 45, row, side - 81, 22, title, WHITE, 1, 15, 0);
        p.label(left + 45, row + 21, side - 81, 21, hint, MUTED, 0, 13, 0);
    }
    p.btn(left, y + 331, 142, 35, "Open example", 93, p.bg, p.accent);
    p.btn(left + 152, y + 331, 101, 35, "Skip tour", 40, MUTED, 0);
    p.surface([code, y + 24, cw, 340], p.raised, 13, p.edge);
    p.tool(
        [code + 6, y + 26, 136, 44],
        Icon::File,
        "Print.asm",
        "",
        0,
        WHITE,
        0,
    )
    .center = false;
    p.btn(code + cw - 130, y + 34, 31, 28, "−", 88, WHITE, p.bar);
    p.btn(
        code + cw - 96,
        y + 34,
        48,
        28,
        s.tour.to_string(),
        0,
        p.accent,
        0,
    );
    p.tool(
        [code + cw - 45, y + 34, 31, 28],
        Icon::Add,
        "",
        "Increase number",
        89,
        WHITE,
        p.bar,
    )
    .icon_size = 13;
    p.fill(code + 1, y + 72, cw - 2, 238, p.bg);
    let n = s.tour.to_string();
    for (i, (name, value)) in [
        (".text", ""),
        (".globl main", ""),
        ("main:", ""),
        ("addi", n.as_str()),
        ("addi", "1"),
        ("syscall", ""),
        ("addi", "10"),
        ("syscall", ""),
    ]
    .into_iter()
    .enumerate()
    {
        let row = y + 87 + i as i32 * 26;
        if i == 3 {
            p.fill(code + 1, row, cw - 2, 26, p.tint);
            p.fill(code + 1, row, 3, 26, p.accent);
        }
        p.mono(
            code + 18,
            row,
            23,
            26,
            (i + 2).to_string(),
            if i == 3 { p.accent } else { DIM },
            0,
        );
        let fg = s.color(match i {
            0 | 1 => "directive",
            2 => "label",
            _ => "opcode",
        });
        let dx = if i < 3 { 42 } else { 74 };
        p.label(
            code + dx,
            row,
            if value.is_empty() { 125 } else { 48 },
            26,
            name,
            fg,
            4,
            16,
            0,
        );
        if !value.is_empty() {
            p.label(
                code + 126,
                row,
                110,
                26,
                if i == 3 { "$a0, $zero," } else { "$v0, $zero," },
                s.color("register"),
                2,
                16,
                0,
            );
            p.label(code + 237, row, 53, 26, value, s.color("number"), 2, 16, 0);
        }
    }
    p.tool(
        [code + 6, y + 310, 170, 54],
        Icon::Terminal,
        "Expected output",
        "",
        0,
        MUTED,
        0,
    )
    .center = false;
    p.label(code + cw - 65, y + 310, 54, 54, n, GREEN, 4, 21, 0);
}
fn studio(p: &mut Panel, s: &State, w: i32, end: i32) {
    let t = &s.palettes[s.theme];
    p.label(30, Y + 10, w - 430, 43, strv(&t["name"]), WHITE, 1, 25, 281);
    p.label(
        30,
        Y + 53,
        w - 80,
        26,
        strv(&t["tagline"]),
        MUTED,
        0,
        14,
        285,
    );
    p.btn(
        w - 394,
        Y + 18,
        138,
        34,
        "New from this",
        280,
        p.accent,
        p.tint,
    );
    p.btn(w - 244, Y + 18, 100, 34, "Themes   ▾", 84, WHITE, p.raised);
    p.btn(w - 130, Y + 18, 100, 34, "Done", 45, p.bg, p.accent);
    let width = (w - 60) / 4;
    let rh = ((end - Y - 165) / 5).clamp(42, 83);
    for (i, k) in COLORS.iter().enumerate() {
        let row = Y + 91 + (i / 4) as i32 * rh;
        let x = 30 + i as i32 % 4 * width;
        let color = s.color(k);
        p.surface([x, row, width - 10, rh - 6], p.bar, 9, p.edge);
        p.btn(
            x + 9,
            row + 8,
            28,
            rh - 22,
            "",
            330 + i,
            WHITE,
            color.max(1),
        );
        p.label(
            x + 52,
            row,
            width - 64,
            (rh - 6) / 2,
            [
                "Canvas",
                "Accent",
                "Surface",
                "Elevated surface",
                "Gutter",
                "Caret",
                "Text",
                "Comments",
                "Directives",
                "Instructions",
                "Registers",
                "Labels",
                "Strings",
                "Numbers",
                "Selection",
                "Search matches",
                "Secondary text",
                "Program counter",
                "Changed registers",
                "Changed data",
            ][i],
            WHITE,
            1,
            14,
            330 + i,
        );
        p.mono(
            x + 52,
            row + (rh - 6) / 2,
            width - 64,
            (rh - 6) / 2,
            format!("#{color:06X}"),
            MUTED,
            330 + i,
        );
    }
    for (i, (title, id)) in [
        ("Import JSON", 284),
        ("Export JSON", 283),
        ("Rename", 281),
        ("Description", 285),
        (if s.theme < 7 { "Reset" } else { "Delete" }, 282),
    ]
    .iter()
    .enumerate()
    {
        p.btn(
            30 + i as i32 * 147,
            Y + 102 + 5 * rh,
            137,
            35,
            *title,
            *id,
            if *id == 282 { RED } else { WHITE },
            p.raised,
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn folder_filter_keeps_real_indices_and_reveals_the_active_file_once() {
        let mut s = State {
            project: (0..1200)
                .map(|i| PathBuf::from(format!("Lab{i}.asm")))
                .collect(),
            ..Default::default()
        };
        s.filter_files(" LAB115 ".into());
        assert_eq!(s.project_rows[0], 115);
        assert_eq!(s.project_rows[1], 1150);
        s.filter_files("missing".into());
        assert!(s.project_rows.is_empty());
        s.filter_files(String::new());
        let file = Some(Path::new("Lab1199.asm"));
        s.position_files(10, file);
        assert_eq!(s.project_top, 1190);
        s.project_top = 0;
        s.position_files(10, file);
        assert_eq!(s.project_top, 0, "manual scrolling should stick");
    }

    #[test]
    fn labels_keep_their_jump_targets_when_filtered_and_resized() {
        let mut s = State {
            settings: json!({"labelWindowVisibility":true}),
            labels: vec![
                json!({"name":"main","isData":false}),
                json!({"name":"terms","isData":true}),
            ],
            ..Default::default()
        };
        s.init_settings(&json!({}));
        for right in [686, 879, 880, 1039, 1132, 1424] {
            s.reg_x = right;
            for group in 0..3 {
                s.label_group = group;
                let mut p = Panel::new(&s);
                debugger(&mut p, &mut s, right, 382, &BTreeSet::new());
                let has = |id| p.cells.iter().any(|c| c.action == id);
                assert_eq!(has(JUMP_LABEL), right >= 880 && group != 1);
                assert_eq!(has(JUMP_LABEL + 1), right >= 880 && group != 2);
                for cell in p.cells {
                    let [x, y, w, h] = cell.bounds;
                    assert!(x >= 0 && x + w <= right && y >= Y && y + h <= 382);
                }
            }
        }
    }

    #[test]
    fn filtered_labels_and_instruction_indicators_cannot_edit_the_machine() {
        let mut s = State {
            reg_x: 1150,
            settings: json!({"labelWindowVisibility":true}),
            regs: json!({"pc": 4}),
            instructions: vec![
                json!({"address":0, "sourceLine":10, "source":"la $a0, title"}),
                json!({"address":4, "sourceLine":10, "source":""}),
            ],
            labels: vec![Value::Null; 2000],
            label_filter: "terms".into(),
            ..Default::default()
        };
        s.init_settings(&json!({}));
        s.labels.push(json!({"name":"terms","isData":true}));
        let mut p = Panel::new(&s);
        debugger(&mut p, &mut s, 1150, 560, &BTreeSet::from([4]));
        assert!(p
            .cells
            .iter()
            .any(|c| c.label == "terms" && c.action == JUMP_LABEL + 2000));
        assert!(p
            .cells
            .iter()
            .any(|c| c.icon == Some(Icon::Play) && c.action == 0));
        assert!(p
            .cells
            .iter()
            .any(|c| c.icon == Some(Icon::Dot) && c.action == 10001));
        assert!(p
            .cells
            .iter()
            .any(|c| c.label == "la $a0, title" && c.action == 600001));
    }

    #[test]
    fn address_operands_keep_their_original_text_and_colors() {
        let spans = operands("$8,0x00000004($16)", GOLD, BLUE);
        assert_eq!(
            spans.iter().map(|(t, _)| t.as_str()).collect::<String>(),
            "$8,0x00000004($16)"
        );
        assert_eq!(spans[0].1, GOLD);
        assert_eq!(spans[2].1, BLUE);
        assert_eq!(spans[4].1, GOLD);
    }
}
