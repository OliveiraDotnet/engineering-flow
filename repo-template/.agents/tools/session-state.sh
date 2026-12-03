#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  session-state.sh init --card <id> [--tier 0|1|2] [--branch <name>] [--phase <name>] [--role <name>] [--criteria <csv>] [--decisions <csv>] [--next-action <text>] [--repo <path>]
  session-state.sh update [--tier 0|1|2] [--branch <name>] [--phase <name>] [--role <name>] [--attempt <n>] [--decisions <csv>] [--criterion-id <id> --criterion-status <status> [--criterion-artifact <path>]] [--dead-end <text>] [--next-action <text>] [--files-touched <csv>] [--increment-blocked] [--increment-envelope-violation] [--gate gate1|gate2 --approved-by <name>] [--max-depth <1-5> [--decision-ref <id>]] [--token-budget <n>] [--repo <path>]
  session-state.sh delegate --parent <root|id> --role <name> [--harness <h>] [--model <m>] [--repo <path>]
  session-state.sh spend --delegation <id> --tokens-in <n> --tokens-out <n> [--source reported|estimated|declared] [--repo <path>]
  session-state.sh show [--json] [--repo <path>]
  session-state.sh close [--rework-post-gate2] [--keep-state] [--keep-runtime] [--repo <path>]

Exit codes: 15 = DEPTH_EXCEEDED (delegate beyond maxDepth / max children), 16 = BUDGET_EXCEEDED (tokensUsed > tokenBudget).
Limits come from the ef:budget block of .agent-pack/.runtime/TASK_SPEC.md when present (max_depth, max_tokens_per_cycle, max_children_per_node).
Without it: depth 3 is enforced and tokens are UNMETERED (no block).

Files (gitignored):
  <repo>/.agent-pack/.runtime/session-state.json
  <repo>/.agent-pack/.runtime/metrics.jsonl
USAGE
}

[ $# -ge 1 ] || { usage >&2; exit 2; }
command="$1"; shift
case "$command" in
  init|update|show|close|delegate|spend) ;;
  -h|--help) usage; exit 0 ;;
  *) echo "Unknown command: $command" >&2; usage >&2; exit 2 ;;
esac

card=""; tier=""; branch=""; phase=""; role=""; attempt="-1"
criteria=""; decisions=""; criterion_id=""; criterion_status=""; criterion_artifact=""
dead_end=""; next_action=""; files_touched=""
gate=""; approved_by=""; max_depth=""; decision_ref=""; token_budget=""
parent=""; delegation=""; harness_name=""; model_name=""; tokens_in=""; tokens_out=""; spend_source="reported"
inc_blocked=0; inc_envelope=0; rework_post_gate2=0; keep_state=0; keep_runtime=0; as_json=0
repo="."

while [ $# -gt 0 ]; do
  case "$1" in
    --card) card="${2:?--card requires a value}"; shift 2 ;;
    --tier) tier="${2:?--tier requires a value}"; shift 2 ;;
    --branch) branch="${2:?--branch requires a value}"; shift 2 ;;
    --phase) phase="${2:?--phase requires a value}"; shift 2 ;;
    --role) role="${2:?--role requires a value}"; shift 2 ;;
    --attempt) attempt="${2:?--attempt requires a value}"; shift 2 ;;
    --criteria) criteria="${2:?--criteria requires a value}"; shift 2 ;;
    --decisions) decisions="${2:?--decisions requires a value}"; shift 2 ;;
    --criterion-id) criterion_id="${2:?--criterion-id requires a value}"; shift 2 ;;
    --criterion-status) criterion_status="${2:?--criterion-status requires a value}"; shift 2 ;;
    --criterion-artifact) criterion_artifact="${2:?--criterion-artifact requires a value}"; shift 2 ;;
    --dead-end) dead_end="${2:?--dead-end requires a value}"; shift 2 ;;
    --next-action) next_action="${2:?--next-action requires a value}"; shift 2 ;;
    --files-touched) files_touched="${2:?--files-touched requires a value}"; shift 2 ;;
    --increment-blocked) inc_blocked=1; shift ;;
    --increment-envelope-violation) inc_envelope=1; shift ;;
    --rework-post-gate2) rework_post_gate2=1; shift ;;
    --keep-state) keep_state=1; shift ;;
    --keep-runtime) keep_runtime=1; shift ;;
    --json) as_json=1; shift ;;
    --gate) gate="${2:?--gate requires a value}"; shift 2 ;;
    --approved-by) approved_by="${2:?--approved-by requires a value}"; shift 2 ;;
    --max-depth) max_depth="${2:?--max-depth requires a value}"; shift 2 ;;
    --decision-ref) decision_ref="${2:?--decision-ref requires a value}"; shift 2 ;;
    --token-budget) token_budget="${2:?--token-budget requires a value}"; shift 2 ;;
    --parent) parent="${2:?--parent requires a value}"; shift 2 ;;
    --delegation) delegation="${2:?--delegation requires a value}"; shift 2 ;;
    --harness) harness_name="${2:?--harness requires a value}"; shift 2 ;;
    --model) model_name="${2:?--model requires a value}"; shift 2 ;;
    --tokens-in) tokens_in="${2:?--tokens-in requires a value}"; shift 2 ;;
    --tokens-out) tokens_out="${2:?--tokens-out requires a value}"; shift 2 ;;
    --source) spend_source="${2:?--source requires a value}"; shift 2 ;;
    --repo) repo="${2:?--repo requires a value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

REPO_ROOT="$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null || (cd "$repo" && pwd))"
RUNTIME_DIR="$REPO_ROOT/.agent-pack/.runtime"
STATE_FILE="$RUNTIME_DIR/session-state.json"
METRICS_FILE="$RUNTIME_DIR/metrics.jsonl"
CURRENT_HEAD="$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo none)"
CURRENT_BRANCH="$(git -C "$REPO_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)"
NOW_UTC="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
TODAY_UTC="$(date -u +%Y-%m-%d)"

if ! command -v python3 >/dev/null 2>&1; then
  echo "session-state.sh requires python3 for safe JSON handling." >&2
  exit 1
fi

export EF_CMD="$command" EF_STATE_FILE="$STATE_FILE" EF_METRICS_FILE="$METRICS_FILE"
export EF_RUNTIME_DIR="$RUNTIME_DIR" EF_HEAD="$CURRENT_HEAD" EF_CUR_BRANCH="$CURRENT_BRANCH"
export EF_NOW="$NOW_UTC" EF_TODAY="$TODAY_UTC"
export EF_CARD="$card" EF_TIER="$tier" EF_BRANCH="$branch" EF_PHASE="$phase"
export EF_ROLE="$role" EF_ATTEMPT="$attempt" EF_CRITERIA="$criteria" EF_DECISIONS="$decisions"
export EF_CRIT_ID="$criterion_id" EF_CRIT_STATUS="$criterion_status" EF_CRIT_ARTIFACT="$criterion_artifact"
export EF_DEAD_END="$dead_end" EF_NEXT_ACTION="$next_action" EF_FILES_TOUCHED="$files_touched"
export EF_GATE="$gate" EF_APPROVED_BY="$approved_by" EF_MAX_DEPTH="$max_depth" EF_DECISION_REF="$decision_ref" EF_TOKEN_BUDGET="$token_budget"
export EF_PARENT="$parent" EF_DELEGATION="$delegation" EF_HARNESS="$harness_name" EF_MODEL="$model_name"
export EF_TOKENS_IN="$tokens_in" EF_TOKENS_OUT="$tokens_out" EF_SPEND_SOURCE="$spend_source" EF_REPO_ROOT="$REPO_ROOT"
export EF_INC_BLOCKED="$inc_blocked" EF_INC_ENVELOPE="$inc_envelope"
export EF_REWORK="$rework_post_gate2" EF_KEEP_STATE="$keep_state" EF_KEEP_RUNTIME="$keep_runtime" EF_AS_JSON="$as_json"

python3 - <<'PY'
import glob, json, os, sys

cmd = os.environ["EF_CMD"]
state_file = os.environ["EF_STATE_FILE"]
metrics_file = os.environ["EF_METRICS_FILE"]
runtime_dir = os.environ["EF_RUNTIME_DIR"]
now = os.environ["EF_NOW"]
today = os.environ["EF_TODAY"]

def split_csv(raw):
    out = []
    for part in (raw or "").split(","):
        p = part.strip()
        if p and p not in out:
            out.append(p)
    return out

def read_state():
    if not os.path.isfile(state_file):
        return None
    with open(state_file, "r", encoding="utf-8") as fh:
        return json.load(fh)

def write_state(data):
    os.makedirs(runtime_dir, exist_ok=True)
    with open(state_file, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(data, fh, indent=2, ensure_ascii=False)
        fh.write("\n")

def clear_transient_runtime():
    removed = 0
    for name in ("TASK_SPEC.md", "test-status.json", "NEXT_PROMPT.md"):
        p = os.path.join(runtime_dir, name)
        if os.path.isfile(p):
            os.remove(p)
            removed += 1
    for pattern in ("implementor-prompt-*.md", "tester-prompt-*.md"):
        for p in glob.glob(os.path.join(runtime_dir, pattern)):
            if os.path.isfile(p):
                os.remove(p)
                removed += 1
    return removed

DEFAULT_MAX_DEPTH = 3
DEFAULT_MAX_CHILDREN = 3

def spec_budget():
    """Parse ef:budget from TASK_SPEC.md. Returns dict or None."""
    path = os.path.join(runtime_dir, "TASK_SPEC.md")
    if not os.path.isfile(path):
        return None
    with open(path, "r", encoding="utf-8-sig") as fh:
        text = fh.read()
    b = text.find("<!-- ef:budget:begin -->")
    e = text.find("<!-- ef:budget:end -->")
    if b < 0 or e < b:
        return None
    out = {}
    for line in text[b:e].splitlines():
        if ":" in line and not line.strip().startswith("<!--"):
            k, v = line.split(":", 1)
            out[k.strip()] = v.strip()
    return out

def ensure_breaker_fields(state):
    state.setdefault("depth", 0)
    state.setdefault("maxDepth", DEFAULT_MAX_DEPTH)
    state.setdefault("maxChildren", DEFAULT_MAX_CHILDREN)
    state.setdefault("tokenBudget", None)
    state.setdefault("tokensUsed", 0)
    state.setdefault("tokenSource", "declared")
    state.setdefault("status", "ACTIVE")
    state.setdefault("delegations", [])
    state.setdefault("gates", {})
    return state

def apply_spec_budget(state):
    """ef:budget in TASK_SPEC wins. Exits 2 on invalid values."""
    spec = spec_budget()
    if spec is None:
        return
    try:
        if "max_depth" in spec:
            md = int(spec["max_depth"])
            if md < 1 or (md > 5 and not spec.get("decision_ref")):
                sys.stderr.write("ef:budget max_depth must be 1-5 (above 5 needs decision_ref)\n")
                sys.exit(2)
            state["maxDepth"] = md
        if "max_tokens_per_cycle" in spec:
            state["tokenBudget"] = int(spec["max_tokens_per_cycle"])
        if "max_children_per_node" in spec:
            state["maxChildren"] = int(spec["max_children_per_node"])
    except ValueError:
        sys.stderr.write("ef:budget values must be integers\n")
        sys.exit(2)

if cmd == "init":
    card = os.environ["EF_CARD"].strip()
    if not card:
        sys.stderr.write("init requires --card <id>\n")
        sys.exit(2)
    tier_raw = os.environ["EF_TIER"].strip()
    tier = int(tier_raw) if tier_raw in ("0", "1", "2") else 1
    branch = os.environ["EF_BRANCH"].strip() or os.environ["EF_CUR_BRANCH"]
    role = os.environ["EF_ROLE"].strip() or "Engenheiro-Chefe"
    phase = os.environ["EF_PHASE"].strip() or "triagem"
    attempt = int(os.environ["EF_ATTEMPT"])
    if attempt < 0:
        attempt = 0
    state = {
        "schemaVersion": "6.0",
        "card": card,
        "tier": tier,
        "branch": branch,
        "phase": phase,
        "activeRole": role,
        "headCommit": os.environ["EF_HEAD"],
        "attempt": attempt,
        "criteria": [{"id": c, "status": "pending", "artifact": None} for c in split_csv(os.environ["EF_CRITERIA"])],
        "decisionsInScope": split_csv(os.environ["EF_DECISIONS"]),
        "deadEnds": [],
        "filesTouched": split_csv(os.environ["EF_FILES_TOUCHED"]),
        "blockedDecisions": 0,
        "envelopeViolations": 0,
        "nextAction": os.environ["EF_NEXT_ACTION"].strip(),
        "createdAt": now,
        "updatedAt": now,
    }
    ensure_breaker_fields(state)
    write_state(state)
    print(f"Session state initialized: {state_file} (card={card}, tier={tier}, role={role})")

elif cmd == "update":
    state = read_state()
    if state is None:
        sys.stderr.write(f"No session state found at {state_file}. Run 'init' first.\n")
        sys.exit(3)
    if os.environ["EF_TIER"].strip() in ("0", "1", "2"):
        state["tier"] = int(os.environ["EF_TIER"].strip())
    if os.environ["EF_BRANCH"].strip():
        state["branch"] = os.environ["EF_BRANCH"].strip()
    if os.environ["EF_PHASE"].strip():
        state["phase"] = os.environ["EF_PHASE"].strip()
    if os.environ["EF_ROLE"].strip():
        state["activeRole"] = os.environ["EF_ROLE"].strip()
    attempt = int(os.environ["EF_ATTEMPT"])
    if attempt >= 0:
        state["attempt"] = attempt
    if os.environ["EF_NEXT_ACTION"].strip():
        state["nextAction"] = os.environ["EF_NEXT_ACTION"].strip()
    if os.environ["EF_INC_BLOCKED"] == "1":
        state["blockedDecisions"] = int(state.get("blockedDecisions", 0)) + 1
    if os.environ["EF_INC_ENVELOPE"] == "1":
        state["envelopeViolations"] = int(state.get("envelopeViolations", 0)) + 1
    for d in split_csv(os.environ["EF_DECISIONS"]):
        if d not in state["decisionsInScope"]:
            state["decisionsInScope"].append(d)
    for f in split_csv(os.environ["EF_FILES_TOUCHED"]):
        if f not in state["filesTouched"]:
            state["filesTouched"].append(f)
    dead_end = os.environ["EF_DEAD_END"].strip()
    if dead_end and dead_end not in state["deadEnds"]:
        state["deadEnds"].append(dead_end)
    cid = os.environ["EF_CRIT_ID"].strip()
    if cid:
        cstatus = os.environ["EF_CRIT_STATUS"].strip() or "pending"
        cart = os.environ["EF_CRIT_ARTIFACT"].strip() or None
        found = False
        for item in state["criteria"]:
            if item["id"] == cid:
                item["status"] = cstatus
                if cart is not None:
                    item["artifact"] = cart
                found = True
                break
        if not found:
            state["criteria"].append({"id": cid, "status": cstatus, "artifact": cart})
    ensure_breaker_fields(state)
    gate = os.environ["EF_GATE"].strip()
    if gate:
        if gate not in ("gate1", "gate2"):
            sys.stderr.write("--gate must be gate1 or gate2\n")
            sys.exit(2)
        who = os.environ["EF_APPROVED_BY"].strip()
        if not who:
            sys.stderr.write("--gate requires --approved-by <name>\n")
            sys.exit(2)
        state["gates"][gate] = {"approvedBy": who, "approvedAt": now, "head": os.environ["EF_HEAD"]}
    if os.environ["EF_MAX_DEPTH"].strip():
        try:
            md = int(os.environ["EF_MAX_DEPTH"])
        except ValueError:
            sys.stderr.write("--max-depth must be an integer\n")
            sys.exit(2)
        if md < 1 or (md > 5 and not os.environ["EF_DECISION_REF"].strip()):
            sys.stderr.write("--max-depth must be 1-5 (above 5 needs --decision-ref)\n")
            sys.exit(2)
        state["maxDepth"] = md
    if os.environ["EF_TOKEN_BUDGET"].strip():
        try:
            state["tokenBudget"] = int(os.environ["EF_TOKEN_BUDGET"])
        except ValueError:
            sys.stderr.write("--token-budget must be an integer\n")
            sys.exit(2)
    state["headCommit"] = os.environ["EF_HEAD"]
    state["updatedAt"] = now
    write_state(state)
    print(f"Session state updated: card={state['card']} phase={state['phase']} role={state['activeRole']} attempt={state['attempt']}")

elif cmd == "delegate":
    state = read_state()
    if state is None:
        sys.stderr.write(f"No session state found at {state_file}. Run 'init' first.\n")
        sys.exit(3)
    ensure_breaker_fields(state)
    apply_spec_budget(state)
    parent = os.environ["EF_PARENT"].strip()
    role = os.environ["EF_ROLE"].strip()
    if not parent or not role:
        sys.stderr.write("delegate requires --parent <root|id> and --role <name>\n")
        sys.exit(2)
    if parent == "root":
        parent_depth = 0
    else:
        match = [d for d in state["delegations"] if d["id"] == parent]
        if not match:
            sys.stderr.write(f"Unknown parent delegation: {parent}\n")
            sys.exit(2)
        parent_depth = int(match[0]["depth"])
    new_depth = parent_depth + 1
    children = [d for d in state["delegations"] if d["parent"] == parent]
    if new_depth > int(state["maxDepth"]) or len(children) >= int(state["maxChildren"]):
        state["status"] = "DEPTH_EXCEEDED"
        state["updatedAt"] = now
        write_state(state)
        why = f"depth {new_depth} > maxDepth {state['maxDepth']}" if new_depth > int(state["maxDepth"]) else f"children {len(children)} >= maxChildren {state['maxChildren']}"
        sys.stderr.write(f"DEPTH_EXCEEDED: {why}. Return to the delegator/Tech Lead; node not created.\n")
        sys.exit(15)
    node_id = f"d{len(state['delegations']) + 1}"
    state["delegations"].append({
        "id": node_id, "parent": parent, "role": role, "depth": new_depth,
        "harness": os.environ["EF_HARNESS"].strip() or None,
        "model": os.environ["EF_MODEL"].strip() or None,
        "tokensIn": 0, "tokensOut": 0, "source": None, "status": "ACTIVE", "startedAt": now,
    })
    state["depth"] = max(int(state.get("depth", 0)), new_depth)
    state["updatedAt"] = now
    write_state(state)
    print(f"Delegation created: id={node_id} parent={parent} role={role} depth={new_depth}/{state['maxDepth']}")

elif cmd == "spend":
    state = read_state()
    if state is None:
        sys.stderr.write(f"No session state found at {state_file}. Run 'init' first.\n")
        sys.exit(3)
    ensure_breaker_fields(state)
    apply_spec_budget(state)
    did = os.environ["EF_DELEGATION"].strip()
    source = os.environ["EF_SPEND_SOURCE"].strip()
    if source not in ("reported", "estimated", "declared"):
        sys.stderr.write("--source must be reported, estimated or declared\n")
        sys.exit(2)
    try:
        tin = int(os.environ["EF_TOKENS_IN"] or "0")
        tout = int(os.environ["EF_TOKENS_OUT"] or "0")
    except ValueError:
        sys.stderr.write("--tokens-in/--tokens-out must be integers\n")
        sys.exit(2)
    if tin < 0 or tout < 0:
        sys.stderr.write("token counts must be >= 0\n")
        sys.exit(2)
    match = [d for d in state["delegations"] if d["id"] == did]
    if not match:
        sys.stderr.write(f"Unknown delegation: {did}\n")
        sys.exit(2)
    node = match[0]
    node["tokensIn"] = int(node.get("tokensIn", 0)) + tin
    node["tokensOut"] = int(node.get("tokensOut", 0)) + tout
    node["source"] = source if node.get("source") in (None, source) else "estimated"
    state["tokensUsed"] = sum(int(d.get("tokensIn", 0)) + int(d.get("tokensOut", 0)) for d in state["delegations"])
    state["tokenSource"] = "estimated" if any(d.get("source") == "estimated" for d in state["delegations"]) else source
    budget = state.get("tokenBudget")
    exceeded = budget is not None and state["tokensUsed"] > int(budget)
    if exceeded:
        state["status"] = "BUDGET_EXCEEDED"
        node["status"] = "BUDGET_EXCEEDED"
    state["updatedAt"] = now
    write_state(state)
    shown_budget = "UNMETERED" if budget is None else str(budget)
    if exceeded:
        sys.stderr.write(f"BUDGET_EXCEEDED: tokens {state['tokensUsed']} > {budget}. Return to the Tech Lead; cycle stopped.\n")
        sys.exit(16)
    print(f"Spend recorded: delegation={did} total={state['tokensUsed']}/{shown_budget} source={state['tokenSource']}")

elif cmd == "show":
    state = read_state()
    if state is None:
        print("no active session-state")
        sys.exit(0)
    if os.environ["EF_AS_JSON"] == "1":
        print(json.dumps(state, indent=2, ensure_ascii=False))
        sys.exit(0)
    print(f"Session: {state['card']} | Tier {state['tier']} | Branch: {state['branch']} | HEAD: {state['headCommit']}")
    print(f"Phase: {state['phase']} | Active Role: {state['activeRole']} | Attempt: {state['attempt']}")
    ensure_breaker_fields(state)
    budget = state.get("tokenBudget")
    print(f"Depth: {state['depth']}/{state['maxDepth']} | Tokens: {state['tokensUsed']}/{'UNMETERED' if budget is None else budget} | Status: {state['status']}")
    if state["gates"]:
        print("Gates: " + ", ".join(f"{k}={v.get('approvedBy')}" for k, v in sorted(state["gates"].items())))
    if state.get("decisionsInScope"):
        print("Decisions in scope: " + ", ".join(state["decisionsInScope"]))
    if state.get("criteria"):
        print("Criteria: " + ", ".join(f"{c['id']}={c['status']}" for c in state["criteria"]))
    if state.get("deadEnds"):
        print("Dead ends (DO NOT REPEAT):")
        for d in state["deadEnds"]:
            print(f"  - {d}")
    if state.get("filesTouched"):
        print("Files touched: " + ", ".join(state["filesTouched"]))
    if state.get("nextAction"):
        print(f"Next action: {state['nextAction']}")

elif cmd == "close":
    state = read_state()
    if state is None:
        print("no active session-state to close")
        sys.exit(0)
    os.makedirs(runtime_dir, exist_ok=True)
    metric = {
        "date": today,
        "closed_at": now,
        "card": state["card"],
        "tier": state["tier"],
        "branch": state["branch"],
        "harness_attempts": state.get("attempt", 0),
        "envelope_violations": state.get("envelopeViolations", 0),
        "blocked_decisions": state.get("blockedDecisions", 0),
        "dead_ends_count": len(state.get("deadEnds", [])),
        "rework_post_gate2": os.environ["EF_REWORK"] == "1",
    }
    ensure_breaker_fields(state)
    metric["max_depth_reached"] = max([int(state.get("depth", 0))] + [int(d.get("depth", 0)) for d in state["delegations"]])
    metric["tokens_total"] = int(state["tokensUsed"])
    metric["breaker"] = state["status"] if state["status"] in ("DEPTH_EXCEEDED", "BUDGET_EXCEEDED") else "none"
    with open(metrics_file, "a", encoding="utf-8", newline="\n") as fh:
        fh.write(json.dumps(metric, separators=(",", ":"), ensure_ascii=False) + "\n")
    if os.environ["EF_KEEP_STATE"] != "1" and os.path.isfile(state_file):
        os.remove(state_file)
    cleaned = 0
    if os.environ["EF_KEEP_STATE"] != "1" and os.environ["EF_KEEP_RUNTIME"] != "1":
        cleaned = clear_transient_runtime()
    print(f"Session closed and metric recorded: {metrics_file} (card={state['card']}, tier={state['tier']}, attempts={state.get('attempt', 0)}, runtime_cleaned={cleaned})")
PY
