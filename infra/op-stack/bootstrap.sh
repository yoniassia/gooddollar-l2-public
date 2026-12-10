#!/usr/bin/env bash
# Deploy the official OP Stack L1 contracts for GoodDollar L2 with op-deployer
# and write the L2 genesis and rollup config.
#
#   ./bootstrap.sh devnet     # L1 = local Anvil (chain 900), see README
#   ./bootstrap.sh sepolia    # L1 = Sepolia; needs funded keys in .env
#
# Needs: op-deployer on PATH (or OP_DEPLOYER=/path/to/op-deployer), python3,
# openssl. Reads .env (copy .env.example). Writes generated/<network>/ and sets
# NETWORK and DISPUTE_GAME_FACTORY_ADDRESS in .env.
#
# Re-running is safe: op-deployer keeps its state in generated/<network>/ and
# only deploys what is missing.
set -euo pipefail
cd "$(dirname "$0")"

NETWORK="${1:-}"
case "$NETWORK" in
  devnet) L1_CHAIN_ID=900; INTENT_TYPE=custom ;;
  sepolia) L1_CHAIN_ID=11155111; INTENT_TYPE=standard-overrides ;;
  *) echo "usage: $0 <devnet|sepolia>" >&2; exit 1 ;;
esac

[ -f .env ] || { echo "No .env: cp .env.example .env and fill it in" >&2; exit 1; }
set -a; . ./.env; set +a

OP_DEPLOYER="${OP_DEPLOYER:-op-deployer}"
command -v "$OP_DEPLOYER" >/dev/null || { echo "op-deployer not found: install it or set OP_DEPLOYER" >&2; exit 1; }

ANVIL_KEY0=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
for var in L1_RPC_URL L2_CHAIN_ID DEPLOYER_PRIVATE_KEY ADMIN_ADDRESS PROPOSER_ADDRESS BATCHER_ADDRESS \
           SEQUENCER_ADDRESS CHALLENGER_ADDRESS FEE_RECIPIENT_ADDRESS; do
  [ -n "${!var:-}" ] || { echo "$var is not set in .env" >&2; exit 1; }
done
if [ "$NETWORK" != devnet ] && [ "$DEPLOYER_PRIVATE_KEY" = "$ANVIL_KEY0" ]; then
  echo "Refusing to use Anvil's public dev key on $NETWORK" >&2; exit 1
fi

actual_l1=$(cast chain-id --rpc-url "$L1_RPC_URL" 2>/dev/null || true)
[ "$actual_l1" = "$L1_CHAIN_ID" ] || { echo "L1 at $L1_RPC_URL has chain id '${actual_l1}', expected $L1_CHAIN_ID" >&2; exit 1; }

OUT="generated/$NETWORK"
mkdir -p "$OUT"

# 1. Intent: let op-deployer write the file for its own version, then fill in roles.
if [ ! -f "$OUT/intent.toml" ]; then
  "$OP_DEPLOYER" init --l1-chain-id "$L1_CHAIN_ID" --l2-chain-ids "$L2_CHAIN_ID" \
    --workdir "$OUT" --intent-type "$INTENT_TYPE"
fi
python3 - "$OUT/intent.toml" "$NETWORK" <<'PY'
import os, re, sys
path, network = sys.argv[1], sys.argv[2]
env = os.environ
roles = {
    # superchain + chain ownership
    "proxyAdminOwner": env["ADMIN_ADDRESS"], "protocolVersionsOwner": env["ADMIN_ADDRESS"],
    "guardian": env["ADMIN_ADDRESS"], "l1ProxyAdminOwner": env["ADMIN_ADDRESS"],
    "l2ProxyAdminOwner": env["ADMIN_ADDRESS"], "systemConfigOwner": env["ADMIN_ADDRESS"],
    # operators
    "unsafeBlockSigner": env["SEQUENCER_ADDRESS"], "batcher": env["BATCHER_ADDRESS"],
    "proposer": env["PROPOSER_ADDRESS"], "challenger": env["CHALLENGER_ADDRESS"],
    # fee vaults: point FEE_RECIPIENT_ADDRESS at the UBI treasury
    "baseFeeVaultRecipient": env["FEE_RECIPIENT_ADDRESS"], "l1FeeVaultRecipient": env["FEE_RECIPIENT_ADDRESS"],
    "sequencerFeeVaultRecipient": env["FEE_RECIPIENT_ADDRESS"],
}
text = open(path).read()
for key, addr in roles.items():
    text = re.sub(rf'(?m)^(\s*{key}\s*=\s*)"0x[0-9a-fA-F]{{40}}"', rf'\g<1>"{addr}"', text)
if network == "devnet":
    text = re.sub(r'(?m)^(\s*fundDevAccounts\s*=\s*)false', r'\g<1>true', text)
open(path, "w").write(text)
left = re.findall(r'(?m)^\s*(\w+)\s*=\s*"0x0{40}"', text)
if left:
    sys.exit(f"intent.toml still has zero addresses for: {', '.join(left)}")
PY

# 2. Deploy the L1 contracts (idempotent).
"$OP_DEPLOYER" apply --workdir "$OUT" --l1-rpc-url "$L1_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY"

# 3. Export genesis, rollup config and L1 addresses.
"$OP_DEPLOYER" inspect genesis --workdir "$OUT" "$L2_CHAIN_ID" > "$OUT/genesis.json"
"$OP_DEPLOYER" inspect rollup --workdir "$OUT" "$L2_CHAIN_ID" > "$OUT/rollup.json"
"$OP_DEPLOYER" inspect l1 --workdir "$OUT" "$L2_CHAIN_ID" > "$OUT/l1-addresses.json"

python3 - "$OUT/l1-addresses.json" > "$OUT/addresses.env" <<'PY'
import json, sys
def walk(node, found):
    if isinstance(node, dict):
        for k, v in node.items():
            if isinstance(v, str) and v.startswith("0x") and len(v) == 42:
                found[k] = v
            else:
                walk(v, found)
    return found
found = walk(json.load(open(sys.argv[1])), {})
for k, v in found.items():
    if k.lower().startswith("disputegamefactoryproxy"):
        print(f"DISPUTE_GAME_FACTORY_ADDRESS={v}")
    if k.lower().startswith("optimismportalproxy"):
        print(f"OPTIMISM_PORTAL_ADDRESS={v}")
    if k.lower().startswith("l1standardbridgeproxy"):
        print(f"L1_STANDARD_BRIDGE_ADDRESS={v}")
PY

# 4. Engine API secret shared by op-geth and op-node.
[ -f generated/jwt.txt ] || openssl rand -hex 32 > generated/jwt.txt

# 5. Point .env at this network so docker compose mounts its files and the
#    proposer finds the DisputeGameFactory.
set_env() {
  if grep -q "^$1=" .env; then sed -i.bak "s|^$1=.*|$1=$2|" .env && rm -f .env.bak; else echo "$1=$2" >> .env; fi
}
set_env NETWORK "$NETWORK"
dgf=$(sed -n 's/^DISPUTE_GAME_FACTORY_ADDRESS=//p' "$OUT/addresses.env")
[ -n "$dgf" ] || { echo "No DisputeGameFactory in $OUT/l1-addresses.json" >&2; exit 1; }
set_env DISPUTE_GAME_FACTORY_ADDRESS "$dgf"

echo "Done. Wrote $OUT/{genesis.json,rollup.json,l1-addresses.json,addresses.env} and updated .env."
echo "Next: docker compose up -d"
