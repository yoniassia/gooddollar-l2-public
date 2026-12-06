'use client'

/**
 * useTestRegistry — reads QA test results from TestRegistry contract on-chain.
 *
 * TestRegistry address comes from the active deployment (CONTRACTS.TestRegistry).
 *
 * Exposes:
 *   useTestResultCount()     — total number of logged test results
 *   useTestResults(n)        — latest N results (paginated from end)
 *   useContractCoverage()    — per-contract pass/fail stats + coverage gaps
 *   useTesterActivity()      — per-tester result counts + last-seen timestamp
 */

import { useMemo } from 'react'
import { useReadContract, useReadContracts } from 'wagmi'
import { zeroAddress } from 'viem'
import { TestRegistryABI } from './abi'
import { CONTRACTS } from './chain'

const REGISTRY = CONTRACTS.TestRegistry

// ─── Types ────────────────────────────────────────────────────────────────────

export interface TestResult {
  id: number
  tester: `0x${string}`
  contractTested: `0x${string}`
  functionSelector: `0x${string}`
  success: boolean
  gasUsed: number
  timestamp: number
  note: string
}

export interface ContractStats {
  address: `0x${string}`
  name: string
  total: number
  passed: number
  failed: number
  passRate: number
  lastTested: number
  avgGasUsed: number
}

export interface TesterStats {
  address: `0x${string}`
  total: number
  passed: number
  failed: number
  passRate: number
  lastSeen: number
}

// ─── Contract name map (from the active deployment) ───────────────────────────

const CONTRACT_NAMES: Record<string, string> = Object.fromEntries(
  Object.entries(CONTRACTS)
    .filter(([, addr]) => addr !== zeroAddress)
    .map(([name, addr]) => [addr.toLowerCase(), name]),
)

export function contractName(addr: string): string {
  return CONTRACT_NAMES[addr.toLowerCase()] ?? addr.slice(0, 6) + '…' + addr.slice(-4)
}

// ─── Hooks ────────────────────────────────────────────────────────────────────

export function useTestResultCount(): { count: number; isLoading: boolean } {
  const { data, isLoading } = useReadContract({
    address: REGISTRY,
    abi: TestRegistryABI,
    functionName: 'getResultCount',
    query: { refetchInterval: 30_000 },
  })
  return { count: Number((data as bigint | undefined) ?? 0n), isLoading }
}

/** Fetch the latest `limit` results (reads from the tail of the array). */
export function useTestResults(limit = 100): { results: TestResult[]; isLoading: boolean } {
  const { count, isLoading: countLoading } = useTestResultCount()

  const from = Math.max(0, count - limit)
  const to = count > 0 ? count - 1 : 0

  const { data, isLoading } = useReadContract({
    address: REGISTRY,
    abi: TestRegistryABI,
    functionName: 'getResults',
    args: [BigInt(from), BigInt(to)],
    query: { enabled: count > 0, refetchInterval: 30_000 },
  })

  const results = useMemo<TestResult[]>(() => {
    const raw = data as Array<{
      tester: `0x${string}`
      contractTested: `0x${string}`
      functionSelector: `0x${string}`
      success: boolean
      gasUsed: bigint
      timestamp: bigint
      note: string
    }> | undefined

    if (!raw) return []
    return raw
      .map((r, i) => ({
        id: from + i,
        tester: r.tester,
        contractTested: r.contractTested,
        functionSelector: r.functionSelector,
        success: r.success,
        gasUsed: Number(r.gasUsed),
        timestamp: Number(r.timestamp),
        note: r.note,
      }))
      .reverse() // newest first
  }, [data, from])

  return { results, isLoading: countLoading || isLoading }
}

/** Derive per-contract coverage stats from a result set. */
export function useContractCoverage(results: TestResult[]): ContractStats[] {
  return useMemo<ContractStats[]>(() => {
    const map = new Map<string, { total: number; passed: number; gasSum: number; lastTested: number }>()
    for (const r of results) {
      const addr = r.contractTested.toLowerCase()
      const prev = map.get(addr) ?? { total: 0, passed: 0, gasSum: 0, lastTested: 0 }
      map.set(addr, {
        total: prev.total + 1,
        passed: prev.passed + (r.success ? 1 : 0),
        gasSum: prev.gasSum + r.gasUsed,
        lastTested: Math.max(prev.lastTested, r.timestamp),
      })
    }
    return Array.from(map.entries())
      .map(([addr, s]) => ({
        address: addr as `0x${string}`,
        name: contractName(addr),
        total: s.total,
        passed: s.passed,
        failed: s.total - s.passed,
        passRate: s.total > 0 ? Math.round((s.passed / s.total) * 100) : 0,
        lastTested: s.lastTested,
        avgGasUsed: s.total > 0 ? Math.round(s.gasSum / s.total) : 0,
      }))
      .sort((a, b) => b.total - a.total)
  }, [results])
}

/** Derive per-tester activity stats from a result set. */
export function useTesterActivity(results: TestResult[]): TesterStats[] {
  return useMemo<TesterStats[]>(() => {
    const map = new Map<string, { total: number; passed: number; lastSeen: number }>()
    for (const r of results) {
      const addr = r.tester.toLowerCase()
      const prev = map.get(addr) ?? { total: 0, passed: 0, lastSeen: 0 }
      map.set(addr, {
        total: prev.total + 1,
        passed: prev.passed + (r.success ? 1 : 0),
        lastSeen: Math.max(prev.lastSeen, r.timestamp),
      })
    }
    return Array.from(map.entries())
      .map(([addr, s]) => ({
        address: addr as `0x${string}`,
        total: s.total,
        passed: s.passed,
        failed: s.total - s.passed,
        passRate: s.total > 0 ? Math.round((s.passed / s.total) * 100) : 0,
        lastSeen: s.lastSeen,
      }))
      .sort((a, b) => b.total - a.total)
  }, [results])
}

/** Results from the last 24 hours. */
export function useRecentResults(results: TestResult[]): TestResult[] {
  return useMemo(() => {
    const cutoff = Math.floor(Date.now() / 1000) - 86400
    return results.filter(r => r.timestamp >= cutoff)
  }, [results])
}
