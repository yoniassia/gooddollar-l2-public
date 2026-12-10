/**
 * Contract addresses and ABIs for the active network.
 *
 * Addresses come from deployments/<chainId>.json (see ./network.ts). All
 * frontend data modules import addresses and ABIs from here.
 */

import { zeroAddress } from 'viem'
import type deployment from '@deployment'
import { DEPLOYMENT } from './network'

// ─── Contract addresses ───────────────────────────────────────────────────────

/** Older names the frontend still uses for the one G$, WETH and USDC deployment. */
const ALIASES = {
  SwapGD: 'GoodDollarToken',
  StableMockGD: 'GoodDollarToken',
  MockWETH: 'WETH',
  SwapWETH: 'WETH',
  StableMockWETH: 'WETH',
  MockUSDC: 'USDC',
  SwapUSDC: 'USDC',
  StableMockUSDC: 'USDC',
} as const

/** Names script/Deploy.s.sol writes (typed from the devnet deployment), plus the aliases above. */
export type ContractName = keyof typeof deployment.contracts | keyof typeof ALIASES

const deployed = DEPLOYMENT.contracts as Record<string, `0x${string}`>
const addressOf = (name: string): `0x${string}` =>
  deployed[ALIASES[name as keyof typeof ALIASES] ?? name] ?? zeroAddress

/** Addresses for the active network; a contract this deployment lacks reads as zeroAddress. */
export const CONTRACTS = new Proxy({} as Record<ContractName, `0x${string}`>, {
  get: (_, name) => (typeof name === 'string' ? addressOf(name) : undefined),
})

/** True when the active deployment includes this contract. */
export function isDeployed(name: ContractName): boolean {
  return CONTRACTS[name] !== zeroAddress
}

const NAME_BY_ADDRESS: Record<string, string> = Object.fromEntries(
  Object.entries(deployed).map(([name, address]) => [address.toLowerCase(), name]),
)

/** Deployment name of a contract address (any case), or undefined if it isn't one of ours. */
export function contractNameAt(address: string): string | undefined {
  return NAME_BY_ADDRESS[address.toLowerCase()]
}

// ─── ABIs ─────────────────────────────────────────────────────────────────────
// Re-exported from abi.ts so all consumers can import both addresses and ABIs
// from a single module.

export {
  GoodDollarTokenABI,
  MarketFactoryABI,
  ConditionalTokensABI,
  UBIFeeHookABI,
  GoodLendPoolABI,
  PerpEngineABI,
  CollateralVaultABI,
  SyntheticAssetFactoryABI,
  MarginVaultABI,
  FundingRateABI,
  ERC20ABI,
  GoodLendPriceOracleABI,
  PriceOracleABI,
  VaultManagerABI,
  CollateralRegistryABI,
  GoodPoolABI,
  GoodSwapRouterABI,
  VoteEscrowedGDABI,
  GoodDAOABI,
  TestRegistryABI,
  UBIRevenueTrackerABI,
  VaultFactoryABI,
  GoodVaultABI,
} from './abi'
