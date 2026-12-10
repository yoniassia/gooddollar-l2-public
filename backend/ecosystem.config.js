// PM2 config for the backend services.
//
// Contract addresses come from deployments/<CHAIN_ID>.json at the repo root
// (written by script/Deploy.s.sol). Pick the network with environment
// variables when starting PM2:
//
//   CHAIN_ID=42069 pm2 start ecosystem.config.js                 # local devnet (default)
//   CHAIN_ID=<id> L2_RPC_URL=https://... OPERATOR_PRIVATE_KEY=0x... \
//     EXPLORER_URL=https://... pm2 start ecosystem.config.js     # testnet / mainnet
//
// Each service gets only the address variables it reads; any variable already
// set in the environment wins over the file.
const fs = require('fs');
const path = require('path');

const CHAIN_ID = process.env.CHAIN_ID || '42069';
const DEVNET_CHAIN_IDS = new Set(['31337', '42069']);
const IS_DEVNET = DEVNET_CHAIN_IDS.has(CHAIN_ID);

const deploymentFile = path.join(__dirname, '..', 'deployments', `${CHAIN_ID}.json`);
if (!fs.existsSync(deploymentFile)) {
  throw new Error(`ecosystem.config.js: ${deploymentFile} not found. Deploy with script/Deploy.s.sol first.`);
}
const { contracts } = JSON.parse(fs.readFileSync(deploymentFile, 'utf8'));

const RPC_URL = process.env.L2_RPC_URL || process.env.RPC_URL || (IS_DEVNET ? 'http://localhost:8545' : '');
const OPERATOR_KEY = process.env.OPERATOR_PRIVATE_KEY || process.env.PRIVATE_KEY || '';
if (!IS_DEVNET && (!RPC_URL || !OPERATOR_KEY)) {
  // Several services fall back to Anvil's public dev key when no key is set:
  // never let that happen on a real network.
  throw new Error(`ecosystem.config.js: chain ${CHAIN_ID} needs L2_RPC_URL and OPERATOR_PRIVATE_KEY.`);
}

/** Address of a deployed contract, or '' when this network doesn't have it. */
function addr(name) {
  return contracts[name] || '';
}

/** env vars mapped from contract names; a value already in process.env wins. */
function addresses(map) {
  const out = {};
  for (const [envVar, name] of Object.entries(map)) {
    out[envVar] = process.env[envVar] || addr(name);
  }
  return out;
}

// Services read the RPC URL and key under two names each; set both.
const BASE_ENV = {
  L2_RPC_URL: RPC_URL,
  RPC_URL,
  OPERATOR_PRIVATE_KEY: OPERATOR_KEY,
  PRIVATE_KEY: OPERATOR_KEY,
  ...(process.env.EXPLORER_URL ? { EXPLORER_URL: process.env.EXPLORER_URL } : {}),
};

module.exports = {
  apps: [
    {
      name: 'swap-oracle',
      script: 'swap-oracle/dist/index.js',
      cwd: __dirname,
      env: { ...BASE_ENV,
        ...addresses({
          SWAP_ORACLE_ADDRESS: 'SwapPriceOracle',
          GDOLLAR_ADDRESS: 'GoodDollarToken',
          WETH_ADDRESS: 'WETH',
          USDC_ADDRESS: 'USDC',
        }),
        UPDATE_INTERVAL_MS: '60000',
      },
    },
    {
      name: 'stocks-keeper',
      script: 'stocks-keeper/dist/index.js',
      cwd: __dirname,
      env: { ...BASE_ENV,
        ...addresses({
          PRICE_ORACLE_ADDRESS: 'StocksPriceOracle',
        }),
      },
    },
    {
      name: 'activity-reporter',
      script: 'activity-reporter/dist/index.js',
      cwd: __dirname,
      env: { ...BASE_ENV,
        ...addresses({
          AGENT_REGISTRY: 'AgentRegistry',
          SWAP_ROUTER: 'GoodSwapRouter',
          PERP_ENGINE: 'PerpEngine',
          LEND_POOL: 'GoodLendPool',
          MARKET_FACTORY: 'MarketFactory',
          COLLATERAL_VAULT: 'CollateralVault',
          VAULT_FACTORY: 'VaultFactory',
        }),
      },
    },
    {
      name: 'bridge-keeper',
      script: 'bridge-keeper/dist/index.js',
      cwd: __dirname,
      env: { ...BASE_ENV,
        ...addresses({
          LIFI_AGGREGATOR_ADDRESS: 'LiFiBridgeAggregator',
          MULTI_CHAIN_BRIDGE_ADDRESS: 'MultiChainBridge',
        }),
      },
    },
    {
      name: 'harvest-keeper',
      script: 'harvest-keeper/dist/index.js',
      cwd: __dirname,
      env: { ...BASE_ENV,
        ...addresses({
          VAULT_FACTORY: 'VaultFactory',
        }),
      },
    },
    {
      name: 'indexer',
      script: 'indexer/dist/index.js',
      cwd: __dirname,
      env: BASE_ENV,
    },
    {
      name: 'liquidator',
      script: 'liquidator/dist/index.js',
      cwd: __dirname,
      env: { ...BASE_ENV,
        ...addresses({
          GOODLEND_POOL: 'GoodLendPool',
          GOODLEND_ORACLE: 'GoodLendPriceOracle',
          VAULT_MANAGER: 'VaultManager',
          COLLATERAL_REGISTRY: 'CollateralRegistry',
          GUSD: 'gUSD',
        }),
        LEND_ASSETS: process.env.LEND_ASSETS || [addr('USDC'), addr('WETH')].filter(Boolean).join(','),
      },
    },
    {
      name: 'monitor',
      script: 'monitor/dist/index.js',
      cwd: __dirname,
      env: BASE_ENV,
    },
    {
      name: 'revenue-tracker',
      script: 'revenue-tracker/dist/index.js',
      cwd: __dirname,
      env: { ...BASE_ENV,
        ...addresses({
          UBI_REVENUE_TRACKER: 'UBIRevenueTracker',
          PERP_ENGINE: 'PerpEngine',
          MARKET_FACTORY: 'MarketFactory',
          LEND_POOL: 'GoodLendPool',
          VAULT_MANAGER: 'VaultManager',
          SYNTHETIC_FACTORY: 'SyntheticAssetFactory',
          SWAP_POOL_GD_USDC: 'SwapPoolGdUsdc',
          SWAP_POOL_GD_WETH: 'SwapPoolGdWeth',
          SWAP_POOL_WETH_USDC: 'SwapPoolWethUsdc',
        }),
      },
    },
    {
      name: 'rpc-balancer',
      script: 'rpc-balancer/dist/index.js',
      cwd: __dirname,
      env: { ...BASE_ENV,
        RPC_BALANCER_PORT: '8547',
        RPC_PRIMARY: process.env.RPC_PRIMARY || RPC_URL,
      },
    },
  ],
};
