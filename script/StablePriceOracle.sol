// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title StablePriceOracle
 * @notice Admin-set, per-ilk USD price feed for GoodStable's VaultManager.
 *
 * @dev src/ has no contract implementing the `IPriceOracle.getPrice(bytes32 ilk)`
 *      interface that VaultManager expects (src/stable/interfaces/IGoodStable.sol);
 *      the tests use an inline MockOracle and the old devnet used a script-side
 *      mock. This is the deploy-time stand-in: prices are 18-decimal USD per
 *      whole collateral token, keyed by ilk (bytes32("ETH"), bytes32("USDC"),
 *      bytes32("GD")). Replace with a Chainlink-backed adapter before mainnet.
 */
contract StablePriceOracle {
    address public admin;
    mapping(bytes32 => uint256) public prices;

    event PriceSet(bytes32 indexed ilk, uint256 price);
    event AdminTransferred(address indexed oldAdmin, address indexed newAdmin);

    error NotAdmin();
    error ZeroAddress();
    error PriceNotSet(bytes32 ilk);

    modifier onlyAdmin() {
        if (msg.sender != admin) revert NotAdmin();
        _;
    }

    constructor(address _admin) {
        if (_admin == address(0)) revert ZeroAddress();
        admin = _admin;
    }

    /// @notice Set the 18-decimal USD price of one whole unit of `ilk`'s collateral token.
    function setPrice(bytes32 ilk, uint256 price) external onlyAdmin {
        prices[ilk] = price;
        emit PriceSet(ilk, price);
    }

    /// @notice VaultManager interface: 18-decimal USD price for `ilk`. Reverts if unset.
    function getPrice(bytes32 ilk) external view returns (uint256 price) {
        price = prices[ilk];
        if (price == 0) revert PriceNotSet(ilk);
    }

    function transferAdmin(address newAdmin) external onlyAdmin {
        if (newAdmin == address(0)) revert ZeroAddress();
        emit AdminTransferred(admin, newAdmin);
        admin = newAdmin;
    }
}
