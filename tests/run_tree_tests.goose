// html5lib-tests tree-construction runner for Quill's WHATWG HTML5 tree builder.
// Out-of-scope cases (SVG/MathML foreign content, #script-on, #document-fragment, <template>)
// are explicitly tracked and reported as XFAIL (never silently skipped).

import std;
import os;
import html from "../core/html";
import dom from "../core/dom";
import dom.builder;

fn ends_with(s: const u8[:], suf: const u8[:]) -> bool {
    if s.len < suf.len { return false; }
    return s[s.len - suf.len..] == suf;
}

fn starts_with(s: const u8[:], pre: const u8[:]) -> bool {
    if s.len < pre.len { return false; }
    return s[..pre.len] == pre;
}

fn contains(hay: const u8[:], needle: const u8[:]) -> bool {
    find(hay, needle) >= 0
}

fn cmp_bytes(a: const u8[:], b: const u8[:]) -> i32 {
    let n = if a.len < b.len { a.len } else { b.len };
    for i in n {
        if a[i] < b[i] { return -1; }
        if a[i] > b[i] { return 1; }
    }
    if a.len < b.len { return -1; }
    if a.len > b.len { return 1; }
    return 0;
}

// Serializes DOM into html5lib tree-construction dump format.
recursive fn dump_node(doc: dom::Document&, idx: u32, depth: i64, out: u8[>..]&) {
    let n = doc.nodes[idx];
    if n.kind == dom::KIND_DEAD { return; }

    if n.kind != dom::KIND_DOCUMENT {
        out.append("| ");
        for d in depth { out.append("  "); }
        if n.kind == dom::KIND_DOCTYPE {
            out.append("<!DOCTYPE ");
            out.append(dom::node_text(doc, idx));
            out.append(">\n");
        } else if n.kind == dom::KIND_COMMENT {
            out.append("<!-- ");
            out.append(dom::node_text(doc, idx));
            out.append(" -->\n");
        } else if n.kind == dom::KIND_TEXT {
            out.push('"');
            out.append(dom::node_text(doc, idx));
            out.append("\"\n");
        } else if n.kind == dom::KIND_ELEMENT {
            out.push('<');
            out.append(dom::interned_str(doc, n.tag));
            out.append(">\n");

            // Attributes sorted lexicographically by name
            let alen: i64 = n.aux;
            if alen > 0 {
                let astart: i64 = n.data;
                var order: i64[>..] = [];
                for k in alen { order.push(astart + k); }
                // Insertion sort (alen is small)
                for i in 1..alen {
                    let key = order[i];
                    let key_name = dom::interned_str(doc, doc.attrs[key].name_id);
                    var j = i - 1;
                    while j >= 0 && cmp_bytes(dom::interned_str(doc, doc.attrs[order[j]].name_id), key_name) > 0 {
                        order[j + 1] = order[j];
                        j--;
                    }
                    order[j + 1] = key;
                }
                for i in alen {
                    let a = doc.attrs[order[i]];
                    out.append("| ");
                    for d in depth + 1 { out.append("  "); }
                    out.append(dom::interned_str(doc, a.name_id));
                    out.append("=\"");
                    out.append(dom::attr_value(doc, a));
                    out.append("\"\n");
                }
            }
        }
    }

    let next_depth = if n.kind == dom::KIND_DOCUMENT { 0 } else { depth + 1 };
    var ch = n.first_child;
    while ch != dom::NONE {
        dump_node(doc, ch, next_depth, out);
        ch = doc.nodes[ch].next_sibling;
    }
}

fn dump_html5lib(doc: dom::Document&, out: u8[>..]&) {
    out.clear();
    let root = dom::resolve(doc, doc.root_handle);
    if root != dom::NONE {
        dump_node(doc, root, 0, out);
    }
}

struct Stats {
    passed: i64 = 0,
    failed: i64 = 0,
    xfail_script: i64 = 0,
    xfail_fragment: i64 = 0,
    xfail_foreign: i64 = 0,
    xfail_template: i64 = 0,
}

fn next_line(s: const u8[:], pos: i64) -> const u8[:], i64 {
    var i = pos;
    while i < s.len && s[i] != '\n' { i++; }
    let line = s[pos..i];
    let nxt = if i < s.len { i + 1 } else { i };
    return line, nxt;
}

fn run_dat_file(path: const u8[:], fname: const u8[:], st: Stats&, verbose: bool) {
    var content: u8[>..] = [];
    guard read_file(path, content) else {
        print("ERROR: cannot read ", path);
        return;
    }

    let is_foreign_file = fname == "svg.dat" || fname == "math.dat" ||
                          fname == "foreign-fragment.dat" || fname == "namespace-sensitivity.dat";
    let is_template_file = fname == "template.dat";

    var file_passed: i64 = 0;
    var file_failed: i64 = 0;
    var file_xfail: i64 = 0;
    var shown: i64 = 0;

    var pos: i64 = 0;
    var data_buf: u8[>..] = [];
    var exp_buf: u8[>..] = [];
    var got_buf: u8[>..] = [];
    var doc = dom::Document {};

    while pos < content.len {
        let line, npos = next_line(content, pos);
        pos = npos;
        if line != "#data" { continue; }

        // Read #data until #errors
        data_buf.clear();
        var first_data_line = true;
        while pos < content.len {
            let l, np = next_line(content, pos);
            pos = np;
            if l == "#errors" { break; }
            if !first_data_line { data_buf.push('\n'); }
            data_buf.append(l);
            first_data_line = false;
        }

        // Read #errors, optional #new-errors, #document-fragment, #script-on/#script-off until #document
        var is_script_on = false;
        var is_fragment = false;
        while pos < content.len {
            let l, np = next_line(content, pos);
            pos = np;
            if l == "#document" { break; }
            if l == "#script-on" { is_script_on = true; }
            else if l == "#document-fragment" { is_fragment = true; }
        }

        // Read #document until blank line or next #data or EOF
        exp_buf.clear();
        while pos < content.len {
            let line_start = pos;
            let l, np = next_line(content, pos);
            if l == "#data" {
                pos = line_start;
                break;
            }
            pos = np;
            if l.len == 0 {
                // Blank line separates tests, EXCEPT multiline text nodes inside quotes
                // Check if next line starts with "| " (part of same #document) or "#data" / EOF
                if pos >= content.len { break; }
                let peek_l, _ = next_line(content, pos);
                if peek_l == "#data" || peek_l.len == 0 { break; }
                if starts_with(peek_l, "| ") {
                    exp_buf.push('\n');
                    continue;
                }
                // Continuation of multiline text node
                exp_buf.push('\n');
                continue;
            }
            exp_buf.append(l);
            exp_buf.push('\n');
        }

        // Classify out-of-scope cases as explicit XFAIL
        if is_script_on {
            st.xfail_script++;
            file_xfail++;
            continue;
        }
        if is_fragment {
            st.xfail_fragment++;
            file_xfail++;
            continue;
        }
        if is_foreign_file || contains(exp_buf, "<svg ") || contains(exp_buf, "<math ") {
            st.xfail_foreign++;
            file_xfail++;
            continue;
        }
        if is_template_file || contains(exp_buf, "<template>") || contains(exp_buf, "|   content\n") || contains(exp_buf, "  content\n") {
            st.xfail_template++;
            file_xfail++;
            continue;
        }

        builder::build_document(data_buf, doc);
        dump_html5lib(doc, got_buf);

        if got_buf == exp_buf {
            st.passed++;
            file_passed++;
        } else {
            st.failed++;
            file_failed++;
            if verbose && shown < 3 {
                shown++;
                print("  FAIL [", fname, "] input=", data_buf);
                print("    EXP:\n", exp_buf, "    GOT:\n", got_buf);
            }
        }
    }

    if file_passed + file_failed > 0 || file_xfail > 0 {
        print(fname, ": ", file_passed, "/", file_passed + file_failed, " (xfail=", file_xfail, ")");
    }
}

fn main() {
    let argv = args();
    guard argv.len >= 2 else {
        print("usage: run_tree_tests <tree-construction-dir> [--verbose]");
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

    var st = Stats {};
    var path_buf: u8[>..] = [];

    each_split(listing, '\n') {
        if it.len > 0 && ends_with(it, ".dat") {
            path_buf.clear();
            path_buf.append(dir);
            path_buf.push('/');
            path_buf.append(it);
            run_dat_file(path_buf, it, st, verbose);
        }
    };

    let in_scope = st.passed + st.failed;
    let total_xfail = st.xfail_script + st.xfail_fragment + st.xfail_foreign + st.xfail_template;
    let grand_total = in_scope + total_xfail;

    print("---");
    print("IN-SCOPE: ", st.passed, "/", in_scope, " (failed=", st.failed, ")");
    print("XFAIL:    ", total_xfail,
          " (script-on=", st.xfail_script,
          ", fragment=", st.xfail_fragment,
          ", svg/math=", st.xfail_foreign,
          ", template=", st.xfail_template, ")");
    print("TOTAL:    ", grand_total);
}
