// CSS Selectors Level 4: parser, specificity, rightmost-key extraction, and right-to-left matcher.
// Flat contiguous pools in SelectorPool; O(1) sibling/index lookups via DomIndex.

namespace selector;

import std;
import css;
import dom from "../dom";

let NONE: u32 = 0xFFFFFFFF;

enum SimpleKind {
    Type,
    Universal,
    Id,
    Class,
    AttrExists,
    AttrEq,
    AttrIncludes,   // ~=
    AttrDash,       // |=
    AttrPrefix,     // ^=
    AttrSuffix,     // $=
    AttrSubstring,  // *=
    PseudoRoot,
    PseudoFirstChild,
    PseudoLastChild,
    PseudoOnlyChild,
    PseudoEmpty,
    PseudoFirstOfType,
    PseudoLastOfType,
    PseudoOnlyOfType,
    PseudoNthChild,
    PseudoNthLastChild,
    PseudoNthOfType,
    PseudoNthLastOfType,
    PseudoAnyLink,
    PseudoNot,
    PseudoIs,
    PseudoWhere,
    AlwaysFalse,    // :hover, :active, :focus, :visited, ::before, ::after, etc.
}

enum Combinator {
    None,
    Descendant,         // ' '
    Child,              // '>'
    NextSibling,        // '+'
    SubsequentSibling,  // '~'
}

enum KeyKind {
    Universal,
    Tag,
    Class,
    Id,
}

struct SimpleSel {
    kind: SimpleKind,
    name: css::Span,     // tag / id / class / attr name
    val: css::Span,      // attr value
    sub_start: u32,      // for :not / :is / :where -> index into complexes[]
    sub_len: u32,
    anb_a: i32,          // for :nth-*
    anb_b: i32,
    flag: bool,          // attr case-insensitive ('i')
}

struct CompoundSel {
    simple_start: u32,
    simple_len: u32,
    comb_to_prev: Combinator, // combinator between previous compound (left) and this one
}

struct ComplexSel {
    comp_start: u32,
    comp_len: u32,
    spec_a: u16,
    spec_b: u16,
    spec_c: u16,
    key_kind: KeyKind,
    key_hash: u32,
}

root struct SelectorPool {
    buf: u8[>..] = [],
    simples: SimpleSel[>..] = [],
    compounds: CompoundSel[>..] = [],
    complexes: ComplexSel[>..] = [],
    // Stack-disciplined scratch buffers for recursive selector parsing (satisfies Goose §7.8)
    tmp_simples: SimpleSel[>..] = [],
    tmp_compounds: CompoundSel[>..] = [],
    tmp_complexes: ComplexSel[>..] = [],
}

// Precomputed O(1) element-sibling navigation for fast RTL matching on large DOMs.
root struct DomIndex {
    prev_elem: u32[>..] = [],
    next_elem: u32[>..] = [],
    elem_pos: u32[>..] = [],      // 1-based element index among parent's element children
    elem_total: u32[>..] = [],    // total element children of parent
}

fn build_dom_index(doc: dom::Document&, idx: DomIndex&) {
    let n = doc.nodes.len;
    idx.prev_elem.clear();
    idx.next_elem.clear();
    idx.elem_pos.clear();
    idx.elem_total.clear();
    for _ in n {
        idx.prev_elem.push(NONE);
        idx.next_elem.push(NONE);
        idx.elem_pos.push(0);
        idx.elem_total.push(0);
    }
    for i in n {
        let nd = doc.nodes[i];
        if nd.kind == dom::KIND_DEAD { continue; }
        var cur = nd.first_child;
        var prev: u32 = NONE;
        var count: u32 = 0;
        while cur != NONE {
            if doc.nodes[cur].kind == dom::KIND_ELEMENT {
                count++;
                idx.prev_elem[cur] = prev;
                idx.elem_pos[cur] = count;
                if prev != NONE { idx.next_elem[prev] = cur; }
                prev = cur;
            }
            cur = doc.nodes[cur].next_sibling;
        }
        if count > 0 {
            var c2 = nd.first_child;
            while c2 != NONE {
                if doc.nodes[c2].kind == dom::KIND_ELEMENT {
                    idx.elem_total[c2] = count;
                }
                c2 = doc.nodes[c2].next_sibling;
            }
        }
    }
}

fn fnv1a_32(s: const u8[:]) -> u32 {
    var h: u32 = 2166136261;
    for i in s.len {
        h = (h ^ s[i]) * 16777619;
    }
    return h;
}

fn fnv1a_32_lower(s: const u8[:]) -> u32 {
    var h: u32 = 2166136261;
    for i in s.len {
        var c = s[i];
        if c >= 'A' && c <= 'Z' { c = c + 32; }
        h = (h ^ c) * 16777619;
    }
    return h;
}

fn push_str(pool: SelectorPool&, s: const u8[:]) -> css::Span {
    let start = pool.buf.len as! u32;
    pool.buf.append(s);
    return css::Span { start: start, len: s.len as! u32 };
}

fn push_str_lower(pool: SelectorPool&, s: const u8[:]) -> css::Span {
    let start = pool.buf.len as! u32;
    for i in s.len {
        var c = s[i];
        if c >= 'A' && c <= 'Z' { c = c + 32; }
        pool.buf.push(c);
    }
    return css::Span { start: start, len: s.len as! u32 };
}

fn empty_span() -> css::Span { css::Span { start: 0, len: 0 } }

// Flatten an AST node list (e.g. qualified rule prelude) into a flat CssToken slice.
recursive fn flatten_node(ss: css::Stylesheet&, nid: u32, out: css::CssToken[>..]&) {
    let n = ss.nodes[nid];
    match n.kind {
        Token => { out.push(ss.tokens[n.tok_idx]); },
        SimpleBlock => {
            let open_tok = ss.tokens[n.tok_idx];
            out.push(open_tok);
            var c = n.first_child;
            while c != css::NONE {
                flatten_node(ss, c, out);
                c = ss.nodes[c].next_sibling;
            }
            let close_k = match open_tok.kind {
                LBrace => css::TokKind.RBrace,
                LBracket => css::TokKind.RBracket,
                LParen => css::TokKind.RParen,
                _ => css::TokKind.RParen,
            };
            out.push(css::CssToken { kind: close_k, val: empty_span(), unit: empty_span(), num: 0.0, flag: false });
        },
        Function => {
            out.push(ss.tokens[n.tok_idx]);
            var c = n.first_child;
            while c != css::NONE {
                flatten_node(ss, c, out);
                c = ss.nodes[c].next_sibling;
            }
            out.push(css::CssToken { kind: css::TokKind.RParen, val: empty_span(), unit: empty_span(), num: 0.0, flag: false });
        },
        List => {
            var c = n.first_child;
            while c != css::NONE {
                flatten_node(ss, c, out);
                c = ss.nodes[c].next_sibling;
            }
        },
        _ => {},
    }
}

fn skip_ws(toks: const css::CssToken[:], pos: i64&) -> bool {
    var skipped = false;
    while pos < toks.len {
        match toks[pos].kind {
            Whitespace => { pos++; skipped = true; },
            _ => { break; },
        }
    }
    return skipped;
}

fn is_delim(toks: const css::CssToken[:], buf: const u8[:], pos: i64, ch: const u8[:]) -> bool {
    if pos >= toks.len { return false; }
    match toks[pos].kind {
        Delim => { return css::span_slice(buf, toks[pos].val) == ch; },
        _ => { return false; },
    }
}

// Reconstruct raw text of tokens[a..b] for passing to css::parse_an_plus_b
fn serialize_tokens_for_anb(toks: const css::CssToken[:], buf: const u8[:], a: i64, b: i64, out: u8[>..]&) {
    out.clear();
    for i in a..b {
        let tk = toks[i];
        match tk.kind {
            Whitespace => { out.push(' '); },
            Ident => { out.append(css::span_slice(buf, tk.val)); },
            Number => { out.append(css::span_slice(buf, tk.val)); },
            Dimension => {
                out.append(css::span_slice(buf, tk.val));
                out.append(css::span_slice(buf, tk.unit));
            },
            Delim => { out.append(css::span_slice(buf, tk.val)); },
            _ => { out.push('?'); },
        }
    }
}

// Parse a comma-separated selector list from toks[start..end].
// Returns (complex_start, complex_len, ok).
// If forgiving == true (:is / :where), invalid selectors in the list are skipped rather than failing the whole list.
recursive fn parse_selector_list_range(
    pool: SelectorPool&,
    toks: const css::CssToken[:],
    buf: const u8[:],
    start: i64,
    end: i64,
    forgiving: bool
) -> u32, u32, bool {
    let tmp_base = pool.tmp_complexes.len;
    var seg_s = start;
    var depth: i64 = 0;
    var i = start;
    loop {
        let at_end = i >= end;
        var is_comma = false;
        if !at_end {
            match toks[i].kind {
                LParen, LBracket, LBrace, Function => { depth++; },
                RParen, RBracket, RBrace => { if depth > 0 { depth--; } },
                Comma => { if depth == 0 { is_comma = true; } },
                _ => {},
            }
        }
        if at_end || is_comma {
            let csel, ok = parse_complex(pool, toks, buf, seg_s, i);
            if ok {
                pool.tmp_complexes.push(csel);
            } else if !forgiving {
                while pool.tmp_complexes.len > tmp_base { pool.tmp_complexes.pop(); }
                return 0, 0, false;
            }
            if at_end { break; }
            seg_s = i + 1;
        }
        i++;
    }

    let count = pool.tmp_complexes.len - tmp_base;
    if count == 0 && !forgiving { return 0, 0, false; }

    let base = pool.complexes.len as! u32;
    for k in tmp_base..pool.tmp_complexes.len {
        pool.complexes.push(pool.tmp_complexes[k]);
    }
    while pool.tmp_complexes.len > tmp_base { pool.tmp_complexes.pop(); }
    return base, count as! u32, true;
}

recursive fn parse_complex(
    pool: SelectorPool&,
    toks: const css::CssToken[:],
    buf: const u8[:],
    start: i64,
    end: i64
) -> ComplexSel, bool {
    var pos = start;
    skip_ws(toks, pos);
    if pos >= end { return default<ComplexSel>(), false; }

    let comp_base = pool.tmp_compounds.len;
    var next_comb = Combinator.None;
    var spec_a: u16 = 0;
    var spec_b: u16 = 0;
    var spec_c: u16 = 0;

    while pos < end {
        let simp_base = pool.tmp_simples.len;
        var first_in_compound = true;

        fn abort_complex(pool: SelectorPool&, comp_base: i64, simp_base: i64) -> ComplexSel, bool {
            while pool.tmp_simples.len > simp_base { pool.tmp_simples.pop(); }
            while pool.tmp_compounds.len > comp_base { pool.tmp_compounds.pop(); }
            return default<ComplexSel>(), false;
        }

        while pos < end {
            let tk = toks[pos];
            // Check for whitespace or combinator ending this compound
            match tk.kind {
                Whitespace => { break; },
                Delim => {
                    let ds = css::span_slice(buf, tk.val);
                    if ds == ">" || ds == "+" || ds == "~" { break; }
                    if ds == "*" {
                        if !first_in_compound { return abort_complex(pool, comp_base, simp_base); }
                        pool.tmp_simples.push(SimpleSel { kind: SimpleKind.Universal, name: empty_span(), val: empty_span(), sub_start: 0, sub_len: 0, anb_a: 0, anb_b: 0, flag: false });
                        pos++;
                        first_in_compound = false;
                        continue;
                    }
                    if ds == "." {
                        pos++;
                        if pos >= end { return abort_complex(pool, comp_base, simp_base); }
                        match toks[pos].kind {
                            Ident => {
                                let sp = push_str(pool, css::span_slice(buf, toks[pos].val));
                                pool.tmp_simples.push(SimpleSel { kind: SimpleKind.Class, name: sp, val: empty_span(), sub_start: 0, sub_len: 0, anb_a: 0, anb_b: 0, flag: false });
                                spec_b++;
                                pos++;
                                first_in_compound = false;
                                continue;
                            },
                            _ => { return abort_complex(pool, comp_base, simp_base); },
                        }
                    }
                    if ds == "|" {
                        pos++;
                        continue;
                    }
                    return abort_complex(pool, comp_base, simp_base);
                },
                Ident => {
                    if !first_in_compound { return abort_complex(pool, comp_base, simp_base); }
                    if pos + 1 < end && is_delim(toks, buf, pos + 1, "|") {
                        pos += 2;
                        continue;
                    }
                    let sp = push_str_lower(pool, css::span_slice(buf, tk.val));
                    pool.tmp_simples.push(SimpleSel { kind: SimpleKind.Type, name: sp, val: empty_span(), sub_start: 0, sub_len: 0, anb_a: 0, anb_b: 0, flag: false });
                    spec_c++;
                    pos++;
                    first_in_compound = false;
                },
                Hash => {
                    if !tk.flag { return abort_complex(pool, comp_base, simp_base); }
                    let sp = push_str(pool, css::span_slice(buf, tk.val));
                    pool.tmp_simples.push(SimpleSel { kind: SimpleKind.Id, name: sp, val: empty_span(), sub_start: 0, sub_len: 0, anb_a: 0, anb_b: 0, flag: false });
                    spec_a++;
                    pos++;
                    first_in_compound = false;
                },
                LBracket => {
                    pos++;
                    skip_ws(toks, pos);
                    if pos >= end { return abort_complex(pool, comp_base, simp_base); }
                    var attr_name = empty_span();
                    match toks[pos].kind {
                        Ident => {
                            attr_name = push_str_lower(pool, css::span_slice(buf, toks[pos].val));
                            pos++;
                        },
                        _ => { return abort_complex(pool, comp_base, simp_base); },
                    }
                    skip_ws(toks, pos);
                    if pos >= end { return abort_complex(pool, comp_base, simp_base); }
                    var akind = SimpleKind.AttrExists;
                    var attr_val = empty_span();
                    var ci = false;
                    match toks[pos].kind {
                        RBracket => { pos++; },
                        _ => {
                            if is_delim(toks, buf, pos, "=") { akind = SimpleKind.AttrEq; pos++; }
                            else {
                                match toks[pos].kind {
                                    IncludeMatch => { akind = SimpleKind.AttrIncludes; pos++; },
                                    DashMatch => { akind = SimpleKind.AttrDash; pos++; },
                                    PrefixMatch => { akind = SimpleKind.AttrPrefix; pos++; },
                                    SuffixMatch => { akind = SimpleKind.AttrSuffix; pos++; },
                                    SubstringMatch => { akind = SimpleKind.AttrSubstring; pos++; },
                                    _ => { return abort_complex(pool, comp_base, simp_base); },
                                }
                            }
                            skip_ws(toks, pos);
                            if pos >= end { return abort_complex(pool, comp_base, simp_base); }
                            match toks[pos].kind {
                                Ident, String => {
                                    attr_val = push_str(pool, css::span_slice(buf, toks[pos].val));
                                    pos++;
                                },
                                _ => { return abort_complex(pool, comp_base, simp_base); },
                            }
                            skip_ws(toks, pos);
                            if pos < end {
                                match toks[pos].kind {
                                    Ident => {
                                        let fl = css::span_slice(buf, toks[pos].val);
                                        if css::eq_ascii_ci(fl, "i") { ci = true; pos++; skip_ws(toks, pos); }
                                        else if css::eq_ascii_ci(fl, "s") { ci = false; pos++; skip_ws(toks, pos); }
                                    },
                                    _ => {},
                                }
                            }
                            if pos >= end { return abort_complex(pool, comp_base, simp_base); }
                            match toks[pos].kind {
                                RBracket => { pos++; },
                                _ => { return abort_complex(pool, comp_base, simp_base); },
                            }
                        },
                    }
                    pool.tmp_simples.push(SimpleSel { kind: akind, name: attr_name, val: attr_val, sub_start: 0, sub_len: 0, anb_a: 0, anb_b: 0, flag: ci });
                    spec_b++;
                    first_in_compound = false;
                },
                Colon => {
                    pos++;
                    if pos >= end { return abort_complex(pool, comp_base, simp_base); }
                    var is_double = false;
                    match toks[pos].kind {
                        Colon => { is_double = true; pos++; },
                        _ => {},
                    }
                    if pos >= end { return abort_complex(pool, comp_base, simp_base); }
                    if is_double {
                        match toks[pos].kind {
                            Ident => { pos++; },
                            Function => {
                                pos++;
                                var d: i64 = 1;
                                while pos < end && d > 0 {
                                    match toks[pos].kind {
                                        LParen, Function => { d++; },
                                        RParen => { d--; },
                                        _ => {},
                                    }
                                    pos++;
                                }
                            },
                            _ => { return abort_complex(pool, comp_base, simp_base); },
                        }
                        pool.tmp_simples.push(SimpleSel { kind: SimpleKind.AlwaysFalse, name: empty_span(), val: empty_span(), sub_start: 0, sub_len: 0, anb_a: 0, anb_b: 0, flag: false });
                        spec_c++;
                        first_in_compound = false;
                        continue;
                    }
                    match toks[pos].kind {
                        Ident => {
                            let pname = css::span_slice(buf, toks[pos].val);
                            pos++;
                            var pkind = SimpleKind.AlwaysFalse;
                            if css::eq_ascii_ci(pname, "root") { pkind = SimpleKind.PseudoRoot; }
                            else if css::eq_ascii_ci(pname, "first-child") { pkind = SimpleKind.PseudoFirstChild; }
                            else if css::eq_ascii_ci(pname, "last-child") { pkind = SimpleKind.PseudoLastChild; }
                            else if css::eq_ascii_ci(pname, "only-child") { pkind = SimpleKind.PseudoOnlyChild; }
                            else if css::eq_ascii_ci(pname, "empty") { pkind = SimpleKind.PseudoEmpty; }
                            else if css::eq_ascii_ci(pname, "first-of-type") { pkind = SimpleKind.PseudoFirstOfType; }
                            else if css::eq_ascii_ci(pname, "last-of-type") { pkind = SimpleKind.PseudoLastOfType; }
                            else if css::eq_ascii_ci(pname, "only-of-type") { pkind = SimpleKind.PseudoOnlyOfType; }
                            else if css::eq_ascii_ci(pname, "link") || css::eq_ascii_ci(pname, "any-link") || css::eq_ascii_ci(pname, "-webkit-any-link") {
                                pkind = SimpleKind.PseudoAnyLink;
                            } else if css::eq_ascii_ci(pname, "before") || css::eq_ascii_ci(pname, "after") ||
                                      css::eq_ascii_ci(pname, "first-line") || css::eq_ascii_ci(pname, "first-letter") {
                                pkind = SimpleKind.AlwaysFalse;
                            } else if css::eq_ascii_ci(pname, "hover") || css::eq_ascii_ci(pname, "active") ||
                                      css::eq_ascii_ci(pname, "focus") || css::eq_ascii_ci(pname, "focus-visible") ||
                                      css::eq_ascii_ci(pname, "focus-within") || css::eq_ascii_ci(pname, "visited") ||
                                      css::eq_ascii_ci(pname, "target") || css::eq_ascii_ci(pname, "checked") ||
                                      css::eq_ascii_ci(pname, "indeterminate") || css::eq_ascii_ci(pname, "disabled") ||
                                      css::eq_ascii_ci(pname, "enabled") || css::eq_ascii_ci(pname, "read-only") ||
                                      css::eq_ascii_ci(pname, "read-write") || css::eq_ascii_ci(pname, "placeholder-shown") ||
                                      css::eq_ascii_ci(pname, "autofill") || css::eq_ascii_ci(pname, "valid") ||
                                      css::eq_ascii_ci(pname, "invalid") || css::eq_ascii_ci(pname, "required") ||
                                      css::eq_ascii_ci(pname, "optional") || css::eq_ascii_ci(pname, "fullscreen") ||
                                      css::eq_ascii_ci(pname, "popover-open") || css::eq_ascii_ci(pname, "open") {
                                pkind = SimpleKind.AlwaysFalse;
                            } else {
                                return abort_complex(pool, comp_base, simp_base);
                            }
                            pool.tmp_simples.push(SimpleSel { kind: pkind, name: empty_span(), val: empty_span(), sub_start: 0, sub_len: 0, anb_a: 0, anb_b: 0, flag: false });
                            spec_b++;
                            first_in_compound = false;
                        },
                        Function => {
                            let pname = css::span_slice(buf, toks[pos].val);
                            let fn_body_start = pos + 1;
                            pos++;
                            var d: i64 = 1;
                            while pos < end && d > 0 {
                                match toks[pos].kind {
                                    LParen, Function => { d++; },
                                    RParen => { d--; },
                                    _ => {},
                                }
                                pos++;
                            }
                            if d != 0 { return abort_complex(pool, comp_base, simp_base); }
                            let fn_body_end = pos - 1;

                            if css::eq_ascii_ci(pname, "not") || css::eq_ascii_ci(pname, "is") ||
                               css::eq_ascii_ci(pname, "where") || css::eq_ascii_ci(pname, "-webkit-any") {
                                let is_where = css::eq_ascii_ci(pname, "where");
                                let is_not = css::eq_ascii_ci(pname, "not");
                                let forgiving = !is_not;
                                let sub_s, sub_n, sub_ok = parse_selector_list_range(pool, toks, buf, fn_body_start, fn_body_end, forgiving);
                                if !sub_ok { return abort_complex(pool, comp_base, simp_base); }
                                if !is_where {
                                    var ma: u16 = 0; var mb: u16 = 0; var mc: u16 = 0;
                                    for si in sub_n {
                                        let sc = pool.complexes[(sub_s as! i64) + si];
                                        if sc.spec_a > ma || (sc.spec_a == ma && sc.spec_b > mb) ||
                                           (sc.spec_a == ma && sc.spec_b == mb && sc.spec_c > mc) {
                                            ma = sc.spec_a; mb = sc.spec_b; mc = sc.spec_c;
                                        }
                                    }
                                    spec_a += ma; spec_b += mb; spec_c += mc;
                                }
                                let sk = if is_not { SimpleKind.PseudoNot } else if is_where { SimpleKind.PseudoWhere } else { SimpleKind.PseudoIs };
                                pool.tmp_simples.push(SimpleSel { kind: sk, name: empty_span(), val: empty_span(), sub_start: sub_s, sub_len: sub_n, anb_a: 0, anb_b: 0, flag: false });
                                first_in_compound = false;
                            } else if css::eq_ascii_ci(pname, "nth-child") || css::eq_ascii_ci(pname, "nth-last-child") ||
                                      css::eq_ascii_ci(pname, "nth-of-type") || css::eq_ascii_ci(pname, "nth-last-of-type") {
                                var raw_anb: u8[>..] = [];
                                serialize_tokens_for_anb(toks, buf, fn_body_start, fn_body_end, raw_anb);
                                let a, b, ok_anb = css::parse_an_plus_b(raw_anb);
                                if !ok_anb { return abort_complex(pool, comp_base, simp_base); }
                                let sk = if css::eq_ascii_ci(pname, "nth-child") { SimpleKind.PseudoNthChild }
                                    else if css::eq_ascii_ci(pname, "nth-last-child") { SimpleKind.PseudoNthLastChild }
                                    else if css::eq_ascii_ci(pname, "nth-of-type") { SimpleKind.PseudoNthOfType }
                                    else { SimpleKind.PseudoNthLastOfType };
                                pool.tmp_simples.push(SimpleSel { kind: sk, name: empty_span(), val: empty_span(), sub_start: 0, sub_len: 0, anb_a: a as! i32, anb_b: b as! i32, flag: false });
                                spec_b++;
                                first_in_compound = false;
                            } else if css::eq_ascii_ci(pname, "lang") || css::eq_ascii_ci(pname, "dir") || css::eq_ascii_ci(pname, "has") {
                                pool.tmp_simples.push(SimpleSel { kind: SimpleKind.AlwaysFalse, name: empty_span(), val: empty_span(), sub_start: 0, sub_len: 0, anb_a: 0, anb_b: 0, flag: false });
                                spec_b++;
                                first_in_compound = false;
                            } else {
                                return abort_complex(pool, comp_base, simp_base);
                            }
                        },
                        _ => { return abort_complex(pool, comp_base, simp_base); },
                    }
                },
                _ => { return abort_complex(pool, comp_base, simp_base); },
            }
        }

        let scount = pool.tmp_simples.len - simp_base;
        if scount == 0 { return abort_complex(pool, comp_base, simp_base); }
        let s_base = pool.simples.len as! u32;
        for si in simp_base..pool.tmp_simples.len { pool.simples.push(pool.tmp_simples[si]); }
        while pool.tmp_simples.len > simp_base { pool.tmp_simples.pop(); }
        pool.tmp_compounds.push(CompoundSel { simple_start: s_base, simple_len: scount as! u32, comb_to_prev: next_comb });

        let had_ws = skip_ws(toks, pos);
        if pos >= end { break; }

        if is_delim(toks, buf, pos, ">") {
            next_comb = Combinator.Child;
            pos++;
            skip_ws(toks, pos);
            if pos >= end {
                while pool.tmp_compounds.len > comp_base { pool.tmp_compounds.pop(); }
                return default<ComplexSel>(), false;
            }
        } else if is_delim(toks, buf, pos, "+") {
            next_comb = Combinator.NextSibling;
            pos++;
            skip_ws(toks, pos);
            if pos >= end {
                while pool.tmp_compounds.len > comp_base { pool.tmp_compounds.pop(); }
                return default<ComplexSel>(), false;
            }
        } else if is_delim(toks, buf, pos, "~") {
            next_comb = Combinator.SubsequentSibling;
            pos++;
            skip_ws(toks, pos);
            if pos >= end {
                while pool.tmp_compounds.len > comp_base { pool.tmp_compounds.pop(); }
                return default<ComplexSel>(), false;
            }
        } else if had_ws {
            next_comb = Combinator.Descendant;
        } else {
            while pool.tmp_compounds.len > comp_base { pool.tmp_compounds.pop(); }
            return default<ComplexSel>(), false;
        }
    }

    let ccount = pool.tmp_compounds.len - comp_base;
    if ccount == 0 { return default<ComplexSel>(), false; }

    // Extract rightmost compound key for O(1) rule bucketing
    let right = pool.tmp_compounds[pool.tmp_compounds.len - 1];
    var key_kind = KeyKind.Universal;
    var key_hash: u32 = 0;
    for si in right.simple_len {
        let sm = pool.simples[(right.simple_start as! i64) + si];
        match sm.kind {
            Id => {
                key_kind = KeyKind.Id;
                key_hash = fnv1a_32(css::span_slice(pool.buf, sm.name));
                break;
            },
            Class => {
                match key_kind {
                    Id => {},
                    _ => {
                        key_kind = KeyKind.Class;
                        key_hash = fnv1a_32(css::span_slice(pool.buf, sm.name));
                    },
                }
            },
            Type => {
                match key_kind {
                    Universal => {
                        key_kind = KeyKind.Tag;
                        key_hash = fnv1a_32_lower(css::span_slice(pool.buf, sm.name));
                    },
                    _ => {},
                }
            },
            _ => {},
        }
    }

    let c_base = pool.compounds.len as! u32;
    for ci in comp_base..pool.tmp_compounds.len { pool.compounds.push(pool.tmp_compounds[ci]); }
    while pool.tmp_compounds.len > comp_base { pool.tmp_compounds.pop(); }

    return ComplexSel {
        comp_start: c_base,
        comp_len: ccount as! u32,
        spec_a: spec_a,
        spec_b: spec_b,
        spec_c: spec_c,
        key_kind: key_kind,
        key_hash: key_hash,
    }, true;
}

// --- Right-to-Left Selector Matching ----------------------------------------

fn get_attr_value(doc: dom::Document&, elem: u32, name_lower: const u8[:]) -> const u8[:], bool {
    let nd = doc.nodes[elem];
    let astart: i64 = nd.data;
    let alen: i64 = nd.aux;
    for i in alen {
        let a = doc.attrs[astart + i];
        let aname = dom::interned_str(doc, a.name_id);
        if css::eq_ascii_ci(aname, name_lower) {
            let vs: i64 = a.val_start;
            return doc.text_buf[vs..vs + a.val_len], true;
        }
    }
    return "", false;
}

fn eq_str(a: const u8[:], b: const u8[:], ci: bool) -> bool {
    if a.len != b.len { return false; }
    if !ci { return a == b; }
    for i in a.len {
        var ca = a[i];
        var cb = b[i];
        if ca >= 'A' && ca <= 'Z' { ca = ca + 32; }
        if cb >= 'A' && cb <= 'Z' { cb = cb + 32; }
        if ca != cb { return false; }
    }
    return true;
}

fn contains_substr(hay: const u8[:], needle: const u8[:], ci: bool) -> bool {
    if needle.len == 0 { return false; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        if eq_str(hay[i..i + needle.len], needle, ci) { return true; }
    }
    return false;
}

fn has_ws_token(hay: const u8[:], needle: const u8[:], ci: bool) -> bool {
    if needle.len == 0 { return false; }
    var i: i64 = 0;
    while i < hay.len {
        while i < hay.len && (hay[i] == ' ' || hay[i] == '\t' || hay[i] == '\n' || hay[i] == '\r' || hay[i] == 0x0C) { i++; }
        let s = i;
        while i < hay.len && !(hay[i] == ' ' || hay[i] == '\t' || hay[i] == '\n' || hay[i] == '\r' || hay[i] == 0x0C) { i++; }
        if i > s && eq_str(hay[s..i], needle, ci) { return true; }
    }
    return false;
}

fn match_anb(pos_1based: i64, a: i32, b: i32) -> bool {
    let ai = a as! i64;
    let bi = b as! i64;
    if ai == 0 { return pos_1based == bi; }
    let diff = pos_1based - bi;
    if ai > 0 { return diff >= 0 && (diff % ai) == 0; }
    return diff <= 0 && (diff % (-ai)) == 0;
}

fn nth_of_type_pos(doc: dom::Document&, idx: DomIndex&, elem: u32, from_end: bool) -> i64 {
    let tag = doc.nodes[elem].tag;
    var count: i64 = 1;
    var cur = if from_end { idx.next_elem[elem] } else { idx.prev_elem[elem] };
    while cur != NONE {
        if doc.nodes[cur].tag == tag { count++; }
        cur = if from_end { idx.next_elem[cur] } else { idx.prev_elem[cur] };
    }
    return count;
}

recursive fn match_simple(pool: SelectorPool&, doc: dom::Document&, idx: DomIndex&, elem: u32, sm: SimpleSel) -> bool {
    match sm.kind {
        Universal => { return true; },
        Type => {
            let tag = dom::interned_str(doc, doc.nodes[elem].tag);
            return css::eq_ascii_ci(tag, css::span_slice(pool.buf, sm.name));
        },
        Id => {
            let v, ok = get_attr_value(doc, elem, "id");
            return ok && v == css::span_slice(pool.buf, sm.name);
        },
        Class => {
            let v, ok = get_attr_value(doc, elem, "class");
            return ok && has_ws_token(v, css::span_slice(pool.buf, sm.name), false);
        },
        AttrExists => {
            let _, ok = get_attr_value(doc, elem, css::span_slice(pool.buf, sm.name));
            return ok;
        },
        AttrEq => {
            let v, ok = get_attr_value(doc, elem, css::span_slice(pool.buf, sm.name));
            return ok && eq_str(v, css::span_slice(pool.buf, sm.val), sm.flag);
        },
        AttrIncludes => {
            let v, ok = get_attr_value(doc, elem, css::span_slice(pool.buf, sm.name));
            return ok && has_ws_token(v, css::span_slice(pool.buf, sm.val), sm.flag);
        },
        AttrDash => {
            let v, ok = get_attr_value(doc, elem, css::span_slice(pool.buf, sm.name));
            if !ok { return false; }
            let want = css::span_slice(pool.buf, sm.val);
            if eq_str(v, want, sm.flag) { return true; }
            return v.len > want.len && eq_str(v[0..want.len], want, sm.flag) && v[want.len] == '-';
        },
        AttrPrefix => {
            let v, ok = get_attr_value(doc, elem, css::span_slice(pool.buf, sm.name));
            let want = css::span_slice(pool.buf, sm.val);
            return ok && want.len > 0 && v.len >= want.len && eq_str(v[0..want.len], want, sm.flag);
        },
        AttrSuffix => {
            let v, ok = get_attr_value(doc, elem, css::span_slice(pool.buf, sm.name));
            let want = css::span_slice(pool.buf, sm.val);
            return ok && want.len > 0 && v.len >= want.len && eq_str(v[v.len - want.len..], want, sm.flag);
        },
        AttrSubstring => {
            let v, ok = get_attr_value(doc, elem, css::span_slice(pool.buf, sm.name));
            return ok && contains_substr(v, css::span_slice(pool.buf, sm.val), sm.flag);
        },
        PseudoRoot => {
            let p = doc.nodes[elem].parent;
            return p != NONE && doc.nodes[p].kind == dom::KIND_DOCUMENT;
        },
        PseudoFirstChild => { return idx.elem_pos[elem] == 1; },
        PseudoLastChild => { return idx.elem_pos[elem] == idx.elem_total[elem] && idx.elem_total[elem] > 0; },
        PseudoOnlyChild => { return idx.elem_total[elem] == 1; },
        PseudoEmpty => {
            var c = doc.nodes[elem].first_child;
            while c != NONE {
                let k = doc.nodes[c].kind;
                if k == dom::KIND_ELEMENT || k == dom::KIND_TEXT { return false; }
                c = doc.nodes[c].next_sibling;
            }
            return true;
        },
        PseudoFirstOfType => { return nth_of_type_pos(doc, idx, elem, false) == 1; },
        PseudoLastOfType => { return nth_of_type_pos(doc, idx, elem, true) == 1; },
        PseudoOnlyOfType => { return nth_of_type_pos(doc, idx, elem, false) == 1 && nth_of_type_pos(doc, idx, elem, true) == 1; },
        PseudoNthChild => { return match_anb(idx.elem_pos[elem], sm.anb_a, sm.anb_b); },
        PseudoNthLastChild => {
            let from_end: i64 = (idx.elem_total[elem] as! i64) - idx.elem_pos[elem] + 1;
            return match_anb(from_end, sm.anb_a, sm.anb_b);
        },
        PseudoNthOfType => { return match_anb(nth_of_type_pos(doc, idx, elem, false), sm.anb_a, sm.anb_b); },
        PseudoNthLastOfType => { return match_anb(nth_of_type_pos(doc, idx, elem, true), sm.anb_a, sm.anb_b); },
        PseudoAnyLink => {
            let tag = dom::interned_str(doc, doc.nodes[elem].tag);
            if !css::eq_ascii_ci(tag, "a") && !css::eq_ascii_ci(tag, "area") { return false; }
            let _, has_href = get_attr_value(doc, elem, "href");
            return has_href;
        },
        PseudoNot => {
            for i in sm.sub_len {
                if match_complex(pool, doc, idx, elem, pool.complexes[(sm.sub_start as! i64) + i]) {
                    return false;
                }
            }
            return true;
        },
        PseudoIs, PseudoWhere => {
            for i in sm.sub_len {
                if match_complex(pool, doc, idx, elem, pool.complexes[(sm.sub_start as! i64) + i]) {
                    return true;
                }
            }
            return false;
        },
        AlwaysFalse => { return false; },
    }
}

recursive fn match_compound(pool: SelectorPool&, doc: dom::Document&, idx: DomIndex&, elem: u32, comp: CompoundSel) -> bool {
    for i in comp.simple_len {
        if !match_simple(pool, doc, idx, elem, pool.simples[(comp.simple_start as! i64) + i]) {
            return false;
        }
    }
    return true;
}

recursive fn match_complex_at(pool: SelectorPool&, doc: dom::Document&, idx: DomIndex&, elem: u32, csel: ComplexSel, ci: i64) -> bool {
    let comp = pool.compounds[csel.comp_start + ci];
    if !match_compound(pool, doc, idx, elem, comp) { return false; }
    if ci == 0 { return true; }

    match comp.comb_to_prev {
        Child => {
            let p = doc.nodes[elem].parent;
            if p == NONE || doc.nodes[p].kind != dom::KIND_ELEMENT { return false; }
            return match_complex_at(pool, doc, idx, p, csel, ci - 1);
        },
        Descendant => {
            var p = doc.nodes[elem].parent;
            while p != NONE && doc.nodes[p].kind == dom::KIND_ELEMENT {
                if match_complex_at(pool, doc, idx, p, csel, ci - 1) { return true; }
                p = doc.nodes[p].parent;
            }
            return false;
        },
        NextSibling => {
            let prev = idx.prev_elem[elem];
            if prev == NONE { return false; }
            return match_complex_at(pool, doc, idx, prev, csel, ci - 1);
        },
        SubsequentSibling => {
            var prev = idx.prev_elem[elem];
            while prev != NONE {
                if match_complex_at(pool, doc, idx, prev, csel, ci - 1) { return true; }
                prev = idx.prev_elem[prev];
            }
            return false;
        },
        None => { return true; },
    }
}

struct MatchStats {
    candidates_tested: i64,
    candidates_matched: i64,
    rightmost_passed_with_anc: i64, // rightmost compound matched AND selector has ancestor combinator
    ancestor_walk_steps: i64,       // parent hops in Descendant/Child combinators
    ancestor_rejected: i64,         // rightmost passed, ancestor walk failed (Bloom filter target!)
}

recursive fn match_complex_at_stats(pool: SelectorPool&, doc: dom::Document&, idx: DomIndex&, elem: u32, csel: ComplexSel, ci: i64, st: MatchStats&) -> bool {
    let comp = pool.compounds[csel.comp_start + ci];
    if !match_compound(pool, doc, idx, elem, comp) { return false; }
    if ci == 0 { return true; }

    match comp.comb_to_prev {
        Child => {
            let p = doc.nodes[elem].parent;
            st.ancestor_walk_steps++;
            if p == NONE || doc.nodes[p].kind != dom::KIND_ELEMENT { return false; }
            return match_complex_at_stats(pool, doc, idx, p, csel, ci - 1, st);
        },
        Descendant => {
            var p = doc.nodes[elem].parent;
            while p != NONE && doc.nodes[p].kind == dom::KIND_ELEMENT {
                st.ancestor_walk_steps++;
                if match_complex_at_stats(pool, doc, idx, p, csel, ci - 1, st) { return true; }
                p = doc.nodes[p].parent;
            }
            return false;
        },
        NextSibling => {
            let prev = idx.prev_elem[elem];
            if prev == NONE { return false; }
            return match_complex_at_stats(pool, doc, idx, prev, csel, ci - 1, st);
        },
        SubsequentSibling => {
            var prev = idx.prev_elem[elem];
            while prev != NONE {
                if match_complex_at_stats(pool, doc, idx, prev, csel, ci - 1, st) { return true; }
                prev = idx.prev_elem[prev];
            }
            return false;
        },
        None => { return true; },
    }
}

fn match_complex_profiled(pool: SelectorPool&, doc: dom::Document&, idx: DomIndex&, elem: u32, csel: ComplexSel, st: MatchStats&) -> bool {
    st.candidates_tested++;
    if csel.comp_len == 0 { return false; }
    let last_ci = (csel.comp_len as! i64) - 1;
    let right_comp = pool.compounds[csel.comp_start + last_ci];
    if !match_compound(pool, doc, idx, elem, right_comp) { return false; }
    if last_ci == 0 {
        st.candidates_matched++;
        return true;
    }
    var has_anc = false;
    match right_comp.comb_to_prev {
        Descendant, Child => { has_anc = true; },
        _ => {},
    }
    if has_anc { st.rightmost_passed_with_anc++; }
    let ok = match_complex_at_stats(pool, doc, idx, elem, csel, last_ci, st);
    if ok {
        st.candidates_matched++;
    } else if has_anc {
        st.ancestor_rejected++;
    }
    return ok;
}

recursive fn match_complex(pool: SelectorPool&, doc: dom::Document&, idx: DomIndex&, elem: u32, csel: ComplexSel) -> bool {
    if csel.comp_len == 0 { return false; }
    return match_complex_at(pool, doc, idx, elem, csel, (csel.comp_len as! i64) - 1);
}
