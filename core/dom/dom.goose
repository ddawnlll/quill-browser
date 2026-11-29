// Indexed DOM with 32-byte contiguous nodes, generational handles, string interning, and compaction.
// Monograf §5.

namespace dom;

import std;
import os;

let NONE: u32 = 0xFFFFFFFF;

let KIND_DOCUMENT: u8 = 0;
let KIND_ELEMENT: u8 = 1;
let KIND_TEXT: u8 = 2;
let KIND_COMMENT: u8 = 3;
let KIND_DOCTYPE: u8 = 4;
let KIND_DEAD: u8 = 255;

// Target: 32 bytes/node (7 * u32 + u16 + u8 + u8 = 32 bytes, naturally aligned).
struct Node {
    parent: u32,
    first_child: u32,
    next_sibling: u32,
    slot_id: u32,      // back-pointer into slots[] for O(1) compaction
    style: u32,        // shared style table index (reserved for M1)
    data: u32,         // Element: attr_start; Text/Comment/Doctype: text_start
    aux: u32,          // Element: attr_len;   Text/Comment/Doctype: text_len
    tag: u16,          // interned tag name ID (0 for non-element)
    kind: u8,          // KIND_*
    flags: u8,         // reserved
}

// External 64-bit generational handle (Monograf §5).
struct Handle {
    slot_id: u32,
    generation: u32,
}

// Stable indirection table entry: slot_id -> dense index in nodes[].
struct SlotEntry {
    generation: u32,
    dense_index: u32,  // NONE when slot is free
}

struct DomAttr {
    name_id: u32,
    val_start: u32,
    val_len: u32,
}

struct StrSpan {
    start: u32,
    len: u32,
    hash: u64,
}

root struct Document {
    // Contiguous node array (shrinkable on compaction)
    nodes: Node[>..<] = [],
    free_dense: u32[>..<] = [],

    // Generational handle indirection table (tail-shrinkable on compaction)
    slots: SlotEntry[>..<] = [],
    free_slots: u32[>..<] = [],
    min_new_generation: u32 = 1,

    // Element attributes & text content pools (repacked on compaction)
    attrs: DomAttr[>..<] = [],
    text_buf: u8[>..<] = [],

    // Interned string pool (tag names & attribute names)
    str_bytes: u8[>..] = [],
    str_spans: StrSpan[>..] = [],
    str_buckets: u32[>..<] = [],

    live_count: u32 = 0,
    peak_used_bytes: i64 = 0,
    root_handle: Handle = Handle { slot_id: 0, generation: 0 },
}

fn node_sizeof() -> i64 {
    var probe: Node[1] = [default<Node>()];
    return bytes_of(probe).len;
}

fn handle_sizeof() -> i64 {
    var probe: Handle[1] = [default<Handle>()];
    return bytes_of(probe).len;
}

fn slot_sizeof() -> i64 {
    var probe: SlotEntry[1] = [default<SlotEntry>()];
    return bytes_of(probe).len;
}

fn attr_sizeof() -> i64 {
    var probe: DomAttr[1] = [default<DomAttr>()];
    return bytes_of(probe).len;
}

fn init(doc: Document&) {
    doc.nodes.clear();
    doc.free_dense.clear();
    doc.slots.clear();
    doc.free_slots.clear();
    doc.attrs.clear();
    doc.text_buf.clear();
    doc.str_bytes.clear();
    doc.str_spans.clear();
    doc.str_buckets.clear();
    doc.live_count = 0;
    doc.min_new_generation = 1;
    doc.peak_used_bytes = 0;

    // Reserve intern ID 0 for empty string ""
    doc.str_spans.push(StrSpan { start: 0, len: 0, hash: 0 });
    doc.str_buckets.resize(64, NONE);

    // Create root Document node
    doc.root_handle = create_node(doc, KIND_DOCUMENT, 0, 0, 0);
}

// --- String interning pool --------------------------------------------------

fn str_grow(doc: Document&) {
    let new_cap = if doc.str_buckets.len == 0 { 64 } else { doc.str_buckets.len * 2 };
    doc.str_buckets.clear();
    doc.str_buckets.resize(new_cap, NONE);
    let mask = (new_cap - 1) as! u64;
    for id in 1..doc.str_spans.len {
        var b = (doc.str_spans[id].hash & mask) as! i64;
        while doc.str_buckets[b] != NONE {
            b = (b + 1) & (mask as! i64);
        }
        doc.str_buckets[b] = id as! u32;
    }
}

fn intern(doc: Document&, s: const u8[:]) -> u32 {
    if s.len == 0 { return 0; }
    if doc.str_spans.len * 2 >= doc.str_buckets.len {
        str_grow(doc);
    }
    let h = hash(s);
    let mask = (doc.str_buckets.len - 1) as! u64;
    var b = (h & mask) as! i64;
    loop {
        let existing = doc.str_buckets[b];
        if existing == NONE {
            let start = doc.str_bytes.len as! u32;
            doc.str_bytes.append(s);
            let id = doc.str_spans.len as! u32;
            doc.str_spans.push(StrSpan { start: start, len: s.len as! u32, hash: h });
            doc.str_buckets[b] = id;
            return id;
        }
        let sp = doc.str_spans[existing];
        if sp.hash == h && sp.len == (s.len as! u32) {
            let a: i64 = sp.start;
            if doc.str_bytes[a..a + sp.len] == s {
                return existing;
            }
        }
        b = (b + 1) & (mask as! i64);
    }
}

fn interned_str(doc: Document&, id: u32) -> const u8[:] {
    if id >= (doc.str_spans.len as! u32) { return ""; }
    let sp = doc.str_spans[id];
    let a: i64 = sp.start;
    return doc.str_bytes[a..a + sp.len];
}

// --- Generational handles & node allocation ---------------------------------

fn resolve(doc: Document&, h: Handle) -> u32 {
    if h.slot_id >= (doc.slots.len as! u32) { return NONE; }
    let entry = doc.slots[h.slot_id];
    if entry.generation != h.generation || entry.dense_index == NONE { return NONE; }
    return entry.dense_index;
}

fn is_valid(doc: Document&, h: Handle) -> bool {
    resolve(doc, h) != NONE
}

fn handle_of_dense(doc: Document&, dense_idx: u32) -> Handle {
    let sid = doc.nodes[dense_idx].slot_id;
    return Handle { slot_id: sid, generation: doc.slots[sid].generation };
}

fn create_node(doc: Document&, kind: u8, tag: u16, data: u32, aux: u32) -> Handle {
    var sid: u32 = 0;
    if doc.free_slots.len > 0 {
        sid = doc.free_slots.pop();
    } else {
        sid = doc.slots.len as! u32;
        doc.slots.push(SlotEntry { generation: doc.min_new_generation, dense_index: NONE });
    }

    var dense: u32 = 0;
    if doc.free_dense.len > 0 {
        dense = doc.free_dense.pop();
        doc.nodes[dense] = Node {
            parent: NONE,
            first_child: NONE,
            next_sibling: NONE,
            slot_id: sid,
            style: 0,
            data: data,
            aux: aux,
            tag: tag,
            kind: kind,
            flags: 0,
        };
    } else {
        dense = doc.nodes.len as! u32;
        doc.nodes.push(Node {
            parent: NONE,
            first_child: NONE,
            next_sibling: NONE,
            slot_id: sid,
            style: 0,
            data: data,
            aux: aux,
            tag: tag,
            kind: kind,
            flags: 0,
        });
    }

    doc.slots[sid].dense_index = dense;
    doc.live_count++;
    return Handle { slot_id: sid, generation: doc.slots[sid].generation };
}

fn create_element(doc: Document&, tag_name: const u8[:]) -> Handle {
    let tid = intern(doc, tag_name) as! u16;
    return create_node(doc, KIND_ELEMENT, tid, 0, 0);
}

fn create_text(doc: Document&, content: const u8[:]) -> Handle {
    let start = doc.text_buf.len as! u32;
    doc.text_buf.append(content);
    return create_node(doc, KIND_TEXT, 0, start, content.len as! u32);
}

fn create_comment(doc: Document&, content: const u8[:]) -> Handle {
    let start = doc.text_buf.len as! u32;
    doc.text_buf.append(content);
    return create_node(doc, KIND_COMMENT, 0, start, content.len as! u32);
}

fn create_doctype(doc: Document&, name: const u8[:]) -> Handle {
    let start = doc.text_buf.len as! u32;
    doc.text_buf.append(name);
    return create_node(doc, KIND_DOCTYPE, 0, start, name.len as! u32);
}

fn create_doctype_full(doc: Document&, name: const u8[:], pub_id: const u8[:], sys_id: const u8[:], has_pub: bool, has_sys: bool) -> Handle {
    let start = doc.text_buf.len as! u32;
    doc.text_buf.append(name);
    if (has_pub && pub_id.len > 0) || (has_sys && sys_id.len > 0) {
        doc.text_buf.append(" \"");
        if has_pub { doc.text_buf.append(pub_id); }
        doc.text_buf.append("\" \"");
        if has_sys { doc.text_buf.append(sys_id); }
        doc.text_buf.push('"');
    }
    let len = (doc.text_buf.len as! u32) - start;
    return create_node(doc, KIND_DOCTYPE, 0, start, len);
}

fn add_attr_if_missing(doc: Document&, idx: u32, name: const u8[:], value: const u8[:]) {
    if idx == NONE || doc.nodes[idx].kind != KIND_ELEMENT { return; }
    let nid = intern(doc, name);
    let astart: i64 = doc.nodes[idx].data;
    let alen: i64 = doc.nodes[idx].aux;
    for k in alen {
        if doc.attrs[astart + k].name_id == nid { return; }
    }
    let vs = doc.text_buf.len as! u32;
    doc.text_buf.append(value);
    let new_start = doc.attrs.len as! u32;
    for k in alen { doc.attrs.push(doc.attrs[astart + k]); }
    doc.attrs.push(DomAttr { name_id: nid, val_start: vs, val_len: value.len as! u32 });
    doc.nodes[idx].data = new_start;
    doc.nodes[idx].aux = (alen + 1) as! u32;
}

fn clone_element(doc: Document&, src_idx: u32) -> u32 {
    let tid = doc.nodes[src_idx].tag;
    let h = create_node(doc, KIND_ELEMENT, tid, 0, 0);
    let dst = resolve(doc, h);
    let astart: i64 = doc.nodes[src_idx].data;
    let alen: i64 = doc.nodes[src_idx].aux;
    if alen > 0 {
        let new_start = doc.attrs.len as! u32;
        for k in alen {
            let a = doc.attrs[astart + k];
            let old_vs: i64 = a.val_start;
            let new_vs = doc.text_buf.len as! u32;
            doc.text_buf.append(doc.text_buf[old_vs..old_vs + a.val_len]);
            doc.attrs.push(DomAttr { name_id: a.name_id, val_start: new_vs, val_len: a.val_len });
        }
        doc.nodes[dst].data = new_start;
        doc.nodes[dst].aux = alen as! u32;
    }
    return dst;
}

fn unlink_dense(doc: Document&, idx: u32) {
    let p = doc.nodes[idx].parent;
    if p == NONE { return; }
    var cur = doc.nodes[p].first_child;
    if cur == idx {
        doc.nodes[p].first_child = doc.nodes[idx].next_sibling;
    } else {
        while cur != NONE {
            let nxt = doc.nodes[cur].next_sibling;
            if nxt == idx {
                doc.nodes[cur].next_sibling = doc.nodes[idx].next_sibling;
                break;
            }
            cur = nxt;
        }
    }
    doc.nodes[idx].parent = NONE;
    doc.nodes[idx].next_sibling = NONE;
}

fn append_child_dense(doc: Document&, parent_idx: u32, child_idx: u32) {
    if doc.nodes[child_idx].parent != NONE { unlink_dense(doc, child_idx); }
    doc.nodes[child_idx].parent = parent_idx;
    doc.nodes[child_idx].next_sibling = NONE;
    let first = doc.nodes[parent_idx].first_child;
    if first == NONE {
        doc.nodes[parent_idx].first_child = child_idx;
    } else {
        var cur = first;
        while doc.nodes[cur].next_sibling != NONE {
            cur = doc.nodes[cur].next_sibling;
        }
        doc.nodes[cur].next_sibling = child_idx;
    }
}

fn insert_before_dense(doc: Document&, parent_idx: u32, child_idx: u32, ref_idx: u32) {
    if ref_idx == NONE {
        append_child_dense(doc, parent_idx, child_idx);
        return;
    }
    if doc.nodes[child_idx].parent != NONE { unlink_dense(doc, child_idx); }
    doc.nodes[child_idx].parent = parent_idx;
    let first = doc.nodes[parent_idx].first_child;
    if first == ref_idx {
        doc.nodes[child_idx].next_sibling = first;
        doc.nodes[parent_idx].first_child = child_idx;
        return;
    }
    var cur = first;
    while cur != NONE && doc.nodes[cur].next_sibling != ref_idx {
        cur = doc.nodes[cur].next_sibling;
    }
    if cur != NONE {
        doc.nodes[child_idx].next_sibling = ref_idx;
        doc.nodes[cur].next_sibling = child_idx;
    } else {
        append_child_dense(doc, parent_idx, child_idx);
    }
}

fn last_child_dense(doc: Document&, parent_idx: u32) -> u32 {
    var cur = doc.nodes[parent_idx].first_child;
    if cur == NONE { return NONE; }
    while doc.nodes[cur].next_sibling != NONE {
        cur = doc.nodes[cur].next_sibling;
    }
    return cur;
}

fn prev_sibling_dense(doc: Document&, idx: u32) -> u32 {
    let p = doc.nodes[idx].parent;
    if p == NONE { return NONE; }
    var cur = doc.nodes[p].first_child;
    if cur == idx { return NONE; }
    while cur != NONE && doc.nodes[cur].next_sibling != idx {
        cur = doc.nodes[cur].next_sibling;
    }
    return cur;
}

fn set_element_attrs(doc: Document&, h: Handle, attr_start: u32, attr_len: u32) {
    let idx = resolve(doc, h);
    if idx == NONE { return; }
    doc.nodes[idx].data = attr_start;
    doc.nodes[idx].aux = attr_len;
}

fn push_attr(doc: Document&, name: const u8[:], value: const u8[:]) {
    let nid = intern(doc, name);
    let vs = doc.text_buf.len as! u32;
    doc.text_buf.append(value);
    doc.attrs.push(DomAttr { name_id: nid, val_start: vs, val_len: value.len as! u32 });
}

fn set_text(doc: Document&, h: Handle, content: const u8[:]) -> bool {
    let idx = resolve(doc, h);
    if idx == NONE { return false; }
    let start = doc.text_buf.len as! u32;
    doc.text_buf.append(content);
    doc.nodes[idx].data = start;
    doc.nodes[idx].aux = content.len as! u32;
    return true;
}

fn set_attr(doc: Document&, h: Handle, name: const u8[:], value: const u8[:]) -> bool {
    let idx = resolve(doc, h);
    if idx == NONE || doc.nodes[idx].kind != KIND_ELEMENT { return false; }
    let nid = intern(doc, name);
    let vs = doc.text_buf.len as! u32;
    doc.text_buf.append(value);
    let astart: i64 = doc.nodes[idx].data;
    let alen: i64 = doc.nodes[idx].aux;
    for k in alen {
        if doc.attrs[astart + k].name_id == nid {
            doc.attrs[astart + k].val_start = vs;
            doc.attrs[astart + k].val_len = value.len as! u32;
            return true;
        }
    }
    // Attribute not present yet: append existing attrs + new attr at end of attrs[]
    let new_start = doc.attrs.len as! u32;
    for k in alen {
        doc.attrs.push(doc.attrs[astart + k]);
    }
    doc.attrs.push(DomAttr { name_id: nid, val_start: vs, val_len: value.len as! u32 });
    doc.nodes[idx].data = new_start;
    doc.nodes[idx].aux = (alen + 1) as! u32;
    return true;
}

fn node_text(doc: Document&, dense_idx: u32) -> const u8[:] {
    let n = doc.nodes[dense_idx];
    let a: i64 = n.data;
    return doc.text_buf[a..a + n.aux];
}

fn attr_value(doc: Document&, a: DomAttr) -> const u8[:] {
    let s: i64 = a.val_start;
    return doc.text_buf[s..s + a.val_len];
}

// --- Tree mutation ----------------------------------------------------------

fn append_child(doc: Document&, parent_h: Handle, child_h: Handle) -> bool {
    let p = resolve(doc, parent_h);
    let c = resolve(doc, child_h);
    if p == NONE || c == NONE { return false; }

    doc.nodes[c].parent = p;
    doc.nodes[c].next_sibling = NONE;

    let first = doc.nodes[p].first_child;
    if first == NONE {
        doc.nodes[p].first_child = c;
    } else {
        var cur = first;
        while doc.nodes[cur].next_sibling != NONE {
            cur = doc.nodes[cur].next_sibling;
        }
        doc.nodes[cur].next_sibling = c;
    }
    return true;
}

// Removes node and its entire subtree, bumping slot generations and pushing to free lists.
fn remove_subtree(doc: Document&, h: Handle) -> bool {
    let target = resolve(doc, h);
    if target == NONE { return false; }

    // Unlink from parent
    let p = doc.nodes[target].parent;
    if p != NONE {
        var cur = doc.nodes[p].first_child;
        if cur == target {
            doc.nodes[p].first_child = doc.nodes[target].next_sibling;
        } else {
            while cur != NONE {
                let nxt = doc.nodes[cur].next_sibling;
                if nxt == target {
                    doc.nodes[cur].next_sibling = doc.nodes[target].next_sibling;
                    break;
                }
                cur = nxt;
            }
        }
    }

    // Iterative DFS to mark entire subtree dead
    var stack: u32[>..<] = [];
    stack.push(target);
    while stack.len > 0 {
        let idx = stack.pop();
        var ch = doc.nodes[idx].first_child;
        while ch != NONE {
            stack.push(ch);
            ch = doc.nodes[ch].next_sibling;
        }
        let sid = doc.nodes[idx].slot_id;
        doc.slots[sid].generation++;
        doc.slots[sid].dense_index = NONE;
        doc.free_slots.push(sid);

        doc.nodes[idx].kind = KIND_DEAD;
        doc.nodes[idx].parent = NONE;
        doc.nodes[idx].first_child = NONE;
        doc.nodes[idx].next_sibling = NONE;
        doc.free_dense.push(idx);
        doc.live_count--;
    }
    return true;
}

// --- Compaction & memory accounting -----------------------------------------

fn hole_ratio(doc: Document&) -> f64 {
    if doc.nodes.len == 0 { return 0.0; }
    let dead = doc.nodes.len - doc.live_count;
    return (dead as f64) / doc.nodes.len;
}

// Packs live nodes, attrs, and text_buf densely, and trims trailing dead slots.
// Updates internal indices and slot_to_dense[] in place; external Handles stay valid.
// Calls os::trim_memory() if freed bytes exceed max(256 KiB, 25% of peak_used_bytes).
fn compact(doc: Document&) -> bool {
    let before_bytes = memory_bytes(doc);
    if before_bytes > doc.peak_used_bytes { doc.peak_used_bytes = before_bytes; }

    let old_len = doc.nodes.len;
    if old_len == 0 || doc.live_count == (old_len as! u32) { return false; }

    var old_to_new: u32[>..] = [];
    old_to_new.resize(old_len, NONE);

    var write_idx: u32 = 0;
    for i in old_len {
        if doc.nodes[i].kind != KIND_DEAD {
            old_to_new[i] = write_idx;
            write_idx++;
        }
    }

    // Repack live attrs and text_buf so memory stays O(live) under churn
    var new_attrs: DomAttr[>..] = [];
    var new_text: u8[>..] = [];

    for i in old_len {
        let dst = old_to_new[i];
        if dst == NONE { continue; }
        var n = doc.nodes[i];
        if n.parent != NONE { n.parent = old_to_new[n.parent]; }
        if n.first_child != NONE { n.first_child = old_to_new[n.first_child]; }
        if n.next_sibling != NONE { n.next_sibling = old_to_new[n.next_sibling]; }

        if n.kind == KIND_ELEMENT {
            if n.aux > 0 {
                let astart = new_attrs.len as! u32;
                let old_a: i64 = n.data;
                for k in n.aux {
                    let a = doc.attrs[old_a + k];
                    let vs = new_text.len as! u32;
                    let old_vs: i64 = a.val_start;
                    new_text.append(doc.text_buf[old_vs..old_vs + a.val_len]);
                    new_attrs.push(DomAttr { name_id: a.name_id, val_start: vs, val_len: a.val_len });
                }
                n.data = astart;
            } else {
                n.data = 0;
            }
        } else if n.kind == KIND_TEXT || n.kind == KIND_COMMENT || n.kind == KIND_DOCTYPE {
            if n.aux > 0 {
                let ts = new_text.len as! u32;
                let old_ts: i64 = n.data;
                new_text.append(doc.text_buf[old_ts..old_ts + n.aux]);
                n.data = ts;
            } else {
                n.data = 0;
            }
        }

        doc.nodes[dst] = n;
        doc.slots[n.slot_id].dense_index = dst;
    }

    doc.nodes.resize(write_idx, default<Node>());
    doc.free_dense.clear();

    doc.attrs.clear();
    doc.attrs.append(new_attrs);

    doc.text_buf.clear();
    doc.text_buf.append(new_text);

    // Trim trailing dead slots while preserving ABA safety via min_new_generation
    var new_slots_len = doc.slots.len;
    while new_slots_len > 0 && doc.slots[new_slots_len - 1].dense_index == NONE {
        let g = doc.slots[new_slots_len - 1].generation;
        if g >= doc.min_new_generation { doc.min_new_generation = g + 1; }
        new_slots_len--;
    }
    if new_slots_len < doc.slots.len {
        doc.slots.resize(new_slots_len, SlotEntry { generation: 0, dense_index: NONE });
        doc.free_slots.clear();
        for i in new_slots_len {
            if doc.slots[i].dense_index == NONE {
                doc.free_slots.push(i as! u32);
            }
        }
    }

    let after_bytes = memory_bytes(doc);
    let freed = before_bytes - after_bytes;
    let quarter_peak = doc.peak_used_bytes / 4;
    let threshold = if quarter_peak > 262144 { quarter_peak } else { 262144 };
    if freed > threshold {
        trim_memory();
        return true;
    }
    return false;
}

// Called when a tab transitions to Frozen ("Donmuş"): compacts and ALWAYS trims OS pages.
fn on_tab_frozen(doc: Document&) {
    compact(doc);
    trim_memory();
}

// Total active bytes held by the Document's contiguous arrays.
fn memory_bytes(doc: Document&) -> i64 {
    return bytes_of(doc.nodes).len
         + bytes_of(doc.free_dense).len
         + bytes_of(doc.slots).len
         + bytes_of(doc.free_slots).len
         + bytes_of(doc.attrs).len
         + bytes_of(doc.text_buf).len
         + bytes_of(doc.str_bytes).len
         + bytes_of(doc.str_spans).len
         + bytes_of(doc.str_buckets).len;
}
