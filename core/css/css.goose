// CSS Syntax Level 3 Tokenizer (§4), Parser (§5), and An+B parser.
// Flat contiguous token & AST pools (Quill İ6).

namespace css;

import std;

let NONE: u32 = 0xFFFFFFFF;
let EOF: i32 = -1;
let REPLACEMENT_CHAR: i32 = 0xFFFD;

struct Span { start: u32, len: u32 }

fn span_slice(buf: const u8[:], s: Span) -> const u8[:] {
    let a: i64 = s.start;
    return buf[a..a + s.len];
}

enum TokKind {
    Ident,
    Function,
    AtKeyword,
    Hash,
    String,
    BadString,
    Url,
    BadUrl,
    Delim,
    Number,
    Percentage,
    Dimension,
    Whitespace,
    Cdo,
    Cdc,
    Colon,
    Semicolon,
    Comma,
    LBracket,
    RBracket,
    LParen,
    RParen,
    LBrace,
    RBrace,
    IncludeMatch,    // ~=
    DashMatch,       // |=
    PrefixMatch,     // ^=
    SuffixMatch,     // $=
    SubstringMatch,  // *=
    Column,          // ||
    EofInString,
    EofInUrl,
    Eof,
}

struct CssToken {
    kind: TokKind,
    val: Span,       // Ident/Function/AtKeyword/Hash/String/Url/Delim/Number repr
    unit: Span,      // Dimension unit
    num: f64,        // Number/Percentage/Dimension numeric value
    flag: bool,      // Hash: is_id; Number/Percentage/Dimension: is_integer
}

// --- UTF-8 & CSS character classification -----------------------------------

fn push_cp(out: u8[>..]&, cp: i32) {
    if cp < 0x80 {
        out.push(cp as! u8);
    } else if cp < 0x800 {
        out.push((0xC0 | (cp >> 6)) as! u8);
        out.push((0x80 | (cp & 0x3F)) as! u8);
    } else if cp < 0x10000 {
        out.push((0xE0 | (cp >> 12)) as! u8);
        out.push((0x80 | ((cp >> 6) & 0x3F)) as! u8);
        out.push((0x80 | (cp & 0x3F)) as! u8);
    } else {
        out.push((0xF0 | (cp >> 18)) as! u8);
        out.push((0x80 | ((cp >> 12) & 0x3F)) as! u8);
        out.push((0x80 | ((cp >> 6) & 0x3F)) as! u8);
        out.push((0x80 | (cp & 0x3F)) as! u8);
    }
}

// Decodes one UTF-8 code point, normalizing \r\n, \r, \f to \n and \0 to U+FFFD (CSS Syntax §3.3).
fn decode_cp(input: const u8[:], pos: i64) -> i32, i64 {
    if pos >= input.len { return EOF, pos; }
    let b0 = input[pos] as i32;
    if b0 == 0x00 { return REPLACEMENT_CHAR, pos + 1; }
    if b0 == 0x0C { return 0x0A, pos + 1; }
    if b0 == 0x0D {
        if pos + 1 < input.len && input[pos + 1] == 0x0A { return 0x0A, pos + 2; }
        return 0x0A, pos + 1;
    }
    if b0 < 0x80 { return b0, pos + 1; }
    if (b0 & 0xE0) == 0xC0 && pos + 1 < input.len {
        return ((b0 & 0x1F) << 6) | ((input[pos + 1] as i32) & 0x3F), pos + 2;
    }
    if (b0 & 0xF0) == 0xE0 && pos + 2 < input.len {
        return ((b0 & 0x0F) << 12) | (((input[pos + 1] as i32) & 0x3F) << 6) | ((input[pos + 2] as i32) & 0x3F), pos + 3;
    }
    if (b0 & 0xF8) == 0xF0 && pos + 3 < input.len {
        return ((b0 & 0x07) << 18) | (((input[pos + 1] as i32) & 0x3F) << 12) | (((input[pos + 2] as i32) & 0x3F) << 6) | ((input[pos + 3] as i32) & 0x3F), pos + 4;
    }
    return REPLACEMENT_CHAR, pos + 1;
}

fn is_ws(c: i32) -> bool { c == 0x0A || c == 0x09 || c == 0x20 }
fn is_digit(c: i32) -> bool { c >= '0' && c <= '9' }
fn is_hex(c: i32) -> bool { is_digit(c) || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F') }
fn hex_val(c: i32) -> i32 {
    if c >= '0' && c <= '9' { return c - '0'; }
    if c >= 'a' && c <= 'f' { return 10 + (c - 'a'); }
    if c >= 'A' && c <= 'F' { return 10 + (c - 'A'); }
    return -1;
}
fn is_ident_start(c: i32) -> bool {
    (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c >= 0x80 || c == '_'
}
fn is_ident_char(c: i32) -> bool {
    is_ident_start(c) || is_digit(c) || c == '-'
}
fn is_non_printable(c: i32) -> bool {
    (c >= 0 && c <= 0x08) || c == 0x0B || (c >= 0x0E && c <= 0x1F) || c == 0x7F
}

fn eq_ascii_ci(a: const u8[:], lower_b: const u8[:]) -> bool {
    if a.len != lower_b.len { return false; }
    for i in a.len {
        var c = a[i];
        if c >= 'A' && c <= 'Z' { c = c + 32; }
        if c != lower_b[i] { return false; }
    }
    return true;
}

// --- CSS Syntax Level 3 Tokenizer (§4) --------------------------------------

fn tokenize(input: const u8[:], tokens: CssToken[>..]&, buf: u8[>..]&) {
    var pos: i64 = 0;

    fn peek1(p: i64) -> i32, i64 { let c, n = decode_cp(input, p); return c, n; }

    fn valid_escape(c1: i32, c2: i32) -> bool {
        c1 == '\\' && c2 != 0x0A
    }

    fn would_start_ident(p: i64) -> bool {
        let c1, p1 = peek1(p);
        if c1 == '-' {
            let c2, p2 = peek1(p1);
            if is_ident_start(c2) || c2 == '-' { return true; }
            let c3, _ = peek1(p2);
            return valid_escape(c2, c3);
        }
        if is_ident_start(c1) { return true; }
        if c1 == '\\' {
            let c2, _ = peek1(p1);
            return valid_escape(c1, c2);
        }
        return false;
    }

    fn would_start_number(p: i64) -> bool {
        let c1, p1 = peek1(p);
        if c1 == '+' || c1 == '-' {
            let c2, p2 = peek1(p1);
            if is_digit(c2) { return true; }
            if c2 == '.' {
                let c3, _ = peek1(p2);
                return is_digit(c3);
            }
            return false;
        }
        if c1 == '.' {
            let c2, _ = peek1(p1);
            return is_digit(c2);
        }
        return is_digit(c1);
    }

    fn consume_escaped() -> i32 {
        let c, p1 = peek1(pos);
        if c == EOF { return REPLACEMENT_CHAR; }
        pos = p1;
        if is_hex(c) {
            var cp: i32 = hex_val(c);
            var count: i64 = 1;
            while count < 6 {
                let nc, np = peek1(pos);
                if !is_hex(nc) { break; }
                cp = cp * 16 + hex_val(nc);
                pos = np;
                count++;
            }
            let ws, np = peek1(pos);
            if is_ws(ws) { pos = np; }
            if cp == 0 || (cp >= 0xD800 && cp <= 0xDFFF) || cp > 0x10FFFF {
                return REPLACEMENT_CHAR;
            }
            return cp;
        }
        return c;
    }

    fn consume_ident_seq() -> Span {
        let start = buf.len as! u32;
        loop {
            let c, p1 = peek1(pos);
            if is_ident_char(c) {
                pos = p1;
                push_cp(buf, c);
            } else if c == '\\' {
                let c2, _ = peek1(p1);
                if valid_escape(c, c2) {
                    pos = p1;
                    push_cp(buf, consume_escaped());
                } else {
                    break;
                }
            } else {
                break;
            }
        }
        return Span { start: start, len: (buf.len as! u32) - start };
    }

    fn consume_number_val() -> Span, f64, bool {
        let start = buf.len as! u32;
        var is_int = true;
        let c1, p1 = peek1(pos);
        if c1 == '+' || c1 == '-' {
            pos = p1;
            buf.push(c1 as! u8);
        }
        loop {
            let c, np = peek1(pos);
            if !is_digit(c) { break; }
            pos = np;
            buf.push(c as! u8);
        }
        let d1, dp1 = peek1(pos);
        let d2, _ = peek1(dp1);
        if d1 == '.' && is_digit(d2) {
            is_int = false;
            pos = dp1;
            buf.push('.');
            loop {
                let c, np = peek1(pos);
                if !is_digit(c) { break; }
                pos = np;
                buf.push(c as! u8);
            }
        }
        let e1, ep1 = peek1(pos);
        if e1 == 'e' || e1 == 'E' {
            let e2, ep2 = peek1(ep1);
            let e3, _ = peek1(ep2);
            if is_digit(e2) || ((e2 == '+' || e2 == '-') && is_digit(e3)) {
                is_int = false;
                pos = ep1;
                buf.push(e1 as! u8);
                if e2 == '+' || e2 == '-' {
                    pos = ep2;
                    buf.push(e2 as! u8);
                }
                loop {
                    let c, np = peek1(pos);
                    if !is_digit(c) { break; }
                    pos = np;
                    buf.push(c as! u8);
                }
            }
        }
        let sp = Span { start: start, len: (buf.len as! u32) - start };
        let v, _ = parse_flt(span_slice(buf, sp));
        return sp, v, is_int;
    }

    fn consume_string(quote: i32) {
        let start = buf.len as! u32;
        loop {
            let c, p1 = peek1(pos);
            if c == quote || c == EOF {
                pos = p1;
                tokens.push(CssToken { kind: TokKind.String, val: Span { start: start, len: (buf.len as! u32) - start }, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
                if c == EOF {
                    tokens.push(CssToken { kind: TokKind.EofInString, val: Span { start: 0, len: 0 }, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
                }
                return;
            }
            if c == 0x0A {
                // Do not consume newline
                tokens.push(CssToken { kind: TokKind.BadString, val: Span { start: 0, len: 0 }, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
                return;
            }
            if c == '\\' {
                pos = p1;
                let c2, p2 = peek1(pos);
                if c2 == EOF {
                    // ignore
                } else if c2 == 0x0A {
                    pos = p2;
                } else {
                    push_cp(buf, consume_escaped());
                }
                continue;
            }
            pos = p1;
            push_cp(buf, c);
        }
    }

    fn consume_bad_url_remnants() {
        loop {
            let c, p1 = peek1(pos);
            if c == ')' || c == EOF { pos = p1; return; }
            let c2, _ = peek1(p1);
            if valid_escape(c, c2) {
                pos = p1;
                consume_escaped();
            } else {
                pos = p1;
            }
        }
    }

    fn consume_url() {
        let start = buf.len as! u32;
        loop {
            let c, p1 = peek1(pos);
            if !is_ws(c) { break; }
            pos = p1;
        }
        loop {
            let c, p1 = peek1(pos);
            if c == ')' || c == EOF {
                pos = p1;
                tokens.push(CssToken { kind: TokKind.Url, val: Span { start: start, len: (buf.len as! u32) - start }, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
                if c == EOF {
                    tokens.push(CssToken { kind: TokKind.EofInUrl, val: Span { start: 0, len: 0 }, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
                }
                return;
            }
            if is_ws(c) {
                pos = p1;
                loop {
                    let w, np = peek1(pos);
                    if !is_ws(w) { break; }
                    pos = np;
                }
                let nc, np = peek1(pos);
                if nc == ')' || nc == EOF {
                    pos = np;
                    tokens.push(CssToken { kind: TokKind.Url, val: Span { start: start, len: (buf.len as! u32) - start }, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
                    if nc == EOF {
                        tokens.push(CssToken { kind: TokKind.EofInUrl, val: Span { start: 0, len: 0 }, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
                    }
                    return;
                }
                consume_bad_url_remnants();
                tokens.push(CssToken { kind: TokKind.BadUrl, val: Span { start: 0, len: 0 }, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
                return;
            }
            if c == '"' || c == '\'' || c == '(' || is_non_printable(c) {
                pos = p1;
                consume_bad_url_remnants();
                tokens.push(CssToken { kind: TokKind.BadUrl, val: Span { start: 0, len: 0 }, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
                return;
            }
            if c == '\\' {
                let c2, _ = peek1(p1);
                if valid_escape(c, c2) {
                    pos = p1;
                    push_cp(buf, consume_escaped());
                    continue;
                }
                pos = p1;
                consume_bad_url_remnants();
                tokens.push(CssToken { kind: TokKind.BadUrl, val: Span { start: 0, len: 0 }, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
                return;
            }
            pos = p1;
            push_cp(buf, c);
        }
    }

    fn consume_ident_like() {
        let sp = consume_ident_seq();
        let nc, np = peek1(pos);
        if eq_ascii_ci(span_slice(buf, sp), "url") && nc == '(' {
            pos = np;
            var scan = pos;
            loop {
                let w, nscan = peek1(scan);
                if !is_ws(w) { break; }
                scan = nscan;
            }
            let first, _ = peek1(scan);
            if first == '"' || first == '\'' {
                tokens.push(CssToken { kind: TokKind.Function, val: sp, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
                return;
            }
            consume_url();
            return;
        }
        if nc == '(' {
            pos = np;
            tokens.push(CssToken { kind: TokKind.Function, val: sp, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
            return;
        }
        tokens.push(CssToken { kind: TokKind.Ident, val: sp, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
    }

    fn consume_numeric() {
        let sp, v, is_int = consume_number_val();
        if would_start_ident(pos) {
            let u = consume_ident_seq();
            tokens.push(CssToken { kind: TokKind.Dimension, val: sp, unit: u, num: v, flag: is_int });
            return;
        }
        let nc, np = peek1(pos);
        if nc == '%' {
            pos = np;
            tokens.push(CssToken { kind: TokKind.Percentage, val: sp, unit: Span { start: 0, len: 0 }, num: v, flag: is_int });
            return;
        }
        tokens.push(CssToken { kind: TokKind.Number, val: sp, unit: Span { start: 0, len: 0 }, num: v, flag: is_int });
    }

    fn emit_simple(k: TokKind) {
        tokens.push(CssToken { kind: k, val: Span { start: 0, len: 0 }, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
    }

    fn emit_delim(c: i32) {
        let start = buf.len as! u32;
        push_cp(buf, c);
        tokens.push(CssToken { kind: TokKind.Delim, val: Span { start: start, len: (buf.len as! u32) - start }, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
    }

    loop {
        // Skip comments /* ... */
        loop {
            let c1, p1 = peek1(pos);
            let c2, p2 = peek1(p1);
            if c1 == '/' && c2 == '*' {
                pos = p2;
                loop {
                    let a, pa = peek1(pos);
                    if a == EOF { break; }
                    pos = pa;
                    if a == '*' {
                        let b, pb = peek1(pos);
                        if b == '/' { pos = pb; break; }
                    }
                }
            } else {
                break;
            }
        }

        let cur_start = pos;
        let c, p1 = peek1(pos);
        if c == EOF {
            emit_simple(TokKind.Eof);
            return;
        }
        if is_ws(c) {
            pos = p1;
            loop {
                let w, nw = peek1(pos);
                if !is_ws(w) { break; }
                pos = nw;
            }
            emit_simple(TokKind.Whitespace);
            continue;
        }
        if c == '"' || c == '\'' {
            pos = p1;
            consume_string(c);
            continue;
        }
        if c == '#' {
            pos = p1;
            let n1, np1 = peek1(pos);
            let n2, _ = peek1(np1);
            if is_ident_char(n1) || valid_escape(n1, n2) {
                let is_id = would_start_ident(pos);
                let sp = consume_ident_seq();
                tokens.push(CssToken { kind: TokKind.Hash, val: sp, unit: Span { start: 0, len: 0 }, num: 0.0, flag: is_id });
            } else {
                emit_delim('#');
            }
            continue;
        }
        if c == '(' { pos = p1; emit_simple(TokKind.LParen); continue; }
        if c == ')' { pos = p1; emit_simple(TokKind.RParen); continue; }
        if c == ',' { pos = p1; emit_simple(TokKind.Comma); continue; }
        if c == ':' { pos = p1; emit_simple(TokKind.Colon); continue; }
        if c == ';' { pos = p1; emit_simple(TokKind.Semicolon); continue; }
        if c == '[' { pos = p1; emit_simple(TokKind.LBracket); continue; }
        if c == ']' { pos = p1; emit_simple(TokKind.RBracket); continue; }
        if c == '{' { pos = p1; emit_simple(TokKind.LBrace); continue; }
        if c == '}' { pos = p1; emit_simple(TokKind.RBrace); continue; }
        if c == '+' {
            if would_start_number(cur_start) { consume_numeric(); }
            else { pos = p1; emit_delim('+'); }
            continue;
        }
        if c == '-' {
            if would_start_number(cur_start) { consume_numeric(); continue; }
            let n1, np1 = peek1(p1);
            let n2, np2 = peek1(np1);
            if n1 == '-' && n2 == '>' {
                pos = np2;
                emit_simple(TokKind.Cdc);
                continue;
            }
            if would_start_ident(cur_start) { consume_ident_like(); continue; }
            pos = p1;
            emit_delim('-');
            continue;
        }
        if c == '.' {
            if would_start_number(cur_start) { consume_numeric(); }
            else { pos = p1; emit_delim('.'); }
            continue;
        }
        if c == '<' {
            let n1, np1 = peek1(p1);
            let n2, np2 = peek1(np1);
            let n3, np3 = peek1(np2);
            if n1 == '!' && n2 == '-' && n3 == '-' {
                pos = np3;
                emit_simple(TokKind.Cdo);
            } else {
                pos = p1;
                emit_delim('<');
            }
            continue;
        }
        if c == '@' {
            pos = p1;
            if would_start_ident(pos) {
                let sp = consume_ident_seq();
                tokens.push(CssToken { kind: TokKind.AtKeyword, val: sp, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false });
            } else {
                emit_delim('@');
            }
            continue;
        }
        if c == '\\' {
            let n1, _ = peek1(p1);
            if valid_escape(c, n1) {
                consume_ident_like();
            } else {
                pos = p1;
                emit_delim('\\');
            }
            continue;
        }
        if c == '~' || c == '|' || c == '^' || c == '$' || c == '*' {
            let n1, np1 = peek1(p1);
            if n1 == '=' {
                pos = np1;
                if c == '~' { emit_simple(TokKind.IncludeMatch); }
                else if c == '|' { emit_simple(TokKind.DashMatch); }
                else if c == '^' { emit_simple(TokKind.PrefixMatch); }
                else if c == '$' { emit_simple(TokKind.SuffixMatch); }
                else { emit_simple(TokKind.SubstringMatch); }
                continue;
            }
            if c == '|' && n1 == '|' {
                pos = np1;
                emit_simple(TokKind.Column);
                continue;
            }
            pos = p1;
            emit_delim(c);
            continue;
        }
        if is_digit(c) {
            consume_numeric();
            continue;
        }
        if is_ident_start(c) {
            consume_ident_like();
            continue;
        }
        pos = p1;
        emit_delim(c);
    }
}

// --- CSS Syntax Level 3 Parser (§5) -----------------------------------------
// Flat AST in `nodes: CssNode[>..]`, referencing `tokens[]` and `buf[]`.

enum NodeKind {
    Token,         // tok_idx points to tokens[]
    SimpleBlock,   // tok_idx is opening token ({, [, (), children are component values
    Function,      // tok_idx is TokKind.Function, children are component values
    QualifiedRule, // first_child = prelude list node, second child = block node
    AtRule,        // tok_idx is AtKeyword, first_child = prelude list, optional second = block
    Declaration,   // tok_idx is name Ident, first_child = value list, flag = important
    List,          // container of children
    Error,         // invalid rule or declaration
}

struct CssNode {
    kind: NodeKind,
    tok_idx: u32,
    first_child: u32,
    next_sibling: u32,
    flag: bool, // Declaration: important
}

root struct Stylesheet {
    buf: u8[>..] = [],
    tokens: CssToken[>..] = [],
    nodes: CssNode[>..] = [],
    root: u32 = NONE,
}

fn new_node(ss: Stylesheet&, kind: NodeKind, tok_idx: u32, flag: bool) -> u32 {
    let id = ss.nodes.len as! u32;
    ss.nodes.push(CssNode { kind: kind, tok_idx: tok_idx, first_child: NONE, next_sibling: NONE, flag: flag });
    return id;
}

fn append_child(ss: Stylesheet&, parent: u32, child: u32) {
    if ss.nodes[parent].first_child == NONE {
        ss.nodes[parent].first_child = child;
    } else {
        var c = ss.nodes[parent].first_child;
        while ss.nodes[c].next_sibling != NONE { c = ss.nodes[c].next_sibling; }
        ss.nodes[c].next_sibling = child;
    }
}

fn is_tok(ss: Stylesheet&, pos: i64, k: TokKind) -> bool {
    if pos >= ss.tokens.len { return false; }
    let tk = ss.tokens[pos].kind;
    // Compare enum via match
    match k {
        Eof => { match tk { Eof => true, _ => false } },
        Whitespace => { match tk { Whitespace => true, _ => false } },
        LBrace => { match tk { LBrace => true, _ => false } },
        RBrace => { match tk { RBrace => true, _ => false } },
        LBracket => { match tk { LBracket => true, _ => false } },
        RBracket => { match tk { RBracket => true, _ => false } },
        LParen => { match tk { LParen => true, _ => false } },
        RParen => { match tk { RParen => true, _ => false } },
        Semicolon => { match tk { Semicolon => true, _ => false } },
        Colon => { match tk { Colon => true, _ => false } },
        Comma => { match tk { Comma => true, _ => false } },
        Cdo => { match tk { Cdo => true, _ => false } },
        Cdc => { match tk { Cdc => true, _ => false } },
        Ident => { match tk { Ident => true, _ => false } },
        AtKeyword => { match tk { AtKeyword => true, _ => false } },
        Function => { match tk { Function => true, _ => false } },
        Delim => { match tk { Delim => true, _ => false } },
        _ => false,
    }
}

recursive fn consume_component_value(ss: Stylesheet&, pos: i64&) -> u32 {
    let idx = pos as! u32;
    let k = ss.tokens[pos].kind;
    pos++;
    match k {
        LBrace => { return consume_simple_block(ss, pos, idx, TokKind.RBrace); },
        LBracket => { return consume_simple_block(ss, pos, idx, TokKind.RBracket); },
        LParen => { return consume_simple_block(ss, pos, idx, TokKind.RParen); },
        Function => { return consume_function(ss, pos, idx); },
        _ => { return new_node(ss, NodeKind.Token, idx, false); },
    }
}

recursive fn consume_simple_block(ss: Stylesheet&, pos: i64&, open_idx: u32, close_kind: TokKind) -> u32 {
    let blk = new_node(ss, NodeKind.SimpleBlock, open_idx, false);
    var last: u32 = NONE;
    loop {
        if is_tok(ss, pos, TokKind.Eof) { return blk; }
        if is_tok(ss, pos, close_kind) { pos++; return blk; }
        let cv = consume_component_value(ss, pos);
        if last == NONE { ss.nodes[blk].first_child = cv; } else { ss.nodes[last].next_sibling = cv; }
        last = cv;
    }
}

recursive fn consume_function(ss: Stylesheet&, pos: i64&, fn_idx: u32) -> u32 {
    let fnode = new_node(ss, NodeKind.Function, fn_idx, false);
    var last: u32 = NONE;
    loop {
        if is_tok(ss, pos, TokKind.Eof) { return fnode; }
        if is_tok(ss, pos, TokKind.RParen) { pos++; return fnode; }
        let cv = consume_component_value(ss, pos);
        if last == NONE { ss.nodes[fnode].first_child = cv; } else { ss.nodes[last].next_sibling = cv; }
        last = cv;
    }
}

fn consume_at_rule(ss: Stylesheet&, pos: i64&) -> u32 {
    let at_idx = pos as! u32;
    pos++;
    let rule = new_node(ss, NodeKind.AtRule, at_idx, false);
    let prelude = new_node(ss, NodeKind.List, NONE, false);
    append_child(ss, rule, prelude);
    var last: u32 = NONE;
    loop {
        if is_tok(ss, pos, TokKind.Semicolon) { pos++; return rule; }
        if is_tok(ss, pos, TokKind.Eof) { return rule; }
        if is_tok(ss, pos, TokKind.LBrace) {
            let blk = consume_component_value(ss, pos);
            append_child(ss, rule, blk);
            return rule;
        }
        let cv = consume_component_value(ss, pos);
        if last == NONE { ss.nodes[prelude].first_child = cv; } else { ss.nodes[last].next_sibling = cv; }
        last = cv;
    }
}

fn consume_qualified_rule(ss: Stylesheet&, pos: i64&) -> u32 {
    let rule = new_node(ss, NodeKind.QualifiedRule, NONE, false);
    let prelude = new_node(ss, NodeKind.List, NONE, false);
    append_child(ss, rule, prelude);
    var last: u32 = NONE;
    loop {
        if is_tok(ss, pos, TokKind.Eof) { return NONE; }
        if is_tok(ss, pos, TokKind.LBrace) {
            let blk = consume_component_value(ss, pos);
            append_child(ss, rule, blk);
            return rule;
        }
        let cv = consume_component_value(ss, pos);
        if last == NONE { ss.nodes[prelude].first_child = cv; } else { ss.nodes[last].next_sibling = cv; }
        last = cv;
    }
}

fn consume_declaration(ss: Stylesheet&, pos: i64&) -> u32 {
    let name_idx = pos as! u32;
    pos++;
    while is_tok(ss, pos, TokKind.Whitespace) { pos++; }
    if !is_tok(ss, pos, TokKind.Colon) { return NONE; }
    pos++;
    while is_tok(ss, pos, TokKind.Whitespace) { pos++; }

    var vals: u32[>..<] = [];
    while !is_tok(ss, pos, TokKind.Eof) {
        vals.push(consume_component_value(ss, pos));
    }

    // Check trailing !important (ignoring trailing whitespace)
    var end = vals.len;
    while end > 0 {
        let n = ss.nodes[vals[end - 1]];
        match n.kind {
            Token => {
                if is_tok(ss, n.tok_idx, TokKind.Whitespace) { end--; continue; }
            },
            _ => {},
        }
        break;
    }

    var important = false;
    if end >= 2 {
        let last_n = ss.nodes[vals[end - 1]];
        let prev_n = ss.nodes[vals[end - 2]];
        var is_imp = false;
        match last_n.kind {
            Token => {
                if is_tok(ss, last_n.tok_idx, TokKind.Ident) &&
                   eq_ascii_ci(span_slice(ss.buf, ss.tokens[last_n.tok_idx].val), "important") {
                    match prev_n.kind {
                        Token => {
                            if is_tok(ss, prev_n.tok_idx, TokKind.Delim) &&
                               span_slice(ss.buf, ss.tokens[prev_n.tok_idx].val) == "!" {
                                is_imp = true;
                            }
                        },
                        _ => {},
                    }
                }
            },
            _ => {},
        }
        if is_imp {
            important = true;
            end -= 2;
            while end > 0 {
                let n = ss.nodes[vals[end - 1]];
                match n.kind {
                    Token => {
                        if is_tok(ss, n.tok_idx, TokKind.Whitespace) { end--; continue; }
                    },
                    _ => {},
                }
                break;
            }
        }
    }

    let decl = new_node(ss, NodeKind.Declaration, name_idx, important);
    let vlist = new_node(ss, NodeKind.List, NONE, false);
    append_child(ss, decl, vlist);
    var last: u32 = NONE;
    for i in end {
        let cv = vals[i];
        if last == NONE { ss.nodes[vlist].first_child = cv; } else { ss.nodes[last].next_sibling = cv; }
        last = cv;
    }
    return decl;
}

fn parse_stylesheet(input: const u8[:], ss: Stylesheet&) {
    ss.buf.clear();
    ss.tokens.clear();
    ss.nodes.clear();
    tokenize(input, ss.tokens, ss.buf);
    let list = new_node(ss, NodeKind.List, NONE, false);
    var pos: i64 = 0;
    var last: u32 = NONE;
    loop {
        if is_tok(ss, pos, TokKind.Whitespace) || is_tok(ss, pos, TokKind.Cdo) || is_tok(ss, pos, TokKind.Cdc) {
            pos++;
            continue;
        }
        if is_tok(ss, pos, TokKind.Eof) { break; }
        let r = if is_tok(ss, pos, TokKind.AtKeyword) {
            consume_at_rule(ss, pos)
        } else {
            consume_qualified_rule(ss, pos)
        };
        if r != NONE {
            if last == NONE { ss.nodes[list].first_child = r; } else { ss.nodes[last].next_sibling = r; }
            last = r;
        } else {
            let err = new_node(ss, NodeKind.Error, NONE, false);
            if last == NONE { ss.nodes[list].first_child = err; } else { ss.nodes[last].next_sibling = err; }
            last = err;
        }
    }
    ss.root = list;
}

fn parse_rule_list(input: const u8[:], ss: Stylesheet&) {
    ss.buf.clear();
    ss.tokens.clear();
    ss.nodes.clear();
    tokenize(input, ss.tokens, ss.buf);
    let list = new_node(ss, NodeKind.List, NONE, false);
    var pos: i64 = 0;
    var last: u32 = NONE;
    loop {
        if is_tok(ss, pos, TokKind.Whitespace) { pos++; continue; }
        if is_tok(ss, pos, TokKind.Eof) { break; }
        let r = if is_tok(ss, pos, TokKind.AtKeyword) {
            consume_at_rule(ss, pos)
        } else {
            consume_qualified_rule(ss, pos)
        };
        if r != NONE {
            if last == NONE { ss.nodes[list].first_child = r; } else { ss.nodes[last].next_sibling = r; }
            last = r;
        } else {
            let err = new_node(ss, NodeKind.Error, NONE, false);
            if last == NONE { ss.nodes[list].first_child = err; } else { ss.nodes[last].next_sibling = err; }
            last = err;
        }
    }
    ss.root = list;
}

fn parse_component_value_list(input: const u8[:], ss: Stylesheet&) {
    ss.buf.clear();
    ss.tokens.clear();
    ss.nodes.clear();
    tokenize(input, ss.tokens, ss.buf);
    let list = new_node(ss, NodeKind.List, NONE, false);
    var pos: i64 = 0;
    var last: u32 = NONE;
    while !is_tok(ss, pos, TokKind.Eof) {
        let cv = consume_component_value(ss, pos);
        if last == NONE { ss.nodes[list].first_child = cv; } else { ss.nodes[last].next_sibling = cv; }
        last = cv;
    }
    ss.root = list;
}

fn parse_declaration_list_from_tokens(ss: Stylesheet&, start_pos: i64, end_pos: i64) -> u32 {
    let list = new_node(ss, NodeKind.List, NONE, false);
    var pos = start_pos;
    var last: u32 = NONE;
    while pos < end_pos && !is_tok(ss, pos, TokKind.Eof) {
        if is_tok(ss, pos, TokKind.Whitespace) || is_tok(ss, pos, TokKind.Semicolon) {
            pos++;
            continue;
        }
        if is_tok(ss, pos, TokKind.AtKeyword) {
            let r = consume_at_rule(ss, pos);
            if last == NONE { ss.nodes[list].first_child = r; } else { ss.nodes[last].next_sibling = r; }
            last = r;
            continue;
        }
        if is_tok(ss, pos, TokKind.Ident) {
            // Collect tokens up to next top-level Semicolon or end_pos
            let decl_start = pos;
            var depth: i64 = 0;
            while pos < end_pos && !is_tok(ss, pos, TokKind.Eof) {
                if depth == 0 && is_tok(ss, pos, TokKind.Semicolon) { break; }
                if is_tok(ss, pos, TokKind.LBrace) || is_tok(ss, pos, TokKind.LBracket) ||
                   is_tok(ss, pos, TokKind.LParen) || is_tok(ss, pos, TokKind.Function) {
                    depth++;
                } else if is_tok(ss, pos, TokKind.RBrace) || is_tok(ss, pos, TokKind.RBracket) ||
                          is_tok(ss, pos, TokKind.RParen) {
                    if depth > 0 { depth--; }
                }
                pos++;
            }
            let decl_end = pos;
            // Temporarily parse declaration on sub-slice by saving & replacing token at decl_end with Eof
            let saved = ss.tokens[decl_end];
            ss.tokens[decl_end] = CssToken { kind: TokKind.Eof, val: Span { start: 0, len: 0 }, unit: Span { start: 0, len: 0 }, num: 0.0, flag: false };
            var dpos = decl_start;
            let d = consume_declaration(ss, dpos);
            ss.tokens[decl_end] = saved;
            if d != NONE {
                if last == NONE { ss.nodes[list].first_child = d; } else { ss.nodes[last].next_sibling = d; }
                last = d;
            } else {
                let err = new_node(ss, NodeKind.Error, NONE, false);
                if last == NONE { ss.nodes[list].first_child = err; } else { ss.nodes[last].next_sibling = err; }
                last = err;
            }
            continue;
        }
        // Invalid declaration: skip until next top-level semicolon
        let err = new_node(ss, NodeKind.Error, NONE, false);
        if last == NONE { ss.nodes[list].first_child = err; } else { ss.nodes[last].next_sibling = err; }
        last = err;
        var depth: i64 = 0;
        while pos < end_pos && !is_tok(ss, pos, TokKind.Eof) {
            if depth == 0 && is_tok(ss, pos, TokKind.Semicolon) { pos++; break; }
            if is_tok(ss, pos, TokKind.LBrace) || is_tok(ss, pos, TokKind.LBracket) ||
               is_tok(ss, pos, TokKind.LParen) || is_tok(ss, pos, TokKind.Function) {
                depth++;
            } else if is_tok(ss, pos, TokKind.RBrace) || is_tok(ss, pos, TokKind.RBracket) ||
                      is_tok(ss, pos, TokKind.RParen) {
                if depth > 0 { depth--; }
            }
            pos++;
        }
    }
    return list;
}

fn parse_declaration_list(input: const u8[:], ss: Stylesheet&) {
    ss.buf.clear();
    ss.tokens.clear();
    ss.nodes.clear();
    tokenize(input, ss.tokens, ss.buf);
    ss.root = parse_declaration_list_from_tokens(ss, 0, ss.tokens.len - 1);
}

// --- An+B microsyntax parser (CSS Syntax Level 3 §6) ------------------------

fn parse_an_plus_b(input: const u8[:]) -> i64, i64, bool {
    var tokens: CssToken[>..] = [];
    var buf: u8[>..] = [];
    tokenize(input, tokens, buf);

    // Strip whitespace tokens into a compact slice, tracking if whitespace immediately follows leading '+'
    var t: CssToken[>..] = [];
    var ws_after_first = false;
    for i in tokens.len {
        match tokens[i].kind {
            Whitespace => {
                if t.len == 1 { ws_after_first = true; }
            },
            Eof => {},
            _ => { t.push(tokens[i]); },
        }
    }
    if t.len == 0 { return 0, 0, false; }

    // odd / even
    if t.len == 1 {
        match t[0].kind {
            Ident => {
                let s = span_slice(buf, t[0].val);
                if eq_ascii_ci(s, "odd") { return 2, 1, true; }
                if eq_ascii_ci(s, "even") { return 2, 0, true; }
                if eq_ascii_ci(s, "n") { return 1, 0, true; }
                if eq_ascii_ci(s, "-n") { return -1, 0, true; }
                // n-B or -n-B
                var a: i64 = 0;
                var off: i64 = 0;
                if s.len >= 3 && (s[0] == 'n' || s[0] == 'N') && s[1] == '-' {
                    a = 1; off = 2;
                } else if s.len >= 4 && s[0] == '-' && (s[1] == 'n' || s[1] == 'N') && s[2] == '-' {
                    a = -1; off = 3;
                } else {
                    return 0, 0, false;
                }
                let bv, ok = parse_int(s[off..]);
                if ok && bv >= 0 { return a, -bv, true; }
                return 0, 0, false;
            },
            Number => {
                if t[0].flag { return 0, t[0].num as! i64, true; }
                return 0, 0, false;
            },
            Dimension => {
                if !t[0].flag { return 0, 0, false; }
                let a = t[0].num as! i64;
                let u = span_slice(buf, t[0].unit);
                if eq_ascii_ci(u, "n") { return a, 0, true; }
                if u.len >= 3 && (u[0] == 'n' || u[0] == 'N') && u[1] == '-' {
                    let bv, ok = parse_int(u[2..]);
                    if ok && bv >= 0 { return a, -bv, true; }
                }
                return 0, 0, false;
            },
            _ => { return 0, 0, false; },
        }
    }

    // Parse optional leading '+' + Ident/Dimension, followed by optional sign + B
    var idx: i64 = 0;
    var a: i64 = 0;
    var has_sign_attached = false;
    var attached_b: i64 = 0;

    // Leading '+' before 'n' (no whitespace allowed between '+' and 'n')
    match t[idx].kind {
        Delim => {
            if span_slice(buf, t[idx].val) != "+" || ws_after_first { return 0, 0, false; }
            idx++;
            if idx >= t.len { return 0, 0, false; }
            match t[idx].kind {
                Ident => {
                    let s = span_slice(buf, t[idx].val);
                    if eq_ascii_ci(s, "n") { a = 1; idx++; }
                    else if eq_ascii_ci(s, "n-") { a = 1; idx++; has_sign_attached = true; }
                    else if s.len >= 3 && (s[0] == 'n' || s[0] == 'N') && s[1] == '-' {
                        let bv, ok = parse_int(s[2..]);
                        if !ok || bv < 0 { return 0, 0, false; }
                        if idx + 1 == t.len { return 1, -bv, true; }
                        return 0, 0, false;
                    } else { return 0, 0, false; }
                },
                _ => { return 0, 0, false; },
            }
        },
        Ident => {
            let s = span_slice(buf, t[idx].val);
            if eq_ascii_ci(s, "n") { a = 1; idx++; }
            else if eq_ascii_ci(s, "-n") { a = -1; idx++; }
            else if eq_ascii_ci(s, "n-") { a = 1; idx++; has_sign_attached = true; }
            else if eq_ascii_ci(s, "-n-") { a = -1; idx++; has_sign_attached = true; }
            else { return 0, 0, false; }
        },
        Dimension => {
            if !t[idx].flag { return 0, 0, false; }
            a = t[idx].num as! i64;
            let u = span_slice(buf, t[idx].unit);
            if eq_ascii_ci(u, "n") { idx++; }
            else if eq_ascii_ci(u, "n-") { idx++; has_sign_attached = true; }
            else { return 0, 0, false; }
        },
        _ => { return 0, 0, false; },
    }

    if idx == t.len {
        if has_sign_attached { return 0, 0, false; }
        return a, 0, true;
    }

    if has_sign_attached {
        if idx + 1 != t.len { return 0, 0, false; }
        match t[idx].kind {
            Number => {
                let rs = span_slice(buf, t[idx].val);
                if t[idx].flag && rs.len > 0 && rs[0] != '+' && rs[0] != '-' {
                    return a, -(t[idx].num as! i64), true;
                }
                return 0, 0, false;
            },
            _ => { return 0, 0, false; },
        }
    }

    // Expect either signed Number (+3 / -3) or Delim(+/-) + unsigned Number
    if idx + 1 == t.len {
        match t[idx].kind {
            Number => {
                let rs = span_slice(buf, t[idx].val);
                if t[idx].flag && rs.len > 0 && (rs[0] == '+' || rs[0] == '-') {
                    return a, t[idx].num as! i64, true;
                }
                return 0, 0, false;
            },
            _ => { return 0, 0, false; },
        }
    }
    if idx + 2 == t.len {
        var sign: i64 = 0;
        match t[idx].kind {
            Delim => {
                let ds = span_slice(buf, t[idx].val);
                if ds == "+" { sign = 1; } else if ds == "-" { sign = -1; } else { return 0, 0, false; }
            },
            _ => { return 0, 0, false; },
        }
        match t[idx + 1].kind {
            Number => {
                let rs = span_slice(buf, t[idx + 1].val);
                if t[idx + 1].flag && rs.len > 0 && rs[0] != '+' && rs[0] != '-' {
                    return a, sign * (t[idx + 1].num as! i64), true;
                }
                return 0, 0, false;
            },
            _ => { return 0, 0, false; },
        }
    }
    return 0, 0, false;
}
