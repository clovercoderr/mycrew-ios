#!/bin/bash
# tools/run.sh fake | contract [folder of kiro_crew] [--record]
# Uses the Python that ships with Kiro Crew when it is installed. Otherwise your own python3,
# which needs one package: python3 -m pip install --require-hashes -r tools/requirements.txt
set -eu
cd "$(dirname "$0")/.."
python=${PYTHON:-/Applications/KiroCrew.app/Contents/Resources/backend-dist/kirocrew-backend/bin/python3.12}
[ -x "$python" ] || python=$(command -v "${PYTHON:-python3}")
export PYTHONDONTWRITEBYTECODE=1
what=${1:-}; shift || true
case $what in
  fake) exec "$python" tools/fake_gateway.py "$@" ;;
  contract) exec "$python" tools/contract_check.py "$@" ;;
  *) sed -n 2,4p "$0"; exit 2 ;;
esac
