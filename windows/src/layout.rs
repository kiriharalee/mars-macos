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
const Y: i32 = 82;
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
            tip,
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
            self.btn(x, y, w, 35, label, action, fg, bg);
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
            186
        } else {
            0
        };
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
            p.files(s, left, right, bottom);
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
            p.tab(0, bottom + 1, 151, "MARS Messages", 55, !s.io);
            p.tab(151, bottom + 1, 104, "Run I/O", 56, s.io);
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
                p.fill(0, row, right, prompt_height, p.tint);
                if matches!(s.task, 65..=67) {
                    if let Some(n) = source::number(&self.input.value()) {
                        p.label(
                            266,
                            bottom + 1,
                            right - 382,
                            35,
                            format!("{n}    0x{n:08X}    {n:032b}"),
                            CYAN,
                            2,
                            13,
                            0,
                        );
                    }
                }
                p.label(12, row, 171, prompt_height, &s.prompt, accent, 1, 13, 0);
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
                    0,
                    bottom + 44,
                    right - 1,
                    floor - bottom - prompt_height - 45,
                ],
                console && n == io,
            );
        }
        self.resize(
            self.input,
            [
                184,
                floor - prompt_height + 5,
                right - 325,
                prompt_height - 10,
            ],
            task,
        );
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
    p.rule(x, Y + 35, width);
    let filter = if !s.reg_filter.is_empty() {
        &s.reg_filter
    } else if width >= 285 {
        "Filter registers"
    } else {
        "Filter"
    };
    let search = p.tool(
        [x + 9, Y + 43, width - 136, 27],
        Icon::Search,
        filter,
        "Filter registers",
        61,
        MUTED,
        p.raised,
    );
    search.center = false;
    search.font = 0;
    search.icon_size = 14;
    p.btn(
        w - 125,
        Y + 43,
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
        Y + 43,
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
    let fit = room / rows.len().max(1) as i32;
    let (rh, visible) = if fit >= 19 {
        (fit.min(24), rows.len())
    } else {
        (21, ((room - 28) / 21).max(1) as usize)
    };
    let highlight = s.color("regChange");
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
            p.fill(x + 1, y, width - 1, rh, mix(p.bar, highlight, 14));
            p.fill(x + 1, y, 3, rh, highlight);
        } else if i % 2 == 1 {
            p.fill(x + 1, y, width - 1, rh, mix(p.bar, p.bg, 18));
        }
        let cmd = if s.bank == 0 && n == 0 { 0 } else { 6000 + n };
        p.label(
            x + 13,
            y,
            number_x - x - 15,
            rh,
            strv(&r["name"]),
            if hot { highlight } else { WHITE },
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

fn debugger(p: &mut Panel, s: &mut State, right: i32, end: i32, breaks: &BTreeSet<i32>) {
    let split = Y + (end - Y) * 55 / 100;
    s.split = split;
    let labels = s.settings["labelWindowVisibility"] == true && right >= 880;
    let width = if labels { right - 201 } else { right };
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
        "Arguments",
        50,
        MUTED,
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
        "",
        72,
        if labels { p.accent } else { MUTED },
        0,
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
    let rh = if end - Y < 535 { 22 } else { 24 };
    s.rows = ((split - y) / rh).max(1) as usize;
    s.top = s.top.min(s.instructions.len().saturating_sub(s.rows));
    let ah = s.settings["displayAddressesInHex"] != false;
    let opcode = s.color("opcode");
    let register = s.color("register");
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
        if !bp && hot && s.regs["inDelaySlot"] == true {
            p.btn(4, y, 34, rh, "D", 10000 + i, p.accent, 0);
        } else {
            let (icon, ink, size) = if bp {
                (Icon::Dot, if s.muted { DIM } else { RED }, 17)
            } else if hot {
                (Icon::Play, p.accent, 13)
            } else {
                (Icon::Breakpoint, mix(p.bg, DIM, 45), 11)
            };
            p.tool(
                [4, y, 34, rh],
                icon,
                "",
                "Toggle breakpoint",
                10000 + i,
                ink,
                0,
            )
            .icon_size = size;
        }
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
        p.label(264, y, 62, rh, op, opcode, 4, 14, 0);
        p.mono(327, y, source_x - 332, rh, rest.trim(), register, 0);
        p.mono(
            source_x,
            y,
            width - source_x - 9,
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
        p.tool(
            [width + 3, Y, 87, 35],
            Icon::Tag,
            "Labels",
            "Hide labels",
            72,
            WHITE,
            0,
        )
        .center = false;
        let search = p.tool(
            [width + 92, Y + 4, 99, 27],
            Icon::Search,
            if s.label_filter.is_empty() {
                "Filter"
            } else {
                &s.label_filter
            },
            "Filter labels",
            94,
            MUTED,
            p.raised,
        );
        search.center = false;
        search.icon_size = 14;
        search.font = 0;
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
                if r["isData"] == true {
                    s.color("label")
                } else {
                    opcode
                },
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
    p.btn(174, split + 4, 79, 28, "Base   ▾", 9, WHITE, p.raised);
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
        "Go to address…",
        "",
        65,
        MUTED,
        0,
    )
    .icon_size = 14;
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
                p.surface(
                    [x - 4, y + 1, cw - 4, 20],
                    mix(p.bg, s.color("dataChange"), 17),
                    4,
                    0,
                );
            }
            p.mono(
                x,
                y,
                cw - 1,
                22,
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
            tip: "Apply theme",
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
