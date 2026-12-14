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
        self.surface(
            [x, 38, w, 40],
            mix(self.bar, WHITE, 6),
            13,
            mix(self.bar, WHITE, 16),
        );
    }

    pub(super) fn toolbar(&mut self, s: &State, w: i32) {
        self.fill(0, 0, w, Y, s.color("surface"));
        self.fill(0, 31, w, Y - 31, self.bar);
        self.rule(0, Y - 1, w);
        let accent = self.accent;
        let brand = self.tool(
            [5, 1, 82, 29],
            Icon::Mars,
            "MARS",
            "About MARS",
            54,
            WHITE,
            0,
        );
        brand.icon_size = 22;
        brand.icon_color = accent;
        self.fill(93, 8, 1, 15, self.edge);
        let mut x = 102;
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
            self.btn(x, 2, width, 27, name, i + 1, mix(MUTED, WHITE, 45), 0);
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

        self.group(12, 191);
        for (x, width, icon, title, tip, id, page) in [
            (16, 82, Icon::Edit, "Edit", "Edit  Ctrl+1", 40, Page::Edit),
            (
                99,
                100,
                Icon::Chip,
                "Execute",
                "Execute  Ctrl+2",
                41,
                Page::Execute,
            ),
        ] {
            let active = s.page == page;
            let c = self.tool(
                [x, 42, width, 32],
                icon,
                title,
                tip,
                id,
                if active { WHITE } else { MUTED },
                if active {
                    mix(self.raised, WHITE, 15)
                } else {
                    0
                },
            );
            c.icon_size = 15;
            c.radius = 9;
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
        let width = |id, full| if wide || id < STEP { full } else { 33 };
        let total = controls.iter().map(|c| width(c.0, c.4)).sum::<i32>() + 12;
        let mut x = ((w - total) / 2).min(w - 258 - total);
        self.group(x, total);
        x += 4;
        for (id, icon, label, tip, full_width, allowed) in controls {
            if id == 34 {
                self.fill(x + 1, 49, 1, 18, mix(self.raised, WHITE, 14));
                x += 4;
            }
            let n = width(id, full_width);
            let (ink, bg) = match id {
                _ if !allowed => (mix(self.raised, MUTED, 53), 0),
                ASSEMBLE if !s.assembled => (self.bg, self.accent),
                RUN if s.assembled => (GREEN, mix(self.raised, GREEN, 13)),
                RUN => (GREEN, 0),
                35 => (RED, 0),
                _ => (WHITE, 0),
            };
            let c = self.tool(
                [x, 42, n, 32],
                icon,
                if n > 40 { label } else { "" },
                tip,
                if allowed { id } else { 0 },
                ink,
                bg,
            );
            c.icon_size = if id == ASSEMBLE { 19 } else { 17 };
            c.radius = 9;
            x += n;
        }
        let speed = if s.speed == 9 {
            "Unlimited".into()
        } else {
            format!("{} inst/s", SPEEDS[s.speed])
        };
        self.group(w - 247, 119);
        self.tool(
            [w - 245, 41, 115, 34],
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
                [w - 116 + i as i32 * 34, 42, 32, 32],
                icon,
                "",
                tip,
                if available { id } else { 0 },
                if !available {
                    mix(self.raised, MUTED, 53)
                } else if selected {
                    self.accent
                } else {
                    MUTED
                },
                if available && selected { self.tint } else { 0 },
            )
            .icon_size = 18;
        }
    }

    fn project(&mut self, s: &mut State, left: i32, bottom: i32) {
        self.fill(0, Y, left - 1, bottom - Y, self.bar);
        self.fill(left - 1, Y, 1, bottom - Y, self.edge);
        let Some(folder) = &s.folder else {
            self.tool(
                [5, Y, left - 10, 36],
                Icon::Folder,
                "Project folder",
                "",
                0,
                WHITE,
                0,
            )
            .center = false;
            self.tool(
                [10, Y + 44, left - 20, 32],
                Icon::Folder,
                "Open folder…",
                "Open folder  Ctrl+Shift+O",
                12,
                self.accent,
                self.tint,
            );
            return;
        };
        let mut title = file_name(folder);
        if title.is_empty() {
            title = folder.display().to_string();
        }
        self.cells.push(Cell {
            bounds: [16, Y, left - 86, 36],
            label: title,
            tip: folder.display().to_string(),
            fg: WHITE,
            size: 14,
            font: 1,
            ..Default::default()
        });
        self.tool(
            [left - 67, Y + 4, 28, 28],
            Icon::Reset,
            "",
            "Refresh folder",
            REFRESH_FILES,
            MUTED,
            0,
        )
        .icon_size = 15;
        self.tool(
            [left - 37, Y + 4, 28, 28],
            Icon::Folder,
            "",
            "Open folder  Ctrl+Shift+O",
            12,
            MUTED,
            0,
        )
        .icon_size = 16;
        self.rule(0, Y + 35, left - 1);
        if s.project.is_empty() {
            self.caption(15, Y + 48, left - 24, "No MIPS source files");
            self.btn(
                10,
                Y + 80,
                left - 20,
                31,
                "Open another folder…",
                12,
                self.accent,
                self.tint,
            );
            return;
        }
        let clear = s.filtering || !s.project_filter.is_empty();
        self.surface(
            [9, SEARCH_Y, left - 19, 30],
            self.bg,
            8,
            if s.filtering { self.accent } else { self.edge },
        );
        let search = self.tool(
            [10, SEARCH_Y + 1, left - if clear { 50 } else { 21 }, 28],
            Icon::Search,
            if s.filtering {
                ""
            } else if clear {
                &s.project_filter
            } else {
                "Filter files…"
            },
            "Filter files",
            if s.filtering { 0 } else { FILTER_FILES },
            MUTED,
            0,
        );
        search.center = false;
        search.font = 0;
        search.icon_size = 14;
        if clear {
            self.tool(
                [left - 39, SEARCH_Y + 2, 27, 26],
                Icon::Close,
                "",
                "Clear filter",
                CLEAR_FILES,
                MUTED,
                0,
            )
            .icon_size = 13;
        }
        let first = SEARCH_Y + 37;
        let count = ((bottom - first - 6) / 32).max(1) as usize;
        let active = s.docs[s.tab].path.clone();
        s.position_files(count, active.as_deref());
        let total = s.project_rows.len();
        if total == 0 {
            self.caption(16, first, left - 24, "No matching files");
        }
        for (row, &index) in s
            .project_rows
            .iter()
            .skip(s.project_top)
            .take(count)
            .enumerate()
        {
            let path = &s.project[index];
            let selected = s.active_project_index == Some(index);
            let top = first + 32 * row as i32;
            let color = if selected { self.accent } else { DIM };
            let c = self.tool(
                [8, top, left - 17, 31],
                Icon::File,
                file_name(path),
                "",
                PROJECT_FILE + index,
                if selected {
                    WHITE
                } else {
                    mix(WHITE, MUTED, 30)
                },
                if selected { self.tint } else { 0 },
            );
            c.center = false;
            c.font = u8::from(selected);
            c.icon_color = color;
            c.tip = path.display().to_string();
        }
        if total > count {
            let track = count * 32;
            let thumb = (track * count / total).max(16);
            let offset = (track - thumb) * s.project_top / (total - count);
            self.surface(
                [left - 6, first + offset as i32, 3, thumb as i32],
                mix(self.bar, MUTED, 34),
                2,
                0,
            );
        }
    }

    pub(super) fn files(&mut self, s: &mut State, left: i32, right: i32, bottom: i32) {
        if left > 0 {
            self.project(s, left, bottom);
        }
        let width = right - left;
        self.fill(left, Y, width, 36, self.bar);
        self.rule(left, Y + 35, width);
        let compact = width < 548;
        let tools = if compact { 80 } else { 194 };
        // Reserve the overflow button only when tabs actually overflow.
        let available = width - tools - 35;
        let overflow = s.docs.len() as i32 * 138 > available;
        let room = available - if overflow { 31 } else { 0 };
        let max_tabs = (room / 138).max(1) as usize;
        let start = (s.tab + 1).saturating_sub(max_tabs);
        // Give the active tab room for its close icon and heavier type.
        let title_width = ((room - 44) / max_tabs.min(s.docs.len()) as i32).min(138);
        let mut x = left;
        for (i, d) in s.docs.iter().enumerate().skip(start).take(max_tabs) {
            let active = i == s.tab;
            let tab_width = title_width + if active { 44 } else { 0 };
            let dirty = d.dirty();
            let icon = if dirty { Icon::Dot } else { Icon::File };
            let ink = if active || dirty { self.accent } else { MUTED };
            if active {
                self.fill(x, Y, tab_width, 35, mix(self.bar, WHITE, 6));
                self.fill(x, Y + 34, tab_width, 2, self.accent);
            } else {
                self.fill(x + tab_width - 1, Y + 9, 1, 18, self.edge);
            }
            let c = self.tool(
                [x, Y, tab_width - if active { 29 } else { 1 }, 34],
                icon,
                &d.name,
                "",
                SELECT_TAB + i,
                if active { WHITE } else { MUTED },
                0,
            );
            c.center = false;
            c.font = u8::from(active);
            c.tip = d
                .path
                .as_ref()
                .map(|path| path.display().to_string())
                .unwrap_or_else(|| d.name.clone());
            if dirty {
                c.tip.push_str("   •   Unsaved changes");
            }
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
        let color = if matches!(s.status.as_str(), "Assembly failed" | "Check messages") {
            RED
        } else if s.status == "Breakpoint" {
            self.accent
        } else if s.running || s.done {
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
            self.fill(196, y + 7, 1, 14, self.edge);
            self.mono(
                212,
                y,
                144,
                28,
                format!("PC  {}", word(num(&s.regs["pc"]), true)),
                self.accent,
                69,
            );
            if w >= 1120 && !s.running {
                if let Some(count) = s.regs["telemetry"]["totalInstructions"].as_u64() {
                    self.tool(
                        [359, y + 1, 173, 26],
                        Icon::Chart,
                        format!("{count} instruction{}", if count == 1 { "" } else { "s" }),
                        "Execution statistics",
                        51,
                        MUTED,
                        0,
                    )
                    .size = 12;
                }
            }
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
            let ink = self.accent;
            let palette = self.tool(
                [w - 580, y + 1, 164, 26],
                Icon::Palette,
                strv(&s.palettes[s.theme]["name"]),
                "Appearance",
                45,
                MUTED,
                0,
            );
            palette.icon_color = ink;
            palette.size = 12;
            palette.font = 0;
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
