#!/usr/bin/env python3
"""What changed in Kiro Crew that MyCrew uses?

    tools/run.sh contract            compare the installed Kiro Crew with the recorded one
    tools/run.sh contract --record   record the installed one, after MyCrew was fixed and tested against it

Reads the names in CrewKit/Contract.swift and the server's own source. Only reads; it starts and contacts nothing.

MISSING   MyCrew needs this and it is gone: fix Contract.swift (or the model that uses it).
CHANGED   The server code behind a route differs from the recorded version: read it, usually nothing to do.
Exit code 1 when something is missing.
"""

import ast
import hashlib
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
CONTRACT = HERE.parent / "CrewKit" / "Contract.swift"
LOCK = HERE / "contract-lock.json"
BACKEND = Path("/Applications/KiroCrew.app/Contents/Resources/backend-dist/kirocrew-backend/lib")


def names(contract):
    """Every enum in Contract.swift: name -> (values, source files)."""
    found = {}
    pattern = re.compile(r"(?://\s*@source ([^\n]*)\n\s*)?(?:public )?enum (\w+): String[^{]*\{(.*?)\n    \}", re.S)
    for source, name, body in pattern.findall(contract):
        values = []
        for line in re.findall(r"^        case ([^\n]*)", body, re.M):
            if line.startswith("."):
                continue
            for item in re.split(r",\s*", line):
                case, _, raw = item.partition(" = ")
                values.append(raw.strip('"') if raw else case)
        found[name] = (values, source.split())
    return found


def scan(package):
    """Routes as "METHOD /path" -> handler name, and handler name -> hash of its code without comments."""
    routes, hashes = {}, {}
    for file in (package / "dashboard").rglob("*.py"):
        try:
            tree = ast.parse(file.read_text(errors="ignore"))
        except SyntaxError:
            continue
        for node in ast.walk(tree):
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)) and node.name.startswith("api_"):
                hashes[node.name] = hashlib.sha256(ast.dump(node).encode()).hexdigest()[:16]
            if not (isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute) and node.func.attr.startswith("add_")):
                continue
            words = [a.value for a in node.args if isinstance(a, ast.Constant) and isinstance(a.value, str)]
            path = next((w for w in words if w.startswith("/")), None)
            if path is None:
                continue
            method = words[0] if node.func.attr == "add_route" else node.func.attr[4:].upper()
            inside = [n.attr if isinstance(n, ast.Attribute) else n.id for a in node.args for n in ast.walk(a)
                      if isinstance(n, (ast.Attribute, ast.Name))]
            routes[f"{method} {path}"] = next((n for n in inside if n.startswith("api_")), "")
    return routes, hashes


def main():
    package = next(iter(sorted(BACKEND.glob("python3*/site-packages/kiro_crew"))), None)
    arguments = [a for a in sys.argv[1:] if not a.startswith("--")]
    package = Path(arguments[0]) if arguments else package
    if package is None or not package.is_dir():
        sys.exit("Kiro Crew was not found. Give the path of its kiro_crew folder.")

    info = next(iter(package.parent.glob("kiro_crew-*.dist-info")), None) or next(iter(package.parent.glob("kirocrew-*.dist-info")), None)
    version = info.name.removesuffix(".dist-info").split("-")[1] if info else "unknown"
    contract = CONTRACT.read_text()
    wanted = names(contract)
    registered, code = scan(package)
    dashboard = "\n".join(f.read_text(errors="ignore") for f in (package / "dashboard").rglob("*.py"))

    missing, state = [], {}
    for route in wanted["Route"][0]:
        if route == "GET /":
            continue
        if route not in registered:
            missing.append(f"route {route}")
        else:
            state[route] = code.get(registered[route], "")
    for event in wanted["Event"][0]:
        if f'"{event}"' not in dashboard:
            missing.append(f"event {event}")
    for name, (values, sources) in wanted.items():
        if name in ("Route", "Event"):
            continue
        if not sources:
            missing.append(f"@source note for {name} in Contract.swift")
        texts = {s: (package / s).read_text(errors="ignore") for s in sources if (package / s).is_file()}
        missing += [f"source file {s} (for {name})" for s in sources if s not in texts]
        together = "\n".join(texts.values())
        missing += [f"field {name}.{v}  looked in {', '.join(sources)}" for v in values
                    if not re.search(rf"\b{re.escape(v.rstrip(':'))}\b", together)]

    tested = re.search(r"testedVersions = \[([^\]]*)\]", contract).group(1)
    print(f"Kiro Crew {version}. MyCrew was tested with {tested}.")
    for line in missing:
        print("MISSING ", line)
    if "--record" in sys.argv:
        LOCK.write_text(json.dumps({"version": version, "routes": state}, indent=1, sort_keys=True) + "\n")
        print(f"Recorded {len(state)} routes in {LOCK.name}.")
    else:
        lock = json.loads(LOCK.read_text())
        changed = [r for r, h in state.items() if lock["routes"].get(r) != h]
        for route in changed:
            print("CHANGED ", route, f"({registered[route]})")
        checked = sum(len(v) for v, _ in wanted.values())
        print(f"{checked} names checked, {len(missing)} missing, {len(changed)} routes changed since {lock['version']}.")
    sys.exit(1 if missing else 0)


if __name__ == "__main__":
    main()
