/**
 * Network selection: the one place the app learns which chain it talks to.
 *
 * next.config.js resolves the chain at build time. NEXT_PUBLIC_CHAIN_ID
 * (default: the local devnet, 42069) picks deployments/<chainId>.json, which is
 * bundled here as '@deployment'; the build fails if that file is missing, or if
 * a chain other than the devnet has no NEXT_PUBLIC_RPC_URL. Optional:
 * NEXT_PUBLIC_CHAIN_NAME, NEXT_PUBLIC_EXPLORER_URL, NEXT_PUBLIC_IS_TESTNET.
 *
 * To add a network: deploy with script/Deploy.s.sol, commit its
 * deployments/<chainId>.json, and build with NEXT_PUBLIC_CHAIN_ID=<chainId>.
 */

import deployment from '@deployment'

/** deployments/<chainId>.json, written by script/Deploy.s.sol */
export const DEPLOYMENT: { chainId: number; contracts: Record<string, string> } = deployment

export const CHAIN_ID: number = deployment.chainId
export const CHAIN_NAME: string = process.env.NEXT_PUBLIC_CHAIN_NAME || 'GoodDollar L2'
/** Set by next.config.js (the devnet default, or NEXT_PUBLIC_RPC_URL). */
export const RPC_URL: string = process.env.NEXT_PUBLIC_RPC_URL || ''
/** No trailing slash; empty when the network has no explorer. */
export const EXPLORER_URL: string = (process.env.NEXT_PUBLIC_EXPLORER_URL || '').replace(/\/+$/, '')
export const IS_TESTNET: boolean = process.env.NEXT_PUBLIC_IS_TESTNET !== 'false'

/** Explorer link for a tx hash or address, or undefined when there is no explorer. */
export function explorerLink(kind: 'tx' | 'address', value: string): string | undefined {
  return EXPLORER_URL ? `${EXPLORER_URL}/${kind}/${value}` : undefined
}
