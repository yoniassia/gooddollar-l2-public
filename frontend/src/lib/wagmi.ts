'use client'

import { getDefaultConfig } from '@rainbow-me/rainbowkit'
import { createConfig, http } from 'wagmi'
import { injected } from 'wagmi/connectors'
import { gooddollarL2 } from './chain'

const wcProjectId = process.env.NEXT_PUBLIC_WC_PROJECT_ID

if (!wcProjectId) {
  console.error(
    '[wagmi] NEXT_PUBLIC_WC_PROJECT_ID is not set: only browser-extension wallets will connect.\n' +
    'Mobile wallet connections (Rainbow, MetaMask Mobile, Trust Wallet, etc.) need WalletConnect.\n' +
    'Register a project at https://cloud.walletconnect.com and add NEXT_PUBLIC_WC_PROJECT_ID to your .env.local'
  )
}

// RainbowKit's default config needs a WalletConnect project id. Without one
// (local builds, CI), fall back to injected wallets only so the app still builds.
export const config = wcProjectId
  ? getDefaultConfig({
      appName: 'GoodDollar',
      projectId: wcProjectId,
      chains: [gooddollarL2],
      ssr: true,
    })
  : createConfig({
      chains: [gooddollarL2],
      connectors: [injected()],
      transports: { [gooddollarL2.id]: http() },
      ssr: true,
    })
