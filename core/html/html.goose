// WHATWG HTML5 Tokenizer (13.2.5)
// Contiguous output: all strings live in `text`, attributes in `attrs`, tokens in `tokens`.

namespace html;

import std;
import .entities;

let SPAN_NULL: u32 = 0xFFFFFFFF;
let EOF: i32 = -1;
let REPLACEMENT_CHAR: i32 = 0xFFFD;

struct Span {
    start: u32,
    len: u32,
}

fn span_null() -> Span { Span { start: 0, len: SPAN_NULL } }
fn is_null(s: Span) -> bool { s.len == SPAN_NULL }

fn span_slice(text: const u8[:], s: Span) -> const u8[:] {
    let a: i64 = s.start;
    let b: i64 = a + s.len;
    return text[a..b];
}

struct Attr {
    name: Span,
    value: Span,
}

enum TokenKind {
    Doctype,
    StartTag,
    EndTag,
    Comment,
    ProcessingInstruction,
    Character,
    Eof,
}

struct Token {
    kind: TokenKind,
    name: Span,
    public_id: Span,
    system_id: Span,
    attr_start: u32,
    attr_len: u32,
    flag: bool, // StartTag: self_closing; Doctype: force_quirks
}

enum State {
    Data,
    RCDATA,
    RAWTEXT,
    ScriptData,
    PLAINTEXT,
    TagOpen,
    EndTagOpen,
    TagName,
    RCDATALessThanSign,
    RCDATAEndTagOpen,
    RCDATAEndTagName,
    RAWTEXTLessThanSign,
    RAWTEXTEndTagOpen,
    RAWTEXTEndTagName,
    ScriptDataLessThanSign,
    ScriptDataEndTagOpen,
    ScriptDataEndTagName,
    ScriptDataEscapeStart,
    ScriptDataEscapeStartDash,
    ScriptDataEscaped,
    ScriptDataEscapedDash,
    ScriptDataEscapedDashDash,
    ScriptDataEscapedLessThanSign,
    ScriptDataEscapedEndTagOpen,
    ScriptDataEscapedEndTagName,
    ScriptDataDoubleEscapeStart,
    ScriptDataDoubleEscaped,
    ScriptDataDoubleEscapedDash,
    ScriptDataDoubleEscapedDashDash,
    ScriptDataDoubleEscapedLessThanSign,
    ScriptDataDoubleEscapeEnd,
    BeforeAttributeName,
    AttributeName,
    AfterAttributeName,
    BeforeAttributeValue,
    AttributeValueDoubleQuoted,
    AttributeValueSingleQuoted,
    AttributeValueUnquoted,
    AfterAttributeValueQuoted,
    SelfClosingStartTag,
    BogusComment,
    ProcessingInstructionTargetStart,
    ProcessingInstructionTarget,
    BeforeProcessingInstructionData,
    ProcessingInstructionData,
    ProcessingInstructionEnd,
    MarkupDeclarationOpen,
    CommentStart,
    CommentStartDash,
    Comment,
    CommentLessThanSign,
    CommentLessThanSignBang,
    CommentLessThanSignBangDash,
    CommentLessThanSignBangDashDash,
    CommentEndDash,
    CommentEnd,
    CommentEndBang,
    DOCTYPE,
    BeforeDOCTYPEName,
    DOCTYPEName,
    AfterDOCTYPEName,
    AfterDOCTYPEPublicKeyword,
    BeforeDOCTYPEPublicIdentifier,
    DOCTYPEPublicIdentifierDoubleQuoted,
    DOCTYPEPublicIdentifierSingleQuoted,
    AfterDOCTYPEPublicIdentifier,
    BetweenDOCTYPEPublicAndSystemIdentifiers,
    AfterDOCTYPESystemKeyword,
    BeforeDOCTYPESystemIdentifier,
    DOCTYPESystemIdentifierDoubleQuoted,
    DOCTYPESystemIdentifierSingleQuoted,
    AfterDOCTYPESystemIdentifier,
    BogusDOCTYPE,
    CDATASection,
    CDATASectionBracket,
    CDATASectionEnd,
}

// --- UTF-8 / WTF-8 helpers --------------------------------------------------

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

// Decodes one UTF-8/WTF-8 code point at `pos`, normalizing \r\n and \r to \n.
// Returns (code_point, next_pos).
fn decode_cp(input: const u8[:], pos: i64) -> i32, i64 {
    if pos >= input.len { return EOF, pos; }
    let b0 = input[pos] as i32;
    if b0 == 0x0D {
        if pos + 1 < input.len && input[pos + 1] == 0x0A {
            return 0x0A, pos + 2;
        }
        return 0x0A, pos + 1;
    }
    if b0 < 0x80 { return b0, pos + 1; }
    if (b0 & 0xE0) == 0xC0 && pos + 1 < input.len {
        let b1 = input[pos + 1] as i32;
        return ((b0 & 0x1F) << 6) | (b1 & 0x3F), pos + 2;
    }
    if (b0 & 0xF0) == 0xE0 && pos + 2 < input.len {
        let b1 = input[pos + 1] as i32;
        let b2 = input[pos + 2] as i32;
        return ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F), pos + 3;
    }
    if (b0 & 0xF8) == 0xF0 && pos + 3 < input.len {
        let b1 = input[pos + 1] as i32;
        let b2 = input[pos + 2] as i32;
        let b3 = input[pos + 3] as i32;
        return ((b0 & 0x07) << 18) | ((b1 & 0x3F) << 12) | ((b2 & 0x3F) << 6) | (b3 & 0x3F), pos + 4;
    }
    return REPLACEMENT_CHAR, pos + 1;
}

fn is_ascii_alpha(c: i32) -> bool {
    (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
}

fn is_ascii_digit(c: i32) -> bool {
    c >= '0' && c <= '9'
}

fn is_ascii_alnum(c: i32) -> bool {
    is_ascii_alpha(c) || is_ascii_digit(c)
}

fn hex_val(c: i32) -> i32 {
    if c >= '0' && c <= '9' { return c - '0'; }
    if c >= 'a' && c <= 'f' { return 10 + (c - 'a'); }
    if c >= 'A' && c <= 'F' { return 10 + (c - 'A'); }
    return -1;
}

// WHATWG 13.2.5.80 Numeric character reference end state table (0x80..0x9F).
let WIN1252_MAP: u32[32] = [
    0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
    0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F,
    0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178,
];

fn remap_numeric_char_ref(cp: i32) -> i32 {
    if cp == 0 || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF) {
        return REPLACEMENT_CHAR;
    }
    if cp >= 0x80 && cp <= 0x9F {
        return WIN1252_MAP[cp - 0x80] as! i32;
    }
    return cp;
}

fn is_ascii_upper(c: i32) -> bool {
    c >= 'A' && c <= 'Z'
}

fn is_ascii_ws(c: i32) -> bool {
    c == 0x09 || c == 0x0A || c == 0x0C || c == 0x20
}

fn to_ascii_lower(c: i32) -> i32 {
    if c >= 'A' && c <= 'Z' { return c + 32; }
    return c;
}

fn match_ascii_exact(input: const u8[:], pos: i64, pat: const u8[:]) -> bool {
    if pos + pat.len > input.len { return false; }
    for i in pat.len {
        if input[pos + i] != pat[i] { return false; }
    }
    return true;
}

fn match_ascii_ci(input: const u8[:], pos: i64, pat_upper: const u8[:]) -> bool {
    if pos + pat_upper.len > input.len { return false; }
    for i in pat_upper.len {
        var b = input[pos + i];
        if b >= 'a' && b <= 'z' { b = b - 32; }
        if b != pat_upper[i] { return false; }
    }
    return true;
}

fn push_span(text: u8[>..]&, data: const u8[:]) -> Span {
    let start = text.len as! u32;
    text.append(data);
    return Span { start: start, len: data.len as! u32 };
}

// --- Tokenizer --------------------------------------------------------------

fn tokenize(
    input: const u8[:],
    initial_state: State,
    initial_last_start_tag: const u8[:],
    allow_cdata: bool,
    tokens: Token[>..]&,
    attrs: Attr[>..]&,
    text: u8[>..]&
) {
    var state = initial_state;
    var pos: i64 = 0;

    var last_start_tag: u8[>..] = [];
    last_start_tag.append(initial_last_start_tag);

    var temp_buf: u8[>..] = [];

    // Current tag state
    var cur_tag_is_end = false;
    var cur_tag_self_closing = false;
    var cur_tag_name: u8[>..] = [];
    var cur_attr_start: u32 = 0;
    var has_cur_attr = false;
    var cur_attr_name: u8[>..] = [];
    var cur_attr_val: u8[>..] = [];

    // Current comment / doctype state
    var cur_data: u8[>..] = [];
    var cur_dt_name_set = false;
    var cur_dt_name: u8[>..] = [];
    var cur_dt_pub_set = false;
    var cur_dt_pub: u8[>..] = [];
    var cur_dt_sys_set = false;
    var cur_dt_sys: u8[>..] = [];
    var cur_dt_quirks = false;

    fn emit_char(cp: i32) {
        if tokens.len > 0 {
            let last .= tokens[tokens.len - 1];
            match last.kind {
                Character => {
                    if last.name.start + last.name.len == (text.len as! u32) {
                        push_cp(text, cp);
                        last.name.len = (text.len as! u32) - last.name.start;
                        return;
                    }
                },
                _ => {},
            }
        }
        let start = text.len as! u32;
        push_cp(text, cp);
        tokens.push(Token {
            kind: TokenKind.Character,
            name: Span { start: start, len: (text.len as! u32) - start },
            public_id: span_null(),
            system_id: span_null(),
            attr_start: 0,
            attr_len: 0,
            flag: false,
        });
    }

    fn emit_chars(s: const u8[:]) {
        if s.len == 0 { return; }
        if tokens.len > 0 {
            let last .= tokens[tokens.len - 1];
            match last.kind {
                Character => {
                    if last.name.start + last.name.len == (text.len as! u32) {
                        text.append(s);
                        last.name.len = (text.len as! u32) - last.name.start;
                        return;
                    }
                },
                _ => {},
            }
        }
        let start = text.len as! u32;
        text.append(s);
        tokens.push(Token {
            kind: TokenKind.Character,
            name: Span { start: start, len: s.len as! u32 },
            public_id: span_null(),
            system_id: span_null(),
            attr_start: 0,
            attr_len: 0,
            flag: false,
        });
    }

    fn emit_eof() {
        tokens.push(Token {
            kind: TokenKind.Eof,
            name: span_null(),
            public_id: span_null(),
            system_id: span_null(),
            attr_start: 0,
            attr_len: 0,
            flag: false,
        });
    }

    fn start_tag(is_end: bool) {
        cur_tag_is_end = is_end;
        cur_tag_self_closing = false;
        cur_tag_name.clear();
        cur_attr_start = attrs.len as! u32;
        has_cur_attr = false;
        cur_attr_name.clear();
        cur_attr_val.clear();
    }

    fn commit_attr() {
        if !has_cur_attr { return; }
        has_cur_attr = false;
        if cur_tag_is_end {
            cur_attr_name.clear();
            cur_attr_val.clear();
            return;
        }
        // Keep first occurrence of duplicate attribute names (WHATWG 13.2.5.33)
        let start = cur_attr_start as i64;
        for i in start..attrs.len {
            if span_slice(text, attrs[i].name) == cur_attr_name {
                cur_attr_name.clear();
                cur_attr_val.clear();
                return;
            }
        }
        let ns = push_span(text, cur_attr_name);
        let vs = push_span(text, cur_attr_val);
        attrs.push(Attr { name: ns, value: vs });
        cur_attr_name.clear();
        cur_attr_val.clear();
    }

    fn start_attr() {
        commit_attr();
        has_cur_attr = true;
        cur_attr_name.clear();
        cur_attr_val.clear();
    }

    fn emit_current_tag() {
        commit_attr();
        let name_span = push_span(text, cur_tag_name);
        if cur_tag_is_end {
            tokens.push(Token {
                kind: TokenKind.EndTag,
                name: name_span,
                public_id: span_null(),
                system_id: span_null(),
                attr_start: 0,
                attr_len: 0,
                flag: false,
            });
        } else {
            last_start_tag.clear();
            last_start_tag.append(cur_tag_name);
            let attr_len = (attrs.len as! u32) - cur_attr_start;
            tokens.push(Token {
                kind: TokenKind.StartTag,
                name: name_span,
                public_id: span_null(),
                system_id: span_null(),
                attr_start: cur_attr_start,
                attr_len: attr_len,
                flag: cur_tag_self_closing,
            });
        }
    }

    fn is_appropriate_end_tag() -> bool {
        last_start_tag.len > 0 && cur_tag_name == last_start_tag
    }

    fn start_comment() {
        cur_data.clear();
    }

    fn emit_current_comment() {
        let s = push_span(text, cur_data);
        tokens.push(Token {
            kind: TokenKind.Comment,
            name: s,
            public_id: span_null(),
            system_id: span_null(),
            attr_start: 0,
            attr_len: 0,
            flag: false,
        });
    }

    fn start_pi() {
        cur_tag_name.clear();
        cur_data.clear();
    }

    fn emit_current_pi() {
        let ts = push_span(text, cur_tag_name);
        let ds = push_span(text, cur_data);
        tokens.push(Token {
            kind: TokenKind.ProcessingInstruction,
            name: ts,
            public_id: ds,
            system_id: span_null(),
            attr_start: 0,
            attr_len: 0,
            flag: false,
        });
    }

    fn start_doctype(quirks: bool) {
        cur_dt_name_set = false;
        cur_dt_name.clear();
        cur_dt_pub_set = false;
        cur_dt_pub.clear();
        cur_dt_sys_set = false;
        cur_dt_sys.clear();
        cur_dt_quirks = quirks;
    }

    fn emit_current_doctype() {
        let ns = if cur_dt_name_set { push_span(text, cur_dt_name) } else { span_null() };
        let ps = if cur_dt_pub_set { push_span(text, cur_dt_pub) } else { span_null() };
        let ss = if cur_dt_sys_set { push_span(text, cur_dt_sys) } else { span_null() };
        tokens.push(Token {
            kind: TokenKind.Doctype,
            name: ns,
            public_id: ps,
            system_id: ss,
            attr_start: 0,
            attr_len: 0,
            flag: cur_dt_quirks,
        });
    }

    fn flush_ref_cp(in_attr: bool, cp: i32) {
        if in_attr { push_cp(cur_attr_val, cp); } else { emit_char(cp); }
    }

    fn flush_ref_bytes(in_attr: bool, s: const u8[:]) {
        if in_attr { cur_attr_val.append(s); } else { emit_chars(s); }
    }

    // WHATWG 13.2.5.72 - 13.2.5.80 Character reference states.
    // Called immediately after '&' has been consumed.
    fn consume_char_ref(in_attr: bool) {
        if pos >= input.len {
            flush_ref_cp(in_attr, '&');
            return;
        }
        let first = input[pos] as i32;
        if first == '#' {
            temp_buf.clear();
            temp_buf.push('&');
            temp_buf.push('#');
            pos++;
            var is_hex = false;
            if pos < input.len && (input[pos] == 'x' || input[pos] == 'X') {
                is_hex = true;
                temp_buf.push(input[pos]);
                pos++;
            }
            var code: i32 = 0;
            var has_digits = false;
            if is_hex {
                while pos < input.len {
                    let hv = hex_val(input[pos]);
                    if hv < 0 { break; }
                    has_digits = true;
                    if code < 0x110000 { code = code * 16 + hv; }
                    pos++;
                }
            } else {
                while pos < input.len {
                    let b = input[pos] as i32;
                    if b < '0' || b > '9' { break; }
                    has_digits = true;
                    if code < 0x110000 { code = code * 10 + (b - '0'); }
                    pos++;
                }
            }
            if !has_digits {
                flush_ref_bytes(in_attr, temp_buf);
                return;
            }
            if pos < input.len && input[pos] == ';' {
                pos++;
            }
            flush_ref_cp(in_attr, remap_numeric_char_ref(code));
            return;
        }

        if is_ascii_alnum(first) {
            let mlen, cp1, cp2 = entities::lookup(input, pos);
            if mlen > 0 {
                let ended_semi = input[pos + mlen - 1] == ';';
                if in_attr && !ended_semi && pos + mlen < input.len {
                    let next_b = input[pos + mlen] as i32;
                    if next_b == '=' || is_ascii_alnum(next_b) {
                        flush_ref_cp(in_attr, '&');
                        flush_ref_bytes(in_attr, input[pos..pos + mlen]);
                        pos += mlen;
                        return;
                    }
                }
                pos += mlen;
                flush_ref_cp(in_attr, cp1);
                if cp2 != 0 { flush_ref_cp(in_attr, cp2); }
                return;
            }
        }

        flush_ref_cp(in_attr, '&');
    }

    loop {
        match state {
            Data => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '&' {
                    consume_char_ref(false);
                } else if c == '<' {
                    state = State.TagOpen;
                } else if c == 0 {
                    emit_char(0);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    emit_char(c);
                }
            },

            RCDATA => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '&' {
                    consume_char_ref(false);
                } else if c == '<' {
                    state = State.RCDATALessThanSign;
                } else if c == 0 {
                    emit_char(REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    emit_char(c);
                }
            },

            RAWTEXT => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '<' {
                    state = State.RAWTEXTLessThanSign;
                } else if c == 0 {
                    emit_char(REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    emit_char(c);
                }
            },

            ScriptData => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '<' {
                    state = State.ScriptDataLessThanSign;
                } else if c == 0 {
                    emit_char(REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    emit_char(c);
                }
            },

            PLAINTEXT => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == 0 {
                    emit_char(REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    emit_char(c);
                }
            },

            TagOpen => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '!' {
                    state = State.MarkupDeclarationOpen;
                } else if c == '/' {
                    state = State.EndTagOpen;
                } else if is_ascii_alpha(c) {
                    start_tag(false);
                    pos = cur_start;
                    state = State.TagName;
                } else if c == '?' {
                    state = State.ProcessingInstructionTargetStart;
                } else if c == EOF {
                    emit_char('<');
                    emit_eof();
                    return;
                } else {
                    emit_char('<');
                    pos = cur_start;
                    state = State.Data;
                }
            },

            EndTagOpen => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_alpha(c) {
                    start_tag(true);
                    pos = cur_start;
                    state = State.TagName;
                } else if c == '>' {
                    state = State.Data;
                } else if c == EOF {
                    emit_char('<');
                    emit_char('/');
                    emit_eof();
                    return;
                } else {
                    start_comment();
                    pos = cur_start;
                    state = State.BogusComment;
                }
            },

            TagName => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    state = State.BeforeAttributeName;
                } else if c == '/' {
                    state = State.SelfClosingStartTag;
                } else if c == '>' {
                    state = State.Data;
                    emit_current_tag();
                } else if is_ascii_upper(c) {
                    push_cp(cur_tag_name, c + 32);
                } else if c == 0 {
                    push_cp(cur_tag_name, REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_tag_name, c);
                }
            },

            RCDATALessThanSign => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '/' {
                    temp_buf.clear();
                    state = State.RCDATAEndTagOpen;
                } else {
                    emit_char('<');
                    pos = cur_start;
                    state = State.RCDATA;
                }
            },

            RCDATAEndTagOpen => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_alpha(c) {
                    start_tag(true);
                    pos = cur_start;
                    state = State.RCDATAEndTagName;
                } else {
                    emit_char('<');
                    emit_char('/');
                    pos = cur_start;
                    state = State.RCDATA;
                }
            },

            RCDATAEndTagName => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) && is_appropriate_end_tag() {
                    state = State.BeforeAttributeName;
                } else if c == '/' && is_appropriate_end_tag() {
                    state = State.SelfClosingStartTag;
                } else if c == '>' && is_appropriate_end_tag() {
                    state = State.Data;
                    emit_current_tag();
                } else if is_ascii_upper(c) {
                    push_cp(cur_tag_name, c + 32);
                    push_cp(temp_buf, c);
                } else if c >= 'a' && c <= 'z' {
                    push_cp(cur_tag_name, c);
                    push_cp(temp_buf, c);
                } else {
                    emit_char('<');
                    emit_char('/');
                    emit_chars(temp_buf);
                    pos = cur_start;
                    state = State.RCDATA;
                }
            },

            RAWTEXTLessThanSign => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '/' {
                    temp_buf.clear();
                    state = State.RAWTEXTEndTagOpen;
                } else {
                    emit_char('<');
                    pos = cur_start;
                    state = State.RAWTEXT;
                }
            },

            RAWTEXTEndTagOpen => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_alpha(c) {
                    start_tag(true);
                    pos = cur_start;
                    state = State.RAWTEXTEndTagName;
                } else {
                    emit_char('<');
                    emit_char('/');
                    pos = cur_start;
                    state = State.RAWTEXT;
                }
            },

            RAWTEXTEndTagName => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) && is_appropriate_end_tag() {
                    state = State.BeforeAttributeName;
                } else if c == '/' && is_appropriate_end_tag() {
                    state = State.SelfClosingStartTag;
                } else if c == '>' && is_appropriate_end_tag() {
                    state = State.Data;
                    emit_current_tag();
                } else if is_ascii_upper(c) {
                    push_cp(cur_tag_name, c + 32);
                    push_cp(temp_buf, c);
                } else if c >= 'a' && c <= 'z' {
                    push_cp(cur_tag_name, c);
                    push_cp(temp_buf, c);
                } else {
                    emit_char('<');
                    emit_char('/');
                    emit_chars(temp_buf);
                    pos = cur_start;
                    state = State.RAWTEXT;
                }
            },

            ScriptDataLessThanSign => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '/' {
                    temp_buf.clear();
                    state = State.ScriptDataEndTagOpen;
                } else if c == '!' {
                    state = State.ScriptDataEscapeStart;
                    emit_char('<');
                    emit_char('!');
                } else {
                    emit_char('<');
                    pos = cur_start;
                    state = State.ScriptData;
                }
            },

            ScriptDataEndTagOpen => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_alpha(c) {
                    start_tag(true);
                    pos = cur_start;
                    state = State.ScriptDataEndTagName;
                } else {
                    emit_char('<');
                    emit_char('/');
                    pos = cur_start;
                    state = State.ScriptData;
                }
            },

            ScriptDataEndTagName => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) && is_appropriate_end_tag() {
                    state = State.BeforeAttributeName;
                } else if c == '/' && is_appropriate_end_tag() {
                    state = State.SelfClosingStartTag;
                } else if c == '>' && is_appropriate_end_tag() {
                    state = State.Data;
                    emit_current_tag();
                } else if is_ascii_upper(c) {
                    push_cp(cur_tag_name, c + 32);
                    push_cp(temp_buf, c);
                } else if c >= 'a' && c <= 'z' {
                    push_cp(cur_tag_name, c);
                    push_cp(temp_buf, c);
                } else {
                    emit_char('<');
                    emit_char('/');
                    emit_chars(temp_buf);
                    pos = cur_start;
                    state = State.ScriptData;
                }
            },

            ScriptDataEscapeStart => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '-' {
                    state = State.ScriptDataEscapeStartDash;
                    emit_char('-');
                } else {
                    pos = cur_start;
                    state = State.ScriptData;
                }
            },

            ScriptDataEscapeStartDash => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '-' {
                    state = State.ScriptDataEscapedDashDash;
                    emit_char('-');
                } else {
                    pos = cur_start;
                    state = State.ScriptData;
                }
            },

            ScriptDataEscaped => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '-' {
                    state = State.ScriptDataEscapedDash;
                    emit_char('-');
                } else if c == '<' {
                    state = State.ScriptDataEscapedLessThanSign;
                } else if c == 0 {
                    emit_char(REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    emit_char(c);
                }
            },

            ScriptDataEscapedDash => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '-' {
                    state = State.ScriptDataEscapedDashDash;
                    emit_char('-');
                } else if c == '<' {
                    state = State.ScriptDataEscapedLessThanSign;
                } else if c == 0 {
                    state = State.ScriptDataEscaped;
                    emit_char(REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    state = State.ScriptDataEscaped;
                    emit_char(c);
                }
            },

            ScriptDataEscapedDashDash => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '-' {
                    emit_char('-');
                } else if c == '<' {
                    state = State.ScriptDataEscapedLessThanSign;
                } else if c == '>' {
                    state = State.ScriptData;
                    emit_char('>');
                } else if c == 0 {
                    state = State.ScriptDataEscaped;
                    emit_char(REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    state = State.ScriptDataEscaped;
                    emit_char(c);
                }
            },

            ScriptDataEscapedLessThanSign => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '/' {
                    temp_buf.clear();
                    state = State.ScriptDataEscapedEndTagOpen;
                } else if is_ascii_alpha(c) {
                    temp_buf.clear();
                    emit_char('<');
                    pos = cur_start;
                    state = State.ScriptDataDoubleEscapeStart;
                } else {
                    emit_char('<');
                    pos = cur_start;
                    state = State.ScriptDataEscaped;
                }
            },

            ScriptDataEscapedEndTagOpen => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_alpha(c) {
                    start_tag(true);
                    pos = cur_start;
                    state = State.ScriptDataEscapedEndTagName;
                } else {
                    emit_char('<');
                    emit_char('/');
                    pos = cur_start;
                    state = State.ScriptDataEscaped;
                }
            },

            ScriptDataEscapedEndTagName => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) && is_appropriate_end_tag() {
                    state = State.BeforeAttributeName;
                } else if c == '/' && is_appropriate_end_tag() {
                    state = State.SelfClosingStartTag;
                } else if c == '>' && is_appropriate_end_tag() {
                    state = State.Data;
                    emit_current_tag();
                } else if is_ascii_upper(c) {
                    push_cp(cur_tag_name, c + 32);
                    push_cp(temp_buf, c);
                } else if c >= 'a' && c <= 'z' {
                    push_cp(cur_tag_name, c);
                    push_cp(temp_buf, c);
                } else {
                    emit_char('<');
                    emit_char('/');
                    emit_chars(temp_buf);
                    pos = cur_start;
                    state = State.ScriptDataEscaped;
                }
            },

            ScriptDataDoubleEscapeStart => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) || c == '/' || c == '>' {
                    if temp_buf == "script" {
                        state = State.ScriptDataDoubleEscaped;
                    } else {
                        state = State.ScriptDataEscaped;
                    }
                    emit_char(c);
                } else if is_ascii_upper(c) {
                    push_cp(temp_buf, c + 32);
                    emit_char(c);
                } else if c >= 'a' && c <= 'z' {
                    push_cp(temp_buf, c);
                    emit_char(c);
                } else {
                    pos = cur_start;
                    state = State.ScriptDataEscaped;
                }
            },

            ScriptDataDoubleEscaped => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '-' {
                    state = State.ScriptDataDoubleEscapedDash;
                    emit_char('-');
                } else if c == '<' {
                    state = State.ScriptDataDoubleEscapedLessThanSign;
                    emit_char('<');
                } else if c == 0 {
                    emit_char(REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    emit_char(c);
                }
            },

            ScriptDataDoubleEscapedDash => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '-' {
                    state = State.ScriptDataDoubleEscapedDashDash;
                    emit_char('-');
                } else if c == '<' {
                    state = State.ScriptDataDoubleEscapedLessThanSign;
                    emit_char('<');
                } else if c == 0 {
                    state = State.ScriptDataDoubleEscaped;
                    emit_char(REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    state = State.ScriptDataDoubleEscaped;
                    emit_char(c);
                }
            },

            ScriptDataDoubleEscapedDashDash => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '-' {
                    emit_char('-');
                } else if c == '<' {
                    state = State.ScriptDataDoubleEscapedLessThanSign;
                    emit_char('<');
                } else if c == '>' {
                    state = State.ScriptData;
                    emit_char('>');
                } else if c == 0 {
                    state = State.ScriptDataDoubleEscaped;
                    emit_char(REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    state = State.ScriptDataDoubleEscaped;
                    emit_char(c);
                }
            },

            ScriptDataDoubleEscapedLessThanSign => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '/' {
                    temp_buf.clear();
                    state = State.ScriptDataDoubleEscapeEnd;
                    emit_char('/');
                } else {
                    pos = cur_start;
                    state = State.ScriptDataDoubleEscaped;
                }
            },

            ScriptDataDoubleEscapeEnd => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) || c == '/' || c == '>' {
                    if temp_buf == "script" {
                        state = State.ScriptDataEscaped;
                    } else {
                        state = State.ScriptDataDoubleEscaped;
                    }
                    emit_char(c);
                } else if is_ascii_upper(c) {
                    push_cp(temp_buf, c + 32);
                    emit_char(c);
                } else if c >= 'a' && c <= 'z' {
                    push_cp(temp_buf, c);
                    emit_char(c);
                } else {
                    pos = cur_start;
                    state = State.ScriptDataDoubleEscaped;
                }
            },

            BeforeAttributeName => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    // ignore
                } else if c == '/' || c == '>' || c == EOF {
                    pos = cur_start;
                    state = State.AfterAttributeName;
                } else if c == '=' {
                    start_attr();
                    push_cp(cur_attr_name, '=');
                    state = State.AttributeName;
                } else {
                    start_attr();
                    pos = cur_start;
                    state = State.AttributeName;
                }
            },

            AttributeName => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) || c == '/' || c == '>' || c == EOF {
                    pos = cur_start;
                    state = State.AfterAttributeName;
                } else if c == '=' {
                    state = State.BeforeAttributeValue;
                } else if is_ascii_upper(c) {
                    push_cp(cur_attr_name, c + 32);
                } else if c == 0 {
                    push_cp(cur_attr_name, REPLACEMENT_CHAR);
                } else {
                    push_cp(cur_attr_name, c);
                }
            },

            AfterAttributeName => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    // ignore
                } else if c == '/' {
                    state = State.SelfClosingStartTag;
                } else if c == '=' {
                    state = State.BeforeAttributeValue;
                } else if c == '>' {
                    state = State.Data;
                    emit_current_tag();
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    start_attr();
                    pos = cur_start;
                    state = State.AttributeName;
                }
            },

            BeforeAttributeValue => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    // ignore
                } else if c == '"' {
                    state = State.AttributeValueDoubleQuoted;
                } else if c == '\'' {
                    state = State.AttributeValueSingleQuoted;
                } else if c == '>' {
                    state = State.Data;
                    emit_current_tag();
                } else {
                    pos = cur_start;
                    state = State.AttributeValueUnquoted;
                }
            },

            AttributeValueDoubleQuoted => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '"' {
                    state = State.AfterAttributeValueQuoted;
                } else if c == '&' {
                    consume_char_ref(true);
                } else if c == 0 {
                    push_cp(cur_attr_val, REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_attr_val, c);
                }
            },

            AttributeValueSingleQuoted => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '\'' {
                    state = State.AfterAttributeValueQuoted;
                } else if c == '&' {
                    consume_char_ref(true);
                } else if c == 0 {
                    push_cp(cur_attr_val, REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_attr_val, c);
                }
            },

            AttributeValueUnquoted => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    state = State.BeforeAttributeName;
                } else if c == '&' {
                    consume_char_ref(true);
                } else if c == '>' {
                    state = State.Data;
                    emit_current_tag();
                } else if c == 0 {
                    push_cp(cur_attr_val, REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_attr_val, c);
                }
            },

            AfterAttributeValueQuoted => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    state = State.BeforeAttributeName;
                } else if c == '/' {
                    state = State.SelfClosingStartTag;
                } else if c == '>' {
                    state = State.Data;
                    emit_current_tag();
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    pos = cur_start;
                    state = State.BeforeAttributeName;
                }
            },

            SelfClosingStartTag => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '>' {
                    cur_tag_self_closing = true;
                    state = State.Data;
                    emit_current_tag();
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    pos = cur_start;
                    state = State.BeforeAttributeName;
                }
            },

            BogusComment => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '>' {
                    state = State.Data;
                    emit_current_comment();
                } else if c == EOF {
                    emit_current_comment();
                    emit_eof();
                    return;
                } else if c == 0 {
                    push_cp(cur_data, REPLACEMENT_CHAR);
                } else {
                    push_cp(cur_data, c);
                }
            },

            ProcessingInstructionTargetStart => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_alpha(c) {
                    start_pi();
                    pos = cur_start;
                    state = State.ProcessingInstructionTarget;
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    start_comment();
                    push_cp(cur_data, '?');
                    pos = cur_start;
                    state = State.BogusComment;
                }
            },

            ProcessingInstructionTarget => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    state = State.BeforeProcessingInstructionData;
                } else if c == '?' {
                    state = State.ProcessingInstructionEnd;
                } else if c == '>' {
                    state = State.Data;
                    emit_current_pi();
                } else if c == 0 {
                    push_cp(cur_tag_name, REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_tag_name, c);
                }
            },

            BeforeProcessingInstructionData => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    // ignore
                } else if c == '?' {
                    state = State.ProcessingInstructionEnd;
                } else if c == '>' {
                    state = State.Data;
                    emit_current_pi();
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    pos = cur_start;
                    state = State.ProcessingInstructionData;
                }
            },

            ProcessingInstructionData => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '?' {
                    state = State.ProcessingInstructionEnd;
                } else if c == '>' {
                    state = State.Data;
                    emit_current_pi();
                } else if c == 0 {
                    push_cp(cur_data, REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_data, c);
                }
            },

            ProcessingInstructionEnd => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '>' {
                    state = State.Data;
                    emit_current_pi();
                } else if c == '?' {
                    push_cp(cur_data, '?');
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_data, '?');
                    pos = cur_start;
                    state = State.ProcessingInstructionData;
                }
            },

            MarkupDeclarationOpen => {
                if match_ascii_exact(input, pos, "--") {
                    pos += 2;
                    start_comment();
                    state = State.CommentStart;
                } else if match_ascii_ci(input, pos, "DOCTYPE") {
                    pos += 7;
                    state = State.DOCTYPE;
                } else if allow_cdata && match_ascii_exact(input, pos, "[CDATA[") {
                    pos += 7;
                    state = State.CDATASection;
                } else {
                    start_comment();
                    state = State.BogusComment;
                }
            },

            CommentStart => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '-' {
                    state = State.CommentStartDash;
                } else if c == '>' {
                    state = State.Data;
                    emit_current_comment();
                } else {
                    pos = cur_start;
                    state = State.Comment;
                }
            },

            CommentStartDash => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '-' {
                    state = State.CommentEnd;
                } else if c == '>' {
                    state = State.Data;
                    emit_current_comment();
                } else if c == EOF {
                    emit_current_comment();
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_data, '-');
                    pos = cur_start;
                    state = State.Comment;
                }
            },

            Comment => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '<' {
                    push_cp(cur_data, '<');
                    state = State.CommentLessThanSign;
                } else if c == '-' {
                    state = State.CommentEndDash;
                } else if c == 0 {
                    push_cp(cur_data, REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_current_comment();
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_data, c);
                }
            },

            CommentLessThanSign => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '!' {
                    push_cp(cur_data, '!');
                    state = State.CommentLessThanSignBang;
                } else if c == '<' {
                    push_cp(cur_data, '<');
                } else {
                    pos = cur_start;
                    state = State.Comment;
                }
            },

            CommentLessThanSignBang => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '-' {
                    state = State.CommentLessThanSignBangDash;
                } else {
                    pos = cur_start;
                    state = State.Comment;
                }
            },

            CommentLessThanSignBangDash => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '-' {
                    state = State.CommentLessThanSignBangDashDash;
                } else {
                    pos = cur_start;
                    state = State.CommentEndDash;
                }
            },

            CommentLessThanSignBangDashDash => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '>' || c == EOF {
                    pos = cur_start;
                    state = State.CommentEnd;
                } else {
                    pos = cur_start;
                    state = State.CommentEnd;
                }
            },

            CommentEndDash => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '-' {
                    state = State.CommentEnd;
                } else if c == EOF {
                    emit_current_comment();
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_data, '-');
                    pos = cur_start;
                    state = State.Comment;
                }
            },

            CommentEnd => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '>' {
                    state = State.Data;
                    emit_current_comment();
                } else if c == '!' {
                    state = State.CommentEndBang;
                } else if c == '-' {
                    push_cp(cur_data, '-');
                } else if c == EOF {
                    emit_current_comment();
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_data, '-');
                    push_cp(cur_data, '-');
                    pos = cur_start;
                    state = State.Comment;
                }
            },

            CommentEndBang => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '-' {
                    push_cp(cur_data, '-');
                    push_cp(cur_data, '-');
                    push_cp(cur_data, '!');
                    state = State.CommentEndDash;
                } else if c == '>' {
                    state = State.Data;
                    emit_current_comment();
                } else if c == EOF {
                    emit_current_comment();
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_data, '-');
                    push_cp(cur_data, '-');
                    push_cp(cur_data, '!');
                    pos = cur_start;
                    state = State.Comment;
                }
            },

            DOCTYPE => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    state = State.BeforeDOCTYPEName;
                } else if c == '>' {
                    pos = cur_start;
                    state = State.BeforeDOCTYPEName;
                } else if c == EOF {
                    start_doctype(true);
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    pos = cur_start;
                    state = State.BeforeDOCTYPEName;
                }
            },

            BeforeDOCTYPEName => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    // ignore
                } else if is_ascii_upper(c) {
                    start_doctype(false);
                    cur_dt_name_set = true;
                    push_cp(cur_dt_name, c + 32);
                    state = State.DOCTYPEName;
                } else if c == 0 {
                    start_doctype(false);
                    cur_dt_name_set = true;
                    push_cp(cur_dt_name, REPLACEMENT_CHAR);
                    state = State.DOCTYPEName;
                } else if c == '>' {
                    start_doctype(true);
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    start_doctype(true);
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    start_doctype(false);
                    cur_dt_name_set = true;
                    push_cp(cur_dt_name, c);
                    state = State.DOCTYPEName;
                }
            },

            DOCTYPEName => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    state = State.AfterDOCTYPEName;
                } else if c == '>' {
                    state = State.Data;
                    emit_current_doctype();
                } else if is_ascii_upper(c) {
                    push_cp(cur_dt_name, c + 32);
                } else if c == 0 {
                    push_cp(cur_dt_name, REPLACEMENT_CHAR);
                } else if c == EOF {
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_dt_name, c);
                }
            },

            AfterDOCTYPEName => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    // ignore
                } else if c == '>' {
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    if match_ascii_ci(input, cur_start, "PUBLIC") {
                        pos = cur_start + 6;
                        state = State.AfterDOCTYPEPublicKeyword;
                    } else if match_ascii_ci(input, cur_start, "SYSTEM") {
                        pos = cur_start + 6;
                        state = State.AfterDOCTYPESystemKeyword;
                    } else {
                        cur_dt_quirks = true;
                        pos = cur_start;
                        state = State.BogusDOCTYPE;
                    }
                }
            },

            AfterDOCTYPEPublicKeyword => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    state = State.BeforeDOCTYPEPublicIdentifier;
                } else if c == '"' {
                    cur_dt_pub_set = true;
                    cur_dt_pub.clear();
                    state = State.DOCTYPEPublicIdentifierDoubleQuoted;
                } else if c == '\'' {
                    cur_dt_pub_set = true;
                    cur_dt_pub.clear();
                    state = State.DOCTYPEPublicIdentifierSingleQuoted;
                } else if c == '>' {
                    cur_dt_quirks = true;
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    cur_dt_quirks = true;
                    pos = cur_start;
                    state = State.BogusDOCTYPE;
                }
            },

            BeforeDOCTYPEPublicIdentifier => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    // ignore
                } else if c == '"' {
                    cur_dt_pub_set = true;
                    cur_dt_pub.clear();
                    state = State.DOCTYPEPublicIdentifierDoubleQuoted;
                } else if c == '\'' {
                    cur_dt_pub_set = true;
                    cur_dt_pub.clear();
                    state = State.DOCTYPEPublicIdentifierSingleQuoted;
                } else if c == '>' {
                    cur_dt_quirks = true;
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    cur_dt_quirks = true;
                    pos = cur_start;
                    state = State.BogusDOCTYPE;
                }
            },

            DOCTYPEPublicIdentifierDoubleQuoted => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '"' {
                    state = State.AfterDOCTYPEPublicIdentifier;
                } else if c == 0 {
                    push_cp(cur_dt_pub, REPLACEMENT_CHAR);
                } else if c == '>' {
                    cur_dt_quirks = true;
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_dt_pub, c);
                }
            },

            DOCTYPEPublicIdentifierSingleQuoted => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '\'' {
                    state = State.AfterDOCTYPEPublicIdentifier;
                } else if c == 0 {
                    push_cp(cur_dt_pub, REPLACEMENT_CHAR);
                } else if c == '>' {
                    cur_dt_quirks = true;
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_dt_pub, c);
                }
            },

            AfterDOCTYPEPublicIdentifier => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    state = State.BetweenDOCTYPEPublicAndSystemIdentifiers;
                } else if c == '>' {
                    state = State.Data;
                    emit_current_doctype();
                } else if c == '"' {
                    cur_dt_sys_set = true;
                    cur_dt_sys.clear();
                    state = State.DOCTYPESystemIdentifierDoubleQuoted;
                } else if c == '\'' {
                    cur_dt_sys_set = true;
                    cur_dt_sys.clear();
                    state = State.DOCTYPESystemIdentifierSingleQuoted;
                } else if c == EOF {
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    cur_dt_quirks = true;
                    pos = cur_start;
                    state = State.BogusDOCTYPE;
                }
            },

            BetweenDOCTYPEPublicAndSystemIdentifiers => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    // ignore
                } else if c == '>' {
                    state = State.Data;
                    emit_current_doctype();
                } else if c == '"' {
                    cur_dt_sys_set = true;
                    cur_dt_sys.clear();
                    state = State.DOCTYPESystemIdentifierDoubleQuoted;
                } else if c == '\'' {
                    cur_dt_sys_set = true;
                    cur_dt_sys.clear();
                    state = State.DOCTYPESystemIdentifierSingleQuoted;
                } else if c == EOF {
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    cur_dt_quirks = true;
                    pos = cur_start;
                    state = State.BogusDOCTYPE;
                }
            },

            AfterDOCTYPESystemKeyword => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    state = State.BeforeDOCTYPESystemIdentifier;
                } else if c == '"' {
                    cur_dt_sys_set = true;
                    cur_dt_sys.clear();
                    state = State.DOCTYPESystemIdentifierDoubleQuoted;
                } else if c == '\'' {
                    cur_dt_sys_set = true;
                    cur_dt_sys.clear();
                    state = State.DOCTYPESystemIdentifierSingleQuoted;
                } else if c == '>' {
                    cur_dt_quirks = true;
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    cur_dt_quirks = true;
                    pos = cur_start;
                    state = State.BogusDOCTYPE;
                }
            },

            BeforeDOCTYPESystemIdentifier => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    // ignore
                } else if c == '"' {
                    cur_dt_sys_set = true;
                    cur_dt_sys.clear();
                    state = State.DOCTYPESystemIdentifierDoubleQuoted;
                } else if c == '\'' {
                    cur_dt_sys_set = true;
                    cur_dt_sys.clear();
                    state = State.DOCTYPESystemIdentifierSingleQuoted;
                } else if c == '>' {
                    cur_dt_quirks = true;
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    cur_dt_quirks = true;
                    pos = cur_start;
                    state = State.BogusDOCTYPE;
                }
            },

            DOCTYPESystemIdentifierDoubleQuoted => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '"' {
                    state = State.AfterDOCTYPESystemIdentifier;
                } else if c == 0 {
                    push_cp(cur_dt_sys, REPLACEMENT_CHAR);
                } else if c == '>' {
                    cur_dt_quirks = true;
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_dt_sys, c);
                }
            },

            DOCTYPESystemIdentifierSingleQuoted => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '\'' {
                    state = State.AfterDOCTYPESystemIdentifier;
                } else if c == 0 {
                    push_cp(cur_dt_sys, REPLACEMENT_CHAR);
                } else if c == '>' {
                    cur_dt_quirks = true;
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    push_cp(cur_dt_sys, c);
                }
            },

            AfterDOCTYPESystemIdentifier => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    // ignore
                } else if c == '>' {
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    pos = cur_start;
                    state = State.BogusDOCTYPE;
                }
            },

            BogusDOCTYPE => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '>' {
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    emit_current_doctype();
                    emit_eof();
                    return;
                }
            },

            CDATASection => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == ']' {
                    state = State.CDATASectionBracket;
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    emit_char(c);
                }
            },

            CDATASectionBracket => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == ']' {
                    state = State.CDATASectionEnd;
                } else {
                    emit_char(']');
                    pos = cur_start;
                    state = State.CDATASection;
                }
            },

            CDATASectionEnd => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == ']' {
                    emit_char(']');
                } else if c == '>' {
                    state = State.Data;
                } else {
                    emit_char(']');
                    emit_char(']');
                    pos = cur_start;
                    state = State.CDATASection;
                }
            },
        }
    }
}
