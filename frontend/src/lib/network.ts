/**
 * Network selection — the one place that decides which chain the app talks to.
 *
 * The chain is chosen at build time with NEXT_PUBLIC_CHAIN_ID (default: the
 * local devnet, 42069). Contract addresses come from that chain's
 * deployments/<chainId>.json, written by script/Deploy.s.sol at the repo root.
 *
 * To add a network (testnet, mainnet):
 *   1. deploy:  forge script script/Deploy.s.sol --rpc-url <rpc> --broadcast
 *   2. import its deployments/<chainId>.json below and add it to DEPLOYMENTS
 *   3. add its NETWORKS entry (or pass NEXT_PUBLIC_RPC_URL / _EXPLORER_URL /
 *      _CHAIN_NAME at build time)
 */

import localDevnet from '../../../deployments/42069.json'

export interface Deployment {
  chainId: number
  deployer?: string
  admin?: string
  treasury?: string
  blockNumber?: number
  deployedAt?: number
  contracts: Record<string, string>
}

interface NetworkInfo {
  name: string
  rpcUrl: string
  explorerUrl: string
  testnet: boolean
}

const NETWORKS: Record<number, NetworkInfo> = {
  42069: {
    name: 'GoodDollar L2 Devnet',
    rpcUrl: 'http://127.0.0.1:8545',
    explorerUrl: '',
    testnet: true,
  },
}

const DEPLOYMENTS: Record<number, Deployment> = {
  [localDevnet.chainId]: localDevnet,
}

export const CHAIN_ID: number = Number(process.env.NEXT_PUBLIC_CHAIN_ID || 42069)

const known: NetworkInfo | undefined = NETWORKS[CHAIN_ID]

export const CHAIN_NAME: string =
  process.env.NEXT_PUBLIC_CHAIN_NAME || known?.name || `Chain ${CHAIN_ID}`
export const RPC_URL: string = process.env.NEXT_PUBLIC_RPC_URL || known?.rpcUrl || ''
/** No trailing slash; empty when the network has no explorer. */
export const EXPLORER_URL: string = (
  process.env.NEXT_PUBLIC_EXPLORER_URL || known?.explorerUrl || ''
).replace(/\/+$/, '')
export const IS_TESTNET: boolean = known?.testnet ?? process.env.NEXT_PUBLIC_IS_TESTNET !== 'false'

export const DEPLOYMENT: Deployment = DEPLOYMENTS[CHAIN_ID] ?? { chainId: CHAIN_ID, contracts: {} }

if (!DEPLOYMENTS[CHAIN_ID]) {
  console.error(
    `[network] No deployments/${CHAIN_ID}.json is bundled — contract calls will fail. ` +
      'Deploy with script/Deploy.s.sol and register the file in frontend/src/lib/network.ts.',
  )
}
if (!RPC_URL) {
  console.error(`[network] No RPC URL for chain ${CHAIN_ID}: set NEXT_PUBLIC_RPC_URL.`)
}

/** Explorer link for a tx hash or address, or undefined when there is no explorer. */
export function explorerLink(kind: 'tx' | 'address', value: string): string | undefined {
  return EXPLORER_URL ? `${EXPLORER_URL}/${kind}/${value}` : undefined
}
