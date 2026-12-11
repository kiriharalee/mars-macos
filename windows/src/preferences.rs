use super::*;
pub(super) const COLORS: [&str; 20] = [
    "canvas",
    "accent",
    "surface",
    "elevated",
    "gutter",
    "caret",
    "text",
    "comment",
    "directive",
    "opcode",
    "register",
    "label",
    "string",
    "number",
    "selection",
    "searchMatch",
    "mutedText",
    "pcHighlight",
    "regChange",
    "dataChange",
];
pub(super) const FLAGS: [(&str, &str); 10] = [
    ("numbers", "Line numbers"),
    ("current", "Highlight current line"),
    ("indent", "Auto-indent"),
    ("complete", "Show completions"),
    ("symbols", "Highlight matching symbols"),
    ("tips", "Beginner tips"),
    ("glow", "Caret glow"),
    ("trail", "Cursor trail"),
    ("adaptive", "Syntax-colored caret"),
    ("flash", "Keystroke effects"),
];
pub(super) fn palettes() -> Vec<Value> {
    serde_json::from_str(include_str!("../themes.json")).unwrap()
}
// 4.5.3 saved even untouched built-ins. Compare the whole record because
// editing an existing palette in Theme Studio does not change its ID.
fn original_obsidian() -> Value {
    json!({
        "id": "martian_obsidian",
        "name": "Martian Obsidian",
        "tagline": "Signature dark volcanic slate with luminous ember accents",
        "accentHex": 0xFF5A36,
        "canvasHex": 0x110E13,
        "gutterHex": 0x0C0A0E,
        "surfaceHex": 0x161219,
        "elevatedHex": 0x1E1822,
        "caretHex": 0xFF6B47,
        "textHex": 0xF2ECEE,
        "commentHex": 0x78A088,
        "directiveHex": 0xD685FF,
        "opcodeHex": 0xFF7B54,
        "registerHex": 0xFFC56C,
        "labelHex": 0x5CE1E6,
        "stringHex": 0xFF8CA5,
        "numberHex": 0x99B6FF,
        "pcHighlightHex": 0xFF5A36,
        "regChangeHex": 0x3BD671,
        "dataChangeHex": 0x4EA1FF,
        "selectionHex": 0x4D2926,
        "searchMatchHex": 0xF5C242,
        "mutedTextHex": 0xA89EA4,
        "isCustom": false,
    })
}
fn valid(t: &Value) -> bool {
    t["name"].is_string()
        && COLORS
            .iter()
            .all(|c| t[format!("{c}Hex")].as_u64().is_some_and(|n| n <= 0xffffff))
}
impl State {
    pub(super) fn color(&self, key: &str) -> u32 {
        num(&self.palettes[self.theme][format!("{key}Hex")]) as u32
    }
    pub(super) fn flag(&self, k: &str) -> bool {
        self.options[k]
            .as_bool()
            .unwrap_or(!matches!(k, "adaptive" | "trail" | "flash" | "glow"))
    }
    pub(super) fn tabsize(&self) -> usize {
        [2, 4, 8]
            .get(num(&self.options["tab"]) as usize)
            .copied()
            .filter(|_| self.options["tab"].is_number())
            .unwrap_or(4)
    }
    pub(super) fn init_settings(&mut self, cfg: &Value) {
        self.palettes = palettes();
        for (i, t) in list(&cfg["themes"]).iter().enumerate().take(100) {
            if i == 0 && *t == original_obsidian() {
                continue;
            }
            if valid(t) {
                if i < 7 {
                    self.palettes[i] = t.clone()
                } else {
                    self.palettes.push(t.clone())
                }
            }
        }
        self.theme = (num(&cfg["theme"]) as usize).min(self.palettes.len() - 1);
        self.options = if cfg["options"].is_object() {
            cfg["options"].clone()
        } else {
            json!({})
        };
        self.recent = serde_json::from_value(cfg["recent"].clone()).unwrap_or_default();
        self.console = cfg["console"] != false;
        self.regs_visible = cfg["inspector"] != false;
        self.speed = cfg["speed"].as_u64().unwrap_or(9).min(9) as _;
        self.cache = num(&cfg["cache"]).clamp(0, 2) as _;
        self.bitmap = cfg["bitmap"].as_i64().unwrap_or(0x10008000) as i32;
        self.grid = match num(&cfg["grid"]) {
            8 => 8,
            32 => 32,
            64 => 64,
            _ => 16,
        };
        self.mem_mode = num(&cfg["memoryDisplay"]).clamp(0, 2) as usize;
        self.first = cfg["onboarded"] != true;
    }
}
impl Workspace {
    pub(super) fn prefs(&self) {
        let s = &self.s;
        let p = prefs();
        if fs::create_dir_all(p.parent().unwrap()).is_err() {
            return;
        }
        let files = s
            .docs
            .iter()
            .filter_map(|d| d.path.as_ref())
            .collect::<Vec<_>>();
        let cfg = json!({"theme":s.theme,"zoom":s.zoom,"smart":s.smart,"auto":s.autosave,"font":s.font,"options":s.options,"themes":s.palettes,"speed":s.speed,"cache":s.cache,"bitmap":s.bitmap,"grid":s.grid,"memoryDisplay":s.mem_mode,"inspector":s.regs_visible,"console":s.console,"files":files,"active":s.docs.get(s.tab).and_then(|d|d.path.as_ref()),"folder":s.folder,"sidebar":s.sidebar,"recent":s.recent,"onboarded":!s.first});
        let tmp = p.with_extension(format!("{}.tmp", std::process::id()));
        if fs::write(&tmp, cfg.to_string()).is_ok() {
            let _ = fs::rename(tmp, p);
        }
    }
    pub(super) fn record(&mut self, p: &Path) {
        self.s.recent.retain(|r| r != p);
        self.s.recent.insert(0, p.to_owned());
        self.s.recent.truncate(12);
    }
    pub(super) fn restore(&mut self, cfg: &Value) {
        let folder = Path::new(strv(&cfg["folder"]));
        if folder.is_dir() {
            self.folder(folder);
            self.s.sidebar = cfg["sidebar"] != false;
        }
        for file in list(&cfg["files"]) {
            let path = Path::new(strv(file));
            if let Ok(text) = fs::read_to_string(path) {
                if !text.contains('\0') {
                    self.new_doc(Some(path.into()), file_name(path), &text);
                }
            }
        }
        if let Some(i) = self
            .s
            .docs
            .iter()
            .position(|d| d.path.as_deref() == Some(Path::new(strv(&cfg["active"]))))
        {
            self.switch(i);
        }
    }
    pub(super) fn reload(&mut self, explicit: bool) {
        if self.s.running || self.s.busy {
            return;
        }
        let d = &self.s.docs[self.s.tab];
        let Some(p) = &d.path else { return };
        let Ok(src) = fs::read_to_string(p) else {
            return;
        };
        let body = src.trim_start_matches('\u{feff}');
        if !explicit && (d.saved == body || body == d.edit.value()) {
            return;
        }
        if !explicit && d.noticed == body {
            return;
        }
        let message = if explicit {
            "Revert to the version on disk? Unsaved edits will be lost."
        } else {
            "The file changed on disk. Reload it and discard local edits?"
        };
        let d = &mut self.s.docs[self.s.tab];
        if alert(
            self.host,
            message,
            MB_YESNO | MB_DEFBUTTON2 | MB_ICONQUESTION,
        ) == IDYES
        {
            d.bom = src.starts_with('\u{feff}');
            d.saved = body.into();
            d.edit.load(body);
            self.invalidate();
            self.analyze(false);
        } else {
            d.noticed = body.into();
        }
    }
    pub(super) fn preferences(&mut self, id: usize) {
        let i = self.s.theme;
        match id {
            230..=239 => {
                let key = FLAGS[id - 230].0;
                self.s.options[key] = json!(!self.s.flag(key));
            }
            240..=242 => self.s.options["tab"] = json!(id - 240),
            243..=245 => self.s.options["prefix"] = json!(id - 242),
            246 => unsafe {
                let mut lf = LOGFONTW::default();
                let mut picker = CHOOSEFONTW {
                    lStructSize: std::mem::size_of::<CHOOSEFONTW>() as _,
                    hwndOwner: self.host,
                    lpLogFont: &mut lf,
                    Flags: CF_SCREENFONTS | CF_FIXEDPITCHONLY | CF_LIMITSIZE,
                    nSizeMin: 9,
                    nSizeMax: 22,
                    ..Default::default()
                };
                if ChooseFontW(&mut picker) != 0 {
                    let n = lf.lfFaceName.iter().position(|&n| n == 0).unwrap_or(32);
                    self.s.options["typeface"] =
                        json!(String::from_utf16_lossy(&lf.lfFaceName[..n]));
                    self.s.zoom = (picker.iPointSize / 10 - 12).clamp(-3, 10);
                }
            },
            247 => {
                self.s.recent.clear();
            }
            248 => self.reload(true),
            249 => self.set(
                "popupSyscallInput",
                json!(self.s.settings["popupSyscallInput"] != true),
            ),
            250..=254 => self.s.options["cursor"] = json!(id - 250),
            255..=257 => self.s.options["blink"] = json!(id - 255),
            260..=262 => {
                self.s.options["preset"] = json!(id - 260);
                for k in ["glow", "trail", "flash"] {
                    self.s.options[k] = json!(id != 260);
                }
                self.s.options["adaptive"] = json!(id == 262);
                self.s.options["blink"] = json!(if id == 260 { 0 } else { 2 });
            }
            265..=268 => self.s.options["effect"] = json!(id - 265),
            270..=273 => self.s.options["trailKind"] = json!(id - 270),
            275..=278 => self.s.options["intensity"] = json!(id - 275),
            280 => {
                self.ask(280, "New theme name", "My theme");
                return;
            }
            281 => {
                let name = strv(&self.s.palettes[i]["name"]).to_owned();
                self.ask(281, "Rename theme", &name);
                return;
            }
            282 => {
                if i < 7 {
                    self.s.palettes[i] = palettes().remove(i);
                } else if alert(
                    self.host,
                    "Delete this custom theme?",
                    MB_YESNO | MB_DEFBUTTON2,
                ) == IDYES
                {
                    self.s.palettes.remove(i);
                    self.s.theme = 0;
                }
            }
            283 => {
                if let Some(p) = self.pick(true, "MARS-theme.json", true) {
                    if let Err(e) = fs::write(
                        p,
                        serde_json::to_string_pretty(&self.s.palettes[i]).unwrap(),
                    ) {
                        alert(self.host, &e.to_string(), MB_ICONERROR);
                    }
                }
            }
            284 => {
                if let Some(p) = self.pick(false, "", true) {
                    let v = fs::read(&p)
                        .ok()
                        .and_then(|v| serde_json::from_slice(&v).ok())
                        .filter(valid);
                    if let Some(mut v) = v {
                        v["isCustom"] = json!(true);
                        self.s.theme = self.s.palettes.len();
                        self.s.palettes.push(v);
                    } else {
                        alert(
                            self.host,
                            "Choose a MARS theme JSON file with 24-bit colors.",
                            MB_ICONWARNING,
                        );
                    }
                }
            }
            285 => {
                let tagline = strv(&self.s.palettes[i]["tagline"]).to_owned();
                self.ask(285, "Theme description", &tagline);
                return;
            }
            330..=349 => unsafe {
                let key = COLORS[id - 330];
                let mut custom = [0; 16];
                let mut pick = CHOOSECOLORW {
                    lStructSize: std::mem::size_of::<CHOOSECOLORW>() as _,
                    hwndOwner: self.host,
                    rgbResult: self.s.color(key).swap_bytes() >> 8,
                    lpCustColors: custom.as_mut_ptr(),
                    Flags: CC_FULLOPEN | CC_RGBINIT,
                    ..Default::default()
                };
                if ChooseColorW(&mut pick) != 0 {
                    self.s.palettes[i][format!("{key}Hex")] =
                        json!(pick.rgbResult.swap_bytes() >> 8);
                }
            },
            350..=399 => {
                if let Some(p) = self.s.recent.get(id - 350) {
                    self.open(p.clone());
                }
            }
            900..=999 if id != EXIT && id - 900 < self.s.palettes.len() => self.s.theme = id - 900,
            _ => {}
        }
        self.prefs();
        self.apply_style();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn refreshes_only_the_untouched_builtin() {
        let mut saved = palettes();
        saved[0] = original_obsidian();
        let mut imported = original_obsidian();
        imported["isCustom"] = json!(true);
        saved.push(imported.clone());
        let mut s = State::default();
        s.init_settings(&json!({"themes": saved, "theme": 7}));
        assert_eq!(s.palettes[0], palettes()[0]);
        assert_ne!(s.palettes[0], original_obsidian());
        assert_eq!(s.theme, 7);
        assert_eq!(s.palettes[7], imported);
    }

    #[test]
    fn preserves_edits_to_the_original_palette() {
        for (key, value) in [("name", json!("Custom")), ("caretHex", json!(0x123456))] {
            let mut saved = original_obsidian();
            saved[key] = value;
            let mut s = State::default();
            s.init_settings(&json!({"themes": [saved]}));
            assert_eq!(s.palettes[0], saved);
        }
    }
}
