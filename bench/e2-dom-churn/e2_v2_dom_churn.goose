// E2 v2: Realistic indexed DOM churn benchmark
// - Live nodes in 20,000 - 50,000 range
// - Random-position deletions (not FIFO)
// - Text edits & attribute mutations (edited messages, reactions)
// - External generational handles held on ~10% of random nodes, verified after every compaction
// - Tracks used bytes, high-water capacity bytes, and live OS RSS before/after compaction -> CSV
// - Random-access generational handle lookup overhead microbenchmark

import std;
import os;
import dom from "../../core/dom";

extern fn current_rss_bytes() -> i64 = "quill_current_rss_bytes";

struct Rng { state: u64 }

fn next_u64(r: Rng&) -> u64 {
    var x = r.state;
    x = x ^ (x << 13);
    x = x ^ (x >> 7);
    x = x ^ (x << 17);
    r.state = x;
    return x;
}

fn next_range(r: Rng&, bound: i64) -> i64 {
    if bound <= 1 { return 0; }
    return (next_u64(r) % (bound as! u64)) as! i64;
}

// Each message is 7 nodes: div > (span > text, p > text, time > text)
struct LiveMsg {
    root: dom::Handle,
    body_txt: dom::Handle,
    id: i64,
}

struct TrackedHandle {
    h: dom::Handle,
    msg_id: i64,
    expected_kind: u8,
    expected_tag: u16,
    alive: bool,
}

fn append_message(
    doc: dom::Document&,
    chat: dom::Handle,
    msg_id: i64,
    rng: Rng&,
    tracked: TrackedHandle[>..]&,
    buf: u8[>..]&
) -> LiveMsg {
    let msg = dom::create_element(doc, "div");
    let astart = doc.attrs.len as! u32;
    dom::push_attr(doc, "class", "msg");
    buf.clear();
    format(buf, "m-", msg_id);
    dom::push_attr(doc, "id", buf);
    dom::set_element_attrs(doc, msg, astart, 2);

    let author = dom::create_element(doc, "span");
    let a2 = doc.attrs.len as! u32;
    dom::push_attr(doc, "class", "author");
    dom::set_element_attrs(doc, author, a2, 1);
    buf.clear();
    format(buf, "user_", msg_id % 64);
    let author_txt = dom::create_text(doc, buf);
    dom::append_child(doc, author, author_txt);

    let body = dom::create_element(doc, "p");
    buf.clear();
    format(buf, "Message #", msg_id, ": realistic chat payload with some text content.");
    let body_txt = dom::create_text(doc, buf);
    dom::append_child(doc, body, body_txt);

    let ts = dom::create_element(doc, "time");
    let ts_txt = dom::create_text(doc, "12:34");
    dom::append_child(doc, ts, ts_txt);

    dom::append_child(doc, msg, author);
    dom::append_child(doc, msg, body);
    dom::append_child(doc, msg, ts);
    dom::append_child(doc, chat, msg);

    // Track ~10% of created nodes externally (simulating JS wrappers)
    if next_range(rng, 10) == 0 {
        let idx = dom::resolve(doc, msg);
        tracked.push(TrackedHandle { h: msg, msg_id: msg_id, expected_kind: doc.nodes[idx].kind, expected_tag: doc.nodes[idx].tag, alive: true });
    }
    if next_range(rng, 10) == 0 {
        let idx = dom::resolve(doc, body);
        tracked.push(TrackedHandle { h: body, msg_id: msg_id, expected_kind: doc.nodes[idx].kind, expected_tag: doc.nodes[idx].tag, alive: true });
    }
    if next_range(rng, 10) == 0 {
        let idx = dom::resolve(doc, body_txt);
        tracked.push(TrackedHandle { h: body_txt, msg_id: msg_id, expected_kind: doc.nodes[idx].kind, expected_tag: doc.nodes[idx].tag, alive: true });
    }

    return LiveMsg { root: msg, body_txt: body_txt, id: msg_id };
}

fn push_csv_row(
    csv: u8[>..]&,
    step: i64,
    doc: dom::Document&,
    nodes_hwm: i64,
    dom_hwm: i64,
    rss: i64,
    compacted: i64,
    compact_us: f64
) {
    format(csv, step, ",", doc.live_count, ",", doc.nodes.len, ",", doc.slots.len, ",");
    format_flt(csv, dom::hole_ratio(doc), 4);
    format(csv, ",", dom::memory_bytes(doc), ",", dom_hwm, ",", bytes_of(doc.nodes).len, ",", nodes_hwm, ",", bytes_of(doc.text_buf).len, ",", rss, ",", compacted, ",");
    format_flt(csv, compact_us, 2);
    csv.push('\n');
}

fn main() {
    let argv = args();
    let out_path = if argv.len >= 2 { argv[1] } else { "bench/e2-dom-churn/results_v2.csv" };

    var doc = dom::Document {};
    dom::init(doc);
    let chat = dom::create_element(doc, "div");
    dom::append_child(doc, doc.root_handle, chat);

    var rng = Rng { state: 0x9E3779B97F4A7C15 };
    var live_msgs: LiveMsg[>..<] = [];
    var tracked: TrackedHandle[>..] = [];
    var msg_alive: u8[>..] = [];
    msg_alive.push(0); // 1-indexed

    var scratch: u8[>..] = [];
    var msg_seq: i64 = 0;

    let BASE_MSGS: i64 = 4000;   // 28,000 live nodes
    let BURST_MSGS: i64 = 3000;  // spikes to 7,000 msgs = 49,000 live nodes
    let PRUNE_TO: i64 = 3000;    // drops to 3,000 msgs = 21,000 live nodes (~57% holes!)
    let TOTAL_STEPS: i64 = 20000;
    let BURST_EVERY: i64 = 4000;
    let HOLE_THRESHOLD: f64 = 0.30;
    let TEXT_GARBAGE_LIMIT: i64 = 4 * 1024 * 1024;

    var csv: u8[>..] = [];
    csv.append("step,live_nodes,dense_len,slots_len,hole_ratio,dom_used_bytes,dom_hwm_bytes,nodes_used_bytes,nodes_hwm_bytes,text_buf_bytes,rss_bytes,compacted,compact_us\n");

    // Pre-populate to BASE_MSGS (28,000 live nodes)
    for i in BASE_MSGS {
        msg_seq++;
        msg_alive.push(1);
        live_msgs.push(append_message(doc, chat, msg_seq, rng, tracked, scratch));
    }

    var nodes_hwm: i64 = bytes_of(doc.nodes).len;
    var dom_hwm: i64 = dom::memory_bytes(doc);
    var compact_count: i64 = 0;
    var sum_compact_us: f64 = 0.0;
    var max_compact_us: f64 = 0.0;
    var verified_live_handles: i64 = 0;
    var verified_dead_handles: i64 = 0;
    var edits_done: i64 = 0;
    var attr_muts_done: i64 = 0;
    var rss_before_last_compact: i64 = 0;
    var rss_after_last_compact: i64 = 0;

    push_csv_row(csv, 0, doc, nodes_hwm, dom_hwm, current_rss_bytes(), 0, 0.0);

    let t0 = clock_ns();

    for step in 1..TOTAL_STEPS + 1 {
        // 1. Add a new message
        msg_seq++;
        msg_alive.push(1);
        live_msgs.push(append_message(doc, chat, msg_seq, rng, tracked, scratch));

        // 2. Delete a message from a RANDOM position (swap-remove from live_msgs)
        if live_msgs.len > BASE_MSGS {
            let del_pos = next_range(rng, live_msgs.len);
            let victim = live_msgs[del_pos];
            msg_alive[victim.id] = 0;
            assert(dom::remove_subtree(doc, victim.root));
            live_msgs[del_pos] = live_msgs[live_msgs.len - 1];
            live_msgs.pop();
        }

        // 3. Text edit on a random live message (simulating edited message)
        if step % 3 == 0 && live_msgs.len > 0 {
            let epos = next_range(rng, live_msgs.len);
            scratch.clear();
            format(scratch, "Message #", live_msgs[epos].id, " (edited at step ", step, ")");
            assert(dom::set_text(doc, live_msgs[epos].body_txt, scratch));
            edits_done++;
        }

        // 4. Attribute mutation on a random live message (simulating reaction / badge)
        if step % 5 == 0 && live_msgs.len > 0 {
            let apos = next_range(rng, live_msgs.len);
            scratch.clear();
            format(scratch, "thumbsup:", (step % 9) + 1);
            assert(dom::set_attr(doc, live_msgs[apos].root, "data-reactions", scratch));
            attr_muts_done++;
        }

        // 5. Periodic burst up to ~49,000 live nodes, then random deletions down to ~21,000 live nodes
        if step % BURST_EVERY == 0 {
            for b in BURST_MSGS {
                msg_seq++;
                msg_alive.push(1);
                live_msgs.push(append_message(doc, chat, msg_seq, rng, tracked, scratch));
            }
            let cur_n = bytes_of(doc.nodes).len;
            let cur_d = dom::memory_bytes(doc);
            if cur_n > nodes_hwm { nodes_hwm = cur_n; }
            if cur_d > dom_hwm { dom_hwm = cur_d; }

            while live_msgs.len > PRUNE_TO {
                let del_pos = next_range(rng, live_msgs.len);
                let victim = live_msgs[del_pos];
                msg_alive[victim.id] = 0;
                assert(dom::remove_subtree(doc, victim.root));
                live_msgs[del_pos] = live_msgs[live_msgs.len - 1];
                live_msgs.pop();
            }
        }

        let cur_n = bytes_of(doc.nodes).len;
        let cur_d = dom::memory_bytes(doc);
        if cur_n > nodes_hwm { nodes_hwm = cur_n; }
        if cur_d > dom_hwm { dom_hwm = cur_d; }

        let need_compact = dom::hole_ratio(doc) >= HOLE_THRESHOLD || doc.text_buf.len >= TEXT_GARBAGE_LIMIT;
        if need_compact {
            let rss_pre = current_rss_bytes();
            push_csv_row(csv, step, doc, nodes_hwm, dom_hwm, rss_pre, 0, 0.0);

            let ct0 = clock_ns();
            dom::compact(doc);
            let cus = ((clock_ns() - ct0) as f64) / 1000.0;

            let rss_post = current_rss_bytes();
            rss_before_last_compact = rss_pre;
            rss_after_last_compact = rss_post;
            compact_count++;
            sum_compact_us += cus;
            if cus > max_compact_us { max_compact_us = cus; }

            push_csv_row(csv, step, doc, nodes_hwm, dom_hwm, rss_post, 1, cus);

            // Verify ALL tracked external handles (live must match, dead must be rejected by generation!)
            var v_live: i64 = 0;
            var v_dead: i64 = 0;
            for ti in tracked.len {
                let tr = tracked[ti];
                let should_live = msg_alive[tr.msg_id] == 1;
                let resolved = dom::resolve(doc, tr.h);
                if should_live {
                    assert(resolved != dom::NONE);
                    assert(doc.nodes[resolved].kind == tr.expected_kind);
                    assert(doc.nodes[resolved].tag == tr.expected_tag);
                    v_live++;
                } else {
                    assert(resolved == dom::NONE);
                    v_dead++;
                }
            }
            verified_live_handles = v_live;
            verified_dead_handles = v_dead;
        } else if step % 1000 == 0 {
            push_csv_row(csv, step, doc, nodes_hwm, dom_hwm, current_rss_bytes(), 0, 0.0);
        }
    }

    let total_ms = ((clock_ns() - t0) as f64) / 1000000.0;
    guard write_file(out_path, csv) else {
        print("ERROR: failed to write ", out_path);
        exit(1);
    }

    // --- Random-access handle indirection microbenchmark ---
    // Collect ALL live nodes (20k-50k range) and shuffle access order with Fisher-Yates
    var dense_ids: u32[>..] = [];
    var handles: dom::Handle[>..] = [];
    for i in doc.nodes.len {
        if doc.nodes[i].kind != dom::KIND_DEAD {
            let idx = i as! u32;
            dense_ids.push(idx);
            handles.push(dom::handle_of_dense(doc, idx));
        }
    }
    let n_all = dense_ids.len;
    var order: i64[>..] = [];
    for i in n_all { order.push(i); }
    var k = n_all - 1;
    while k > 0 {
        let j = next_range(rng, k + 1);
        let tmp = order[k];
        order[k] = order[j];
        order[j] = tmp;
        k--;
    }

    // Build shuffled dense & handle arrays so the loop itself does pure random DOM access
    var shuf_dense: u32[>..] = [];
    var shuf_handles: dom::Handle[>..] = [];
    for i in n_all {
        shuf_dense.push(dense_ids[order[i]]);
        shuf_handles.push(handles[order[i]]);
    }

    let ROUNDS: i64 = (10000000 / n_all) + 1;
    var acc_d: u64 = 0;
    let d0 = clock_ns();
    for r in ROUNDS {
        for i in n_all {
            acc_d += doc.nodes[shuf_dense[i]].tag;
        }
    }
    let d_ns = clock_ns() - d0;

    var acc_h: u64 = 0;
    let h0 = clock_ns();
    for r in ROUNDS {
        for i in n_all {
            let idx = dom::resolve(doc, shuf_handles[i]);
            if idx != dom::NONE {
                acc_h += doc.nodes[idx].tag;
            }
        }
    }
    let h_ns = clock_ns() - h0;
    assert(acc_d == acc_h);

    let total_ops = (ROUNDS * n_all) as f64;
    let d_op = d_ns / total_ops;
    let h_op = h_ns / total_ops;

    var s: u8[>..] = [];
    format(s, "E2 v2 wrote ", out_path, " (steps=", TOTAL_STEPS, ", total_msgs=", msg_seq, ", total_ms=");
    format_flt(s, total_ms, 1);
    format(s, ")\n");
    format(s, "  live_nodes=", doc.live_count, " edits=", edits_done, " attr_muts=", attr_muts_done, "\n");
    format(s, "  tracked_handles: total=", tracked.len, " verified_live=", verified_live_handles, " verified_dead=", verified_dead_handles, "\n");
    format(s, "  dom_used=", dom::memory_bytes(doc), " B, dom_hwm=", dom_hwm, " B, nodes_used=", bytes_of(doc.nodes).len, " B, nodes_hwm=", nodes_hwm, " B\n");
    format(s, "  rss_last_compact: before=", rss_before_last_compact, " B, after=", rss_after_last_compact, " B (delta=", rss_after_last_compact - rss_before_last_compact, " B)\n");
    format(s, "  compactions=", compact_count, " avg_compact_us=");
    format_flt(s, if compact_count > 0 { sum_compact_us / compact_count } else { 0.0 }, 2);
    format(s, " max_compact_us=");
    format_flt(s, max_compact_us, 2);
    format(s, "\n");
    format(s, "  random_lookup (", n_all, " nodes, ", ROUNDS * n_all, " ops): direct=");
    format_flt(s, d_op, 3);
    format(s, " ns/op, handle=");
    format_flt(s, h_op, 3);
    format(s, " ns/op, overhead=+");
    format_flt(s, h_op - d_op, 3);
    format(s, " ns/op\n");
    write_stdout(s);
}
