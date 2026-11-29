// Full WHATWG HTML5 Tree Construction (13.2.6) — single-pass streaming from html::tokenize_stream.
//
// Implemented:
//   - All HTML insertion modes (Initial, BeforeHtml, BeforeHead, InHead, InHeadNoscript,
//     AfterHead, InBody, Text, InTable, InTableText, InCaption, InColumnGroup, InTableBody,
//     InRow, InCell, InSelect, InSelectInTable, AfterBody, InFrameset, AfterFrameset,
//     AfterAfterBody, AfterAfterFrameset)
//   - Implicit start/end tags (<html>, <head>, <body>, <tbody>, <colgroup>, <tr>, <td>, <p>,
//     <li>, <dd>, <dt>, <optgroup>, <option>, <rb>, <rp>, <rt>, <rtc>, <h1>-<h6>)
//   - Active formatting elements list (with Noah's Ark clause) + Adoption Agency Algorithm (13.2.6.4.7)
//   - Foster parenting (13.2.6.1) + pending table character tokens (InTableText)
//   - Tree-builder-driven tokenizer state switches (RCDATA, RAWTEXT, ScriptData, PLAINTEXT)
//
// Omitted (out of scope for M1a, marked XFAIL in html5lib tree-construction runner):
//   - Foreign content namespaces (SVG and MathML namespaces, tag/attr case adjustments, CDATA)
//   - Scripting-enabled mode (#script-on) and document.write() re-entrancy
//   - HTML fragment parsing (#document-fragment)
//   - <template> separate DocumentFragment ownership (template.dat)

namespace builder;

import std;
import html;
import .dom;
import .foreign;

enum Mode {
    Initial,
    BeforeHtml,
    BeforeHead,
    InHead,
    InHeadNoscript,
    AfterHead,
    InBody,
    Text,
    InTable,
    InTableText,
    InCaption,
    InColumnGroup,
    InTableBody,
    InRow,
    InCell,
    InSelect,
    InSelectInTable,
    InTemplate,
    AfterBody,
    InFrameset,
    AfterFrameset,
    AfterAfterBody,
    AfterAfterFrameset,
}

// Pre-interned HTML tag IDs for O(1) u16 comparisons.
struct Tags {
    a: u16, address: u16, applet: u16, area: u16, article: u16, aside: u16,
    b: u16, base: u16, basefont: u16, bgsound: u16, big: u16, blockquote: u16,
    body: u16, br: u16, button: u16, caption: u16, center: u16, code: u16,
    col: u16, colgroup: u16, dd: u16, details: u16, dialog: u16, dir: u16,
    div: u16, dl: u16, dt: u16, em: u16, embed: u16, fieldset: u16,
    figcaption: u16, figure: u16, font: u16, footer: u16, form: u16, frame: u16,
    frameset: u16, h1: u16, h2: u16, h3: u16, h4: u16, h5: u16, h6: u16,
    head: u16, header: u16, hgroup: u16, hr: u16, html: u16, i: u16,
    iframe: u16, image: u16, img: u16, input: u16, keygen: u16, li: u16,
    link: u16, listing: u16, main: u16, marquee: u16, math: u16, menu: u16, meta: u16,
    nav: u16, nobr: u16, noembed: u16, noframes: u16, noscript: u16, object: u16,
    ol: u16, optgroup: u16, option: u16, p: u16, param: u16, plaintext: u16,
    pre: u16, rb: u16, rp: u16, rt: u16, rtc: u16, ruby: u16, s: u16, script: u16,
    search: u16, section: u16, select: u16, small: u16, source: u16, strike: u16,
    strong: u16, style: u16, summary: u16, svg: u16, table: u16, tbody: u16, td: u16,
    template: u16, textarea: u16, tfoot: u16, th: u16, thead: u16, title: u16,
    tr: u16, track: u16, tt: u16, u: u16, ul: u16, wbr: u16, xmp: u16,
}

fn init_tags(doc: dom::Document&) -> Tags {
    Tags {
        a: dom::intern(doc, "a") as! u16,
        address: dom::intern(doc, "address") as! u16,
        applet: dom::intern(doc, "applet") as! u16,
        area: dom::intern(doc, "area") as! u16,
        article: dom::intern(doc, "article") as! u16,
        aside: dom::intern(doc, "aside") as! u16,
        b: dom::intern(doc, "b") as! u16,
        base: dom::intern(doc, "base") as! u16,
        basefont: dom::intern(doc, "basefont") as! u16,
        bgsound: dom::intern(doc, "bgsound") as! u16,
        big: dom::intern(doc, "big") as! u16,
        blockquote: dom::intern(doc, "blockquote") as! u16,
        body: dom::intern(doc, "body") as! u16,
        br: dom::intern(doc, "br") as! u16,
        button: dom::intern(doc, "button") as! u16,
        caption: dom::intern(doc, "caption") as! u16,
        center: dom::intern(doc, "center") as! u16,
        code: dom::intern(doc, "code") as! u16,
        col: dom::intern(doc, "col") as! u16,
        colgroup: dom::intern(doc, "colgroup") as! u16,
        dd: dom::intern(doc, "dd") as! u16,
        details: dom::intern(doc, "details") as! u16,
        dialog: dom::intern(doc, "dialog") as! u16,
        dir: dom::intern(doc, "dir") as! u16,
        div: dom::intern(doc, "div") as! u16,
        dl: dom::intern(doc, "dl") as! u16,
        dt: dom::intern(doc, "dt") as! u16,
        em: dom::intern(doc, "em") as! u16,
        embed: dom::intern(doc, "embed") as! u16,
        fieldset: dom::intern(doc, "fieldset") as! u16,
        figcaption: dom::intern(doc, "figcaption") as! u16,
        figure: dom::intern(doc, "figure") as! u16,
        font: dom::intern(doc, "font") as! u16,
        footer: dom::intern(doc, "footer") as! u16,
        form: dom::intern(doc, "form") as! u16,
        frame: dom::intern(doc, "frame") as! u16,
        frameset: dom::intern(doc, "frameset") as! u16,
        h1: dom::intern(doc, "h1") as! u16,
        h2: dom::intern(doc, "h2") as! u16,
        h3: dom::intern(doc, "h3") as! u16,
        h4: dom::intern(doc, "h4") as! u16,
        h5: dom::intern(doc, "h5") as! u16,
        h6: dom::intern(doc, "h6") as! u16,
        head: dom::intern(doc, "head") as! u16,
        header: dom::intern(doc, "header") as! u16,
        hgroup: dom::intern(doc, "hgroup") as! u16,
        hr: dom::intern(doc, "hr") as! u16,
        html: dom::intern(doc, "html") as! u16,
        i: dom::intern(doc, "i") as! u16,
        iframe: dom::intern(doc, "iframe") as! u16,
        image: dom::intern(doc, "image") as! u16,
        img: dom::intern(doc, "img") as! u16,
        input: dom::intern(doc, "input") as! u16,
        keygen: dom::intern(doc, "keygen") as! u16,
        li: dom::intern(doc, "li") as! u16,
        link: dom::intern(doc, "link") as! u16,
        listing: dom::intern(doc, "listing") as! u16,
        main: dom::intern(doc, "main") as! u16,
        marquee: dom::intern(doc, "marquee") as! u16,
        math: dom::intern(doc, "math") as! u16,
        menu: dom::intern(doc, "menu") as! u16,
        meta: dom::intern(doc, "meta") as! u16,
        nav: dom::intern(doc, "nav") as! u16,
        nobr: dom::intern(doc, "nobr") as! u16,
        noembed: dom::intern(doc, "noembed") as! u16,
        noframes: dom::intern(doc, "noframes") as! u16,
        noscript: dom::intern(doc, "noscript") as! u16,
        object: dom::intern(doc, "object") as! u16,
        ol: dom::intern(doc, "ol") as! u16,
        optgroup: dom::intern(doc, "optgroup") as! u16,
        option: dom::intern(doc, "option") as! u16,
        p: dom::intern(doc, "p") as! u16,
        param: dom::intern(doc, "param") as! u16,
        plaintext: dom::intern(doc, "plaintext") as! u16,
        pre: dom::intern(doc, "pre") as! u16,
        rb: dom::intern(doc, "rb") as! u16,
        rp: dom::intern(doc, "rp") as! u16,
        rt: dom::intern(doc, "rt") as! u16,
        rtc: dom::intern(doc, "rtc") as! u16,
        ruby: dom::intern(doc, "ruby") as! u16,
        s: dom::intern(doc, "s") as! u16,
        script: dom::intern(doc, "script") as! u16,
        search: dom::intern(doc, "search") as! u16,
        section: dom::intern(doc, "section") as! u16,
        select: dom::intern(doc, "select") as! u16,
        small: dom::intern(doc, "small") as! u16,
        source: dom::intern(doc, "source") as! u16,
        strike: dom::intern(doc, "strike") as! u16,
        strong: dom::intern(doc, "strong") as! u16,
        style: dom::intern(doc, "style") as! u16,
        summary: dom::intern(doc, "summary") as! u16,
        svg: dom::intern(doc, "svg") as! u16,
        table: dom::intern(doc, "table") as! u16,
        tbody: dom::intern(doc, "tbody") as! u16,
        td: dom::intern(doc, "td") as! u16,
        template: dom::intern(doc, "template") as! u16,
        textarea: dom::intern(doc, "textarea") as! u16,
        tfoot: dom::intern(doc, "tfoot") as! u16,
        th: dom::intern(doc, "th") as! u16,
        thead: dom::intern(doc, "thead") as! u16,
        title: dom::intern(doc, "title") as! u16,
        tr: dom::intern(doc, "tr") as! u16,
        track: dom::intern(doc, "track") as! u16,
        tt: dom::intern(doc, "tt") as! u16,
        u: dom::intern(doc, "u") as! u16,
        ul: dom::intern(doc, "ul") as! u16,
        wbr: dom::intern(doc, "wbr") as! u16,
        xmp: dom::intern(doc, "xmp") as! u16,
    }
}

fn is_heading(t: Tags, id: u16) -> bool {
    id == t.h1 || id == t.h2 || id == t.h3 || id == t.h4 || id == t.h5 || id == t.h6
}

fn is_formatting(t: Tags, id: u16) -> bool {
    id == t.a || id == t.b || id == t.big || id == t.code || id == t.em ||
    id == t.font || id == t.i || id == t.nobr || id == t.s || id == t.small ||
    id == t.strike || id == t.strong || id == t.tt || id == t.u
}

fn is_special(t: Tags, id: u16) -> bool {
    id == t.address || id == t.applet || id == t.area || id == t.article || id == t.aside ||
    id == t.base || id == t.basefont || id == t.bgsound || id == t.blockquote || id == t.body ||
    id == t.br || id == t.button || id == t.caption || id == t.center || id == t.col ||
    id == t.colgroup || id == t.dd || id == t.details || id == t.dir || id == t.div ||
    id == t.dl || id == t.dt || id == t.embed || id == t.fieldset || id == t.figcaption ||
    id == t.figure || id == t.footer || id == t.form || id == t.frame || id == t.frameset ||
    is_heading(t, id) || id == t.head || id == t.header || id == t.hgroup || id == t.hr ||
    id == t.html || id == t.iframe || id == t.img || id == t.input || id == t.keygen ||
    id == t.li || id == t.link || id == t.listing || id == t.main || id == t.marquee ||
    id == t.menu || id == t.meta || id == t.nav || id == t.noembed || id == t.noframes ||
    id == t.noscript || id == t.object || id == t.ol || id == t.p || id == t.param ||
    id == t.plaintext || id == t.pre || id == t.script || id == t.search || id == t.section ||
    id == t.select || id == t.source || id == t.style || id == t.summary || id == t.table ||
    id == t.tbody || id == t.td || id == t.template || id == t.textarea || id == t.tfoot ||
    id == t.th || id == t.thead || id == t.title || id == t.tr || id == t.track ||
    id == t.ul || id == t.wbr || id == t.xmp
}

fn is_table_foster_parent(t: Tags, id: u16) -> bool {
    id == t.table || id == t.tbody || id == t.tfoot || id == t.thead || id == t.tr
}

fn is_implied_end(t: Tags, id: u16) -> bool {
    id == t.dd || id == t.dt || id == t.li || id == t.optgroup || id == t.option ||
    id == t.p || id == t.rb || id == t.rp || id == t.rt || id == t.rtc
}

fn is_thoroughly_implied_end(t: Tags, id: u16) -> bool {
    is_implied_end(t, id) || id == t.caption || id == t.colgroup ||
    id == t.tbody || id == t.td || id == t.tfoot || id == t.th || id == t.thead || id == t.tr
}

fn is_ws_byte(b: u8) -> bool {
    b == 0x09 || b == 0x0A || b == 0x0C || b == 0x0D || b == 0x20
}

fn is_all_ws(s: const u8[:]) -> bool {
    for c in s { if !is_ws_byte(c) { return false; } }
    return true;
}

fn is_non_text_element(tag: const u8[:]) -> bool {
    tag == "script" || tag == "style" || tag == "noscript" || tag == "template"
}

struct AfeEntry {
    is_marker: bool,
    node: u32,
}

// Scope kinds (WHATWG 13.2.4.2)
let SCOPE_DEFAULT: u8 = 0;
let SCOPE_LIST_ITEM: u8 = 1;
let SCOPE_BUTTON: u8 = 2;
let SCOPE_TABLE: u8 = 3;
let SCOPE_SELECT: u8 = 4;

fn is_scope_barrier_node(doc: dom::Document&, t: Tags, idx: u32, kind: u8) -> bool {
    let n = doc.nodes[idx];
    let ns = dom::node_ns(n);
    let id = n.tag;
    if kind == SCOPE_SELECT {
        return ns != dom::NS_HTML || (id != t.optgroup && id != t.option);
    }
    if kind == SCOPE_TABLE {
        return ns == dom::NS_HTML && (id == t.html || id == t.table || id == t.template);
    }
    if ns == dom::NS_HTML {
        if id == t.applet || id == t.caption || id == t.html || id == t.table ||
           id == t.td || id == t.th || id == t.marquee || id == t.object || id == t.template {
            return true;
        }
        if kind == SCOPE_LIST_ITEM && (id == t.ol || id == t.ul) { return true; }
        if kind == SCOPE_BUTTON && id == t.button { return true; }
        return false;
    }
    let name = dom::interned_str(doc, id);
    if ns == dom::NS_MATHML {
        return foreign::is_mathml_text_integration_tag(name) || name == "annotation-xml";
    }
    if ns == dom::NS_SVG {
        return foreign::is_svg_html_integration_tag(name);
    }
    return false;
}

fn build_document(input: const u8[:], doc: dom::Document&) {
    doc.source_buf.clear();
    doc.source_buf.append(input);
    build_from_source(doc);
}

fn build_from_source(doc: dom::Document&) {
    dom::init_keep_source(doc);
    let input = doc.source_buf;
    let t = init_tags(doc);
    let root_idx = doc.root_dense;

    // Ephemeral O(1) last-child cache per dense node (freed when build_from_source returns)
    var last_ch: u32[>..] = [];
    last_ch.push(dom::NONE); // root_idx = 0

    var open_el: u32[>..<] = [];
    var afe: AfeEntry[>..<] = [];
    var template_modes: Mode[>..<] = [];

    var mode = Mode.Initial;
    var orig_mode = Mode.Initial;
    var head_el: u32 = dom::NONE;
    var form_el: u32 = dom::NONE;
    var frameset_ok = true;
    var foster_parenting = false;
    var quirks_mode = false;
    var skip_leading_lf = false;

    var pending_table_chars: u8[>..] = [];

    fn ensure_last_ch(idx: u32) {
        while last_ch.len <= idx { last_ch.push(dom::NONE); }
    }

    fn fast_append(p: u32, c: u32) {
        if doc.nodes[c].parent != dom::NONE { fast_unlink(c); }
        ensure_last_ch(p);
        ensure_last_ch(c);
        doc.nodes[c].parent = p;
        doc.nodes[c].next_sibling = dom::NONE;
        let lc = last_ch[p];
        if lc == dom::NONE {
            doc.nodes[p].first_child = c;
        } else {
            doc.nodes[lc].next_sibling = c;
        }
        last_ch[p] = c;
    }

    fn fast_unlink(idx: u32) {
        let p = doc.nodes[idx].parent;
        if p == dom::NONE { return; }
        ensure_last_ch(p);
        var cur = doc.nodes[p].first_child;
        if cur == idx {
            let nxt = doc.nodes[idx].next_sibling;
            doc.nodes[p].first_child = nxt;
            if last_ch[p] == idx { last_ch[p] = dom::NONE; }
        } else {
            while cur != dom::NONE {
                let nxt = doc.nodes[cur].next_sibling;
                if nxt == idx {
                    doc.nodes[cur].next_sibling = doc.nodes[idx].next_sibling;
                    if last_ch[p] == idx { last_ch[p] = cur; }
                    break;
                }
                cur = nxt;
            }
        }
        doc.nodes[idx].parent = dom::NONE;
        doc.nodes[idx].next_sibling = dom::NONE;
    }

    fn fast_insert_before(p: u32, c: u32, ref_idx: u32) {
        if ref_idx == dom::NONE {
            fast_append(p, c);
            return;
        }
        if doc.nodes[c].parent != dom::NONE { fast_unlink(c); }
        ensure_last_ch(p);
        ensure_last_ch(c);
        doc.nodes[c].parent = p;
        let first = doc.nodes[p].first_child;
        if first == ref_idx {
            doc.nodes[c].next_sibling = first;
            doc.nodes[p].first_child = c;
            if last_ch[p] == dom::NONE { last_ch[p] = c; }
            return;
        }
        var cur = first;
        while cur != dom::NONE && doc.nodes[cur].next_sibling != ref_idx {
            cur = doc.nodes[cur].next_sibling;
        }
        if cur != dom::NONE {
            doc.nodes[c].next_sibling = ref_idx;
            doc.nodes[cur].next_sibling = c;
        } else {
            fast_append(p, c);
        }
    }

    fn current_node() -> u32 {
        if open_el.len == 0 { return root_idx; }
        return open_el[open_el.len - 1];
    }

    fn current_tag() -> u16 {
        if open_el.len == 0 { return 0; }
        return doc.nodes[open_el[open_el.len - 1]].tag;
    }

    fn in_scope(target: u16, kind: u8) -> bool {
        var i = open_el.len - 1;
        while i >= 0 {
            let idx = open_el[i];
            if dom::node_ns(doc.nodes[idx]) == dom::NS_HTML && doc.nodes[idx].tag == target { return true; }
            if is_scope_barrier_node(doc, t, idx, kind) { return false; }
            i--;
        }
        return false;
    }

    fn heading_in_scope() -> bool {
        var i = open_el.len - 1;
        while i >= 0 {
            let idx = open_el[i];
            if dom::node_ns(doc.nodes[idx]) == dom::NS_HTML && is_heading(t, doc.nodes[idx].tag) { return true; }
            if is_scope_barrier_node(doc, t, idx, SCOPE_DEFAULT) { return false; }
            i--;
        }
        return false;
    }

    fn has_on_stack(target: u16) -> bool {
        var i = open_el.len - 1;
        while i >= 0 {
            let idx = open_el[i];
            if dom::node_ns(doc.nodes[idx]) == dom::NS_HTML && doc.nodes[idx].tag == target { return true; }
            i--;
        }
        return false;
    }

    fn pop_until(target: u16) {
        while open_el.len > 0 {
            let top = open_el.pop();
            if dom::node_ns(doc.nodes[top]) == dom::NS_HTML && doc.nodes[top].tag == target { break; }
        }
    }

    fn generate_implied_end_tags(except_tag: u16) {
        while open_el.len > 0 {
            let tid = doc.nodes[open_el[open_el.len - 1]].tag;
            if tid == except_tag || !is_implied_end(t, tid) { break; }
            open_el.pop();
        }
    }

    fn generate_all_implied_end_tags() {
        while open_el.len > 0 {
            let tid = doc.nodes[open_el[open_el.len - 1]].tag;
            if !is_thoroughly_implied_end(t, tid) { break; }
            open_el.pop();
        }
    }

    // Appropriate place for inserting a node (WHATWG 13.2.6.1, with foster parenting & <template> fragment).
    fn insertion_target() -> u32, u32 {
        let cur = current_node();
        if foster_parenting && open_el.len > 0 && dom::node_ns(doc.nodes[cur]) == dom::NS_HTML && is_table_foster_parent(t, doc.nodes[cur].tag) {
            var last_tbl: i64 = -1;
            var last_tmpl: i64 = -1;
            var ti = open_el.len - 1;
            while ti >= 0 {
                let n = doc.nodes[open_el[ti]];
                if dom::node_ns(n) == dom::NS_HTML {
                    if last_tbl < 0 && n.tag == t.table { last_tbl = ti; }
                    if last_tmpl < 0 && n.tag == t.template { last_tmpl = ti; }
                }
                ti--;
            }
            if last_tmpl >= 0 && (last_tbl < 0 || last_tmpl > last_tbl) {
                let tmpl = open_el[last_tmpl];
                return doc.nodes[tmpl].first_child, dom::NONE;
            }
            if last_tbl >= 0 {
                let tbl = open_el[last_tbl];
                let tp = doc.nodes[tbl].parent;
                if tp != dom::NONE { return tp, tbl; }
                if last_tbl > 0 { return open_el[last_tbl - 1], dom::NONE; }
                return open_el[0], dom::NONE;
            }
            return open_el[0], dom::NONE;
        }
        if open_el.len > 0 && dom::node_ns(doc.nodes[cur]) == dom::NS_HTML && doc.nodes[cur].tag == t.template {
            return doc.nodes[cur].first_child, dom::NONE;
        }
        return cur, dom::NONE;
    }

    fn insert_node_at_target(node_idx: u32) {
        let p, ref_idx = insertion_target();
        fast_insert_before(p, node_idx, ref_idx);
    }

    // Zero-copy text insertion: keeps (offset, len) in doc.source_buf unless entity/normalization/merge forces text_buf.
    fn insert_text_ref(s: const u8[:], from_source: bool, src_start: u32) {
        if s.len == 0 { return; }
        let p, ref_idx = insertion_target();
        if p == root_idx { return; }
        let prev = if ref_idx == dom::NONE {
            ensure_last_ch(p);
            last_ch[p]
        } else {
            dom::prev_sibling_dense(doc, ref_idx)
        };
        if prev != dom::NONE && doc.nodes[prev].kind == dom::KIND_TEXT {
            let prev_in_src = (doc.nodes[prev].flags & dom::FLAG_TEXT_IN_INPUT) != 0;
            if prev_in_src && from_source && doc.nodes[prev].data + doc.nodes[prev].aux == src_start {
                // Adjacent contiguous source slice: zero-copy coalesce!
                doc.nodes[prev].aux += s.len as! u32;
                return;
            }
            if prev_in_src {
                // Materialize previous source slice + new chunk into text_buf
                let old_s: i64 = doc.nodes[prev].data;
                let old_l: i64 = doc.nodes[prev].aux;
                let new_s = doc.text_buf.len as! u32;
                doc.text_buf.append(doc.source_buf[old_s..old_s + old_l]);
                doc.text_buf.append(s);
                doc.nodes[prev].data = new_s;
                doc.nodes[prev].aux = (old_l + s.len) as! u32;
                doc.nodes[prev].flags = doc.nodes[prev].flags & (~dom::FLAG_TEXT_IN_INPUT);
                return;
            }
            if (doc.nodes[prev].data as i64) + doc.nodes[prev].aux == doc.text_buf.len {
                doc.text_buf.append(s);
                doc.nodes[prev].aux += s.len as! u32;
                return;
            }
            let old_s: i64 = doc.nodes[prev].data;
            let old_l: i64 = doc.nodes[prev].aux;
            let new_s = doc.text_buf.len as! u32;
            for k in old_l { doc.text_buf.push(doc.text_buf[old_s + k]); }
            doc.text_buf.append(s);
            doc.nodes[prev].data = new_s;
            doc.nodes[prev].aux = (old_l + s.len) as! u32;
            return;
        }
        let idx = if from_source {
            dom::create_text_from_source(doc, src_start, s.len as! u32)
        } else {
            dom::create_text_dense(doc, s)
        };
        ensure_last_ch(idx);
        fast_insert_before(p, idx, ref_idx);
    }

    fn insert_text_at_target(s: const u8[:]) {
        insert_text_ref(s, false, 0);
    }

    fn create_el_ns(tid: u16, ns: u8, attrs: html::StreamAttr[:], scratch: const u8[:]) -> u32 {
        let idx = dom::create_node_dense(doc, dom::KIND_ELEMENT, tid, 0, 0, dom::make_ns_flags(ns));
        ensure_last_ch(idx);
        if attrs.len > 0 {
            let astart = doc.attrs.len as! u32;
            for ai in attrs.len {
                var aname = html::ref_slice(input, scratch, attrs[ai].name);
                if ns == dom::NS_SVG {
                    aname = foreign::adjust_svg_attr(aname);
                    aname = foreign::adjust_foreign_attr(aname);
                } else if ns == dom::NS_MATHML {
                    aname = foreign::adjust_mathml_attr(aname);
                    aname = foreign::adjust_foreign_attr(aname);
                }
                let aval = html::ref_slice(input, scratch, attrs[ai].value);
                dom::push_attr(doc, aname, aval);
            }
            doc.nodes[idx].data = astart;
            doc.nodes[idx].aux = attrs.len as! u32;
        }
        return idx;
    }

    fn insert_el_ns(tid: u16, ns: u8, attrs: html::StreamAttr[:], scratch: const u8[:]) -> u32 {
        let idx = create_el_ns(tid, ns, attrs, scratch);
        insert_node_at_target(idx);
        open_el.push(idx);
        return idx;
    }

    fn insert_el(tid: u16, attrs: html::StreamAttr[:], scratch: const u8[:]) -> u32 {
        insert_el_ns(tid, dom::NS_HTML, attrs, scratch)
    }

    fn insert_empty_el(tid: u16) -> u32 {
        let idx = dom::create_node_dense(doc, dom::KIND_ELEMENT, tid, 0, 0, 0);
        ensure_last_ch(idx);
        insert_node_at_target(idx);
        open_el.push(idx);
        return idx;
    }

    fn handle_eof_in_template() -> bool {
        if template_modes.len == 0 || !has_on_stack(t.template) { return false; }
        pop_until(t.template);
        clear_afe_to_marker();
        template_modes.pop();
        reset_insertion_mode();
        return true;
    }

    fn insert_template_el(attrs: html::StreamAttr[:], scratch: const u8[:]) {
        let idx = insert_el(t.template, attrs, scratch);
        let frag = dom::create_node_dense(doc, dom::KIND_FRAGMENT, 0, 0, 0, 0);
        ensure_last_ch(frag);
        fast_append(idx, frag);
        push_afe_marker();
        mode = Mode.InTemplate;
        template_modes.push(Mode.InTemplate);
    }

    fn insert_comment(data: const u8[:], at_root: bool) {
        let idx = dom::create_comment_dense(doc, data);
        ensure_last_ch(idx);
        if at_root {
            fast_append(root_idx, idx);
        } else {
            insert_node_at_target(idx);
        }
    }

    fn insert_pi(target: const u8[:], data: const u8[:], at_root: bool) {
        let idx = dom::create_pi_dense(doc, target, data);
        ensure_last_ch(idx);
        if at_root {
            fast_append(root_idx, idx);
        } else {
            insert_node_at_target(idx);
        }
    }

    // --- Active Formatting Elements & Adoption Agency Algorithm (13.2.6.4.7) ---

    fn same_attrs(a_idx: u32, b_idx: u32) -> bool {
        let al = doc.nodes[a_idx].aux;
        let bl = doc.nodes[b_idx].aux;
        if al != bl { return false; }
        let as0: i64 = doc.nodes[a_idx].data;
        let bs0: i64 = doc.nodes[b_idx].data;
        for i in al {
            let aa = doc.attrs[as0 + i];
            var found = false;
            for j in bl {
                let ba = doc.attrs[bs0 + j];
                if aa.name_id == ba.name_id && dom::attr_value(doc, aa) == dom::attr_value(doc, ba) {
                    found = true;
                    break;
                }
            }
            if !found { return false; }
        }
        return true;
    }

    fn push_afe(node_idx: u32) {
        // Noah's Ark clause: at most 3 matching entries after the last marker
        var matches: i64 = 0;
        var earliest: i64 = -1;
        var i = afe.len - 1;
        while i >= 0 {
            if afe[i].is_marker { break; }
            let other = afe[i].node;
            if doc.nodes[other].tag == doc.nodes[node_idx].tag && same_attrs(other, node_idx) {
                matches++;
                earliest = i;
            }
            i--;
        }
        if matches >= 3 && earliest >= 0 {
            for k in earliest..afe.len - 1 { afe[k] = afe[k + 1]; }
            afe.pop();
        }
        afe.push(AfeEntry { is_marker: false, node: node_idx });
    }

    fn push_afe_marker() {
        afe.push(AfeEntry { is_marker: true, node: dom::NONE });
    }

    fn clear_afe_to_marker() {
        while afe.len > 0 {
            let e = afe.pop();
            if e.is_marker { break; }
        }
    }

    fn find_in_stack(node_idx: u32) -> i64 {
        var i = open_el.len - 1;
        while i >= 0 {
            if open_el[i] == node_idx { return i; }
            i--;
        }
        return -1;
    }

    fn remove_from_stack(node_idx: u32) {
        let pos = find_in_stack(node_idx);
        if pos >= 0 {
            for k in pos..open_el.len - 1 { open_el[k] = open_el[k + 1]; }
            open_el.pop();
        }
    }

    fn find_in_afe(node_idx: u32) -> i64 {
        var i = afe.len - 1;
        while i >= 0 {
            if !afe[i].is_marker && afe[i].node == node_idx { return i; }
            i--;
        }
        return -1;
    }

    fn remove_from_afe_at(pos: i64) {
        for k in pos..afe.len - 1 { afe[k] = afe[k + 1]; }
        afe.pop();
    }

    fn find_afe_by_tag(tid: u16) -> i64 {
        var i = afe.len - 1;
        while i >= 0 {
            if afe[i].is_marker { return -1; }
            if doc.nodes[afe[i].node].tag == tid { return i; }
            i--;
        }
        return -1;
    }

    fn reconstruct_afe() {
        if afe.len == 0 { return; }
        let last = afe[afe.len - 1];
        if last.is_marker || find_in_stack(last.node) >= 0 { return; }

        var idx = afe.len - 1;
        loop {
            if idx == 0 { break; }
            let prev = afe[idx - 1];
            if prev.is_marker || find_in_stack(prev.node) >= 0 { break; }
            idx--;
        }
        while idx < afe.len {
            let cloned = dom::clone_element(doc, afe[idx].node);
            ensure_last_ch(cloned);
            insert_node_at_target(cloned);
            open_el.push(cloned);
            afe[idx].node = cloned;
            idx++;
        }
    }

    fn any_other_end_tag_in_body(tid: u16) {
        var i = open_el.len - 1;
        while i >= 0 {
            let n = open_el[i];
            let ntag = doc.nodes[n].tag;
            if ntag == tid {
                generate_implied_end_tags(tid);
                while open_el.len > 0 {
                    let popped = open_el.pop();
                    if popped == n { break; }
                }
                return;
            }
            if is_special(t, ntag) { return; }
            i--;
        }
    }

    fn adoption_agency(subject: u16) {
        if current_tag() == subject && find_in_afe(current_node()) < 0 {
            open_el.pop();
            return;
        }
        var outer: i64 = 0;
        while outer < 8 {
            outer++;
            let fmt_afe_idx = find_afe_by_tag(subject);
            if fmt_afe_idx < 0 {
                any_other_end_tag_in_body(subject);
                return;
            }
            let fmt_el = afe[fmt_afe_idx].node;
            let fmt_stack_idx = find_in_stack(fmt_el);
            if fmt_stack_idx < 0 {
                remove_from_afe_at(fmt_afe_idx);
                return;
            }
            if !in_scope(subject, SCOPE_DEFAULT) {
                return;
            }

            // Find furthest block: first special element in stack below fmt_el
            var fb_stack_idx: i64 = -1;
            var si = fmt_stack_idx + 1;
            while si < open_el.len {
                if is_special(t, doc.nodes[open_el[si]].tag) {
                    fb_stack_idx = si;
                    break;
                }
                si++;
            }

            if fb_stack_idx < 0 {
                while open_el.len > 0 {
                    let popped = open_el.pop();
                    if popped == fmt_el { break; }
                }
                let cur_afe = find_in_afe(fmt_el);
                if cur_afe >= 0 { remove_from_afe_at(cur_afe); }
                return;
            }

            let furthest_block = open_el[fb_stack_idx];
            let common_ancestor = open_el[fmt_stack_idx - 1];
            var bookmark = fmt_afe_idx;
            var node_stack_idx = fb_stack_idx;
            var last_node = furthest_block;

            var inner: i64 = 0;
            loop {
                inner++;
                node_stack_idx--;
                let node = open_el[node_stack_idx];
                if node == fmt_el { break; }

                var node_afe_idx = find_in_afe(node);
                if inner > 3 && node_afe_idx >= 0 {
                    remove_from_afe_at(node_afe_idx);
                    if node_afe_idx < bookmark { bookmark--; }
                    node_afe_idx = -1;
                }
                if node_afe_idx < 0 {
                    remove_from_stack(node);
                    continue;
                }

                let new_el = dom::clone_element(doc, node);
                ensure_last_ch(new_el);
                afe[node_afe_idx].node = new_el;
                open_el[node_stack_idx] = new_el;

                if last_node == furthest_block {
                    bookmark = node_afe_idx + 1;
                }
                fast_append(new_el, last_node);
                last_node = new_el;
            }

            // Insert last_node into common_ancestor (with foster parenting or <template> fragment if needed)
            if foster_parenting && is_table_foster_parent(t, doc.nodes[common_ancestor].tag) {
                insert_node_at_target(last_node);
            } else if dom::node_ns(doc.nodes[common_ancestor]) == dom::NS_HTML && doc.nodes[common_ancestor].tag == t.template {
                fast_append(doc.nodes[common_ancestor].first_child, last_node);
            } else {
                fast_append(common_ancestor, last_node);
            }

            let new_fmt = dom::clone_element(doc, fmt_el);
            ensure_last_ch(new_fmt);
            // Move all children of furthest_block into new_fmt
            while doc.nodes[furthest_block].first_child != dom::NONE {
                let ch = doc.nodes[furthest_block].first_child;
                fast_append(new_fmt, ch);
            }
            fast_append(furthest_block, new_fmt);

            // Replace fmt_el in AFE at bookmark
            let old_afe = find_in_afe(fmt_el);
            if old_afe >= 0 {
                remove_from_afe_at(old_afe);
                if old_afe < bookmark { bookmark--; }
            }
            // Insert new_fmt at bookmark in afe
            afe.push(AfeEntry { is_marker: false, node: new_fmt });
            var bi = afe.len - 1;
            while bi > bookmark {
                afe[bi] = afe[bi - 1];
                bi--;
            }
            afe[bookmark] = AfeEntry { is_marker: false, node: new_fmt };

            // Remove fmt_el from stack and insert new_fmt right after furthest_block
            remove_from_stack(fmt_el);
            let fb_pos = find_in_stack(furthest_block);
            let ins_pos = fb_pos + 1;
            open_el.push(new_fmt);
            var ki = open_el.len - 1;
            while ki > ins_pos {
                open_el[ki] = open_el[ki - 1];
                ki--;
            }
            open_el[ins_pos] = new_fmt;
        }
    }

    // --- Table & Select helpers ---

    fn clear_stack_to_table_context() {
        while open_el.len > 0 {
            let tid = doc.nodes[open_el[open_el.len - 1]].tag;
            if tid == t.table || tid == t.template || tid == t.html { break; }
            open_el.pop();
        }
    }

    fn clear_stack_to_table_body_context() {
        while open_el.len > 0 {
            let tid = doc.nodes[open_el[open_el.len - 1]].tag;
            if tid == t.tbody || tid == t.tfoot || tid == t.thead || tid == t.template || tid == t.html { break; }
            open_el.pop();
        }
    }

    fn clear_stack_to_table_row_context() {
        while open_el.len > 0 {
            let tid = doc.nodes[open_el[open_el.len - 1]].tag;
            if tid == t.tr || tid == t.template || tid == t.html { break; }
            open_el.pop();
        }
    }

    fn close_p_if_in_button_scope() {
        if in_scope(t.p, SCOPE_BUTTON) {
            generate_implied_end_tags(t.p);
            pop_until(t.p);
        }
    }

    fn close_cell() {
        generate_implied_end_tags(0);
        while open_el.len > 0 {
            let tid = doc.nodes[open_el.pop()].tag;
            if tid == t.td || tid == t.th { break; }
        }
        clear_afe_to_marker();
        mode = Mode.InRow;
    }

    fn reset_insertion_mode() {
        var i = open_el.len - 1;
        while i >= 0 {
            let last = i == 0;
            let tid = doc.nodes[open_el[i]].tag;
            if tid == t.select {
                if !last {
                    var anc = i;
                    while anc > 0 {
                        anc--;
                        let atid = doc.nodes[open_el[anc]].tag;
                        if atid == t.template { break; }
                        if atid == t.table { mode = Mode.InSelectInTable; return; }
                    }
                }
                mode = Mode.InSelect;
                return;
            }
            if (tid == t.td || tid == t.th) && !last { mode = Mode.InCell; return; }
            if tid == t.tr { mode = Mode.InRow; return; }
            if tid == t.tbody || tid == t.thead || tid == t.tfoot { mode = Mode.InTableBody; return; }
            if tid == t.caption { mode = Mode.InCaption; return; }
            if tid == t.colgroup { mode = Mode.InColumnGroup; return; }
            if tid == t.table { mode = Mode.InTable; return; }
            if tid == t.template {
                mode = if template_modes.len > 0 { template_modes[template_modes.len - 1] } else { Mode.InTemplate };
                return;
            }
            if tid == t.head && !last { mode = Mode.InHead; return; }
            if tid == t.body { mode = Mode.InBody; return; }
            if tid == t.frameset { mode = Mode.InFrameset; return; }
            if tid == t.html {
                mode = if head_el == dom::NONE { Mode.BeforeHead } else { Mode.AfterHead };
                return;
            }
            if last { mode = Mode.InBody; return; }
            i--;
        }
        mode = Mode.InBody;
    }

    fn enter_raw_text(tid: u16, attrs: html::StreamAttr[:], scratch: const u8[:], ctrl: html::StreamControl&, tok_state: html::State) {
        insert_el(tid, attrs, scratch);
        ctrl.state = tok_state;
        orig_mode = mode;
        mode = Mode.Text;
    }

    fn is_input_hidden(attrs: html::StreamAttr[:], scratch: const u8[:]) -> bool {
        for ai in attrs.len {
            if html::ref_slice(input, scratch, attrs[ai].name) == "type" {
                let v = html::ref_slice(input, scratch, attrs[ai].value);
                if v.len == 6 {
                    // case-insensitive "hidden"
                    let pat = "hidden";
                    var ok = true;
                    for k in 6 {
                        var b = v[k];
                        if b >= 'A' && b <= 'Z' { b = b + 32; }
                        if b != pat[k] { ok = false; break; }
                    }
                    if ok { return true; }
                }
            }
        }
        return false;
    }

    // --- Main WHATWG Token Dispatcher (recursive for reprocess) ---

    fn is_html_integration_point(idx: u32) -> bool {
        let n = doc.nodes[idx];
        let ns = dom::node_ns(n);
        let name = dom::interned_str(doc, n.tag);
        if ns == dom::NS_SVG {
            return foreign::is_svg_html_integration_tag(name);
        }
        if ns == dom::NS_MATHML && name == "annotation-xml" {
            let astart: i64 = n.data;
            for k in n.aux {
                let a = doc.attrs[astart + k];
                if dom::interned_str(doc, a.name_id) == "encoding" {
                    let v = dom::attr_value(doc, a);
                    if foreign::eq_ascii_ci(v, "text/html") || foreign::eq_ascii_ci(v, "application/xhtml+xml") {
                        return true;
                    }
                }
            }
        }
        return false;
    }

    fn is_mathml_text_integration_point(idx: u32) -> bool {
        let n = doc.nodes[idx];
        if dom::node_ns(n) != dom::NS_MATHML { return false; }
        return foreign::is_mathml_text_integration_tag(dom::interned_str(doc, n.tag));
    }

    fn process_in_body_chars_ref(s: const u8[:], from_source: bool, src_start: u32) {
        // Fast path: if no NUL bytes, single zero-copy insert!
        var has_nul = false;
        for c in s {
            if c == 0 { has_nul = true; break; }
            if !is_ws_byte(c) { frameset_ok = false; }
        }
        if !has_nul {
            if s.len > 0 {
                reconstruct_afe();
                insert_text_ref(s, from_source, src_start);
            }
            return;
        }
        var i: i64 = 0;
        while i < s.len {
            if s[i] == 0 { i++; continue; }
            let start = i;
            while i < s.len && s[i] != 0 {
                if !is_ws_byte(s[i]) { frameset_ok = false; }
                i++;
            }
            if i > start {
                reconstruct_afe();
                insert_text_ref(s[start..i], from_source, src_start + (start as! u32));
            }
        }
    }

    fn process_in_body_chars(s: const u8[:]) {
        process_in_body_chars_ref(s, false, 0);
    }

    fn process_token(
        tok: html::StreamToken,
        attrs: html::StreamAttr[:],
        scratch: const u8[:],
        ctrl: html::StreamControl&
    ) {
        // Handle leading LF stripping after <pre>, <listing>, <textarea>
        var char_override_active = false;
        var char_override_start: i64 = 0;
        var char_override_len: i64 = 0;
        var char_override_is_input = true;

        match tok.kind {
            Character => {
                if skip_leading_lf {
                    skip_leading_lf = false;
                    let s = html::ref_slice(input, scratch, tok.name);
                    if s.len > 0 && s[0] == '\n' {
                        if s.len == 1 { return; }
                        char_override_active = true;
                        char_override_start = (tok.name.start as i64) + 1;
                        char_override_len = s.len - 1;
                        char_override_is_input = tok.name.src == html::SRC_INPUT;
                    }
                }
            },
            _ => {
                skip_leading_lf = false;
            },
        }

        let cur_kind = tok.kind;

        fn cur_char_slice() -> const u8[:] {
            if char_override_active {
                if char_override_is_input {
                    return input[char_override_start..char_override_start + char_override_len];
                }
                return scratch[char_override_start..char_override_start + char_override_len];
            }
            return html::ref_slice(input, scratch, tok.name);
        }

        fn cur_char_is_source() -> bool {
            if char_override_active { return char_override_is_input; }
            return tok.name.src == html::SRC_INPUT;
        }

        fn cur_char_src_start() -> u32 {
            if char_override_active { return char_override_start as! u32; }
            return tok.name.start;
        }

        // Update tokenizer allow_cdata on exit based on current node's namespace
        defer {
            foster_parenting = false;
            ctrl.allow_cdata = open_el.len > 0 && dom::node_ns(doc.nodes[current_node()]) != dom::NS_HTML;
        }

        // WHATWG 13.2.6.1 Tree construction dispatcher: foreign content check
        if open_el.len > 0 {
            let acn = current_node();
            let acn_ns = dom::node_ns(doc.nodes[acn]);
            if acn_ns != dom::NS_HTML {
                var use_html_rules = false;
                match cur_kind {
                    Eof => { use_html_rules = true; },
                    Character => {
                        if is_mathml_text_integration_point(acn) || is_html_integration_point(acn) {
                            use_html_rules = true;
                        }
                    },
                    StartTag => {
                        let raw_name = html::ref_slice(input, scratch, tok.name);
                        if is_mathml_text_integration_point(acn) && raw_name != "mglyph" && raw_name != "malignmark" {
                            use_html_rules = true;
                        } else if acn_ns == dom::NS_MATHML && dom::interned_str(doc, doc.nodes[acn].tag) == "annotation-xml" && raw_name == "svg" {
                            use_html_rules = true;
                        } else if is_html_integration_point(acn) {
                            use_html_rules = true;
                        }
                    },
                    _ => {},
                }

                if !use_html_rules {
                    // WHATWG 13.2.6.5 Rules for parsing tokens in foreign content
                    match cur_kind {
                        Character => {
                            let s = cur_char_slice();
                            var has_nul = false;
                            for c in s {
                                if c == 0 { has_nul = true; break; }
                                if !is_ws_byte(c) { frameset_ok = false; }
                            }
                            if !has_nul {
                                insert_text_ref(s, cur_char_is_source(), cur_char_src_start());
                            } else {
                                var cleaned: u8[>..] = [];
                                for c in s {
                                    if c == 0 {
                                        html::push_cp(cleaned, html::REPLACEMENT_CHAR);
                                    } else {
                                        if !is_ws_byte(c) { frameset_ok = false; }
                                        cleaned.push(c);
                                    }
                                }
                                insert_text_at_target(cleaned);
                            }
                            return;
                        },
                        Comment => {
                            insert_comment(html::ref_slice(input, scratch, tok.name), false);
                            return;
                        },
                        ProcessingInstruction => {
                            insert_pi(html::ref_slice(input, scratch, tok.name), html::ref_slice(input, scratch, tok.public_id), false);
                            return;
                        },
                        Doctype => { return; },
                        StartTag => {
                            let raw_name = html::ref_slice(input, scratch, tok.name);
                            var is_breakout = foreign::is_breakout_tag(raw_name);
                            if !is_breakout && raw_name == "font" {
                                for ai in attrs.len {
                                    let an = html::ref_slice(input, scratch, attrs[ai].name);
                                    if an == "color" || an == "face" || an == "size" {
                                        is_breakout = true;
                                        break;
                                    }
                                }
                            }
                            if is_breakout {
                                while open_el.len > 0 {
                                    let top = current_node();
                                    if dom::node_ns(doc.nodes[top]) == dom::NS_HTML ||
                                       is_html_integration_point(top) ||
                                       is_mathml_text_integration_point(top) {
                                        break;
                                    }
                                    open_el.pop();
                                }
                                // Fall through to HTML insertion mode rules!
                            } else {
                                let adj_name = if acn_ns == dom::NS_SVG { foreign::adjust_svg_tag(raw_name) } else { raw_name };
                                let tid = dom::intern(doc, adj_name) as! u16;
                                insert_el_ns(tid, acn_ns, attrs, scratch);
                                if tok.flag { open_el.pop(); }
                                return;
                            }
                        },
                        EndTag => {
                            let raw_name = html::ref_slice(input, scratch, tok.name);
                            if raw_name == "script" && acn_ns == dom::NS_SVG && dom::interned_str(doc, doc.nodes[acn].tag) == "script" {
                                open_el.pop();
                                return;
                            }
                            var idx_i = open_el.len - 1;
                            var matched = false;
                            while idx_i >= 0 {
                                let node_idx = open_el[idx_i];
                                if idx_i != open_el.len - 1 && dom::node_ns(doc.nodes[node_idx]) == dom::NS_HTML {
                                    break;
                                }
                                let nname = dom::interned_str(doc, doc.nodes[node_idx].tag);
                                if foreign::eq_ascii_ci(nname, raw_name) {
                                    while open_el.len > idx_i { open_el.pop(); }
                                    matched = true;
                                    break;
                                }
                                idx_i--;
                            }
                            if matched { return; }
                            // Not matched in foreign stack -> fall through to HTML rules!
                        },
                        _ => { return; },
                    }
                }
            }
        }

        // Reprocess loop (bounded; avoids recursion)
        var force_in_head = false;
        var force_in_body = false;
        var force_in_table = false;
        var force_in_select = false;

        loop {
            let active_mode = if force_in_head {
                Mode.InHead
            } else if force_in_body {
                Mode.InBody
            } else if force_in_table {
                Mode.InTable
            } else if force_in_select {
                Mode.InSelect
            } else {
                mode
            };
            force_in_head = false;
            force_in_body = false;
            force_in_table = false;
            force_in_select = false;

            match active_mode {
                Initial => {
                    match cur_kind {
                        Character => {
                            let s = cur_char_slice();
                            var ws_end: i64 = 0;
                            while ws_end < s.len && is_ws_byte(s[ws_end]) { ws_end++; }
                            if ws_end == s.len { return; }
                            // Non-whitespace: advance slice past leading ws and reprocess in BeforeHtml
                            if char_override_active {
                                char_override_start += ws_end;
                                char_override_len -= ws_end;
                            } else {
                                char_override_active = true;
                                char_override_start = tok.name.start + ws_end;
                                char_override_len = s.len - ws_end;
                                char_override_is_input = tok.name.src == html::SRC_INPUT;
                            }
                            mode = Mode.BeforeHtml;
                            continue;
                        },
                        Comment => {
                            let cdata = html::ref_slice(input, scratch, tok.name);
                            insert_comment(cdata, true);
                            return;
                        },
                        ProcessingInstruction => {
                            insert_pi(html::ref_slice(input, scratch, tok.name), html::ref_slice(input, scratch, tok.public_id), true);
                            return;
                        },
                        Doctype => {
                            let dname = if html::ref_is_null(tok.name) { "" } else { html::ref_slice(input, scratch, tok.name) };
                            let has_pub = !html::ref_is_null(tok.public_id);
                            let has_sys = !html::ref_is_null(tok.system_id);
                            let pub_s = if has_pub { html::ref_slice(input, scratch, tok.public_id) } else { "" };
                            let sys_s = if has_sys { html::ref_slice(input, scratch, tok.system_id) } else { "" };
                            let idx = dom::create_doctype_full_dense(doc, dname, pub_s, sys_s, has_pub, has_sys);
                            ensure_last_ch(idx);
                            fast_append(root_idx, idx);
                            if tok.flag || dname != "html" || has_pub || has_sys {
                                quirks_mode = true;
                            }
                            mode = Mode.BeforeHtml;
                            return;
                        },
                        _ => {
                            quirks_mode = true;
                            mode = Mode.BeforeHtml;
                            continue;
                        },
                    }
                },

                BeforeHtml => {
                    match cur_kind {
                        Doctype => { return; },
                        Comment => {
                            let cdata = html::ref_slice(input, scratch, tok.name);
                            insert_comment(cdata, true);
                            return;
                        },
                        ProcessingInstruction => {
                            insert_pi(html::ref_slice(input, scratch, tok.name), html::ref_slice(input, scratch, tok.public_id), true);
                            return;
                        },
                        Character => {
                            let s = cur_char_slice();
                            var ws_end: i64 = 0;
                            while ws_end < s.len && is_ws_byte(s[ws_end]) { ws_end++; }
                            if ws_end == s.len { return; }
                            if char_override_active {
                                char_override_start += ws_end;
                                char_override_len -= ws_end;
                            } else {
                                char_override_active = true;
                                char_override_start = tok.name.start + ws_end;
                                char_override_len = s.len - ws_end;
                                char_override_is_input = tok.name.src == html::SRC_INPUT;
                            }
                            insert_empty_el(t.html);
                            mode = Mode.BeforeHead;
                            continue;
                        },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.html {
                                insert_el(t.html, attrs, scratch);
                                mode = Mode.BeforeHead;
                                return;
                            }
                            insert_empty_el(t.html);
                            mode = Mode.BeforeHead;
                            continue;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.head || tid == t.body || tid == t.html || tid == t.br {
                                insert_empty_el(t.html);
                                mode = Mode.BeforeHead;
                                continue;
                            }
                            return;
                        },
                        _ => {
                            insert_empty_el(t.html);
                            mode = Mode.BeforeHead;
                            continue;
                        },
                    }
                },

                BeforeHead => {
                    match cur_kind {
                        Character => {
                            let s = cur_char_slice();
                            var ws_end: i64 = 0;
                            while ws_end < s.len && is_ws_byte(s[ws_end]) { ws_end++; }
                            if ws_end == s.len { return; }
                            if char_override_active {
                                char_override_start += ws_end;
                                char_override_len -= ws_end;
                            } else {
                                char_override_active = true;
                                char_override_start = tok.name.start + ws_end;
                                char_override_len = s.len - ws_end;
                                char_override_is_input = tok.name.src == html::SRC_INPUT;
                            }
                            head_el = insert_empty_el(t.head);
                            mode = Mode.InHead;
                            continue;
                        },
                        Comment => {
                            let cdata = html::ref_slice(input, scratch, tok.name);
                            insert_comment(cdata, false);
                            return;
                        },
                        ProcessingInstruction => {
                            insert_pi(html::ref_slice(input, scratch, tok.name), html::ref_slice(input, scratch, tok.public_id), false);
                            return;
                        },
                        Doctype => { return; },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.html {
                                force_in_body = true;
                                continue;
                            }
                            if tid == t.head {
                                head_el = insert_el(t.head, attrs, scratch);
                                mode = Mode.InHead;
                                return;
                            }
                            head_el = insert_empty_el(t.head);
                            mode = Mode.InHead;
                            continue;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.head || tid == t.body || tid == t.html || tid == t.br {
                                head_el = insert_empty_el(t.head);
                                mode = Mode.InHead;
                                continue;
                            }
                            return;
                        },
                        _ => {
                            head_el = insert_empty_el(t.head);
                            mode = Mode.InHead;
                            continue;
                        },
                    }
                },

                InHead => {
                    match cur_kind {
                        Character => {
                            let s = cur_char_slice();
                            var ws_end: i64 = 0;
                            while ws_end < s.len && is_ws_byte(s[ws_end]) { ws_end++; }
                            if ws_end > 0 {
                                insert_text_at_target(s[..ws_end]);
                            }
                            if ws_end == s.len { return; }
                            if char_override_active {
                                char_override_start += ws_end;
                                char_override_len -= ws_end;
                            } else {
                                char_override_active = true;
                                char_override_start = tok.name.start + ws_end;
                                char_override_len = s.len - ws_end;
                                char_override_is_input = tok.name.src == html::SRC_INPUT;
                            }
                            open_el.pop();
                            mode = Mode.AfterHead;
                            continue;
                        },
                        Comment => {
                            let cdata = html::ref_slice(input, scratch, tok.name);
                            insert_comment(cdata, false);
                            return;
                        },
                        ProcessingInstruction => {
                            insert_pi(html::ref_slice(input, scratch, tok.name), html::ref_slice(input, scratch, tok.public_id), false);
                            return;
                        },
                        Doctype => { return; },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.html { force_in_body = true; continue; }
                            if tid == t.base || tid == t.basefont || tid == t.bgsound || tid == t.link || tid == t.meta {
                                insert_el(tid, attrs, scratch);
                                open_el.pop();
                                return;
                            }
                            if tid == t.title {
                                enter_raw_text(tid, attrs, scratch, ctrl, html::State.RCDATA);
                                return;
                            }
                            if tid == t.noframes || tid == t.style {
                                enter_raw_text(tid, attrs, scratch, ctrl, html::State.RAWTEXT);
                                return;
                            }
                            if tid == t.noscript {
                                // scripting == false -> parse children in InHeadNoscript
                                insert_el(tid, attrs, scratch);
                                mode = Mode.InHeadNoscript;
                                return;
                            }
                            if tid == t.script {
                                enter_raw_text(tid, attrs, scratch, ctrl, html::State.ScriptData);
                                return;
                            }
                            if tid == t.template {
                                insert_template_el(attrs, scratch);
                                return;
                            }
                            if tid == t.head { return; }
                            open_el.pop();
                            mode = Mode.AfterHead;
                            continue;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.head {
                                open_el.pop();
                                mode = Mode.AfterHead;
                                return;
                            }
                            if tid == t.template {
                                if !has_on_stack(t.template) { return; }
                                generate_all_implied_end_tags();
                                pop_until(t.template);
                                clear_afe_to_marker();
                                if template_modes.len > 0 { template_modes.pop(); }
                                reset_insertion_mode();
                                return;
                            }
                            if tid == t.body || tid == t.html || tid == t.br {
                                open_el.pop();
                                mode = Mode.AfterHead;
                                continue;
                            }
                            return;
                        },
                        _ => {
                            open_el.pop();
                            mode = Mode.AfterHead;
                            continue;
                        },
                    }
                },

                InHeadNoscript => {
                    match cur_kind {
                        Doctype => { return; },
                        Comment => { force_in_head = true; continue; },
                        Character => {
                            let s = cur_char_slice();
                            var ws_end: i64 = 0;
                            while ws_end < s.len && is_ws_byte(s[ws_end]) { ws_end++; }
                            if ws_end > 0 {
                                insert_text_at_target(s[..ws_end]);
                            }
                            if ws_end == s.len { return; }
                            if char_override_active {
                                char_override_start += ws_end;
                                char_override_len -= ws_end;
                            } else {
                                char_override_active = true;
                                char_override_start = tok.name.start + ws_end;
                                char_override_len = s.len - ws_end;
                                char_override_is_input = tok.name.src == html::SRC_INPUT;
                            }
                            open_el.pop();
                            mode = Mode.InHead;
                            continue;
                        },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.html { force_in_body = true; continue; }
                            if tid == t.basefont || tid == t.bgsound || tid == t.link || tid == t.meta ||
                               tid == t.noframes || tid == t.style {
                                force_in_head = true;
                                continue;
                            }
                            if tid == t.head || tid == t.noscript { return; }
                            open_el.pop();
                            mode = Mode.InHead;
                            continue;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.noscript {
                                open_el.pop();
                                mode = Mode.InHead;
                                return;
                            }
                            if tid == t.br {
                                open_el.pop();
                                mode = Mode.InHead;
                                continue;
                            }
                            return;
                        },
                        _ => {
                            open_el.pop();
                            mode = Mode.InHead;
                            continue;
                        },
                    }
                },

                AfterHead => {
                    match cur_kind {
                        Character => {
                            let s = cur_char_slice();
                            var ws_end: i64 = 0;
                            while ws_end < s.len && is_ws_byte(s[ws_end]) { ws_end++; }
                            if ws_end > 0 {
                                insert_text_at_target(s[..ws_end]);
                            }
                            if ws_end == s.len { return; }
                            if char_override_active {
                                char_override_start += ws_end;
                                char_override_len -= ws_end;
                            } else {
                                char_override_active = true;
                                char_override_start = tok.name.start + ws_end;
                                char_override_len = s.len - ws_end;
                                char_override_is_input = tok.name.src == html::SRC_INPUT;
                            }
                            insert_empty_el(t.body);
                            mode = Mode.InBody;
                            continue;
                        },
                        Comment => {
                            let cdata = html::ref_slice(input, scratch, tok.name);
                            insert_comment(cdata, false);
                            return;
                        },
                        ProcessingInstruction => {
                            insert_pi(html::ref_slice(input, scratch, tok.name), html::ref_slice(input, scratch, tok.public_id), false);
                            return;
                        },
                        Doctype => { return; },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.html { force_in_body = true; continue; }
                            if tid == t.body {
                                insert_el(t.body, attrs, scratch);
                                frameset_ok = false;
                                mode = Mode.InBody;
                                return;
                            }
                            if tid == t.frameset {
                                insert_el(t.frameset, attrs, scratch);
                                mode = Mode.InFrameset;
                                return;
                            }
                            if tid == t.base || tid == t.basefont || tid == t.bgsound || tid == t.link ||
                               tid == t.meta || tid == t.noframes || tid == t.script || tid == t.style ||
                               tid == t.template || tid == t.title {
                                if head_el != dom::NONE {
                                    open_el.push(head_el);
                                    if tid == t.title {
                                        enter_raw_text(tid, attrs, scratch, ctrl, html::State.RCDATA);
                                    } else if tid == t.noframes || tid == t.style {
                                        enter_raw_text(tid, attrs, scratch, ctrl, html::State.RAWTEXT);
                                    } else if tid == t.script {
                                        enter_raw_text(tid, attrs, scratch, ctrl, html::State.ScriptData);
                                    } else if tid == t.template {
                                        insert_template_el(attrs, scratch);
                                    } else {
                                        insert_el(tid, attrs, scratch);
                                        open_el.pop();
                                    }
                                    remove_from_stack(head_el);
                                }
                                return;
                            }
                            if tid == t.head { return; }
                            insert_empty_el(t.body);
                            frameset_ok = true;
                            mode = Mode.InBody;
                            continue;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.template { force_in_head = true; continue; }
                            if tid == t.body || tid == t.html || tid == t.br {
                                insert_empty_el(t.body);
                                frameset_ok = true;
                                mode = Mode.InBody;
                                continue;
                            }
                            return;
                        },
                        _ => {
                            insert_empty_el(t.body);
                            frameset_ok = true;
                            mode = Mode.InBody;
                            continue;
                        },
                    }
                },

                InBody => {
                    match cur_kind {
                        Character => {
                            process_in_body_chars_ref(cur_char_slice(), cur_char_is_source(), cur_char_src_start());
                            return;
                        },
                        Comment => {
                            let cdata = html::ref_slice(input, scratch, tok.name);
                            insert_comment(cdata, false);
                            return;
                        },
                        ProcessingInstruction => {
                            insert_pi(html::ref_slice(input, scratch, tok.name), html::ref_slice(input, scratch, tok.public_id), false);
                            return;
                        },
                        Doctype => { return; },
                        Eof => {
                            if handle_eof_in_template() { continue; }
                            return;
                        },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.html {
                                if has_on_stack(t.template) { return; }
                                if open_el.len > 0 {
                                    let html_node = open_el[0];
                                    for ai in attrs.len {
                                        dom::add_attr_if_missing(doc, html_node,
                                            html::ref_slice(input, scratch, attrs[ai].name),
                                            html::ref_slice(input, scratch, attrs[ai].value));
                                    }
                                }
                                return;
                            }
                            if tid == t.base || tid == t.basefont || tid == t.bgsound || tid == t.link ||
                               tid == t.meta || tid == t.noframes || tid == t.script || tid == t.style ||
                               tid == t.template || tid == t.title {
                                if tid == t.template { frameset_ok = false; }
                                force_in_head = true;
                                continue;
                            }
                            if tid == t.body {
                                if open_el.len < 2 || doc.nodes[open_el[1]].tag != t.body || has_on_stack(t.template) { return; }
                                frameset_ok = false;
                                let body_node = open_el[1];
                                for ai in attrs.len {
                                    dom::add_attr_if_missing(doc, body_node,
                                        html::ref_slice(input, scratch, attrs[ai].name),
                                        html::ref_slice(input, scratch, attrs[ai].value));
                                }
                                return;
                            }
                            if tid == t.frameset {
                                if open_el.len < 2 || doc.nodes[open_el[1]].tag != t.body || !frameset_ok || has_on_stack(t.template) {
                                    return;
                                }
                                let body_node = open_el[1];
                                fast_unlink(body_node);
                                while open_el.len > 1 { open_el.pop(); }
                                insert_el(t.frameset, attrs, scratch);
                                mode = Mode.InFrameset;
                                return;
                            }
                            if tid == t.address || tid == t.article || tid == t.aside || tid == t.blockquote ||
                               tid == t.center || tid == t.details || tid == t.dialog || tid == t.dir ||
                               tid == t.div || tid == t.dl || tid == t.fieldset || tid == t.figcaption ||
                               tid == t.figure || tid == t.footer || tid == t.header || tid == t.hgroup ||
                               tid == t.main || tid == t.menu || tid == t.nav || tid == t.ol ||
                               tid == t.p || tid == t.search || tid == t.section || tid == t.summary || tid == t.ul {
                                close_p_if_in_button_scope();
                                insert_el(tid, attrs, scratch);
                                return;
                            }
                            if is_heading(t, tid) {
                                close_p_if_in_button_scope();
                                if is_heading(t, current_tag()) { open_el.pop(); }
                                insert_el(tid, attrs, scratch);
                                return;
                            }
                            if tid == t.pre || tid == t.listing {
                                close_p_if_in_button_scope();
                                insert_el(tid, attrs, scratch);
                                skip_leading_lf = true;
                                frameset_ok = false;
                                return;
                            }
                            if tid == t.form {
                                let in_tmpl = has_on_stack(t.template);
                                if form_el != dom::NONE && !in_tmpl { return; }
                                close_p_if_in_button_scope();
                                let fel = insert_el(t.form, attrs, scratch);
                                if !in_tmpl { form_el = fel; }
                                return;
                            }
                            if tid == t.li {
                                frameset_ok = false;
                                var i = open_el.len - 1;
                                while i >= 0 {
                                    let ntag = doc.nodes[open_el[i]].tag;
                                    if ntag == t.li {
                                        generate_implied_end_tags(t.li);
                                        pop_until(t.li);
                                        break;
                                    }
                                    if is_special(t, ntag) && ntag != t.address && ntag != t.div && ntag != t.p {
                                        break;
                                    }
                                    i--;
                                }
                                close_p_if_in_button_scope();
                                insert_el(t.li, attrs, scratch);
                                return;
                            }
                            if tid == t.dd || tid == t.dt {
                                frameset_ok = false;
                                var i = open_el.len - 1;
                                while i >= 0 {
                                    let ntag = doc.nodes[open_el[i]].tag;
                                    if ntag == t.dd {
                                        generate_implied_end_tags(t.dd);
                                        pop_until(t.dd);
                                        break;
                                    }
                                    if ntag == t.dt {
                                        generate_implied_end_tags(t.dt);
                                        pop_until(t.dt);
                                        break;
                                    }
                                    if is_special(t, ntag) && ntag != t.address && ntag != t.div && ntag != t.p {
                                        break;
                                    }
                                    i--;
                                }
                                close_p_if_in_button_scope();
                                insert_el(tid, attrs, scratch);
                                return;
                            }
                            if tid == t.plaintext {
                                close_p_if_in_button_scope();
                                insert_el(t.plaintext, attrs, scratch);
                                ctrl.state = html::State.PLAINTEXT;
                                return;
                            }
                            if tid == t.button {
                                if in_scope(t.button, SCOPE_DEFAULT) {
                                    generate_implied_end_tags(0);
                                    pop_until(t.button);
                                }
                                reconstruct_afe();
                                insert_el(t.button, attrs, scratch);
                                frameset_ok = false;
                                return;
                            }
                            if tid == t.a {
                                let existing = find_afe_by_tag(t.a);
                                if existing >= 0 {
                                    let old_a = afe[existing].node;
                                    adoption_agency(t.a);
                                    let still_afe = find_in_afe(old_a);
                                    if still_afe >= 0 { remove_from_afe_at(still_afe); }
                                    remove_from_stack(old_a);
                                }
                                reconstruct_afe();
                                let el = insert_el(t.a, attrs, scratch);
                                push_afe(el);
                                return;
                            }
                            if tid == t.b || tid == t.big || tid == t.code || tid == t.em || tid == t.font ||
                               tid == t.i || tid == t.s || tid == t.small || tid == t.strike ||
                               tid == t.strong || tid == t.tt || tid == t.u {
                                reconstruct_afe();
                                let el = insert_el(tid, attrs, scratch);
                                push_afe(el);
                                return;
                            }
                            if tid == t.nobr {
                                reconstruct_afe();
                                if in_scope(t.nobr, SCOPE_DEFAULT) {
                                    adoption_agency(t.nobr);
                                    reconstruct_afe();
                                }
                                let el = insert_el(t.nobr, attrs, scratch);
                                push_afe(el);
                                return;
                            }
                            if tid == t.applet || tid == t.marquee || tid == t.object {
                                reconstruct_afe();
                                insert_el(tid, attrs, scratch);
                                push_afe_marker();
                                frameset_ok = false;
                                return;
                            }
                            if tid == t.table {
                                if !quirks_mode { close_p_if_in_button_scope(); }
                                insert_el(t.table, attrs, scratch);
                                frameset_ok = false;
                                mode = Mode.InTable;
                                return;
                            }
                            if tid == t.area || tid == t.br || tid == t.embed || tid == t.img ||
                               tid == t.keygen || tid == t.wbr {
                                reconstruct_afe();
                                insert_el(tid, attrs, scratch);
                                open_el.pop();
                                frameset_ok = false;
                                return;
                            }
                            if tid == t.input {
                                reconstruct_afe();
                                insert_el(t.input, attrs, scratch);
                                open_el.pop();
                                if !is_input_hidden(attrs, scratch) { frameset_ok = false; }
                                return;
                            }
                            if tid == t.param || tid == t.source || tid == t.track {
                                insert_el(tid, attrs, scratch);
                                open_el.pop();
                                return;
                            }
                            if tid == t.hr {
                                close_p_if_in_button_scope();
                                insert_el(t.hr, attrs, scratch);
                                open_el.pop();
                                frameset_ok = false;
                                return;
                            }
                            if tid == t.image {
                                reconstruct_afe();
                                insert_el(t.img, attrs, scratch);
                                open_el.pop();
                                frameset_ok = false;
                                return;
                            }
                            if tid == t.textarea {
                                insert_el(t.textarea, attrs, scratch);
                                skip_leading_lf = true;
                                ctrl.state = html::State.RCDATA;
                                orig_mode = mode;
                                frameset_ok = false;
                                mode = Mode.Text;
                                return;
                            }
                            if tid == t.xmp {
                                close_p_if_in_button_scope();
                                reconstruct_afe();
                                frameset_ok = false;
                                enter_raw_text(t.xmp, attrs, scratch, ctrl, html::State.RAWTEXT);
                                return;
                            }
                            if tid == t.iframe {
                                frameset_ok = false;
                                enter_raw_text(t.iframe, attrs, scratch, ctrl, html::State.RAWTEXT);
                                return;
                            }
                            if tid == t.noembed {
                                enter_raw_text(t.noembed, attrs, scratch, ctrl, html::State.RAWTEXT);
                                return;
                            }
                            if tid == t.select {
                                reconstruct_afe();
                                insert_el(t.select, attrs, scratch);
                                frameset_ok = false;
                                match mode {
                                    InTable => { mode = Mode.InSelectInTable; },
                                    InCaption => { mode = Mode.InSelectInTable; },
                                    InTableBody => { mode = Mode.InSelectInTable; },
                                    InRow => { mode = Mode.InSelectInTable; },
                                    InCell => { mode = Mode.InSelectInTable; },
                                    _ => { mode = Mode.InSelect; },
                                }
                                return;
                            }
                            if tid == t.optgroup || tid == t.option {
                                if current_tag() == t.option { open_el.pop(); }
                                reconstruct_afe();
                                insert_el(tid, attrs, scratch);
                                return;
                            }
                            if tid == t.rb || tid == t.rtc {
                                if in_scope(t.ruby, SCOPE_DEFAULT) {
                                    generate_implied_end_tags(0);
                                }
                                insert_el(tid, attrs, scratch);
                                return;
                            }
                            if tid == t.rp || tid == t.rt {
                                if in_scope(t.ruby, SCOPE_DEFAULT) {
                                    generate_implied_end_tags(t.rtc);
                                }
                                insert_el(tid, attrs, scratch);
                                return;
                            }
                            if tid == t.math {
                                reconstruct_afe();
                                insert_el_ns(t.math, dom::NS_MATHML, attrs, scratch);
                                if tok.flag { open_el.pop(); }
                                return;
                            }
                            if tid == t.svg {
                                reconstruct_afe();
                                insert_el_ns(t.svg, dom::NS_SVG, attrs, scratch);
                                if tok.flag { open_el.pop(); }
                                return;
                            }
                            if tid == t.caption || tid == t.col || tid == t.colgroup || tid == t.frame ||
                               tid == t.head || tid == t.tbody || tid == t.td || tid == t.tfoot ||
                               tid == t.th || tid == t.thead || tid == t.tr {
                                return;
                            }
                            reconstruct_afe();
                            insert_el(tid, attrs, scratch);
                            return;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.template {
                                force_in_head = true;
                                continue;
                            }
                            if tid == t.body {
                                if !in_scope(t.body, SCOPE_DEFAULT) { return; }
                                mode = Mode.AfterBody;
                                return;
                            }
                            if tid == t.html {
                                if !in_scope(t.body, SCOPE_DEFAULT) { return; }
                                mode = Mode.AfterBody;
                                continue;
                            }
                            if tid == t.address || tid == t.article || tid == t.aside || tid == t.blockquote ||
                               tid == t.button || tid == t.center || tid == t.details || tid == t.dialog ||
                               tid == t.dir || tid == t.div || tid == t.dl || tid == t.fieldset ||
                               tid == t.figcaption || tid == t.figure || tid == t.footer || tid == t.header ||
                               tid == t.hgroup || tid == t.listing || tid == t.main || tid == t.menu ||
                               tid == t.nav || tid == t.ol || tid == t.pre || tid == t.search ||
                               tid == t.section || tid == t.summary || tid == t.ul {
                                if !in_scope(tid, SCOPE_DEFAULT) { return; }
                                generate_implied_end_tags(0);
                                pop_until(tid);
                                return;
                            }
                            if tid == t.form {
                                if !has_on_stack(t.template) {
                                    let node = form_el;
                                    form_el = dom::NONE;
                                    if node == dom::NONE || !in_scope(t.form, SCOPE_DEFAULT) { return; }
                                    generate_implied_end_tags(0);
                                    remove_from_stack(node);
                                } else {
                                    if !in_scope(t.form, SCOPE_DEFAULT) { return; }
                                    generate_implied_end_tags(0);
                                    pop_until(t.form);
                                }
                                return;
                            }
                            if tid == t.p {
                                if !in_scope(t.p, SCOPE_BUTTON) {
                                    insert_empty_el(t.p);
                                }
                                generate_implied_end_tags(t.p);
                                pop_until(t.p);
                                return;
                            }
                            if tid == t.li {
                                if !in_scope(t.li, SCOPE_LIST_ITEM) { return; }
                                generate_implied_end_tags(t.li);
                                pop_until(t.li);
                                return;
                            }
                            if tid == t.dd || tid == t.dt {
                                if !in_scope(tid, SCOPE_DEFAULT) { return; }
                                generate_implied_end_tags(tid);
                                pop_until(tid);
                                return;
                            }
                            if is_heading(t, tid) {
                                if !heading_in_scope() { return; }
                                generate_implied_end_tags(0);
                                while open_el.len > 0 {
                                    if is_heading(t, doc.nodes[open_el.pop()].tag) { break; }
                                }
                                return;
                            }
                            if is_formatting(t, tid) {
                                adoption_agency(tid);
                                return;
                            }
                            if tid == t.applet || tid == t.marquee || tid == t.object {
                                if !in_scope(tid, SCOPE_DEFAULT) { return; }
                                generate_implied_end_tags(0);
                                pop_until(tid);
                                clear_afe_to_marker();
                                return;
                            }
                            if tid == t.br {
                                reconstruct_afe();
                                insert_empty_el(t.br);
                                open_el.pop();
                                frameset_ok = false;
                                return;
                            }
                            any_other_end_tag_in_body(tid);
                            return;
                        },
                        _ => { return; },
                    }
                },

                Text => {
                    match cur_kind {
                        Character => {
                            insert_text_ref(cur_char_slice(), cur_char_is_source(), cur_char_src_start());
                            return;
                        },
                        Eof => {
                            if open_el.len > 0 { open_el.pop(); }
                            mode = orig_mode;
                            continue;
                        },
                        EndTag => {
                            if open_el.len > 0 { open_el.pop(); }
                            mode = orig_mode;
                            return;
                        },
                        _ => { return; },
                    }
                },

                InTable => {
                    match cur_kind {
                        Character => {
                            if is_table_foster_parent(t, current_tag()) {
                                pending_table_chars.clear();
                                orig_mode = mode;
                                mode = Mode.InTableText;
                                continue;
                            }
                            foster_parenting = true;
                            process_in_body_chars(cur_char_slice());
                            foster_parenting = false;
                            return;
                        },
                        Comment => {
                            let cdata = html::ref_slice(input, scratch, tok.name);
                            insert_comment(cdata, false);
                            return;
                        },
                        ProcessingInstruction => {
                            insert_pi(html::ref_slice(input, scratch, tok.name), html::ref_slice(input, scratch, tok.public_id), false);
                            return;
                        },
                        Doctype => { return; },
                        Eof => {
                            if handle_eof_in_template() { continue; }
                            return;
                        },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.caption {
                                clear_stack_to_table_context();
                                push_afe_marker();
                                insert_el(t.caption, attrs, scratch);
                                mode = Mode.InCaption;
                                return;
                            }
                            if tid == t.colgroup {
                                clear_stack_to_table_context();
                                insert_el(t.colgroup, attrs, scratch);
                                mode = Mode.InColumnGroup;
                                return;
                            }
                            if tid == t.col {
                                clear_stack_to_table_context();
                                insert_empty_el(t.colgroup);
                                mode = Mode.InColumnGroup;
                                continue;
                            }
                            if tid == t.tbody || tid == t.tfoot || tid == t.thead {
                                clear_stack_to_table_context();
                                insert_el(tid, attrs, scratch);
                                mode = Mode.InTableBody;
                                return;
                            }
                            if tid == t.td || tid == t.th || tid == t.tr {
                                clear_stack_to_table_context();
                                insert_empty_el(t.tbody);
                                mode = Mode.InTableBody;
                                continue;
                            }
                            if tid == t.template {
                                force_in_head = true;
                                continue;
                            }
                            if tid == t.table {
                                if !in_scope(t.table, SCOPE_TABLE) { return; }
                                pop_until(t.table);
                                reset_insertion_mode();
                                continue;
                            }
                            if tid == t.style || tid == t.script || tid == t.template {
                                force_in_head = true;
                                continue;
                            }
                            if tid == t.input {
                                if is_input_hidden(attrs, scratch) {
                                    insert_el(t.input, attrs, scratch);
                                    open_el.pop();
                                    return;
                                }
                                foster_parenting = true;
                                force_in_body = true;
                                continue;
                            }
                            if tid == t.form {
                                if form_el != dom::NONE { return; }
                                form_el = insert_el(t.form, attrs, scratch);
                                open_el.pop();
                                return;
                            }
                            // Anything else: process using InBody rules with foster parenting enabled
                            foster_parenting = true;
                            force_in_body = true;
                            continue;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.template {
                                force_in_head = true;
                                continue;
                            }
                            if tid == t.table {
                                if !in_scope(t.table, SCOPE_TABLE) { return; }
                                pop_until(t.table);
                                reset_insertion_mode();
                                return;
                            }
                            if tid == t.body || tid == t.caption || tid == t.col || tid == t.colgroup ||
                               tid == t.html || tid == t.tbody || tid == t.td || tid == t.tfoot ||
                               tid == t.th || tid == t.thead || tid == t.tr {
                                return;
                            }
                            foster_parenting = true;
                            force_in_body = true;
                            continue;
                        },
                        _ => { return; },
                    }
                },

                InTableText => {
                    match cur_kind {
                        Character => {
                            let s = cur_char_slice();
                            for c in s {
                                if c != 0 { pending_table_chars.push(c); }
                            }
                            return;
                        },
                        _ => {
                            if pending_table_chars.len > 0 {
                                if is_all_ws(pending_table_chars) {
                                    insert_text_at_target(pending_table_chars);
                                } else {
                                    foster_parenting = true;
                                    process_in_body_chars(pending_table_chars);
                                    foster_parenting = false;
                                }
                                pending_table_chars.clear();
                            }
                            mode = orig_mode;
                            continue;
                        },
                    }
                },

                InCaption => {
                    match cur_kind {
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.caption || tid == t.col || tid == t.colgroup || tid == t.tbody ||
                               tid == t.td || tid == t.tfoot || tid == t.th || tid == t.thead || tid == t.tr {
                                if !in_scope(t.caption, SCOPE_TABLE) { return; }
                                generate_implied_end_tags(0);
                                pop_until(t.caption);
                                clear_afe_to_marker();
                                mode = Mode.InTable;
                                continue;
                            }
                            force_in_body = true;
                            continue;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.caption {
                                if !in_scope(t.caption, SCOPE_TABLE) { return; }
                                generate_implied_end_tags(0);
                                pop_until(t.caption);
                                clear_afe_to_marker();
                                mode = Mode.InTable;
                                return;
                            }
                            if tid == t.table {
                                if !in_scope(t.caption, SCOPE_TABLE) { return; }
                                generate_implied_end_tags(0);
                                pop_until(t.caption);
                                clear_afe_to_marker();
                                mode = Mode.InTable;
                                continue;
                            }
                            if tid == t.body || tid == t.col || tid == t.colgroup || tid == t.html ||
                               tid == t.tbody || tid == t.td || tid == t.tfoot || tid == t.th ||
                               tid == t.thead || tid == t.tr {
                                return;
                            }
                            force_in_body = true;
                            continue;
                        },
                        _ => {
                            force_in_body = true;
                            continue;
                        },
                    }
                },

                InColumnGroup => {
                    match cur_kind {
                        Character => {
                            let s = cur_char_slice();
                            var ws_end: i64 = 0;
                            while ws_end < s.len && is_ws_byte(s[ws_end]) { ws_end++; }
                            if ws_end > 0 { insert_text_at_target(s[..ws_end]); }
                            if ws_end == s.len { return; }
                            if char_override_active {
                                char_override_start += ws_end;
                                char_override_len -= ws_end;
                            } else {
                                char_override_active = true;
                                char_override_start = tok.name.start + ws_end;
                                char_override_len = s.len - ws_end;
                                char_override_is_input = tok.name.src == html::SRC_INPUT;
                            }
                            if current_tag() != t.colgroup { return; }
                            open_el.pop();
                            mode = Mode.InTable;
                            continue;
                        },
                        Comment => {
                            let cdata = html::ref_slice(input, scratch, tok.name);
                            insert_comment(cdata, false);
                            return;
                        },
                        ProcessingInstruction => {
                            insert_pi(html::ref_slice(input, scratch, tok.name), html::ref_slice(input, scratch, tok.public_id), false);
                            return;
                        },
                        Doctype => { return; },
                        Eof => {
                            if handle_eof_in_template() { continue; }
                            return;
                        },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.html { force_in_body = true; continue; }
                            if tid == t.col {
                                insert_el(t.col, attrs, scratch);
                                open_el.pop();
                                return;
                            }
                            if tid == t.template { force_in_head = true; continue; }
                            if current_tag() != t.colgroup { return; }
                            open_el.pop();
                            mode = Mode.InTable;
                            continue;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.colgroup {
                                if current_tag() != t.colgroup { return; }
                                open_el.pop();
                                mode = Mode.InTable;
                                return;
                            }
                            if tid == t.col { return; }
                            if tid == t.template { force_in_head = true; continue; }
                            if current_tag() != t.colgroup { return; }
                            open_el.pop();
                            mode = Mode.InTable;
                            continue;
                        },
                        _ => { return; },
                    }
                },

                InTableBody => {
                    match cur_kind {
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.tr {
                                clear_stack_to_table_body_context();
                                insert_el(t.tr, attrs, scratch);
                                mode = Mode.InRow;
                                return;
                            }
                            if tid == t.th || tid == t.td {
                                clear_stack_to_table_body_context();
                                insert_empty_el(t.tr);
                                mode = Mode.InRow;
                                continue;
                            }
                            if tid == t.caption || tid == t.col || tid == t.colgroup ||
                               tid == t.tbody || tid == t.tfoot || tid == t.thead {
                                if !in_scope(t.tbody, SCOPE_TABLE) && !in_scope(t.thead, SCOPE_TABLE) && !in_scope(t.tfoot, SCOPE_TABLE) {
                                    return;
                                }
                                clear_stack_to_table_body_context();
                                open_el.pop();
                                mode = Mode.InTable;
                                continue;
                            }
                            // Anything else: process using InTable rules
                            force_in_table = true;
                            continue;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.tbody || tid == t.tfoot || tid == t.thead {
                                if !in_scope(tid, SCOPE_TABLE) { return; }
                                clear_stack_to_table_body_context();
                                open_el.pop();
                                mode = Mode.InTable;
                                return;
                            }
                            if tid == t.table {
                                if !in_scope(t.tbody, SCOPE_TABLE) && !in_scope(t.thead, SCOPE_TABLE) && !in_scope(t.tfoot, SCOPE_TABLE) {
                                    return;
                                }
                                clear_stack_to_table_body_context();
                                open_el.pop();
                                mode = Mode.InTable;
                                continue;
                            }
                            if tid == t.body || tid == t.caption || tid == t.col || tid == t.colgroup ||
                               tid == t.html || tid == t.td || tid == t.th || tid == t.tr {
                                return;
                            }
                            force_in_table = true;
                            continue;
                        },
                        _ => {
                            force_in_table = true;
                            continue;
                        },
                    }
                },

                InRow => {
                    match cur_kind {
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.th || tid == t.td {
                                clear_stack_to_table_row_context();
                                insert_el(tid, attrs, scratch);
                                mode = Mode.InCell;
                                push_afe_marker();
                                return;
                            }
                            if tid == t.caption || tid == t.col || tid == t.colgroup || tid == t.tbody ||
                               tid == t.tfoot || tid == t.thead || tid == t.tr {
                                if !in_scope(t.tr, SCOPE_TABLE) { return; }
                                clear_stack_to_table_row_context();
                                open_el.pop();
                                mode = Mode.InTableBody;
                                continue;
                            }
                            force_in_table = true;
                            continue;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.tr {
                                if !in_scope(t.tr, SCOPE_TABLE) { return; }
                                clear_stack_to_table_row_context();
                                open_el.pop();
                                mode = Mode.InTableBody;
                                return;
                            }
                            if tid == t.table {
                                if !in_scope(t.tr, SCOPE_TABLE) { return; }
                                clear_stack_to_table_row_context();
                                open_el.pop();
                                mode = Mode.InTableBody;
                                continue;
                            }
                            if tid == t.tbody || tid == t.tfoot || tid == t.thead {
                                if !in_scope(tid, SCOPE_TABLE) || !in_scope(t.tr, SCOPE_TABLE) { return; }
                                clear_stack_to_table_row_context();
                                open_el.pop();
                                mode = Mode.InTableBody;
                                continue;
                            }
                            if tid == t.body || tid == t.caption || tid == t.col || tid == t.colgroup ||
                               tid == t.html || tid == t.td || tid == t.th {
                                return;
                            }
                            force_in_table = true;
                            continue;
                        },
                        _ => {
                            force_in_table = true;
                            continue;
                        },
                    }
                },

                InCell => {
                    match cur_kind {
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.td || tid == t.th {
                                if !in_scope(tid, SCOPE_TABLE) { return; }
                                generate_implied_end_tags(0);
                                pop_until(tid);
                                clear_afe_to_marker();
                                mode = Mode.InRow;
                                return;
                            }
                            if tid == t.body || tid == t.caption || tid == t.col || tid == t.colgroup || tid == t.html {
                                return;
                            }
                            if tid == t.table || tid == t.tbody || tid == t.tfoot || tid == t.thead || tid == t.tr {
                                if !in_scope(tid, SCOPE_TABLE) { return; }
                                close_cell();
                                continue;
                            }
                            force_in_body = true;
                            continue;
                        },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.caption || tid == t.col || tid == t.colgroup || tid == t.tbody ||
                               tid == t.td || tid == t.tfoot || tid == t.th || tid == t.thead || tid == t.tr {
                                if !in_scope(t.td, SCOPE_TABLE) && !in_scope(t.th, SCOPE_TABLE) { return; }
                                close_cell();
                                continue;
                            }
                            force_in_body = true;
                            continue;
                        },
                        _ => {
                            force_in_body = true;
                            continue;
                        },
                    }
                },

                InSelect => {
                    match cur_kind {
                        Character => {
                            let s = cur_char_slice();
                            var i: i64 = 0;
                            while i < s.len {
                                if s[i] == 0 { i++; continue; }
                                let st = i;
                                while i < s.len && s[i] != 0 { i++; }
                                if i > st { insert_text_at_target(s[st..i]); }
                            }
                            return;
                        },
                        Comment => {
                            let cdata = html::ref_slice(input, scratch, tok.name);
                            insert_comment(cdata, false);
                            return;
                        },
                        ProcessingInstruction => {
                            insert_pi(html::ref_slice(input, scratch, tok.name), html::ref_slice(input, scratch, tok.public_id), false);
                            return;
                        },
                        Doctype => { return; },
                        Eof => {
                            if handle_eof_in_template() { continue; }
                            return;
                        },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.html { force_in_body = true; continue; }
                            if tid == t.option {
                                if current_tag() == t.option { open_el.pop(); }
                                insert_el(t.option, attrs, scratch);
                                return;
                            }
                            if tid == t.optgroup {
                                if current_tag() == t.option { open_el.pop(); }
                                if current_tag() == t.optgroup { open_el.pop(); }
                                insert_el(t.optgroup, attrs, scratch);
                                return;
                            }
                            if tid == t.hr {
                                if current_tag() == t.option { open_el.pop(); }
                                if current_tag() == t.optgroup { open_el.pop(); }
                                insert_el(t.hr, attrs, scratch);
                                open_el.pop();
                                return;
                            }
                            if tid == t.select {
                                if !in_scope(t.select, SCOPE_SELECT) { return; }
                                pop_until(t.select);
                                reset_insertion_mode();
                                return;
                            }
                            if tid == t.input || tid == t.keygen || tid == t.textarea {
                                if !in_scope(t.select, SCOPE_SELECT) { return; }
                                pop_until(t.select);
                                reset_insertion_mode();
                                continue;
                            }
                            if tid == t.script || tid == t.template { force_in_head = true; continue; }
                            if tid == t.caption || tid == t.table || tid == t.tbody || tid == t.tfoot ||
                               tid == t.thead || tid == t.tr || tid == t.td || tid == t.th {
                                return;
                            }
                            // New HTML5 customizable <select> content model: delegate other elements to InBody
                            force_in_body = true;
                            continue;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.optgroup {
                                if current_tag() == t.option && open_el.len >= 2 && doc.nodes[open_el[open_el.len - 2]].tag == t.optgroup {
                                    open_el.pop();
                                }
                                if current_tag() == t.optgroup { open_el.pop(); }
                                return;
                            }
                            if tid == t.option {
                                if current_tag() == t.option { open_el.pop(); }
                                return;
                            }
                            if tid == t.select {
                                if !in_scope(t.select, SCOPE_SELECT) { return; }
                                pop_until(t.select);
                                reset_insertion_mode();
                                return;
                            }
                            if tid == t.template { force_in_head = true; continue; }
                            if tid == t.caption || tid == t.table || tid == t.tbody || tid == t.tfoot ||
                               tid == t.thead || tid == t.tr || tid == t.td || tid == t.th ||
                               tid == t.body || tid == t.html {
                                return;
                            }
                            force_in_body = true;
                            continue;
                        },
                        _ => { return; },
                    }
                },

                InSelectInTable => {
                    match cur_kind {
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.caption || tid == t.table || tid == t.tbody || tid == t.tfoot ||
                               tid == t.thead || tid == t.tr || tid == t.td || tid == t.th {
                                pop_until(t.select);
                                reset_insertion_mode();
                                continue;
                            }
                            force_in_select = true;
                            continue;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.caption || tid == t.table || tid == t.tbody || tid == t.tfoot ||
                               tid == t.thead || tid == t.tr || tid == t.td || tid == t.th {
                                if !in_scope(tid, SCOPE_TABLE) { return; }
                                pop_until(t.select);
                                reset_insertion_mode();
                                continue;
                            }
                            force_in_select = true;
                            continue;
                        },
                        _ => {
                            force_in_select = true;
                            continue;
                        },
                    }
                },

                InTemplate => {
                    match cur_kind {
                        Character => { force_in_body = true; continue; },
                        Comment => { force_in_body = true; continue; },
                        ProcessingInstruction => { force_in_body = true; continue; },
                        Doctype => { force_in_body = true; continue; },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.base || tid == t.basefont || tid == t.bgsound || tid == t.link ||
                               tid == t.meta || tid == t.noframes || tid == t.script || tid == t.style ||
                               tid == t.template || tid == t.title {
                                force_in_head = true;
                                continue;
                            }
                            if template_modes.len > 0 { template_modes.pop(); }
                            if tid == t.caption || tid == t.colgroup || tid == t.tbody || tid == t.tfoot || tid == t.thead {
                                mode = Mode.InTable;
                            } else if tid == t.col {
                                mode = Mode.InColumnGroup;
                            } else if tid == t.tr {
                                mode = Mode.InTableBody;
                            } else if tid == t.td || tid == t.th {
                                mode = Mode.InRow;
                            } else {
                                mode = Mode.InBody;
                            }
                            template_modes.push(mode);
                            continue;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.template {
                                force_in_head = true;
                                continue;
                            }
                            return;
                        },
                        Eof => {
                            if !has_on_stack(t.template) { return; }
                            pop_until(t.template);
                            clear_afe_to_marker();
                            if template_modes.len > 0 { template_modes.pop(); }
                            reset_insertion_mode();
                            continue;
                        },
                    }
                },

                AfterBody => {
                    match cur_kind {
                        Character => {
                            let s = cur_char_slice();
                            if is_all_ws(s) {
                                force_in_body = true;
                                continue;
                            }
                            mode = Mode.InBody;
                            continue;
                        },
                        Comment => {
                            let cdata = html::ref_slice(input, scratch, tok.name);
                            let idx = dom::create_comment_dense(doc, cdata);
                            ensure_last_ch(idx);
                            if open_el.len > 0 { fast_append(open_el[0], idx); } else { fast_append(root_idx, idx); }
                            return;
                        },
                        ProcessingInstruction => {
                            let idx = dom::create_pi_dense(doc, html::ref_slice(input, scratch, tok.name), html::ref_slice(input, scratch, tok.public_id));
                            ensure_last_ch(idx);
                            if open_el.len > 0 { fast_append(open_el[0], idx); } else { fast_append(root_idx, idx); }
                            return;
                        },
                        Doctype => { return; },
                        Eof => {
                            if handle_eof_in_template() { continue; }
                            return;
                        },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.html { force_in_body = true; continue; }
                            mode = Mode.InBody;
                            continue;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.html {
                                mode = Mode.AfterAfterBody;
                                return;
                            }
                            mode = Mode.InBody;
                            continue;
                        },
                        _ => { return; },
                    }
                },

                InFrameset => {
                    match cur_kind {
                        Character => {
                            let s = cur_char_slice();
                            for c in s {
                                if is_ws_byte(c) {
                                    var b: u8[1] = [c];
                                    insert_text_at_target(b);
                                }
                            }
                            return;
                        },
                        Comment => {
                            let cdata = html::ref_slice(input, scratch, tok.name);
                            insert_comment(cdata, false);
                            return;
                        },
                        ProcessingInstruction => {
                            insert_pi(html::ref_slice(input, scratch, tok.name), html::ref_slice(input, scratch, tok.public_id), false);
                            return;
                        },
                        Doctype => { return; },
                        Eof => {
                            if handle_eof_in_template() { continue; }
                            return;
                        },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.html { force_in_body = true; continue; }
                            if tid == t.frameset { insert_el(t.frameset, attrs, scratch); return; }
                            if tid == t.frame { insert_el(t.frame, attrs, scratch); open_el.pop(); return; }
                            if tid == t.noframes { force_in_head = true; continue; }
                            return;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.frameset {
                                if current_tag() == t.html { return; }
                                open_el.pop();
                                if current_tag() != t.frameset { mode = Mode.AfterFrameset; }
                                return;
                            }
                            return;
                        },
                        _ => { return; },
                    }
                },

                AfterFrameset => {
                    match cur_kind {
                        Character => {
                            let s = cur_char_slice();
                            for c in s {
                                if is_ws_byte(c) {
                                    var b: u8[1] = [c];
                                    insert_text_at_target(b);
                                }
                            }
                            return;
                        },
                        Comment => {
                            let cdata = html::ref_slice(input, scratch, tok.name);
                            insert_comment(cdata, false);
                            return;
                        },
                        ProcessingInstruction => {
                            insert_pi(html::ref_slice(input, scratch, tok.name), html::ref_slice(input, scratch, tok.public_id), false);
                            return;
                        },
                        Doctype => { return; },
                        Eof => {
                            if handle_eof_in_template() { continue; }
                            return;
                        },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.html { force_in_body = true; continue; }
                            if tid == t.noframes { force_in_head = true; continue; }
                            return;
                        },
                        EndTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.html { mode = Mode.AfterAfterFrameset; return; }
                            return;
                        },
                        _ => { return; },
                    }
                },

                AfterAfterBody => {
                    match cur_kind {
                        Comment => {
                            let cdata = html::ref_slice(input, scratch, tok.name);
                            insert_comment(cdata, true);
                            return;
                        },
                        ProcessingInstruction => {
                            insert_pi(html::ref_slice(input, scratch, tok.name), html::ref_slice(input, scratch, tok.public_id), true);
                            return;
                        },
                        Doctype => { force_in_body = true; continue; },
                        Character => {
                            if is_all_ws(cur_char_slice()) { force_in_body = true; continue; }
                            mode = Mode.InBody;
                            continue;
                        },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.html { force_in_body = true; continue; }
                            mode = Mode.InBody;
                            continue;
                        },
                        Eof => {
                            if handle_eof_in_template() { continue; }
                            return;
                        },
                        _ => {
                            mode = Mode.InBody;
                            continue;
                        },
                    }
                },

                AfterAfterFrameset => {
                    match cur_kind {
                        Comment => {
                            let cdata = html::ref_slice(input, scratch, tok.name);
                            insert_comment(cdata, true);
                            return;
                        },
                        ProcessingInstruction => {
                            insert_pi(html::ref_slice(input, scratch, tok.name), html::ref_slice(input, scratch, tok.public_id), true);
                            return;
                        },
                        Doctype => { force_in_body = true; continue; },
                        Character => {
                            if is_all_ws(cur_char_slice()) { force_in_body = true; continue; }
                            return;
                        },
                        StartTag => {
                            let tid = dom::intern(doc, html::ref_slice(input, scratch, tok.name)) as! u16;
                            if tid == t.html { force_in_body = true; continue; }
                            if tid == t.noframes { force_in_head = true; continue; }
                            return;
                        },
                        _ => { return; },
                    }
                },
            }
        }
    }

    var ctrl = html::StreamControl { state: html::State.Data, allow_cdata: false };
    html::tokenize_stream(input, ctrl, "") { tok, attrs, scratch =>
        process_token(tok, attrs, scratch, ctrl);
    };
}

// --- Tree & Text printing (for M0/M1 CLI) -----------------------------------

fn indent_str(out: u8[>..]&, depth: i64) {
    for i in depth { out.append("  "); }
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
    if doc.root_dense != dom::NONE {
        format_tree_node(doc, doc.root_dense, 0, out);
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
    if doc.root_dense != dom::NONE {
        extract_text_node(doc, doc.root_dense, out);
    }
}
