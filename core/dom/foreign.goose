// WHATWG HTML5 13.2.6.5 Foreign Content (SVG & MathML) tag/attribute adjustment tables.

namespace foreign;

import std;

fn adjust_svg_tag(s: const u8[:]) -> const u8[:] {
    if s == "altglyph" { return "altGlyph"; }
    if s == "altglyphdef" { return "altGlyphDef"; }
    if s == "altglyphitem" { return "altGlyphItem"; }
    if s == "animatecolor" { return "animateColor"; }
    if s == "animatemotion" { return "animateMotion"; }
    if s == "animatetransform" { return "animateTransform"; }
    if s == "clippath" { return "clipPath"; }
    if s == "feblend" { return "feBlend"; }
    if s == "fecolormatrix" { return "feColorMatrix"; }
    if s == "fecomponenttransfer" { return "feComponentTransfer"; }
    if s == "fecomposite" { return "feComposite"; }
    if s == "feconvolvematrix" { return "feConvolveMatrix"; }
    if s == "fediffuselighting" { return "feDiffuseLighting"; }
    if s == "fedisplacementmap" { return "feDisplacementMap"; }
    if s == "fedistantlight" { return "feDistantLight"; }
    if s == "fedropshadow" { return "feDropShadow"; }
    if s == "feflood" { return "feFlood"; }
    if s == "fefunca" { return "feFuncA"; }
    if s == "fefuncb" { return "feFuncB"; }
    if s == "fefuncg" { return "feFuncG"; }
    if s == "fefuncr" { return "feFuncR"; }
    if s == "fegaussianblur" { return "feGaussianBlur"; }
    if s == "feimage" { return "feImage"; }
    if s == "femerge" { return "feMerge"; }
    if s == "femergenode" { return "feMergeNode"; }
    if s == "femorphology" { return "feMorphology"; }
    if s == "feoffset" { return "feOffset"; }
    if s == "fepointlight" { return "fePointLight"; }
    if s == "fespecularlighting" { return "feSpecularLighting"; }
    if s == "fespotlight" { return "feSpotLight"; }
    if s == "fetile" { return "feTile"; }
    if s == "feturbulence" { return "feTurbulence"; }
    if s == "foreignobject" { return "foreignObject"; }
    if s == "glyphref" { return "glyphRef"; }
    if s == "lineargradient" { return "linearGradient"; }
    if s == "radialgradient" { return "radialGradient"; }
    if s == "textpath" { return "textPath"; }
    return s;
}

fn adjust_svg_attr(s: const u8[:]) -> const u8[:] {
    if s == "attributename" { return "attributeName"; }
    if s == "attributetype" { return "attributeType"; }
    if s == "basefrequency" { return "baseFrequency"; }
    if s == "baseprofile" { return "baseProfile"; }
    if s == "calcmode" { return "calcMode"; }
    if s == "clippathunits" { return "clipPathUnits"; }
    if s == "diffuseconstant" { return "diffuseConstant"; }
    if s == "edgemode" { return "edgeMode"; }
    if s == "filterunits" { return "filterUnits"; }
    if s == "glyphref" { return "glyphRef"; }
    if s == "gradienttransform" { return "gradientTransform"; }
    if s == "gradientunits" { return "gradientUnits"; }
    if s == "kernelmatrix" { return "kernelMatrix"; }
    if s == "kernelunitlength" { return "kernelUnitLength"; }
    if s == "keypoints" { return "keyPoints"; }
    if s == "keysplines" { return "keySplines"; }
    if s == "keytimes" { return "keyTimes"; }
    if s == "lengthadjust" { return "lengthAdjust"; }
    if s == "limitingconeangle" { return "limitingConeAngle"; }
    if s == "markerheight" { return "markerHeight"; }
    if s == "markerunits" { return "markerUnits"; }
    if s == "markerwidth" { return "markerWidth"; }
    if s == "maskcontentunits" { return "maskContentUnits"; }
    if s == "maskunits" { return "maskUnits"; }
    if s == "numoctaves" { return "numOctaves"; }
    if s == "pathlength" { return "pathLength"; }
    if s == "patterncontentunits" { return "patternContentUnits"; }
    if s == "patterntransform" { return "patternTransform"; }
    if s == "patternunits" { return "patternUnits"; }
    if s == "pointsatx" { return "pointsAtX"; }
    if s == "pointsaty" { return "pointsAtY"; }
    if s == "pointsatz" { return "pointsAtZ"; }
    if s == "preservealpha" { return "preserveAlpha"; }
    if s == "preserveaspectratio" { return "preserveAspectRatio"; }
    if s == "primitiveunits" { return "primitiveUnits"; }
    if s == "refx" { return "refX"; }
    if s == "refy" { return "refY"; }
    if s == "repeatcount" { return "repeatCount"; }
    if s == "repeatdur" { return "repeatDur"; }
    if s == "requiredextensions" { return "requiredExtensions"; }
    if s == "requiredfeatures" { return "requiredFeatures"; }
    if s == "specularconstant" { return "specularConstant"; }
    if s == "specularexponent" { return "specularExponent"; }
    if s == "spreadmethod" { return "spreadMethod"; }
    if s == "startoffset" { return "startOffset"; }
    if s == "stddeviation" { return "stdDeviation"; }
    if s == "stitchtiles" { return "stitchTiles"; }
    if s == "surfacescale" { return "surfaceScale"; }
    if s == "systemlanguage" { return "systemLanguage"; }
    if s == "tablevalues" { return "tableValues"; }
    if s == "targetx" { return "targetX"; }
    if s == "targety" { return "targetY"; }
    if s == "textlength" { return "textLength"; }
    if s == "viewbox" { return "viewBox"; }
    if s == "viewtarget" { return "viewTarget"; }
    if s == "xchannelselector" { return "xChannelSelector"; }
    if s == "ychannelselector" { return "yChannelSelector"; }
    if s == "zoomandpan" { return "zoomAndPan"; }
    return s;
}

fn adjust_mathml_attr(s: const u8[:]) -> const u8[:] {
    if s == "definitionurl" { return "definitionURL"; }
    return s;
}

// WHATWG 13.2.6.1 "adjust foreign attributes" -> returns html5lib namespace-prefixed name.
fn adjust_foreign_attr(s: const u8[:]) -> const u8[:] {
    if s == "xlink:actuate" { return "xlink actuate"; }
    if s == "xlink:arcrole" { return "xlink arcrole"; }
    if s == "xlink:href" { return "xlink href"; }
    if s == "xlink:role" { return "xlink role"; }
    if s == "xlink:show" { return "xlink show"; }
    if s == "xlink:title" { return "xlink title"; }
    if s == "xlink:type" { return "xlink type"; }
    if s == "xml:lang" { return "xml lang"; }
    if s == "xml:space" { return "xml space"; }
    if s == "xmlns" { return "xmlns xmlns"; }
    if s == "xmlns:xlink" { return "xmlns xlink"; }
    return s;
}

fn is_breakout_tag(s: const u8[:]) -> bool {
    s == "b" || s == "big" || s == "blockquote" || s == "body" || s == "br" ||
    s == "center" || s == "code" || s == "dd" || s == "div" || s == "dl" ||
    s == "dt" || s == "em" || s == "embed" || s == "h1" || s == "h2" ||
    s == "h3" || s == "h4" || s == "h5" || s == "h6" || s == "head" ||
    s == "hr" || s == "i" || s == "img" || s == "li" || s == "listing" ||
    s == "menu" || s == "meta" || s == "nobr" || s == "ol" || s == "p" ||
    s == "pre" || s == "ruby" || s == "s" || s == "small" || s == "span" ||
    s == "strong" || s == "strike" || s == "sub" || s == "sup" || s == "table" ||
    s == "tt" || s == "u" || s == "ul" || s == "var"
}

fn is_mathml_text_integration_tag(s: const u8[:]) -> bool {
    s == "mi" || s == "mo" || s == "mn" || s == "ms" || s == "mtext"
}

fn is_svg_html_integration_tag(s: const u8[:]) -> bool {
    s == "foreignObject" || s == "desc" || s == "title"
}

fn eq_ascii_ci(a: const u8[:], lower_b: const u8[:]) -> bool {
    if a.len != lower_b.len { return false; }
    for i in a.len {
        var c = a[i];
        if c >= 'A' && c <= 'Z' { c = c + 32; }
        if c != lower_b[i] { return false; }
    }
    return true;
}
