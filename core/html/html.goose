// WHATWG HTML5 Streaming Zero-Copy Tokenizer (13.2.5)
// Emits each token immediately via HOF callback `F(tok, attrs, scratch)` without accumulating
// a token array (İ1). Plain text, tag names, attribute names, and attribute values without
// entities or normalization point directly into `input` via (start, len) without copying.

namespace html;

import std;
import .entities;

let EOF: i32 = -1;
let REPLACEMENT_CHAR: i32 = 0xFFFD;

let SRC_INPUT: u8 = 0;
let SRC_SCRATCH: u8 = 1;
let SRC_NULL: u8 = 2;

struct TextRef {
    start: u32,
    len: u32,
    src: u8,
}

fn ref_null() -> TextRef { TextRef { start: 0, len: 0, src: SRC_NULL } }
fn ref_is_null(r: TextRef) -> bool { r.src == SRC_NULL }

fn ref_input(start: i64, len: i64) -> TextRef {
    TextRef { start: start as! u32, len: len as! u32, src: SRC_INPUT }
}

fn ref_scratch(start: i64, len: i64) -> TextRef {
    TextRef { start: start as! u32, len: len as! u32, src: SRC_SCRATCH }
}

fn ref_slice(input: const u8[:], scratch: const u8[:], r: TextRef) -> const u8[:] {
    let a: i64 = r.start;
    let b = a + r.len;
    if r.src == SRC_INPUT { return input[a..b]; }
    if r.src == SRC_SCRATCH { return scratch[a..b]; }
    return "";
}

struct StreamAttr {
    name: TextRef,
    value: TextRef,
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

struct StreamToken {
    kind: TokenKind,
    name: TextRef,
    public_id: TextRef,
    system_id: TextRef,
    flag: bool, // StartTag: self_closing; Doctype: force_quirks
}

struct StreamControl {
    state: State,
    allow_cdata: bool,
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

// --- Streaming Zero-Copy Tokenizer ------------------------------------------

fn tokenize_stream<F>(
    input: const u8[:],
    ctrl: StreamControl&,
    initial_last_start_tag: const u8[:]
) {
    var state = ctrl.state;
    var allow_cd = ctrl.allow_cdata;
    var pos: i64 = 0;

    var last_start_tag: u8[>..] = [];
    last_start_tag.append(initial_last_start_tag);

    var temp_buf: u8[>..] = [];

    // Single reusable scratch & attr buffer cleared after every emitted token.
    var scratch: u8[>..] = [];
    var cur_attrs: StreamAttr[>..] = [];

    // Current tag state (supports zero-copy TextRef for tag name, attr name, attr value)
    var cur_tag_is_end = false;
    var cur_tag_self_closing = false;
    var cur_tag_name_ref = ref_null();
    var cur_tag_name_dirty = false;
    var cur_tag_name_in_start: i64 = 0;
    var cur_tag_name_sc_start: i64 = 0;

    var has_cur_attr = false;
    var cur_aname_ref = ref_null();
    var cur_aname_dirty = false;
    var cur_aname_in_start: i64 = 0;
    var cur_aname_sc_start: i64 = 0;

    var cur_aval_ref = ref_null();
    var cur_aval_dirty = false;
    var cur_aval_in_start: i64 = 0;
    var cur_aval_sc_start: i64 = 0;
    var cur_aval_started = false;

    // Current comment / PI / doctype state (written into scratch)
    var cur_data_start: i64 = 0;
    var cur_pi_target_ref = ref_null();

    var cur_dt_name_set = false;
    var cur_dt_name_ref = ref_null();
    var cur_dt_pub_set = false;
    var cur_dt_pub_ref = ref_null();
    var cur_dt_sys_set = false;
    var cur_dt_sys_ref = ref_null();
    var cur_dt_quirks = false;
    var cur_dt_field_start: i64 = 0;

    fn emit_token(tok: StreamToken) {
        ctrl.state = state;
        ctrl.allow_cdata = allow_cd;
        F(tok, cur_attrs, scratch);
        state = ctrl.state;
        allow_cd = ctrl.allow_cdata;
        cur_attrs.clear();
        scratch.clear();
    }

    fn emit_char_ref_slice(r: TextRef) {
        if r.len == 0 { return; }
        emit_token(StreamToken {
            kind: TokenKind.Character,
            name: r,
            public_id: ref_null(),
            system_id: ref_null(),
            flag: false,
        });
    }

    fn emit_char(cp: i32) {
        let start = scratch.len;
        push_cp(scratch, cp);
        emit_char_ref_slice(ref_scratch(start, scratch.len - start));
    }

    fn emit_chars(s: const u8[:]) {
        if s.len == 0 { return; }
        let start = scratch.len;
        scratch.append(s);
        emit_char_ref_slice(ref_scratch(start, s.len));
    }

    fn emit_eof() {
        emit_token(StreamToken {
            kind: TokenKind.Eof,
            name: ref_null(),
            public_id: ref_null(),
            system_id: ref_null(),
            flag: false,
        });
    }

    fn start_tag(is_end: bool, name_pos: i64) {
        cur_attrs.clear();
        scratch.clear();
        cur_tag_is_end = is_end;
        cur_tag_self_closing = false;
        cur_tag_name_dirty = false;
        cur_tag_name_in_start = name_pos;
        cur_tag_name_sc_start = 0;
        cur_tag_name_ref = ref_input(name_pos, 0);
        has_cur_attr = false;
    }

    fn dirty_tag_name(up_to: i64) {
        if !cur_tag_name_dirty {
            cur_tag_name_dirty = true;
            cur_tag_name_sc_start = scratch.len;
            scratch.append(input[cur_tag_name_in_start..up_to]);
        }
    }

    fn finish_tag_name(end_pos: i64) {
        if cur_tag_name_dirty {
            cur_tag_name_ref = ref_scratch(cur_tag_name_sc_start, scratch.len - cur_tag_name_sc_start);
        } else {
            cur_tag_name_ref = ref_input(cur_tag_name_in_start, end_pos - cur_tag_name_in_start);
        }
    }

    fn current_tag_name_slice() -> const u8[:] {
        ref_slice(input, scratch, cur_tag_name_ref)
    }

    fn commit_attr() {
        if !has_cur_attr { return; }
        has_cur_attr = false;
        if cur_tag_is_end { return; }
        let name_s = ref_slice(input, scratch, cur_aname_ref);
        for i in cur_attrs.len {
            if ref_slice(input, scratch, cur_attrs[i].name) == name_s {
                return;
            }
        }
        cur_attrs.push(StreamAttr { name: cur_aname_ref, value: cur_aval_ref });
    }

    fn start_attr(name_pos: i64) {
        commit_attr();
        has_cur_attr = true;
        cur_aname_dirty = false;
        cur_aname_in_start = name_pos;
        cur_aname_sc_start = 0;
        cur_aname_ref = ref_input(name_pos, 0);
        cur_aval_ref = ref_input(0, 0);
        cur_aval_dirty = false;
        cur_aval_started = false;
    }

    fn dirty_attr_name(up_to: i64) {
        if !cur_aname_dirty {
            cur_aname_dirty = true;
            cur_aname_sc_start = scratch.len;
            scratch.append(input[cur_aname_in_start..up_to]);
        }
    }

    fn finish_attr_name(end_pos: i64) {
        if cur_aname_dirty {
            cur_aname_ref = ref_scratch(cur_aname_sc_start, scratch.len - cur_aname_sc_start);
        } else {
            cur_aname_ref = ref_input(cur_aname_in_start, end_pos - cur_aname_in_start);
        }
    }

    fn start_attr_val(val_pos: i64) {
        cur_aval_dirty = false;
        cur_aval_in_start = val_pos;
        cur_aval_sc_start = 0;
        cur_aval_started = true;
        cur_aval_ref = ref_input(val_pos, 0);
    }

    fn dirty_attr_val(up_to: i64) {
        if !cur_aval_dirty {
            cur_aval_dirty = true;
            cur_aval_sc_start = scratch.len;
            if cur_aval_started {
                scratch.append(input[cur_aval_in_start..up_to]);
            }
        }
    }

    fn finish_attr_val(end_pos: i64) {
        if cur_aval_dirty {
            cur_aval_ref = ref_scratch(cur_aval_sc_start, scratch.len - cur_aval_sc_start);
        } else if cur_aval_started {
            cur_aval_ref = ref_input(cur_aval_in_start, end_pos - cur_aval_in_start);
        } else {
            cur_aval_ref = ref_input(0, 0);
        }
    }

    fn emit_current_tag() {
        commit_attr();
        if cur_tag_is_end {
            emit_token(StreamToken {
                kind: TokenKind.EndTag,
                name: cur_tag_name_ref,
                public_id: ref_null(),
                system_id: ref_null(),
                flag: false,
            });
        } else {
            last_start_tag.clear();
            last_start_tag.append(current_tag_name_slice());
            emit_token(StreamToken {
                kind: TokenKind.StartTag,
                name: cur_tag_name_ref,
                public_id: ref_null(),
                system_id: ref_null(),
                flag: cur_tag_self_closing,
            });
        }
    }

    fn is_appropriate_end_tag() -> bool {
        if last_start_tag.len == 0 { return false; }
        let s = if cur_tag_name_dirty {
            scratch[cur_tag_name_sc_start..]
        } else {
            input[cur_tag_name_in_start..pos]
        };
        return s == last_start_tag;
    }

    fn is_appropriate_end_tag_at(end_pos: i64) -> bool {
        if last_start_tag.len == 0 { return false; }
        let s = if cur_tag_name_dirty {
            scratch[cur_tag_name_sc_start..]
        } else {
            input[cur_tag_name_in_start..end_pos]
        };
        return s == last_start_tag;
    }

    fn start_comment() {
        scratch.clear();
        cur_data_start = 0;
    }

    fn emit_current_comment() {
        emit_token(StreamToken {
            kind: TokenKind.Comment,
            name: ref_scratch(cur_data_start, scratch.len - cur_data_start),
            public_id: ref_null(),
            system_id: ref_null(),
            flag: false,
        });
    }

    fn start_pi() {
        scratch.clear();
        cur_data_start = 0;
        cur_pi_target_ref = ref_null();
    }

    fn finish_pi_target() {
        cur_pi_target_ref = ref_scratch(0, scratch.len);
        cur_data_start = scratch.len;
    }

    fn emit_current_pi() {
        let ds = ref_scratch(cur_data_start, scratch.len - cur_data_start);
        emit_token(StreamToken {
            kind: TokenKind.ProcessingInstruction,
            name: cur_pi_target_ref,
            public_id: ds,
            system_id: ref_null(),
            flag: false,
        });
    }

    fn start_doctype(quirks: bool) {
        scratch.clear();
        cur_dt_name_set = false;
        cur_dt_name_ref = ref_null();
        cur_dt_pub_set = false;
        cur_dt_pub_ref = ref_null();
        cur_dt_sys_set = false;
        cur_dt_sys_ref = ref_null();
        cur_dt_quirks = quirks;
        cur_dt_field_start = 0;
    }

    fn emit_current_doctype() {
        emit_token(StreamToken {
            kind: TokenKind.Doctype,
            name: if cur_dt_name_set { cur_dt_name_ref } else { ref_null() },
            public_id: if cur_dt_pub_set { cur_dt_pub_ref } else { ref_null() },
            system_id: if cur_dt_sys_set { cur_dt_sys_ref } else { ref_null() },
            flag: cur_dt_quirks,
        });
    }

    fn flush_ref_cp(in_attr: bool, cp: i32) {
        if in_attr { push_cp(scratch, cp); } else { emit_char(cp); }
    }

    fn flush_ref_bytes(in_attr: bool, s: const u8[:]) {
        if in_attr { scratch.append(s); } else { emit_chars(s); }
    }

    // WHATWG 13.2.5.72 - 13.2.5.80 Character reference states.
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
                if in_attr {
                    push_cp(scratch, cp1);
                    if cp2 != 0 { push_cp(scratch, cp2); }
                } else {
                    let s0 = scratch.len;
                    push_cp(scratch, cp1);
                    if cp2 != 0 { push_cp(scratch, cp2); }
                    emit_char_ref_slice(ref_scratch(s0, scratch.len - s0));
                }
                return;
            }
        }

        flush_ref_cp(in_attr, '&');
    }

    loop {
        match state {
            Data => {
                // Zero-copy fast scan for plain text runs
                let run_start = pos;
                while pos < input.len {
                    let b = input[pos];
                    if b == '<' || b == '&' || b == 0x0D || b == 0 { break; }
                    pos++;
                }
                if pos > run_start {
                    emit_char_ref_slice(ref_input(run_start, pos - run_start));
                    continue;
                }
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
                let run_start = pos;
                while pos < input.len {
                    let b = input[pos];
                    if b == '<' || b == '&' || b == 0x0D || b == 0 { break; }
                    pos++;
                }
                if pos > run_start {
                    emit_char_ref_slice(ref_input(run_start, pos - run_start));
                    continue;
                }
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
                let run_start = pos;
                while pos < input.len {
                    let b = input[pos];
                    if b == '<' || b == 0x0D || b == 0 { break; }
                    pos++;
                }
                if pos > run_start {
                    emit_char_ref_slice(ref_input(run_start, pos - run_start));
                    continue;
                }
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
                let run_start = pos;
                while pos < input.len {
                    let b = input[pos];
                    if b == '<' || b == 0x0D || b == 0 { break; }
                    pos++;
                }
                if pos > run_start {
                    emit_char_ref_slice(ref_input(run_start, pos - run_start));
                    continue;
                }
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
                let run_start = pos;
                while pos < input.len {
                    let b = input[pos];
                    if b == 0x0D || b == 0 { break; }
                    pos++;
                }
                if pos > run_start {
                    emit_char_ref_slice(ref_input(run_start, pos - run_start));
                    continue;
                }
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
                    start_tag(false, cur_start);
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
                    start_tag(true, cur_start);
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
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    finish_tag_name(cur_start);
                    state = State.BeforeAttributeName;
                } else if c == '/' {
                    finish_tag_name(cur_start);
                    state = State.SelfClosingStartTag;
                } else if c == '>' {
                    finish_tag_name(cur_start);
                    state = State.Data;
                    emit_current_tag();
                } else if is_ascii_upper(c) {
                    dirty_tag_name(cur_start);
                    push_cp(scratch, c + 32);
                } else if c == 0 {
                    dirty_tag_name(cur_start);
                    push_cp(scratch, REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else if cur_tag_name_dirty {
                    push_cp(scratch, c);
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
                    start_tag(true, cur_start);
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
                if is_ascii_ws(c) && is_appropriate_end_tag_at(cur_start) {
                    finish_tag_name(cur_start);
                    state = State.BeforeAttributeName;
                } else if c == '/' && is_appropriate_end_tag_at(cur_start) {
                    finish_tag_name(cur_start);
                    state = State.SelfClosingStartTag;
                } else if c == '>' && is_appropriate_end_tag_at(cur_start) {
                    finish_tag_name(cur_start);
                    state = State.Data;
                    emit_current_tag();
                } else if is_ascii_upper(c) {
                    dirty_tag_name(cur_start);
                    push_cp(scratch, c + 32);
                    push_cp(temp_buf, c);
                } else if c >= 'a' && c <= 'z' {
                    if cur_tag_name_dirty { push_cp(scratch, c); }
                    push_cp(temp_buf, c);
                } else {
                    scratch.clear();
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
                    start_tag(true, cur_start);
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
                if is_ascii_ws(c) && is_appropriate_end_tag_at(cur_start) {
                    finish_tag_name(cur_start);
                    state = State.BeforeAttributeName;
                } else if c == '/' && is_appropriate_end_tag_at(cur_start) {
                    finish_tag_name(cur_start);
                    state = State.SelfClosingStartTag;
                } else if c == '>' && is_appropriate_end_tag_at(cur_start) {
                    finish_tag_name(cur_start);
                    state = State.Data;
                    emit_current_tag();
                } else if is_ascii_upper(c) {
                    dirty_tag_name(cur_start);
                    push_cp(scratch, c + 32);
                    push_cp(temp_buf, c);
                } else if c >= 'a' && c <= 'z' {
                    if cur_tag_name_dirty { push_cp(scratch, c); }
                    push_cp(temp_buf, c);
                } else {
                    scratch.clear();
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
                    start_tag(true, cur_start);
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
                if is_ascii_ws(c) && is_appropriate_end_tag_at(cur_start) {
                    finish_tag_name(cur_start);
                    state = State.BeforeAttributeName;
                } else if c == '/' && is_appropriate_end_tag_at(cur_start) {
                    finish_tag_name(cur_start);
                    state = State.SelfClosingStartTag;
                } else if c == '>' && is_appropriate_end_tag_at(cur_start) {
                    finish_tag_name(cur_start);
                    state = State.Data;
                    emit_current_tag();
                } else if is_ascii_upper(c) {
                    dirty_tag_name(cur_start);
                    push_cp(scratch, c + 32);
                    push_cp(temp_buf, c);
                } else if c >= 'a' && c <= 'z' {
                    if cur_tag_name_dirty { push_cp(scratch, c); }
                    push_cp(temp_buf, c);
                } else {
                    scratch.clear();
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
                    start_tag(true, cur_start);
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
                if is_ascii_ws(c) && is_appropriate_end_tag_at(cur_start) {
                    finish_tag_name(cur_start);
                    state = State.BeforeAttributeName;
                } else if c == '/' && is_appropriate_end_tag_at(cur_start) {
                    finish_tag_name(cur_start);
                    state = State.SelfClosingStartTag;
                } else if c == '>' && is_appropriate_end_tag_at(cur_start) {
                    finish_tag_name(cur_start);
                    state = State.Data;
                    emit_current_tag();
                } else if is_ascii_upper(c) {
                    dirty_tag_name(cur_start);
                    push_cp(scratch, c + 32);
                    push_cp(temp_buf, c);
                } else if c >= 'a' && c <= 'z' {
                    if cur_tag_name_dirty { push_cp(scratch, c); }
                    push_cp(temp_buf, c);
                } else {
                    scratch.clear();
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
                    start_attr(cur_start);
                    state = State.AttributeName;
                } else {
                    start_attr(cur_start);
                    pos = cur_start;
                    state = State.AttributeName;
                }
            },

            AttributeName => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) || c == '/' || c == '>' || c == EOF {
                    finish_attr_name(cur_start);
                    pos = cur_start;
                    state = State.AfterAttributeName;
                } else if c == '=' {
                    finish_attr_name(cur_start);
                    state = State.BeforeAttributeValue;
                } else if is_ascii_upper(c) {
                    dirty_attr_name(cur_start);
                    push_cp(scratch, c + 32);
                } else if c == 0 {
                    dirty_attr_name(cur_start);
                    push_cp(scratch, REPLACEMENT_CHAR);
                } else if cur_aname_dirty {
                    push_cp(scratch, c);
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
                    start_attr(cur_start);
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
                    start_attr_val(pos);
                    state = State.AttributeValueDoubleQuoted;
                } else if c == '\'' {
                    start_attr_val(pos);
                    state = State.AttributeValueSingleQuoted;
                } else if c == '>' {
                    state = State.Data;
                    emit_current_tag();
                } else {
                    start_attr_val(cur_start);
                    pos = cur_start;
                    state = State.AttributeValueUnquoted;
                }
            },

            AttributeValueDoubleQuoted => {
                if !cur_aval_dirty {
                    while pos < input.len {
                        let b = input[pos];
                        if b == '"' || b == '&' || b == 0x0D || b == 0 { break; }
                        pos++;
                    }
                }
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '"' {
                    finish_attr_val(cur_start);
                    state = State.AfterAttributeValueQuoted;
                } else if c == '&' {
                    dirty_attr_val(cur_start);
                    consume_char_ref(true);
                } else if c == 0 {
                    dirty_attr_val(cur_start);
                    push_cp(scratch, REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else if cur_aval_dirty {
                    push_cp(scratch, c);
                } else if input[cur_start] == 0x0D {
                    dirty_attr_val(cur_start);
                    push_cp(scratch, 0x0A);
                }
            },

            AttributeValueSingleQuoted => {
                if !cur_aval_dirty {
                    while pos < input.len {
                        let b = input[pos];
                        if b == '\'' || b == '&' || b == 0x0D || b == 0 { break; }
                        pos++;
                    }
                }
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '\'' {
                    finish_attr_val(cur_start);
                    state = State.AfterAttributeValueQuoted;
                } else if c == '&' {
                    dirty_attr_val(cur_start);
                    consume_char_ref(true);
                } else if c == 0 {
                    dirty_attr_val(cur_start);
                    push_cp(scratch, REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else if cur_aval_dirty {
                    push_cp(scratch, c);
                } else if input[cur_start] == 0x0D {
                    dirty_attr_val(cur_start);
                    push_cp(scratch, 0x0A);
                }
            },

            AttributeValueUnquoted => {
                if !cur_aval_dirty {
                    while pos < input.len {
                        let b = input[pos];
                        if b == '&' || b == '>' || b == 0x09 || b == 0x0A || b == 0x0C || b == 0x20 || b == 0x0D || b == 0 { break; }
                        pos++;
                    }
                }
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    finish_attr_val(cur_start);
                    state = State.BeforeAttributeName;
                } else if c == '&' {
                    dirty_attr_val(cur_start);
                    consume_char_ref(true);
                } else if c == '>' {
                    finish_attr_val(cur_start);
                    state = State.Data;
                    emit_current_tag();
                } else if c == 0 {
                    dirty_attr_val(cur_start);
                    push_cp(scratch, REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else if cur_aval_dirty {
                    push_cp(scratch, c);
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
                    push_cp(scratch, REPLACEMENT_CHAR);
                } else {
                    push_cp(scratch, c);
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
                    push_cp(scratch, '?');
                    pos = cur_start;
                    state = State.BogusComment;
                }
            },

            ProcessingInstructionTarget => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    finish_pi_target();
                    state = State.BeforeProcessingInstructionData;
                } else if c == '?' {
                    finish_pi_target();
                    state = State.ProcessingInstructionEnd;
                } else if c == '>' {
                    finish_pi_target();
                    state = State.Data;
                    emit_current_pi();
                } else if c == 0 {
                    push_cp(scratch, REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    push_cp(scratch, c);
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
                    push_cp(scratch, REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    push_cp(scratch, c);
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
                    push_cp(scratch, '?');
                } else if c == EOF {
                    emit_eof();
                    return;
                } else {
                    push_cp(scratch, '?');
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
                } else if allow_cd && match_ascii_exact(input, pos, "[CDATA[") {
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
                    push_cp(scratch, '-');
                    pos = cur_start;
                    state = State.Comment;
                }
            },

            Comment => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '<' {
                    push_cp(scratch, '<');
                    state = State.CommentLessThanSign;
                } else if c == '-' {
                    state = State.CommentEndDash;
                } else if c == 0 {
                    push_cp(scratch, REPLACEMENT_CHAR);
                } else if c == EOF {
                    emit_current_comment();
                    emit_eof();
                    return;
                } else {
                    push_cp(scratch, c);
                }
            },

            CommentLessThanSign => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '!' {
                    push_cp(scratch, '!');
                    state = State.CommentLessThanSignBang;
                } else if c == '<' {
                    push_cp(scratch, '<');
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
                    push_cp(scratch, '-');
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
                    push_cp(scratch, '-');
                } else if c == EOF {
                    emit_current_comment();
                    emit_eof();
                    return;
                } else {
                    push_cp(scratch, '-');
                    push_cp(scratch, '-');
                    pos = cur_start;
                    state = State.Comment;
                }
            },

            CommentEndBang => {
                let cur_start = pos;
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '-' {
                    push_cp(scratch, '-');
                    push_cp(scratch, '-');
                    push_cp(scratch, '!');
                    state = State.CommentEndDash;
                } else if c == '>' {
                    state = State.Data;
                    emit_current_comment();
                } else if c == EOF {
                    emit_current_comment();
                    emit_eof();
                    return;
                } else {
                    push_cp(scratch, '-');
                    push_cp(scratch, '-');
                    push_cp(scratch, '!');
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
                    cur_dt_field_start = scratch.len;
                    push_cp(scratch, c + 32);
                    state = State.DOCTYPEName;
                } else if c == 0 {
                    start_doctype(false);
                    cur_dt_name_set = true;
                    cur_dt_field_start = scratch.len;
                    push_cp(scratch, REPLACEMENT_CHAR);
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
                    cur_dt_field_start = scratch.len;
                    push_cp(scratch, c);
                    state = State.DOCTYPEName;
                }
            },

            DOCTYPEName => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if is_ascii_ws(c) {
                    cur_dt_name_ref = ref_scratch(cur_dt_field_start, scratch.len - cur_dt_field_start);
                    state = State.AfterDOCTYPEName;
                } else if c == '>' {
                    cur_dt_name_ref = ref_scratch(cur_dt_field_start, scratch.len - cur_dt_field_start);
                    state = State.Data;
                    emit_current_doctype();
                } else if is_ascii_upper(c) {
                    push_cp(scratch, c + 32);
                } else if c == 0 {
                    push_cp(scratch, REPLACEMENT_CHAR);
                } else if c == EOF {
                    cur_dt_name_ref = ref_scratch(cur_dt_field_start, scratch.len - cur_dt_field_start);
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    push_cp(scratch, c);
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
                    cur_dt_field_start = scratch.len;
                    state = State.DOCTYPEPublicIdentifierDoubleQuoted;
                } else if c == '\'' {
                    cur_dt_pub_set = true;
                    cur_dt_field_start = scratch.len;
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
                    cur_dt_field_start = scratch.len;
                    state = State.DOCTYPEPublicIdentifierDoubleQuoted;
                } else if c == '\'' {
                    cur_dt_pub_set = true;
                    cur_dt_field_start = scratch.len;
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
                    cur_dt_pub_ref = ref_scratch(cur_dt_field_start, scratch.len - cur_dt_field_start);
                    state = State.AfterDOCTYPEPublicIdentifier;
                } else if c == 0 {
                    push_cp(scratch, REPLACEMENT_CHAR);
                } else if c == '>' {
                    cur_dt_pub_ref = ref_scratch(cur_dt_field_start, scratch.len - cur_dt_field_start);
                    cur_dt_quirks = true;
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    cur_dt_pub_ref = ref_scratch(cur_dt_field_start, scratch.len - cur_dt_field_start);
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    push_cp(scratch, c);
                }
            },

            DOCTYPEPublicIdentifierSingleQuoted => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '\'' {
                    cur_dt_pub_ref = ref_scratch(cur_dt_field_start, scratch.len - cur_dt_field_start);
                    state = State.AfterDOCTYPEPublicIdentifier;
                } else if c == 0 {
                    push_cp(scratch, REPLACEMENT_CHAR);
                } else if c == '>' {
                    cur_dt_pub_ref = ref_scratch(cur_dt_field_start, scratch.len - cur_dt_field_start);
                    cur_dt_quirks = true;
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    cur_dt_pub_ref = ref_scratch(cur_dt_field_start, scratch.len - cur_dt_field_start);
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    push_cp(scratch, c);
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
                    cur_dt_field_start = scratch.len;
                    state = State.DOCTYPESystemIdentifierDoubleQuoted;
                } else if c == '\'' {
                    cur_dt_sys_set = true;
                    cur_dt_field_start = scratch.len;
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
                    cur_dt_field_start = scratch.len;
                    state = State.DOCTYPESystemIdentifierDoubleQuoted;
                } else if c == '\'' {
                    cur_dt_sys_set = true;
                    cur_dt_field_start = scratch.len;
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
                    cur_dt_field_start = scratch.len;
                    state = State.DOCTYPESystemIdentifierDoubleQuoted;
                } else if c == '\'' {
                    cur_dt_sys_set = true;
                    cur_dt_field_start = scratch.len;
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
                    cur_dt_field_start = scratch.len;
                    state = State.DOCTYPESystemIdentifierDoubleQuoted;
                } else if c == '\'' {
                    cur_dt_sys_set = true;
                    cur_dt_field_start = scratch.len;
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
                    cur_dt_sys_ref = ref_scratch(cur_dt_field_start, scratch.len - cur_dt_field_start);
                    state = State.AfterDOCTYPESystemIdentifier;
                } else if c == 0 {
                    push_cp(scratch, REPLACEMENT_CHAR);
                } else if c == '>' {
                    cur_dt_sys_ref = ref_scratch(cur_dt_field_start, scratch.len - cur_dt_field_start);
                    cur_dt_quirks = true;
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    cur_dt_sys_ref = ref_scratch(cur_dt_field_start, scratch.len - cur_dt_field_start);
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    push_cp(scratch, c);
                }
            },

            DOCTYPESystemIdentifierSingleQuoted => {
                let c, next_pos = decode_cp(input, pos);
                pos = next_pos;
                if c == '\'' {
                    cur_dt_sys_ref = ref_scratch(cur_dt_field_start, scratch.len - cur_dt_field_start);
                    state = State.AfterDOCTYPESystemIdentifier;
                } else if c == 0 {
                    push_cp(scratch, REPLACEMENT_CHAR);
                } else if c == '>' {
                    cur_dt_sys_ref = ref_scratch(cur_dt_field_start, scratch.len - cur_dt_field_start);
                    cur_dt_quirks = true;
                    state = State.Data;
                    emit_current_doctype();
                } else if c == EOF {
                    cur_dt_sys_ref = ref_scratch(cur_dt_field_start, scratch.len - cur_dt_field_start);
                    cur_dt_quirks = true;
                    emit_current_doctype();
                    emit_eof();
                    return;
                } else {
                    push_cp(scratch, c);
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
                let run_start = pos;
                while pos < input.len {
                    let b = input[pos];
                    if b == ']' || b == 0x0D { break; }
                    pos++;
                }
                if pos > run_start {
                    emit_char_ref_slice(ref_input(run_start, pos - run_start));
                    continue;
                }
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
