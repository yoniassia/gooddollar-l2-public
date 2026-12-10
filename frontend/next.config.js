/** @type {import('next').NextConfig} */
const withBundleAnalyzer = require('@next/bundle-analyzer')({
  enabled: process.env.ANALYZE === 'true',
})

const fs = require('fs')
const path = require('path')

// ─── Network (see src/lib/network.ts) ─────────────────────────────────────────
// NEXT_PUBLIC_CHAIN_ID picks deployments/<chainId>.json, bundled as '@deployment'.
const DEVNET_CHAIN_ID = '42069'
const CHAIN_ID = process.env.NEXT_PUBLIC_CHAIN_ID || DEVNET_CHAIN_ID
const DEPLOYMENT_FILE = path.join(__dirname, '..', 'deployments', `${CHAIN_ID}.json`)
if (!fs.existsSync(DEPLOYMENT_FILE)) {
  throw new Error(`next.config.js: ${DEPLOYMENT_FILE} not found. Deploy with script/Deploy.s.sol or set NEXT_PUBLIC_CHAIN_ID.`)
}
const RPC_URL = process.env.NEXT_PUBLIC_RPC_URL || (CHAIN_ID === DEVNET_CHAIN_ID ? 'http://127.0.0.1:8545' : '')
if (!RPC_URL) {
  throw new Error(`next.config.js: chain ${CHAIN_ID} needs NEXT_PUBLIC_RPC_URL.`)
}

// Origins this build talks to (CSP connect-src). An RPC origin also gets its
// WebSocket twin.
function configuredOrigins() {
  const urls = [
    RPC_URL,
    process.env.NEXT_PUBLIC_INDEXER_URL,
    process.env.NEXT_PUBLIC_PREDICT_API_URL,
  ]
  const origins = new Set()
  for (const url of urls) {
    if (!url) continue
    try {
      const { protocol, host } = new URL(url)
      origins.add(`${protocol}//${host}`)
      if (protocol === 'https:') origins.add(`wss://${host}`)
      if (protocol === 'http:') origins.add(`ws://${host}`)
    } catch {
      throw new Error(`next.config.js: invalid URL in NEXT_PUBLIC_* config: ${url}`)
    }
  }
  return [...origins]
}

const securityHeaders = [
  // Prevent clickjacking
  { key: 'X-Frame-Options', value: 'DENY' },
  // Stop browsers leaking referrer to third-party origins
  { key: 'Referrer-Policy', value: 'strict-origin-when-cross-origin' },
  // Prevent MIME sniffing
  { key: 'X-Content-Type-Options', value: 'nosniff' },
  // Enable XSS filter in older browsers
  { key: 'X-XSS-Protection', value: '1; mode=block' },
  // Require HTTPS for 1 year (only active in production)
  ...(process.env.NODE_ENV === 'production'
    ? [{ key: 'Strict-Transport-Security', value: 'max-age=31536000; includeSubDomains; preload' }]
    : []),
  // Permissions policy — deny access to camera, mic, geolocation
  { key: 'Permissions-Policy', value: 'camera=(), microphone=(), geolocation=()' },
  // Content-Security-Policy
  // Allows: self, specific CDNs for fonts/images, wagmi/viem RPC endpoints,
  //         CoinGecko price feeds, and inline styles (needed by Tailwind).
  // 'unsafe-eval' is required by wagmi/viem WebAssembly modules.
  {
    key: 'Content-Security-Policy',
    value: [
      "default-src 'self'",
      // Scripts: self + wagmi/rainbowkit bundles; unsafe-eval for WASM; unsafe-inline for Next.js RSC inline scripts
      "script-src 'self' 'unsafe-eval' 'unsafe-inline'",
      // Styles: self + inline (Tailwind injects via style attributes)
      "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com",
      // Fonts
      "font-src 'self' https://fonts.gstatic.com",
      // Images: self + data URIs (token icons) + trusted CDNs
      "img-src 'self' data: https:",
      // Connect: self + known blockchain/price-feed endpoints
      [
        "connect-src 'self'",
        'https://*.alchemyapi.io',
        'https://*.g.alchemy.com',
        'wss://*.alchemyapi.io',
        'wss://*.g.alchemy.com',
        'https://api.coingecko.com',
        'https://*.infura.io',
        'wss://*.infura.io',
        'https://api.walletconnect.com',
        'wss://*.walletconnect.com',
        'https://explorer-api.walletconnect.com',
        'https://rpc.gooddollar.org',
        'https://clapi.gooddollar.org',
        ...configuredOrigins(),
        'https://pulse.walletconnect.org',
        'wss://pulse.walletconnect.org',
        'https://api.web3modal.org',
      ].join(' '),
      // Iframes: deny (no wallet iframes needed)
      "frame-src 'none'",
      "object-src 'none'",
      "base-uri 'self'",
      "form-action 'self'",
    ].join('; '),
  },
]

const nextConfig = {
  env: {
    NEXT_PUBLIC_RPC_URL: RPC_URL,
  },
  async headers() {
    return [
      {
        // Apply security headers to all routes
        source: '/(.*)',
        headers: securityHeaders,
      },
    ]
  },

  experimental: {
    optimizePackageImports: [
      'viem',
      'wagmi',
      '@rainbow-me/rainbowkit',
      '@tanstack/react-query',
    ],
  },
  webpack: (config) => {
    config.resolve.alias['@deployment'] = DEPLOYMENT_FILE

    // Bundle optimization for better caching and performance
    config.optimization.splitChunks = {
      ...config.optimization.splitChunks,
      cacheGroups: {
        ...config.optimization.splitChunks.cacheGroups,
        // Web3 vendor chunk for better caching
        web3: {
          name: 'web3-vendor',
          chunks: 'all',
          test: /[\\/]node_modules[\\/](@wagmi|viem|@rainbow-me|@walletconnect)/,
          priority: 30,
          reuseExistingChunk: true,
        },
        // UI vendor chunk
        ui: {
          name: 'ui-vendor',
          chunks: 'all',
          test: /[\\/]node_modules[\\/](@radix-ui|lucide-react|framer-motion)/,
          priority: 25,
          reuseExistingChunk: true,
        },
        // React vendor chunk
        react: {
          name: 'react-vendor',
          chunks: 'all',
          test: /[\\/]node_modules[\\/](react|react-dom|@tanstack\/react-query)/,
          priority: 20,
          reuseExistingChunk: true,
        },
      },
    }

    config.resolve.fallback = {
      ...config.resolve.fallback,
      'porto/internal': false,
    }
    config.externals.push('pino-pretty', 'lokijs', 'encoding')
    return config
  },
}
module.exports = withBundleAnalyzer(nextConfig)
