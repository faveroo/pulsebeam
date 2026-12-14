#!/bin/sh
set -eu
case "${1:-monitor}" in
  monitor) module=pulsebeam ;;
  web) module=pulsebeam@web_app ;;
  *) printf 'Expected monitor or web.\n' >&2; exit 1 ;;
esac
base=$(dirname "$0")
exec erl -pa "$base"/*/ebin -eval "pulsebeam@@main:run('$module')" -noshell
