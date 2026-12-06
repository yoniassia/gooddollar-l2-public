/**
 * Contract addresses and chain settings per network.
 *
 * Addresses come from deployments/<chainId>.json at the repo root (written by
 * script/Deploy.s.sol), copied into ./deployments.ts by
 * `npm run sync-deployments`.
 */
import type { Address } from 'viem'
import { DEPLOYMENTS } from './deployments'

/** Contracts the SDK talks to. */
export const CONTRACT_NAMES = [
  'GoodDollarToken', 'MockUSDC', 'MockWETH',
  'UBIFeeSplitter', 'ValidatorStaking', 'UBIFeeHook',
  'FundingRate', 'MarginVault', 'PriceOracle', 'PerpEngine',
  'ConditionalTokens', 'MarketFactory',
  'StocksPriceOracle', 'CollateralVault', 'SyntheticAssetFactory',
  'GoodLendPool', 'UBIRevenueTracker', 'VaultFactory',
  'ETHLendingVault', 'GUSDStabilityVault', 'GDLendingVault', 'AgentRegistry',
] as const

export type ContractName = (typeof CONTRACT_NAMES)[number]
export type Addresses = Record<ContractName, Address>

/** SDK names that differ from the deployment file's key. */
const DEPLOYMENT_KEY: Partial<Record<ContractName, string>> = {
  PriceOracle: 'PerpPriceOracle',
}

export interface ChainConfig {
  id: number
  name: string
  rpcUrl: string
  /** Empty when the network has no explorer. */
  explorerUrl: string
}

/** Known networks. Pass rpcUrl / explorerUrl to GoodDollarSDK for others. */
export const CHAINS: Record<number, ChainConfig> = {
  42069: { id: 42069, name: 'GoodDollar L2 Devnet', rpcUrl: 'http://localhost:8545', explorerUrl: '' },
}

export const DEFAULT_CHAIN_ID = 42069

/** Addresses deployed on a chain. Throws if the SDK has no deployment for it. */
export function getAddresses(chainId: number = DEFAULT_CHAIN_ID): Addresses {
  const deployment = DEPLOYMENTS[chainId]
  if (!deployment) {
    throw new Error(
      `No GoodDollar L2 deployment for chain ${chainId}. ` +
        `Known chains: ${Object.keys(DEPLOYMENTS).join(', ') || 'none'}. Pass \`addresses\` to GoodDollarSDK instead.`,
    )
  }
  const zero = '0x0000000000000000000000000000000000000000' as Address
  return Object.fromEntries(
    CONTRACT_NAMES.map((name) => [name, (deployment.contracts[DEPLOYMENT_KEY[name] ?? name] ?? zero) as Address]),
  ) as Addresses
}

/** Chain settings for a known chain. */
export function getChainConfig(chainId: number = DEFAULT_CHAIN_ID): ChainConfig | undefined {
  return CHAINS[chainId]
}

/** Addresses on the default chain (the local devnet). */
export const ADDRESSES: Addresses = getAddresses(DEFAULT_CHAIN_ID)

/** Settings of the default chain (the local devnet). */
export const CHAIN_CONFIG: ChainConfig = CHAINS[DEFAULT_CHAIN_ID]
