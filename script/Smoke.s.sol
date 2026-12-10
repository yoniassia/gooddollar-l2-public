// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "forge-std/interfaces/IERC20.sol";

import {GoodPool, MockERC20} from "./CreateInitialPools.s.sol";
import {GoodDollarToken} from "../src/GoodDollarToken.sol";
import {UBIFeeSplitter} from "../src/UBIFeeSplitter.sol";
import {UBIClaimV2} from "../src/UBIClaimV2.sol";
import {GoodSwapRouter} from "../src/swap/GoodSwapRouter.sol";
import {MarginVault} from "../src/perps/MarginVault.sol";
import {PerpEngine} from "../src/perps/PerpEngine.sol";
import {GoodLendPool} from "../src/lending/GoodLendPool.sol";
import {PegStabilityModule} from "../src/stable/PegStabilityModule.sol";
import {VaultManager} from "../src/stable/VaultManager.sol";
import {CollateralVault} from "../src/stocks/CollateralVault.sol";
import {MarketFactory} from "../src/predict/MarketFactory.sol";
import {ConditionalTokens} from "../src/predict/ConditionalTokens.sol";
import {GoodVault} from "../src/yield/GoodVault.sol";

/**
 * @title Smoke
 * @notice End-to-end smoke test against a live deployment. It reads
 *         `deployments/<chainId>.json`, broadcasts real transactions and checks
 *         every result with require().
 *
 * Usage (after script/Deploy.s.sol):
 *   PRIVATE_KEY=0x... forge script script/Smoke.s.sol --rpc-url $RPC_URL --broadcast
 *
 * The signer needs G$, WETH and USDC; with the mock tokens it mints its own WETH and USDC.
 * The UBI claim step runs only when the signer is G$'s identity oracle (it verifies itself).
 */
contract Smoke is Script {
    string internal json;
    address internal user;

    GoodDollarToken internal gd;
    IERC20 internal weth;
    IERC20 internal usdc;

    // scratch (storage avoids stack-too-deep)
    uint256 internal before;
    uint256 internal before2;

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        user = vm.addr(pk);
        json = vm.readFile(string.concat(vm.projectRoot(), "/deployments/", vm.toString(block.chainid), ".json"));
        require(vm.parseJsonUint(json, ".chainId") == block.chainid, "smoke: chainId mismatch");

        gd = GoodDollarToken(_a("GoodDollarToken"));
        weth = IERC20(_a("WETH"));
        usdc = IERC20(_a("USDC"));

        console.log("=== GoodDollar L2 smoke test ===");
        console.log("chainId:", block.chainid);
        console.log("signer :", user);

        vm.startBroadcast(pk);
        _fund();
        _feeSplit();
        _swap();
        _perps();
        _lend();
        _psm();
        _cdp();
        _stocks();
        _predict();
        _yield();
        _ubiClaim();
        vm.stopBroadcast();

        console.log("=== ALL SMOKE CHECKS PASSED ===");
    }

    // ───────────────────────────────────────────────────────────────────────────

    function _fund() internal {
        // Mock tokens have an open mint; real tokens just skip this.
        try MockERC20(address(weth)).mint(user, 10e18) {} catch {}
        try MockERC20(address(usdc)).mint(user, 10_000e6) {} catch {}
        require(gd.balanceOf(user) >= 20_000e18, "smoke: signer needs >= 20k G$");
        require(weth.balanceOf(user) >= 1e18, "smoke: signer needs >= 1 WETH");
        require(usdc.balanceOf(user) >= 3_000e6, "smoke: signer needs >= 3k USDC");
    }

    /// 1. G$ fee split through the core UBIFeeSplitter: its UBI share lands in the UBI pool.
    function _feeSplit() internal {
        UBIFeeSplitter splitter = UBIFeeSplitter(payable(_a("UBIFeeSplitter")));
        uint256 fee = 1_000e18;
        before = gd.ubiPool();
        gd.approve(address(splitter), fee);
        (uint256 ubiShare,,) = splitter.splitFee(fee, user);
        require(ubiShare == (fee * splitter.ubiBPS()) / 10000, "fee split: wrong UBI share");
        require(gd.ubiPool() == before + ubiShare, "fee split: UBI pool did not increase");
        _ok("UBIFeeSplitter.splitFee: UBI pool +", ubiShare);
    }

    /// 2. Swap on SwapPoolGdUsdc through GoodSwapRouter, both directions; the pool's fee cut
    ///    reaches the UBIFeeSplitter and UBIClaimV2.supplementPool() moves it into the UBI pool.
    function _swap() internal {
        GoodSwapRouter router = GoodSwapRouter(_a("GoodSwapRouter"));
        address pool = _a("SwapPoolGdUsdc");
        require(router.getPool(address(gd), address(usdc)) == pool, "swap: pool not registered");

        address[] memory path = new address[](2);
        path[0] = address(usdc);
        path[1] = address(gd);
        uint256 amountIn = 1_000e6;
        uint256 quote = router.getAmountOut(amountIn, address(usdc), address(gd));
        require(quote > 980e18 && quote < 1_000e18, "swap: unexpected USDC->G$ quote"); // 0.3% fee + ~1% impact
        before = gd.balanceOf(user);
        usdc.approve(address(router), amountIn);
        router.swapExactTokensForTokens(amountIn, (quote * 99) / 100, path, user, block.timestamp + 600);
        require(gd.balanceOf(user) - before == quote, "swap: USDC->G$ output mismatch");
        _ok("GoodSwapRouter USDC->G$ out", quote);

        // G$ -> USDC: the 0.1% fee cut (33.33% of 0.3%) is paid in G$ to the UBIFeeSplitter.
        address splitter = _a("UBIFeeSplitter");
        path[0] = address(gd);
        path[1] = address(usdc);
        before = gd.balanceOf(splitter);
        before2 = usdc.balanceOf(user);
        gd.approve(address(router), 1_000e18);
        uint256 out = router.swapExactTokensForTokens(1_000e18, 0, path, user, block.timestamp + 600);
        require(out > 0 && usdc.balanceOf(user) - before2 == out, "swap: G$->USDC output mismatch");
        require(gd.balanceOf(splitter) > before, "swap: UBIFeeSplitter got no G$ fee");
        _ok("GoodSwapRouter G$->USDC out", out);

        uint256 pending = gd.balanceOf(splitter);
        before = gd.ubiPool();
        UBIClaimV2(_a("UBIClaimV2")).supplementPool();
        require(gd.ubiPool() == before + pending, "swap: supplementPool did not fund UBI pool");
        require(gd.balanceOf(splitter) == 0, "swap: splitter not drained");
        _ok("UBIClaimV2.supplementPool: UBI pool +", pending);
    }

    /// 3. Deposit margin, open and close a small BTC perp, withdraw.
    function _perps() internal {
        MarginVault vault = MarginVault(_a("MarginVault"));
        PerpEngine engine = PerpEngine(_a("PerpEngine"));
        require(engine.marketCount() == 3, "perps: expected 3 markets");

        uint256 marketId = 1; // BTC
        uint256 deposit = 2_000e18;
        uint256 size = 5_000e18; // 5x
        uint256 margin = 1_000e18;
        uint256 fee = (size * engine.TRADE_FEE_BPS()) / engine.BPS();

        uint256 vaultBefore = vault.balances(user);
        gd.approve(address(vault), deposit);
        vault.deposit(deposit);
        require(vault.balances(user) == vaultBefore + deposit, "perps: deposit not credited");

        before = gd.ubiPool();
        engine.openPosition(marketId, size, true, margin);
        (bool isOpen,, uint256 pSize,, uint256 pMargin,,) = engine.positions(user, marketId);
        require(isOpen && pSize == size && pMargin == margin, "perps: position not open");
        require(gd.ubiPool() > before, "perps: trade fee did not reach UBI pool");
        _ok("PerpEngine.openPosition BTC long, fee", fee);

        engine.closePosition(marketId);
        (isOpen,,,,,,) = engine.positions(user, marketId);
        require(!isOpen, "perps: position still open");
        // Price unchanged and funding zero -> margin back in full, only the fee is gone.
        require(vault.balances(user) == vaultBefore + deposit - fee, "perps: wrong balance after close");

        before = gd.balanceOf(user);
        vault.withdraw(deposit - fee);
        require(gd.balanceOf(user) == before + deposit - fee, "perps: withdraw failed");
        _ok("PerpEngine.closePosition + MarginVault.withdraw", deposit - fee);
    }

    /// 4. Supply USDC to GoodLend, borrow and repay a little WETH.
    function _lend() internal {
        GoodLendPool pool = GoodLendPool(_a("GoodLendPool"));
        IERC20 gUSDC = IERC20(_a("gUSDC"));
        IERC20 debtWETH = IERC20(_a("debtWETH"));

        uint256 amount = 1_000e6;
        before = gUSDC.balanceOf(user);
        usdc.approve(address(pool), amount);
        pool.supply(address(usdc), amount);
        require(gUSDC.balanceOf(user) + 1 >= before + amount, "lend: gUSDC not minted");
        _ok("GoodLendPool.supply USDC", amount);

        uint256 borrowAmt = 0.1e18;
        before = weth.balanceOf(user);
        pool.borrow(address(weth), borrowAmt);
        require(weth.balanceOf(user) == before + borrowAmt, "lend: borrow not received");
        require(debtWETH.balanceOf(user) >= borrowAmt, "lend: debt token not minted");
        (uint256 hf,,) = pool.getUserAccountData(user);
        require(hf > 1e27, "lend: unhealthy after borrow");

        weth.approve(address(pool), type(uint256).max);
        pool.repay(address(weth), type(uint256).max);
        weth.approve(address(pool), 0);
        require(debtWETH.balanceOf(user) == 0, "lend: debt not repaid");
        _ok("GoodLendPool.borrow + repay WETH", borrowAmt);
    }

    /// 5. Mint gUSD through the PSM with USDC (0.1% fee).
    function _psm() internal {
        PegStabilityModule psm = PegStabilityModule(_a("PegStabilityModule"));
        IERC20 gusd = IERC20(_a("gUSD"));
        uint256 amount = 1_000e6;
        uint256 fee = (amount * psm.SCALE() * psm.feeBPS()) / psm.BPS();
        uint256 expected = amount * psm.SCALE() - fee;
        before = gusd.balanceOf(user);
        usdc.approve(address(psm), amount);
        psm.swapUSDCForGUSD(amount);
        // The signer also gets fee shares back if it is the treasury / UBI recipient (default config).
        uint256 got = gusd.balanceOf(user) - before;
        require(got >= expected && got <= expected + fee, "psm: wrong gUSD out");
        _ok("PegStabilityModule.swapUSDCForGUSD gUSD out", expected);
    }

    /// 6. Open a WETH CDP and mint gUSD (VaultManager + StablePriceOracle + CollateralRegistry).
    function _cdp() internal {
        VaultManager vm_ = VaultManager(_a("VaultManager"));
        IERC20 gusd = IERC20(_a("gUSD"));
        // forge-lint: disable-next-line(unsafe-typecast)
        bytes32 ilk = bytes32("ETH");
        uint256 coll = 1e18; // $3,000 at the seed price
        uint256 mintAmt = 1_000e18; // 300% collateral ratio
        weth.approve(address(vm_), coll);
        vm_.depositCollateral(ilk, coll);
        before = gusd.balanceOf(user);
        vm_.mintGUSD(ilk, mintAmt);
        require(gusd.balanceOf(user) == before + mintAmt, "cdp: gUSD not minted");
        _ok("VaultManager.mintGUSD vs 1 WETH", mintAmt);
    }

    /// 7. Mint (buy) one synthetic AAPL share against G$ collateral.
    function _stocks() internal {
        CollateralVault cv = CollateralVault(_a("CollateralVault"));
        IERC20 sAAPL = IERC20(_a("sAAPL"));
        before = sAAPL.balanceOf(user);
        gd.approve(address(cv), 1_000e18); // 500 G$ collateral + 0.3% fee
        cv.depositAndMint("AAPL", 500e18, 1e18);
        require(sAAPL.balanceOf(user) == before + 1e18, "stocks: sAAPL not minted");
        (uint256 c, uint256 d,) = cv.getPosition(user, "AAPL");
        require(c >= 500e18 && d >= 1e18, "stocks: position not recorded");
        gd.approve(address(cv), 0);
        _ok("CollateralVault.depositAndMint sAAPL", 1e18);
    }

    /// 8. Buy YES on the first seeded prediction market.
    function _predict() internal {
        MarketFactory mf = MarketFactory(_a("MarketFactory"));
        ConditionalTokens ct = ConditionalTokens(_a("ConditionalTokens"));
        require(mf.marketCount() > 0, "predict: no markets seeded");
        before = ct.balanceOf(user, 0);
        gd.approve(address(mf), 10e18);
        mf.buy(0, true, 10e18);
        require(ct.balanceOf(user, 0) == before + 10e18, "predict: YES tokens not minted");
        _ok("MarketFactory.buy YES market 0", 10e18);
    }

    /// 9. Deposit WETH into the ETH lending vault (GoodVault -> LendingStrategy -> GoodLendPool).
    function _yield() internal {
        GoodVault vault = GoodVault(_a("ETHLendingVault"));
        uint256 amount = 0.5e18;
        before = vault.totalAssets();
        weth.approve(address(vault), amount);
        uint256 shares = vault.deposit(amount, user);
        require(shares > 0 && vault.balanceOf(user) >= shares, "yield: no shares");
        require(vault.totalAssets() + 1 >= before + amount, "yield: assets not tracked");
        _ok("GoodVault(ETH).deposit shares", shares);
    }

    /// 10. Verify the signer as a human and claim daily UBI (only if signer is the identity oracle).
    function _ubiClaim() internal {
        UBIClaimV2 ubi = UBIClaimV2(_a("UBIClaimV2"));
        if (gd.identityOracle() != user) {
            console.log("  [skip] UBI claim: signer is not the G$ identity oracle");
            return;
        }
        if (!gd.isVerifiedHuman(user)) gd.verifyHuman(user, true);
        if (!ubi.canClaim(user)) {
            console.log("  [skip] UBI claim: already claimed this epoch");
            return;
        }
        before = gd.balanceOf(user);
        ubi.claim();
        require(gd.balanceOf(user) == before + gd.dailyUBIAmount(), "ubi: claim amount mismatch");
        require(!ubi.canClaim(user), "ubi: double claim possible");
        _ok("UBIClaimV2.claim minted", gd.dailyUBIAmount());
    }

    // ───────────────────────────────────────────────────────────────────────────

    function _a(string memory key) internal view returns (address a) {
        a = vm.parseJsonAddress(json, string.concat(".contracts.", key));
        require(a.code.length > 0, string.concat("smoke: no code at ", key));
    }

    function _ok(string memory what, uint256 amount) internal pure {
        console.log(string.concat("  [ok] ", what), amount);
    }
}
