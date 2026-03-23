#!/usr/bin/env zsh
set -euo pipefail

# Quick compile & run script for the lab5 CPU (uses iverilog + vvp)
# Usage:
#   ./tool/run_sim.sh           # compile and run the default testbench
#   ./tool/run_sim.sh --wave   # compile/run and open dump.vcd with gtkwave (if produced)
#   ./tool/run_sim.sh --clean  # remove generated simulator binary

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
SRC_DIR="$ROOT_DIR/src"
TEST_DIR="$ROOT_DIR/test/src"
OUT="$ROOT_DIR/bin/simv"
TB="mips_tb"

show_help() {
  cat <<EOF
Usage: $0 [--wave|--clean|--help]
  --wave    Run simulation and open dump.vcd with gtkwave (if produced by testbench)
  --clean   Remove generated simulator binary
  --help    Show this help
EOF
}

if [ ${#@} -gt 1 ]; then
  echo "Too many arguments" >&2
  show_help
  exit 2
fi

if [ ${#@} -eq 1 ]; then
  case "$1" in
    --help)
      show_help
      exit 0
      ;;
    --clean)
      echo "Removing $OUT"
      rm -f "$OUT"
      exit 0
      ;;
    --wave)
      MODE="wave"
      ;;
    *)
      echo "Unknown option: $1" >&2
      show_help
      exit 2
      ;;
  esac
fi

if ! command -v iverilog >/dev/null 2>&1; then
  echo "Error: iverilog not found. Install it (e.g. 'brew install icarus-verilog')" >&2
  exit 3
fi

VERILOG_SOURCES=($SRC_DIR/*.v $SRC_DIR/*.sv $TEST_DIR/*.v)

echo "Compiling Verilog sources..."
iverilog -g2012 -I "$SRC_DIR" -o "$OUT" -s "$TB" "${VERILOG_SOURCES[@]}"

echo "Running simulator... (vvp $OUT)"
vvp "$OUT"

if [ "${MODE:-}" = "wave" ]; then
  VCD_FILE="$ROOT_DIR/dump.vcd"
  if [ -f "$VCD_FILE" ]; then
    if command -v gtkwave >/dev/null 2>&1; then
      echo "Opening $VCD_FILE with gtkwave..."
      gtkwave "$VCD_FILE" &
    else
      echo "dump.vcd produced but gtkwave not found. File: $VCD_FILE"
    fi
  else
    echo "No dump.vcd found. Ensure your testbench calls \$dumpfile/\$dumpvars." 
  fi
fi

echo "Done."
