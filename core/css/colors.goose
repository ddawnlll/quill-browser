// CSS Color parsing: hex (#rgb/#rgba/#rrggbb/#rrggbbaa), rgb()/rgba(), hsl()/hsla(),
// transparent, currentcolor, and all 148 CSS Color Level 4 named colors.

namespace colors;

import std;
import css;

struct ColorVal {
    rgba: u32,       // 0xRRGGBBAA
    is_current: bool,
    valid: bool,
}

fn pack_rgba(r: i64, g: i64, b: i64, a: i64) -> u32 {
    let cr = if r < 0 { 0 } else if r > 255 { 255 } else { r };
    let cg = if g < 0 { 0 } else if g > 255 { 255 } else { g };
    let cb = if b < 0 { 0 } else if b > 255 { 255 } else { b };
    let ca = if a < 0 { 0 } else if a > 255 { 255 } else { a };
    return ((cr as! u32) << 24) | ((cg as! u32) << 16) | ((cb as! u32) << 8) | (ca as! u32);
}

fn hex_nib(c: u8) -> i64 {
    if c >= '0' && c <= '9' { return c - '0'; }
    if c >= 'a' && c <= 'f' { return c - 'a' + 10; }
    if c >= 'A' && c <= 'F' { return c - 'A' + 10; }
    return -1;
}

fn parse_hex(s: const u8[:]) -> ColorVal {
    if s.len == 3 || s.len == 4 {
        let r = hex_nib(s[0]);
        let g = hex_nib(s[1]);
        let b = hex_nib(s[2]);
        let a = if s.len == 4 { hex_nib(s[3]) } else { 15 };
        if r < 0 || g < 0 || b < 0 || a < 0 { return ColorVal { rgba: 0, is_current: false, valid: false }; }
        return ColorVal { rgba: pack_rgba(r * 17, g * 17, b * 17, a * 17), is_current: false, valid: true };
    }
    if s.len == 6 || s.len == 8 {
        let r1 = hex_nib(s[0]); let r2 = hex_nib(s[1]);
        let g1 = hex_nib(s[2]); let g2 = hex_nib(s[3]);
        let b1 = hex_nib(s[4]); let b2 = hex_nib(s[5]);
        let a1 = if s.len == 8 { hex_nib(s[6]) } else { 15 };
        let a2 = if s.len == 8 { hex_nib(s[7]) } else { 15 };
        if r1 < 0 || r2 < 0 || g1 < 0 || g2 < 0 || b1 < 0 || b2 < 0 || a1 < 0 || a2 < 0 {
            return ColorVal { rgba: 0, is_current: false, valid: false };
        }
        return ColorVal {
            rgba: pack_rgba(r1 * 16 + r2, g1 * 16 + g2, b1 * 16 + b2, a1 * 16 + a2),
            is_current: false,
            valid: true,
        };
    }
    return ColorVal { rgba: 0, is_current: false, valid: false };
}

fn round_u8(v: f64) -> i64 {
    if v <= 0.0 { return 0; }
    if v >= 255.0 { return 255; }
    return (v + 0.5) as! i64;
}

fn hsl_channel(p: f64, q: f64, t_in: f64) -> f64 {
    var t = t_in;
    if t < 0.0 { t += 1.0; }
    if t > 1.0 { t -= 1.0; }
    if t < 1.0 / 6.0 { return p + (q - p) * 6.0 * t; }
    if t < 0.5 { return q; }
    if t < 2.0 / 3.0 { return p + (q - p) * (2.0 / 3.0 - t) * 6.0; }
    return p;
}

fn hsl_to_rgba(h_deg: f64, s_pct: f64, l_pct: f64, a_norm: f64) -> u32 {
    var h = h_deg;
    while h < 0.0 { h += 360.0; }
    while h >= 360.0 { h -= 360.0; }
    h = h / 360.0;
    let s = if s_pct < 0.0 { 0.0 } else if s_pct > 100.0 { 1.0 } else { s_pct / 100.0 };
    let l = if l_pct < 0.0 { 0.0 } else if l_pct > 100.0 { 1.0 } else { l_pct / 100.0 };
    var r = l;
    var g = l;
    var b = l;
    if s > 0.0 {
        let q = if l < 0.5 { l * (1.0 + s) } else { l + s - l * s };
        let p = 2.0 * l - q;
        r = hsl_channel(p, q, h + 1.0 / 3.0);
        g = hsl_channel(p, q, h);
        b = hsl_channel(p, q, h - 1.0 / 3.0);
    }
    return pack_rgba(round_u8(r * 255.0), round_u8(g * 255.0), round_u8(b * 255.0), round_u8(a_norm * 255.0));
}

fn parse_named_color(raw: const u8[:]) -> ColorVal {
    if raw.len == 0 || raw.len > 24 { return ColorVal { rgba: 0, is_current: false, valid: false }; }
    var low: u8[24] = [0; 24];
    for i in raw.len {
        var c = raw[i];
        if c >= 'A' && c <= 'Z' { c = c + 32; }
        low[i] = c;
    }
    let s = low[0..raw.len];

    if s == "transparent" { return ColorVal { rgba: 0x00000000, is_current: false, valid: true }; }
    if s == "currentcolor" { return ColorVal { rgba: 0, is_current: true, valid: true }; }

    var rgb: u32 = 0xFFFFFFFF;
    // All 148 CSS Color Level 4 named colors
    if s == "aliceblue" { rgb = 0xF0F8FF; }
    else if s == "antiquewhite" { rgb = 0xFAEBD7; }
    else if s == "aqua" { rgb = 0x00FFFF; }
    else if s == "aquamarine" { rgb = 0x7FFFD4; }
    else if s == "azure" { rgb = 0xF0FFFF; }
    else if s == "beige" { rgb = 0xF5F5DC; }
    else if s == "bisque" { rgb = 0xFFE4C4; }
    else if s == "black" { rgb = 0x000000; }
    else if s == "blanchedalmond" { rgb = 0xFFEBCD; }
    else if s == "blue" { rgb = 0x0000FF; }
    else if s == "blueviolet" { rgb = 0x8A2BE2; }
    else if s == "brown" { rgb = 0xA52A2A; }
    else if s == "burlywood" { rgb = 0xDEB887; }
    else if s == "cadetblue" { rgb = 0x5F9EA0; }
    else if s == "chartreuse" { rgb = 0x7FFF00; }
    else if s == "chocolate" { rgb = 0xD2691E; }
    else if s == "coral" { rgb = 0xFF7F50; }
    else if s == "cornflowerblue" { rgb = 0x6495ED; }
    else if s == "cornsilk" { rgb = 0xFFF8DC; }
    else if s == "crimson" { rgb = 0xDC143C; }
    else if s == "cyan" { rgb = 0x00FFFF; }
    else if s == "darkblue" { rgb = 0x00008B; }
    else if s == "darkcyan" { rgb = 0x008B8B; }
    else if s == "darkgoldenrod" { rgb = 0xB8860B; }
    else if s == "darkgray" || s == "darkgrey" { rgb = 0xA9A9A9; }
    else if s == "darkgreen" { rgb = 0x006400; }
    else if s == "darkkhaki" { rgb = 0xBDB76B; }
    else if s == "darkmagenta" { rgb = 0x8B008B; }
    else if s == "darkolivegreen" { rgb = 0x556B2F; }
    else if s == "darkorange" { rgb = 0xFF8C00; }
    else if s == "darkorchid" { rgb = 0x9932CC; }
    else if s == "darkred" { rgb = 0x8B0000; }
    else if s == "darksalmon" { rgb = 0xE9967A; }
    else if s == "darkseagreen" { rgb = 0x8FBC8F; }
    else if s == "darkslateblue" { rgb = 0x483D8B; }
    else if s == "darkslategray" || s == "darkslategrey" { rgb = 0x2F4F4F; }
    else if s == "darkturquoise" { rgb = 0x00CED1; }
    else if s == "darkviolet" { rgb = 0x9400D3; }
    else if s == "deeppink" { rgb = 0xFF1493; }
    else if s == "deepskyblue" { rgb = 0x00BFFF; }
    else if s == "dimgray" || s == "dimgrey" { rgb = 0x696969; }
    else if s == "dodgerblue" { rgb = 0x1E90FF; }
    else if s == "firebrick" { rgb = 0xB22222; }
    else if s == "floralwhite" { rgb = 0xFFFAF0; }
    else if s == "forestgreen" { rgb = 0x228B22; }
    else if s == "fuchsia" { rgb = 0xFF00FF; }
    else if s == "gainsboro" { rgb = 0xDCDCDC; }
    else if s == "ghostwhite" { rgb = 0xF8F8FF; }
    else if s == "gold" { rgb = 0xFFD700; }
    else if s == "goldenrod" { rgb = 0xDAA520; }
    else if s == "gray" || s == "grey" { rgb = 0x808080; }
    else if s == "green" { rgb = 0x008000; }
    else if s == "greenyellow" { rgb = 0xADFF2F; }
    else if s == "honeydew" { rgb = 0xF0FFF0; }
    else if s == "hotpink" { rgb = 0xFF69B4; }
    else if s == "indianred" { rgb = 0xCD5C5C; }
    else if s == "indigo" { rgb = 0x4B0082; }
    else if s == "ivory" { rgb = 0xFFFFF0; }
    else if s == "khaki" { rgb = 0xF0E68C; }
    else if s == "lavender" { rgb = 0xE6E6FA; }
    else if s == "lavenderblush" { rgb = 0xFFF0F5; }
    else if s == "lawngreen" { rgb = 0x7CFC00; }
    else if s == "lemonchiffon" { rgb = 0xFFFACD; }
    else if s == "lightblue" { rgb = 0xADD8E6; }
    else if s == "lightcoral" { rgb = 0xF08080; }
    else if s == "lightcyan" { rgb = 0xE0FFFF; }
    else if s == "lightgoldenrodyellow" { rgb = 0xFAFAD2; }
    else if s == "lightgray" || s == "lightgrey" { rgb = 0xD3D3D3; }
    else if s == "lightgreen" { rgb = 0x90EE90; }
    else if s == "lightpink" { rgb = 0xFFB6C1; }
    else if s == "lightsalmon" { rgb = 0xFFA07A; }
    else if s == "lightseagreen" { rgb = 0x20B2AA; }
    else if s == "lightskyblue" { rgb = 0x87CEFA; }
    else if s == "lightslategray" || s == "lightslategrey" { rgb = 0x778899; }
    else if s == "lightsteelblue" { rgb = 0xB0C4DE; }
    else if s == "lightyellow" { rgb = 0xFFFFE0; }
    else if s == "lime" { rgb = 0x00FF00; }
    else if s == "limegreen" { rgb = 0x32CD32; }
    else if s == "linen" { rgb = 0xFAF0E6; }
    else if s == "magenta" { rgb = 0xFF00FF; }
    else if s == "maroon" { rgb = 0x800000; }
    else if s == "mediumaquamarine" { rgb = 0x66CDAA; }
    else if s == "mediumblue" { rgb = 0x0000CD; }
    else if s == "mediumorchid" { rgb = 0xBA55D3; }
    else if s == "mediumpurple" { rgb = 0x9370DB; }
    else if s == "mediumseagreen" { rgb = 0x3CB371; }
    else if s == "mediumslateblue" { rgb = 0x7B68EE; }
    else if s == "mediumspringgreen" { rgb = 0x00FA9A; }
    else if s == "mediumturquoise" { rgb = 0x48D1CC; }
    else if s == "mediumvioletred" { rgb = 0xC71585; }
    else if s == "midnightblue" { rgb = 0x191970; }
    else if s == "mintcream" { rgb = 0xF5FFFA; }
    else if s == "mistyrose" { rgb = 0xFFE4E1; }
    else if s == "moccasin" { rgb = 0xFFE4B5; }
    else if s == "navajowhite" { rgb = 0xFFDEAD; }
    else if s == "navy" { rgb = 0x000080; }
    else if s == "oldlace" { rgb = 0xFDF5E6; }
    else if s == "olive" { rgb = 0x808000; }
    else if s == "olivedrab" { rgb = 0x6B8E23; }
    else if s == "orange" { rgb = 0xFFA500; }
    else if s == "orangered" { rgb = 0xFF4500; }
    else if s == "orchid" { rgb = 0xDA70D6; }
    else if s == "palegoldenrod" { rgb = 0xEEE8AA; }
    else if s == "palegreen" { rgb = 0x98FB98; }
    else if s == "paleturquoise" { rgb = 0xAFEEEE; }
    else if s == "palevioletred" { rgb = 0xDB7093; }
    else if s == "papayawhip" { rgb = 0xFFEFD5; }
    else if s == "peachpuff" { rgb = 0xFFDAB9; }
    else if s == "peru" { rgb = 0xCD853F; }
    else if s == "pink" { rgb = 0xFFC0CB; }
    else if s == "plum" { rgb = 0xDDA0DD; }
    else if s == "powderblue" { rgb = 0xB0E0E6; }
    else if s == "purple" { rgb = 0x800080; }
    else if s == "rebeccapurple" { rgb = 0x663399; }
    else if s == "red" { rgb = 0xFF0000; }
    else if s == "rosybrown" { rgb = 0xBC8F8F; }
    else if s == "royalblue" { rgb = 0x4169E1; }
    else if s == "saddlebrown" { rgb = 0x8B4513; }
    else if s == "salmon" { rgb = 0xFA8072; }
    else if s == "sandybrown" { rgb = 0xF4A460; }
    else if s == "seagreen" { rgb = 0x2E8B57; }
    else if s == "seashell" { rgb = 0xFFF5EE; }
    else if s == "sienna" { rgb = 0xA0522D; }
    else if s == "silver" { rgb = 0xC0C0C0; }
    else if s == "skyblue" { rgb = 0x87CEEB; }
    else if s == "slateblue" { rgb = 0x6A5ACD; }
    else if s == "slategray" || s == "slategrey" { rgb = 0x708090; }
    else if s == "snow" { rgb = 0xFFFAFA; }
    else if s == "springgreen" { rgb = 0x00FF7F; }
    else if s == "steelblue" { rgb = 0x4682B4; }
    else if s == "tan" { rgb = 0xD2B48C; }
    else if s == "teal" { rgb = 0x008080; }
    else if s == "thistle" { rgb = 0xD8BFD8; }
    else if s == "tomato" { rgb = 0xFF6347; }
    else if s == "turquoise" { rgb = 0x40E0D0; }
    else if s == "violet" { rgb = 0xEE82EE; }
    else if s == "wheat" { rgb = 0xF5DEB3; }
    else if s == "white" { rgb = 0xFFFFFF; }
    else if s == "whitesmoke" { rgb = 0xF5F5F5; }
    else if s == "yellow" { rgb = 0xFFFF00; }
    else if s == "yellowgreen" { rgb = 0x9ACD32; }
    else if s == "canvas" || s == "window" { rgb = 0xFFFFFF; }
    else if s == "canvastext" || s == "windowtext" { rgb = 0x000000; }
    else if s == "linktext" { rgb = 0x0000EE; }
    else if s == "visitedtext" { rgb = 0x551A8B; }
    else if s == "graytext" { rgb = 0x808080; }
    else { return ColorVal { rgba: 0, is_current: false, valid: false }; }

    return ColorVal { rgba: (rgb << 8) | 0xFF, is_current: false, valid: true };
}

fn parse_color_tokens(toks: const css::CssToken[:], buf: const u8[:]) -> ColorVal {
    // Expect a single non-whitespace color expression (Hash, Ident, or rgb/rgba/hsl/hsla function)
    var i: i64 = 0;
    while i < toks.len {
        match toks[i].kind { Whitespace => { i++; }, _ => { break; } }
    }
    if i >= toks.len { return ColorVal { rgba: 0, is_current: false, valid: false }; }
    let t = toks[i];
    match t.kind {
        Hash => {
            var j = i + 1;
            while j < toks.len { match toks[j].kind { Whitespace => { j++; }, _ => { return ColorVal { rgba: 0, is_current: false, valid: false }; } } }
            return parse_hex(css::span_slice(buf, t.val));
        },
        Ident => {
            var j = i + 1;
            while j < toks.len { match toks[j].kind { Whitespace => { j++; }, _ => { return ColorVal { rgba: 0, is_current: false, valid: false }; } } }
            return parse_named_color(css::span_slice(buf, t.val));
        },
        Function => {
            let fname = css::span_slice(buf, t.val);
            let is_rgb = css::eq_ascii_ci(fname, "rgb") || css::eq_ascii_ci(fname, "rgba");
            let is_hsl = css::eq_ascii_ci(fname, "hsl") || css::eq_ascii_ci(fname, "hsla");
            if !is_rgb && !is_hsl { return ColorVal { rgba: 0, is_current: false, valid: false }; }

            // Collect numeric/percentage/dimension args inside (...)
            var vals: f64[4] = [0.0, 0.0, 0.0, 1.0];
            var is_pct: bool[4] = [false, false, false, false];
            var nvals: i64 = 0;
            var j = i + 1;
            var closed = false;
            while j < toks.len {
                let tk = toks[j];
                match tk.kind {
                    RParen => { closed = true; j++; break; },
                    Whitespace => { j++; },
                    Comma => { j++; },
                    Delim => {
                        if css::span_slice(buf, tk.val) == "/" { j++; }
                        else { return ColorVal { rgba: 0, is_current: false, valid: false }; }
                    },
                    Number => {
                        if nvals >= 4 { return ColorVal { rgba: 0, is_current: false, valid: false }; }
                        vals[nvals] = tk.num;
                        is_pct[nvals] = false;
                        nvals++;
                        j++;
                    },
                    Percentage => {
                        if nvals >= 4 { return ColorVal { rgba: 0, is_current: false, valid: false }; }
                        vals[nvals] = tk.num;
                        is_pct[nvals] = true;
                        nvals++;
                        j++;
                    },
                    Dimension => {
                        if !is_hsl || nvals != 0 { return ColorVal { rgba: 0, is_current: false, valid: false }; }
                        let u = css::span_slice(buf, tk.unit);
                        var deg = tk.num;
                        if css::eq_ascii_ci(u, "deg") { deg = tk.num; }
                        else if css::eq_ascii_ci(u, "turn") { deg = tk.num * 360.0; }
                        else if css::eq_ascii_ci(u, "rad") { deg = tk.num * 57.29577951308232; }
                        else if css::eq_ascii_ci(u, "grad") { deg = tk.num * 0.9; }
                        else { return ColorVal { rgba: 0, is_current: false, valid: false }; }
                        vals[0] = deg;
                        nvals = 1;
                        j++;
                    },
                    _ => { return ColorVal { rgba: 0, is_current: false, valid: false }; },
                }
            }
            if !closed || (nvals != 3 && nvals != 4) {
                return ColorVal { rgba: 0, is_current: false, valid: false };
            }
            while j < toks.len {
                match toks[j].kind { Whitespace => { j++; }, _ => { return ColorVal { rgba: 0, is_current: false, valid: false }; } }
            }
            let a_norm = if nvals == 4 {
                if is_pct[3] { vals[3] / 100.0 } else { vals[3] }
            } else { 1.0 };

            if is_rgb {
                let r = if is_pct[0] { vals[0] * 2.55 } else { vals[0] };
                let g = if is_pct[1] { vals[1] * 2.55 } else { vals[1] };
                let b = if is_pct[2] { vals[2] * 2.55 } else { vals[2] };
                return ColorVal {
                    rgba: pack_rgba(round_u8(r), round_u8(g), round_u8(b), round_u8(a_norm * 255.0)),
                    is_current: false,
                    valid: true,
                };
            }
            return ColorVal {
                rgba: hsl_to_rgba(vals[0], vals[1], vals[2], a_norm),
                is_current: false,
                valid: true,
            };
        },
        _ => { return ColorVal { rgba: 0, is_current: false, valid: false }; },
    }
}
