use super::*;
use std::ffi::CString;
#[allow(dead_code)]
mod api {
    include!(concat!(env!("OUT_DIR"), "/sci.rs"));
}
pub use api::*;
extern "C" {
    pub fn Scintilla_RegisterClasses(instance: HINSTANCE) -> i32;
}
#[repr(C)]
pub struct Notification {
    pub hdr: windows_sys::Win32::UI::Controls::NMHDR,
    pub position: isize,
    pub ch: i32,
    pub modifiers: i32,
    pub modification: i32,
}

#[derive(Copy, Clone, PartialEq)]
pub struct Editor(pub HWND);
fn bgr(v: u32) -> usize {
    (v.swap_bytes() >> 8) as usize
}
impl Editor {
    pub fn new(parent: HWND, id: usize) -> Self {
        let hwnd = unsafe {
            CreateWindowExW(
                0,
                w!("Scintilla"),
                null(),
                WS_CHILD | WS_CLIPSIBLINGS | WS_TABSTOP,
                0,
                0,
                1,
                1,
                parent,
                id as _,
                GetModuleHandleW(null()),
                null(),
            )
        };
        assert!(!hwnd.is_null());
        let s = Self(hwnd);
        for (msg, v) in [
            // DirectWriteDC keeps the GDI surface used by the caret overlay.
            // Scintilla falls back to GDI if DirectWrite isn't available.
            (SCI_SETTECHNOLOGY, 3),
            (SCI_SETFONTQUALITY, 2), // Grayscale antialiasing
            (SCI_SETCODEPAGE, 65001),
            (SCI_SETUSETABS, 0),
            (SCI_SETTABWIDTH, 4),
            (SCI_SETSCROLLWIDTH, 1),
            (SCI_SETSCROLLWIDTHTRACKING, 1),
            (SCI_AUTOCSETIGNORECASE, 1),
            (SCI_AUTOCSETORDER, 1),
            (SCI_AUTOCSETDROPRESTOFWORD, 1),
            (SCI_SETMODEVENTMASK, 3),
            (SCI_SETENDATLASTLINE, 1),
            (SCI_SETHSCROLLBAR, 0),
            (SCI_SETVSCROLLBAR, 0),
        ] {
            s.send(msg, v, 0);
        }
        s
    }
    pub fn send(self, msg: u32, w: usize, l: usize) -> usize {
        unsafe { SendMessageW(self.0, msg, w, l as _) as usize }
    }
    pub fn get(self, msg: u32) -> usize {
        self.send(msg, 0, 0)
    }
    pub fn string(self, msg: u32, w: usize, s: &str) {
        let c = CString::new(s.replace('\0', "�")).unwrap();
        self.send(msg, w, c.as_ptr() as _);
    }
    pub fn value(self) -> String {
        let mut buf = vec![0u8; self.get(SCI_GETLENGTH) + 1];
        self.send(SCI_GETTEXT, buf.len(), buf.as_mut_ptr() as _);
        buf.pop();
        String::from_utf8_lossy(&buf).into_owned()
    }
    pub fn load(self, s: &str) {
        self.send(SCI_SETREADONLY, 0, 0);
        self.send(SCI_SETEOLMODE, if s.contains("\r\n") { 0 } else { 2 }, 0);
        self.string(SCI_SETTEXT, 0, s);
        self.get(SCI_EMPTYUNDOBUFFER);
        self.get(SCI_SETSAVEPOINT);
    }
    pub fn output(self, s: &str) {
        self.send(SCI_SETREADONLY, 0, 0);
        self.send(SCI_APPENDTEXT, s.len(), s.as_ptr() as _);
        let n = self.get(SCI_GETLENGTH);
        if n > 1048576 {
            self.send(SCI_DELETERANGE, 0, n - 786432);
        }
        self.send(SCI_GOTOPOS, self.get(SCI_GETLENGTH), 0);
        self.send(SCI_SETREADONLY, 1, 0);
    }
    pub fn style(self, pt: usize, code: bool, font: &str, color: impl Fn(&str) -> u32) {
        let bg = color("canvas");
        let accent = color("accent");
        let dpi = unsafe { GetDpiForWindow(self.0) } as usize;
        let px = |n: usize| (n * dpi + 48) / 96;
        self.string(SCI_STYLESETFONT, 32, font);
        self.send(SCI_STYLESETSIZE, 32, pt);
        self.send(SCI_STYLESETBACK, 32, bgr(bg));
        self.send(SCI_STYLESETFORE, 32, bgr(color("text")));
        self.get(SCI_STYLECLEARALL);
        self.send(SCI_SETCARETFORE, bgr(color("caret")), 0);
        self.send(SCI_SETSELBACK, 1, bgr(color("selection")));
        self.send(SCI_SETMARGINLEFT, 0, px(12));
        self.send(SCI_SETMARGINRIGHT, 0, px(10));
        self.send(SCI_SETEXTRAASCENT, px(2), 0);
        self.send(SCI_SETEXTRADESCENT, px(2), 0);
        if !code {
            self.send(SCI_SETMARGINWIDTHN, 1, 0);
            self.send(SCI_SETWRAPMODE, 1, 0);
            return;
        }
        // Keep the marker rail clickable even when line numbers are hidden.
        self.send(SCI_STYLESETSIZEFRACTIONAL, 33, (pt * 84).max(800));
        self.send(SCI_STYLESETFORE, 33, bgr(color("mutedText")));
        self.send(SCI_STYLESETBACK, 33, bgr(color("gutter")));
        self.send(SCI_SETMARGINTYPEN, 1, 6);
        self.send(SCI_SETMARGINBACKN, 1, bgr(color("gutter")));
        self.send(SCI_SETMARGINMASKN, 1, 7);
        self.send(SCI_SETMARGINWIDTHN, 1, px((pt + 4).clamp(16, 22)));
        self.send(SCI_SETMARGINSENSITIVEN, 1, 1);
        self.send(SCI_SETMARGINTYPEN, 2, 6);
        self.send(
            SCI_SETMARGINBACKN,
            2,
            bgr(shell::mix(bg, color("mutedText"), 14)),
        );
        self.send(SCI_SETMARGINWIDTHN, 2, 1);
        for (id, shape, col) in [(0, 0, 0xff5463), (1, 2, accent), (2, 3, 0xfcc05e)] {
            self.send(SCI_MARKERDEFINE, id, shape);
            self.send(SCI_MARKERSETFORE, id, bgr(col));
            self.send(SCI_MARKERSETBACK, id, bgr(col));
        }
        self.send(SCI_SETCARETLINEVISIBLEALWAYS, 1, 0);
        self.send(SCI_SETCARETLINEBACK, bgr(shell::mix(bg, accent, 7)), 0);
        self.send(SCI_INDICSETSTYLE, 8, 1);
        self.send(SCI_INDICSETFORE, 8, bgr(0xffbd66));
        self.send(SCI_INDICSETSTYLE, 9, 7);
        self.send(SCI_INDICSETFORE, 9, bgr(color("searchMatch")));
        self.send(SCI_INDICSETALPHA, 9, 58);
        for (i, key) in [
            "text",
            "comment",
            "string",
            "label",
            "register",
            "directive",
            "number",
            "opcode",
        ]
        .into_iter()
        .enumerate()
        {
            self.send(SCI_STYLESETFORE, i, bgr(color(key)));
            if matches!(i, 3 | 5 | 7) {
                self.send(SCI_STYLESETWEIGHT, i, 600);
            }
        }
        // Autocomplete list text/background followed by selected text/background.
        for (element, rgb) in [
            color("text"),
            color("elevated"),
            color("text"),
            shell::mix(color("elevated"), accent, 24),
        ]
        .into_iter()
        .enumerate()
        {
            self.send(SCI_SETELEMENTCOLOUR, element, 0xff000000 | bgr(rgb));
        }
    }
    pub fn line_numbers(self, visible: bool) {
        let width = if visible {
            // Measure at least three digits, plus padding, in the actual gutter font.
            let lines = self.get(SCI_GETLINECOUNT);
            let sample = format!(" {lines:03}\0");
            self.send(SCI_TEXTWIDTH, 33, sample.as_ptr() as _)
        } else {
            0
        };
        self.send(SCI_SETMARGINWIDTHN, 0, width);
    }
    pub fn line(self) -> usize {
        self.send(SCI_LINEFROMPOSITION, self.get(SCI_GETCURRENTPOS), 0)
    }
    pub fn analyze(
        self,
        ops: &BTreeSet<String>,
        smart: bool,
        complete: bool,
        min_prefix: usize,
    ) -> Vec<(usize, String)> {
        let s = self.value();
        let a = source::scan(&s, ops);
        self.send(SCI_STARTSTYLING, 0, 0);
        self.send(SCI_SETSTYLINGEX, s.len(), a.styles.as_ptr() as _);
        self.send(SCI_MARKERDELETEALL, 2, 0);
        self.send(SCI_SETINDICATORCURRENT, 8, 0);
        self.send(SCI_INDICATORCLEARRANGE, 0, s.len());
        if complete && self.get(SCI_AUTOCACTIVE) == 0 {
            let pos = self.get(SCI_GETCURRENTPOS);
            if let Some(prefix) = s
                .get(..pos)
                .and_then(|t| t.rsplit(|c| !source::token(c)).next())
            {
                if prefix.len() >= min_prefix && !matches!(a.styles.get(pos - 1), Some(1 | 2)) {
                    let low = prefix.to_ascii_lowercase();
                    let matches = ops
                        .union(&a.labels)
                        .filter(|v| {
                            v.to_ascii_lowercase().starts_with(&low) && v.as_str() != prefix
                        })
                        .cloned()
                        .collect::<Vec<_>>();
                    if !matches.is_empty() {
                        self.string(SCI_AUTOCSHOW, prefix.len(), &matches.join(" "));
                    }
                }
            }
        }
        if !smart {
            return vec![];
        }
        a.warnings
            .into_iter()
            .map(|(line, pos, len, msg)| {
                self.send(SCI_MARKERADD, line, 2);
                self.send(SCI_INDICATORFILLRANGE, pos, len);
                (line, msg.to_owned())
            })
            .collect()
    }
    pub fn indent(self) {
        let line = self.line();
        if line > 0 {
            let n = self.send(SCI_GETLINEINDENTATION, line - 1, 0);
            self.send(SCI_SETLINEINDENTATION, line, n);
            self.send(
                SCI_GOTOPOS,
                self.send(SCI_GETLINEINDENTPOSITION, line, 0),
                0,
            );
        }
    }
    pub fn replace(self, start: usize, end: usize, s: &str) {
        self.send(SCI_SETTARGETRANGE, start, end);
        self.send(SCI_REPLACETARGET, s.len(), s.as_ptr() as _);
    }
    pub fn toggle(self, line: usize) {
        self.send(
            if self.send(SCI_MARKERGET, line, 0) & 1 == 0 {
                SCI_MARKERADD
            } else {
                SCI_MARKERDELETE
            },
            line,
            0,
        );
    }
}

impl Editor {
    pub fn print(self, host: HWND, name: &str) {
        use windows_sys::Win32::{Storage::Xps::*, UI::Controls::Dialogs::*};
        #[repr(C)]
        struct PrintRange {
            dc: HDC,
            target: HDC,
            area: RECT,
            page: RECT,
            start: isize,
            end: isize,
        }
        unsafe {
            let mut dlg = PRINTDLGW {
                lStructSize: std::mem::size_of::<PRINTDLGW>() as _,
                hwndOwner: host,
                Flags: PD_RETURNDC | PD_NOPAGENUMS | PD_NOSELECTION | PD_USEDEVMODECOPIESANDCOLLATE,
                nCopies: 1,
                ..Default::default()
            };
            if PrintDlgW(&mut dlg) == 0 {
                return;
            }
            let dc = dlg.hDC;
            let caps = |v| GetDeviceCaps(dc, v as _);
            let (w, h) = (caps(HORZRES), caps(VERTRES));
            let margin = caps(LOGPIXELSX) / 2;
            let name = wide(name);
            let mut range = PrintRange {
                dc,
                target: dc,
                area: RECT {
                    left: margin,
                    top: margin,
                    right: w - margin,
                    bottom: h - margin,
                },
                page: RECT {
                    left: 0,
                    top: 0,
                    right: w,
                    bottom: h,
                },
                start: 0,
                end: self.get(SCI_GETLENGTH) as _,
            };
            let info = DOCINFOW {
                cbSize: std::mem::size_of::<DOCINFOW>() as _,
                lpszDocName: name.as_ptr(),
                ..Default::default()
            };
            self.send(SCI_SETPRINTCOLOURMODE, 2, 0);
            let mut ok = StartDocW(dc, &info) > 0;
            if ok {
                while range.start < range.end {
                    if StartPage(dc) <= 0 {
                        ok = false;
                        break;
                    }
                    let next =
                        self.send(SCI_FORMATRANGEFULL, 1, &mut range as *mut _ as _) as isize;
                    if next <= range.start || EndPage(dc) <= 0 {
                        ok = false;
                        break;
                    }
                    range.start = next;
                }
                self.get(SCI_FORMATRANGEFULL);
                if ok {
                    ok = EndDoc(dc) > 0;
                } else {
                    AbortDoc(dc);
                }
            }
            DeleteDC(dc);
            GlobalFree(dlg.hDevMode);
            GlobalFree(dlg.hDevNames);
            if !ok {
                alert(
                    host,
                    "The print job was cancelled or could not be completed.",
                    MB_ICONWARNING,
                );
            }
        }
    }
}
