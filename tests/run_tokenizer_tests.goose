// html5lib-tests tokenizer suite runner for Quill's HTML tokenizer.

import std;
import os;
import json;
import html from "../core/html";

fn parse_initial_state(name: const u8[:]) -> html::State, bool {
    if name == "Data state" { return html::State.Data, true; }
    if name == "PLAINTEXT state" { return html::State.PLAINTEXT, true; }
    if name == "RCDATA state" { return html::State.RCDATA, true; }
    if name == "RAWTEXT state" { return html::State.RAWTEXT, true; }
    if name == "Script data state" { return html::State.ScriptData, true; }
    if name == "CDATA section state" { return html::State.CDATASection, true; }
    return html::State.Data, false;
}

// Unescapes \uHHHH sequences into UTF-8/WTF-8 code points (for doubleEscaped tests).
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

fn opt_span_eq(text: const u8[:], sp: html::Span, jnode: json::Node?, double_escaped: bool, tmp: u8[>..]&) -> bool {
    if is_json_null(jnode) {
        return html::is_null(sp);
    }
    if html::is_null(sp) { return false; }
    let s, ok = json::as_string(jnode);
    guard ok else { return false; }
    maybe_unescape(s, double_escaped, tmp);
    return html::span_slice(text, sp) == tmp;
}

fn token_matches(
    tok: html::Token,
    attrs: html::Attr[:],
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
        return html::span_slice(text, tok.name) == tmp1;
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
        return html::span_slice(text, tok.name) == tmp1;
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
        if html::span_slice(text, tok.name) != tmp1 { return false; }

        let e2 = e1.next;
        guard e2 else { return false; }
        let s2, ok2 = json::as_string(e2);
        guard ok2 else { return false; }
        maybe_unescape(s2, double_escaped, tmp2);
        return html::span_slice(text, tok.public_id) == tmp2;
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
        return html::span_slice(text, tok.name) == tmp1;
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
        if html::span_slice(text, tok.name) != tmp1 { return false; }

        let e2 = e1.next;
        guard e2 else { return false; }
        // Count expected attributes and verify each exists with matching value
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
                if html::span_slice(text, attrs[ai].name) == tmp1 &&
                   html::span_slice(text, attrs[ai].value) == tmp2 {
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
        // correctness == true means force_quirks == false
        return tok.flag == !correctness;
    }

    return false;
}

fn check_tokens(
    tokens: html::Token[:],
    attrs: html::Attr[:],
    text: const u8[:],
    exp_arr: json::Node&,
    double_escaped: bool,
    tmp1: u8[>..]&,
    tmp2: u8[>..]&
) -> bool {
    // Strip trailing EOF token from actual tokens
    var actual_len = tokens.len;
    if actual_len > 0 {
        match tokens[actual_len - 1].kind {
            Eof => { actual_len--; },
            _ => {},
        }
    }

    var idx: i64 = 0;
    var cur = exp_arr.first;
    while cur {
        if idx >= actual_len { return false; }
        if !token_matches(tokens[idx], attrs, text, cur, double_escaped, tmp1, tmp2) {
            return false;
        }
        idx++;
        cur .= cur.next;
    }
    return idx == actual_len;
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
    guard tests_node else {
        // xmlViolation.test uses "xmlViolationTests" (XML Infoset coercion, not standard HTML5)
        return 0, 0;
    }

    var passed: i64 = 0;
    var total: i64 = 0;
    var shown_fails: i64 = 0;

    var input_buf: u8[>..] = [];
    var tmp1: u8[>..] = [];
    var tmp2: u8[>..] = [];
    var tokens: html::Token[>..] = [];
    var attrs: html::Attr[>..] = [];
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
                        html::tokenize(input_buf, st, last_start, false, tokens, attrs, text);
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
            html::tokenize(input_buf, html::State.Data, last_start, false, tokens, attrs, text);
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
