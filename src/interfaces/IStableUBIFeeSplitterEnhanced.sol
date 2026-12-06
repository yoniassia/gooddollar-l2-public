// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title IStableUBIFeeSplitterEnhanced
 * @notice Enhanced fee-split entry points with per-collateral (stability) and
 *         per-user (minting) tracking. Implemented only by StableUBIFeeSplitter;
 *         callers use try/catch to fall back to the standard IUBIFeeSplitter.
 */
interface IStableUBIFeeSplitterEnhanced {
    function splitStabilityFee(
        uint256 totalFee,
        address dAppRecipient,
        address token,
        bytes32 ilk
    ) external returns (uint256 ubiShare, uint256 protocolShare, uint256 dAppShare);

    function splitMintingFee(
        uint256 totalFee,
        address dAppRecipient,
        address token,
        address user,
        string calldata direction
    ) external returns (uint256 ubiShare, uint256 protocolShare, uint256 dAppShare);
}