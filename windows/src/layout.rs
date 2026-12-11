use super::*;
use shell::{mix, Cell, Frame};
const WHITE: u32 = 0xeff2f8;
const MUTED: u32 = 0xa5aec1;
const DIM: u32 = 0x778398;
const GREEN: u32 = 0x72dfa9;
const BLUE: u32 = 0x92bdff;
const CYAN: u32 = 0x73d7de;
const RED: u32 = 0xff687d;
const GOLD: u32 = 0xf8c777;
const Y: i32 = 90;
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
            bar: mix(s.color("surface"), 0xdee4ff, 3),
            raised: mix(s.color("elevated"), 0xdee4ff, 5),
            edge: mix(bg, 0xdee4ff, 13),
            accent,
            tint: mix(bg, accent, 14),
        }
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
                radius: 5,
                ..Default::default()
            });
        }
    }
    fn tab(&mut self, x: i32, y: i32, w: i32, label: &str, action: usize, sel: bool) {
        self.btn(
            x,
            y,
            w,
            35,
            label,
            action,
            if sel { WHITE } else { MUTED },
            if sel { self.raised } else { 0 },
        );
        if sel {
            self.fill(x + 8, y + 33, w - 16, 2, self.accent);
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
        let (bg, bar, raised, edge, accent) = (p.bg, p.bar, p.raised, p.edge, p.accent);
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
        let full = matches!(
            s.page,
            Page::Appearance
                | Page::Reference
                | Page::Analysis
                | Page::Hardware
                | Page::Tour
                | Page::Studio
        );
        let inspector = s.regs_visible && !full && (w >= 950 || s.page == Page::Edit);
        let right = w - if inspector {
            if w >= 1180 {
                303
            } else {
                257
            }
        } else {
            0
        };
        let left = if s.page == Page::Edit && s.sidebar {
            186
        } else {
            0
        };
        let console = (s.console && !full) || s.task != 0;
        let floor = h - 28;
        let bottom = floor - if console { (h / 5).clamp(120, 208) } else { 0 };
        s.reg_x = right;
        s.body_left = left;
        p.fill(0, 0, w, h, bg);
        p.fill(0, 35, w, 54, bar);
        p.rule(0, 89, w);
        p.label(16, 0, 66, 35, "MARS", accent, 1, 17, 54);
        let mut x = 86;
        for (i, (name, len)) in [
            ("File", 44),
            ("Edit", 46),
            ("View", 52),
            ("Run", 45),
            ("Tools", 54),
            ("Settings", 74),
            ("Help", 52),
        ]
        .iter()
        .enumerate()
        {
            p.btn(x, 3, *len, 29, *name, i + 1, MUTED, 0);
            x += len;
        }
        p.btn(
            w - 318,
            3,
            108,
            28,
            "Appearance",
            45,
            if s.page == Page::Appearance {
                accent
            } else {
                MUTED
            },
            0,
        );
        p.btn(
            w - 207,
            3,
            96,
            28,
            "Reference",
            52,
            if s.page == Page::Reference {
                accent
            } else {
                MUTED
            },
            0,
        );
        p.fill(w - 105, 10, 1, 15, edge);
        p.label(w - 90, 0, 87, 35, "MIPS  4.5", MUTED, 1, 13, 54);
        for (x, n, t, id, active) in [
            (12, 68, "Edit", 40, s.page == Page::Edit),
            (82, 84, "Execute", 41, s.page == Page::Execute),
        ] {
            p.btn(
                x,
                45,
                n,
                33,
                t,
                id,
                if active { accent } else { MUTED },
                if active { p.tint } else { 0 },
            );
        }
        p.fill(179, 48, 1, 27, edge);
        let wide = w >= 1130;
        let mut x = 194;
        for (id, title, small, n, allowed) in [
            (
                30,
                "Assemble   F3",
                "Assemble",
                119,
                !s.running && !s.busy && s.ready,
            ),
            (
                31,
                "▶   Run   F5",
                "▶ Run",
                98,
                !s.running && !s.busy && s.ready,
            ),
            (32, "Step   F7", "Step", 83, !s.running && !s.busy),
            (
                33,
                "Backstep   F8",
                "Back",
                110,
                s.regs["canBackstep"] == true && !s.running && s.assembled,
            ),
            (34, "Pause", "Pause", 65, s.running),
            (35, "Stop", "Stop", 58, s.running),
            (36, "↻   Reset", "Reset", 82, s.assembled && !s.running),
        ] {
            let ww = if wide {
                n
            } else if id == 30 {
                89
            } else {
                62
            };
            let (fg, fill) = if !allowed {
                (DIM, 0)
            } else {
                match id {
                    30 => (0x19191c, accent),
                    31 => (GREEN, mix(bg, GREEN, 13)),
                    35 => (RED, 0),
                    _ => (WHITE, 0),
                }
            };
            p.btn(
                x,
                46,
                ww,
                32,
                if wide { title } else { small },
                if allowed { id } else { 0 },
                fg,
                fill,
            );
            x += ww + 4;
        }
        if w - x > 281 {
            p.btn(
                w - 276,
                46,
                118,
                32,
                "Statistics",
                51,
                if s.page == Page::Analysis {
                    accent
                } else {
                    MUTED
                },
                0,
            );
        }
        p.btn(
            w - 148,
            46,
            134,
            32,
            if s.speed == 9 {
                "Unlimited   ▾".into()
            } else {
                format!("{} inst/s   ▾", SPEEDS[s.speed])
            },
            8,
            WHITE,
            raised,
        );
        p.flush(&mut f, 0);

        if left > 0 {
            p.fill(0, Y, left - 1, bottom - Y, bar);
            p.fill(left - 1, Y, 1, bottom - Y, edge);
            p.label(14, Y, left - 27, 35, "EXPLORER", MUTED, 1, 12, 12);
            let count = ((bottom - Y - 36) / 28).max(0) as usize;
            s.project_top = s.project_top.min(s.project.len().saturating_sub(count));
            for (i, path) in s.project.iter().enumerate().skip(s.project_top).take(count) {
                let row = Y + 36 + 28 * (i - s.project_top) as i32;
                if doc.path.as_ref() == Some(path) {
                    p.fill(0, row, left - 1, 28, p.tint);
                }
                p.label(
                    15,
                    row,
                    left - 22,
                    28,
                    file_name(path),
                    WHITE,
                    0,
                    13,
                    i + 2000,
                );
            }
        }
        if s.page == Page::Edit {
            p.fill(left, Y, right - left, 36, bar);
            p.rule(left, Y + 35, right - left);
            let mut x = left + 5;
            let max_tabs = ((right - left - 220) / 161).max(1) as usize;
            let start = (s.tab + 1).saturating_sub(max_tabs);
            for (i, d) in s.docs.iter().enumerate().skip(start).take(max_tabs) {
                let active = i == s.tab;
                if active {
                    p.fill(x, Y, 157, 35, bg);
                    p.fill(x, Y, 157, 2, accent);
                }
                p.label(
                    x + 10,
                    Y,
                    19,
                    35,
                    if d.dirty() { "●" } else { "≡" },
                    accent,
                    1,
                    15,
                    1000 + i,
                );
                p.label(
                    x + 31,
                    Y,
                    if active { 98 } else { 122 },
                    35,
                    &d.name,
                    if active { WHITE } else { MUTED },
                    1,
                    13,
                    1000 + i,
                );
                if active {
                    p.btn(x + 130, Y + 5, 23, 25, "×", 17, MUTED, 0);
                }
                x += 160;
            }
            p.btn(x, Y + 4, 27, 27, "＋", 10, WHITE, 0);
            if s.docs.len() > max_tabs {
                p.btn(x + 28, Y + 4, 27, 27, "▾", 70, MUTED, 0);
            }
            if right - left > 445 {
                p.btn(right - 168, Y + 4, 72, 27, "Format", 24, MUTED, 0);
                p.btn(
                    right - 96,
                    Y + 4,
                    91,
                    27,
                    if s.smart { "Smart IDE" } else { "Classic" },
                    26,
                    if s.smart { accent } else { MUTED },
                    0,
                );
            }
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

        if console {
            p.fill(0, bottom, right, 36, bar);
            p.rule(0, bottom, right);
            p.tab(0, bottom + 1, 141, "MARS Messages", 55, !s.io);
            p.tab(141, bottom + 1, 96, "Run I/O", 56, s.io);
            p.btn(right - 165, bottom + 4, 59, 27, "Copy", 58, MUTED, 0);
            p.btn(right - 105, bottom + 4, 59, 27, "Clear", 57, MUTED, 0);
            p.btn(right - 43, bottom + 4, 38, 27, "×", 43, MUTED, 0);
            if s.task != 0 {
                p.fill(0, floor - 36, right, 36, p.tint);
                if matches!(s.task, 65..=67) {
                    if let Some(n) = source::number(&self.input.value()) {
                        p.label(
                            248,
                            bottom + 1,
                            right - 417,
                            35,
                            format!("{n}    0x{n:08X}    {n:032b}"),
                            CYAN,
                            2,
                            13,
                            0,
                        );
                    }
                }
                p.label(12, floor - 36, 171, 36, &s.prompt, accent, 1, 13, 0);
                p.btn(right - 134, floor - 32, 62, 28, "Enter", 91, bg, accent);
                p.btn(right - 70, floor - 32, 67, 28, "Cancel", 92, WHITE, 0);
            }
        }
        p.flush(&mut f, 4);
        p.fill(0, floor, w, 28, bar);
        p.rule(0, floor, w);
        p.label(
            13,
            floor,
            15,
            28,
            "●",
            if s.running { GREEN } else { accent },
            0,
            11,
            0,
        );
        p.label(31, floor, 184, 28, &s.status, WHITE, 1, 12, 55);
        let doc = &s.docs[s.tab];
        if s.assembled {
            p.mono(
                220,
                floor,
                135,
                28,
                format!("PC {}", word(num(&s.regs["pc"]), true)),
                accent,
                69,
            );
        } else if !doc.warnings.is_empty() {
            p.label(
                219,
                floor,
                135,
                28,
                format!(
                    "{} problem{}   ▴",
                    doc.warnings.len(),
                    if doc.warnings.len() > 1 { "s" } else { "" }
                ),
                GOLD,
                1,
                12,
                71,
            );
        }
        let pos = doc.edit.get(SCI_GETCURRENTPOS);
        if w > 995 {
            p.label(
                w - 583,
                floor,
                102,
                28,
                if s.autosave {
                    "Auto-save on"
                } else {
                    "Auto-save off"
                },
                MUTED,
                0,
                12,
                16,
            );
        }
        p.label(
            w - 472,
            floor,
            131,
            28,
            format!(
                "Ln {}, Col {}",
                doc.edit.line() + 1,
                doc.edit.send(SCI_GETCOLUMN, pos, 0) + 1
            ),
            MUTED,
            0,
            12,
            23,
        );
        for (i, (text, id)) in [
            ("Explorer", 44),
            ("Console", 43),
            ("Registers", 42),
            ("Settings", 6),
        ]
        .iter()
        .enumerate()
        {
            p.btn(
                w - 339 + i as i32 * 84,
                floor + 1,
                82,
                26,
                *text,
                *id,
                MUTED,
                0,
            );
        }
        p.flush(&mut f, 5);
        let _ = self.tx.force_send(f);
        let task = s.task != 0;
        let io = s.io as usize;
        let edit = s.page == Page::Edit;
        let tab = s.tab;
        let editor = s.docs[tab].edit;
        for (n, d) in self.s.docs.iter().enumerate() {
            self.resize(
                d.edit,
                [left, Y + 43, right - left - 1, bottom - Y - 47],
                n == tab && edit,
            );
        }
        for (n, c) in self.logs.iter().enumerate() {
            self.resize(
                *c,
                [
                    0,
                    bottom + 41,
                    right - 1,
                    floor - bottom - if task { 78 } else { 42 },
                ],
                console && n == io,
            );
        }
        self.resize(self.input, [184, floor - 31, right - 325, 26], task);
        unsafe {
            if task && GetFocus() != self.input.0 {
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
    p.btn(
        x + 9,
        Y + 43,
        width - 150,
        27,
        if s.reg_filter.is_empty() {
            "Filter registers…"
        } else {
            &s.reg_filter
        },
        61,
        MUTED,
        p.raised,
    );
    p.btn(
        w - 136,
        Y + 43,
        77,
        27,
        ["All ▾", "Changed", "Nonzero"][s.reg_mode],
        60,
        MUTED,
        0,
    );
    let hex = s.settings["displayValuesInHex"] == true;
    p.btn(
        w - 59,
        Y + 43,
        51,
        27,
        if s.bank == 1 {
            ["Float", "Pair"][s.dis_mode]
        } else if hex {
            "Hex"
        } else {
            "Dec"
        },
        if s.bank == 1 { 73 } else { 59 },
        p.accent,
        p.tint,
    );
    let bank = BANKS[s.bank];
    let changed = list(&s.regs[["changedGpr", "changedCp1", "changedCp0"][s.bank]]);
    let mut y = Y + 78;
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
    let vx = w - if width > 280 { 114 } else { 104 };
    p.rule(x, y, width);
    for (offset, title) in [(11, "Name"), (76, "#"), (108, "Role"), (vx - x, "Value")] {
        p.caption(x + offset, y, 55, title);
    }
    y += 25;
    p.rule(x, y, width);
    let roles = [
        "Zero", "Temp", "Result", "Result", "Arg", "Arg", "Arg", "Arg", "Temp", "Temp", "Temp",
        "Temp", "Temp", "Temp", "Temp", "Temp", "Saved", "Saved", "Saved", "Saved", "Saved",
        "Saved", "Saved", "Saved", "Temp", "Temp", "Kernel", "Kernel", "Global", "Stack", "Frame",
        "Return", "PC", "High", "Low",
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
    let rh = if end >= 800 { 23 } else { 22 };
    let visible = ((end - y - 28) / rh).max(1) as usize;
    s.reg_top = s.reg_top.min(rows.len().saturating_sub(visible));
    for (i, r) in rows.iter().enumerate().skip(s.reg_top).take(visible) {
        let n = num(&r["number"]) as usize;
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
            p.fill(
                x + 1,
                y,
                width - 1,
                rh,
                mix(p.bar, s.color("regChange"), 14),
            );
            p.fill(x + 1, y, 3, rh, p.accent);
        } else if i % 2 == 1 {
            p.fill(x + 1, y, width - 1, rh, mix(p.bar, p.bg, 30));
        }
        let cmd = if s.bank == 0 && n == 0 { 0 } else { 6000 + n };
        p.mono(
            x + 11,
            y,
            65,
            rh,
            strv(&r["name"]),
            if hot { p.accent } else { WHITE },
            cmd,
        );
        p.label(x + 76, y, 29, rh, n.to_string(), DIM, 2, 13, 0);
        if s.bank == 0 {
            p.label(x + 108, y, vx - x - 108, rh, roles[n], MUTED, 0, 12, 0);
        }
        let val_x = if s.bank == 0 { vx } else { x + 109 };
        p.mono(
            val_x,
            y,
            w - val_x - 3,
            rh,
            &value,
            if hot {
                p.accent
            } else if value == "0x00000000" || value == "0" {
                MUTED
            } else {
                WHITE
            },
            cmd,
        );
        y += rh;
    }
    if rows.is_empty() {
        p.caption(x + 15, y + 14, width - 30, "No matching registers");
    } else {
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
        if visible < rows.len() {
            p.btn(w - 77, end - 26, 34, 23, "↑", 76, WHITE, 0);
            p.btn(w - 40, end - 26, 34, 23, "↓", 77, WHITE, 0);
        }
    }
}

fn debugger(p: &mut Panel, s: &mut State, right: i32, end: i32, breaks: &BTreeSet<i32>) {
    let split = Y + (end - Y) * 55 / 100;
    s.split = split;
    let labels = s.settings["labelWindowVisibility"] == true && right >= 880;
    let width = if labels { right - 201 } else { right };
    p.fill(0, Y, right, 35, p.bar);
    p.label(15, Y, 130, 35, "Text segment", WHITE, 1, 14, 0);
    if width > 670 {
        p.label(
            144,
            Y,
            130,
            35,
            format!("{} instructions", s.instructions.len()),
            MUTED,
            0,
            12,
            0,
        );
    }
    for (offset, title, cmd) in [
        (370, "Arguments", 50),
        (273, "Go to PC", 69),
        (183, "Labels", 72),
        (106, "↑", 74),
        (61, "↓", 75),
    ] {
        p.btn(
            width - offset,
            Y + 4,
            match cmd {
                50 => 91,
                69 => 84,
                72 => 69,
                _ => 38,
            },
            27,
            title,
            cmd,
            if cmd == 72 && labels { p.accent } else { MUTED },
            0,
        );
    }
    for (x, t) in [
        (11, "BP"),
        (49, "Address"),
        (155, "Code"),
        (264, "Basic"),
        (514, "Source"),
    ] {
        p.caption(x, Y + 35, 91, t);
    }
    let mut y = Y + 60;
    let rh = if end - Y < 535 { 22 } else { 25 };
    s.rows = ((split - y) / rh).max(1) as usize;
    s.top = s.top.min(s.instructions.len().saturating_sub(s.rows));
    let ah = s.settings["displayAddressesInHex"] != false;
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
        p.btn(
            4,
            y,
            34,
            rh,
            if bp {
                "●"
            } else if hot && s.regs["inDelaySlot"] == true {
                "D"
            } else if hot {
                "▶"
            } else {
                "○"
            },
            10000 + i,
            if bp && !s.muted {
                RED
            } else if hot {
                p.accent
            } else {
                DIM
            },
            0,
        );
        p.mono(
            49,
            y,
            104,
            rh,
            word(addr, ah),
            if hot { WHITE } else { MUTED },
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
        p.mono(264, y, 62, rh, op, p.accent, 0);
        p.mono(327, y, 181, rh, rest.trim(), GOLD, 0);
        p.mono(
            514,
            y,
            width - 523,
            rh,
            format!(
                "{:>3}  {}",
                num(&r["sourceLine"]),
                strv(&r["source"]).trim()
            ),
            MUTED,
            600000 + i,
        );
        y += rh;
    }
    if labels {
        p.fill(width, Y, 1, split - Y, p.edge);
        p.label(width + 13, Y, 72, 35, "Labels", WHITE, 1, 14, 72);
        p.btn(
            width + 97,
            Y + 4,
            92,
            27,
            if s.label_filter.is_empty() {
                "Filter…"
            } else {
                &s.label_filter
            },
            94,
            MUTED,
            p.raised,
        );
        p.label(
            width + 13,
            Y + 35,
            80,
            25,
            if s.label_sort { "Symbol ↑" } else { "Symbol" },
            MUTED,
            1,
            12,
            95,
        );
        p.label(
            width + 100,
            Y + 35,
            92,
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
        let subset = s
            .labels
            .iter()
            .enumerate()
            .filter(|(_, v)| strv(&v["name"]).to_lowercase().contains(&s.label_filter))
            .collect::<Vec<_>>();
        s.label_top = s.label_top.min(subset.len().saturating_sub(s.rows));
        for (n, (i, r)) in subset
            .into_iter()
            .skip(s.label_top)
            .take(s.rows)
            .enumerate()
        {
            let row = Y + 60 + n as i32 * rh;
            p.mono(
                width + 13,
                row,
                85,
                rh,
                strv(&r["name"]),
                if r["isData"] == true { CYAN } else { p.accent },
                3000 + i,
            );
            p.mono(
                width + 100,
                row,
                101,
                rh,
                word(num(&r["address"]), ah),
                MUTED,
                3000 + i,
            );
        }
    }
    p.fill(0, split, right, 36, p.bar);
    p.label(15, split, 122, 36, "Data segment", WHITE, 1, 14, 0);
    p.btn(142, split + 4, 40, 28, "‹", 63, WHITE, 0);
    p.btn(185, split + 4, 81, 28, "Base   ▾", 9, MUTED, p.raised);
    p.btn(269, split + 4, 40, 28, "›", 64, WHITE, 0);
    p.btn(317, split + 4, 136, 28, "Go to address…", 65, MUTED, 0);
    p.btn(
        right - 115,
        split + 4,
        99,
        28,
        ["Hex   ▾", "Decimal   ▾", "ASCII   ▾"][s.mem_mode],
        68,
        p.accent,
        p.tint,
    );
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
    let count = ((end - split - 62) / 22).max(1) as usize;
    for (row, words) in s.mem.chunks(s.cols).take(count).enumerate() {
        let y = split + 61 + row as i32 * 22;
        if row % 2 == 0 {
            p.fill(0, y, right, 22, mix(p.bg, p.bar, 55));
        }
        p.mono(15, y, 99, 22, word(num(&words[0]["address"]), ah), MUTED, 0);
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
                p.fill(x - 4, y, cw, 22, mix(p.bg, s.color("dataChange"), 20));
            }
            p.mono(
                x,
                y,
                cw - 1,
                22,
                v,
                if changed {
                    p.accent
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
    p.btn(
        w - 379,
        Y + 15,
        238,
        35,
        if s.help_filter.is_empty() {
            "Search instructions…"
        } else {
            &s.help_filter
        },
        62,
        MUTED,
        p.raised,
    );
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
        p.fill(x, Y + 72, side, h, p.bar);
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
            p.fill(x + 24, y + 27, side - 48, 6, p.raised);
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
    let rh = ((end - Y - 112) / 7).clamp(40, 60);
    for (i, t) in s.palettes.iter().take(7).enumerate() {
        let label = &strv(&t["name"]);
        let accent = &(num(&t["accentHex"]) as u32);
        let bg = &(num(&t["canvasHex"]) as u32);
        let y = Y + 101 + i as i32 * rh;
        p.fill(
            27,
            y,
            side,
            rh - 5,
            if s.theme == i { p.tint } else { p.bar },
        );
        p.fill(27, y, 5, rh - 5, *accent);
        p.label(
            48,
            y,
            side - 140,
            rh - 5,
            *label,
            if s.theme == i { p.accent } else { WHITE },
            1,
            15,
            140 + i,
        );
        p.btn(
            side - 101,
            y + 5,
            88,
            rh - 15,
            "$t0   42",
            140 + i,
            *accent,
            *bg,
        );
        if s.theme == i {
            p.label(side - 5, y, 31, rh - 5, "✓", p.accent, 1, 16, 0);
        }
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
    p.fill(x, Y + 151, side - 5, 135, p.bar);
    for (i, (line, c)) in [
        ("# Sum two registers", GREEN),
        ("main:", CYAN),
        ("    addu  $t2, $t0, $t1", p.accent),
        ("    jr    $ra", GOLD),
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
        200,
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
        p.fill(left, y + 52, left - 30, 144, p.bar);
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
    let width = (w - 84).min(1100);
    let x = (w - width) / 2;
    let y = Y + ((end - Y - 400) / 2).max(8);
    let side = width / 2;
    let code_x = x + side + 18;
    let cw = side - 18;
    p.label(
        x,
        y,
        side,
        24,
        "MARS     /     QUICK TOUR",
        p.accent,
        1,
        13,
        0,
    );
    p.label(
        x,
        y + 32,
        side,
        54,
        "Run your first program",
        WHITE,
        1,
        if side > 445 { 36 } else { 29 },
        0,
    );
    for (i, (a, b)) in [
        ("Choose a number", "Change the value loaded into $a0."),
        (
            "Assemble   ·   F3",
            "Translate the five instructions into machine code.",
        ),
        ("Run   ·   F5", "Read the printed number in Run I/O."),
        (
            "Step   ·   F7     /     Backstep   ·   F8",
            "Watch registers change one instruction at a time.",
        ),
    ]
    .iter()
    .enumerate()
    {
        let row = y + 109 + i as i32 * 61;
        p.btn(
            x,
            row + 4,
            34,
            34,
            format!("0{}", i + 1),
            0,
            p.accent,
            p.tint,
        );
        p.label(x + 51, row, side - 51, 22, *a, WHITE, 1, 16, 0);
        p.label(x + 51, row + 23, side - 51, 22, *b, MUTED, 0, 14, 0);
    }
    p.btn(x, y + 365, 166, 38, "Open example", 93, p.bg, p.accent);
    p.btn(x + 182, y + 365, 141, 38, "Skip tour", 40, MUTED, 0);
    p.fill(code_x, y + 4, cw, 389, p.bar);
    p.fill(code_x, y + 4, cw, 3, p.accent);
    p.label(code_x + 21, y + 10, 162, 43, "Print.asm", WHITE, 1, 15, 0);
    p.btn(code_x + cw - 145, y + 15, 35, 31, "−", 88, WHITE, p.raised);
    p.btn(
        code_x + cw - 105,
        y + 15,
        48,
        31,
        s.tour.to_string(),
        0,
        p.accent,
        0,
    );
    p.btn(code_x + cw - 50, y + 15, 35, 31, "+", 89, WHITE, p.raised);
    p.fill(code_x + 1, y + 56, cw - 2, 247, mix(p.bg, p.bar, 20));
    for (i, line) in [
        ".text",
        ".globl main",
        "main:",
        "    addi  $a0, $zero, N",
        "    addi  $v0, $zero, 1",
        "    syscall",
        "    addi  $v0, $zero, 10",
        "    syscall",
    ]
    .iter()
    .enumerate()
    {
        let row = y + 72 + i as i32 * 27;
        if i == 3 {
            p.fill(code_x + 1, row, cw - 2, 27, p.tint);
        }
        p.mono(code_x + 21, row, 29, 27, (i + 1).to_string(), DIM, 0);
        p.label(
            code_x + 55,
            row,
            cw - 62,
            27,
            line.replace('N', &s.tour.to_string()),
            match i {
                0 | 1 => 0xc5a4ff,
                2 => CYAN,
                3 | 5 | 7 => p.accent,
                _ => WHITE,
            },
            2,
            16,
            0,
        );
    }
    p.label(
        code_x + 20,
        y + 315,
        cw - 34,
        26,
        "Expected output",
        MUTED,
        1,
        13,
        0,
    );
    p.label(
        code_x + 20,
        y + 341,
        cw - 34,
        36,
        s.tour.to_string(),
        GREEN,
        2,
        23,
        0,
    );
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
        p.fill(x, row, width - 10, rh - 6, p.bar);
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
