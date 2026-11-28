// Simplified HTML tree builder for M0 (loads tokenizer output into indexed DOM).
//
// Omitted WHATWG HTML5 tree construction rules (to be added in M1+):
//   - Insertion modes (initial, before html, before head, in head, in body, in table, in select, in frameset, in template, etc.)
//   - Implicit start/end tags (auto-creating <html>, <head>, <body>, <tbody>; auto-closing <p>, <li>, <dt>, <dd>, <td>, <tr>, <option>)
//   - Active formatting elements list & Adoption Agency Algorithm (AAA) for misnested formatting tags (e.g. <b><i></b></i>)
//   - Foster parenting (non-table content inside <table>)
//   - Tokenizer state switching driven by tree builder (RCDATA/RAWTEXT/ScriptData for <title>, <textarea>, <style>, <script>, <xmp>, <plaintext>)
//   - Foreign content namespaces (SVG and MathML namespaces, tag/attr case adjustments, CDATA)
//   - Document quirks mode detection from DOCTYPE
//   - Script execution & document.write() re-entrancy

namespace builder;

import std;
import html;
import .dom;

fn is_void_element(tag: const u8[:]) -> bool {
    if tag == "area" || tag == "base" || tag == "br" || tag == "col" ||
       tag == "embed" || tag == "hr" || tag == "img" || tag == "input" ||
       tag == "link" || tag == "meta" || tag == "param" || tag == "source" ||
       tag == "track" || tag == "wbr" {
        return true;
    }
    return false;
}

fn is_non_text_element(tag: const u8[:]) -> bool {
    tag == "script" || tag == "style" || tag == "noscript" || tag == "template"
}

fn build_document(input: const u8[:], doc: dom::Document&) {
    dom::init(doc);

    var tokens: html::Token[>..] = [];
    var attrs: html::Attr[>..] = [];
    var text: u8[>..] = [];
    html::tokenize(input, html::State.Data, "", false, tokens, attrs, text);

    var stack: dom::Handle[>..<] = [];
    var stack_tags: u16[>..<] = [];
    stack.push(doc.root_handle);
    stack_tags.push(0);

    for ti in tokens.len {
        let tok = tokens[ti];
        let parent_h = stack[stack.len - 1];

        match tok.kind {
            Doctype => {
                let dname = if html::is_null(tok.name) { "" } else { html::span_slice(text, tok.name) };
                let h = dom::create_doctype(doc, dname);
                dom::append_child(doc, parent_h, h);
            },
            Comment => {
                let data = html::span_slice(text, tok.name);
                let h = dom::create_comment(doc, data);
                dom::append_child(doc, parent_h, h);
            },
            Character => {
                let data = html::span_slice(text, tok.name);
                if data.len > 0 {
                    let h = dom::create_text(doc, data);
                    dom::append_child(doc, parent_h, h);
                }
            },
            StartTag => {
                let tname = html::span_slice(text, tok.name);
                let h = dom::create_element(doc, tname);
                if tok.attr_len > 0 {
                    let astart = doc.attrs.len as! u32;
                    let src_start: i64 = tok.attr_start;
                    for ai in src_start..src_start + tok.attr_len {
                        let aname = html::span_slice(text, attrs[ai].name);
                        let aval = html::span_slice(text, attrs[ai].value);
                        dom::push_attr(doc, aname, aval);
                    }
                    dom::set_element_attrs(doc, h, astart, tok.attr_len);
                }
                dom::append_child(doc, parent_h, h);
                if !tok.flag && !is_void_element(tname) {
                    let idx = dom::resolve(doc, h);
                    stack.push(h);
                    stack_tags.push(doc.nodes[idx].tag);
                }
            },
            EndTag => {
                let tname = html::span_slice(text, tok.name);
                let tid = dom::intern(doc, tname) as! u16;
                var found: i64 = -1;
                var i = stack.len - 1;
                while i >= 1 {
                    if stack_tags[i] == tid {
                        found = i;
                        break;
                    }
                    i--;
                }
                if found >= 1 {
                    while stack.len > found {
                        stack.pop();
                        stack_tags.pop();
                    }
                }
            },
            _ => {},
        }
    }
}

// --- Tree & Text printing (for M0 CLI) --------------------------------------

fn indent_str(out: u8[>..]&, depth: i64) {
    for i in depth { out.append("  "); }
}

fn is_all_ws(s: const u8[:]) -> bool {
    for c in s {
        if c != ' ' && c != '\t' && c != '\n' && c != '\r' && c != 0x0C {
            return false;
        }
    }
    return true;
}

fn append_escaped_preview(out: u8[>..]&, s: const u8[:]) {
    for c in s {
        if c == '\n' { out.append("\\n"); }
        else if c == '\r' { out.append("\\r"); }
        else if c == '\t' { out.append("\\t"); }
        else { out.push(c); }
    }
}

recursive fn format_tree_node(doc: dom::Document&, idx: u32, depth: i64, out: u8[>..]&) {
    let n = doc.nodes[idx];
    if n.kind == dom::KIND_DEAD { return; }

    indent_str(out, depth);
    if n.kind == dom::KIND_DOCUMENT {
        out.append("#document\n");
    } else if n.kind == dom::KIND_DOCTYPE {
        out.append("<!DOCTYPE ");
        out.append(dom::node_text(doc, idx));
        out.append(">\n");
    } else if n.kind == dom::KIND_COMMENT {
        out.append("<!--");
        append_escaped_preview(out, dom::node_text(doc, idx));
        out.append("-->\n");
    } else if n.kind == dom::KIND_TEXT {
        out.push('"');
        append_escaped_preview(out, dom::node_text(doc, idx));
        out.append("\"\n");
    } else if n.kind == dom::KIND_ELEMENT {
        out.push('<');
        out.append(dom::interned_str(doc, n.tag));
        let astart: i64 = n.data;
        for k in n.aux {
            let a = doc.attrs[astart + k];
            out.push(' ');
            out.append(dom::interned_str(doc, a.name_id));
            out.append("=\"");
            append_escaped_preview(out, dom::attr_value(doc, a));
            out.push('"');
        }
        out.append(">\n");
    }

    var ch = n.first_child;
    while ch != dom::NONE {
        format_tree_node(doc, ch, depth + 1, out);
        ch = doc.nodes[ch].next_sibling;
    }
}

fn format_tree(doc: dom::Document&, out: u8[>..]&) {
    let root = dom::resolve(doc, doc.root_handle);
    if root != dom::NONE {
        format_tree_node(doc, root, 0, out);
    }
}

recursive fn extract_text_node(doc: dom::Document&, idx: u32, out: u8[>..]&) {
    let n = doc.nodes[idx];
    if n.kind == dom::KIND_DEAD { return; }
    if n.kind == dom::KIND_ELEMENT {
        let tag = dom::interned_str(doc, n.tag);
        if is_non_text_element(tag) { return; }
    } else if n.kind == dom::KIND_TEXT {
        let t = dom::node_text(doc, idx);
        if !is_all_ws(t) {
            if out.len > 0 && out[out.len - 1] != '\n' { out.push('\n'); }
            out.append(trim(t));
        }
        return;
    }
    var ch = n.first_child;
    while ch != dom::NONE {
        extract_text_node(doc, ch, out);
        ch = doc.nodes[ch].next_sibling;
    }
}

fn extract_text(doc: dom::Document&, out: u8[>..]&) {
    let root = dom::resolve(doc, doc.root_handle);
    if root != dom::NONE {
        extract_text_node(doc, root, out);
    }
}
