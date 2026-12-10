# GoodDollar L2 rollup (OP Stack)

GoodDollar L2 runs as an OP Stack chain (chain id 42069, ETH gas token) with the
**official OP Stack L1 contracts**, deployed by
[op-deployer](https://docs.optimism.io/operators/chain-operators/tools/op-deployer).

> **Status: not yet run end to end.** These files were written without access to
> op-deployer or Docker. Expect small fixes on the first run (flag names change
> between op-deployer releases). The custom L1 contracts in `src/bridge/`
> (`OptimismPortal`, `L2OutputOracle`, `SystemConfig`, `L1StandardBridge`) are
> the old approach and op-node can't derive a chain from them; they're not used here.

## What's here

| File | Purpose |
|------|---------|
| `bootstrap.sh <devnet\|sepolia>` | `op-deployer init` → fill in roles → `apply` (deploys L1 contracts) → export `genesis.json`, `rollup.json`, L1 addresses into `generated/<network>/` |
| `docker-compose.yml` | op-geth, op-node (sequencer), op-batcher, op-proposer; plus an Anvil L1 under the `devnet` profile |
| `.env.example` | Keys, role addresses, image versions. Copy to `.env` (gitignored) |

## Local devnet (L1 = Anvil, chain 900)

Needs: Docker, [op-deployer](https://github.com/ethereum-optimism/optimism/releases) on PATH, Foundry (`cast`), python3, openssl.

```bash
cd infra/op-stack
cp .env.example .env              # devnet defaults use Anvil's public dev keys
# set OP_*_IMAGE in .env to versions that match your op-deployer release
docker compose --profile devnet up -d l1
./bootstrap.sh devnet             # also sets NETWORK and DISPUTE_GAME_FACTORY_ADDRESS in .env
docker compose --profile devnet up -d
cast block-number --rpc-url http://localhost:9545   # L2 blocks should advance

# deploy the GoodDollar contracts to the L2 (from the repo root)
forge script script/Deploy.s.sol --rpc-url http://localhost:9545 --broadcast   # see docs/DEPLOYMENT.md
```

## Sepolia testnet

What you need first:

1. **Chain id.** 42069 is the devnet default. Pick an id that no other chain
   uses (check [chainlist.org](https://chainlist.org)) and set `L2_CHAIN_ID`.
2. **Keys.** A deployer with Sepolia ETH (the L1 deploy is many transactions;
   budget about 1 Sepolia ETH). Separate batcher and proposer keys, each funded
   and topped up continuously: the batcher pays L1 fees for every batch.
3. **Role addresses.** `ADMIN_ADDRESS` should be a Safe multisig. Set the sequencer,
   challenger and `FEE_RECIPIENT_ADDRESS` (point it at the UBI treasury to send
   chain fees to UBI).
4. **L1 endpoints.** A Sepolia execution RPC (`L1_RPC_URL`, `OP_L1_RPC`) and a
   beacon API (`OP_L1_BEACON`, with `OP_L1_BEACON_IGNORE=false`), for example from
   Alchemy or Infura. Use `BATCHER_DA_TYPE=blobs`. Set `SEQUENCER_L1_CONFS=4`
   and `VERIFIER_L1_CONFS=4` against reorgs.
5. **Cadence.** The `.env.example` values are for the devnet. On Sepolia set
   `PROPOSAL_INTERVAL=1h` and `BATCHER_MAX_CHANNEL_DURATION` to a few hundred
   L1 blocks (300 is about an hour; at most ~1500), so the batcher fills blobs
   instead of posting every 12 seconds.
6. **A server** for the sequencer stack (4+ vCPU, 16 GB RAM, 500 GB+ SSD for an
   archive op-geth), plus DNS for a public RPC and explorer.

Then: `./bootstrap.sh sepolia`, `docker compose up -d`, and deploy the protocol
contracts to the new L2 as in [docs/DEPLOYMENT.md](../../docs/DEPLOYMENT.md).

Before relying on withdrawals, add **op-challenger** with the cannon absolute
prestate that matches your op-contracts release. With permissioned games
(`GAME_TYPE=1`) only `CHALLENGER_ADDRESS` can challenge.

## GoodDollar-specific behavior to move

The old custom `L1StandardBridge` charged a UBI fee on deposits. The official
bridge doesn't, so that fee has to live in an app-level contract on top of
it, for example a deposit wrapper that skims the UBI fee and calls the
official `L1StandardBridge`. L2 fee vaults can be pointed at the UBI treasury
through `FEE_RECIPIENT_ADDRESS`.
