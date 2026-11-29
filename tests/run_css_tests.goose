// css-parsing-tests runner for Quill's CSS Syntax Level 3 tokenizer, parser, and An+B parser.

import std;
import os;
import json;
import css from "../core/css";

fn json_str_eq(n: json::Node?, s: const u8[:]) -> bool {
    let v, ok = json::as_string(n);
    return ok && v == s;
}

fn json_num_eq(n: json::Node?, expected: f64) -> bool {
    let v, ok = json::as_f64(n);
    if !ok { return false; }
    let d = abs(v - expected);
    if d <= 1e-9 { return true; }
    let scale = max(abs(v), abs(expected));
    return scale > 0.0 && d / scale <= 1e-6;
}

recursive fn match_cv_list(ss: css::Stylesheet&, first_child: u32, jarr: json::Node?) -> bool {
    guard jarr else { return false; }
    match jarr.val { Arr => {}, _ => { return false; } }
    var cn = first_child;
    var jn = jarr.first;
    while cn != css::NONE && jn {
        if !match_node(ss, cn, jn) { return false; }
        cn = ss.nodes[cn].next_sibling;
        jn .= jn.next;
    }
    return cn == css::NONE && !jn;
}

recursive fn match_node(ss: css::Stylesheet&, nid: u32, jn: json::Node&) -> bool {
    let n = ss.nodes[nid];
    match n.kind {
        Token => {
            let tok = ss.tokens[n.tok_idx];
            match tok.kind {
                Whitespace => { return json_str_eq(jn, " "); },
                Colon => { return json_str_eq(jn, ":"); },
                Semicolon => { return json_str_eq(jn, ";"); },
                Comma => { return json_str_eq(jn, ","); },
                Cdo => { return json_str_eq(jn, "<!--"); },
                Cdc => { return json_str_eq(jn, "-->"); },
                IncludeMatch => { return json_str_eq(jn, "~="); },
                DashMatch => { return json_str_eq(jn, "|="); },
                PrefixMatch => { return json_str_eq(jn, "^="); },
                SuffixMatch => { return json_str_eq(jn, "$="); },
                SubstringMatch => { return json_str_eq(jn, "*="); },
                Column => { return json_str_eq(jn, "||"); },
                EofInString => {
                    let e0 = jn.first; guard e0 else { return false; }
                    return json_str_eq(e0, "error") && json_str_eq(e0.next, "eof-in-string");
                },
                EofInUrl => {
                    let e0 = jn.first; guard e0 else { return false; }
                    return json_str_eq(e0, "error") && json_str_eq(e0.next, "eof-in-url");
                },
                Delim => { return json_str_eq(jn, css::span_slice(ss.buf, tok.val)); },
                RBrace => {
                    let e0 = jn.first; guard e0 else { return false; }
                    return json_str_eq(e0, "error") && json_str_eq(e0.next, "}");
                },
                RBracket => {
                    let e0 = jn.first; guard e0 else { return false; }
                    return json_str_eq(e0, "error") && json_str_eq(e0.next, "]");
                },
                RParen => {
                    let e0 = jn.first; guard e0 else { return false; }
                    return json_str_eq(e0, "error") && json_str_eq(e0.next, ")");
                },
                BadString => {
                    let e0 = jn.first; guard e0 else { return false; }
                    return json_str_eq(e0, "error") && json_str_eq(e0.next, "bad-string");
                },
                BadUrl => {
                    let e0 = jn.first; guard e0 else { return false; }
                    return json_str_eq(e0, "error") && json_str_eq(e0.next, "bad-url");
                },
                Ident => {
                    let e0 = jn.first; guard e0 else { return false; }
                    return json_str_eq(e0, "ident") && json_str_eq(e0.next, css::span_slice(ss.buf, tok.val));
                },
                AtKeyword => {
                    let e0 = jn.first; guard e0 else { return false; }
                    return json_str_eq(e0, "at-keyword") && json_str_eq(e0.next, css::span_slice(ss.buf, tok.val));
                },
                String => {
                    let e0 = jn.first; guard e0 else { return false; }
                    return json_str_eq(e0, "string") && json_str_eq(e0.next, css::span_slice(ss.buf, tok.val));
                },
                Url => {
                    let e0 = jn.first; guard e0 else { return false; }
                    return json_str_eq(e0, "url") && json_str_eq(e0.next, css::span_slice(ss.buf, tok.val));
                },
                Hash => {
                    let e0 = jn.first; guard e0 else { return false; }
                    let e1 = e0.next; guard e1 else { return false; }
                    let e2 = e1.next; guard e2 else { return false; }
                    let kind_s = if tok.flag { "id" } else { "unrestricted" };
                    return json_str_eq(e0, "hash") && json_str_eq(e1, css::span_slice(ss.buf, tok.val)) && json_str_eq(e2, kind_s);
                },
                Number => {
                    let e0 = jn.first; guard e0 else { return false; }
                    let e1 = e0.next; guard e1 else { return false; }
                    let e2 = e1.next; guard e2 else { return false; }
                    let e3 = e2.next; guard e3 else { return false; }
                    let ty = if tok.flag { "integer" } else { "number" };
                    return json_str_eq(e0, "number") && json_str_eq(e1, css::span_slice(ss.buf, tok.val)) && json_num_eq(e2, tok.num) && json_str_eq(e3, ty);
                },
                Percentage => {
                    let e0 = jn.first; guard e0 else { return false; }
                    let e1 = e0.next; guard e1 else { return false; }
                    let e2 = e1.next; guard e2 else { return false; }
                    let e3 = e2.next; guard e3 else { return false; }
                    let ty = if tok.flag { "integer" } else { "number" };
                    return json_str_eq(e0, "percentage") && json_str_eq(e1, css::span_slice(ss.buf, tok.val)) && json_num_eq(e2, tok.num) && json_str_eq(e3, ty);
                },
                Dimension => {
                    let e0 = jn.first; guard e0 else { return false; }
                    let e1 = e0.next; guard e1 else { return false; }
                    let e2 = e1.next; guard e2 else { return false; }
                    let e3 = e2.next; guard e3 else { return false; }
                    let e4 = e3.next; guard e4 else { return false; }
                    let ty = if tok.flag { "integer" } else { "number" };
                    return json_str_eq(e0, "dimension") && json_str_eq(e1, css::span_slice(ss.buf, tok.val)) && json_num_eq(e2, tok.num) && json_str_eq(e3, ty) && json_str_eq(e4, css::span_slice(ss.buf, tok.unit));
                },
                _ => { return false; },
            }
        },
        SimpleBlock => {
            let e0 = jn.first; guard e0 else { return false; }
            let open_k = ss.tokens[n.tok_idx].kind;
            let expected_tag = match open_k {
                LBrace => "{}",
                LBracket => "[]",
                LParen => "()",
                _ => "",
            };
            if !json_str_eq(e0, expected_tag) { return false; }
            var cn = n.first_child;
            var cur = e0.next;
            while cn != css::NONE && cur {
                if !match_node(ss, cn, cur) { return false; }
                cn = ss.nodes[cn].next_sibling;
                cur .= cur.next;
            }
            return cn == css::NONE && !cur;
        },
        Function => {
            let e0 = jn.first; guard e0 else { return false; }
            let e1 = e0.next; guard e1 else { return false; }
            if !json_str_eq(e0, "function") { return false; }
            if !json_str_eq(e1, css::span_slice(ss.buf, ss.tokens[n.tok_idx].val)) { return false; }
            var cn = n.first_child;
            var cur = e1.next;
            while cn != css::NONE && cur {
                if !match_node(ss, cn, cur) { return false; }
                cn = ss.nodes[cn].next_sibling;
                cur .= cur.next;
            }
            return cn == css::NONE && !cur;
        },
        QualifiedRule => {
            let e0 = jn.first; guard e0 else { return false; }
            let e1 = e0.next; guard e1 else { return false; }
            let e2 = e1.next; guard e2 else { return false; }
            if !json_str_eq(e0, "qualified rule") { return false; }
            let prelude = n.first_child;
            let blk = ss.nodes[prelude].next_sibling;
            return match_cv_list(ss, ss.nodes[prelude].first_child, e1) &&
                   match_cv_list(ss, ss.nodes[blk].first_child, e2);
        },
        AtRule => {
            let e0 = jn.first; guard e0 else { return false; }
            let e1 = e0.next; guard e1 else { return false; }
            let e2 = e1.next; guard e2 else { return false; }
            let e3 = e2.next; guard e3 else { return false; }
            if !json_str_eq(e0, "at-rule") { return false; }
            if !json_str_eq(e1, css::span_slice(ss.buf, ss.tokens[n.tok_idx].val)) { return false; }
            let prelude = n.first_child;
            if !match_cv_list(ss, ss.nodes[prelude].first_child, e2) { return false; }
            let blk = ss.nodes[prelude].next_sibling;
            if blk == css::NONE {
                match e3.val { Null => { return true; }, _ => { return false; } }
            }
            return match_cv_list(ss, ss.nodes[blk].first_child, e3);
        },
        Declaration => {
            let e0 = jn.first; guard e0 else { return false; }
            let e1 = e0.next; guard e1 else { return false; }
            let e2 = e1.next; guard e2 else { return false; }
            let e3 = e2.next; guard e3 else { return false; }
            if !json_str_eq(e0, "declaration") { return false; }
            if !json_str_eq(e1, css::span_slice(ss.buf, ss.tokens[n.tok_idx].val)) { return false; }
            let vlist = n.first_child;
            if !match_cv_list(ss, ss.nodes[vlist].first_child, e2) { return false; }
            let imp, ok = json::as_bool(e3);
            return ok && imp == n.flag;
        },
        Error => {
            let e0 = jn.first; guard e0 else { return false; }
            return json_str_eq(e0, "error") && json_str_eq(e0.next, "invalid");
        },
        _ => { return false; },
    }
}

recursive fn contains_unicode_range(n: json::Node?) -> bool {
    guard n else { return false; }
    match n.val {
        Str => {
            let s, ok = json::as_string(n);
            return ok && s == "unicode-range";
        },
        Arr => {
            var c = n.first;
            while c {
                if contains_unicode_range(c) { return true; }
                c .= c.next;
            }
            return false;
        },
        _ => { return false; },
    }
}

fn run_pair_suite(dir: const u8[:], fname: const u8[:], mode: const u8[:], verbose: bool) -> i64, i64, i64 {
    var path: u8[>..] = [];
    path.append(dir);
    path.push('/');
    path.append(fname);

    var content: u8[>..] = [];
    guard read_file(path, content) else {
        print("ERROR: cannot read ", path);
        return 0, 0, 0;
    }
    var doc: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(content, doc, decoded);
    guard root else {
        print("ERROR: JSON parse ", fname, ": ", err);
        return 0, 0, 0;
    }

    var passed: i64 = 0;
    var total: i64 = 0;
    var xfail: i64 = 0;
    var shown: i64 = 0;
    var ss = css::Stylesheet {};

    var cur = root.first;
    while cur {
        let inp, ok_in = json::as_string(cur);
        let exp = cur.next;
        guard ok_in && exp else { break; }
        cur .= exp.next;

        if mode == "cv" && contains_unicode_range(exp) {
            xfail++;
            continue;
        }
        total++;

        var ok = false;
        if mode == "cv" {
            css::parse_component_value_list(inp, ss);
            ok = match_cv_list(ss, ss.nodes[ss.root].first_child, exp);
        } else if mode == "ss" {
            css::parse_stylesheet(inp, ss);
            ok = match_cv_list(ss, ss.nodes[ss.root].first_child, exp);
        } else if mode == "rl" {
            css::parse_rule_list(inp, ss);
            ok = match_cv_list(ss, ss.nodes[ss.root].first_child, exp);
        } else if mode == "dl" {
            css::parse_declaration_list(inp, ss);
            ok = match_cv_list(ss, ss.nodes[ss.root].first_child, exp);
        } else if mode == "anb" {
            let a, b, valid = css::parse_an_plus_b(inp);
            match exp.val {
                Null => { ok = !valid; },
                Arr => {
                    if valid {
                        let e0 = exp.first;
                        if e0 {
                            let ea, oka = json::as_i64(e0);
                            let eb, okb = json::as_i64(e0.next);
                            ok = oka && okb && a == ea && b == eb;
                        }
                    }
                },
                _ => { ok = false; },
            }
        }

        if ok {
            passed++;
        } else if verbose && shown < 30 {
            shown++;
            print("  FAIL [", fname, "] input=", inp);
        }
    }

    if xfail > 0 {
        print(fname, ": ", passed, "/", total, " (", xfail, " XFAIL: legacy unicode-range-token)");
    } else {
        print(fname, ": ", passed, "/", total);
    }
    return passed, total, xfail;
}

fn main() {
    let argv = args();
    guard argv.len >= 2 else {
        print("usage: run_css_tests <css-parsing-tests-dir> [--verbose]");
        exit(2);
    }
    let dir = argv[1];
    var verbose = false;
    for i in 2..argv.len {
        if argv[i] == "--verbose" { verbose = true; }
    }

    var p_tot: i64 = 0;
    var n_tot: i64 = 0;
    var x_tot: i64 = 0;

    let p1, n1, x1 = run_pair_suite(dir, "component_value_list.json", "cv", verbose);
    p_tot += p1; n_tot += n1; x_tot += x1;
    let p2, n2, x2 = run_pair_suite(dir, "stylesheet.json", "ss", verbose);
    p_tot += p2; n_tot += n2; x_tot += x2;
    let p3, n3, x3 = run_pair_suite(dir, "rule_list.json", "rl", verbose);
    p_tot += p3; n_tot += n3; x_tot += x3;
    let p4, n4, x4 = run_pair_suite(dir, "declaration_list.json", "dl", verbose);
    p_tot += p4; n_tot += n4; x_tot += x4;
    let p5, n5, x5 = run_pair_suite(dir, "An+B.json", "anb", verbose);
    p_tot += p5; n_tot += n5; x_tot += x5;

    print("---");
    print("CSS SYNTAX TOTAL: ", p_tot, "/", n_tot, " (", x_tot, " XFAIL)");
    if p_tot != n_tot { exit(1); }
}
