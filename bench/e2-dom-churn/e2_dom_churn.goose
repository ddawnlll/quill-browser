// E2: Indexed DOM churn benchmark (Discord-like sliding window + scrollback bursts).
// Measures memory usage, hole ratio, compaction time over time -> CSV,
// plus generational handle indirection overhead (Monograf §5, §11 E2, §14 #4).

import std;
import os;
import dom from "../../core/dom";

fn append_message(doc: dom::Document&, chat: dom::Handle, msg_id: i64, buf: u8[>..]&) -> dom::Handle {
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
    format(buf, "user_", msg_id % 32);
    let author_txt = dom::create_text(doc, buf);
    dom::append_child(doc, author, author_txt);

    let body = dom::create_element(doc, "p");
    buf.clear();
    format(buf, "Message #", msg_id, ": lorem ipsum dolor sit amet, consectetur adipiscing elit.");
    let body_txt = dom::create_text(doc, buf);
    dom::append_child(doc, body, body_txt);

    let ts = dom::create_element(doc, "time");
    let ts_txt = dom::create_text(doc, "12:34");
    dom::append_child(doc, ts, ts_txt);

    dom::append_child(doc, msg, author);
    dom::append_child(doc, msg, body);
    dom::append_child(doc, msg, ts);
    dom::append_child(doc, chat, msg);
    return msg;
}

fn push_csv_row(
    csv: u8[>..]&,
    step: i64,
    doc: dom::Document&,
    compacted: i64,
    compact_us: f64
) {
    format(csv, step, ",", doc.live_count, ",", doc.nodes.len, ",", doc.slots.len, ",");
    format_flt(csv, dom::hole_ratio(doc), 4);
    format(csv, ",", dom::memory_bytes(doc), ",", bytes_of(doc.nodes).len, ",", bytes_of(doc.text_buf).len, ",", compacted, ",");
    format_flt(csv, compact_us, 2);
    csv.push('\n');
}

fn main() {
    let argv = args();
    let out_path = if argv.len >= 2 { argv[1] } else { "bench/e2-dom-churn/results.csv" };

    var doc = dom::Document {};
    dom::init(doc);
    let chat = dom::create_element(doc, "div");
    dom::append_child(doc, doc.root_handle, chat);

    let WINDOW: i64 = 500;
    let TOTAL_STEPS: i64 = 50000;
    let BURST_EVERY: i64 = 5000;
    let BURST_EXTRA: i64 = 1500;
    let HOLE_THRESHOLD: f64 = 0.30;
    let TEXT_GARBAGE_LIMIT: i64 = 512 * 1024;

    var live_msgs: dom::Handle[>..<] = [];
    var head: i64 = 0;
    var msg_seq: i64 = 0;
    var scratch: u8[>..] = [];

    var csv: u8[>..] = [];
    csv.append("step,live_nodes,dense_len,slots_len,hole_ratio,dom_bytes,nodes_bytes,text_buf_bytes,compacted,compact_us\n");

    var compact_count: i64 = 0;
    var max_compact_us: f64 = 0.0;
    var sum_compact_us: f64 = 0.0;
    var peak_dom_bytes: i64 = 0;
    var max_hole_ratio: f64 = 0.0;

    let bench_t0 = clock_ns();

    for step in 1..TOTAL_STEPS + 1 {
        msg_seq++;
        live_msgs.push(append_message(doc, chat, msg_seq, scratch));

        // Periodic scrollback burst + channel prune
        if step % BURST_EVERY == 0 {
            for b in BURST_EXTRA {
                msg_seq++;
                live_msgs.push(append_message(doc, chat, msg_seq, scratch));
            }
            // Prune back down to WINDOW
            while live_msgs.len - head > WINDOW {
                let old_h = live_msgs[head];
                head++;
                assert(dom::remove_subtree(doc, old_h));
            }
        } else {
            while live_msgs.len - head > WINDOW {
                let old_h = live_msgs[head];
                head++;
                assert(dom::remove_subtree(doc, old_h));
            }
        }

        // Reclaim ring buffer front occasionally
        if head > 4096 {
            let rem = live_msgs.len - head;
            for i in rem {
                live_msgs[i] = live_msgs[head + i];
            }
            live_msgs.resize(rem, dom::Handle { slot_id: 0, generation: 0 });
            head = 0;
        }

        let hr = dom::hole_ratio(doc);
        let mem = dom::memory_bytes(doc);
        if hr > max_hole_ratio { max_hole_ratio = hr; }
        if mem > peak_dom_bytes { peak_dom_bytes = mem; }

        let need_compact = hr >= HOLE_THRESHOLD || doc.text_buf.len >= TEXT_GARBAGE_LIMIT;
        if need_compact {
            push_csv_row(csv, step, doc, 0, 0.0);
            let ct0 = clock_ns();
            dom::compact(doc);
            let cus = ((clock_ns() - ct0) as f64) / 1000.0;
            compact_count++;
            sum_compact_us += cus;
            if cus > max_compact_us { max_compact_us = cus; }
            push_csv_row(csv, step, doc, 1, cus);

            // Verify every live message handle is still valid after compaction
            for i in head..live_msgs.len {
                assert(dom::is_valid(doc, live_msgs[i]));
            }
        } else if step % 500 == 0 {
            push_csv_row(csv, step, doc, 0, 0.0);
        }
    }

    let bench_ms = ((clock_ns() - bench_t0) as f64) / 1000000.0;
    guard write_file(out_path, csv) else {
        print("ERROR: failed to write ", out_path);
        exit(1);
    }

    // --- Handle indirection overhead microbenchmark (Open Question #4) ---
    let n_live = live_msgs.len - head;
    var dense_ids: u32[>..] = [];
    var handles: dom::Handle[>..] = [];
    for i in head..live_msgs.len {
        let h = live_msgs[i];
        handles.push(h);
        dense_ids.push(dom::resolve(doc, h));
    }

    let ROUNDS: i64 = 20000; // 20000 * 500 = 10,000,000 lookups
    var acc_direct: u64 = 0;
    let d0 = clock_ns();
    for r in ROUNDS {
        for i in n_live {
            acc_direct += doc.nodes[dense_ids[i]].tag;
        }
    }
    let d_ns = clock_ns() - d0;

    var acc_handle: u64 = 0;
    let h0 = clock_ns();
    for r in ROUNDS {
        for i in n_live {
            let idx = dom::resolve(doc, handles[i]);
            if idx != dom::NONE {
                acc_handle += doc.nodes[idx].tag;
            }
        }
    }
    let h_ns = clock_ns() - h0;
    assert(acc_direct == acc_handle);

    let total_lookups = (ROUNDS * n_live) as f64;
    let direct_ns_op = d_ns / total_lookups;
    let handle_ns_op = h_ns / total_lookups;

    var summary: u8[>..] = [];
    format(summary, "E2 wrote ", out_path, " (steps=", TOTAL_STEPS, ", total_msgs=", msg_seq, ", total_ms=");
    format_flt(summary, bench_ms, 1);
    format(summary, ")\n");
    format(summary, "  final_live_nodes=", doc.live_count, " final_dom_bytes=", dom::memory_bytes(doc), " peak_dom_bytes=", peak_dom_bytes, "\n");
    format(summary, "  compactions=", compact_count, " avg_compact_us=");
    format_flt(summary, if compact_count > 0 { sum_compact_us / compact_count } else { 0.0 }, 2);
    format(summary, " max_compact_us=");
    format_flt(summary, max_compact_us, 2);
    format(summary, " max_hole_ratio=");
    format_flt(summary, max_hole_ratio, 4);
    format(summary, "\n");
    format(summary, "  lookup_10M: direct=");
    format_flt(summary, direct_ns_op, 3);
    format(summary, " ns/op, handle=");
    format_flt(summary, handle_ns_op, 3);
    format(summary, " ns/op, overhead=+");
    format_flt(summary, handle_ns_op - direct_ns_op, 3);
    format(summary, " ns/op\n");
    write_stdout(summary);
}
