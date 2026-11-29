// Quill M0 CLI: read HTML from disk, tokenize in Goose, load into indexed DOM,
// print indented tree, visible text, node count, and DOM memory usage.

import std;
import os;
import html from "./html";
import .dom.dom;
import .dom.builder;

fn main() {
    let argv = args();
    guard argv.len >= 2 else {
        print("usage: quill <file.html>");
        exit(2);
    }

    let path = argv[1];
    var doc = dom::Document {};
    guard read_file(path, doc.source_buf) else {
        print("quill: cannot read file: ", path);
        exit(1);
    }

    let t0 = clock_ns();
    builder::build_from_source(doc);
    let dt_ms = ((clock_ns() - t0) as f64) / 1000000.0;

    var tree_out: u8[>..] = [];
    builder::format_tree(doc, tree_out);

    var text_out: u8[>..] = [];
    builder::extract_text(doc, text_out);

    print("=== DOM TREE ===");
    write_stdout(tree_out);

    print("=== TEXT ===");
    write_stdout(text_out);
    if text_out.len > 0 && text_out[text_out.len - 1] != '\n' {
        print("");
    }

    print("=== STATS ===");
    print("file: ", path, " (", doc.source_buf.len, " bytes)");
    print("nodes: ", doc.live_count, " (sizeof(Node)=", dom::node_sizeof(), " B)");
    print("attrs: ", doc.attrs.len, " (sizeof(DomAttr)=", dom::attr_sizeof(), " B)");
    print("interned_strings: ", doc.str_spans.len - 1, " (", doc.str_bytes.len, " bytes)");
    print("dom_memory_bytes: ", dom::memory_bytes(doc));
    print("  nodes_array: ", bytes_of(doc.nodes).len, " B");
    print("  slots_table: ", bytes_of(doc.slots).len, " B");
    print("  attrs_array: ", bytes_of(doc.attrs).len, " B");
    print("  text_buffer: ", bytes_of(doc.text_buf).len, " B");
    print("  string_pool: ", bytes_of(doc.str_bytes).len + bytes_of(doc.str_spans).len + bytes_of(doc.str_buckets).len, " B");
    print("  source_buf:  ", bytes_of(doc.source_buf).len, " B");
    var tbuf: u8[>..] = [];
    format(tbuf, "build_time_ms: ");
    format_flt(tbuf, dt_ms, 3);
    print(tbuf);
}
