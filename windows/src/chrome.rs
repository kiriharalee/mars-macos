use super::*;

impl Page {
    pub(super) fn has_console(self) -> bool {
        matches!(self, Page::Edit | Page::Execute)
    }

    pub(super) fn has_inspector(self, width: i32) -> bool {
        self == Page::Edit || (self == Page::Execute && width >= 950)
    }
}

impl Panel {
    fn group(&mut self, x: i32, w: i32) {
        self.surface([x, 37, w, 38], self.raised, 12, mix(self.raised, WHITE, 10));
    }

    pub(super) fn toolbar(&mut self, s: &State, w: i32) {
        self.fill(0, 0, w, Y, s.color("surface"));
        self.rule(0, Y - 1, w);
        self.label(16, 0, 56, 31, "MARS", self.accent, 1, 15, 54);
        let mut x = 78;
        for (i, (name, width)) in [
            ("File", 42),
            ("Edit", 43),
            ("View", 48),
            ("Run", 44),
            ("Tools", 52),
            ("Settings", 68),
            ("Help", 48),
        ]
        .into_iter()
        .enumerate()
        {
            self.btn(x, 2, width, 27, name, i + 1, MUTED, 0);
            x += width;
        }
        for (offset, width, icon, title, id, page) in [
            (356, 123, Icon::Palette, "Appearance", 45, Page::Appearance),
            (230, 105, Icon::Chart, "Statistics", 51, Page::Analysis),
            (122, 111, Icon::Book, "Reference", 52, Page::Reference),
        ] {
            let active = s.page == page || (id == 45 && s.page == Page::Studio);
            self.tool(
                [w - offset, 2, width, 27],
                icon,
                title,
                "",
                id,
                if active { self.accent } else { MUTED },
                0,
            )
            .icon_size = 15;
        }

        self.group(12, 162);
        for (x, width, title, id, page) in [
            (16, 70, "Edit", 40, Page::Edit),
            (87, 83, "Execute", 41, Page::Execute),
        ] {
            let active = s.page == page;
            self.btn(
                x,
                41,
                width,
                30,
                title,
                id,
                if active { WHITE } else { MUTED },
                if active {
                    mix(self.raised, WHITE, 16)
                } else {
                    0
                },
            );
        }

        // Keep the transport together as labels collapse at smaller widths.
        let wide = w >= 1040;
        let idle = !s.running && !s.busy;
        let controls = [
            (
                ASSEMBLE,
                Icon::Assemble,
                "Assemble",
                "Assemble  F3",
                108,
                idle && s.ready,
            ),
            (RUN, Icon::Play, "Run", "Run  F5", 78, idle && s.ready),
            (STEP, Icon::Step, "Step", "Step  F7", 78, idle && s.ready),
            (
                BACK,
                Icon::Back,
                "Backstep",
                "Backstep  F8",
                108,
                idle && s.assembled && s.regs["canBackstep"] == true,
            ),
            (34, Icon::Pause, "", "Pause  F9", 40, s.running),
            (35, Icon::Stop, "", "Stop  F11", 40, s.running),
            (
                RESET,
                Icon::Reset,
                "",
                "Reset  F12",
                40,
                s.assembled && idle,
            ),
        ];
        let width = |id, full| if wide || id < STEP { full } else { 36 };
        let total = controls.iter().map(|c| width(c.0, c.4)).sum::<i32>() + 12;
        let mut x = ((w - total) / 2).min(w - 258 - total);
        self.group(x, total);
        x += 4;
        for (id, icon, label, tip, full_width, allowed) in controls {
            if id == 34 {
                self.fill(x + 1, 47, 1, 18, mix(self.raised, WHITE, 14));
                x += 4;
            }
            let n = width(id, full_width);
            let (ink, bg) = match id {
                _ if !allowed => (mix(self.raised, MUTED, 53), 0),
                ASSEMBLE => (self.bg, self.accent),
                RUN => (GREEN, 0),
                35 => (RED, 0),
                _ => (WHITE, 0),
            };
            let c = self.tool(
                [x, 41, n, 30],
                icon,
                if n > 40 { label } else { "" },
                tip,
                if allowed { id } else { 0 },
                ink,
                bg,
            );
            c.icon_size = if id == ASSEMBLE { 18 } else { 16 };
            c.radius = 8;
            x += n;
        }
        let speed = if s.speed == 9 {
            "Unlimited".into()
        } else {
            format!("{} inst/s", SPEEDS[s.speed])
        };
        self.group(w - 247, 119);
        self.tool(
            [w - 245, 39, 115, 34],
            Icon::Speed,
            speed,
            "Run speed",
            8,
            WHITE,
            0,
        )
        .radius = 10;
        self.group(w - 120, 108);
        for (i, (icon, tip, id, available, selected)) in [
            (
                Icon::LeftPane,
                "Explorer",
                44,
                s.page == Page::Edit,
                s.sidebar,
            ),
            (
                Icon::BottomPane,
                "Console  Ctrl+J",
                43,
                s.page.has_console(),
                s.console,
            ),
            (
                Icon::RightPane,
                "Registers  Ctrl+I",
                42,
                s.page.has_inspector(w),
                s.regs_visible,
            ),
        ]
        .into_iter()
        .enumerate()
        {
            self.tool(
                [w - 116 + i as i32 * 34, 41, 32, 30],
                icon,
                "",
                tip,
                if available { id } else { 0 },
                if !available {
                    mix(self.raised, MUTED, 53)
                } else if selected {
                    WHITE
                } else {
                    MUTED
                },
                if available && selected {
                    mix(self.raised, WHITE, 10)
                } else {
                    0
                },
            )
            .icon_size = 18;
        }
    }

    pub(super) fn files(&mut self, s: &mut State, left: i32, right: i32, bottom: i32) {
        let doc = &s.docs[s.tab];
        if left > 0 {
            self.fill(0, Y, left - 1, bottom - Y, self.bar);
            self.fill(left - 1, Y, 1, bottom - Y, self.edge);
            self.tool(
                [3, Y, left - 7, 35],
                Icon::Folder,
                "Explorer",
                "Open folder  Ctrl+Shift+O",
                12,
                WHITE,
                0,
            )
            .center = false;
            self.rule(0, Y + 35, left - 1);
            let count = ((bottom - Y - 42) / 30).max(0) as usize;
            s.project_top = s.project_top.min(s.project.len().saturating_sub(count));
            for (i, path) in s.project.iter().enumerate().skip(s.project_top).take(count) {
                let row = Y + 41 + 30 * (i - s.project_top) as i32;
                let active = doc.path.as_ref() == Some(path);
                let color = if active { self.accent } else { MUTED };
                let c = self.tool(
                    [6, row, left - 13, 28],
                    Icon::File,
                    file_name(path),
                    "",
                    i + 2000,
                    if active { WHITE } else { MUTED },
                    if active { self.tint } else { 0 },
                );
                c.center = false;
                c.icon_color = color;
            }
        }
        let width = right - left;
        self.fill(left, Y, width, 36, self.bar);
        self.rule(left, Y + 35, width);
        let compact = width < 464;
        let tools = if compact { 80 } else { 194 };
        let max_tabs = ((width - tools - 66) / 162).max(1) as usize;
        let start = (s.tab + 1).saturating_sub(max_tabs);
        let tab_width = ((width - tools - 66) / max_tabs.min(s.docs.len()) as i32).min(168);
        let mut x = left;
        for (i, d) in s.docs.iter().enumerate().skip(start).take(max_tabs) {
            let active = i == s.tab;
            let dirty = d.dirty();
            let icon = if dirty { Icon::Dot } else { Icon::File };
            let ink = if active || dirty { self.accent } else { MUTED };
            if active {
                self.fill(x, Y, tab_width, 35, self.raised);
                self.fill(x, Y + 34, tab_width, 2, self.accent);
            }
            let c = self.tool(
                [x, Y, tab_width - if active { 29 } else { 1 }, 34],
                icon,
                &d.name,
                "",
                1000 + i,
                if active { WHITE } else { MUTED },
                0,
            );
            c.center = false;
            c.icon_size = if dirty { 12 } else { 15 };
            c.icon_color = ink;
            if active {
                self.tool(
                    [x + tab_width - 29, Y + 5, 24, 24],
                    Icon::Close,
                    "",
                    "Close file  Ctrl+W",
                    17,
                    MUTED,
                    0,
                )
                .icon_size = 12;
            }
            x += tab_width;
        }
        if s.docs.len() > max_tabs {
            self.tool(
                [right - tools - 64, Y + 4, 29, 27],
                Icon::Down,
                "",
                "Open tabs",
                70,
                MUTED,
                0,
            );
        }
        self.tool(
            [right - tools - 34, Y + 4, 30, 27],
            Icon::Add,
            "",
            "New file  Ctrl+N",
            10,
            self.accent,
            0,
        );
        self.fill(right - tools, Y + 9, 1, 17, self.edge);
        let format_w = if compact { 36 } else { 86 };
        self.tool(
            [right - tools + 3, Y + 4, format_w, 27],
            Icon::Format,
            if compact { "" } else { "Format" },
            "Format code  Ctrl+Shift+F",
            24,
            MUTED,
            0,
        )
        .icon_size = 15;
        let mode = if s.smart { "Smart IDE" } else { "Classic" };
        let accent = self.accent;
        self.tool(
            [
                right - tools + format_w + 4,
                Y + 4,
                tools - format_w - 8,
                27,
            ],
            Icon::Smart,
            if compact { "" } else { mode },
            "Toggle smart suggestions",
            26,
            MUTED,
            0,
        )
        .icon_color = if s.smart { accent } else { MUTED };
    }

    pub(super) fn status_bar(&mut self, s: &State, w: i32, y: i32) {
        self.fill(0, y, w, 28, self.bar);
        self.rule(0, y, w);
        let color = if s.running || s.done {
            GREEN
        } else if s.busy {
            GOLD
        } else if s.assembled {
            BLUE
        } else {
            MUTED
        };
        let status = self.tool(
            [3, y + 1, 192, 26],
            Icon::Dot,
            &s.status,
            "Show messages",
            55,
            WHITE,
            0,
        );
        status.center = false;
        status.size = 12;
        status.icon_size = 10;
        status.icon_color = color;
        let doc = &s.docs[s.tab];
        if s.assembled {
            self.mono(
                200,
                y,
                144,
                28,
                format!("PC  {}", word(num(&s.regs["pc"]), true)),
                self.accent,
                69,
            );
        } else if !doc.warnings.is_empty() {
            let count = doc.warnings.len();
            self.tool(
                [200, y + 1, 115, 26],
                Icon::Warning,
                format!("{count} problem{}", if count == 1 { "" } else { "s" }),
                "Problems and quick fixes  Ctrl+.",
                71,
                GOLD,
                0,
            )
            .size = 12;
        }
        if w >= 960 {
            self.label(
                w - 572,
                y,
                152,
                28,
                strv(&s.palettes[s.theme]["name"]),
                MUTED,
                0,
                12,
                45,
            );
            self.fill(w - 414, y + 8, 1, 12, self.edge);
        }
        let pos = doc.edit.get(SCI_GETCURRENTPOS);
        for (x, width, label, id) in [
            (
                w - 410,
                114,
                if s.autosave {
                    "Auto-save on".into()
                } else {
                    "Auto-save off".into()
                },
                16,
            ),
            (w - 294, 94, format!("Spaces  {}", s.tabsize()), 82),
            (
                w - 198,
                145,
                format!(
                    "Ln {}, Col {}",
                    doc.edit.line() + 1,
                    doc.edit.send(SCI_GETCOLUMN, pos, 0) + 1
                ),
                23,
            ),
        ] {
            self.label(x + 13, y, width - 14, 28, label, MUTED, 0, 12, id);
            self.fill(x + width, y + 8, 1, 12, self.edge);
        }
        self.tool(
            [w - 46, y + 1, 40, 26],
            Icon::Settings,
            "",
            "Settings",
            6,
            MUTED,
            0,
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn toolbar(page: Page, width: i32, running: bool) -> Vec<Cell> {
        let mut s = State {
            page,
            running,
            ready: true,
            ..Default::default()
        };
        s.init_settings(&json!({}));
        let mut panel = Panel::new(&s);
        panel.toolbar(&s, width);
        panel.cells.into_iter().filter(|c| c.action != 0).collect()
    }

    #[test]
    fn buttons_fit_at_the_minimum_width_and_on_both_sides_of_breakpoints() {
        for width in [840, 949, 950, 1039, 1040, 1424] {
            let cells = toolbar(Page::Edit, width, false);
            for (i, c) in cells.iter().enumerate() {
                let [x, y, w, h] = c.bounds;
                assert!(x >= 0 && y >= 0 && x + w <= width && y + h <= Y);
                assert!(!c.label.is_empty() || !c.tip.is_empty());
                for other in &cells[..i] {
                    let [l, t, a, b] = other.bounds;
                    assert!(
                        x >= l + a || l >= x + w || y >= t + b || t >= y + h,
                        "Overlapping controls {} and {} at width {width}",
                        c.action,
                        other.action
                    );
                }
            }
        }
    }

    #[test]
    fn controls_follow_the_running_program_and_available_panels() {
        let has = |cells: &[Cell], id| cells.iter().any(|c| c.action == id);
        let editing = toolbar(Page::Edit, 840, false);
        assert!(has(&editing, ASSEMBLE) && has(&editing, RUN) && !has(&editing, 35));
        let running = toolbar(Page::Execute, 949, true);
        assert!(has(&running, 34) && has(&running, 35) && !has(&running, ASSEMBLE));
        assert!(!has(&running, 42) && !has(&running, 44));
        assert!(has(&toolbar(Page::Execute, 950, false), 42));
        assert!(!has(&toolbar(Page::Tour, 1424, false), 43));
    }
}
