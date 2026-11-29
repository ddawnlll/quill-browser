// Unit tests for Quill's selector engine, cascade, custom properties, shared style table,
// and sizeof(dom::Node) == 32 invariant (M1b).

import std;
import html from "../core/html";
import dom from "../core/dom";
import dom.builder;
import css from "../core/css";
import css.style;

var failures: i64 = 0;
var checks: i64 = 0;

fn check(cond: bool, msg: const u8[:]) {
    checks++;
    if !cond {
        failures++;
        print("  FAIL: ", msg);
    }
}

recursive fn find_by_id(doc: dom::Document&, nid: u32, want_id: const u8[:]) -> u32 {
    let nd = doc.nodes[nid];
    if nd.kind == dom::KIND_ELEMENT {
        let astart: i64 = nd.data;
        let alen: i64 = nd.aux;
        for i in alen {
            let a = doc.attrs[astart + i];
            if dom::interned_str(doc, a.name_id) == "id" {
                let vs: i64 = a.val_start;
                if doc.text_buf[vs..vs + a.val_len] == want_id { return nid; }
            }
        }
    }
    var c = nd.first_child;
    while c != dom::NONE {
        let r = find_by_id(doc, c, want_id);
        if r != dom::NONE { return r; }
        c = doc.nodes[c].next_sibling;
    }
    return dom::NONE;
}

fn test_sizeof_invariants() {
    let nsz = dom::node_sizeof();
    let ssz = style::computed_style_sizeof();
    print("sizeof(dom::Node) = ", nsz, " bytes, sizeof(ComputedStyle) = ", ssz, " bytes");
    check(nsz == 32, "sizeof(dom::Node) must remain 32 bytes");
}

fn test_selectors_and_cascade() {
    let html_src = "<!doctype html><html><head><style>:root { --accent: #ff0088; --pad: 12px; font-size: 16px; } body { color: #222; } #hero { color: blue; padding: var(--pad); } .box { color: green; background-color: rgb(10, 20, 30); margin: 4px 8px; } div.box { color: red !important; } ul > li:nth-child(2n+1) { font-weight: bold; } ul > li:first-child + li { font-style: italic; } p[data-role^='lead' i] { text-align: center; } :where(span) { visibility: hidden; } :is(.a, .b):not(.c) { display: inline-block; } .var-test { color: var(--accent); background-color: var(--missing, #00ff00); } .hover-only:hover { display: none; } .pseudo::after { display: none; } @media print { #hero { display: none; } } @media screen and (min-width: 800px) { #hero { width: 50%; } }</style></head><body><div id='hero' class='box'>Hero</div><ul><li id='li1'>1</li><li id='li2'>2</li><li id='li3'>3</li></ul><p id='lead' data-role='LEAD-intro'>Intro</p><span id='sp1' class='a'>A</span><span id='sp2' class='a c' style='visibility: visible'>AC</span><div id='vt' class='var-test hover-only pseudo'>Var</div><div id='dup1' class='box'>D1</div><div id='dup2' class='box'>D2</div></body></html>";

    var doc = dom::Document {};
    doc.source_buf.append(html_src);
    builder::build_from_source(doc);
    var table = style::StyleTable {};
    let n_elem = style::compute_styles(doc, "", table);
    check(n_elem > 0, "styled elements > 0");

    // 1. #hero: !important div.box beats #hero color; width 50% from @media screen; @media print ignored
    let hero = find_by_id(doc, doc.root_dense, "hero");
    check(hero != dom::NONE, "found #hero");
    let hs = table.styles[doc.nodes[hero].style];
    check(hs.color == 0xFF0000FF, "#hero color red via !important");
    check(hs.display == style::DISP_BLOCK, "#hero display block (@media print ignored)");
    check(hs.padding_top == 12.0 && hs.padding_left == 12.0, "#hero padding 12px from var(--pad)");
    check(hs.background_color == 0x0A141EFF, "#hero background-color rgb(10,20,30)");
    check(hs.margin_top == 4.0 && hs.margin_right == 8.0, "#hero margin 4px 8px");
    check(hs.width_kind == style::LEN_PCT && hs.width == 50.0, "#hero width 50% from @media min-width:800px");

    // 2. :nth-child(2n+1) and :first-child + li
    let li1 = find_by_id(doc, doc.root_dense, "li1");
    let li2 = find_by_id(doc, doc.root_dense, "li2");
    let li3 = find_by_id(doc, doc.root_dense, "li3");
    check(table.styles[doc.nodes[li1].style].font_weight == 700, "li1 bold");
    check(table.styles[doc.nodes[li2].style].font_weight == 400, "li2 normal weight");
    check(table.styles[doc.nodes[li2].style].font_style == style::FS_ITALIC, "li2 italic via + combinator");
    check(table.styles[doc.nodes[li3].style].font_weight == 700, "li3 bold");

    // 3. Attribute selector [data-role^='lead' i]
    let lead = find_by_id(doc, doc.root_dense, "lead");
    check(table.styles[doc.nodes[lead].style].text_align == style::TA_CENTER, "lead text-align center");

    // 4. :where(), :is(), :not(), inline style
    let sp1 = find_by_id(doc, doc.root_dense, "sp1");
    let sp2 = find_by_id(doc, doc.root_dense, "sp2");
    check(table.styles[doc.nodes[sp1].style].visibility == style::VIS_HIDDEN, "sp1 hidden via :where(span)");
    check(table.styles[doc.nodes[sp1].style].display == style::DISP_INLINE_BLOCK, "sp1 inline-block via :is(.a,.b):not(.c)");
    check(table.styles[doc.nodes[sp2].style].visibility == style::VIS_VISIBLE, "sp2 visible via inline style");
    check(table.styles[doc.nodes[sp2].style].display == style::DISP_INLINE, "sp2 inline because :not(.c) excludes it");

    // 5. Custom properties var() + fallback + :hover false + ::after false
    let vt = find_by_id(doc, doc.root_dense, "vt");
    let vs = table.styles[doc.nodes[vt].style];
    check(vs.color == 0xFF0088FF, "vt color from var(--accent)");
    check(vs.background_color == 0x00FF00FF, "vt bg from var(--missing, #00ff00)");
    check(vs.display == style::DISP_BLOCK, "vt display block (:hover and ::after must not match)");

    // 6. Shared ComputedStyle deduplication
    let dup1 = find_by_id(doc, doc.root_dense, "dup1");
    let dup2 = find_by_id(doc, doc.root_dense, "dup2");
    check(doc.nodes[dup1].style == doc.nodes[dup2].style, "identical elements share exact same style_id");
    check(table.styles.len < n_elem, "unique styles < total elements");

    // 7. Compaction preserves style_id
    let saved_sid = doc.nodes[dup1].style;
    dom::compact(doc);
    let dup1_after = find_by_id(doc, doc.root_dense, "dup1");
    check(doc.nodes[dup1_after].style == saved_sid, "dom::compact preserves Node.style");
}

fn main() {
    test_sizeof_invariants();
    test_selectors_and_cascade();
    print("STYLE TESTS: ", checks - failures, "/", checks, " passed");
    if failures > 0 { exit(1); }
}
