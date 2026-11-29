// Unit tests for Quill's indexed DOM, generational handles, compaction, and simplified tree builder.

import std;
import html from "../core/html";
import dom from "../core/dom";
import dom.builder;

fn test_node_sizeof() {
    let nsz = dom::node_sizeof();
    let hsz = dom::handle_sizeof();
    let ssz = dom::slot_sizeof();
    let asz = dom::attr_sizeof();
    print("sizeof(Node)=", nsz, " sizeof(Handle)=", hsz, " sizeof(SlotEntry)=", ssz, " sizeof(DomAttr)=", asz);
    assert(nsz == 32);
    assert(hsz == 8);
    assert(ssz == 8);
    assert(asz == 12);
}

fn test_string_interning() {
    var doc = dom::Document {};
    dom::init(doc);
    let a = dom::intern(doc, "div");
    let b = dom::intern(doc, "span");
    let c = dom::intern(doc, "div");
    let e = dom::intern(doc, "");
    assert(a != 0);
    assert(a != b);
    assert(a == c);
    assert(e == 0);
    assert(dom::interned_str(doc, a) == "div");
    assert(dom::interned_str(doc, b) == "span");
    print("test_string_interning: PASS");
}

fn test_generational_handles_and_compaction() {
    var doc = dom::Document {};
    dom::init(doc);

    let div1 = dom::create_element(doc, "div");
    let p1 = dom::create_element(doc, "p");
    let t1 = dom::create_text(doc, "first");
    let div2 = dom::create_element(doc, "div");
    let p2 = dom::create_element(doc, "p");
    let t2 = dom::create_text(doc, "second");

    dom::append_child(doc, doc.root_handle, div1);
    dom::append_child(doc, div1, p1);
    dom::append_child(doc, p1, t1);
    dom::append_child(doc, doc.root_handle, div2);
    dom::append_child(doc, div2, p2);
    dom::append_child(doc, p2, t2);

    assert(doc.live_count == 7); // root + 6 nodes
    assert(dom::is_valid(doc, div1));
    assert(dom::is_valid(doc, div2));

    // Delete div1 subtree (3 nodes: div1, p1, t1)
    let removed = dom::remove_subtree(doc, div1);
    assert(removed);
    assert(doc.live_count == 4);

    // Old handles to deleted subtree must be invalid
    assert(!dom::is_valid(doc, div1));
    assert(!dom::is_valid(doc, p1));
    assert(!dom::is_valid(doc, t1));

    // Reallocate a new node: reuses freed slot with bumped generation (ABA protection!)
    let reused = dom::create_element(doc, "section");
    dom::append_child(doc, doc.root_handle, reused);
    assert(dom::is_valid(doc, reused));
    // Old handle `div1` (even if its slot_id was reused!) MUST remain invalid due to generation mismatch
    assert(!dom::is_valid(doc, div1));
    assert(!dom::is_valid(doc, p1));
    assert(!dom::is_valid(doc, t1));
    if reused.slot_id == t1.slot_id || reused.slot_id == p1.slot_id || reused.slot_id == div1.slot_id {
        assert(reused.generation > 1);
    }

    // Compact the dense array: live nodes move to lower indices, slots[] updated, Handles stay valid!
    let pre_dense_len = doc.nodes.len;
    let pre_div2_idx = dom::resolve(doc, div2);
    dom::compact(doc);

    assert(doc.nodes.len == doc.live_count);
    assert(doc.nodes.len < pre_dense_len);
    assert(dom::hole_ratio(doc) == 0.0);

    // div2 moved to a lower dense index, yet the SAME external Handle still resolves to it!
    let post_div2_idx = dom::resolve(doc, div2);
    assert(post_div2_idx != dom::NONE);
    assert(post_div2_idx < pre_div2_idx);
    assert(dom::interned_str(doc, doc.nodes[post_div2_idx].tag) == "div");

    let post_t2_idx = dom::resolve(doc, t2);
    assert(post_t2_idx != dom::NONE);
    assert(dom::node_text(doc, post_t2_idx) == "second");

    // Stale handles still invalid after compaction
    assert(!dom::is_valid(doc, div1));
    assert(!dom::is_valid(doc, p1));
    assert(!dom::is_valid(doc, t1));

    // Text edit & attribute mutation
    assert(dom::set_text(doc, t2, "edited-second"));
    assert(dom::node_text(doc, dom::resolve(doc, t2)) == "edited-second");
    assert(dom::set_attr(doc, div2, "data-state", "ok"));
    assert(dom::set_attr(doc, div2, "data-state", "updated"));
    let d2_idx = dom::resolve(doc, div2);
    assert(doc.nodes[d2_idx].aux == 1);
    let a0 = doc.attrs[doc.nodes[d2_idx].data];
    assert(dom::interned_str(doc, a0.name_id) == "data-state");
    assert(dom::attr_value(doc, a0) == "updated");

    print("test_generational_handles_and_compaction: PASS");
}

fn test_simplified_tree_builder() {
    var doc = dom::Document {};
    let sample = "<!DOCTYPE html><html><head><title>Quill</title></head><body><div id=\"main\"><p>Hello &amp; welcome!<br>Line 2</p></div></body></html>";
    builder::build_document(sample, doc);

    assert(doc.live_count > 8);
    // Lazy slots: parsing allocates ZERO slots until a Handle is explicitly requested!
    assert(doc.slots.len == 0);
    let h = dom::handle_of_dense(doc, doc.root_dense);
    assert(doc.slots.len == 1);
    assert(dom::resolve(doc, h) == doc.root_dense);

    var txt: u8[>..] = [];
    builder::extract_text(doc, txt);
    assert(find(txt, "Hello & welcome!") >= 0);
    assert(find(txt, "Line 2") >= 0);
    print("test_simplified_tree_builder: PASS (live_nodes=", doc.live_count, ", slots=", doc.slots.len, ", mem=", dom::memory_bytes(doc), " B)");
}

fn test_trim_memory_and_tail_slot_aba() {
    var doc = dom::Document {};
    dom::init(doc);

    // Create live anchor nodes that must survive trim_memory untouched
    let anchor = dom::create_element(doc, "article");
    let anchor_txt = dom::create_text(doc, "must-survive-trim-intact");
    assert(dom::set_attr(doc, anchor, "data-key", "alive-42"));
    dom::append_child(doc, doc.root_handle, anchor);
    dom::append_child(doc, anchor, anchor_txt);

    // Allocate a large temporary subtree (> 512 KiB) so compact() triggers os::trim_memory()
    let big = dom::create_element(doc, "div");
    dom::append_child(doc, doc.root_handle, big);
    var last_tail = big;
    for i in 12000 {
        let item = dom::create_element(doc, "p");
        let txt = dom::create_text(doc, "temporary payload padding bytes to exceed 256 KiB threshold");
        dom::append_child(doc, item, txt);
        dom::append_child(doc, big, item);
        last_tail = txt;
    }
    let peak_slots = doc.slots.len;
    assert(peak_slots > 24000);

    // Delete the big subtree and compact -> must trim trailing slots AND call os::trim_memory()
    assert(dom::remove_subtree(doc, big));
    let trimmed = dom::compact(doc);
    assert(trimmed);
    assert(doc.slots.len < peak_slots);
    assert(doc.slots.len == 3); // root + anchor + anchor_txt

    // Verify live data is 100% intact after os::trim_memory()
    let aidx = dom::resolve(doc, anchor);
    let tidx = dom::resolve(doc, anchor_txt);
    assert(aidx != dom::NONE && tidx != dom::NONE);
    assert(dom::interned_str(doc, doc.nodes[aidx].tag) == "article");
    assert(dom::node_text(doc, tidx) == "must-survive-trim-intact");
    assert(dom::attr_value(doc, doc.attrs[doc.nodes[aidx].data]) == "alive-42");

    // Re-grow slots[] past last_tail.slot_id and verify old stale handle is STILL rejected (ABA-safe!)
    for i in 12005 {
        let n = dom::create_element(doc, "span");
        let t = dom::create_text(doc, "x");
        dom::append_child(doc, anchor, n);
        dom::append_child(doc, n, t);
    }
    assert(!dom::is_valid(doc, last_tail));

    // on_tab_frozen always compacts & trims safely while keeping live data intact
    dom::on_tab_frozen(doc);
    assert(dom::is_valid(doc, anchor));
    assert(dom::node_text(doc, dom::resolve(doc, anchor_txt)) == "must-survive-trim-intact");
    print("test_trim_memory_and_tail_slot_aba: PASS (slots trimmed ", peak_slots, " -> 3)");
}

fn main() {
    test_node_sizeof();
    test_string_interning();
    test_generational_handles_and_compaction();
    test_trim_memory_and_tail_slot_aba();
    test_simplified_tree_builder();
    print("ALL DOM TESTS PASSED");
}
