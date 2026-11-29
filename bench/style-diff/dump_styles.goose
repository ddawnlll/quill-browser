// CLI tool: parse HTML (+ optional extra CSS files), compute styles, print stats,
// and optionally dump per-element computed styles as TSV for Chrome getComputedStyle diffing.
//
// Usage: dump_styles <file.html> [--css <file.css>]... [--dump <out.tsv>]

import std;
import os;
import html from "../../core/html";
import dom from "../../core/dom";
import dom.builder;
import css from "../../core/css";
import css.style;

fn disp_name(d: u8) -> const u8[:] {
    if d == style::DISP_INLINE { return "inline"; }
    if d == style::DISP_BLOCK { return "block"; }
    if d == style::DISP_INLINE_BLOCK { return "inline-block"; }
    if d == style::DISP_NONE { return "none"; }
    if d == style::DISP_FLEX { return "flex"; }
    if d == style::DISP_INLINE_FLEX { return "inline-flex"; }
    if d == style::DISP_GRID { return "grid"; }
    if d == style::DISP_INLINE_GRID { return "inline-grid"; }
    if d == style::DISP_TABLE { return "table"; }
    if d == style::DISP_INLINE_TABLE { return "inline-table"; }
    if d == style::DISP_TABLE_ROW { return "table-row"; }
    if d == style::DISP_TABLE_CELL { return "table-cell"; }
    if d == style::DISP_TABLE_ROW_GROUP { return "table-row-group"; }
    if d == style::DISP_TABLE_HEADER_GROUP { return "table-header-group"; }
    if d == style::DISP_TABLE_FOOTER_GROUP { return "table-footer-group"; }
    if d == style::DISP_TABLE_COLUMN { return "table-column"; }
    if d == style::DISP_TABLE_COLUMN_GROUP { return "table-column-group"; }
    if d == style::DISP_TABLE_CAPTION { return "table-caption"; }
    if d == style::DISP_LIST_ITEM { return "list-item"; }
    if d == style::DISP_CONTENTS { return "contents"; }
    if d == style::DISP_FLOW_ROOT { return "flow-root"; }
    return "inline";
}

fn pos_name(p: u8) -> const u8[:] {
    if p == style::POS_STATIC { return "static"; }
    if p == style::POS_RELATIVE { return "relative"; }
    if p == style::POS_ABSOLUTE { return "absolute"; }
    if p == style::POS_FIXED { return "fixed"; }
    if p == style::POS_STICKY { return "sticky"; }
    return "static";
}

fn vis_name(v: u8) -> const u8[:] {
    if v == style::VIS_VISIBLE { return "visible"; }
    if v == style::VIS_HIDDEN { return "hidden"; }
    if v == style::VIS_COLLAPSE { return "collapse"; }
    return "visible";
}

fn ws_name(w: u8) -> const u8[:] {
    if w == style::WS_NORMAL { return "normal"; }
    if w == style::WS_NOWRAP { return "nowrap"; }
    if w == style::WS_PRE { return "pre"; }
    if w == style::WS_PRE_WRAP { return "pre-wrap"; }
    if w == style::WS_PRE_LINE { return "pre-line"; }
    if w == style::WS_BREAK_SPACES { return "break-spaces"; }
    return "normal";
}

fn ta_name(a: u8) -> const u8[:] {
    if a == style::TA_START { return "start"; }
    if a == style::TA_END { return "end"; }
    if a == style::TA_LEFT { return "left"; }
    if a == style::TA_RIGHT { return "right"; }
    if a == style::TA_CENTER { return "center"; }
    if a == style::TA_JUSTIFY { return "justify"; }
    return "start";
}

fn fs_name(f: u8) -> const u8[:] {
    if f == style::FS_ITALIC { return "italic"; }
    if f == style::FS_OBLIQUE { return "oblique"; }
    return "normal";
}

fn bs_name(b: u8) -> const u8[:] {
    if b == style::BS_HIDDEN { return "hidden"; }
    if b == style::BS_DOTTED { return "dotted"; }
    if b == style::BS_DASHED { return "dashed"; }
    if b == style::BS_SOLID { return "solid"; }
    if b == style::BS_DOUBLE { return "double"; }
    if b == style::BS_GROOVE { return "groove"; }
    if b == style::BS_RIDGE { return "ridge"; }
    if b == style::BS_INSET { return "inset"; }
    if b == style::BS_OUTSET { return "outset"; }
    return "none";
}

fn append_u32(out: u8[>..]&, v_in: u32) {
    if v_in == 0 { out.push('0'); return; }
    var buf: u8[16] = [0; 16];
    var n: i64 = 0;
    var v = v_in;
    while v > 0 {
        buf[n] = ('0' + (v % 10)) as! u8;
        v = v / 10;
        n++;
    }
    var i = n - 1;
    while i >= 0 { out.push(buf[i]); i--; }
}

fn append_rgba(out: u8[>..]&, c: u32) {
    let r = (c >> 24) & 0xFF;
    let g = (c >> 16) & 0xFF;
    let b = (c >> 8) & 0xFF;
    let a = c & 0xFF;
    if a == 255 {
        out.append("rgb(");
        append_u32(out, r); out.append(", ");
        append_u32(out, g); out.append(", ");
        append_u32(out, b); out.push(')');
    } else if a == 0 {
        out.append("rgba(");
        append_u32(out, r); out.append(", ");
        append_u32(out, g); out.append(", ");
        append_u32(out, b); out.append(", 0)");
    } else {
        out.append("rgba(");
        append_u32(out, r); out.append(", ");
        append_u32(out, g); out.append(", ");
        append_u32(out, b); out.append(", ");
        // Format alpha to 2 decimals
        let pct = (a / 255.0 * 100.0 + 0.5) as! u32;
        out.append("0.");
        if pct < 10 { out.push('0'); }
        append_u32(out, pct);
        out.push(')');
    }
}

fn append_f32_px(out: u8[>..]&, v_in: f32) {
    var v = v_in as! f64;
    if v < 0.0 { out.push('-'); v = -v; }
    let scaled = (v * 100.0 + 0.5) as! u32;
    let whole = scaled / 100;
    let frac = scaled % 100;
    append_u32(out, whole);
    if frac > 0 {
        out.push('.');
        if frac < 10 { out.push('0'); append_u32(out, frac); }
        else if (frac % 10) == 0 { append_u32(out, frac / 10); }
        else { append_u32(out, frac); }
    }
    out.append("px");
}

fn append_len(out: u8[>..]&, kind: u8, v: f32) {
    if kind == style::LEN_AUTO { out.append("auto"); return; }
    if kind == style::LEN_PCT {
        var pv = v as! f64;
        if pv < 0.0 { out.push('-'); pv = -pv; }
        let scaled = (pv * 100.0 + 0.5) as! u32;
        append_u32(out, scaled / 100);
        let frac = scaled % 100;
        if frac > 0 {
            out.push('.');
            if frac < 10 { out.push('0'); append_u32(out, frac); }
            else if (frac % 10) == 0 { append_u32(out, frac / 10); }
            else { append_u32(out, frac); }
        }
        out.push('%');
        return;
    }
    append_f32_px(out, v);
}

recursive fn dump_subtree(doc: dom::Document&, table: style::StyleTable&, nid: u32, out: u8[>..]&, idx: u32&) {
    let nd = doc.nodes[nid];
    if nd.kind == dom::KIND_ELEMENT {
        let s = table.styles[nd.style];
        append_u32(out, idx); out.push('\t');
        out.append(dom::interned_str(doc, nd.tag)); out.push('\t');
        out.append(disp_name(s.display)); out.push('\t');
        out.append(pos_name(s.position)); out.push('\t');
        out.append(vis_name(s.visibility)); out.push('\t');
        out.append(ws_name(s.white_space)); out.push('\t');
        out.append(ta_name(s.text_align)); out.push('\t');
        append_rgba(out, s.color); out.push('\t');
        append_rgba(out, s.background_color); out.push('\t');
        append_f32_px(out, s.font_size); out.push('\t');
        append_u32(out, s.font_weight); out.push('\t');
        out.append(fs_name(s.font_style)); out.push('\t');
        out.append(style::font_family_str(table, s.font_family_id)); out.push('\t');
        if s.line_height_kind == style::LH_NORMAL { out.append("normal"); }
        else if s.line_height_kind == style::LH_NUMBER { append_f32_px(out, s.line_height * s.font_size); }
        else { append_f32_px(out, s.line_height); }
        out.push('\t');
        append_len(out, s.margin_top_kind, s.margin_top); out.push('\t');
        append_len(out, s.margin_right_kind, s.margin_right); out.push('\t');
        append_len(out, s.margin_bottom_kind, s.margin_bottom); out.push('\t');
        append_len(out, s.margin_left_kind, s.margin_left); out.push('\t');
        append_len(out, s.padding_top_kind, s.padding_top); out.push('\t');
        append_len(out, s.padding_right_kind, s.padding_right); out.push('\t');
        append_len(out, s.padding_bottom_kind, s.padding_bottom); out.push('\t');
        append_len(out, s.padding_left_kind, s.padding_left); out.push('\t');
        append_f32_px(out, s.border_top_width); out.push('\t');
        append_f32_px(out, s.border_right_width); out.push('\t');
        append_f32_px(out, s.border_bottom_width); out.push('\t');
        append_f32_px(out, s.border_left_width); out.push('\t');
        out.append(bs_name(s.border_top_style)); out.push('\t');
        out.append(bs_name(s.border_right_style)); out.push('\t');
        out.append(bs_name(s.border_bottom_style)); out.push('\t');
        out.append(bs_name(s.border_left_style)); out.push('\t');
        append_rgba(out, s.border_top_color); out.push('\t');
        append_rgba(out, s.border_right_color); out.push('\t');
        append_rgba(out, s.border_bottom_color); out.push('\t');
        append_rgba(out, s.border_left_color); out.push('\t');
        append_len(out, s.width_kind, s.width); out.push('\t');
        append_len(out, s.height_kind, s.height); out.push('\n');
        idx++;
    }
    var c = nd.first_child;
    while c != dom::NONE {
        dump_subtree(doc, table, c, out, idx);
        c = doc.nodes[c].next_sibling;
    }
}

fn main() {
    let argv = args();
    guard argv.len >= 2 else {
        print("usage: dump_styles <file.html> [--css <file.css>]... [--dump <out.tsv>]");
        exit(2);
    }
    let html_path = argv[1];
    var extra_css: u8[>..] = [];
    var dump_path: const u8[:] = "";
    var do_profile = false;
    var i: i64 = 2;
    while i < argv.len {
        if argv[i] == "--css" && i + 1 < argv.len {
            var tmp: u8[>..] = [];
            guard read_file(argv[i + 1], tmp) else {
                print("ERROR: cannot read css ", argv[i + 1]);
                exit(1);
            }
            extra_css.append(tmp);
            extra_css.push('\n');
            i += 2;
        } else if argv[i] == "--dump" && i + 1 < argv.len {
            dump_path = argv[i + 1];
            i += 2;
        } else if argv[i] == "--profile" {
            do_profile = true;
            i++;
        } else {
            i++;
        }
    }

    var doc = dom::Document {};
    guard read_file(html_path, doc.source_buf) else {
        print("ERROR: cannot read ", html_path);
        exit(1);
    }

    let t0 = clock_ns();
    builder::build_from_source(doc);
    let t1 = clock_ns();
    var table = style::StyleTable {};
    var prof = default<style::StyleProfile>();
    prof.enabled = do_profile;
    let elem_count = style::compute_styles_profiled(doc, extra_css, table, prof);
    let t2 = clock_ns();

    let parse_ms = ((t1 - t0) as f64) / 1000000.0;
    let style_ms = ((t2 - t1) as f64) / 1000000.0;
    let unique = table.styles.len;
    let ratio = if elem_count > 0 { (unique as f64) / elem_count * 100.0 } else { 0.0 };
    let tbl_bytes = style::style_table_bytes(table);
    let dom_bytes = doc.nodes.len * dom::node_sizeof() +
                    doc.attrs.len * dom::attr_sizeof() +
                    doc.text_buf.len +
                    doc.slots.len * dom::slot_sizeof() +
                    doc.str_bytes.len + doc.str_spans.len * 16 + doc.str_buckets.len * 4;

    print("file: ", html_path, " (", doc.source_buf.len, " B, extra_css=", extra_css.len, " B)");
    print("dom_parse_ms: ", parse_ms);
    print("style_compute_ms: ", style_ms);
    print("nodes: ", doc.live_count, ", elements: ", elem_count);
    print("unique_styles: ", unique, " (", ratio, "% of elements)");
    print("dom_bytes: ", dom_bytes, ", source_bytes: ", doc.source_buf.len, ", style_table_bytes: ", tbl_bytes);
    print("total_dom_plus_style_bytes: ", dom_bytes + doc.source_buf.len + tbl_bytes);

    if do_profile {
        print("--- STYLE PROFILE ---");
        print("  rules: ", prof.total_rules, " (universal: ", prof.univ_rules, ")");
        print("  css_parse_ms:       ", ((prof.css_parse_ns as f64) / 1000000.0));
        print("  dom_index_ms:       ", ((prof.dom_index_ns as f64) / 1000000.0));
        print("  selector_match_ms:  ", ((prof.selector_match_ns as f64) / 1000000.0));
        print("  cascade_resolve_ms: ", ((prof.cascade_resolve_ns as f64) / 1000000.0));
        print("  intern_style_ms:    ", ((prof.intern_style_ns as f64) / 1000000.0));
        print("  candidates_tested:          ", prof.match_stats.candidates_tested);
        print("  candidates_matched:         ", prof.match_stats.candidates_matched);
        print("  rightmost_passed_with_anc:  ", prof.match_stats.rightmost_passed_with_anc);
        print("  ancestor_rejected (Bloom):  ", prof.match_stats.ancestor_rejected);
        print("  ancestor_walk_steps:        ", prof.match_stats.ancestor_walk_steps);
    }

    if dump_path.len > 0 {
        var out: u8[>..] = [];
        var idx: u32 = 0;
        dump_subtree(doc, table, doc.root_dense, out, idx);
        guard write_file(dump_path, out) else {
            print("ERROR: cannot write ", dump_path);
            exit(1);
        }
        print("dumped: ", idx, " elements -> ", dump_path);
    }
}
