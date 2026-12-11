use std::collections::BTreeSet;

pub fn number(s: &str) -> Option<i32> {
    let s = s.trim();
    if let Some(v) = s.strip_prefix("0x").or_else(|| s.strip_prefix("0X")) {
        u32::from_str_radix(v, 16).ok().map(|v| v as i32)
    } else if let Some(v) = s.strip_prefix("0b") {
        u32::from_str_radix(v, 2).ok().map(|v| v as i32)
    } else {
        s.parse()
            .ok()
            .or_else(|| s.parse::<u32>().ok().map(|v| v as i32))
    }
}
pub fn token(c: char) -> bool {
    c.is_ascii_alphanumeric() || "_.$%".contains(c)
}

pub struct Analysis {
    pub styles: Vec<u8>,
    pub labels: BTreeSet<String>,
    pub warnings: Vec<(usize, usize, usize, &'static str)>,
}
pub fn scan(text: &str, ops: &BTreeSet<String>) -> Analysis {
    let mut a = Analysis {
        styles: vec![0; text.len()],
        labels: BTreeSet::new(),
        warnings: vec![],
    };
    let mut refs = vec![];
    let mut eqv = BTreeSet::new();
    let mut external = false;
    let mut stack = 0i64;
    let mut saved_ra = false;
    let mut nested = false;
    let mut service = false;
    let mut base = 0;
    for (line, s) in text.split_inclusive('\n').enumerate() {
        let b = s.as_bytes();
        let mut i = 0;
        let mut args = Vec::new();
        while i < b.len() {
            let start = i;
            let ch = b[i];
            i += 1;
            let style = match ch {
                b'#' => {
                    i = b.len();
                    1
                }
                b'"' | b'\'' => {
                    while i < b.len() {
                        let c = b[i];
                        i += 1;
                        if c == ch {
                            break;
                        }
                        if c == b'\\' && i < b.len() {
                            i += 1;
                        }
                    }
                    2
                }
                c if token(c as char) => {
                    while i < b.len() && token(b[i] as char) {
                        i += 1
                    }
                    let word = &s[start..i];
                    if s[i..].trim_start().starts_with(':') {
                        if !a.labels.insert(word.to_string()) {
                            a.warnings
                                .push((line, base + start, i - start, "Duplicate label"));
                        }
                        3
                    } else {
                        args.push((word, base + start));
                        if ch == b'$' {
                            4
                        } else if ch == b'.' {
                            5
                        } else if ch.is_ascii_digit() {
                            6
                        } else if ops.contains(word) {
                            7
                        } else {
                            0
                        }
                    }
                }
                _ => 0,
            };
            a.styles[base + start..base + i].fill(style);
        }
        if let Some(&(op, at)) = args.first() {
            if op == ".include" {
                external = true;
            }
            if op == ".eqv" {
                if let Some((key, _)) = args.get(1) {
                    eqv.insert(*key);
                }
            }
            if op == "syscall" {
                if !service {
                    a.warnings
                        .push((line, at, op.len(), "Check the service number in $v0"));
                }
                service = false;
            }
            if op == "jal" || op == "jalr" {
                nested |= !saved_ra;
            }
            if let Some(&(dst, pos)) = args.get(1) {
                if matches!(dst, "$v0" | "$2") {
                    service = true;
                }
                if dst == "$ra" && op == "sw" {
                    saved_ra = true;
                }
                if op == "jr" && dst == "$ra" {
                    if stack != 0 {
                        a.warnings.push((
                            line,
                            pos,
                            dst.len(),
                            "Check stack balance before returning",
                        ));
                    }
                    if nested {
                        a.warnings
                            .push((line, pos, dst.len(), "Save $ra before a nested call"));
                    }
                    stack = 0;
                    saved_ra = false;
                    nested = false;
                }
                if matches!(dst, "$zero" | "$0")
                    && matches!(
                        op,
                        "add"
                            | "addi"
                            | "addu"
                            | "addiu"
                            | "sub"
                            | "lw"
                            | "li"
                            | "la"
                            | "move"
                            | "and"
                            | "or"
                    )
                {
                    a.warnings
                        .push((line, pos, dst.len(), "Writes to $zero are discarded"));
                }
                if let Some(&(offset, off)) = args.get(2) {
                    if matches!(op, "lw" | "sw") && number(offset).is_some_and(|n| n % 4 != 0) {
                        a.warnings.push((
                            line,
                            off,
                            offset.len(),
                            "Check word alignment of this offset",
                        ));
                    }
                    if op == "li" && offset.as_bytes()[0].is_ascii_alphabetic() {
                        refs.push((line, at, op, offset, true));
                    }
                    if op == "la" && number(offset).is_some() && args.len() == 3 {
                        a.warnings
                            .push((line, at, op.len(), "Use li to load an immediate"));
                    }
                    if let Some(&(rhs, rpos)) = args.get(3) {
                        if matches!(op, "addi" | "addiu") && rhs.starts_with('$') {
                            a.warnings
                                .push((line, at, op.len(), "Use register addition"));
                        }
                        if matches!(op, "add" | "addu") && number(rhs).is_some() {
                            a.warnings
                                .push((line, at, op.len(), "Use immediate addition"));
                        }
                        if matches!(op, "addi" | "addiu") && dst == "$sp" && offset == "$sp" {
                            let sign = if text[..rpos].ends_with('-') { -1 } else { 1 };
                            stack += sign * number(rhs).unwrap_or_default() as i64;
                        }
                    }
                }
                if matches!(
                    op,
                    "beq"
                        | "bne"
                        | "beqz"
                        | "bnez"
                        | "bgtz"
                        | "blez"
                        | "bltz"
                        | "bgez"
                        | "b"
                        | "j"
                        | "jal"
                        | "la"
                        | "blt"
                        | "bgt"
                        | "bge"
                        | "ble"
                ) {
                    let &(name, p) = args.last().unwrap();
                    if !name.starts_with(['$', '%']) && number(name).is_none() {
                        refs.push((line, p, name, name, false));
                    }
                }
                for &(reg, loc) in &args[1..] {
                    if !reg.starts_with('$') {
                        continue;
                    }
                    if op.ends_with(".d")
                        && reg
                            .strip_prefix("$f")
                            .and_then(|v| v.parse::<u32>().ok())
                            .is_some_and(|n| n % 2 == 1)
                    {
                        a.warnings.push((
                            line,
                            loc,
                            reg.len(),
                            "Use an even register for a double",
                        ));
                    }
                    let alias = reg[1..].parse::<u8>().is_ok_and(|v| v < 32);
                    if ops.contains("$zero")
                        && !ops.contains(reg)
                        && !alias
                        && !matches!(reg, "$s8" | "$vaddr" | "$status" | "$cause" | "$epc")
                    {
                        a.warnings.push((line, loc, reg.len(), "Unknown register"));
                    }
                }
            }
        }
        base += s.len();
    }
    for (line, pos, token, sym, load) in refs {
        if !external && !load && !a.labels.contains(sym) && !eqv.contains(sym) {
            a.warnings.push((line, pos, token.len(), "Undefined label"));
        }
        if load && a.labels.contains(sym) {
            a.warnings
                .push((line, pos, token.len(), "Use la to load an address"));
        }
    }
    a.warnings.sort_by_key(|w| w.1);
    a
}

pub fn fix(word: &str, message: &str, a: &Analysis, ops: &BTreeSet<String>) -> Option<String> {
    let next = match message {
        "Use register addition" => {
            if word == "addi" {
                "add"
            } else {
                "addu"
            }
        }
        "Use immediate addition" => {
            if word == "add" {
                "addi"
            } else {
                "addiu"
            }
        }
        "Use li to load an immediate" => "li",
        "Use la to load an address" => "la",
        "Use an even register for a double" => {
            return Some(format!(
                "$f{}",
                word.strip_prefix("$f")?
                    .parse::<u32>()
                    .ok()?
                    .saturating_sub(1)
            ))
        }
        "Unknown register" if ops.contains(&word.to_lowercase()) => {
            return Some(word.to_lowercase())
        }
        "Undefined label" => {
            return a
                .labels
                .iter()
                .filter(|v| v.len().abs_diff(word.len()) <= 1)
                .find(|v| {
                    let (x, y) = (word.as_bytes(), v.as_bytes());
                    let prefix = x.iter().zip(y).take_while(|(a, b)| a == b).count();
                    let suffix = x
                        .iter()
                        .rev()
                        .zip(y.iter().rev())
                        .take_while(|(a, b)| a == b)
                        .count();
                    prefix + suffix + 1 >= x.len().max(y.len())
                })
                .cloned()
        }
        _ => return None,
    };
    Some(next.into())
}

pub fn matches_at(text: &str, pos: usize, styles: &[u8]) -> Vec<(usize, usize)> {
    let Some(left) = text.get(..pos) else {
        return vec![];
    };
    let start = left.rsplit_once(|c| !token(c)).map_or(0, |(a, _)| {
        a.len() + left[a.len()..].chars().next().unwrap().len_utf8()
    });
    let end = pos + text[pos..].find(|c| !token(c)).unwrap_or(text.len() - pos);
    if start >= end || matches!(styles.get(start), Some(1 | 2)) {
        return vec![];
    }
    let word = &text[start..end];
    text.match_indices(word)
        .filter(|(p, _)| {
            !matches!(styles[*p], 1 | 2)
                && !text[..*p].chars().next_back().is_some_and(token)
                && !text[p + word.len()..].chars().next().is_some_and(token)
        })
        .take(2000)
        .map(|(p, _)| (p, word.len()))
        .collect()
}

pub fn format_code(src: &str, ops: &BTreeSet<String>) -> String {
    let styles = scan(src, ops).styles;
    let mut out = String::new();
    let mut base = 0;
    for s in src.split_inclusive('\n') {
        let end = styles[base..base + s.len()]
            .iter()
            .position(|v| *v == 1)
            .unwrap_or(s.len());
        let (code, comment) = s.split_at(end);
        let code = code.trim();
        let (head, tail) = code.split_once(char::is_whitespace).unwrap_or((code, ""));
        let body = if ops.contains(head) {
            format!("    {head:7}{}", tail.trim_start())
        } else {
            code.to_owned()
        };
        out.push_str(body.trim_end());
        if !comment.is_empty() {
            if !body.is_empty() {
                out.push_str(&" ".repeat(28usize.saturating_sub(body.trim_end().len()).max(2)));
            }
            out.push_str(comment.trim_end());
        }
        if s.ends_with("\r\n") {
            out.push('\r')
        }
        if s.ends_with('\n') {
            out.push('\n')
        }
        base += s.len();
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn unsigned_addresses() {
        assert_eq!(number("0xFFFF0010"), Some(-65520));
        assert_eq!(number("4294967295"), Some(-1));
        assert_eq!(number("4294967296"), None);
        assert_eq!(number("0b11"), Some(3));
    }
    #[test]
    fn unicode_and_literals() {
        let s = "msg: .asciiz \"λ # \\\"$a0\"  # hi\r\n li $zero, 7\nmsg: lw $v0,3($t0)\n";
        let a = scan(s, &BTreeSet::new());
        assert_eq!(a.styles.len(), s.len());
        assert_eq!(a.styles[s.find('$').unwrap()], 2);
        assert_eq!(a.warnings.len(), 3);
        assert_eq!(a.labels.len(), 1);
    }
    #[test]
    fn symbols_exclude_strings_and_comments() {
        let s = "main: la $a0, main # main\n.asciiz \"main\"\nmain2:";
        let a = scan(s, &BTreeSet::new());
        assert_eq!(matches_at(s, 2, &a.styles), vec![(0, 4), (14, 4)]);
    }
    #[test]
    fn quick_fixes() {
        let s = "loop: addi $a0, $t0, $t1\nj looo\nli $a1, loop";
        let ops = BTreeSet::new();
        let a = scan(s, &ops);
        let edits = a
            .warnings
            .iter()
            .filter_map(|(_, p, n, msg)| fix(&s[*p..p + n], msg, &a, &ops))
            .collect::<Vec<_>>();
        assert_eq!(edits, ["add", "loop", "la"]);
    }
    #[test]
    fn formatting_preserves_literals_and_line_endings() {
        let ops = BTreeSet::from(["li".into()]);
        let s = "a: .asciiz \"# x   y\"\r\nli $t0, 3 # hi\r\n";
        let f = format_code(s, &ops);
        assert!(f.starts_with("a: .asciiz \"# x   y\"\r\n    li"));
        assert_eq!(f, format_code(&f, &ops));
    }
}
