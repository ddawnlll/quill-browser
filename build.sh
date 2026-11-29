#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT/build"
mkdir -p "$BUILD_DIR"

cmd="${1:-all}"

build_all() {
    if [ -f "$ROOT/core/main.goose" ]; then
        goose build -o "$BUILD_DIR/quill" "$ROOT/core/main.goose"
    fi
    if [ -f "$ROOT/tests/run_tokenizer_tests.goose" ]; then
        goose build -o "$BUILD_DIR/run_tokenizer_tests" "$ROOT/tests/run_tokenizer_tests.goose"
    fi
    if [ -f "$ROOT/tests/run_dom_tests.goose" ]; then
        goose build -o "$BUILD_DIR/run_dom_tests" "$ROOT/tests/run_dom_tests.goose"
    fi
    if [ -f "$ROOT/tests/run_tree_tests.goose" ]; then
        goose build -o "$BUILD_DIR/run_tree_tests" "$ROOT/tests/run_tree_tests.goose"
    fi
    if [ -f "$ROOT/tests/run_css_tests.goose" ]; then
        goose build -o "$BUILD_DIR/run_css_tests" "$ROOT/tests/run_css_tests.goose"
    fi
    if [ -f "$ROOT/tests/run_style_tests.goose" ]; then
        goose build -o "$BUILD_DIR/run_style_tests" "$ROOT/tests/run_style_tests.goose"
    fi
    if [ -f "$ROOT/bench/style-diff/dump_styles.goose" ]; then
        goose build -o "$BUILD_DIR/dump_styles" "$ROOT/bench/style-diff/dump_styles.goose"
    fi
    if [ -f "$ROOT/bench/e2-dom-churn/e2_dom_churn.goose" ]; then
        goose build -o "$BUILD_DIR/e2_dom_churn" "$ROOT/bench/e2-dom-churn/e2_dom_churn.goose"
    fi
    if [ -f "$ROOT/bench/e2-dom-churn/e2_v2_dom_churn.goose" ]; then
        goose build -o "$BUILD_DIR/e2_v2_dom_churn" "$ROOT/bench/e2-dom-churn/e2_v2_dom_churn.goose"
    fi
}

run_tests() {
    if [ -x "$BUILD_DIR/run_tokenizer_tests" ]; then
        "$BUILD_DIR/run_tokenizer_tests" "$ROOT/tests/html5lib-tests/tokenizer"
    fi
    if [ -x "$BUILD_DIR/run_dom_tests" ]; then
        "$BUILD_DIR/run_dom_tests"
    fi
    if [ -x "$BUILD_DIR/run_tree_tests" ]; then
        "$BUILD_DIR/run_tree_tests" "$ROOT/tests/wpt-tree-construction"
    fi
    if [ -x "$BUILD_DIR/run_css_tests" ]; then
        "$BUILD_DIR/run_css_tests" "$ROOT/tests/css-parsing-tests"
    fi
    if [ -x "$BUILD_DIR/run_style_tests" ]; then
        "$BUILD_DIR/run_style_tests"
    fi
}

case "$cmd" in
    build) build_all ;;
    test)  build_all && run_tests ;;
    all)   build_all && run_tests ;;
    clean) rm -rf "$BUILD_DIR" ;;
    *)     echo "Usage: $0 [build|test|all|clean]" >&2; exit 1 ;;
esac
