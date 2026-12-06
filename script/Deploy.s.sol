// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console} from "forge-std/Script.sol";
import {IERC20} from "forge-std/interfaces/IERC20.sol";

// Script-side helpers (no equivalent in src/)
import {GoodPool, MockERC20} from "./CreateInitialPools.s.sol";
import {StablePriceOracle} from "./StablePriceOracle.sol";

// Core
import {GoodDollarToken} from "../src/GoodDollarToken.sol";
import {UBIClaimV2} from "../src/UBIClaimV2.sol";
import {UBIFeeSplitter} from "../src/UBIFeeSplitter.sol";
import {ValidatorStaking} from "../src/ValidatorStaking.sol";
import {UBIRevenueTracker} from "../src/UBIRevenueTracker.sol";
import {AgentRegistry} from "../src/AgentRegistry.sol";
import {TestRegistry} from "../src/TestRegistry.sol";
import {UBIFeeHook} from "../src/hooks/UBIFeeHook.sol";
// Swap
import {GoodSwapRouter} from "../src/swap/GoodSwapRouter.sol";
import {LiFiBridgeAggregator} from "../src/swap/LiFiBridgeAggregator.sol";
import {SwapPriceOracle} from "../src/oracle/SwapPriceOracle.sol";
// Lend
import {GoodLendPool} from "../src/lending/GoodLendPool.sol";
import {GoodLendToken} from "../src/lending/GoodLendToken.sol";
import {DebtToken} from "../src/lending/DebtToken.sol";
import {InterestRateModel} from "../src/lending/InterestRateModel.sol";
import {SimplePriceOracle} from "../src/lending/SimplePriceOracle.sol";
// Perps
import {PerpEngine} from "../src/perps/PerpEngine.sol";
import {MarginVault} from "../src/perps/MarginVault.sol";
import {FundingRate} from "../src/perps/FundingRate.sol";
import {PerpPriceOracle} from "../src/perps/PerpPriceOracle.sol";
import {PerpUBIFeeSplitter} from "../src/perps/PerpUBIFeeSplitter.sol";
// Stocks
import {PriceOracle} from "../src/stocks/PriceOracle.sol";
import {CollateralVault} from "../src/stocks/CollateralVault.sol";
import {SyntheticAssetFactory} from "../src/stocks/SyntheticAssetFactory.sol";
import {StocksUBIFeeSplitter} from "../src/stocks/StocksUBIFeeSplitter.sol";
// Predict
import {MarketFactory} from "../src/predict/MarketFactory.sol";
import {OptimisticResolver} from "../src/predict/OptimisticResolver.sol";
import {PredictUBIFeeSplitter} from "../src/predict/PredictUBIFeeSplitter.sol";
// Stable
import {gUSD} from "../src/stable/gUSD.sol";
import {CollateralRegistry} from "../src/stable/CollateralRegistry.sol";
import {VaultManager} from "../src/stable/VaultManager.sol";
import {StabilityPool} from "../src/stable/StabilityPool.sol";
import {PegStabilityModule} from "../src/stable/PegStabilityModule.sol";
import {StableUBIFeeSplitter} from "../src/stable/StableUBIFeeSplitter.sol";
// Governance
import {VoteEscrowedGD} from "../src/governance/VoteEscrowedGD.sol";
import {GoodDAO} from "../src/governance/GoodDAO.sol";
import {GoodTimelock} from "../src/governance/GoodTimelock.sol";
// Yield
import {VaultFactory} from "../src/yield/VaultFactory.sol";
import {GoodVault} from "../src/yield/GoodVault.sol";
import {LendingStrategy} from "../src/yield/strategies/LendingStrategy.sol";
import {StablecoinStrategy} from "../src/yield/strategies/StablecoinStrategy.sol";
// Bridge (L2-side; GoodDollarBridgeL2 only when L2_CROSS_DOMAIN_MESSENGER is set)
import {GoodDollarBridgeL2} from "../src/bridge/GoodDollarBridgeL2.sol";
import {MultiChainBridge} from "../src/bridge/MultiChainBridge.sol";
import {FastWithdrawalLP} from "../src/bridge/FastWithdrawalLP.sol";

/**
 * @title Deploy
 * @notice Deploys and wires the whole GoodDollar L2 protocol to any EVM chain in
 *         one pass, then writes `deployments/<chainId>.json`.
 *
 * Usage:
 *   PRIVATE_KEY=0x... forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast
 *
 * Environment (all optional except PRIVATE_KEY):
 *   PRIVATE_KEY                 deployer key (required, no fallback)
 *   ADMIN                       final admin of every admin-able contract   (default: deployer)
 *   TREASURY                    protocol treasury for fee splitters / lend  (default: ADMIN)
 *   IDENTITY_ORACLE             G$ identity oracle (verifyHuman)            (default: ADMIN)
 *   WETH_ADDRESS, USDC_ADDRESS  existing tokens; when unset an open-mint MockERC20 is deployed
 *                               (WETH 18 decimals, USDC 6 decimals)
 *   SEED                        seed prices/liquidity/prediction markets    (default: true)
 *   GD_INITIAL_SUPPLY           G$ minted to the deployer at genesis (wei)  (default: 100M G$)
 *   UBI_RELAYER                 trusted relayer for gas-free UBIClaimV2.claimFor/batchClaim
 *   SWAP_ORACLE_KEEPER          extra SwapPriceOracle keeper (backend swap-oracle wallet)
 *   UNISWAP_V4_POOL_MANAGER     deploys UBIFeeHook when set
 *   L2_CROSS_DOMAIN_MESSENGER   deploys GoodDollarBridgeL2 when set (and wires it into
 *                               MultiChainBridge as the native bridge)
 *   L1_GOODDOLLAR_BRIDGE        L1 peer for GoodDollarBridgeL2.setL1Bridge (optional)
 *
 * One G$, one WETH and one USDC are shared by every module. Contract creation uses
 * plain CREATE, so addresses are deterministic for a given deployer + starting nonce.
 *
 * Seed prices are admin-set testnet placeholders: ETH $3,000, BTC $65,000, SOL $150,
 * USDC $1 and G$ $1 (CollateralVault hardcodes 1 G$ = 1 USD, and the seeded G$/USDC
 * and G$/WETH pools use the same ratio).
 */
contract Deploy is Script {
    // ═══════════════════════════════════ Constants ═══════════════════════════════════

    uint256 internal constant DEFAULT_GD_SUPPLY = 100_000_000e18;

    // Mock-token mints to the deployer (only when the mock is deployed and SEED=true).
    uint256 internal constant MOCK_WETH_MINT = 1_000e18;
    uint256 internal constant MOCK_USDC_MINT = 1_000_000e6;

    // Placeholder prices
    uint256 internal constant ETH_USD = 3_000;
    uint256 internal constant BTC_USD = 65_000;
    uint256 internal constant SOL_USD = 150;

    // Swap pool seed liquidity (1 ETH = 3,000 G$ = 3,000 USDC)
    uint256 internal constant POOL_GD_WETH_GD = 300_000e18;
    uint256 internal constant POOL_GD_WETH_WETH = 100e18;
    uint256 internal constant POOL_GD_USDC_GD = 100_000e18;
    uint256 internal constant POOL_GD_USDC_USDC = 100_000e6;
    uint256 internal constant POOL_WETH_USDC_WETH = 100e18;
    uint256 internal constant POOL_WETH_USDC_USDC = 300_000e6;

    // GoodLend seed supply
    uint256 internal constant LEND_SEED_USDC = 50_000e6;
    uint256 internal constant LEND_SEED_WETH = 20e18;
    uint256 internal constant LEND_SEED_GD = 100_000e18;

    // FastWithdrawalLP fee (0.1%, max 5%)
    uint256 internal constant FAST_WITHDRAWAL_FEE_BPS = 10;

    // GoodStable seed
    uint256 internal constant PSM_SEED_USDC = 20_000e6;
    uint256 internal constant SP_SEED_GUSD = 5_000e18;

    // Ilk names seeded by CollateralRegistry's constructor (short literals: casts are safe).
    // forge-lint: disable-next-line(unsafe-typecast)
    bytes32 internal constant ETH_ILK = bytes32("ETH");
    // forge-lint: disable-next-line(unsafe-typecast)
    bytes32 internal constant USDC_ILK = bytes32("USDC");
    // forge-lint: disable-next-line(unsafe-typecast)
    bytes32 internal constant GD_ILK = bytes32("GD");

    // ═══════════════════════════════════ Config ══════════════════════════════════════

    uint256 internal deployerKey;
    address internal deployer;
    address internal admin;
    address internal treasury;
    address internal identityOracle;
    bool internal seed;

    // ═══════════════════════════════════ Deployed ════════════════════════════════════

    GoodDollarToken internal gd;
    address internal weth;
    address internal usdc;
    bool internal wethIsMock;
    bool internal usdcIsMock;

    UBIFeeSplitter internal ubiFeeSplitter;
    UBIClaimV2 internal ubiClaim;
    LiFiBridgeAggregator internal lifi;

    GoodSwapRouter internal router;
    GoodPool internal poolGdWeth;
    GoodPool internal poolGdUsdc;
    GoodPool internal poolWethUsdc;
    SwapPriceOracle internal swapOracle;

    GoodLendPool internal lendPool;
    SimplePriceOracle internal lendOracle;
    InterestRateModel internal rateModel;
    GoodLendToken internal gUSDC;
    GoodLendToken internal gWETH;
    GoodLendToken internal gGD;

    PerpEngine internal perpEngine;
    MarginVault internal marginVault;
    FundingRate internal fundingRate;
    PerpPriceOracle internal perpOracle;

    PriceOracle internal stocksOracle;
    CollateralVault internal collateralVault;
    SyntheticAssetFactory internal synthFactory;

    MarketFactory internal marketFactory;
    OptimisticResolver internal resolver;

    gUSD internal gusd;
    StablePriceOracle internal stableOracle;
    CollateralRegistry internal collateralRegistry;
    VaultManager internal vaultManager;
    StabilityPool internal stabilityPool;
    PegStabilityModule internal psm;

    VaultFactory internal vaultFactory;
    GoodVault internal ethVault;
    GoodVault internal gusdVault;
    GoodVault internal gdVault;

    UBIRevenueTracker internal revenueTracker;
    AgentRegistry internal agentRegistry;
    UBIFeeHook internal ubiFeeHook;
    GoodDollarBridgeL2 internal bridgeL2;
    FastWithdrawalLP internal fastLP;
    MultiChainBridge internal multiChainBridge;

    // ═══════════════════════════════════ Output ══════════════════════════════════════

    string[] internal keys;
    address[] internal addrs;
    string[] internal adminNotes; // admin roles left with the deployer or needing acceptAdmin()

    // ═══════════════════════════════════ Entry ═══════════════════════════════════════

    function run() external {
        deployerKey = vm.envUint("PRIVATE_KEY");
        deployer = vm.addr(deployerKey);
        admin = vm.envOr("ADMIN", deployer);
        treasury = vm.envOr("TREASURY", admin);
        identityOracle = vm.envOr("IDENTITY_ORACLE", admin);
        seed = vm.envOr("SEED", true);

        uint256 startBlock = block.number;
        uint256 startTime = block.timestamp;

        console.log("=== GoodDollar L2 deploy ===");
        console.log("chainId :", block.chainid);
        console.log("deployer:", deployer);
        console.log("admin   :", admin);
        console.log("treasury:", treasury);
        console.log("seed    :", seed);

        vm.startBroadcast(deployerKey);
        _deployTokens();
        _deployCore();
        _deploySwap();
        _deployLend();
        _deployPerps();
        _deployStocks();
        _deployPredict();
        _deployStable();
        _deployGovernance();
        _deployYield();
        _deployRegistries();
        _deployBridges();
        _registerCoreDApps();
        _handOffAdmin();
        vm.stopBroadcast();

        _writeDeployment(startBlock, startTime);
        _logSummary();
    }

    // ═══════════════════════════════════ Tokens ══════════════════════════════════════

    function _deployTokens() internal {
        uint256 supply = vm.envOr("GD_INITIAL_SUPPLY", DEFAULT_GD_SUPPLY);
        // Deployer is admin + identity oracle during wiring; handed off in _handOffAdmin().
        gd = new GoodDollarToken(deployer, deployer, supply);
        _rec("GoodDollarToken", address(gd));
        _rec("SwapGD", address(gd));
        _rec("StableMockGD", address(gd));

        weth = vm.envOr("WETH_ADDRESS", address(0));
        if (weth == address(0)) {
            weth = address(new MockERC20("Wrapped Ether", "WETH", 18));
            wethIsMock = true;
            if (seed) MockERC20(weth).mint(deployer, MOCK_WETH_MINT);
        }
        require(IERC20(weth).decimals() == 18, "Deploy: WETH must have 18 decimals");

        usdc = vm.envOr("USDC_ADDRESS", address(0));
        if (usdc == address(0)) {
            usdc = address(new MockERC20("USD Coin", "USDC", 6));
            usdcIsMock = true;
            if (seed) MockERC20(usdc).mint(deployer, MOCK_USDC_MINT);
        }
        // PegStabilityModule hardcodes a 1e12 USDC->gUSD scale factor.
        require(IERC20(usdc).decimals() == 6, "Deploy: USDC must have 6 decimals");

        _rec("MockWETH", weth);
        _rec("SwapWETH", weth);
        _rec("StableMockWETH", weth);
        _rec("MockUSDC", usdc);
        _rec("SwapUSDC", usdc);
        _rec("StableMockUSDC", usdc);
    }

    // ═══════════════════════════════════ Core UBI ════════════════════════════════════

    function _deployCore() internal {
        ubiFeeSplitter = new UBIFeeSplitter(address(gd), treasury, deployer);
        ubiClaim = new UBIClaimV2(address(gd), address(ubiFeeSplitter), deployer);

        gd.setMinter(address(ubiClaim), true); // UBIClaimV2 mints daily UBI
        ubiFeeSplitter.setUBIClaimContract(address(ubiClaim)); // enables supplementPool()

        address relayer = vm.envOr("UBI_RELAYER", address(0));
        if (relayer != address(0)) ubiClaim.setRelayer(relayer, true);

        // No wiring needed and no admin setter -> constructed with ADMIN directly.
        ValidatorStaking staking = new ValidatorStaking(address(gd), admin);

        // Keeper-driven escrow; needs no external LiFi address on-chain.
        lifi = new LiFiBridgeAggregator(deployer, address(ubiFeeSplitter));
        address[] memory tokens = new address[](3);
        tokens[0] = address(gd);
        tokens[1] = weth;
        tokens[2] = usdc;
        lifi.batchWhitelistTokens(tokens);

        _rec("UBIFeeSplitter", address(ubiFeeSplitter));
        _rec("UBIClaimV2", address(ubiClaim));
        _rec("ValidatorStaking", address(staking));
        _rec("LiFiBridgeAggregator", address(lifi));
    }

    // ═══════════════════════════════════ GoodSwap ════════════════════════════════════

    function _deploySwap() internal {
        router = new GoodSwapRouter(deployer);
        poolGdWeth = new GoodPool(address(gd), weth, deployer);
        poolGdUsdc = new GoodPool(address(gd), usdc, deployer);
        poolWethUsdc = new GoodPool(weth, usdc, deployer);

        GoodPool[3] memory pools = [poolGdWeth, poolGdUsdc, poolWethUsdc];
        for (uint256 i = 0; i < 3; i++) {
            pools[i].setFeeBeneficiary(address(ubiFeeSplitter)); // 33.33% of the 0.3% fee
            router.registerPool(address(pools[i]));
        }

        if (seed) {
            _addLiquidity(poolGdWeth, address(gd), weth, POOL_GD_WETH_GD, POOL_GD_WETH_WETH);
            _addLiquidity(poolGdUsdc, address(gd), usdc, POOL_GD_USDC_GD, POOL_GD_USDC_USDC);
            _addLiquidity(poolWethUsdc, weth, usdc, POOL_WETH_USDC_WETH, POOL_WETH_USDC_USDC);
        }

        // Keeper-fed USD price feed (backend swap-oracle calls batchUpdatePrices).
        // Not seeded: the first keeper push skips the 25% deviation guard, whereas a
        // placeholder price (e.g. G$ = $1) would make every real keeper update revert.
        swapOracle = new SwapPriceOracle(deployer);
        swapOracle.registerToken(address(gd), "G$", 18, 300);
        swapOracle.registerToken(weth, "WETH", 18, 300);
        swapOracle.registerToken(usdc, "USDC", 6, 600);
        address oracleKeeper = vm.envOr("SWAP_ORACLE_KEEPER", address(0));
        if (oracleKeeper != address(0)) swapOracle.setKeeper(oracleKeeper, true);

        _rec("GoodSwapRouter", address(router));
        _rec("PoolManager", address(router)); // GoodSwapRouter is the pool registry
        _rec("SwapPoolGdWeth", address(poolGdWeth));
        _rec("SwapPoolGdUsdc", address(poolGdUsdc));
        _rec("SwapPoolWethUsdc", address(poolWethUsdc));
        _rec("SwapPriceOracle", address(swapOracle));
    }

    function _addLiquidity(GoodPool pool, address t1, address t2, uint256 a1, uint256 a2) internal {
        if (!_has(t1, a1) || !_has(t2, a2)) return;
        IERC20(t1).approve(address(pool), a1);
        IERC20(t2).approve(address(pool), a2);
        if (pool.tokenA() == t1) pool.addLiquidity(a1, a2);
        else pool.addLiquidity(a2, a1);
    }

    // ═══════════════════════════════════ GoodLend ════════════════════════════════════

    function _deployLend() internal {
        lendOracle = new SimplePriceOracle(deployer);
        rateModel = new InterestRateModel(deployer);
        // (optimal utilization, base, slope1, slope2), RAY
        rateModel.setRateParams(usdc, 0.80e27, 0, 0.04e27, 0.60e27);
        rateModel.setRateParams(weth, 0.80e27, 0.01e27, 0.038e27, 0.80e27);
        rateModel.setRateParams(address(gd), 0.80e27, 0, 0.04e27, 0.60e27);

        lendPool = new GoodLendPool(address(lendOracle), address(rateModel), treasury, deployer);

        // gTokens approve the pool for their underlying in their constructor.
        gUSDC = new GoodLendToken(address(lendPool), usdc, "GoodLend USDC", "gUSDC");
        gWETH = new GoodLendToken(address(lendPool), weth, "GoodLend WETH", "gWETH");
        gGD = new GoodLendToken(address(lendPool), address(gd), "GoodLend G$", "gGD");
        DebtToken dUSDC = new DebtToken(address(lendPool), usdc, "GoodLend Debt USDC", "dUSDC");
        DebtToken dWETH = new DebtToken(address(lendPool), weth, "GoodLend Debt WETH", "dWETH");
        DebtToken dGD = new DebtToken(address(lendPool), address(gd), "GoodLend Debt G$", "dGD");

        // reserveFactor, LTV, liq threshold, liq bonus (BPS); caps in whole tokens; decimals
        lendPool.initReserve(usdc, address(gUSDC), address(dUSDC), 2000, 8000, 8500, 10500, 1_000_000, 800_000, 6);
        lendPool.initReserve(weth, address(gWETH), address(dWETH), 2000, 7500, 8200, 10500, 10_000, 8_000, 18);
        lendPool.initReserve(
            address(gd), address(gGD), address(dGD), 2000, 5000, 6500, 11000, 10_000_000, 5_000_000, 18
        );

        if (seed) {
            lendOracle.setAssetPrice(usdc, 1e8);
            lendOracle.setAssetPrice(weth, ETH_USD * 1e8);
            lendOracle.setAssetPrice(address(gd), 1e8);
            _supply(usdc, LEND_SEED_USDC);
            _supply(weth, LEND_SEED_WETH);
            _supply(address(gd), LEND_SEED_GD);
        }

        _rec("GoodLendPool", address(lendPool));
        _rec("GoodLendPriceOracle", address(lendOracle));
        _rec("GoodLendInterestRateModel", address(rateModel));
        _rec("gUSDC", address(gUSDC));
        _rec("gWETH", address(gWETH));
        _rec("gGD", address(gGD));
        _rec("debtUSDC", address(dUSDC));
        _rec("debtWETH", address(dWETH));
        _rec("debtGD", address(dGD));
    }

    function _supply(address asset, uint256 amount) internal {
        if (!_has(asset, amount)) return;
        IERC20(asset).approve(address(lendPool), amount);
        lendPool.supply(asset, amount);
    }

    // ═══════════════════════════════════ GoodPerps ═══════════════════════════════════

    function _deployPerps() internal {
        perpOracle = new PerpPriceOracle(deployer);
        fundingRate = new FundingRate(deployer);
        marginVault = new MarginVault(address(gd), deployer);
        // No admin setter and no deployer wiring -> constructed with ADMIN directly.
        PerpUBIFeeSplitter perpSplitter = new PerpUBIFeeSplitter(address(gd), treasury, admin);
        perpEngine = new PerpEngine(
            address(marginVault), address(fundingRate), address(perpOracle), address(perpSplitter), deployer
        );

        // Both must point at the engine before createMarket (it calls funding.initMarket).
        marginVault.setPerpEngine(address(perpEngine));
        fundingRate.setPerpEngine(address(perpEngine));

        // Market ids 0/1/2 = ETH/BTC/SOL (the order the frontend's MARKET_META expects).
        // Max leverage capped at 50x: MAINTENANCE_MARGIN_BPS is 2%.
        _createPerpMarket("ETH", ETH_USD, 50);
        _createPerpMarket("BTC", BTC_USD, 50);
        _createPerpMarket("SOL", SOL_USD, 25);

        _rec("PerpEngine", address(perpEngine));
        _rec("MarginVault", address(marginVault));
        _rec("FundingRate", address(fundingRate));
        _rec("PerpPriceOracle", address(perpOracle));
        _rec("PerpFeeSplitter", address(perpSplitter));
    }

    function _createPerpMarket(string memory ticker, uint256 usdPrice, uint256 maxLeverage) internal {
        bytes32 key = keccak256(abi.encodePacked(ticker));
        perpOracle.registerMarket(key);
        // Mark and index both read from the same PerpPriceOracle key (mark/index pair).
        perpEngine.createMarket(key, key, maxLeverage);
        if (seed) perpOracle.setManualPrice(key, usdPrice * 1e8, usdPrice * 1e8);
    }

    // ═══════════════════════════════════ GoodStocks ══════════════════════════════════

    function _deployStocks() internal {
        stocksOracle = new PriceOracle(deployer);
        StocksUBIFeeSplitter stocksSplitter = new StocksUBIFeeSplitter(address(gd), treasury, admin);
        collateralVault = new CollateralVault(address(gd), address(stocksOracle), address(stocksSplitter), deployer);
        synthFactory = new SyntheticAssetFactory(deployer);

        _rec("StocksPriceOracle", address(stocksOracle));
        _rec("CollateralVault", address(collateralVault));
        _rec("SyntheticAssetFactory", address(synthFactory));
        _rec("StocksFeeSplitter", address(stocksSplitter));

        // Listings are always created (wiring); the 8-decimal USD prices only when SEED=true.
        _listStock("AAPL", "Apple Inc.", 17_872_000_000);
        _listStock("TSLA", "Tesla Inc.", 24_850_000_000);
        _listStock("NVDA", "NVIDIA Corp.", 87_530_000_000);
        _listStock("MSFT", "Microsoft Corp.", 41_560_000_000);
        _listStock("AMZN", "Amazon.com Inc.", 18_215_000_000);
        _listStock("GOOGL", "Alphabet Inc.", 15_580_000_000);
        _listStock("META", "Meta Platforms Inc.", 50_325_000_000);
        _listStock("JPM", "JPMorgan Chase & Co.", 19_840_000_000);
        _listStock("V", "Visa Inc.", 27_990_000_000);
        _listStock("DIS", "Walt Disney Co.", 11_235_000_000);
        _listStock("NFLX", "Netflix Inc.", 62_890_000_000);
        _listStock("AMD", "Advanced Micro Devices", 16_480_000_000);
    }

    function _listStock(string memory ticker, string memory company, uint256 price8) internal {
        address asset = synthFactory.listAsset(
            ticker, string.concat("Synthetic ", company), address(collateralVault)
        );
        collateralVault.registerAsset(ticker, asset);
        if (seed) stocksOracle.setManualPrice(ticker, price8, true);
        _rec(string.concat("s", ticker), asset);
    }

    // ═══════════════════════════════════ GoodPredict ═════════════════════════════════

    function _deployPredict() internal {
        PredictUBIFeeSplitter predictSplitter = new PredictUBIFeeSplitter(address(gd), treasury, admin);
        marketFactory = new MarketFactory(address(gd), address(predictSplitter), deployer);
        resolver = new OptimisticResolver(address(gd), address(marketFactory), address(predictSplitter), deployer);

        _rec("MarketFactory", address(marketFactory));
        _rec("ConditionalTokens", address(marketFactory.tokens())); // created by MarketFactory
        _rec("OptimisticResolver", address(resolver));
        _rec("PredictFeeSplitter", address(predictSplitter));

        if (!seed || !_has(address(gd), 3_000e18)) return;
        gd.approve(address(marketFactory), 3_000e18);
        // Markets resolve through the OptimisticResolver (MarketFactory admin can still resolve).
        _createPredictMarket("Will BTC trade above $150,000 before this market closes?", 90 days, 600e18, 400e18);
        _createPredictMarket("Will ETH trade above $5,000 before this market closes?", 90 days, 450e18, 550e18);
        _createPredictMarket(
            "Will GoodDollar reach 1,000,000 daily UBI claimers before this market closes?", 365 days, 300e18, 700e18
        );
    }

    function _createPredictMarket(string memory question, uint256 duration, uint256 yesAmt, uint256 noAmt)
        internal
    {
        uint256 id = marketFactory.createMarket(question, block.timestamp + duration, address(resolver));
        marketFactory.buy(id, true, yesAmt);
        marketFactory.buy(id, false, noAmt);
    }

    // ═══════════════════════════════════ GoodStable ══════════════════════════════════

    function _deployStable() internal {
        gusd = new gUSD(deployer);
        stableOracle = new StablePriceOracle(deployer);
        StableUBIFeeSplitter stableSplitter = new StableUBIFeeSplitter(address(gd), treasury, admin);
        // Seeds the ETH / GD / USDC ilks.
        collateralRegistry = new CollateralRegistry(deployer, weth, address(gd), usdc);
        vaultManager = new VaultManager(
            address(gusd), address(collateralRegistry), address(stableOracle), address(stableSplitter), treasury, deployer
        );
        stabilityPool = new StabilityPool(address(gusd), deployer);
        psm = new PegStabilityModule(address(gusd), usdc, address(stableSplitter), deployer);

        gusd.setMinter(address(vaultManager), true);
        gusd.setMinter(address(psm), true);
        gusd.setBurner(address(vaultManager), true);
        gusd.setBurner(address(stabilityPool), true); // SP calls burn() during offset
        gusd.setBurner(address(psm), true);

        vaultManager.setStabilityPool(address(stabilityPool));
        stabilityPool.setVaultManager(address(vaultManager));
        stabilityPool.registerCollateralToken(ETH_ILK, weth);
        stabilityPool.registerCollateralToken(USDC_ILK, usdc);
        stabilityPool.registerCollateralToken(GD_ILK, address(gd));

        if (seed) {
            stableOracle.setPrice(ETH_ILK, ETH_USD * 1e18);
            stableOracle.setPrice(USDC_ILK, 1e18);
            stableOracle.setPrice(GD_ILK, 1e18);
            if (_has(usdc, PSM_SEED_USDC)) {
                IERC20(usdc).approve(address(psm), PSM_SEED_USDC);
                psm.swapUSDCForGUSD(PSM_SEED_USDC);
                gusd.approve(address(stabilityPool), SP_SEED_GUSD);
                stabilityPool.deposit(SP_SEED_GUSD);
            }
        }

        _rec("gUSD", address(gusd));
        _rec("VaultManager", address(vaultManager));
        _rec("CollateralRegistry", address(collateralRegistry));
        _rec("StabilityPool", address(stabilityPool));
        _rec("PegStabilityModule", address(psm));
        _rec("StablePriceOracle", address(stableOracle));
        _rec("StableFeeSplitter", address(stableSplitter));
    }

    // ═══════════════════════════════════ Governance ══════════════════════════════════

    function _deployGovernance() internal {
        // Early-unlock penalties are sent to the UBIFeeSplitter; UBIClaimV2.supplementPool()
        // moves them into the G$ UBI pool. No admin setter -> constructed with ADMIN.
        VoteEscrowedGD veGD = new VoteEscrowedGD(address(gd), address(ubiFeeSplitter), admin);
        GoodDAO dao = new GoodDAO(address(veGD), admin); // admin = guardian

        address[] memory proposers = new address[](2);
        proposers[0] = address(dao);
        proposers[1] = admin;
        address[] memory executors = new address[](1);
        executors[0] = address(0); // open execution after the delay
        GoodTimelock timelock = new GoodTimelock(1 days, proposers, executors, admin, address(ubiFeeSplitter));

        ubiFeeSplitter.registerDApp(address(veGD), "VoteEscrowedGD");

        _rec("VoteEscrowedGD", address(veGD));
        _rec("GoodDAO", address(dao));
        _rec("GoodTimelock", address(timelock));
    }

    // ═══════════════════════════════════ GoodYield ═══════════════════════════════════

    function _deployYield() internal {
        vaultFactory = new VaultFactory(address(ubiFeeSplitter)); // admin = msg.sender (deployer)

        // Strategies are created with vault = 0 and wired with the one-shot setVault().
        LendingStrategy ethStrat = new LendingStrategy(weth, address(lendPool), address(gWETH), address(0));
        ethVault = _createVault(address(ethStrat), weth, "GoodVault ETH-Lending", "gvETH", 500e18);
        ethStrat.setVault(address(ethVault));

        // gainToken = 0: StabilityPool has no claimGains(), which StablecoinStrategy.harvest()
        // would call for a non-zero gain token (see report).
        StablecoinStrategy gusdStrat = new StablecoinStrategy(address(gusd), address(stabilityPool), address(0), address(0));
        gusdVault = _createVault(address(gusdStrat), address(gusd), "GoodVault gUSD-Stability", "gvgUSD", 1_000_000e18);
        gusdStrat.setVault(address(gusdVault));

        LendingStrategy gdStrat = new LendingStrategy(address(gd), address(lendPool), address(gGD), address(0));
        gdVault = _createVault(address(gdStrat), address(gd), "GoodVault G$-Lending", "gvGD", 10_000_000e18);
        gdStrat.setVault(address(gdVault));

        _rec("VaultFactory", address(vaultFactory));
        _rec("ETHLendingVault", address(ethVault));
        _rec("GUSDStabilityVault", address(gusdVault));
        _rec("GDLendingVault", address(gdVault));
        _rec("ETHLendingStrategy", address(ethStrat));
        _rec("GUSDStabilityStrategy", address(gusdStrat));
        _rec("GDLendingStrategy", address(gdStrat));
    }

    function _createVault(address strategy, address asset, string memory name, string memory symbol, uint256 cap)
        internal
        returns (GoodVault)
    {
        vaultFactory.approveStrategy(strategy);
        return GoodVault(vaultFactory.createVault(asset, strategy, name, symbol, cap));
    }

    // ═══════════════════════════════════ Registries ══════════════════════════════════

    function _deployRegistries() internal {
        revenueTracker = new UBIRevenueTracker(deployer, address(ubiFeeSplitter));
        revenueTracker.registerProtocol("GoodSwap", "swap", address(router));
        revenueTracker.registerProtocol("GoodPerps", "perps", address(perpEngine));
        revenueTracker.registerProtocol("GoodPredict", "predict", address(marketFactory));
        revenueTracker.registerProtocol("GoodLend", "lend", address(lendPool));
        revenueTracker.registerProtocol("GoodStable", "stable", address(vaultManager));
        revenueTracker.registerProtocol("GoodStocks", "stocks", address(collateralVault));
        revenueTracker.registerProtocol("GoodYield", "yield", address(vaultFactory));
        revenueTracker.registerProtocol("GoodBridge", "bridge", address(lifi));

        agentRegistry = new AgentRegistry(); // admin = msg.sender (deployer)
        TestRegistry testRegistry = new TestRegistry();

        _rec("UBIRevenueTracker", address(revenueTracker));
        _rec("AgentRegistry", address(agentRegistry));
        _rec("TestRegistry", address(testRegistry));
    }

    // ═══════════════════════════════════ Bridges / external-protocol contracts ═══════

    function _deployBridges() internal {
        // UBIFeeHook needs a real Uniswap V4 PoolManager.
        address v4PoolManager = vm.envOr("UNISWAP_V4_POOL_MANAGER", address(0));
        if (v4PoolManager != address(0)) {
            ubiFeeHook = new UBIFeeHook(v4PoolManager, address(gd), 3333, admin);
            _rec("UBIFeeHook", address(ubiFeeHook));
        }

        // L2 side of the native bridge needs the rollup's L2CrossDomainMessenger.
        address l2Messenger = vm.envOr("L2_CROSS_DOMAIN_MESSENGER", address(0));
        if (l2Messenger != address(0)) {
            bridgeL2 = new GoodDollarBridgeL2(l2Messenger, deployer);
            address l1Bridge = vm.envOr("L1_GOODDOLLAR_BRIDGE", address(0));
            if (l1Bridge != address(0)) bridgeL2.setL1Bridge(l1Bridge);
            _rec("GoodDollarBridgeL2", address(bridgeL2));
        }

        // LP-fronted fast withdrawals; 33.33% of the fee is sent to the UBIFeeSplitter.
        // Needs no external address. No deployer wiring -> constructed with ADMIN.
        fastLP = new FastWithdrawalLP(admin, address(ubiFeeSplitter), FAST_WITHDRAWAL_FEE_BPS);

        // Bridge router: Li.Fi route works as deployed; the native-bridge route needs
        // GoodDollarBridgeL2 (address(0) when L2_CROSS_DOMAIN_MESSENGER is unset).
        // No admin setter and no deployer wiring -> constructed with ADMIN directly.
        multiChainBridge = new MultiChainBridge(
            admin, address(ubiFeeSplitter), address(lifi), address(bridgeL2), address(fastLP)
        );

        _rec("FastWithdrawalLP", address(fastLP));
        _rec("MultiChainBridge", address(multiChainBridge));
    }

    /// @dev Tracking-only registry of contracts that pay into the core UBIFeeSplitter.
    function _registerCoreDApps() internal {
        ubiFeeSplitter.registerDApp(address(poolGdWeth), "GoodSwap G$/WETH");
        ubiFeeSplitter.registerDApp(address(poolGdUsdc), "GoodSwap G$/USDC");
        ubiFeeSplitter.registerDApp(address(poolWethUsdc), "GoodSwap WETH/USDC");
        ubiFeeSplitter.registerDApp(address(lifi), "LiFiBridgeAggregator");
        ubiFeeSplitter.registerDApp(address(fastLP), "FastWithdrawalLP");
        ubiFeeSplitter.registerDApp(address(multiChainBridge), "MultiChainBridge");
        ubiFeeSplitter.registerDApp(address(ethVault), "GoodVault ETH-Lending");
        ubiFeeSplitter.registerDApp(address(gusdVault), "GoodVault gUSD-Stability");
        ubiFeeSplitter.registerDApp(address(gdVault), "GoodVault G$-Lending");
    }

    // ═══════════════════════════════════ Admin hand-off ══════════════════════════════

    function _handOffAdmin() internal {
        if (identityOracle != deployer) gd.setIdentityOracle(identityOracle);
        if (admin == deployer) return;

        // Single-step transfers (take effect immediately)
        ubiClaim.transferAdmin(admin);
        router.transferOwnership(admin);
        lendOracle.setAdmin(admin);
        rateModel.setAdmin(admin);
        lendPool.setAdmin(admin);
        perpOracle.setKeeper(admin, true);
        perpOracle.setKeeper(deployer, false);
        perpOracle.setAdmin(admin);
        stocksOracle.setAdmin(admin);
        collateralVault.setAdmin(admin);
        synthFactory.setAdmin(admin);
        marketFactory.setAdmin(admin);
        resolver.setAdmin(admin);
        gusd.transferAdmin(admin);
        stableOracle.transferAdmin(admin);
        collateralRegistry.transferAdmin(admin);
        vaultManager.transferAdmin(admin);
        stabilityPool.transferAdmin(admin);
        psm.transferAdmin(admin);
        revenueTracker.transferAdmin(admin);
        if (address(bridgeL2) != address(0)) bridgeL2.setAdmin(admin);

        // Two-step transfers: ADMIN must call acceptAdmin() on each.
        perpEngine.transferAdmin(admin);
        marginVault.transferAdmin(admin);
        fundingRate.transferAdmin(admin);
        vaultFactory.transferAdmin(admin);
        ethVault.transferAdmin(admin);
        gusdVault.transferAdmin(admin);
        gdVault.transferAdmin(admin);
        agentRegistry.transferAdmin(admin);
        adminNotes.push(
            "pending acceptAdmin() by ADMIN: PerpEngine, MarginVault, FundingRate, VaultFactory, ETHLendingVault, GUSDStabilityVault, GDLendingVault, AgentRegistry"
        );

        // No admin/owner setter in src: the deployer keeps these roles.
        lifi.setKeeper(admin, true);
        swapOracle.setKeeper(admin, true);
        adminNotes.push(
            "deployer stays admin (no setter in src): UBIFeeSplitter, LiFiBridgeAggregator, SwapPriceOracle (ADMIN added as keeper on the last two)"
        );
        adminNotes.push("deployer stays owner (no setter): SwapPoolGdWeth, SwapPoolGdUsdc, SwapPoolWethUsdc (GoodPool.setFeeBeneficiary)");

        // G$ admin last: everything above that needed it is done.
        gd.setAdmin(admin);
    }

    // ═══════════════════════════════════ Helpers ═════════════════════════════════════

    function _rec(string memory key, address a) internal {
        keys.push(key);
        addrs.push(a);
    }

    function _has(address token, uint256 amount) internal view returns (bool ok) {
        ok = IERC20(token).balanceOf(deployer) >= amount;
        if (!ok) console.log("  [seed] skipped step: deployer balance too low for token", token);
    }

    function _writeDeployment(uint256 startBlock, uint256 startTime) internal {
        string memory contractsJson;
        for (uint256 i = 0; i < keys.length; i++) {
            contractsJson = vm.serializeAddress("contracts", keys[i], addrs[i]);
        }
        string memory root = "deployment";
        vm.serializeUint(root, "chainId", block.chainid);
        vm.serializeAddress(root, "deployer", deployer);
        vm.serializeAddress(root, "admin", admin);
        vm.serializeAddress(root, "treasury", treasury);
        vm.serializeUint(root, "blockNumber", startBlock);
        vm.serializeUint(root, "deployedAt", startTime);
        string memory json = vm.serializeString(root, "contracts", contractsJson);

        string memory dir = string.concat(vm.projectRoot(), "/deployments");
        if (!vm.exists(dir)) vm.createDir(dir, true);
        string memory path = string.concat(dir, "/", vm.toString(block.chainid), ".json");
        vm.writeJson(json, path);
        console.log("Wrote", path);
    }

    function _logSummary() internal view {
        console.log("");
        console.log("=== Contracts ===");
        for (uint256 i = 0; i < keys.length; i++) {
            console.log(string.concat("  ", keys[i], ": ", vm.toString(addrs[i])));
        }
        if (adminNotes.length > 0) {
            console.log("");
            console.log("=== Admin hand-off notes ===");
            for (uint256 i = 0; i < adminNotes.length; i++) {
                console.log(string.concat("  - ", adminNotes[i]));
            }
        }
    }
}
