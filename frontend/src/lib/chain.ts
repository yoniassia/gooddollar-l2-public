import { defineChain } from 'viem'
import { CHAIN_ID, CHAIN_NAME, RPC_URL, EXPLORER_URL, IS_TESTNET } from './network'
import { CONTRACTS } from './devnet'

/** The chain this build targets (see ./network.ts). */
export const gooddollarL2 = defineChain({
  id: CHAIN_ID,
  name: CHAIN_NAME,
  nativeCurrency: {
    decimals: 18,
    name: 'Ether',
    symbol: 'ETH',
  },
  rpcUrls: {
    default: {
      http: [RPC_URL],
    },
  },
  ...(EXPLORER_URL ? { blockExplorers: { default: { name: 'Explorer', url: EXPLORER_URL } } } : {}),
  testnet: IS_TESTNET,
})

// Re-export CONTRACTS from devnet.ts so existing imports of `{ CONTRACTS } from './chain'` continue to work.
export { CONTRACTS }
