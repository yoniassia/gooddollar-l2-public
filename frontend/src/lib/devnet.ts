/**
 * Contract addresses and ABIs for the active network.
 *
 * Addresses come from deployments/<chainId>.json (see ./network.ts), so this
 * file no longer hardcodes any chain. All frontend data modules import
 * addresses and ABIs from here.
 */

import { zeroAddress } from 'viem'
import { CHAIN_ID, RPC_URL, EXPLORER_URL, DEPLOYMENT } from './network'

/** @deprecated Use CHAIN_ID / RPC_URL / EXPLORER_URL from './network'. */
export const DEVNET_CHAIN_ID: number = CHAIN_ID
/** @deprecated Use RPC_URL from './network'. */
export const DEVNET_RPC_URL: string = RPC_URL
/** @deprecated Use EXPLORER_URL from './network'. */
export const DEVNET_EXPLORER_URL: string = EXPLORER_URL

// ─── Contract addresses ───────────────────────────────────────────────────────

/**
 * Every contract key the frontend reads. Script/Deploy.s.sol writes these
 * names into deployments/<chainId>.json. Token aliases (SwapGD, StableMockGD,
 * MockWETH, SwapWETH, ...) point at the single G$ / WETH / USDC deployment.
 */
export const CONTRACT_NAMES = [
  // Core
  'GoodDollarToken', 'UBIClaimV2', 'UBIFeeSplitter', 'LiFiBridgeAggregator',
  'ValidatorStaking', 'UBIFeeHook', 'MarketFactory', 'ConditionalTokens',
  'OptimisticResolver', 'FastWithdrawalLP', 'MultiChainBridge', 'SwapPriceOracle',
  // GoodLend
  'GoodLendPool', 'GoodLendPriceOracle', 'GoodLendInterestRateModel',
  'MockUSDC', 'MockWETH', 'gUSDC', 'gWETH', 'debtUSDC', 'debtWETH',
  // GoodSwap
  'PoolManager', 'GoodSwapRouter', 'SwapPoolGdWeth', 'SwapPoolGdUsdc',
  'SwapPoolWethUsdc', 'SwapGD', 'SwapWETH', 'SwapUSDC',
  // GoodPerps
  'PerpEngine', 'MarginVault', 'FundingRate', 'PerpPriceOracle',
  // GoodStocks
  'StocksPriceOracle', 'CollateralVault', 'SyntheticAssetFactory',
  'sAAPL', 'sTSLA', 'sNVDA', 'sMSFT', 'sAMZN', 'sGOOGL', 'sMETA', 'sJPM',
  'sV', 'sDIS', 'sNFLX', 'sAMD',
  // Governance
  'VoteEscrowedGD', 'GoodDAO', 'GoodTimelock',
  // GoodStable
  'gUSD', 'VaultManager', 'CollateralRegistry', 'StabilityPool',
  'PegStabilityModule', 'StablePriceOracle', 'StableFeeSplitter',
  'StableMockWETH', 'StableMockUSDC', 'StableMockGD',
  // Analytics, yield, agents, QA
  'UBIRevenueTracker', 'VaultFactory', 'ETHLendingVault', 'GUSDStabilityVault',
  'GDLendingVault', 'AgentRegistry', 'TestRegistry',
] as const

export type ContractName = (typeof CONTRACT_NAMES)[number]

/** Names this network's deployment doesn't include (their address is the zero address). */
export const MISSING_CONTRACTS: ContractName[] = CONTRACT_NAMES.filter(
  (name) => !DEPLOYMENT.contracts[name],
)

/** Addresses for the active network; a contract the deployment lacks maps to zeroAddress. */
export const CONTRACTS = Object.fromEntries(
  CONTRACT_NAMES.map((name) => [name, (DEPLOYMENT.contracts[name] ?? zeroAddress) as `0x${string}`]),
) as Record<ContractName, `0x${string}`>

/** True when the active deployment includes this contract. */
export function isDeployed(name: ContractName): boolean {
  return CONTRACTS[name] !== zeroAddress
}

/**
 * @deprecated Use CONTRACTS instead. Kept for backward compatibility.
 */
export const DEVNET_CONTRACTS = CONTRACTS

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
