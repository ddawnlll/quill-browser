// CSS Cascade, Inheritance, Custom Properties (--* / var()), Property Resolution,
// and Hash-Deduplicated Shared ComputedStyle Table (M1b).
// Each DOM element stores only its u32 style_id in dom::Node.style (sizeof(Node) == 32).

namespace style;

import std;
import os;
import css;
import colors;
import selector;
import dom from "../dom";

let NONE: u32 = 0xFFFFFFFF;
let VIEWPORT_W: f64 = 1280.0;
let VIEWPORT_H: f64 = 800.0;

// --- ComputedStyle value enums ----------------------------------------------

let DISP_INLINE: u8 = 0;
let DISP_BLOCK: u8 = 1;
let DISP_INLINE_BLOCK: u8 = 2;
let DISP_NONE: u8 = 3;
let DISP_FLEX: u8 = 4;
let DISP_INLINE_FLEX: u8 = 5;
let DISP_GRID: u8 = 6;
let DISP_INLINE_GRID: u8 = 7;
let DISP_TABLE: u8 = 8;
let DISP_INLINE_TABLE: u8 = 9;
let DISP_TABLE_ROW: u8 = 10;
let DISP_TABLE_CELL: u8 = 11;
let DISP_TABLE_ROW_GROUP: u8 = 12;
let DISP_TABLE_HEADER_GROUP: u8 = 13;
let DISP_TABLE_FOOTER_GROUP: u8 = 14;
let DISP_TABLE_COLUMN: u8 = 15;
let DISP_TABLE_COLUMN_GROUP: u8 = 16;
let DISP_TABLE_CAPTION: u8 = 17;
let DISP_LIST_ITEM: u8 = 18;
let DISP_CONTENTS: u8 = 19;
let DISP_FLOW_ROOT: u8 = 20;

let POS_STATIC: u8 = 0;
let POS_RELATIVE: u8 = 1;
let POS_ABSOLUTE: u8 = 2;
let POS_FIXED: u8 = 3;
let POS_STICKY: u8 = 4;

let VIS_VISIBLE: u8 = 0;
let VIS_HIDDEN: u8 = 1;
let VIS_COLLAPSE: u8 = 2;

let WS_NORMAL: u8 = 0;
let WS_NOWRAP: u8 = 1;
let WS_PRE: u8 = 2;
let WS_PRE_WRAP: u8 = 3;
let WS_PRE_LINE: u8 = 4;
let WS_BREAK_SPACES: u8 = 5;

let TA_START: u8 = 0;
let TA_END: u8 = 1;
let TA_LEFT: u8 = 2;
let TA_RIGHT: u8 = 3;
let TA_CENTER: u8 = 4;
let TA_JUSTIFY: u8 = 5;

let FS_NORMAL: u8 = 0;
let FS_ITALIC: u8 = 1;
let FS_OBLIQUE: u8 = 2;

let BS_NONE: u8 = 0;
let BS_HIDDEN: u8 = 1;
let BS_DOTTED: u8 = 2;
let BS_DASHED: u8 = 3;
let BS_SOLID: u8 = 4;
let BS_DOUBLE: u8 = 5;
let BS_GROOVE: u8 = 6;
let BS_RIDGE: u8 = 7;
let BS_INSET: u8 = 8;
let BS_OUTSET: u8 = 9;

let LEN_AUTO: u8 = 0;
let LEN_PX: u8 = 1;
let LEN_PCT: u8 = 2;

let LH_NORMAL: u8 = 0;
let LH_NUMBER: u8 = 1;
let LH_PX: u8 = 2;

// Fixed-size POD computed style (no implicit padding holes: fields ordered by alignment).
struct ComputedStyle {
    // 4-byte aligned fields
    font_size: f32,
    line_height: f32,
    color: u32,
    background_color: u32,
    border_top_color: u32,
    border_right_color: u32,
    border_bottom_color: u32,
    border_left_color: u32,
    border_top_width: f32,
    border_right_width: f32,
    border_bottom_width: f32,
    border_left_width: f32,
    margin_top: f32,
    margin_right: f32,
    margin_bottom: f32,
    margin_left: f32,
    padding_top: f32,
    padding_right: f32,
    padding_bottom: f32,
    padding_left: f32,
    width: f32,
    height: f32,
    font_family_id: u32,
    // 2-byte aligned fields
    font_weight: u16,
    // 1-byte fields (22 bytes -> pad to 24 with 2 explicit zero bytes)
    display: u8,
    position: u8,
    visibility: u8,
    white_space: u8,
    text_align: u8,
    font_style: u8,
    line_height_kind: u8,
    border_top_style: u8,
    border_right_style: u8,
    border_bottom_style: u8,
    border_left_style: u8,
    margin_top_kind: u8,
    margin_right_kind: u8,
    margin_bottom_kind: u8,
    margin_left_kind: u8,
    padding_top_kind: u8,
    padding_right_kind: u8,
    padding_bottom_kind: u8,
    padding_left_kind: u8,
    width_kind: u8,
    height_kind: u8,
    _pad0: u8,
}

fn computed_style_sizeof() -> i64 {
    var probe: ComputedStyle[1] = [default<ComputedStyle>()];
    return bytes_of(probe).len;
}

fn initial_style() -> ComputedStyle {
    var s = default<ComputedStyle>();
    s.font_size = 16.0;
    s.line_height = 0.0;
    s.line_height_kind = LH_NORMAL;
    s.color = 0x000000FF;            // black
    s.background_color = 0x00000000; // transparent
    s.border_top_color = 0x000000FF;
    s.border_right_color = 0x000000FF;
    s.border_bottom_color = 0x000000FF;
    s.border_left_color = 0x000000FF;
    s.font_weight = 400;
    s.font_family_id = 0;            // "Times" / serif
    s.display = DISP_INLINE;
    s.position = POS_STATIC;
    s.visibility = VIS_VISIBLE;
    s.white_space = WS_NORMAL;
    s.text_align = TA_START;
    s.font_style = FS_NORMAL;
    s.margin_top_kind = LEN_PX;
    s.margin_right_kind = LEN_PX;
    s.margin_bottom_kind = LEN_PX;
    s.margin_left_kind = LEN_PX;
    s.padding_top_kind = LEN_PX;
    s.padding_right_kind = LEN_PX;
    s.padding_bottom_kind = LEN_PX;
    s.padding_left_kind = LEN_PX;
    s.width_kind = LEN_AUTO;
    s.height_kind = LEN_AUTO;
    return s;
}

fn inherit_from(parent: ComputedStyle) -> ComputedStyle {
    var s = initial_style();
    // Inherited properties
    s.color = parent.color;
    s.font_size = parent.font_size;
    s.font_weight = parent.font_weight;
    s.font_style = parent.font_style;
    s.font_family_id = parent.font_family_id;
    s.line_height_kind = parent.line_height_kind;
    s.line_height = parent.line_height;
    s.white_space = parent.white_space;
    s.text_align = parent.text_align;
    s.visibility = parent.visibility;
    // Border colors default to currentcolor
    s.border_top_color = s.color;
    s.border_right_color = s.color;
    s.border_bottom_color = s.color;
    s.border_left_color = s.color;
    return s;
}

// --- Shared StyleTable (hash-deduplicated) ----------------------------------

root struct StyleTable {
    styles: ComputedStyle[>..] = [],
    hashes: u64[>..] = [],
    buckets: u32[>..] = [],
    // Interned font-family strings (id 0 = "Times")
    ff_bytes: u8[>..] = [],
    ff_spans: css::Span[>..] = [],
}

fn init_table(t: StyleTable&) {
    t.styles.clear();
    t.hashes.clear();
    t.buckets.clear();
    t.ff_bytes.clear();
    t.ff_spans.clear();
    for _ in 256 { t.buckets.push(NONE); }
    intern_font_family(t, "Times");
}

fn intern_font_family(t: StyleTable&, raw: const u8[:]) -> u32 {
    for i in t.ff_spans.len {
        if css::span_slice(t.ff_bytes, t.ff_spans[i]) == raw { return i as! u32; }
    }
    let id = t.ff_spans.len as! u32;
    let start = t.ff_bytes.len as! u32;
    t.ff_bytes.append(raw);
    t.ff_spans.push(css::Span { start: start, len: raw.len as! u32 });
    return id;
}

fn font_family_str(t: StyleTable&, id: u32) -> const u8[:] {
    if id >= t.ff_spans.len { return "Times"; }
    return css::span_slice(t.ff_bytes, t.ff_spans[id]);
}

fn hash_style_bytes(b: const u8[:]) -> u64 {
    var h: u64 = 14695981039346656037;
    for i in b.len {
        h = (h ^ b[i]) * 1099511628211;
    }
    return h;
}

fn styles_equal(a: ComputedStyle, b: ComputedStyle) -> bool {
    var pa: ComputedStyle[1] = [a];
    var pb: ComputedStyle[1] = [b];
    return bytes_of(pa) == bytes_of(pb);
}

fn table_rehash(t: StyleTable&, new_cap: i64) {
    t.buckets.clear();
    for _ in new_cap { t.buckets.push(NONE); }
    let mask = (new_cap - 1) as! u64;
    for i in t.styles.len {
        var slot = (t.hashes[i] & mask) as! i64;
        while t.buckets[slot] != NONE {
            slot = (slot + 1) & (mask as! i64);
        }
        t.buckets[slot] = i as! u32;
    }
}

fn intern_style(t: StyleTable&, s: ComputedStyle) -> u32 {
    if t.buckets.len == 0 { init_table(t); }
    if t.styles.len * 2 >= t.buckets.len {
        table_rehash(t, t.buckets.len * 2);
    }
    var probe: ComputedStyle[1] = [s];
    let h = hash_style_bytes(bytes_of(probe));
    let mask = (t.buckets.len - 1) as! u64;
    var slot = (h & mask) as! i64;
    while t.buckets[slot] != NONE {
        let idx = t.buckets[slot];
        if t.hashes[idx] == h && styles_equal(t.styles[idx], s) {
            return idx;
        }
        slot = (slot + 1) & (mask as! i64);
    }
    let id = t.styles.len as! u32;
    t.styles.push(s);
    t.hashes.push(h);
    t.buckets[slot] = id;
    return id;
}

fn style_table_bytes(t: StyleTable&) -> i64 {
    return t.styles.len * computed_style_sizeof() +
           t.hashes.len * 8 +
           t.buckets.len * 4 +
           t.ff_bytes.len +
           t.ff_spans.len * 8;
}

// --- Property IDs -----------------------------------------------------------

let PROP_UNKNOWN: u16 = 0;
let PROP_CUSTOM: u16 = 1;
let PROP_DISPLAY: u16 = 2;
let PROP_POSITION: u16 = 3;
let PROP_VISIBILITY: u16 = 4;
let PROP_WHITE_SPACE: u16 = 5;
let PROP_TEXT_ALIGN: u16 = 6;
let PROP_COLOR: u16 = 7;
let PROP_BACKGROUND_COLOR: u16 = 8;
let PROP_BACKGROUND: u16 = 9;
let PROP_FONT_FAMILY: u16 = 10;
let PROP_FONT_SIZE: u16 = 11;
let PROP_FONT_WEIGHT: u16 = 12;
let PROP_FONT_STYLE: u16 = 13;
let PROP_LINE_HEIGHT: u16 = 14;
let PROP_FONT: u16 = 15;
let PROP_WIDTH: u16 = 16;
let PROP_HEIGHT: u16 = 17;
let PROP_MARGIN: u16 = 18;
let PROP_MARGIN_TOP: u16 = 19;
let PROP_MARGIN_RIGHT: u16 = 20;
let PROP_MARGIN_BOTTOM: u16 = 21;
let PROP_MARGIN_LEFT: u16 = 22;
let PROP_PADDING: u16 = 23;
let PROP_PADDING_TOP: u16 = 24;
let PROP_PADDING_RIGHT: u16 = 25;
let PROP_PADDING_BOTTOM: u16 = 26;
let PROP_PADDING_LEFT: u16 = 27;
let PROP_BORDER: u16 = 28;
let PROP_BORDER_WIDTH: u16 = 29;
let PROP_BORDER_STYLE: u16 = 30;
let PROP_BORDER_COLOR: u16 = 31;
let PROP_BORDER_TOP: u16 = 32;
let PROP_BORDER_RIGHT: u16 = 33;
let PROP_BORDER_BOTTOM: u16 = 34;
let PROP_BORDER_LEFT: u16 = 35;
let PROP_BORDER_TOP_WIDTH: u16 = 36;
let PROP_BORDER_RIGHT_WIDTH: u16 = 37;
let PROP_BORDER_BOTTOM_WIDTH: u16 = 38;
let PROP_BORDER_LEFT_WIDTH: u16 = 39;
let PROP_BORDER_TOP_STYLE: u16 = 40;
let PROP_BORDER_RIGHT_STYLE: u16 = 41;
let PROP_BORDER_BOTTOM_STYLE: u16 = 42;
let PROP_BORDER_LEFT_STYLE: u16 = 43;
let PROP_BORDER_TOP_COLOR: u16 = 44;
let PROP_BORDER_RIGHT_COLOR: u16 = 45;
let PROP_BORDER_BOTTOM_COLOR: u16 = 46;
let PROP_BORDER_LEFT_COLOR: u16 = 47;

fn lookup_prop_id(name: const u8[:]) -> u16 {
    if name.len >= 2 && name[0] == '-' && name[1] == '-' { return PROP_CUSTOM; }
    if css::eq_ascii_ci(name, "display") { return PROP_DISPLAY; }
    if css::eq_ascii_ci(name, "position") { return PROP_POSITION; }
    if css::eq_ascii_ci(name, "visibility") { return PROP_VISIBILITY; }
    if css::eq_ascii_ci(name, "white-space") { return PROP_WHITE_SPACE; }
    if css::eq_ascii_ci(name, "text-align") { return PROP_TEXT_ALIGN; }
    if css::eq_ascii_ci(name, "color") { return PROP_COLOR; }
    if css::eq_ascii_ci(name, "background-color") { return PROP_BACKGROUND_COLOR; }
    if css::eq_ascii_ci(name, "background") { return PROP_BACKGROUND; }
    if css::eq_ascii_ci(name, "font-family") { return PROP_FONT_FAMILY; }
    if css::eq_ascii_ci(name, "font-size") { return PROP_FONT_SIZE; }
    if css::eq_ascii_ci(name, "font-weight") { return PROP_FONT_WEIGHT; }
    if css::eq_ascii_ci(name, "font-style") { return PROP_FONT_STYLE; }
    if css::eq_ascii_ci(name, "line-height") { return PROP_LINE_HEIGHT; }
    if css::eq_ascii_ci(name, "font") { return PROP_FONT; }
    if css::eq_ascii_ci(name, "width") { return PROP_WIDTH; }
    if css::eq_ascii_ci(name, "height") { return PROP_HEIGHT; }
    if css::eq_ascii_ci(name, "margin") { return PROP_MARGIN; }
    if css::eq_ascii_ci(name, "margin-top") { return PROP_MARGIN_TOP; }
    if css::eq_ascii_ci(name, "margin-right") { return PROP_MARGIN_RIGHT; }
    if css::eq_ascii_ci(name, "margin-bottom") { return PROP_MARGIN_BOTTOM; }
    if css::eq_ascii_ci(name, "margin-left") { return PROP_MARGIN_LEFT; }
    if css::eq_ascii_ci(name, "padding") { return PROP_PADDING; }
    if css::eq_ascii_ci(name, "padding-top") { return PROP_PADDING_TOP; }
    if css::eq_ascii_ci(name, "padding-right") { return PROP_PADDING_RIGHT; }
    if css::eq_ascii_ci(name, "padding-bottom") { return PROP_PADDING_BOTTOM; }
    if css::eq_ascii_ci(name, "padding-left") { return PROP_PADDING_LEFT; }
    if css::eq_ascii_ci(name, "border") { return PROP_BORDER; }
    if css::eq_ascii_ci(name, "border-width") { return PROP_BORDER_WIDTH; }
    if css::eq_ascii_ci(name, "border-style") { return PROP_BORDER_STYLE; }
    if css::eq_ascii_ci(name, "border-color") { return PROP_BORDER_COLOR; }
    if css::eq_ascii_ci(name, "border-top") { return PROP_BORDER_TOP; }
    if css::eq_ascii_ci(name, "border-right") { return PROP_BORDER_RIGHT; }
    if css::eq_ascii_ci(name, "border-bottom") { return PROP_BORDER_BOTTOM; }
    if css::eq_ascii_ci(name, "border-left") { return PROP_BORDER_LEFT; }
    if css::eq_ascii_ci(name, "border-top-width") { return PROP_BORDER_TOP_WIDTH; }
    if css::eq_ascii_ci(name, "border-right-width") { return PROP_BORDER_RIGHT_WIDTH; }
    if css::eq_ascii_ci(name, "border-bottom-width") { return PROP_BORDER_BOTTOM_WIDTH; }
    if css::eq_ascii_ci(name, "border-left-width") { return PROP_BORDER_LEFT_WIDTH; }
    if css::eq_ascii_ci(name, "border-top-style") { return PROP_BORDER_TOP_STYLE; }
    if css::eq_ascii_ci(name, "border-right-style") { return PROP_BORDER_RIGHT_STYLE; }
    if css::eq_ascii_ci(name, "border-bottom-style") { return PROP_BORDER_BOTTOM_STYLE; }
    if css::eq_ascii_ci(name, "border-left-style") { return PROP_BORDER_LEFT_STYLE; }
    if css::eq_ascii_ci(name, "border-top-color") { return PROP_BORDER_TOP_COLOR; }
    if css::eq_ascii_ci(name, "border-right-color") { return PROP_BORDER_RIGHT_COLOR; }
    if css::eq_ascii_ci(name, "border-bottom-color") { return PROP_BORDER_BOTTOM_COLOR; }
    if css::eq_ascii_ci(name, "border-left-color") { return PROP_BORDER_LEFT_COLOR; }
    // Logical aliases (LTR horizontal-tb)
    if css::eq_ascii_ci(name, "margin-block-start") { return PROP_MARGIN_TOP; }
    if css::eq_ascii_ci(name, "margin-block-end") { return PROP_MARGIN_BOTTOM; }
    if css::eq_ascii_ci(name, "margin-inline-start") { return PROP_MARGIN_LEFT; }
    if css::eq_ascii_ci(name, "margin-inline-end") { return PROP_MARGIN_RIGHT; }
    if css::eq_ascii_ci(name, "padding-block-start") { return PROP_PADDING_TOP; }
    if css::eq_ascii_ci(name, "padding-block-end") { return PROP_PADDING_BOTTOM; }
    if css::eq_ascii_ci(name, "padding-inline-start") { return PROP_PADDING_LEFT; }
    if css::eq_ascii_ci(name, "padding-inline-end") { return PROP_PADDING_RIGHT; }
    return PROP_UNKNOWN;
}

// --- Compiled Rules & Bucketing ---------------------------------------------

let ORIGIN_UA: u8 = 0;
let ORIGIN_AUTHOR: u8 = 1;
let BUCKET_COUNT: i64 = 2048;
let BUCKET_MASK: u32 = 2047;

struct StoredDecl {
    prop_id: u16,
    important: bool,
    custom_name: css::Span, // into eng.buf
    tok_start: u32,         // into eng.val_toks
    tok_len: u32,
}

struct CompiledRule {
    complex_idx: u32,       // into eng.sels.complexes
    decl_start: u32,        // into eng.decls
    decl_len: u32,
    order: u32,
    origin: u8,
    next_in_bucket: u32,
}

struct CustomEntry {
    name: css::Span,        // into eng.buf
    tok_start: u32,         // into eng.val_toks
    tok_len: u32,
}

struct CustomScope {
    parent: u32,
    start: u32,
    len: u32,
}

root struct StyleEngine {
    buf: u8[>..] = [],
    val_toks: css::CssToken[>..] = [],
    decls: StoredDecl[>..] = [],
    rules: CompiledRule[>..] = [],
    id_heads: u32[>..] = [],
    class_heads: u32[>..] = [],
    tag_heads: u32[>..] = [],
    univ_rules: u32[>..] = [],
    next_order: u32 = 0,
    // Custom property scopes (inherited per element)
    custom_entries: CustomEntry[>..] = [],
    custom_scopes: CustomScope[>..] = [],
}

fn init_engine(eng: StyleEngine&) {
    eng.id_heads.clear();
    eng.class_heads.clear();
    eng.tag_heads.clear();
    eng.univ_rules.clear();
    for _ in BUCKET_COUNT {
        eng.id_heads.push(NONE);
        eng.class_heads.push(NONE);
        eng.tag_heads.push(NONE);
    }
    eng.custom_entries.clear();
    eng.custom_scopes.clear();
    // Scope 0 = empty root scope
    eng.custom_scopes.push(CustomScope { parent: NONE, start: 0, len: 0 });
}

fn copy_tok_span(dst_buf: u8[>..]&, src_buf: const u8[:], sp: css::Span) -> css::Span {
    if sp.len == 0 { return css::Span { start: 0, len: 0 }; }
    let start = dst_buf.len as! u32;
    dst_buf.append(css::span_slice(src_buf, sp));
    return css::Span { start: start, len: sp.len };
}

fn store_tokens_from_ast(eng: StyleEngine&, ss: css::Stylesheet&, vlist: u32) -> u32, u32 {
    var flat: css::CssToken[>..] = [];
    selector::flatten_node(ss, vlist, flat);
    let start = eng.val_toks.len as! u32;
    for i in flat.len {
        var tk = flat[i];
        tk.val = copy_tok_span(eng.buf, ss.buf, tk.val);
        tk.unit = copy_tok_span(eng.buf, ss.buf, tk.unit);
        eng.val_toks.push(tk);
    }
    return start, flat.len as! u32;
}

// Basic @media evaluator (desktop screen 1280x800, light color-scheme).
fn eval_media_prelude(ss: css::Stylesheet&, prelude_nid: u32) -> bool {
    var toks: css::CssToken[>..] = [];
    selector::flatten_node(ss, prelude_nid, toks);
    if toks.len == 0 { return true; }

    // Evaluate comma-separated media queries (OR)
    var q_start: i64 = 0;
    var depth: i64 = 0;
    var i: i64 = 0;
    loop {
        var at_end = i >= toks.len;
        var is_comma = false;
        if !at_end {
            match toks[i].kind {
                LParen, Function => { depth++; },
                RParen => { if depth > 0 { depth--; } },
                Comma => { if depth == 0 { is_comma = true; } },
                _ => {},
            }
        }
        if at_end || is_comma {
            if eval_single_media_query(toks[q_start..i], ss.buf) { return true; }
            if at_end { break; }
            q_start = i + 1;
        }
        i++;
    }
    return false;
}

fn eval_single_media_query(toks: const css::CssToken[:], buf: const u8[:]) -> bool {
    var negated = false;
    var matched = true;
    var i: i64 = 0;
    while i < toks.len {
        let tk = toks[i];
        match tk.kind {
            Whitespace => { i++; },
            Ident => {
                let s = css::span_slice(buf, tk.val);
                if css::eq_ascii_ci(s, "not") { negated = true; }
                else if css::eq_ascii_ci(s, "only") || css::eq_ascii_ci(s, "and") ||
                        css::eq_ascii_ci(s, "all") || css::eq_ascii_ci(s, "screen") {}
                else if css::eq_ascii_ci(s, "print") || css::eq_ascii_ci(s, "speech") { matched = false; }
                i++;
            },
            LParen => {
                // Find matching ')'
                let fstart = i + 1;
                var d: i64 = 1;
                i++;
                while i < toks.len && d > 0 {
                    match toks[i].kind {
                        LParen, Function => { d++; },
                        RParen => { d--; },
                        _ => {},
                    }
                    i++;
                }
                let fend = i - 1;
                if !eval_media_feature(toks[fstart..fend], buf) { matched = false; }
            },
            _ => { i++; },
        }
    }
    return if negated { !matched } else { matched };
}

fn eval_media_feature(toks: const css::CssToken[:], buf: const u8[:]) -> bool {
    var i: i64 = 0;
    while i < toks.len { match toks[i].kind { Whitespace => { i++; }, _ => { break; } } }
    if i >= toks.len { return true; }
    match toks[i].kind {
        Ident => {
            let feat = css::span_slice(buf, toks[i].val);
            i++;
            while i < toks.len { match toks[i].kind { Whitespace => { i++; }, _ => { break; } } }
            if i >= toks.len { return true; }
            match toks[i].kind { Colon => { i++; }, _ => { return true; } }
            while i < toks.len { match toks[i].kind { Whitespace => { i++; }, _ => { break; } } }
            if i >= toks.len { return true; }

            if css::eq_ascii_ci(feat, "min-width") || css::eq_ascii_ci(feat, "min-device-width") {
                let px, ok = resolve_media_len(toks[i], buf);
                return !ok || VIEWPORT_W >= px;
            }
            if css::eq_ascii_ci(feat, "max-width") || css::eq_ascii_ci(feat, "max-device-width") {
                let px, ok = resolve_media_len(toks[i], buf);
                return !ok || VIEWPORT_W <= px;
            }
            if css::eq_ascii_ci(feat, "min-height") {
                let px, ok = resolve_media_len(toks[i], buf);
                return !ok || VIEWPORT_H >= px;
            }
            if css::eq_ascii_ci(feat, "max-height") {
                let px, ok = resolve_media_len(toks[i], buf);
                return !ok || VIEWPORT_H <= px;
            }
            if css::eq_ascii_ci(feat, "prefers-color-scheme") {
                match toks[i].kind {
                    Ident => { return css::eq_ascii_ci(css::span_slice(buf, toks[i].val), "light"); },
                    _ => { return false; },
                }
            }
            if css::eq_ascii_ci(feat, "prefers-reduced-motion") {
                match toks[i].kind {
                    Ident => { return css::eq_ascii_ci(css::span_slice(buf, toks[i].val), "no-preference"); },
                    _ => { return false; },
                }
            }
            if css::eq_ascii_ci(feat, "orientation") {
                match toks[i].kind {
                    Ident => { return css::eq_ascii_ci(css::span_slice(buf, toks[i].val), "landscape"); },
                    _ => { return false; },
                }
            }
            return true;
        },
        _ => { return true; },
    }
}

fn resolve_media_len(tk: css::CssToken, buf: const u8[:]) -> f64, bool {
    match tk.kind {
        Number => { return tk.num, tk.num == 0.0; },
        Dimension => {
            let u = css::span_slice(buf, tk.unit);
            if css::eq_ascii_ci(u, "px") { return tk.num, true; }
            if css::eq_ascii_ci(u, "em") || css::eq_ascii_ci(u, "rem") { return tk.num * 16.0, true; }
            if css::eq_ascii_ci(u, "pt") { return tk.num * 4.0 / 3.0, true; }
            return 0.0, false;
        },
        _ => { return 0.0, false; },
    }
}

fn compile_decls_from_block(eng: StyleEngine&, ss: css::Stylesheet&, blk_nid: u32) -> u32, u32 {
    // Flatten block children back to token range and parse declarations
    var sub_ss = css::Stylesheet {};
    var flat: css::CssToken[>..] = [];
    var c = ss.nodes[blk_nid].first_child;
    while c != css::NONE {
        selector::flatten_node(ss, c, flat);
        c = ss.nodes[c].next_sibling;
    }
    sub_ss.buf.append(ss.buf);
    for i in flat.len { sub_ss.tokens.push(flat[i]); }
    sub_ss.tokens.push(css::CssToken { kind: css::TokKind.Eof, val: css::Span { start: 0, len: 0 }, unit: css::Span { start: 0, len: 0 }, num: 0.0, flag: false });
    let dlist = css::parse_declaration_list_from_tokens(sub_ss, 0, sub_ss.tokens.len - 1);

    let dstart = eng.decls.len as! u32;
    var dn = sub_ss.nodes[dlist].first_child;
    while dn != css::NONE {
        let node = sub_ss.nodes[dn];
        match node.kind {
            Declaration => {
                let pname = css::span_slice(sub_ss.buf, sub_ss.tokens[node.tok_idx].val);
                let pid = lookup_prop_id(pname);
                if pid != PROP_UNKNOWN {
                    let cname = if pid == PROP_CUSTOM {
                        let cs = eng.buf.len as! u32;
                        eng.buf.append(pname);
                        css::Span { start: cs, len: pname.len as! u32 }
                    } else {
                        css::Span { start: 0, len: 0 }
                    };
                    let ts, tl = store_tokens_from_ast(eng, sub_ss, node.first_child);
                    eng.decls.push(StoredDecl {
                        prop_id: pid,
                        important: node.flag,
                        custom_name: cname,
                        tok_start: ts,
                        tok_len: tl,
                    });
                }
            },
            _ => {},
        }
        dn = node.next_sibling;
    }
    return dstart, (eng.decls.len as! u32) - dstart;
}

fn ingest_rule_list(eng: StyleEngine&, sels: selector::SelectorPool&, ss: css::Stylesheet&, first_rule: u32, origin: u8, depth: i64) {
    var rn = first_rule;
    while rn != css::NONE {
        let node = ss.nodes[rn];
        match node.kind {
            QualifiedRule => {
                let prelude = node.first_child;
                let blk = ss.nodes[prelude].next_sibling;
                var ptoks: css::CssToken[>..] = [];
                selector::flatten_node(ss, prelude, ptoks);
                let cstart, clen, ok = selector::parse_selector_list_range(sels, ptoks, ss.buf, 0, ptoks.len, false);
                if ok && clen > 0 {
                    let dstart, dlen = compile_decls_from_block(eng, ss, blk);
                    if dlen > 0 {
                        let ord = eng.next_order;
                        eng.next_order++;
                        for ci in clen {
                            let cidx = cstart + ci;
                            let csel = sels.complexes[cidx];
                            let ridx = eng.rules.len as! u32;
                            var next_b = NONE;
                            match csel.key_kind {
                                Id => {
                                    let b = (csel.key_hash & BUCKET_MASK) as! i64;
                                    next_b = eng.id_heads[b];
                                    eng.id_heads[b] = ridx;
                                },
                                Class => {
                                    let b = (csel.key_hash & BUCKET_MASK) as! i64;
                                    next_b = eng.class_heads[b];
                                    eng.class_heads[b] = ridx;
                                },
                                Tag => {
                                    let b = (csel.key_hash & BUCKET_MASK) as! i64;
                                    next_b = eng.tag_heads[b];
                                    eng.tag_heads[b] = ridx;
                                },
                                Universal => {
                                    eng.univ_rules.push(ridx);
                                },
                            }
                            eng.rules.push(CompiledRule {
                                complex_idx: cidx,
                                decl_start: dstart,
                                decl_len: dlen,
                                order: ord,
                                origin: origin,
                                next_in_bucket: next_b,
                            });
                        }
                    }
                }
            },
            AtRule => {
                let aname = css::span_slice(ss.buf, ss.tokens[node.tok_idx].val);
                let prelude = node.first_child;
                let blk = ss.nodes[prelude].next_sibling;
                if blk != css::NONE && depth < 4 {
                    var enter = false;
                    if css::eq_ascii_ci(aname, "media") {
                        enter = eval_media_prelude(ss, prelude);
                    } else if css::eq_ascii_ci(aname, "layer") {
                        enter = true;
                    }
                    if enter {
                        // Parse nested block rules iteratively (non-recursive: supports @media inside @layer)
                        var sub_ss = css::Stylesheet {};
                        var flat: css::CssToken[>..] = [];
                        var c = ss.nodes[blk].first_child;
                        while c != css::NONE {
                            selector::flatten_node(ss, c, flat);
                            c = ss.nodes[c].next_sibling;
                        }
                        sub_ss.buf.append(ss.buf);
                        for i in flat.len { sub_ss.tokens.push(flat[i]); }
                        sub_ss.tokens.push(css::CssToken { kind: css::TokKind.Eof, val: css::Span { start: 0, len: 0 }, unit: css::Span { start: 0, len: 0 }, num: 0.0, flag: false });
                        let rlist = css::new_node(sub_ss, css::NodeKind.List, css::NONE, false);
                        var pos: i64 = 0;
                        var last = css::NONE;
                        loop {
                            if css::is_tok(sub_ss, pos, css::TokKind.Whitespace) { pos++; continue; }
                            if css::is_tok(sub_ss, pos, css::TokKind.Eof) { break; }
                            let r = if css::is_tok(sub_ss, pos, css::TokKind.AtKeyword) {
                                css::consume_at_rule(sub_ss, pos)
                            } else {
                                css::consume_qualified_rule(sub_ss, pos)
                            };
                            if r != css::NONE {
                                if last == css::NONE { sub_ss.nodes[rlist].first_child = r; }
                                else { sub_ss.nodes[last].next_sibling = r; }
                                last = r;
                            }
                        }
                        ingest_nested_rules(eng, sels, sub_ss, sub_ss.nodes[rlist].first_child, origin);
                    }
                }
            },
            _ => {},
        }
        rn = node.next_sibling;
    }
}

fn ingest_nested_rules(eng: StyleEngine&, sels: selector::SelectorPool&, ss: css::Stylesheet&, first_rule: u32, origin: u8) {
    var rn = first_rule;
    while rn != css::NONE {
        let node = ss.nodes[rn];
        match node.kind {
            QualifiedRule => {
                let prelude = node.first_child;
                let blk = ss.nodes[prelude].next_sibling;
                var ptoks: css::CssToken[>..] = [];
                selector::flatten_node(ss, prelude, ptoks);
                let cstart, clen, ok = selector::parse_selector_list_range(sels, ptoks, ss.buf, 0, ptoks.len, false);
                if ok && clen > 0 {
                    let dstart, dlen = compile_decls_from_block(eng, ss, blk);
                    if dlen > 0 {
                        let ord = eng.next_order;
                        eng.next_order++;
                        for ci in clen {
                            let cidx = cstart + ci;
                            let csel = sels.complexes[cidx];
                            let ridx = eng.rules.len as! u32;
                            var next_b = NONE;
                            match csel.key_kind {
                                Id => {
                                    let b = (csel.key_hash & BUCKET_MASK) as! i64;
                                    next_b = eng.id_heads[b];
                                    eng.id_heads[b] = ridx;
                                },
                                Class => {
                                    let b = (csel.key_hash & BUCKET_MASK) as! i64;
                                    next_b = eng.class_heads[b];
                                    eng.class_heads[b] = ridx;
                                },
                                Tag => {
                                    let b = (csel.key_hash & BUCKET_MASK) as! i64;
                                    next_b = eng.tag_heads[b];
                                    eng.tag_heads[b] = ridx;
                                },
                                Universal => {
                                    eng.univ_rules.push(ridx);
                                },
                            }
                            eng.rules.push(CompiledRule {
                                complex_idx: cidx,
                                decl_start: dstart,
                                decl_len: dlen,
                                order: ord,
                                origin: origin,
                                next_in_bucket: next_b,
                            });
                        }
                    }
                }
            },
            _ => {},
        }
        rn = node.next_sibling;
    }
}

fn add_stylesheet(eng: StyleEngine&, sels: selector::SelectorPool&, css_text: const u8[:], origin: u8) {
    if eng.id_heads.len == 0 { init_engine(eng); }
    var ss = css::Stylesheet {};
    css::parse_stylesheet(css_text, ss);
    if ss.root != css::NONE {
        ingest_rule_list(eng, sels, ss, ss.nodes[ss.root].first_child, origin, 0);
    }
}

// --- HTML Standard §15 Rendering UA Stylesheet ------------------------------

let UA_CSS: const u8[:] = "html, body, div, p, section, article, aside, nav, header, footer, main, figure, figcaption, blockquote, pre, hr, form, fieldset, legend, address, details, summary, hgroup, search, center, dir, menu, listing, plaintext, xmp, dl, dt, dd, ul, ol, h1, h2, h3, h4, h5, h6 { display: block; } head, title, meta, link, style, script, template, datalist, param, source, track, area, base, dialog { display: none; } [hidden] { display: none; } li { display: list-item; } table { display: table; } thead { display: table-header-group; } tbody { display: table-row-group; } tfoot { display: table-footer-group; } tr { display: table-row; } td, th { display: table-cell; } caption { display: table-caption; } colgroup { display: table-column-group; } col { display: table-column; } input, button, select, textarea, meter, progress { display: inline-block; } body { margin: 8px; } p, dl, pre, blockquote, ul, ol, figure, dir, menu { margin-top: 1em; margin-bottom: 1em; } blockquote, figure { margin-left: 40px; margin-right: 40px; } ul, ol, dir, menu { padding-left: 40px; } ul ul, ul ol, ol ul, ol ol { margin-top: 0; margin-bottom: 0; } dd { margin-left: 40px; } h1 { font-size: 2em; font-weight: bold; margin-top: 0.67em; margin-bottom: 0.67em; } h2 { font-size: 1.5em; font-weight: bold; margin-top: 0.83em; margin-bottom: 0.83em; } h3 { font-size: 1.17em; font-weight: bold; margin-top: 1em; margin-bottom: 1em; } h4 { font-weight: bold; margin-top: 1.33em; margin-bottom: 1.33em; } h5 { font-size: 0.83em; font-weight: bold; margin-top: 1.67em; margin-bottom: 1.67em; } h6 { font-size: 0.67em; font-weight: bold; margin-top: 2.33em; margin-bottom: 2.33em; } hr { margin-top: 0.5em; margin-bottom: 0.5em; border-width: 1px; border-style: inset; } b, strong, th { font-weight: bold; } i, em, cite, var, dfn, address { font-style: italic; } code, kbd, samp, tt, pre { font-family: monospace; } pre { white-space: pre; } small, sub, sup { font-size: smaller; } big { font-size: larger; } th { text-align: center; } a:any-link { color: rgb(0, 0, 238); } ";

// --- Custom Property lookup & var() expansion -------------------------------

fn lookup_custom_prop(eng: StyleEngine&, scope_id: u32, name: const u8[:]) -> u32, u32, bool {
    var sc = scope_id;
    while sc != NONE {
        let s = eng.custom_scopes[sc];
        var i = (s.len as! i64) - 1;
        while i >= 0 {
            let e = eng.custom_entries[s.start + i];
            if css::span_slice(eng.buf, e.name) == name {
                return e.tok_start, e.tok_len, true;
            }
            i--;
        }
        sc = s.parent;
    }
    return 0, 0, false;
}

fn has_var_fn(toks: const css::CssToken[:], buf: const u8[:]) -> bool {
    for i in toks.len {
        match toks[i].kind {
            Function => {
                if css::eq_ascii_ci(css::span_slice(buf, toks[i].val), "var") { return true; }
            },
            _ => {},
        }
    }
    return false;
}

recursive fn expand_vars(
    eng: StyleEngine&,
    scope_id: u32,
    toks: const css::CssToken[:],
    buf: const u8[:],
    out: css::CssToken[>..]&,
    depth: i64
) -> bool {
    if depth > 24 { return false; }
    var i: i64 = 0;
    while i < toks.len {
        let tk = toks[i];
        var is_var = false;
        match tk.kind {
            Function => {
                if css::eq_ascii_ci(css::span_slice(buf, tk.val), "var") { is_var = true; }
            },
            _ => {},
        }
        if !is_var {
            out.push(tk);
            i++;
            continue;
        }
        // Find matching ')'
        let body_start = i + 1;
        var d: i64 = 1;
        i++;
        while i < toks.len && d > 0 {
            match toks[i].kind {
                LParen, Function => { d++; },
                RParen => { d--; },
                _ => {},
            }
            i++;
        }
        let body_end = if d == 0 { i - 1 } else { i };

        // Parse var(--name [, fallback])
        var p = body_start;
        while p < body_end { match toks[p].kind { Whitespace => { p++; }, _ => { break; } } }
        if p >= body_end { return false; }
        var is_ident = false;
        match toks[p].kind {
            Ident => { is_ident = true; },
            _ => {},
        }
        if !is_ident { return false; }
        let vname = css::span_slice(buf, toks[p].val);
        p++;
        if vname.len < 2 || vname[0] != '-' || vname[1] != '-' { return false; }

        // Optional comma + fallback
        while p < body_end { match toks[p].kind { Whitespace => { p++; }, _ => { break; } } }
        var has_fb = false;
        var fb_start = body_end;
        if p < body_end {
            match toks[p].kind {
                Comma => { has_fb = true; fb_start = p + 1; },
                _ => { return false; },
            }
        }

        let ts, tl, found = lookup_custom_prop(eng, scope_id, vname);
        if found {
            let sub = eng.val_toks[(ts as! i64)..(ts as! i64) + tl];
            if !expand_vars(eng, scope_id, sub, eng.buf, out, depth + 1) { return false; }
        } else if has_fb {
            if !expand_vars(eng, scope_id, toks[fb_start..body_end], buf, out, depth + 1) { return false; }
        } else {
            return false;
        }
    }
    return true;
}

// --- Value parsers ----------------------------------------------------------

let KW_NONE: u8 = 0;
let KW_INITIAL: u8 = 1;
let KW_INHERIT: u8 = 2;
let KW_UNSET: u8 = 3;

fn check_css_wide_kw(toks: const css::CssToken[:], buf: const u8[:]) -> u8 {
    var idx: i64 = -1;
    for i in toks.len {
        match toks[i].kind {
            Whitespace => {},
            Ident => {
                if idx >= 0 { return KW_NONE; }
                idx = i;
            },
            _ => { return KW_NONE; },
        }
    }
    if idx < 0 { return KW_NONE; }
    let s = css::span_slice(buf, toks[idx].val);
    if css::eq_ascii_ci(s, "initial") { return KW_INITIAL; }
    if css::eq_ascii_ci(s, "inherit") { return KW_INHERIT; }
    if css::eq_ascii_ci(s, "unset") { return KW_UNSET; }
    return KW_NONE;
}

fn first_non_ws(toks: const css::CssToken[:]) -> i64 {
    for i in toks.len {
        match toks[i].kind { Whitespace => {}, _ => { return i; } }
    }
    return -1;
}

fn single_ident(toks: const css::CssToken[:], buf: const u8[:]) -> const u8[:], bool {
    var idx: i64 = -1;
    for i in toks.len {
        match toks[i].kind {
            Whitespace => {},
            Ident => {
                if idx >= 0 { return "", false; }
                idx = i;
            },
            _ => { return "", false; },
        }
    }
    if idx < 0 { return "", false; }
    return css::span_slice(buf, toks[idx].val), true;
}

fn parse_length_tok(tk: css::CssToken, buf: const u8[:], em_px: f64, rem_px: f64, allow_auto: bool, allow_neg: bool) -> u8, f32, bool {
    match tk.kind {
        Ident => {
            if allow_auto && css::eq_ascii_ci(css::span_slice(buf, tk.val), "auto") {
                return LEN_AUTO, 0.0, true;
            }
            return LEN_AUTO, 0.0, false;
        },
        Number => {
            if tk.num == 0.0 { return LEN_PX, 0.0, true; }
            return LEN_AUTO, 0.0, false;
        },
        Percentage => {
            if !allow_neg && tk.num < 0.0 { return LEN_AUTO, 0.0, false; }
            return LEN_PCT, tk.num as! f32, true;
        },
        Dimension => {
            if !allow_neg && tk.num < 0.0 { return LEN_AUTO, 0.0, false; }
            let u = css::span_slice(buf, tk.unit);
            var px = 0.0;
            if css::eq_ascii_ci(u, "px") { px = tk.num; }
            else if css::eq_ascii_ci(u, "em") { px = tk.num * em_px; }
            else if css::eq_ascii_ci(u, "rem") { px = tk.num * rem_px; }
            else if css::eq_ascii_ci(u, "pt") { px = tk.num * 4.0 / 3.0; }
            else if css::eq_ascii_ci(u, "pc") { px = tk.num * 16.0; }
            else if css::eq_ascii_ci(u, "in") { px = tk.num * 96.0; }
            else if css::eq_ascii_ci(u, "cm") { px = tk.num * 96.0 / 2.54; }
            else if css::eq_ascii_ci(u, "mm") { px = tk.num * 96.0 / 25.4; }
            else if css::eq_ascii_ci(u, "vw") { px = tk.num * VIEWPORT_W / 100.0; }
            else if css::eq_ascii_ci(u, "vh") { px = tk.num * VIEWPORT_H / 100.0; }
            else if css::eq_ascii_ci(u, "ch") || css::eq_ascii_ci(u, "ex") { px = tk.num * em_px * 0.5; }
            else { return LEN_AUTO, 0.0, false; }
            return LEN_PX, px as! f32, true;
        },
        _ => { return LEN_AUTO, 0.0, false; },
    }
}

fn parse_single_length(toks: const css::CssToken[:], buf: const u8[:], em_px: f64, rem_px: f64, allow_auto: bool, allow_neg: bool) -> u8, f32, bool {
    var idx: i64 = -1;
    for i in toks.len {
        match toks[i].kind {
            Whitespace => {},
            _ => {
                if idx >= 0 { return LEN_AUTO, 0.0, false; }
                idx = i;
            },
        }
    }
    if idx < 0 { return LEN_AUTO, 0.0, false; }
    return parse_length_tok(toks[idx], buf, em_px, rem_px, allow_auto, allow_neg);
}

fn parse_border_style_str(s: const u8[:]) -> u8, bool {
    if css::eq_ascii_ci(s, "none") { return BS_NONE, true; }
    if css::eq_ascii_ci(s, "hidden") { return BS_HIDDEN, true; }
    if css::eq_ascii_ci(s, "dotted") { return BS_DOTTED, true; }
    if css::eq_ascii_ci(s, "dashed") { return BS_DASHED, true; }
    if css::eq_ascii_ci(s, "solid") { return BS_SOLID, true; }
    if css::eq_ascii_ci(s, "double") { return BS_DOUBLE, true; }
    if css::eq_ascii_ci(s, "groove") { return BS_GROOVE, true; }
    if css::eq_ascii_ci(s, "ridge") { return BS_RIDGE, true; }
    if css::eq_ascii_ci(s, "inset") { return BS_INSET, true; }
    if css::eq_ascii_ci(s, "outset") { return BS_OUTSET, true; }
    return BS_NONE, false;
}

fn parse_border_width_tok(tk: css::CssToken, buf: const u8[:], em_px: f64, rem_px: f64) -> f32, bool {
    match tk.kind {
        Ident => {
            let s = css::span_slice(buf, tk.val);
            if css::eq_ascii_ci(s, "thin") { return 1.0, true; }
            if css::eq_ascii_ci(s, "medium") { return 3.0, true; }
            if css::eq_ascii_ci(s, "thick") { return 5.0, true; }
            return 0.0, false;
        },
        _ => {
            let k, v, ok = parse_length_tok(tk, buf, em_px, rem_px, false, false);
            if ok && k == LEN_PX { return v, true; }
            return 0.0, false;
        },
    }
}

fn parse_display(s: const u8[:]) -> u8, bool {
    if css::eq_ascii_ci(s, "inline") { return DISP_INLINE, true; }
    if css::eq_ascii_ci(s, "block") { return DISP_BLOCK, true; }
    if css::eq_ascii_ci(s, "inline-block") { return DISP_INLINE_BLOCK, true; }
    if css::eq_ascii_ci(s, "none") { return DISP_NONE, true; }
    if css::eq_ascii_ci(s, "flex") { return DISP_FLEX, true; }
    if css::eq_ascii_ci(s, "inline-flex") { return DISP_INLINE_FLEX, true; }
    if css::eq_ascii_ci(s, "grid") { return DISP_GRID, true; }
    if css::eq_ascii_ci(s, "inline-grid") { return DISP_INLINE_GRID, true; }
    if css::eq_ascii_ci(s, "table") { return DISP_TABLE, true; }
    if css::eq_ascii_ci(s, "inline-table") { return DISP_INLINE_TABLE, true; }
    if css::eq_ascii_ci(s, "table-row") { return DISP_TABLE_ROW, true; }
    if css::eq_ascii_ci(s, "table-cell") { return DISP_TABLE_CELL, true; }
    if css::eq_ascii_ci(s, "table-row-group") { return DISP_TABLE_ROW_GROUP, true; }
    if css::eq_ascii_ci(s, "table-header-group") { return DISP_TABLE_HEADER_GROUP, true; }
    if css::eq_ascii_ci(s, "table-footer-group") { return DISP_TABLE_FOOTER_GROUP, true; }
    if css::eq_ascii_ci(s, "table-column") { return DISP_TABLE_COLUMN, true; }
    if css::eq_ascii_ci(s, "table-column-group") { return DISP_TABLE_COLUMN_GROUP, true; }
    if css::eq_ascii_ci(s, "table-caption") { return DISP_TABLE_CAPTION, true; }
    if css::eq_ascii_ci(s, "list-item") { return DISP_LIST_ITEM, true; }
    if css::eq_ascii_ci(s, "contents") { return DISP_CONTENTS, true; }
    if css::eq_ascii_ci(s, "flow-root") { return DISP_FLOW_ROOT, true; }
    return DISP_INLINE, false;
}

fn parse_font_size(toks: const css::CssToken[:], buf: const u8[:], parent_fs: f64, rem_px: f64) -> f32, bool {
    var idx: i64 = -1;
    for i in toks.len {
        match toks[i].kind {
            Whitespace => {},
            _ => {
                if idx >= 0 { return 16.0, false; }
                idx = i;
            },
        }
    }
    if idx < 0 { return 16.0, false; }
    let tk = toks[idx];
    match tk.kind {
        Ident => {
            let s = css::span_slice(buf, tk.val);
            if css::eq_ascii_ci(s, "xx-small") { return 9.0, true; }
            if css::eq_ascii_ci(s, "x-small") { return 10.0, true; }
            if css::eq_ascii_ci(s, "small") { return 13.0, true; }
            if css::eq_ascii_ci(s, "medium") { return 16.0, true; }
            if css::eq_ascii_ci(s, "large") { return 18.0, true; }
            if css::eq_ascii_ci(s, "x-large") { return 24.0, true; }
            if css::eq_ascii_ci(s, "xx-large") { return 32.0, true; }
            if css::eq_ascii_ci(s, "xxx-large") { return 48.0, true; }
            if css::eq_ascii_ci(s, "smaller") { return (parent_fs / 1.2) as! f32, true; }
            if css::eq_ascii_ci(s, "larger") { return (parent_fs * 1.2) as! f32, true; }
            return 16.0, false;
        },
        Percentage => {
            if tk.num < 0.0 { return 16.0, false; }
            return (parent_fs * tk.num / 100.0) as! f32, true;
        },
        _ => {
            let k, v, ok = parse_length_tok(tk, buf, parent_fs, rem_px, false, false);
            if ok && k == LEN_PX { return v, true; }
            return 16.0, false;
        },
    }
}

fn serialize_font_family(toks: const css::CssToken[:], buf: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    var need_space = false;
    var after_comma = false;
    var any = false;
    for i in toks.len {
        let tk = toks[i];
        match tk.kind {
            Whitespace => {
                if any && !after_comma { need_space = true; }
            },
            Comma => {
                out.append(", ");
                need_space = false;
                after_comma = true;
            },
            Ident => {
                if need_space { out.push(' '); need_space = false; }
                after_comma = false;
                out.append(css::span_slice(buf, tk.val));
                any = true;
            },
            String => {
                if need_space { out.push(' '); need_space = false; }
                after_comma = false;
                out.push('"');
                out.append(css::span_slice(buf, tk.val));
                out.push('"');
                any = true;
            },
            _ => { return false; },
        }
    }
    return any;
}

// --- Cascade resolution for a single element --------------------------------

struct MatchedRule {
    rule_idx: u32,
    spec_a: u16,
    spec_b: u16,
    spec_c: u16,
    order: u32,
    origin: u8,
}

struct WinnerDecl {
    has: bool,
    layer: u8,      // 0=UA, 1=Author, 2=Inline, 3=Inline!imp, 4=Author!imp, 5=UA!imp
    spec_a: u16,
    spec_b: u16,
    spec_c: u16,
    order: u32,
    tok_start: u32,
    tok_len: u32,
    from_inline: bool,
}

fn decl_beats(cur: WinnerDecl, layer: u8, sa: u16, sb: u16, sc: u16, order: u32) -> bool {
    if !cur.has { return true; }
    if layer != cur.layer { return layer > cur.layer; }
    if sa != cur.spec_a { return sa > cur.spec_a; }
    if sb != cur.spec_b { return sb > cur.spec_b; }
    if sc != cur.spec_c { return sc > cur.spec_c; }
    return order >= cur.order;
}

fn cascade_layer(origin: u8, important: bool, is_inline: bool) -> u8 {
    if is_inline {
        return if important { 3 } else { 2 };
    }
    if origin == ORIGIN_UA {
        return if important { 5 } else { 0 };
    }
    return if important { 4 } else { 1 };
}

struct StyleProfile {
    enabled: bool,
    css_parse_ns: i64,
    dom_index_ns: i64,
    selector_match_ns: i64,
    cascade_resolve_ns: i64,
    intern_style_ns: i64,
    total_rules: i64,
    univ_rules: i64,
    match_stats: selector::MatchStats,
}

fn collect_bucket_matches(
    eng: StyleEngine&,
    sels: selector::SelectorPool&,
    doc: dom::Document&,
    didx: selector::DomIndex&,
    elem: u32,
    head: u32,
    want_hash: u32,
    out: MatchedRule[>..]&,
    prof: StyleProfile&
) {
    var ridx = head;
    while ridx != NONE {
        let r = eng.rules[ridx];
        let csel = sels.complexes[r.complex_idx];
        if csel.key_hash == want_hash {
            let matched = if prof.enabled {
                selector::match_complex_profiled(sels, doc, didx, elem, csel, prof.match_stats)
            } else {
                selector::match_complex(sels, doc, didx, elem, csel)
            };
            if matched {
                out.push(MatchedRule {
                    rule_idx: ridx,
                    spec_a: csel.spec_a,
                    spec_b: csel.spec_b,
                    spec_c: csel.spec_c,
                    order: r.order,
                    origin: r.origin,
                });
            }
        }
        ridx = r.next_in_bucket;
    }
}

fn collect_matching_rules(
    eng: StyleEngine&,
    sels: selector::SelectorPool&,
    doc: dom::Document&,
    didx: selector::DomIndex&,
    elem: u32,
    out: MatchedRule[>..]&,
    prof: StyleProfile&
) {
    out.clear();
    // 1. Tag bucket
    let tag = dom::interned_str(doc, doc.nodes[elem].tag);
    let th = selector::fnv1a_32_lower(tag);
    collect_bucket_matches(eng, sels, doc, didx, elem, eng.tag_heads[(th & BUCKET_MASK) as! i64], th, out, prof);

    // 2. ID bucket
    let idv, has_id = selector::get_attr_value(doc, elem, "id");
    if has_id && idv.len > 0 {
        let ih = selector::fnv1a_32(idv);
        collect_bucket_matches(eng, sels, doc, didx, elem, eng.id_heads[(ih & BUCKET_MASK) as! i64], ih, out, prof);
    }

    // 3. Class buckets (split whitespace-separated classes)
    let clsv, has_cls = selector::get_attr_value(doc, elem, "class");
    if has_cls && clsv.len > 0 {
        var i: i64 = 0;
        while i < clsv.len {
            while i < clsv.len && (clsv[i] == ' ' || clsv[i] == '\t' || clsv[i] == '\n' || clsv[i] == '\r' || clsv[i] == 0x0C) { i++; }
            let s = i;
            while i < clsv.len && !(clsv[i] == ' ' || clsv[i] == '\t' || clsv[i] == '\n' || clsv[i] == '\r' || clsv[i] == 0x0C) { i++; }
            if i > s {
                let ch = selector::fnv1a_32(clsv[s..i]);
                collect_bucket_matches(eng, sels, doc, didx, elem, eng.class_heads[(ch & BUCKET_MASK) as! i64], ch, out, prof);
            }
        }
    }

    // 4. Universal bucket
    for ui in eng.univ_rules.len {
        let ridx = eng.univ_rules[ui];
        let r = eng.rules[ridx];
        let csel = sels.complexes[r.complex_idx];
        let matched = if prof.enabled {
            selector::match_complex_profiled(sels, doc, didx, elem, csel, prof.match_stats)
        } else {
            selector::match_complex(sels, doc, didx, elem, csel)
        };
        if matched {
            out.push(MatchedRule {
                rule_idx: ridx,
                spec_a: csel.spec_a,
                spec_b: csel.spec_b,
                spec_c: csel.spec_c,
                order: r.order,
                origin: r.origin,
            });
        }
    }
}

struct InlineDecl {
    prop_id: u16,
    important: bool,
    custom_name: css::Span,
    tok_start: u32,
    tok_len: u32,
}

fn parse_inline_style(
    inline_text: const u8[:],
    out_decls: InlineDecl[>..]&,
    out_toks: css::CssToken[>..]&,
    out_buf: u8[>..]&
) {
    out_decls.clear();
    out_toks.clear();
    out_buf.clear();
    if inline_text.len == 0 { return; }
    var ss = css::Stylesheet {};
    css::parse_declaration_list(inline_text, ss);
    if ss.root == css::NONE { return; }
    out_buf.append(ss.buf);
    var dn = ss.nodes[ss.root].first_child;
    while dn != css::NONE {
        let node = ss.nodes[dn];
        match node.kind {
            Declaration => {
                let pname = css::span_slice(ss.buf, ss.tokens[node.tok_idx].val);
                let pid = lookup_prop_id(pname);
                if pid != PROP_UNKNOWN {
                    let ts = out_toks.len as! u32;
                    selector::flatten_node(ss, node.first_child, out_toks);
                    let tl = (out_toks.len as! u32) - ts;
                    out_decls.push(InlineDecl {
                        prop_id: pid,
                        important: node.flag,
                        custom_name: ss.tokens[node.tok_idx].val,
                        tok_start: ts,
                        tok_len: tl,
                    });
                }
            },
            _ => {},
        }
        dn = node.next_sibling;
    }
}

// Helper: apply 4-side length shorthand (margin / padding)
fn apply_box_shorthand(
    toks: const css::CssToken[:],
    buf: const u8[:],
    em_px: f64,
    rem_px: f64,
    allow_auto: bool,
    allow_neg: bool,
    t_k: u8&, t_v: f32&,
    r_k: u8&, r_v: f32&,
    b_k: u8&, b_v: f32&,
    l_k: u8&, l_v: f32&
) {
    var ks: u8[4] = [0; 4];
    var vs: f32[4] = [0.0; 4];
    var n: i64 = 0;
    for i in toks.len {
        match toks[i].kind {
            Whitespace => {},
            _ => {
                if n >= 4 { return; }
                let k, v, ok = parse_length_tok(toks[i], buf, em_px, rem_px, allow_auto, allow_neg);
                if !ok { return; }
                ks[n] = k; vs[n] = v; n++;
            },
        }
    }
    if n == 1 {
        t_k = ks[0]; t_v = vs[0]; r_k = ks[0]; r_v = vs[0]; b_k = ks[0]; b_v = vs[0]; l_k = ks[0]; l_v = vs[0];
    } else if n == 2 {
        t_k = ks[0]; t_v = vs[0]; b_k = ks[0]; b_v = vs[0]; r_k = ks[1]; r_v = vs[1]; l_k = ks[1]; l_v = vs[1];
    } else if n == 3 {
        t_k = ks[0]; t_v = vs[0]; r_k = ks[1]; r_v = vs[1]; l_k = ks[1]; l_v = vs[1]; b_k = ks[2]; b_v = vs[2];
    } else if n == 4 {
        t_k = ks[0]; t_v = vs[0]; r_k = ks[1]; r_v = vs[1]; b_k = ks[2]; b_v = vs[2]; l_k = ks[3]; l_v = vs[3];
    }
}

// Helper: apply border shorthand (width / style / color in any order) to one side
fn apply_border_side(
    toks: const css::CssToken[:],
    buf: const u8[:],
    em_px: f64,
    rem_px: f64,
    cur_color: u32,
    w: f32&,
    st: u8&,
    col: u32&,
    has_cur_col: bool&
) {
    var nw: f32 = 3.0; // medium
    var nst: u8 = BS_NONE;
    var ncol: u32 = cur_color;
    var ncur = true;
    var got_any = false;
    var i: i64 = 0;
    while i < toks.len {
        let tk = toks[i];
        match tk.kind {
            Whitespace => { i++; continue; },
            Function => {
                // Collect function up to ')'
                let fs = i;
                var d: i64 = 1;
                i++;
                while i < toks.len && d > 0 {
                    match toks[i].kind { LParen, Function => { d++; }, RParen => { d--; }, _ => {} }
                    i++;
                }
                let cv = colors::parse_color_tokens(toks[fs..i], buf);
                if cv.valid {
                    ncol = if cv.is_current { cur_color } else { cv.rgba };
                    ncur = cv.is_current;
                    got_any = true;
                }
                continue;
            },
            _ => {
                var single: css::CssToken[1] = [tk];
                let bw, ok_w = parse_border_width_tok(tk, buf, em_px, rem_px);
                if ok_w { nw = bw; got_any = true; i++; continue; }
                match tk.kind {
                    Ident => {
                        let bs, ok_s = parse_border_style_str(css::span_slice(buf, tk.val));
                        if ok_s { nst = bs; got_any = true; i++; continue; }
                    },
                    _ => {},
                }
                let cv = colors::parse_color_tokens(single, buf);
                if cv.valid {
                    ncol = if cv.is_current { cur_color } else { cv.rgba };
                    ncur = cv.is_current;
                    got_any = true;
                    i++;
                    continue;
                }
                i++;
            },
        }
    }
    if got_any {
        w = nw;
        st = nst;
        col = ncol;
        has_cur_col = ncur;
    }
}

fn resolve_elem_style(
    eng: StyleEngine&,
    sels: selector::SelectorPool&,
    table: StyleTable&,
    doc: dom::Document&,
    didx: selector::DomIndex&,
    elem: u32,
    parent_style: ComputedStyle,
    parent_scope: u32,
    root_font_size: f64,
    matched_buf: MatchedRule[>..]&,
    prof: StyleProfile&
) -> ComputedStyle, u32 {
    let tm0 = if prof.enabled { clock_ns() } else { 0 };
    collect_matching_rules(eng, sels, doc, didx, elem, matched_buf, prof);
    if prof.enabled { prof.selector_match_ns += clock_ns() - tm0; }
    let tc0 = if prof.enabled { clock_ns() } else { 0 };

    // Parse inline style="..." if present
    var inline_decls: InlineDecl[>..] = [];
    var inline_toks: css::CssToken[>..] = [];
    var inline_buf: u8[>..] = [];
    let ist, has_ist = selector::get_attr_value(doc, elem, "style");
    if has_ist && ist.len > 0 {
        parse_inline_style(ist, inline_decls, inline_toks, inline_buf);
    }

    // 1. Collect & cascade custom properties (--*) into a new scope if any exist
    var my_scope = parent_scope;
    var has_custom = false;
    for mi in matched_buf.len {
        let r = eng.rules[matched_buf[mi].rule_idx];
        for di in r.decl_len {
            if eng.decls[(r.decl_start as! i64) + di].prop_id == PROP_CUSTOM { has_custom = true; break; }
        }
        if has_custom { break; }
    }
    if !has_custom {
        for di in inline_decls.len {
            if inline_decls[di].prop_id == PROP_CUSTOM { has_custom = true; break; }
        }
    }
    if has_custom {
        // Sort matched_buf by (origin, spec, order) with simple insertion sort (usually < 20 rules)
        for i in 1..matched_buf.len {
            let key = matched_buf[i];
            var j = i - 1;
            while j >= 0 {
                let a = matched_buf[j];
                let gt = a.origin > key.origin ||
                         (a.origin == key.origin && a.spec_a > key.spec_a) ||
                         (a.origin == key.origin && a.spec_a == key.spec_a && a.spec_b > key.spec_b) ||
                         (a.origin == key.origin && a.spec_a == key.spec_a && a.spec_b == key.spec_b && a.spec_c > key.spec_c) ||
                         (a.origin == key.origin && a.spec_a == key.spec_a && a.spec_b == key.spec_b && a.spec_c == key.spec_c && a.order > key.order);
                if !gt { break; }
                matched_buf[j + 1] = a;
                j--;
            }
            matched_buf[j + 1] = key;
        }
        let cstart = eng.custom_entries.len as! u32;
        // Normal rules in ascending priority, then inline normal, then important rules
        for pass in 2 {
            let want_imp = pass == 1;
            for mi in matched_buf.len {
                let r = eng.rules[matched_buf[mi].rule_idx];
                for di in r.decl_len {
                    let d = eng.decls[(r.decl_start as! i64) + di];
                    if d.prop_id == PROP_CUSTOM && d.important == want_imp {
                        eng.custom_entries.push(CustomEntry { name: d.custom_name, tok_start: d.tok_start, tok_len: d.tok_len });
                    }
                }
            }
            for di in inline_decls.len {
                let d = inline_decls[di];
                if d.prop_id == PROP_CUSTOM && d.important == want_imp {
                    let ns = eng.buf.len as! u32;
                    eng.buf.append(css::span_slice(inline_buf, d.custom_name));
                    let ts = eng.val_toks.len as! u32;
                    for ti in d.tok_len {
                        var tk = inline_toks[(d.tok_start as! i64) + ti];
                        tk.val = copy_tok_span(eng.buf, inline_buf, tk.val);
                        tk.unit = copy_tok_span(eng.buf, inline_buf, tk.unit);
                        eng.val_toks.push(tk);
                    }
                    eng.custom_entries.push(CustomEntry {
                        name: css::Span { start: ns, len: d.custom_name.len },
                        tok_start: ts,
                        tok_len: d.tok_len,
                    });
                }
            }
        }
        let clen = (eng.custom_entries.len as! u32) - cstart;
        if clen > 0 {
            my_scope = eng.custom_scopes.len as! u32;
            eng.custom_scopes.push(CustomScope { parent: parent_scope, start: cstart, len: clen });
        }
    }

    // 2. Find winning declaration for each supported property (48 slots)
    var win: WinnerDecl[48] = [default<WinnerDecl>(); 48];

    fn record_decl(
        win: WinnerDecl[48]&,
        pid: u16,
        layer: u8,
        sa: u16, sb: u16, sc: u16,
        order: u32,
        ts: u32, tl: u32,
        from_inline: bool
    ) {
        if pid < 2 || pid >= 48 { return; }
        if decl_beats(win[pid], layer, sa, sb, sc, order) {
            win[pid] = WinnerDecl {
                has: true, layer: layer, spec_a: sa, spec_b: sb, spec_c: sc,
                order: order, tok_start: ts, tok_len: tl, from_inline: from_inline,
            };
        }
    }

    var seq: u32 = 0;
    for mi in matched_buf.len {
        let mr = matched_buf[mi];
        let r = eng.rules[mr.rule_idx];
        for di in r.decl_len {
            let d = eng.decls[(r.decl_start as! i64) + di];
            if d.prop_id >= 2 && d.prop_id < 48 {
                let lay = cascade_layer(mr.origin, d.important, false);
                // Combine rule order and decl index so later decl in same rule wins
                let ord = (mr.order << 8) + di;
                record_decl(win, d.prop_id, lay, mr.spec_a, mr.spec_b, mr.spec_c, ord, d.tok_start, d.tok_len, false);
            }
        }
    }
    for di in inline_decls.len {
        let d = inline_decls[di];
        if d.prop_id >= 2 && d.prop_id < 48 {
            let lay = cascade_layer(ORIGIN_AUTHOR, d.important, true);
            seq++;
            record_decl(win, d.prop_id, lay, 0, 0, 0, seq, d.tok_start, d.tok_len, true);
        }
    }

    // Helper to get expanded token slice for a WinnerDecl
    var exp_toks: css::CssToken[>..] = [];
    var s = inherit_from(parent_style);
    let init_s = initial_style();

    fn get_toks(
        eng: StyleEngine&,
        my_scope: u32,
        inline_toks: const css::CssToken[:],
        inline_buf: const u8[:],
        w: WinnerDecl,
        exp_toks: css::CssToken[>..]&
    ) -> bool, bool {
        // returns (valid, use_eng_buf)
        exp_toks.clear();
        let src = if w.from_inline {
            inline_toks[(w.tok_start as! i64)..(w.tok_start as! i64) + w.tok_len]
        } else {
            eng.val_toks[(w.tok_start as! i64)..(w.tok_start as! i64) + w.tok_len]
        };
        let sbuf = if w.from_inline { inline_buf } else { eng.buf };
        if !has_var_fn(src, sbuf) {
            for i in src.len { exp_toks.push(src[i]); }
            return true, !w.from_inline;
        }
        // If from_inline with var(), copy inline token spans into eng.buf isn't needed if we expand against sbuf,
        // wait: var() lookup returns tokens referencing eng.buf! So copy inline tokens to eng.buf first if from_inline.
        if w.from_inline {
            var tmp: css::CssToken[>..] = [];
            for i in src.len {
                var tk = src[i];
                tk.val = copy_tok_span(eng.buf, inline_buf, tk.val);
                tk.unit = copy_tok_span(eng.buf, inline_buf, tk.unit);
                tmp.push(tk);
            }
            let ok = expand_vars(eng, my_scope, tmp, eng.buf, exp_toks, 0);
            return ok, true;
        }
        let ok = expand_vars(eng, my_scope, src, eng.buf, exp_toks, 0);
        return ok, true;
    }

    // 2.5. Resolve `font:` shorthand (optional style/weight, font-size, optional /line-height, font-family)
    if win[PROP_FONT].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_FONT], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            var f_style: u8 = FS_NORMAL;
            var f_weight: u16 = 400;
            var f_size: f32 = s.font_size;
            var f_lh_k: u8 = LH_NORMAL;
            var f_lh: f32 = 0.0;
            var got_size = false;
            var i: i64 = 0;
            while i < exp_toks.len {
                let tk = exp_toks[i];
                match tk.kind {
                    Whitespace => { i++; continue; },
                    Ident => {
                        let id = css::span_slice(b, tk.val);
                        if css::eq_ascii_ci(id, "italic") { f_style = FS_ITALIC; i++; continue; }
                        if css::eq_ascii_ci(id, "oblique") { f_style = FS_OBLIQUE; i++; continue; }
                        if css::eq_ascii_ci(id, "bold") { f_weight = 700; i++; continue; }
                        if css::eq_ascii_ci(id, "normal") || css::eq_ascii_ci(id, "small-caps") { i++; continue; }
                        var single: css::CssToken[1] = [tk];
                        let fs, f_ok = parse_font_size(single, b, parent_style.font_size, root_font_size);
                        if f_ok { f_size = fs; got_size = true; i++; break; }
                        break;
                    },
                    Number => {
                        if tk.num >= 100.0 && tk.num <= 1000.0 { f_weight = (tk.num + 0.5) as! u16; i++; continue; }
                        break;
                    },
                    Dimension, Percentage => {
                        var single: css::CssToken[1] = [tk];
                        let fs, f_ok = parse_font_size(single, b, parent_style.font_size, root_font_size);
                        if f_ok { f_size = fs; got_size = true; i++; break; }
                        break;
                    },
                    _ => { break; },
                }
            }
            if got_size {
                // Optional /line-height
                while i < exp_toks.len { match exp_toks[i].kind { Whitespace => { i++; }, _ => { break; } } }
                if i < exp_toks.len {
                    var is_slash = false;
                    match exp_toks[i].kind {
                        Delim => { if css::span_slice(b, exp_toks[i].val) == "/" { is_slash = true; } },
                        _ => {},
                    }
                    if is_slash {
                        i++;
                        while i < exp_toks.len { match exp_toks[i].kind { Whitespace => { i++; }, _ => { break; } } }
                        if i < exp_toks.len {
                            let ltk = exp_toks[i];
                            match ltk.kind {
                                Ident => {
                                    if css::eq_ascii_ci(css::span_slice(b, ltk.val), "normal") { f_lh_k = LH_NORMAL; f_lh = 0.0; }
                                },
                                Number => { f_lh_k = LH_NUMBER; f_lh = ltk.num as! f32; },
                                Percentage => { f_lh_k = LH_PX; f_lh = (f_size * ltk.num / 100.0) as! f32; },
                                _ => {
                                    let lk, lv, lok = parse_length_tok(ltk, b, f_size, if root_font_size > 0.0 { root_font_size } else { f_size }, false, false);
                                    if lok && lk == LEN_PX { f_lh_k = LH_PX; f_lh = lv; }
                                },
                            }
                            i++;
                        }
                    }
                }
                // Remaining tokens: font-family
                var ff_out: u8[>..] = [];
                if i < exp_toks.len && serialize_font_family(exp_toks[i..], b, ff_out) {
                    s.font_style = f_style;
                    s.font_weight = f_weight;
                    s.font_size = f_size;
                    s.line_height_kind = f_lh_k;
                    s.line_height = f_lh;
                    s.font_family_id = intern_font_family(table, ff_out);
                }
            }
        }
    }

    // 3. Resolve font-size FIRST (needed for em units)
    if win[PROP_FONT_SIZE].has && (!win[PROP_FONT].has || decl_beats(win[PROP_FONT], win[PROP_FONT_SIZE].layer, win[PROP_FONT_SIZE].spec_a, win[PROP_FONT_SIZE].spec_b, win[PROP_FONT_SIZE].spec_c, win[PROP_FONT_SIZE].order)) {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_FONT_SIZE], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let kw = check_css_wide_kw(exp_toks, b);
            if kw == KW_INITIAL { s.font_size = init_s.font_size; }
            else if kw == KW_INHERIT || kw == KW_UNSET { s.font_size = parent_style.font_size; }
            else {
                let fs, f_ok = parse_font_size(exp_toks, b, parent_style.font_size, root_font_size);
                if f_ok { s.font_size = fs; }
            }
        }
    }
    let em_px = s.font_size as! f64;
    let rem_px = if root_font_size > 0.0 { root_font_size } else { em_px };

    // 4. Resolve color BEFORE background/border (for currentcolor)
    if win[PROP_COLOR].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_COLOR], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let kw = check_css_wide_kw(exp_toks, b);
            if kw == KW_INITIAL { s.color = init_s.color; }
            else if kw == KW_INHERIT || kw == KW_UNSET { s.color = parent_style.color; }
            else {
                let cv = colors::parse_color_tokens(exp_toks, b);
                if cv.valid {
                    s.color = if cv.is_current { parent_style.color } else { cv.rgba };
                }
            }
        }
    }
    // Sync default border colors to resolved color
    s.border_top_color = s.color;
    s.border_right_color = s.color;
    s.border_bottom_color = s.color;
    s.border_left_color = s.color;

    // 5. display
    if win[PROP_DISPLAY].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_DISPLAY], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let kw = check_css_wide_kw(exp_toks, b);
            if kw == KW_INITIAL || kw == KW_UNSET { s.display = init_s.display; }
            else if kw == KW_INHERIT { s.display = parent_style.display; }
            else {
                let id, ok_id = single_ident(exp_toks, b);
                if ok_id {
                    let dv, ok_d = parse_display(id);
                    if ok_d { s.display = dv; }
                }
            }
        }
    }

    // 6. position
    if win[PROP_POSITION].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_POSITION], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let kw = check_css_wide_kw(exp_toks, b);
            if kw == KW_INITIAL || kw == KW_UNSET { s.position = POS_STATIC; }
            else if kw == KW_INHERIT { s.position = parent_style.position; }
            else {
                let id, ok_id = single_ident(exp_toks, b);
                if ok_id {
                    if css::eq_ascii_ci(id, "static") { s.position = POS_STATIC; }
                    else if css::eq_ascii_ci(id, "relative") { s.position = POS_RELATIVE; }
                    else if css::eq_ascii_ci(id, "absolute") { s.position = POS_ABSOLUTE; }
                    else if css::eq_ascii_ci(id, "fixed") { s.position = POS_FIXED; }
                    else if css::eq_ascii_ci(id, "sticky") { s.position = POS_STICKY; }
                }
            }
        }
    }

    // 7. visibility
    if win[PROP_VISIBILITY].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_VISIBILITY], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let kw = check_css_wide_kw(exp_toks, b);
            if kw == KW_INITIAL { s.visibility = VIS_VISIBLE; }
            else if kw == KW_INHERIT || kw == KW_UNSET { s.visibility = parent_style.visibility; }
            else {
                let id, ok_id = single_ident(exp_toks, b);
                if ok_id {
                    if css::eq_ascii_ci(id, "visible") { s.visibility = VIS_VISIBLE; }
                    else if css::eq_ascii_ci(id, "hidden") { s.visibility = VIS_HIDDEN; }
                    else if css::eq_ascii_ci(id, "collapse") { s.visibility = VIS_COLLAPSE; }
                }
            }
        }
    }

    // 8. white-space
    if win[PROP_WHITE_SPACE].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_WHITE_SPACE], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let kw = check_css_wide_kw(exp_toks, b);
            if kw == KW_INITIAL { s.white_space = WS_NORMAL; }
            else if kw == KW_INHERIT || kw == KW_UNSET { s.white_space = parent_style.white_space; }
            else {
                let id, ok_id = single_ident(exp_toks, b);
                if ok_id {
                    if css::eq_ascii_ci(id, "normal") { s.white_space = WS_NORMAL; }
                    else if css::eq_ascii_ci(id, "nowrap") { s.white_space = WS_NOWRAP; }
                    else if css::eq_ascii_ci(id, "pre") { s.white_space = WS_PRE; }
                    else if css::eq_ascii_ci(id, "pre-wrap") { s.white_space = WS_PRE_WRAP; }
                    else if css::eq_ascii_ci(id, "pre-line") { s.white_space = WS_PRE_LINE; }
                    else if css::eq_ascii_ci(id, "break-spaces") { s.white_space = WS_BREAK_SPACES; }
                }
            }
        }
    }

    // 9. text-align
    if win[PROP_TEXT_ALIGN].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_TEXT_ALIGN], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let kw = check_css_wide_kw(exp_toks, b);
            if kw == KW_INITIAL { s.text_align = TA_START; }
            else if kw == KW_INHERIT || kw == KW_UNSET { s.text_align = parent_style.text_align; }
            else {
                let id, ok_id = single_ident(exp_toks, b);
                if ok_id {
                    if css::eq_ascii_ci(id, "start") { s.text_align = TA_START; }
                    else if css::eq_ascii_ci(id, "end") { s.text_align = TA_END; }
                    else if css::eq_ascii_ci(id, "left") { s.text_align = TA_LEFT; }
                    else if css::eq_ascii_ci(id, "right") { s.text_align = TA_RIGHT; }
                    else if css::eq_ascii_ci(id, "center") || css::eq_ascii_ci(id, "-webkit-center") { s.text_align = TA_CENTER; }
                    else if css::eq_ascii_ci(id, "justify") { s.text_align = TA_JUSTIFY; }
                }
            }
        }
    }

    // 10. font-weight
    if win[PROP_FONT_WEIGHT].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_FONT_WEIGHT], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let kw = check_css_wide_kw(exp_toks, b);
            if kw == KW_INITIAL { s.font_weight = 400; }
            else if kw == KW_INHERIT || kw == KW_UNSET { s.font_weight = parent_style.font_weight; }
            else {
                let fi = first_non_ws(exp_toks);
                if fi >= 0 {
                    match exp_toks[fi].kind {
                        Ident => {
                            let id = css::span_slice(b, exp_toks[fi].val);
                            if css::eq_ascii_ci(id, "normal") { s.font_weight = 400; }
                            else if css::eq_ascii_ci(id, "bold") { s.font_weight = 700; }
                            else if css::eq_ascii_ci(id, "bolder") {
                                let pw = parent_style.font_weight;
                                s.font_weight = if pw < 350 { 400 } else if pw < 550 { 700 } else { 900 };
                            } else if css::eq_ascii_ci(id, "lighter") {
                                let pw = parent_style.font_weight;
                                s.font_weight = if pw < 550 { 100 } else if pw < 750 { 400 } else { 700 };
                            }
                        },
                        Number => {
                            let v = exp_toks[fi].num;
                            if v >= 1.0 && v <= 1000.0 { s.font_weight = (v + 0.5) as! u16; }
                        },
                        _ => {},
                    }
                }
            }
        }
    }

    // 11. font-style
    if win[PROP_FONT_STYLE].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_FONT_STYLE], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let kw = check_css_wide_kw(exp_toks, b);
            if kw == KW_INITIAL { s.font_style = FS_NORMAL; }
            else if kw == KW_INHERIT || kw == KW_UNSET { s.font_style = parent_style.font_style; }
            else {
                let id, ok_id = single_ident(exp_toks, b);
                if ok_id {
                    if css::eq_ascii_ci(id, "normal") { s.font_style = FS_NORMAL; }
                    else if css::eq_ascii_ci(id, "italic") { s.font_style = FS_ITALIC; }
                    else if css::eq_ascii_ci(id, "oblique") { s.font_style = FS_OBLIQUE; }
                }
            }
        }
    }

    // 12. font-family
    if win[PROP_FONT_FAMILY].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_FONT_FAMILY], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let kw = check_css_wide_kw(exp_toks, b);
            if kw == KW_INITIAL { s.font_family_id = 0; }
            else if kw == KW_INHERIT || kw == KW_UNSET { s.font_family_id = parent_style.font_family_id; }
            else {
                var ff_out: u8[>..] = [];
                if serialize_font_family(exp_toks, b, ff_out) {
                    s.font_family_id = intern_font_family(table, ff_out);
                }
            }
        }
    }

    // 13. line-height
    if win[PROP_LINE_HEIGHT].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_LINE_HEIGHT], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let kw = check_css_wide_kw(exp_toks, b);
            if kw == KW_INITIAL { s.line_height_kind = LH_NORMAL; s.line_height = 0.0; }
            else if kw == KW_INHERIT || kw == KW_UNSET { s.line_height_kind = parent_style.line_height_kind; s.line_height = parent_style.line_height; }
            else {
                let fi = first_non_ws(exp_toks);
                if fi >= 0 {
                    match exp_toks[fi].kind {
                        Ident => {
                            if css::eq_ascii_ci(css::span_slice(b, exp_toks[fi].val), "normal") {
                                s.line_height_kind = LH_NORMAL; s.line_height = 0.0;
                            }
                        },
                        Number => {
                            if exp_toks[fi].num >= 0.0 {
                                s.line_height_kind = LH_NUMBER; s.line_height = exp_toks[fi].num as! f32;
                            }
                        },
                        Percentage => {
                            if exp_toks[fi].num >= 0.0 {
                                s.line_height_kind = LH_PX; s.line_height = (em_px * exp_toks[fi].num / 100.0) as! f32;
                            }
                        },
                        _ => {
                            let k, v, ok_l = parse_length_tok(exp_toks[fi], b, em_px, rem_px, false, false);
                            if ok_l && k == LEN_PX { s.line_height_kind = LH_PX; s.line_height = v; }
                        },
                    }
                }
            }
        }
    }

    // 14. background shorthand + background-color
    if win[PROP_BACKGROUND].has {
        // Apply background only if it beats background-color (or background-color not set)
        let bg_wins = !win[PROP_BACKGROUND_COLOR].has ||
            decl_beats(win[PROP_BACKGROUND_COLOR], win[PROP_BACKGROUND].layer, win[PROP_BACKGROUND].spec_a, win[PROP_BACKGROUND].spec_b, win[PROP_BACKGROUND].spec_c, win[PROP_BACKGROUND].order);
        if bg_wins {
            let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_BACKGROUND], exp_toks);
            if ok {
                let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
                let kw = check_css_wide_kw(exp_toks, b);
                if kw == KW_INITIAL || kw == KW_UNSET { s.background_color = 0x00000000; }
                else if kw == KW_INHERIT { s.background_color = parent_style.background_color; }
                else {
                    // Reset to transparent then scan for a color token/function
                    s.background_color = 0x00000000;
                    var i: i64 = 0;
                    while i < exp_toks.len {
                        let tk = exp_toks[i];
                        match tk.kind {
                            Function => {
                                let fs = i;
                                var d: i64 = 1;
                                i++;
                                while i < exp_toks.len && d > 0 {
                                    match exp_toks[i].kind { LParen, Function => { d++; }, RParen => { d--; }, _ => {} }
                                    i++;
                                }
                                let cv = colors::parse_color_tokens(exp_toks[fs..i], b);
                                if cv.valid { s.background_color = if cv.is_current { s.color } else { cv.rgba }; }
                            },
                            Hash, Ident => {
                                var single: css::CssToken[1] = [tk];
                                let cv = colors::parse_color_tokens(single, b);
                                if cv.valid { s.background_color = if cv.is_current { s.color } else { cv.rgba }; }
                                i++;
                            },
                            _ => { i++; },
                        }
                    }
                }
            }
        }
    }
    if win[PROP_BACKGROUND_COLOR].has {
        let bc_wins = !win[PROP_BACKGROUND].has ||
            decl_beats(win[PROP_BACKGROUND], win[PROP_BACKGROUND_COLOR].layer, win[PROP_BACKGROUND_COLOR].spec_a, win[PROP_BACKGROUND_COLOR].spec_b, win[PROP_BACKGROUND_COLOR].spec_c, win[PROP_BACKGROUND_COLOR].order);
        if bc_wins {
            let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_BACKGROUND_COLOR], exp_toks);
            if ok {
                let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
                let kw = check_css_wide_kw(exp_toks, b);
                if kw == KW_INITIAL || kw == KW_UNSET { s.background_color = 0x00000000; }
                else if kw == KW_INHERIT { s.background_color = parent_style.background_color; }
                else {
                    let cv = colors::parse_color_tokens(exp_toks, b);
                    if cv.valid { s.background_color = if cv.is_current { s.color } else { cv.rgba }; }
                }
            }
        }
    }

    // 15. width / height
    if win[PROP_WIDTH].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_WIDTH], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let kw = check_css_wide_kw(exp_toks, b);
            if kw == KW_INITIAL || kw == KW_UNSET { s.width_kind = LEN_AUTO; s.width = 0.0; }
            else if kw == KW_INHERIT { s.width_kind = parent_style.width_kind; s.width = parent_style.width; }
            else {
                let k, v, ok_l = parse_single_length(exp_toks, b, em_px, rem_px, true, false);
                if ok_l { s.width_kind = k; s.width = v; }
            }
        }
    }
    if win[PROP_HEIGHT].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_HEIGHT], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let kw = check_css_wide_kw(exp_toks, b);
            if kw == KW_INITIAL || kw == KW_UNSET { s.height_kind = LEN_AUTO; s.height = 0.0; }
            else if kw == KW_INHERIT { s.height_kind = parent_style.height_kind; s.height = parent_style.height; }
            else {
                let k, v, ok_l = parse_single_length(exp_toks, b, em_px, rem_px, true, false);
                if ok_l { s.height_kind = k; s.height = v; }
            }
        }
    }

    // 16. margin shorthand & longhands (respecting cascade order between shorthand and longhand)
    if win[PROP_MARGIN].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_MARGIN], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let kw = check_css_wide_kw(exp_toks, b);
            if kw == KW_INITIAL || kw == KW_UNSET {
                s.margin_top_kind = LEN_PX; s.margin_top = 0.0;
                s.margin_right_kind = LEN_PX; s.margin_right = 0.0;
                s.margin_bottom_kind = LEN_PX; s.margin_bottom = 0.0;
                s.margin_left_kind = LEN_PX; s.margin_left = 0.0;
            } else if kw == KW_INHERIT {
                s.margin_top_kind = parent_style.margin_top_kind; s.margin_top = parent_style.margin_top;
                s.margin_right_kind = parent_style.margin_right_kind; s.margin_right = parent_style.margin_right;
                s.margin_bottom_kind = parent_style.margin_bottom_kind; s.margin_bottom = parent_style.margin_bottom;
                s.margin_left_kind = parent_style.margin_left_kind; s.margin_left = parent_style.margin_left;
            } else {
                var tk: u8 = s.margin_top_kind; var tv: f32 = s.margin_top;
                var rk: u8 = s.margin_right_kind; var rv: f32 = s.margin_right;
                var bk: u8 = s.margin_bottom_kind; var bv: f32 = s.margin_bottom;
                var lk: u8 = s.margin_left_kind; var lv: f32 = s.margin_left;
                apply_box_shorthand(exp_toks, b, em_px, rem_px, true, true, tk, tv, rk, rv, bk, bv, lk, lv);
                if !win[PROP_MARGIN_TOP].has || decl_beats(win[PROP_MARGIN_TOP], win[PROP_MARGIN].layer, win[PROP_MARGIN].spec_a, win[PROP_MARGIN].spec_b, win[PROP_MARGIN].spec_c, win[PROP_MARGIN].order) {
                    s.margin_top_kind = tk; s.margin_top = tv;
                }
                if !win[PROP_MARGIN_RIGHT].has || decl_beats(win[PROP_MARGIN_RIGHT], win[PROP_MARGIN].layer, win[PROP_MARGIN].spec_a, win[PROP_MARGIN].spec_b, win[PROP_MARGIN].spec_c, win[PROP_MARGIN].order) {
                    s.margin_right_kind = rk; s.margin_right = rv;
                }
                if !win[PROP_MARGIN_BOTTOM].has || decl_beats(win[PROP_MARGIN_BOTTOM], win[PROP_MARGIN].layer, win[PROP_MARGIN].spec_a, win[PROP_MARGIN].spec_b, win[PROP_MARGIN].spec_c, win[PROP_MARGIN].order) {
                    s.margin_bottom_kind = bk; s.margin_bottom = bv;
                }
                if !win[PROP_MARGIN_LEFT].has || decl_beats(win[PROP_MARGIN_LEFT], win[PROP_MARGIN].layer, win[PROP_MARGIN].spec_a, win[PROP_MARGIN].spec_b, win[PROP_MARGIN].spec_c, win[PROP_MARGIN].order) {
                    s.margin_left_kind = lk; s.margin_left = lv;
                }
            }
        }
    }
    let m_props: u16[4] = [PROP_MARGIN_TOP, PROP_MARGIN_RIGHT, PROP_MARGIN_BOTTOM, PROP_MARGIN_LEFT];
    for side in 4 {
        let mp = m_props[side];
        if win[mp].has {
            let lh_wins = !win[PROP_MARGIN].has ||
                decl_beats(win[PROP_MARGIN], win[mp].layer, win[mp].spec_a, win[mp].spec_b, win[mp].spec_c, win[mp].order);
            if lh_wins {
                let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[mp], exp_toks);
                if ok {
                    let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
                    let kw = check_css_wide_kw(exp_toks, b);
                    var k = LEN_PX; var v: f32 = 0.0; var valid = false;
                    if kw == KW_INITIAL || kw == KW_UNSET { k = LEN_PX; v = 0.0; valid = true; }
                    else if kw == KW_INHERIT {
                        if side == 0 { k = parent_style.margin_top_kind; v = parent_style.margin_top; }
                        else if side == 1 { k = parent_style.margin_right_kind; v = parent_style.margin_right; }
                        else if side == 2 { k = parent_style.margin_bottom_kind; v = parent_style.margin_bottom; }
                        else { k = parent_style.margin_left_kind; v = parent_style.margin_left; }
                        valid = true;
                    } else {
                        let lk, lv, ok_l = parse_single_length(exp_toks, b, em_px, rem_px, true, true);
                        k = lk; v = lv; valid = ok_l;
                    }
                    if valid {
                        if side == 0 { s.margin_top_kind = k; s.margin_top = v; }
                        else if side == 1 { s.margin_right_kind = k; s.margin_right = v; }
                        else if side == 2 { s.margin_bottom_kind = k; s.margin_bottom = v; }
                        else { s.margin_left_kind = k; s.margin_left = v; }
                    }
                }
            }
        }
    }

    // 17. padding shorthand & longhands
    if win[PROP_PADDING].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_PADDING], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let kw = check_css_wide_kw(exp_toks, b);
            if kw == KW_INITIAL || kw == KW_UNSET {
                s.padding_top_kind = LEN_PX; s.padding_top = 0.0;
                s.padding_right_kind = LEN_PX; s.padding_right = 0.0;
                s.padding_bottom_kind = LEN_PX; s.padding_bottom = 0.0;
                s.padding_left_kind = LEN_PX; s.padding_left = 0.0;
            } else if kw == KW_INHERIT {
                s.padding_top_kind = parent_style.padding_top_kind; s.padding_top = parent_style.padding_top;
                s.padding_right_kind = parent_style.padding_right_kind; s.padding_right = parent_style.padding_right;
                s.padding_bottom_kind = parent_style.padding_bottom_kind; s.padding_bottom = parent_style.padding_bottom;
                s.padding_left_kind = parent_style.padding_left_kind; s.padding_left = parent_style.padding_left;
            } else {
                var tk: u8 = s.padding_top_kind; var tv: f32 = s.padding_top;
                var rk: u8 = s.padding_right_kind; var rv: f32 = s.padding_right;
                var bk: u8 = s.padding_bottom_kind; var bv: f32 = s.padding_bottom;
                var lk: u8 = s.padding_left_kind; var lv: f32 = s.padding_left;
                apply_box_shorthand(exp_toks, b, em_px, rem_px, false, false, tk, tv, rk, rv, bk, bv, lk, lv);
                if !win[PROP_PADDING_TOP].has || decl_beats(win[PROP_PADDING_TOP], win[PROP_PADDING].layer, win[PROP_PADDING].spec_a, win[PROP_PADDING].spec_b, win[PROP_PADDING].spec_c, win[PROP_PADDING].order) {
                    s.padding_top_kind = tk; s.padding_top = tv;
                }
                if !win[PROP_PADDING_RIGHT].has || decl_beats(win[PROP_PADDING_RIGHT], win[PROP_PADDING].layer, win[PROP_PADDING].spec_a, win[PROP_PADDING].spec_b, win[PROP_PADDING].spec_c, win[PROP_PADDING].order) {
                    s.padding_right_kind = rk; s.padding_right = rv;
                }
                if !win[PROP_PADDING_BOTTOM].has || decl_beats(win[PROP_PADDING_BOTTOM], win[PROP_PADDING].layer, win[PROP_PADDING].spec_a, win[PROP_PADDING].spec_b, win[PROP_PADDING].spec_c, win[PROP_PADDING].order) {
                    s.padding_bottom_kind = bk; s.padding_bottom = bv;
                }
                if !win[PROP_PADDING_LEFT].has || decl_beats(win[PROP_PADDING_LEFT], win[PROP_PADDING].layer, win[PROP_PADDING].spec_a, win[PROP_PADDING].spec_b, win[PROP_PADDING].spec_c, win[PROP_PADDING].order) {
                    s.padding_left_kind = lk; s.padding_left = lv;
                }
            }
        }
    }
    let p_props: u16[4] = [PROP_PADDING_TOP, PROP_PADDING_RIGHT, PROP_PADDING_BOTTOM, PROP_PADDING_LEFT];
    for side in 4 {
        let pp = p_props[side];
        if win[pp].has {
            let lh_wins = !win[PROP_PADDING].has ||
                decl_beats(win[PROP_PADDING], win[pp].layer, win[pp].spec_a, win[pp].spec_b, win[pp].spec_c, win[pp].order);
            if lh_wins {
                let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[pp], exp_toks);
                if ok {
                    let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
                    let kw = check_css_wide_kw(exp_toks, b);
                    var k = LEN_PX; var v: f32 = 0.0; var valid = false;
                    if kw == KW_INITIAL || kw == KW_UNSET { k = LEN_PX; v = 0.0; valid = true; }
                    else if kw == KW_INHERIT {
                        if side == 0 { k = parent_style.padding_top_kind; v = parent_style.padding_top; }
                        else if side == 1 { k = parent_style.padding_right_kind; v = parent_style.padding_right; }
                        else if side == 2 { k = parent_style.padding_bottom_kind; v = parent_style.padding_bottom; }
                        else { k = parent_style.padding_left_kind; v = parent_style.padding_left; }
                        valid = true;
                    } else {
                        let lk, lv, ok_l = parse_single_length(exp_toks, b, em_px, rem_px, false, false);
                        k = lk; v = lv; valid = ok_l;
                    }
                    if valid {
                        if side == 0 { s.padding_top_kind = k; s.padding_top = v; }
                        else if side == 1 { s.padding_right_kind = k; s.padding_right = v; }
                        else if side == 2 { s.padding_bottom_kind = k; s.padding_bottom = v; }
                        else { s.padding_left_kind = k; s.padding_left = v; }
                    }
                }
            }
        }
    }

    // 18. Borders (shorthands + longhands)
    var bw: f32[4] = [3.0, 3.0, 3.0, 3.0];
    var bst: u8[4] = [BS_NONE, BS_NONE, BS_NONE, BS_NONE];
    var bcol: u32[4] = [s.color, s.color, s.color, s.color];
    var dummy_cur = false;

    if win[PROP_BORDER].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_BORDER], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            var w: f32 = 3.0; var st: u8 = BS_NONE; var col: u32 = s.color;
            apply_border_side(exp_toks, b, em_px, rem_px, s.color, w, st, col, dummy_cur);
            for side in 4 { bw[side] = w; bst[side] = st; bcol[side] = col; }
        }
    }
    if win[PROP_BORDER_WIDTH].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_BORDER_WIDTH], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            var ws: f32[4] = [0.0; 4];
            var n: i64 = 0;
            for i in exp_toks.len {
                match exp_toks[i].kind {
                    Whitespace => {},
                    _ => {
                        if n < 4 {
                            let v, ok_w = parse_border_width_tok(exp_toks[i], b, em_px, rem_px);
                            if ok_w { ws[n] = v; n++; }
                        }
                    },
                }
            }
            if n == 1 { bw[0] = ws[0]; bw[1] = ws[0]; bw[2] = ws[0]; bw[3] = ws[0]; }
            else if n == 2 { bw[0] = ws[0]; bw[2] = ws[0]; bw[1] = ws[1]; bw[3] = ws[1]; }
            else if n == 3 { bw[0] = ws[0]; bw[1] = ws[1]; bw[3] = ws[1]; bw[2] = ws[2]; }
            else if n == 4 { bw[0] = ws[0]; bw[1] = ws[1]; bw[2] = ws[2]; bw[3] = ws[3]; }
        }
    }
    if win[PROP_BORDER_STYLE].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_BORDER_STYLE], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            var sts: u8[4] = [0; 4];
            var n: i64 = 0;
            for i in exp_toks.len {
                match exp_toks[i].kind {
                    Ident => {
                        if n < 4 {
                            let v, ok_s = parse_border_style_str(css::span_slice(b, exp_toks[i].val));
                            if ok_s { sts[n] = v; n++; }
                        }
                    },
                    _ => {},
                }
            }
            if n == 1 { bst[0] = sts[0]; bst[1] = sts[0]; bst[2] = sts[0]; bst[3] = sts[0]; }
            else if n == 2 { bst[0] = sts[0]; bst[2] = sts[0]; bst[1] = sts[1]; bst[3] = sts[1]; }
            else if n == 3 { bst[0] = sts[0]; bst[1] = sts[1]; bst[3] = sts[1]; bst[2] = sts[2]; }
            else if n == 4 { bst[0] = sts[0]; bst[1] = sts[1]; bst[2] = sts[2]; bst[3] = sts[3]; }
        }
    }
    if win[PROP_BORDER_COLOR].has {
        let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[PROP_BORDER_COLOR], exp_toks);
        if ok {
            let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
            let cv = colors::parse_color_tokens(exp_toks, b);
            if cv.valid {
                let c = if cv.is_current { s.color } else { cv.rgba };
                for side in 4 { bcol[side] = c; }
            }
        }
    }
    let bs_sh: u16[4] = [PROP_BORDER_TOP, PROP_BORDER_RIGHT, PROP_BORDER_BOTTOM, PROP_BORDER_LEFT];
    let bw_lh: u16[4] = [PROP_BORDER_TOP_WIDTH, PROP_BORDER_RIGHT_WIDTH, PROP_BORDER_BOTTOM_WIDTH, PROP_BORDER_LEFT_WIDTH];
    let bs_lh: u16[4] = [PROP_BORDER_TOP_STYLE, PROP_BORDER_RIGHT_STYLE, PROP_BORDER_BOTTOM_STYLE, PROP_BORDER_LEFT_STYLE];
    let bc_lh: u16[4] = [PROP_BORDER_TOP_COLOR, PROP_BORDER_RIGHT_COLOR, PROP_BORDER_BOTTOM_COLOR, PROP_BORDER_LEFT_COLOR];
    for side in 4 {
        if win[bs_sh[side]].has {
            let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[bs_sh[side]], exp_toks);
            if ok {
                let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
                var w = bw[side]; var st = bst[side]; var col = bcol[side];
                apply_border_side(exp_toks, b, em_px, rem_px, s.color, w, st, col, dummy_cur);
                bw[side] = w; bst[side] = st; bcol[side] = col;
            }
        }
        if win[bw_lh[side]].has {
            let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[bw_lh[side]], exp_toks);
            if ok {
                let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
                let fi = first_non_ws(exp_toks);
                if fi >= 0 {
                    let v, ok_w = parse_border_width_tok(exp_toks[fi], b, em_px, rem_px);
                    if ok_w { bw[side] = v; }
                }
            }
        }
        if win[bs_lh[side]].has {
            let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[bs_lh[side]], exp_toks);
            if ok {
                let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
                let id, ok_id = single_ident(exp_toks, b);
                if ok_id {
                    let v, ok_s = parse_border_style_str(id);
                    if ok_s { bst[side] = v; }
                }
            }
        }
        if win[bc_lh[side]].has {
            let ok, use_eng = get_toks(eng, my_scope, inline_toks, inline_buf, win[bc_lh[side]], exp_toks);
            if ok {
                let b: const u8[:] = if use_eng { eng.buf[..] } else { inline_buf[..] };
                let cv = colors::parse_color_tokens(exp_toks, b);
                if cv.valid { bcol[side] = if cv.is_current { s.color } else { cv.rgba }; }
            }
        }
        // CSS spec: computed border-*-width is 0px when border-*-style is none or hidden
        if bst[side] == BS_NONE || bst[side] == BS_HIDDEN { bw[side] = 0.0; }
    }
    s.border_top_width = bw[0]; s.border_right_width = bw[1]; s.border_bottom_width = bw[2]; s.border_left_width = bw[3];
    s.border_top_style = bst[0]; s.border_right_style = bst[1]; s.border_bottom_style = bst[2]; s.border_left_style = bst[3];
    s.border_top_color = bcol[0]; s.border_right_color = bcol[1]; s.border_bottom_color = bcol[2]; s.border_left_color = bcol[3];

    if prof.enabled { prof.cascade_resolve_ns += clock_ns() - tc0; }
    return s, my_scope;
}

// --- Extract <style> elements & compute styles for whole Document -----------

recursive fn collect_style_elements(doc: dom::Document&, nid: u32, out: u8[>..]&) {
    let nd = doc.nodes[nid];
    if nd.kind == dom::KIND_ELEMENT {
        let tag = dom::interned_str(doc, nd.tag);
        if css::eq_ascii_ci(tag, "style") {
            var c = nd.first_child;
            while c != dom::NONE {
                if doc.nodes[c].kind == dom::KIND_TEXT {
                    out.append(dom::node_text(doc, c));
                }
                c = doc.nodes[c].next_sibling;
            }
            out.push('\n');
            return;
        }
    }
    var c = nd.first_child;
    while c != dom::NONE {
        collect_style_elements(doc, c, out);
        c = doc.nodes[c].next_sibling;
    }
}

recursive fn style_subtree(
    eng: StyleEngine&,
    sels: selector::SelectorPool&,
    table: StyleTable&,
    doc: dom::Document&,
    didx: selector::DomIndex&,
    nid: u32,
    parent_style: ComputedStyle,
    parent_scope: u32,
    root_fs: f64&,
    matched_buf: MatchedRule[>..]&,
    elem_count: i64&,
    prof: StyleProfile&
) {
    let nd = doc.nodes[nid];
    var my_style = parent_style;
    var my_scope = parent_scope;

    if nd.kind == dom::KIND_ELEMENT {
        elem_count++;
        let resolved, scope = resolve_elem_style(eng, sels, table, doc, didx, nid, parent_style, parent_scope, root_fs, matched_buf, prof);
        my_style = resolved;
        my_scope = scope;
        if root_fs == 0.0 {
            let p = nd.parent;
            if p != dom::NONE && doc.nodes[p].kind == dom::KIND_DOCUMENT {
                root_fs = my_style.font_size;
            }
        }
        let ti0 = if prof.enabled { clock_ns() } else { 0 };
        let sid = intern_style(table, my_style);
        if prof.enabled { prof.intern_style_ns += clock_ns() - ti0; }
        doc.nodes[nid].style = sid;
    }

    var c = nd.first_child;
    while c != dom::NONE {
        style_subtree(eng, sels, table, doc, didx, c, my_style, my_scope, root_fs, matched_buf, elem_count, prof);
        c = doc.nodes[c].next_sibling;
    }
}

fn compute_styles_profiled(doc: dom::Document&, extra_css: const u8[:], table: StyleTable&, prof: StyleProfile&) -> i64 {
    init_table(table);
    var eng = StyleEngine {};
    var sels = selector::SelectorPool {};
    init_engine(eng);

    let tp0 = if prof.enabled { clock_ns() } else { 0 };
    add_stylesheet(eng, sels, UA_CSS, ORIGIN_UA);
    if extra_css.len > 0 {
        add_stylesheet(eng, sels, extra_css, ORIGIN_AUTHOR);
    }
    var inline_sheets: u8[>..] = [];
    collect_style_elements(doc, doc.root_dense, inline_sheets);
    if inline_sheets.len > 0 {
        add_stylesheet(eng, sels, inline_sheets, ORIGIN_AUTHOR);
    }
    if prof.enabled {
        prof.css_parse_ns = clock_ns() - tp0;
        prof.total_rules = eng.rules.len;
        prof.univ_rules = eng.univ_rules.len;
    }

    let td0 = if prof.enabled { clock_ns() } else { 0 };
    var didx = selector::DomIndex {};
    selector::build_dom_index(doc, didx);
    if prof.enabled { prof.dom_index_ns = clock_ns() - td0; }

    var matched_buf: MatchedRule[>..] = [];
    var root_fs: f64 = 0.0;
    var elem_count: i64 = 0;
    style_subtree(eng, sels, table, doc, didx, doc.root_dense, initial_style(), 0, root_fs, matched_buf, elem_count, prof);
    return elem_count;
}

// Compute styles for all elements in `doc` (UA stylesheet + extra_css + inline <style> tags).
// Returns total number of styled elements.
fn compute_styles(doc: dom::Document&, extra_css: const u8[:], table: StyleTable&) -> i64 {
    var prof = default<StyleProfile>();
    return compute_styles_profiled(doc, extra_css, table, prof);
}
