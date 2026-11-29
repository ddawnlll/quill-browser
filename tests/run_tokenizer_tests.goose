// html5lib-tests tokenizer suite runner (token correctness; errors array not checked).
// Consumes Quill's streaming zero-copy tokenizer and coalesces adjacent Character chunks.

import std;
import os;
import json;
import html from "../core/html";

let SPAN_NULL: u32 = 0xFFFFFFFF;

struct Span { start: u32, len: u32 }
fn span_null() -> Span { Span { start: 0, len: SPAN_NULL } }
fn is_null(s: Span) -> bool { s.len == SPAN_NULL }

fn span_slice(text: const u8[:], s: Span) -> const u8[:] {
    let a: i64 = s.start;
    return text[a..a + s.len];
}

struct RecAttr { name: Span, value: Span }

struct RecToken {
    kind: html::TokenKind,
    name: Span,
    public_id: Span,
    system_id: Span,
    attr_start: u32,
    attr_len: u32,
    flag: bool,
}

fn push_ref(text: u8[>..]&, input: const u8[:], scratch: const u8[:], r: html::TextRef) -> Span {
    if html::ref_is_null(r) { return span_null(); }
    let s = html::ref_slice(input, scratch, r);
    let start = text.len as! u32;
    text.append(s);
    return Span { start: start, len: s.len as! u32 };
}

fn collect_tokens(
    input: const u8[:],
    st: html::State,
    last_start: const u8[:],
    tokens: RecToken[>..]&,
    attrs: RecAttr[>..]&,
    text: u8[>..]&
) {
    var ctrl = html::StreamControl { state: st, allow_cdata: false };
    html::tokenize_stream(input, ctrl, last_start) { tok, cur_attrs, scratch =>
        match tok.kind {
            Character => {
                let s = html::ref_slice(input, scratch, tok.name);
                if s.len > 0 {
                    var coalesced = false;
                    if tokens.len > 0 {
                        let last .= tokens[tokens.len - 1];
                        match last.kind {
                            Character => {
                                if (last.name.start as i64) + last.name.len == text.len {
                                    text.append(s);
                                    last.name.len += s.len as! u32;
                                    coalesced = true;
                                }
                            },
                            _ => {},
                        }
                    }
                    if !coalesced {
                        let start = text.len as! u32;
                        text.append(s);
                        tokens.push(RecToken {
                            kind: html::TokenKind.Character,
                            name: Span { start: start, len: s.len as! u32 },
                            public_id: span_null(),
                            system_id: span_null(),
                            attr_start: 0,
                            attr_len: 0,
                            flag: false,
                        });
                    }
                }
            },
            StartTag => {
                let ns = push_ref(text, input, scratch, tok.name);
                let astart = attrs.len as! u32;
                for ai in cur_attrs.len {
                    let an = push_ref(text, input, scratch, cur_attrs[ai].name);
                    let av = push_ref(text, input, scratch, cur_attrs[ai].value);
                    attrs.push(RecAttr { name: an, value: av });
                }
                tokens.push(RecToken {
                    kind: html::TokenKind.StartTag,
                    name: ns,
                    public_id: span_null(),
                    system_id: span_null(),
                    attr_start: astart,
                    attr_len: cur_attrs.len as! u32,
                    flag: tok.flag,
                });
            },
            Eof => {},
            _ => {
                let ns = push_ref(text, input, scratch, tok.name);
                let ps = push_ref(text, input, scratch, tok.public_id);
                let ss = push_ref(text, input, scratch, tok.system_id);
                tokens.push(RecToken {
                    kind: tok.kind,
                    name: ns,
                    public_id: ps,
                    system_id: ss,
                    attr_start: 0,
                    attr_len: 0,
                    flag: tok.flag,
                });
            },
        }
    };
}

fn parse_initial_state(name: const u8[:]) -> html::State, bool {
    if name == "Data state" { return html::State.Data, true; }
    if name == "PLAINTEXT state" { return html::State.PLAINTEXT, true; }
    if name == "RCDATA state" { return html::State.RCDATA, true; }
    if name == "RAWTEXT state" { return html::State.RAWTEXT, true; }
    if name == "Script data state" { return html::State.ScriptData, true; }
    if name == "CDATA section state" { return html::State.CDATASection, true; }
    return html::State.Data, false;
}

fn unescape_double(s: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < s.len {
        if s[i] == '\\' && i + 5 < s.len && s[i + 1] == 'u' {
            let h0 = ascii::hex_value(s[i + 2]);
            let h1 = ascii::hex_value(s[i + 3]);
            let h2 = ascii::hex_value(s[i + 4]);
            let h3 = ascii::hex_value(s[i + 5]);
            if h0 >= 0 && h1 >= 0 && h2 >= 0 && h3 >= 0 {
                let cp = ((h0 << 12) | (h1 << 8) | (h2 << 4) | h3) as! i32;
                html::push_cp(out, cp);
                i += 6;
                continue;
            }
        }
        out.push(s[i]);
        i++;
    }
}

fn maybe_unescape(s: const u8[:], double_escaped: bool, out: u8[>..]&) {
    out.clear();
    if double_escaped {
        unescape_double(s, out);
    } else {
        out.append(s);
    }
}

fn is_json_null(n: json::Node?) -> bool {
    guard n else { return true; }
    match n.val {
        Null => { return true; },
        _ => { return false; },
    }
}

fn opt_span_eq(text: const u8[:], sp: Span, jnode: json::Node?, double_escaped: bool, tmp: u8[>..]&) -> bool {
    if is_json_null(jnode) {
        return is_null(sp);
    }
    if is_null(sp) { return false; }
    let s, ok = json::as_string(jnode);
    guard ok else { return false; }
    maybe_unescape(s, double_escaped, tmp);
    return span_slice(text, sp) == tmp;
}

fn token_matches(
    tok: RecToken,
    attrs: RecAttr[:],
    text: const u8[:],
    exp: json::Node&,
    double_escaped: bool,
    tmp1: u8[>..]&,
    tmp2: u8[>..]&
) -> bool {
    let e0 = exp.first;
    guard e0 else { return false; }
    let kind_str, ok0 = json::as_string(e0);
    guard ok0 else { return false; }

    if kind_str == "Character" {
        match tok.kind {
            Character => {},
            _ => { return false; },
        }
        let e1 = e0.next;
        let s, ok1 = json::as_string(e1);
        guard ok1 else { return false; }
        maybe_unescape(s, double_escaped, tmp1);
        return span_slice(text, tok.name) == tmp1;
    }

    if kind_str == "Comment" {
        match tok.kind {
            Comment => {},
            _ => { return false; },
        }
        let e1 = e0.next;
        let s, ok1 = json::as_string(e1);
        guard ok1 else { return false; }
        maybe_unescape(s, double_escaped, tmp1);
        return span_slice(text, tok.name) == tmp1;
    }

    if kind_str == "ProcessingInstruction" {
        match tok.kind {
            ProcessingInstruction => {},
            _ => { return false; },
        }
        let e1 = e0.next;
        guard e1 else { return false; }
        let s1, ok1 = json::as_string(e1);
        guard ok1 else { return false; }
        maybe_unescape(s1, double_escaped, tmp1);
        if span_slice(text, tok.name) != tmp1 { return false; }

        let e2 = e1.next;
        guard e2 else { return false; }
        let s2, ok2 = json::as_string(e2);
        guard ok2 else { return false; }
        maybe_unescape(s2, double_escaped, tmp2);
        return span_slice(text, tok.public_id) == tmp2;
    }

    if kind_str == "EndTag" {
        match tok.kind {
            EndTag => {},
            _ => { return false; },
        }
        let e1 = e0.next;
        let s, ok1 = json::as_string(e1);
        guard ok1 else { return false; }
        maybe_unescape(s, double_escaped, tmp1);
        return span_slice(text, tok.name) == tmp1;
    }

    if kind_str == "StartTag" {
        match tok.kind {
            StartTag => {},
            _ => { return false; },
        }
        let e1 = e0.next;
        guard e1 else { return false; }
        let s, ok1 = json::as_string(e1);
        guard ok1 else { return false; }
        maybe_unescape(s, double_escaped, tmp1);
        if span_slice(text, tok.name) != tmp1 { return false; }

        let e2 = e1.next;
        guard e2 else { return false; }
        var exp_attr_count: i64 = 0;
        var ac = e2.first;
        while ac {
            exp_attr_count++;
            let val_s, okv = json::as_string(ac);
            guard okv else { return false; }
            maybe_unescape(ac.key, double_escaped, tmp1);
            maybe_unescape(val_s, double_escaped, tmp2);
            var found = false;
            let astart: i64 = tok.attr_start;
            let aend = astart + tok.attr_len;
            for ai in astart..aend {
                if span_slice(text, attrs[ai].name) == tmp1 &&
                   span_slice(text, attrs[ai].value) == tmp2 {
                    found = true;
                    break;
                }
            }
            if !found { return false; }
            ac .= ac.next;
        }
        if exp_attr_count != tok.attr_len { return false; }

        var exp_sc = false;
        let e3 = e2.next;
        if e3 {
            let sc_b, oksc = json::as_bool(e3);
            guard oksc else { return false; }
            exp_sc = sc_b;
        }
        return tok.flag == exp_sc;
    }

    if kind_str == "DOCTYPE" {
        match tok.kind {
            Doctype => {},
            _ => { return false; },
        }
        let e1 = e0.next;
        guard e1 else { return false; }
        let e2 = e1.next;
        guard e2 else { return false; }
        let e3 = e2.next;
        guard e3 else { return false; }
        let e4 = e3.next;
        guard e4 else { return false; }

        if !opt_span_eq(text, tok.name, e1, double_escaped, tmp1) { return false; }
        if !opt_span_eq(text, tok.public_id, e2, double_escaped, tmp1) { return false; }
        if !opt_span_eq(text, tok.system_id, e3, double_escaped, tmp1) { return false; }

        let correctness, okc = json::as_bool(e4);
        guard okc else { return false; }
        return tok.flag == !correctness;
    }

    return false;
}

fn check_tokens(
    tokens: RecToken[:],
    attrs: RecAttr[:],
    text: const u8[:],
    exp_arr: json::Node&,
    double_escaped: bool,
    tmp1: u8[>..]&,
    tmp2: u8[>..]&
) -> bool {
    var idx: i64 = 0;
    var cur = exp_arr.first;
    while cur {
        if idx >= tokens.len { return false; }
        if !token_matches(tokens[idx], attrs, text, cur, double_escaped, tmp1, tmp2) {
            return false;
        }
        idx++;
        cur .= cur.next;
    }
    return idx == tokens.len;
}

fn run_file(path: const u8[:], name: const u8[:], verbose: bool) -> i64, i64 {
    var content: u8[>..] = [];
    guard read_file(path, content) else {
        print("ERROR: failed to read ", path);
        return 0, 0;
    }

    var doc: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(content, doc, decoded);
    guard root else {
        print("ERROR: JSON parse failed for ", name, ": ", err);
        return 0, 0;
    }

    let tests_node = json::member(root, "tests");
    guard tests_node else { return 0, 0; }

    var passed: i64 = 0;
    var total: i64 = 0;
    var shown_fails: i64 = 0;

    var input_buf: u8[>..] = [];
    var tmp1: u8[>..] = [];
    var tmp2: u8[>..] = [];
    var tokens: RecToken[>..] = [];
    var attrs: RecAttr[>..] = [];
    var text: u8[>..] = [];

    var tnode = tests_node.first;
    while tnode {
        let desc_s, _ = json::as_string(json::member(tnode, "description"));
        let raw_input, ok_in = json::as_string(json::member(tnode, "input"));
        let out_node = json::member(tnode, "output");
        if !ok_in || !out_node {
            tnode .= tnode.next;
            continue;
        }

        let de_b, de_ok = json::as_bool(json::member(tnode, "doubleEscaped"));
        let double_escaped = de_ok && de_b;

        let lst_s, lst_ok = json::as_string(json::member(tnode, "lastStartTag"));
        let last_start = if lst_ok { lst_s } else { "" };

        maybe_unescape(raw_input, double_escaped, input_buf);

        let states_node = json::member(tnode, "initialStates");
        if states_node {
            var snode = states_node.first;
            while snode {
                let sname, s_ok = json::as_string(snode);
                if s_ok {
                    let st, st_ok = parse_initial_state(sname);
                    if st_ok {
                        total++;
                        tokens.clear();
                        attrs.clear();
                        text.clear();
                        collect_tokens(input_buf, st, last_start, tokens, attrs, text);
                        if check_tokens(tokens, attrs, text, out_node, double_escaped, tmp1, tmp2) {
                            passed++;
                        } else if verbose && shown_fails < 5 {
                            shown_fails++;
                            print("  FAIL [", name, "] (", sname, "): ", desc_s);
                        }
                    }
                }
                snode .= snode.next;
            }
        } else {
            total++;
            tokens.clear();
            attrs.clear();
            text.clear();
            collect_tokens(input_buf, html::State.Data, last_start, tokens, attrs, text);
            if check_tokens(tokens, attrs, text, out_node, double_escaped, tmp1, tmp2) {
                passed++;
            } else if verbose && shown_fails < 5 {
                shown_fails++;
                print("  FAIL [", name, "]: ", desc_s);
            }
        }

        tnode .= tnode.next;
    }

    print(name, ": ", passed, "/", total);
    return passed, total;
}

fn ends_with(s: const u8[:], suf: const u8[:]) -> bool {
    if s.len < suf.len { return false; }
    return s[s.len - suf.len..] == suf;
}

fn main() {
    let argv = args();
    guard argv.len >= 2 else {
        print("usage: run_tokenizer_tests <tokenizer_dir> [--verbose]");
        exit(2);
    }
    let dir = argv[1];
    var verbose = false;
    for i in 2..argv.len {
        if argv[i] == "--verbose" { verbose = true; }
    }

    var listing: u8[>..] = [];
    guard list_dir(dir, listing) else {
        print("ERROR: cannot list ", dir);
        exit(1);
    }

    var total_passed: i64 = 0;
    var total_tests: i64 = 0;
    var path_buf: u8[>..] = [];

    each_split(listing, '\n') {
        if it.len > 0 && ends_with(it, ".test") {
            path_buf.clear();
            path_buf.append(dir);
            path_buf.push('/');
            path_buf.append(it);
            let p, t = run_file(path_buf, it, verbose);
            total_passed += p;
            total_tests += t;
        }
    };

    print("---");
    print("TOTAL: ", total_passed, "/", total_tests);
}
